'use strict'

const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const crypto = require('node:crypto')
const { sendJson, readJson, log } = require('./util')
const { SourceRuntime } = require('./lx-runtime')
const { stream, proxyApi } = require('./proxy')

const PORT = Number(process.env.PORT) || 8080
const HOST = process.env.HOST || '0.0.0.0'
const TOKEN = String(process.env.KOYZE_TOKEN || '')
const ALLOW_INSECURE = process.env.KOYZE_ALLOW_INSECURE === '1'
const PUBLIC_DIR = path.join(__dirname, '..', 'public')
const SESSION_SECRET = crypto.randomBytes(32).toString('hex')

function isLoopbackHost(host) {
  const value = String(host || '').toLowerCase().replace(/^\[|\]$/g, '')
  return value === 'localhost' ||
    value === '::1' ||
    value === '0:0:0:0:0:0:0:1' ||
    value === '127.0.0.1' ||
    value.startsWith('127.')
}

// 没有口令又监听公网地址时直接拒绝启动。以前默认 0.0.0.0 + 空口令，
// 等于把音源脚本执行器和同源代理白送给整个网络。
if (!TOKEN && !ALLOW_INSECURE && !isLoopbackHost(HOST)) {
  log('FATAL: KOYZE_TOKEN is empty while HOST=' + HOST +
    ' is not loopback. Set KOYZE_TOKEN, or set KOYZE_ALLOW_INSECURE=1 to opt in to an open server.')
  process.exit(1)
}

function safeEqual(left, right) {
  const a = Buffer.from(String(left), 'utf8')
  const b = Buffer.from(String(right), 'utf8')
  return a.length === b.length && crypto.timingSafeEqual(a, b)
}

// 流注册表：/api/stream 不再接受目标地址直传。客户端先注册
// （POST /api/stream/register）或经由 /api/url 拿到一个不透明 id，
// id→{url, UA, Referer} 的映射只存在服务端，且 30 分钟过期。
// 这样 CDN 地址与防盗链头不会出现在 <audio src>、浏览器历史和
// 访问日志里，拿到旧 id 也无法重放已过期的流。
const STREAM_TTL_MS = 30 * 60 * 1000
const STREAM_MAX_ENTRIES = 2048
const streamRegistry = new Map()

function registerStream(rawTarget, { userAgent, referer } = {}) {
  let parsed
  try {
    parsed = new URL(String(rawTarget))
  } catch (_) {
    return null
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return null
  const now = Date.now()
  for (const [id, entry] of streamRegistry) {
    if (entry.expiresAt <= now) streamRegistry.delete(id)
  }
  while (streamRegistry.size >= STREAM_MAX_ENTRIES) {
    const oldest = streamRegistry.keys().next().value
    if (oldest === undefined) break
    streamRegistry.delete(oldest)
  }
  const id = crypto.randomBytes(16).toString('hex')
  streamRegistry.set(id, {
    url: parsed.toString(),
    userAgent: typeof userAgent === 'string' && userAgent ? userAgent : undefined,
    referer: typeof referer === 'string' && referer ? referer : undefined,
    expiresAt: now + STREAM_TTL_MS,
  })
  return id
}

function takeStream(id) {
  const entry = typeof id === 'string' ? streamRegistry.get(id) : null
  if (!entry) return null
  if (entry.expiresAt <= Date.now()) {
    streamRegistry.delete(id)
    return null
  }
  // 滑动过期：播放 / 拖动进度条持续有请求时条目保持存活，
  // 停止访问的条目 30 分钟后被回收。
  entry.expiresAt = Date.now() + STREAM_TTL_MS
  return entry
}

// 每 IP 速率限制（固定窗口、内存计数）。/api/health 豁免（CI 与容器
// HEALTHCHECK 依赖它，且响应零成本）；媒体路径（register + stream）与
// 其它 API 分桶计数——封面图和进度条拖动让媒体请求量天然高于普通 API。
const RATE_WINDOW_MS = 60 * 1000

function readLimit(name, fallback) {
  const raw = process.env[name]
  if (raw === undefined || raw === '') return fallback
  const value = Number(raw)
  return Number.isFinite(value) && value >= 0 ? Math.floor(value) : fallback
}

const RATE_LIMITS = {
  api: readLimit('KOYZE_RATE_LIMIT_API', 120),
  media: readLimit('KOYZE_RATE_LIMIT_MEDIA', 600),
  auth: readLimit('KOYZE_RATE_LIMIT_AUTH', 10),
}
const rateBuckets = new Map()

function clientIp(req) {
  // 套在反向代理后面时 remoteAddress 是代理的 IP，所有人会共用一个桶。
  // 显式 KOYZE_TRUST_PROXY=1 才信任 X-Forwarded-For 首段（代理必须配置为
  // 覆写该头，否则客户端可以伪造它绕过限制）。
  if (process.env.KOYZE_TRUST_PROXY === '1') {
    const first = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim()
    if (first) return first
  }
  return req.socket?.remoteAddress || 'unknown'
}

function rateLimited(req, res, kind) {
  const limit = RATE_LIMITS[kind]
  if (!(limit > 0)) return false
  const now = Date.now()
  const key = kind + '|' + clientIp(req)
  let bucket = rateBuckets.get(key)
  if (!bucket || bucket.resetAt <= now) {
    bucket = { count: 0, resetAt: now + RATE_WINDOW_MS }
    rateBuckets.set(key, bucket)
  }
  bucket.count += 1
  if (rateBuckets.size > 4096) {
    for (const [bucketKey, entry] of rateBuckets) {
      if (entry.resetAt <= now) rateBuckets.delete(bucketKey)
    }
  }
  if (bucket.count > limit) {
    const retryAfter = Math.max(1, Math.ceil((bucket.resetAt - now) / 1000))
    res.setHeader('Retry-After', String(retryAfter))
    sendJson(res, 429, { error: 'rate limit exceeded, retry later' })
    return true
  }
  return false
}

const runtime = new SourceRuntime()

function sessionValue() {
  return crypto.createHmac('sha256', SESSION_SECRET).update(TOKEN).digest('hex')
}

// 会话 cookie 属性。HTTPS 下必须带 Secure，否则 cookie 可被明文链路截走。
// 判定来源（满足其一即加）：直连 TLS、反向代理传来的 X-Forwarded-Proto、
// 或显式 KOYZE_COOKIE_SECURE=1（容器内套代理、代理没传头时用）。
// 纯 HTTP 回环开发不加：Secure cookie 在 http:// 下会被浏览器丢弃。
function cookieAttributes(req) {
  const forwarded = String(req.headers['x-forwarded-proto'] || '')
    .split(',')[0].trim().toLowerCase()
  const secure = req.socket?.encrypted === true ||
    forwarded === 'https' ||
    process.env.KOYZE_COOKIE_SECURE === '1'
  return '; Path=/; HttpOnly; SameSite=Lax' +
    (secure ? '; Secure' : '') + '; Max-Age=2592000'
}

function cookieToken(req) {
  const raw = req.headers.cookie || ''
  for (const part of raw.split(';')) {
    const index = part.indexOf('=')
    if (index < 0) continue
    if (part.slice(0, index).trim() === 'koyze_session') {
      return part.slice(index + 1).trim()
    }
  }
  return ''
}

function authorized(req) {
  if (!TOKEN) return true
  const header = String(req.headers['x-koyze-token'] || '')
  if (header && safeEqual(header, TOKEN)) return true
  const cookie = cookieToken(req)
  return Boolean(cookie) && safeEqual(cookie, sessionValue())
}

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.json': 'application/json; charset=utf-8',
}

const PLACEHOLDER = Buffer.from(`<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8">
<title>Koyze Web</title><style>body{background:#14161a;color:#e8eaed;font:14px/1.7 sans-serif;
max-width:640px;margin:12vh auto;padding:0 24px}h1{font-size:20px;font-weight:500}
code{background:#242831;padding:2px 6px;border-radius:4px}p{color:#9298a3}</style></head>
<body><h1>服务已启动，但还没有 Web 界面</h1>
<p>后端 API 已可用（<code>/api/health</code>）。界面由现有 Flutter UI 编译而来，
请先在有 Flutter SDK 的机器上执行：</p>
<p><code>./scripts/build-web.sh</code></p>
<p>它会把 <code>build/web</code> 产物复制进 <code>public/</code>，刷新本页即可看到 Koyze 原本的界面。
若用 Docker 部署，先构建再 <code>docker compose up --build</code>。</p></body></html>`, 'utf8')

function sendHtml(res, status, data, cacheControl) {
  res.writeHead(status, {
    'Content-Type': 'text/html; charset=utf-8',
    'Content-Length': data.length,
    'Cache-Control': cacheControl,
    'Referrer-Policy': 'no-referrer',
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
  })
  res.end(data)
}

function serveStatic(res, urlPath) {
  const relative = urlPath === '/' ? 'index.html' : urlPath.replace(/^\/+/, '')
  const full = path.resolve(PUBLIC_DIR, relative)
  if (!full.startsWith(path.resolve(PUBLIC_DIR) + path.sep)) {
    return sendJson(res, 403, { error: 'forbidden' })
  }
  fs.readFile(full, (error, data) => {
    if (error) {
      // go_router 的深层路由刷新时回落到 index.html
      const indexPath = path.join(PUBLIC_DIR, 'index.html')
      if (fs.existsSync(indexPath)) {
        return fs.readFile(indexPath, (indexError, indexData) => {
          if (indexError) return sendHtml(res, 200, PLACEHOLDER, 'no-store')
          sendHtml(res, 200, indexData, 'no-cache')
        })
      }
      return sendHtml(res, 200, PLACEHOLDER, 'no-store')
    }
    res.writeHead(200, {
      'Content-Type': MIME[path.extname(full).toLowerCase()] || 'application/octet-stream',
      'Content-Length': data.length,
      'Cache-Control': 'no-cache',
      'Referrer-Policy': 'no-referrer',
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
    })
    res.end(data)
  })
}

async function normalizeUrlResult(result, mediaHeaders) {
  if (!result) return null
  const direct = typeof result === 'string' ? result : result.url
  if (!direct || typeof direct !== 'string') return null
  const type = typeof result === 'object' && result.type ? result.type : null
  // 目标地址不再进 query：注册到服务端，客户端只拿到不透明 id。
  // <audio> 元素带不了自定义请求头，防盗链需要的 UA / Referer 只能
  // 随注册条目存在服务端。
  const id = registerStream(direct, {
    userAgent: mediaHeaders?.['User-Agent'],
    referer: mediaHeaders?.Referer,
  })
  if (!id) return null
  return { url: '/api/stream?id=' + id, type }
}

async function handleApi(req, res, url) {
  const route = url.pathname

  if (route === '/api/health') {
    const authed = authorized(req)
    // 字段形状保持不变，CI 与客户端都按 scripts/sources 读取；未鉴权时
    // 给空数组，只回答「活着吗」，不泄露脚本名与平台列表。
    return sendJson(res, 200, {
      ok: true,
      version: '5.0.6',
      tokenRequired: Boolean(TOKEN),
      scripts: authed ? runtime.scripts.map((item) => item.file) : [],
      sources: authed ? Object.keys(runtime.registry) : [],
    })
  }

  if (route === '/api/login' && req.method === 'POST') {
    const body = await readJson(req)
    if (!TOKEN) return sendJson(res, 200, { ok: true, tokenRequired: false })
    if (!safeEqual(String(body.token || ''), TOKEN)) {
      return sendJson(res, 401, { error: 'invalid token' })
    }
    const cookie = 'koyze_session=' + sessionValue() + cookieAttributes(req)
    res.setHeader('Set-Cookie', cookie)
    return sendJson(res, 200, { ok: true })
  }

  if (!authorized(req)) {
    return sendJson(res, 401, { error: 'token required' })
  }

  if (route === '/api/sources' && req.method === 'GET') {
    return sendJson(res, 200, runtime.summary())
  }

  // 浏览器没有 QuickJS，用户在 Web 界面里导入的脚本必须交给服务端执行。
  // 客户端每次加载某个音源时把脚本体推过来，服务端编译、注册并落盘。
  if (route === '/api/sources' && req.method === 'POST') {
    const body = await readJson(req, 4 * 1024 * 1024)
    try {
      const result = await runtime.register(body.id, body.name, body.script)
      return sendJson(res, 200, result)
    } catch (error) {
      return sendJson(res, 400, {
        ok: false,
        error: String(error && error.message ? error.message : error),
      })
    }
  }

  if (route === '/api/sources' && req.method === 'DELETE') {
    const result = await runtime.unregister(url.searchParams.get('id'))
    return sendJson(res, result.ok ? 200 : 404, result)
  }

  if (route === '/api/reload' && req.method === 'POST') {
    return sendJson(res, 200, await runtime.load())
  }

  if (route === '/api/url' && req.method === 'POST') {
    const body = await readJson(req)
    const source = String(body.source || '')
    const quality = String(body.quality || '128k')
    if (!body.musicInfo || typeof body.musicInfo !== 'object') {
      return sendJson(res, 400, { error: 'musicInfo is required' })
    }
    const result = await runtime.invoke(source, 'musicUrl', {
      type: quality,
      musicInfo: body.musicInfo,
    })
    // Web 客户端按平台配置算好 UA / Referer 随请求体送来，服务端随流
    // id 一起注册（<audio> 带不了自定义请求头）。
    const normalized = await normalizeUrlResult(result, {
      'User-Agent': body.userAgent,
      'Referer': body.referer,
    })
    if (!normalized) {
      return sendJson(res, 404, {
        error: 'no playable url returned for this quality',
        hint: '该曲目可能受版权或会员限制，或音源脚本未覆盖此平台/档位',
      })
    }
    return sendJson(res, 200, normalized)
  }

  // Web 端统一代理跨域请求。平台接口和请求头由浏览器里的导入配置决定。
  if (route === '/api/proxy' && ['GET', 'POST', 'HEAD', 'PUT', 'DELETE'].includes(req.method)) {
    const target = url.searchParams.get('url')
    if (!target) return sendJson(res, 400, { error: 'url is required' })
    return await proxyApi(req, res, target, url.searchParams.get('redirect') === 'manual')
  }

  // 客户端先把目标地址注册成不透明 id（或由 /api/url 直接返回），
  // 再凭 id 取流。旧的 ?url= 直传模式已移除：目标地址不允许出现在
  // query 里（会进访问日志与浏览器历史）。
  if (route === '/api/stream/register' && req.method === 'POST') {
    const body = await readJson(req)
    const id = registerStream(String(body.url || ''), {
      userAgent: body.userAgent,
      referer: body.referer,
    })
    if (!id) {
      return sendJson(res, 400, {
        error: 'url is required and must be a valid http(s) url',
      })
    }
    return sendJson(res, 200, { id })
  }

  if (route === '/api/stream' && (req.method === 'GET' || req.method === 'HEAD')) {
    const entry = takeStream(url.searchParams.get('id'))
    if (!entry) {
      return sendJson(res, 404, { error: 'unknown or expired stream id' })
    }
    return await stream(req, res, entry.url, {
      userAgent: entry.userAgent,
      referer: entry.referer,
    })
  }

  return sendJson(res, 404, { error: 'unknown route: ' + route })
}

const server = http.createServer(async (req, res) => {
  let url
  try {
    url = new URL(req.url, 'http://localhost')
  } catch (_) {
    return sendJson(res, 400, { error: 'bad request' })
  }

  if (!url.pathname.startsWith('/api/')) {
    // 口令模式：界面本身没有输入口令的地方（登录页是 Koyze 云账号），
    // 所以允许用一次 ?token= 换成会话 cookie，之后整站（含 <audio> 流）都带 cookie。
    if (TOKEN && url.searchParams.has('token')) {
      if (rateLimited(req, res, 'auth')) return
      const queryToken = url.searchParams.get('token')
      if (queryToken && safeEqual(queryToken, TOKEN)) {
        res.writeHead(302, {
          'Set-Cookie': 'koyze_session=' + sessionValue() + cookieAttributes(req),
          Location: '/',
          'Cache-Control': 'no-store',
          'Referrer-Policy': 'no-referrer',
          'X-Content-Type-Options': 'nosniff',
          'X-Frame-Options': 'DENY',
        })
        return res.end()
      }
    }
    return serveStatic(res, url.pathname)
  }

  // 限流放在鉴权之前：撞库和刷接口要在同一层被挡住。/api/health 豁免
  // （CI 与容器健康检查依赖它）。
  if (url.pathname !== '/api/health') {
    const kind = url.pathname === '/api/stream' ||
      url.pathname === '/api/stream/register' ? 'media' : 'api'
    if (rateLimited(req, res, kind)) return
  }

  try {
    await handleApi(req, res, url)
  } catch (error) {
    log('request failed', req.method, url.pathname, '-', error.message)
    if (!res.headersSent) {
      sendJson(res, 502, { error: error.message || 'upstream failed' })
    } else {
      res.end()
    }
  }
})

async function main() {
  await runtime.load()
  server.listen(PORT, HOST, () => {
    log('Koyze Web listening on http://' + HOST + ':' + PORT)
    if (TOKEN) log('token protection: enabled')
    else if (ALLOW_INSECURE) log('WARNING: token protection disabled (KOYZE_ALLOW_INSECURE=1)')
    else log('token protection: disabled on loopback only')
    log('source scripts:', runtime.scripts.length,
      '| platforms:', Object.keys(runtime.registry).join(', ') || 'none')
    if (!runtime.scripts.length) {
      log('WARNING: no source scripts in ./sources - mount your LX script there')
    }
  })
}

main().catch((error) => {
  log('failed to start:', error && error.message ? error.message : error)
  process.exit(1)
})
