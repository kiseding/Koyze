'use strict'

const fs = require('node:fs')
const path = require('node:path')
const { Worker } = require('node:worker_threads')
const { safeFetch, readLimitedBody, log } = require('./util')

const EVENT_NAMES = {
  request: 'request',
  inited: 'inited',
  updateLog: 'updateLog',
  updateStatus: 'updateStatus',
  updateAlert: 'updateAlert',
}

const SOURCES_DIR = process.env.KOYZE_SOURCES_DIR ||
  path.join(__dirname, '..', 'sources')

// 用户在界面里导入的音源脚本落在这里，容器重启后仍然可用。
// 内置脚本在 sources/（镜像里），用户脚本在 data/user-sources/（挂卷）。
const USER_SOURCES_DIR = process.env.KOYZE_USER_SOURCES_DIR ||
  path.join(__dirname, '..', 'data', 'user-sources')

const WORKER_PATH = path.join(__dirname, 'source-worker.js')
const HANDLER_TIMEOUT = 30000
const STARTUP_TIMEOUT = 15000
const MAX_SCRIPT_RESPONSE_BYTES = 8 * 1024 * 1024
const MAX_PENDING_INVOKES = 32
const WORKER_LIMITS = {
  maxOldGenerationSizeMb: 256,
  maxYoungGenerationSizeMb: 32,
  stackSizeMb: 4,
}

const RESERVED_PLATFORMS = new Set(['__proto__', 'constructor', 'prototype'])

function errorText(error) {
  if (!error) return 'unknown error'
  if (typeof error === 'string') return error
  if (typeof error.message === 'string') return error.message
  return String(error)
}

function sanitizeDeclared(input) {
  if (!input || typeof input !== 'object') return null
  const out = {}
  for (const [key, info] of Object.entries(input)) {
    if (!key || key.length > 256) continue
    if (RESERVED_PLATFORMS.has(key)) continue
    if (!info || typeof info !== 'object') continue
    out[key] = info
  }
  return Object.keys(out).length ? out : null
}

class SourceRuntime {
  constructor() {
    // 顺序即优先级：内置在前、用户在后，后者覆盖前者的同名平台。
    this.scripts = []
    this.handlers = new Map()
    this.registry = {}
  }

  async load() {
    await this._stopAll()
    this.scripts = []
    this.handlers.clear()
    this.registry = {}

    if (fs.existsSync(SOURCES_DIR)) {
      const files = fs.readdirSync(SOURCES_DIR)
        .filter((name) => name.toLowerCase().endsWith('.js'))
        .sort()
      for (const file of files) {
        const full = path.join(SOURCES_DIR, file)
        try {
          this.scripts.push(await this._createEntry(file, fs.readFileSync(full, 'utf8')))
        } catch (error) {
          log('failed to load source', file, '-', errorText(error))
        }
      }
    } else {
      log('sources dir not found:', SOURCES_DIR)
    }

    await this._loadUserSources()
    this._rebuild()
    log('loaded', this.scripts.length, 'source script(s),',
      Object.keys(this.registry).length, 'platform(s)')
    return this.summary()
  }

  /// 让 worker 执行脚本顶层代码，等它上报 inited sources 后返回 entry。
  /// 顶层死循环由 worker 内的 vm 超时挡住，异步初始化卡住则由这里兜底。
  async _createEntry(file, code, extra) {
    const entry = {
      file,
      code,
      declared: null,
      worker: null,
      spawning: null,
      pending: new Map(),
      nextInvokeId: 1,
    }
    if (extra) Object.assign(entry, extra)
    await this._spawn(entry)
    log('source ready:', file, '->', Object.keys(entry.declared).join(', '))
    return entry
  }

  _spawn(entry) {
    const worker = new Worker(WORKER_PATH, {
      workerData: { file: entry.file, code: entry.code },
      env: {},
      execArgv: [],
      resourceLimits: WORKER_LIMITS,
    })
    entry.worker = worker

    let settled = false
    let resolveReady
    let rejectReady
    const ready = new Promise((resolve, reject) => {
      resolveReady = resolve
      rejectReady = reject
    })
    const startupTimer = setTimeout(() => {
      if (settled) return
      settled = true
      rejectReady(new Error('source startup timed out'))
    }, STARTUP_TIMEOUT)
    startupTimer.unref?.()

    const settle = (fn, value) => {
      if (settled) return
      settled = true
      clearTimeout(startupTimer)
      fn(value)
    }

    worker.on('message', (message) => {
      if (!message || typeof message !== 'object') return
      switch (message.type) {
        case 'ready': {
          const declared = sanitizeDeclared(message.declared)
          if (!declared) {
            settle(rejectReady, new Error('script reported invalid sources'))
            worker.terminate().catch(() => {})
            return
          }
          entry.declared = declared
          settle(resolveReady)
          break
        }
        case 'init-error':
          settle(rejectReady, new Error(String(message.error || 'source init failed')))
          break
        case 'request':
          this._handleRequest(entry, message, worker)
          break
        case 'invoke-result':
          this._finishInvoke(entry, message)
          break
        case 'script-error':
          log('[' + entry.file + '] uncaught:', String(message.error || 'unknown error'))
          break
        default:
          break
      }
    })

    worker.on('error', (error) => {
      settle(rejectReady, error)
      this._rejectPending(entry, new Error('source worker error: ' + errorText(error)))
    })

    worker.on('exit', (code) => {
      if (entry.worker === worker) {
        entry.worker = null
        this._rejectPending(entry, new Error('source worker exited'))
      }
      settle(rejectReady, new Error('source worker exited during startup (code ' + code + ')'))
    })

    return ready.catch(async (error) => {
      if (entry.worker === worker) entry.worker = null
      await worker.terminate().catch(() => {})
      throw error
    })
  }

  async _handleRequest(entry, message, worker) {
    const reply = (payload) => {
      // 旧 worker 的迟到响应不能按 id 串到重启后的新 worker 上。
      if (entry.worker !== worker) return
      try {
        worker.postMessage(Object.assign({ type: 'request-result', id: message.id }, payload))
      } catch (error) {
        log('failed to reply to source request:', errorText(error))
      }
    }

    try {
      const options = message.options && typeof message.options === 'object'
        ? message.options
        : {}
      const headers = Object.assign({}, options.headers)
      let body = options.body

      // Koyze / LX 引擎约定：body 传对象时由引擎按 JSON 编码。
      if (body != null && typeof body === 'object' &&
          !(body instanceof ArrayBuffer) && !ArrayBuffer.isView(body)) {
        body = JSON.stringify(body)
        if (!Object.keys(headers).some((name) => name.toLowerCase() === 'content-type')) {
          headers['Content-Type'] = 'application/json'
        }
      } else if (typeof body === 'string') {
        body = Buffer.from(body, 'utf8')
      } else if (ArrayBuffer.isView(body)) {
        body = Buffer.from(body.buffer, body.byteOffset, body.byteLength)
      } else if (body instanceof ArrayBuffer) {
        body = Buffer.from(body)
      }

      const timeout = Number(options.timeout) > 0
        ? Math.min(Math.max(Number(options.timeout), 1000), 60000)
        : 15000
      const { response } = await safeFetch(String(message.url || ''), {
        method: String(options.method || 'GET').toUpperCase(),
        headers,
        body,
        timeout,
      })
      const text = await readLimitedBody(response, MAX_SCRIPT_RESPONSE_BYTES)
      reply({
        ok: true,
        response: {
          statusCode: response.status,
          headers: Object.fromEntries(response.headers.entries()),
          body: text,
        },
      })
    } catch (error) {
      reply({ ok: false, error: errorText(error) })
    }
  }

  _finishInvoke(entry, message) {
    const pending = entry.pending.get(message.id)
    if (!pending) return
    entry.pending.delete(message.id)
    clearTimeout(pending.timer)
    if (message.ok) pending.resolve(message.result == null ? null : message.result)
    else pending.reject(new Error(String(message.error || 'source handler failed')))
  }

  _rejectPending(entry, error) {
    for (const [id, pending] of entry.pending) {
      entry.pending.delete(id)
      clearTimeout(pending.timer)
      pending.reject(error)
    }
  }

  _killWorker(entry, reason) {
    const worker = entry.worker
    if (entry.worker === worker) entry.worker = null
    this._rejectPending(entry, new Error(reason))
    if (worker) worker.terminate().catch(() => {})
  }

  async _stopEntry(entry) {
    const worker = entry.worker
    entry.worker = null
    this._rejectPending(entry, new Error('source unloaded'))
    if (worker) await worker.terminate().catch(() => {})
  }

  async _stopAll() {
    const entries = this.scripts.slice()
    this.scripts = []
    this.handlers.clear()
    this.registry = {}
    for (const entry of entries) {
      await this._stopEntry(entry)
    }
  }

  /// 重算 platform -> entry 映射。后出现的脚本覆盖前者。
  _rebuild() {
    this.handlers.clear()
    this.registry = {}
    for (const entry of this.scripts) {
      for (const [source, info] of Object.entries(entry.declared || {})) {
        if (RESERVED_PLATFORMS.has(source)) continue
        this.registry[source] = info
        this.handlers.set(source, entry)
      }
    }
  }

  /// 注册用户导入的脚本（界面里「导入音源」）。
  /// 同一个 id 重复导入会替换旧脚本，因此改脚本后重新导入即可生效。
  async register(id, name, code) {
    const key = String(id || '').trim()
    if (!key) throw new Error('source id is required')
    const script = String(code || '')
    if (!script.trim()) throw new Error('script is empty')

    const entry = await this._createEntry(
      'user:' + key,
      script,
      { userId: key, name: String(name || key) },
    )

    const previous = this.scripts.filter((item) => item.userId === key)
    this.scripts = this.scripts.filter((item) => item.userId !== key)
    this.scripts.push(entry)
    this._rebuild()
    for (const old of previous) await this._stopEntry(old)

    this._persistUserSource(key, String(name || key), script)

    const summary = this.summary()
    return {
      ok: true,
      id: key,
      name: String(name || key),
      platforms: Object.keys(entry.declared),
      sources: summary.sources,
      userSources: summary.userSources,
    }
  }

  async unregister(id) {
    const key = String(id || '').trim()
    const targets = this.scripts.filter((item) => item.userId === key)
    if (!targets.length) return { ok: false, error: 'not found' }
    this.scripts = this.scripts.filter((item) => item.userId !== key)
    this._rebuild()
    for (const entry of targets) await this._stopEntry(entry)
    this._writeUserIndex(this._readUserIndex().filter((item) => item.id !== key))
    try {
      fs.unlinkSync(path.join(USER_SOURCES_DIR, this._userFileName(key)))
    } catch (_) { /* 文件不存在时忽略 */ }
    return { ok: true, ...this.summary() }
  }

  _userFileName(id) {
    return String(id).replace(/[^A-Za-z0-9_-]/g, '_') + '.js'
  }

  _indexPath() {
    return path.join(USER_SOURCES_DIR, 'index.json')
  }

  _readUserIndex() {
    try {
      const list = JSON.parse(fs.readFileSync(this._indexPath(), 'utf8'))
      return Array.isArray(list)
        ? list.filter((item) => item && item.id)
        : []
    } catch (_) {
      return []
    }
  }

  _writeUserIndex(list) {
    try {
      fs.mkdirSync(USER_SOURCES_DIR, { recursive: true })
      fs.writeFileSync(this._indexPath(), JSON.stringify(list, null, 2), 'utf8')
    } catch (error) {
      log('failed to persist user source index:', errorText(error))
    }
  }

  _persistUserSource(id, name, code) {
    try {
      fs.mkdirSync(USER_SOURCES_DIR, { recursive: true })
      fs.writeFileSync(
        path.join(USER_SOURCES_DIR, this._userFileName(id)),
        code,
        'utf8',
      )
      const index = this._readUserIndex().filter((item) => item.id !== id)
      index.push({ id, name })
      this._writeUserIndex(index)
    } catch (error) {
      log('failed to persist user source:', errorText(error))
    }
  }

  async _loadUserSources() {
    for (const item of this._readUserIndex()) {
      const file = path.join(USER_SOURCES_DIR, this._userFileName(item.id))
      if (!fs.existsSync(file)) continue
      try {
        this.scripts.push(await this._createEntry(
          'user:' + item.id,
          fs.readFileSync(file, 'utf8'),
          { userId: item.id, name: item.name || item.id },
        ))
      } catch (error) {
        log('failed to restore user source', item.id, '-', errorText(error))
      }
    }
  }

  summary() {
    return {
      scripts: this.scripts.map((item) => item.file),
      sources: this.registry,
      userSources: this.scripts
        .filter((item) => item.userId)
        .map((item) => ({
          id: item.userId,
          name: item.name,
          platforms: Object.keys(item.declared || {}),
        })),
    }
  }

  has(source) {
    return this.handlers.has(String(source || ''))
  }

  async invoke(source, action, info) {
    const key = String(source || '')
    const entry = this.handlers.get(key)
    if (!entry) throw new Error('no source script registered for "' + key + '"')

    if (!entry.worker) {
      // 上一次调用超时/崩溃后 worker 已被终止；这里重跑脚本顶层再试。
      // 并发 invoke 共享同一次重启，避免 spawn 出两个 worker。
      if (!entry.spawning) {
        entry.spawning = this._spawn(entry)
          .catch((error) => {
            throw new Error('source worker unavailable: ' + errorText(error))
          })
          .finally(() => { entry.spawning = null })
      }
      await entry.spawning
    }
    const worker = entry.worker
    if (!worker) throw new Error('source worker unavailable')

    // 同一脚本的并发调用也设上限，避免客户端无限堆请求把 worker 打满。
    if (entry.pending.size >= MAX_PENDING_INVOKES) {
      throw new Error('too many pending calls for this source')
    }

    const id = entry.nextInvokeId++
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this._killWorker(entry, 'source handler timed out')
        reject(new Error('source handler timed out'))
      }, HANDLER_TIMEOUT)
      timer.unref?.()
      entry.pending.set(id, {
        resolve: (value) => {
          clearTimeout(timer)
          resolve(value)
        },
        reject: (error) => {
          clearTimeout(timer)
          reject(error)
        },
      })
      try {
        worker.postMessage({
          type: 'invoke',
          id,
          action: String(action || ''),
          source: key,
          info,
        })
      } catch (error) {
        entry.pending.delete(id)
        clearTimeout(timer)
        reject(error)
      }
    })
  }
}

module.exports = { SourceRuntime }
