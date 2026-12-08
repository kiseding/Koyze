'use strict'

// 每个音源脚本跑在自己的 worker 线程里。worker 不是操作系统级权限边界，
// 但可以把死循环、内存膨胀和定时器风暴关在这条线程内：主线程随时能
// terminate()，自身事件循环不被拖住。
//
// 线程内再用 vm 包一层，只向脚本暴露结构化数据和受控定时器。进入 vm 前
// 会把 worker 全局里的 process / require / fetch 等宿主能力删掉；脚本即使
// 借 `lx.request.constructor(...)` 逃出 vm，也只能落在一个被清空的 realm 上。
// 真正的出网口只剩 lx.request -> 主线程 safeFetch，私网校验仍由主线程负责。

const vm = require('node:vm')
const crypto = require('node:crypto')
const { parentPort, workerData } = require('node:worker_threads')

const SOURCE_FILE = String((workerData && workerData.file) || 'source')
const SOURCE_CODE = String((workerData && workerData.code) || '')

const EVENT_NAMES = {
  request: 'request',
  inited: 'inited',
  updateLog: 'updateLog',
  updateStatus: 'updateStatus',
  updateAlert: 'updateAlert',
}

const STARTUP_TIMEOUT = 5000
const MAX_TIMERS = 200
const MIN_TIMER_DELAY = 10
const MIN_INTERVAL_DELAY = 100
const MAX_REQUEST_BODY_BYTES = 4 * 1024 * 1024
const MAX_PENDING_REQUESTS = 64

// 先把要用的宿主能力收进闭包，再清空 worker 全局。
const hostSetTimeout = globalThis.setTimeout
const hostClearTimeout = globalThis.clearTimeout
const hostSetInterval = globalThis.setInterval
const hostClearInterval = globalThis.clearInterval
const hostQueueMicrotask = globalThis.queueMicrotask
const HostBuffer = Buffer
const HostURL = globalThis.URL
const HostURLSearchParams = globalThis.URLSearchParams
const HostTextEncoder = globalThis.TextEncoder
const HostTextDecoder = globalThis.TextDecoder
const HostAbortController = globalThis.AbortController
const hostConsole = {
  log: console.log.bind(console),
  warn: console.warn.bind(console),
  error: console.error.bind(console),
  info: console.info.bind(console),
}

// 删掉脚本可能通过 vm 逃逸拿到的宿主能力。parentPort / 闭包引用仍可用，
// Node 内部模块用的是 intrinsic 引用，不依赖这些全局属性。
// 定时器也必须删：否则脚本能用宿主 Function 构造器把全局 setTimeout 取回来，
// 绕过下面的数量与最小间隔限制。
for (const name of [
  'process', 'require', 'module', 'exports',
  'fetch', 'WebSocket', 'EventSource',
  'Buffer', 'global',
  'MessageChannel', 'MessagePort', 'BroadcastChannel',
  'Worker', 'SharedWorker',
  'setTimeout', 'clearTimeout', 'setInterval', 'clearInterval',
  'setImmediate', 'clearImmediate', 'queueMicrotask',
  'crypto', 'performance', 'structuredClone',
  'localStorage', 'sessionStorage', 'indexedDB',
]) {
  try {
    delete globalThis[name]
  } catch (_) {
    // 不可配置时忽略：下面还有 worker 线程和终止兜底。
  }
}

function errorText(error) {
  if (!error) return 'unknown error'
  if (typeof error === 'string') return error
  if (typeof error.message === 'string') return error.message
  try {
    return String(error)
  } catch (_) {
    return 'unknown error'
  }
}

function post(message) {
  try {
    parentPort.postMessage(message)
    return true
  } catch (error) {
    hostConsole.error('[' + SOURCE_FILE + '] failed to post message:', errorText(error))
    return false
  }
}

function reportScriptError(error) {
  post({ type: 'script-error', error: errorText(error) })
}

// ---------------------------------------------------------------------------
// 定时器：限制数量与最小间隔，避免脚本把 worker 线程钉死在高频回调里。
// 返回整数 id，不再把宿主 Timeout 对象漏给脚本。

const timers = new Map()
let nextTimerId = 1

function timerDelay(value, isInterval) {
  const number = Number(value)
  if (!Number.isFinite(number) || number < 0) return isInterval ? MIN_INTERVAL_DELAY : 0
  const capped = Math.min(number, 0x7fffffff)
  return isInterval ? Math.max(MIN_INTERVAL_DELAY, capped) : Math.max(MIN_TIMER_DELAY, capped)
}

function scheduleTimer(kind, callback, delay, args) {
  if (typeof callback !== 'function') {
    throw new TypeError('timer callback must be a function')
  }
  if (timers.size >= MAX_TIMERS) {
    throw new Error('too many active timers (limit ' + MAX_TIMERS + ')')
  }
  const id = nextTimerId++
  const fire = () => {
    if (kind === 'timeout') timers.delete(id)
    try {
      callback(...args)
    } catch (error) {
      reportScriptError(error)
    }
  }
  const handle = kind === 'timeout'
    ? hostSetTimeout(fire, timerDelay(delay, false))
    : hostSetInterval(fire, timerDelay(delay, true))
  timers.set(id, { kind, handle })
  return id
}

function clearTimer(kind, id) {
  const timer = timers.get(Number(id))
  if (!timer || timer.kind !== kind) return
  timers.delete(Number(id))
  if (kind === 'timeout') hostClearTimeout(timer.handle)
  else hostClearInterval(timer.handle)
}

// ---------------------------------------------------------------------------
// lx.request：worker 只负责把请求描述发给主线程，实际网络访问与 SSRF 校验
// 都在主线程完成，响应体大小也由主线程限制。

let nextRequestId = 1
const pendingRequests = new Map()

function normalizeBody(body, headers) {
  if (body == null) return undefined
  if (typeof body === 'string') return body
  if (body instanceof ArrayBuffer || ArrayBuffer.isView(body)) return body
  if (typeof body === 'object') {
    if (!Object.keys(headers).some((name) => name.toLowerCase() === 'content-type')) {
      headers['Content-Type'] = 'application/json'
    }
    return JSON.stringify(body)
  }
  return String(body)
}

function normalizedHeaders(input) {
  const out = {}
  if (!input || typeof input !== 'object') return out
  for (const [name, value] of Object.entries(input)) {
    if (value == null) continue
    const key = String(name)
    if (!key || key.length > 200) continue
    out[key] = String(value)
  }
  return out
}

function scriptRequest(url, options, callback) {
  const done = typeof callback === 'function' ? callback : () => {}
  const safeDone = (error, response) => {
    try {
      done(error, response)
    } catch (callbackError) {
      reportScriptError(callbackError)
    }
  }
  // 并发出网口设上限：脚本可以在循环里无限发请求，不限流会把主线程和
  // 上游连接打满。超限直接回调报错，不排队。
  if (pendingRequests.size >= MAX_PENDING_REQUESTS) {
    hostQueueMicrotask(() => safeDone(
      'too many pending requests (limit ' + MAX_PENDING_REQUESTS + ')', null))
    return
  }
  const id = nextRequestId++
  let message
  try {
    const opts = options && typeof options === 'object' ? options : {}
    const headers = normalizedHeaders(opts.headers)
    const body = normalizeBody(opts.body, headers)
    if (body != null) {
      const size = typeof body === 'string'
        ? HostBuffer.byteLength(body, 'utf8')
        : body.byteLength
      if (size > MAX_REQUEST_BODY_BYTES) {
        throw new Error('request body too large')
      }
    }
    message = {
      type: 'request',
      id,
      url: String(url),
      options: {
        method: String(opts.method || 'GET').toUpperCase(),
        headers,
        body,
        timeout: Number(opts.timeout) > 0 ? Number(opts.timeout) : 0,
      },
    }
  } catch (error) {
    hostQueueMicrotask(() => safeDone(errorText(error), null))
    return
  }

  const timeout = message.options.timeout > 0
    ? Math.min(Math.max(message.options.timeout, 1000), 60000)
    : 15000
  message.options.timeout = timeout
  const timer = hostSetTimeout(() => {
    if (!pendingRequests.delete(id)) return
    safeDone('request timed out', null)
  }, timeout + 1000)
  timer.unref?.()
  pendingRequests.set(id, { done: safeDone, timer })
  try {
    parentPort.postMessage(message)
  } catch (error) {
    pendingRequests.delete(id)
    hostClearTimeout(timer)
    hostQueueMicrotask(() => safeDone(errorText(error), null))
  }
}

function finishRequest(message) {
  const pending = pendingRequests.get(Number(message.id))
  if (!pending) return
  pendingRequests.delete(Number(message.id))
  hostClearTimeout(pending.timer)
  if (message.ok) pending.done(null, message.response)
  else pending.done(message.error || 'request failed', null)
}

// ---------------------------------------------------------------------------
// 脚本注册与调用

let requestHandler = null
let initPayload = null

function sourceInfo(value) {
  if (!value || typeof value !== 'object') return null
  const out = {}
  for (const [key, info] of Object.entries(value)) {
    if (!key || key.length > 256) continue
    if (key === '__proto__' || key === 'constructor' || key === 'prototype') continue
    if (!info || typeof info !== 'object') continue
    out[key] = info
  }
  return Object.keys(out).length ? out : null
}

async function handleInvoke(message) {
  const id = message.id
  try {
    if (typeof requestHandler !== 'function') {
      throw new Error('script has no lx request handler')
    }
    const result = await requestHandler({
      action: String(message.action || ''),
      source: String(message.source || ''),
      info: message.info,
    })
    const sent = post({
      type: 'invoke-result',
      id,
      ok: true,
      result: result === undefined ? null : result,
    })
    if (!sent) {
      post({
        type: 'invoke-result',
        id,
        ok: false,
        error: 'handler result could not be sent back to the server',
      })
    }
  } catch (error) {
    post({ type: 'invoke-result', id, ok: false, error: errorText(error) })
  }
}

parentPort.on('message', (message) => {
  if (!message || typeof message !== 'object') return
  if (message.type === 'request-result') finishRequest(message)
  else if (message.type === 'invoke') handleInvoke(message)
})

const lx = {
  EVENT_NAMES,
  env: 'node',
  version: '5.0.6',
  currentScriptInfo: { name: SOURCE_FILE, rawScript: SOURCE_CODE },
  on(event, handler) {
    if (event === EVENT_NAMES.request && typeof handler === 'function') {
      requestHandler = handler
    }
  },
  send(event, payload) {
    if (event === EVENT_NAMES.inited) initPayload = payload
  },
  request: scriptRequest,
  utils: {
    crypto: {
      md5: (text) => crypto.createHash('md5').update(String(text), 'utf8').digest('hex'),
      sha256: (text) => crypto.createHash('sha256').update(String(text), 'utf8').digest('hex'),
      randomBytes: (size) => Array.from(
        crypto.randomBytes(Math.max(1, Math.min(1024, Number(size) || 16)))),
    },
    buffer: {
      from: (text, encoding) => HostBuffer.from(String(text), encoding || 'utf8'),
    },
  },
}

const sandbox = {
  lx,
  console: {
    log: (...args) => hostConsole.log('[' + SOURCE_FILE + ']', ...args),
    warn: (...args) => hostConsole.warn('[' + SOURCE_FILE + '] warn', ...args),
    error: (...args) => hostConsole.error('[' + SOURCE_FILE + '] error', ...args),
    info: (...args) => hostConsole.info('[' + SOURCE_FILE + ']', ...args),
  },
  setTimeout: (callback, delay, ...args) => scheduleTimer('timeout', callback, delay, args),
  clearTimeout: (id) => clearTimer('timeout', id),
  setInterval: (callback, delay, ...args) => scheduleTimer('interval', callback, delay, args),
  clearInterval: (id) => clearTimer('interval', id),
  TextEncoder: HostTextEncoder,
  TextDecoder: HostTextDecoder,
  URL: HostURL,
  URLSearchParams: HostURLSearchParams,
  btoa: (text) => HostBuffer.from(String(text), 'binary').toString('base64'),
  atob: (text) => HostBuffer.from(String(text), 'base64').toString('binary'),
  AbortController: HostAbortController,
}

function finishStartup(error) {
  if (error) {
    post({ type: 'init-error', error: errorText(error) })
    return
  }
  if (typeof requestHandler !== 'function') {
    post({ type: 'init-error', error: 'script did not register an lx request handler' })
    return
  }
  const declared = sourceInfo(initPayload && initPayload.sources)
  if (!declared) {
    post({ type: 'init-error', error: 'script did not report lx inited sources' })
    return
  }
  if (!post({ type: 'ready', declared })) {
    post({ type: 'init-error', error: 'failed to report ready to the server' })
  }
}

try {
  vm.createContext(sandbox, {
    name: SOURCE_FILE,
    codeGeneration: { strings: false, wasm: false },
  })
  vm.runInContext(SOURCE_CODE, sandbox, {
    filename: SOURCE_FILE,
    timeout: STARTUP_TIMEOUT,
    displayErrors: true,
  })
  finishStartup(null)
} catch (error) {
  finishStartup(error)
}
