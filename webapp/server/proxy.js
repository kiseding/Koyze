'use strict'

const { Readable } = require('node:stream')
const { safeFetch, normalizeHeaders, readBody, readLimitedBuffer, log } = require('./util')

const UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36'

const MAX_PROXY_REQUEST_BYTES = 4 * 1024 * 1024
const MAX_PROXY_RESPONSE_BYTES = 16 * 1024 * 1024

const RELAYED_HEADERS = ['user-agent', 'referer', 'origin', 'cookie', 'authorization']
const ALLOWED_FORWARDED_HEADERS = new Set([
  'accept',
  'accept-language',
  'content-type',
  'range',
  'if-range',
  'depth',
])

function proxyHeaders(req, target) {
  const normalized = normalizeHeaders(req.headers)
  const headers = {}
  for (const [name, value] of Object.entries(normalized)) {
    if (ALLOWED_FORWARDED_HEADERS.has(name.toLowerCase())) {
      headers[name] = value
    }
  }
  // Use only explicitly relayed values for these names. Browser cookies,
  // SSO proxy headers, origins, and the Web console's own credentials stay local.
  for (const name of RELAYED_HEADERS) {
    const value = req.headers['x-koyze-upstream-' + name]
    if (typeof value === 'string' && value.length > 0) headers[name] = value
  }
  headers['user-agent'] ??= UA
  headers.referer ??= target.origin + '/'
  return headers
}

async function stream(req, res, rawUrl, { userAgent, referer } = {}) {
  const parsed = new URL(String(rawUrl))
  const headers = {
    'User-Agent': req.headers['x-koyze-upstream-user-agent'] || userAgent || UA,
    Referer: req.headers['x-koyze-upstream-referer'] || referer || parsed.origin + '/',
    Accept: '*/*',
  }
  if (req.headers['x-koyze-upstream-authorization']) {
    headers.Authorization = req.headers['x-koyze-upstream-authorization']
  }

  // 浏览器拖动进度条会带 Range，必须原样转发才能拿到 206。
  if (req.headers.range) headers.Range = String(req.headers.range)
  if (req.headers['if-range']) headers['If-Range'] = String(req.headers['if-range'])

  const { response, finalUrl } = await safeFetch(String(rawUrl), {
    method: req.method === 'HEAD' ? 'HEAD' : 'GET',
    headers,
    timeout: 20000,
  })

  const out = {
    'Content-Type': response.headers.get('content-type') || 'application/octet-stream',
    'Accept-Ranges': response.headers.get('accept-ranges') || 'bytes',
    'Cache-Control': headers.Authorization ? 'no-store' : 'private, max-age=3600',
    'Content-Security-Policy': 'sandbox',
    'X-Content-Type-Options': 'nosniff',
  }
  for (const key of ['content-length', 'content-range', 'etag', 'last-modified']) {
    const value = response.headers.get(key)
    if (value) out[key] = value
  }

  res.writeHead(response.status, out)
  if (req.method === 'HEAD' || !response.body) {
    res.end()
    return
  }

  const nodeStream = Readable.fromWeb(response.body)
  nodeStream.on('error', (error) => {
    log('stream error', finalUrl, '-', error.message)
    if (!res.headersSent) res.writeHead(502)
    res.end()
  })
  req.on('close', () => nodeStream.destroy())
  nodeStream.pipe(res)
}

async function proxyApi(req, res, rawUrl, manualRedirect = false) {
  const parsed = new URL(String(rawUrl))
  const headers = proxyHeaders(req, parsed)

  let body
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    body = await readBody(req, MAX_PROXY_REQUEST_BYTES)
  }

  const { response } = await safeFetch(String(rawUrl), {
    method: req.method,
    headers,
    body: body && body.length ? body : undefined,
    timeout: 20000,
    followRedirects: !manualRedirect,
  })

  const buffer = await readLimitedBuffer(response, MAX_PROXY_RESPONSE_BYTES)
  const out = {
    'Content-Type': response.headers.get('content-type') || 'application/octet-stream',
    'Cache-Control': 'no-store',
    'Content-Security-Policy': 'sandbox',
    'X-Content-Type-Options': 'nosniff',
    'X-Koyze-Proxy-Status': String(response.status),
  }
  // Relayed headers cannot change the same-origin response's behavior.
  for (const [name, value] of response.headers) {
    if (name === 'set-cookie' || name === 'set-cookie2') continue
    out['X-Koyze-Upstream-' + name] = value
  }
  res.writeHead(200, out)
  res.end(buffer)
}

module.exports = { stream, proxyApi }
