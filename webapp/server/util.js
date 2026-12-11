'use strict'

const crypto = require('node:crypto')
const dns = require('node:dns').promises
const http = require('node:http')
const https = require('node:https')
const net = require('node:net')
const { Readable } = require('node:stream')
const { URL } = require('node:url')

const ALLOW_PRIVATE = process.env.KOYZE_ALLOW_PRIVATE === '1'

function isPrivateIpv4Octets(a, b, c) {
  if (a === 0 || a === 10 || a === 127) return true
  if (a === 169 && b === 254) return true
  if (a === 172 && b >= 16 && b <= 31) return true
  if (a === 192 && b === 168) return true
  if (a === 192 && b === 0 && (c === 0 || c === 2)) return true
  if (a === 100 && b >= 64 && b <= 127) return true
  if (a === 198 && (b === 18 || b === 19)) return true
  if (a === 198 && b === 51 && c === 100) return true
  if (a === 203 && b === 0 && c === 113) return true
  if (a >= 224) return true
  return false
}

function parseIpv6Hextets(raw) {
  let addr = raw.split('%')[0].toLowerCase()
  const lastColon = addr.lastIndexOf(':')
  if (lastColon >= 0 && addr.slice(lastColon + 1).includes('.')) {
    const v4 = addr.slice(lastColon + 1).split('.').map(Number)
    if (v4.length !== 4 || v4.some((n) => !Number.isInteger(n) || n < 0 || n > 255)) {
      return null
    }
    const hi = ((v4[0] << 8) | v4[1]).toString(16)
    const lo = ((v4[2] << 8) | v4[3]).toString(16)
    addr = addr.slice(0, lastColon + 1) + hi + ':' + lo
  }
  const halves = addr.split('::')
  if (halves.length > 2) return null
  const left = halves[0] ? halves[0].split(':') : []
  const right = halves.length === 2 && halves[1] ? halves[1].split(':') : []
  const missing = halves.length === 2 ? 8 - (left.length + right.length) : 0
  if (missing < 0 || (halves.length === 1 && left.length !== 8)) return null
  const parts = [...left, ...Array(missing).fill('0'), ...right]
  if (parts.length !== 8) return null
  const out = []
  for (const part of parts) {
    if (!/^[0-9a-f]{1,4}$/.test(part)) return null
    out.push(Number.parseInt(part, 16))
  }
  return out
}

function isPrivateIp(ip) {
  const value = String(ip || '').trim().replace(/^\[|\]$/g, '').split('%')[0].toLowerCase()
  const v4Parts = value.split('.').map(Number)
  if (v4Parts.length === 4 && v4Parts.every((n) => Number.isInteger(n) && n >= 0 && n <= 255)) {
    return isPrivateIpv4Octets(v4Parts[0], v4Parts[1], v4Parts[2])
  }
  const hextets = parseIpv6Hextets(value)
  if (!hextets) return false
  const allZeroPrefix5 = hextets[0] === 0 && hextets[1] === 0 && hextets[2] === 0 && hextets[3] === 0 && hextets[4] === 0
  // ::/128, ::1/128, ::/96 (IPv4-compatible)
  if (allZeroPrefix5 && hextets[5] === 0) {
    if (hextets[6] === 0 && (hextets[7] === 0 || hextets[7] === 1)) return true
    return isPrivateIpv4Octets((hextets[6] >> 8) & 0xff, hextets[6] & 0xff, (hextets[7] >> 8) & 0xff)
  }
  // ::ffff:0:0/96 (IPv4-mapped, dotted-quad or hex)
  if (allZeroPrefix5 && hextets[5] === 0xffff) {
    return isPrivateIpv4Octets((hextets[6] >> 8) & 0xff, hextets[6] & 0xff, (hextets[7] >> 8) & 0xff)
  }
  // NAT64 64:ff9b::/96 & 64:ff9b:1::/48
  if (hextets[0] === 0x0064 && hextets[1] === 0xff9b) {
    if (hextets[2] === 1) return true
    if (hextets[2] === 0 && hextets[3] === 0 && hextets[4] === 0 && hextets[5] === 0) return true
  }
  // 100::/64 discard-only
  if (hextets[0] === 0x0100 && hextets[1] === 0 && hextets[2] === 0 && hextets[3] === 0) return true
  // 2001::/32 Teredo & 2001:db8::/32 documentation
  if (hextets[0] === 0x2001 && (hextets[1] === 0 || hextets[1] === 0x0db8)) return true
  // 2002::/16 6to4
  if (hextets[0] === 0x2002) return true
  // fc00::/7 ULA, fe80::/10 link-local, ff00::/8 multicast
  if ((hextets[0] & 0xfe00) === 0xfc00) return true
  if ((hextets[0] & 0xffc0) === 0xfe80) return true
  if ((hextets[0] & 0xff00) === 0xff00) return true
  return false
}

// 音源脚本可以请求任意 URL，所以每一跳都要重新做 DNS 校验。
// 只放行 http/https、公网地址，避免脚本被拿来探测家庭内网。
async function assertPublicUrl(raw) {
  let parsed
  try {
    parsed = new URL(String(raw))
  } catch (_) {
    throw new Error('invalid url')
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    throw new Error('unsupported protocol: ' + parsed.protocol)
  }
  if (parsed.username || parsed.password) throw new Error('url credentials are not allowed')
  const host = parsed.hostname.replace(/^\[|\]$/g, '')
  let addresses
  if (net.isIP(host)) {
    if (!ALLOW_PRIVATE && isPrivateIp(host)) {
      throw new Error('private or loopback target is blocked: ' + parsed.hostname)
    }
    addresses = [{ address: host, family: net.isIP(host) }]
  } else {
    try {
      addresses = await dns.lookup(host, { all: true })
    } catch (_) {
      throw new Error('dns lookup failed: ' + parsed.hostname)
    }
    if (!addresses.length || (!ALLOW_PRIVATE && addresses.some((entry) => isPrivateIp(entry.address)))) {
      throw new Error('private or loopback target is blocked: ' + parsed.hostname)
    }
  }
  return { parsed, addresses }
}

const FORBIDDEN_HEADERS = new Set([
  'host', 'content-length', 'connection', 'transfer-encoding',
  'accept-encoding', 'upgrade', 'proxy-authorization',
])

function normalizeHeaders(input) {
  const out = {}
  for (const [key, value] of Object.entries(input || {})) {
    const lower = key.toLowerCase()
    if (FORBIDDEN_HEADERS.has(lower)) continue
    if (value === undefined || value === null) continue
    out[key] = String(value)
  }
  return out
}

function pinnedRequest(parsed, addresses, { method, headers, body, remainingMs }) {
  return new Promise((resolve, reject) => {
    const transport = parsed.protocol === 'https:' ? https : http
    const pinned = addresses[0]
    const cleanHost = parsed.hostname.replace(/^\[|\]$/g, '')
    const reqOptions = {
      protocol: parsed.protocol,
      hostname: cleanHost,
      port: parsed.port || (parsed.protocol === 'https:' ? 443 : 80),
      path: parsed.pathname + parsed.search,
      method,
      headers,
      lookup: (_hostname, opts, cb) => {
        if (typeof opts === 'function') {
          opts(null, pinned.address, pinned.family)
        } else if (opts && opts.all) {
          cb(null, addresses)
        } else {
          cb(null, pinned.address, pinned.family)
        }
      },
    }
    if (parsed.protocol === 'https:' && !net.isIP(cleanHost)) {
      reqOptions.servername = cleanHost
    }
    let settled = false
    const timer = setTimeout(() => {
      if (settled) return
      settled = true
      req.destroy(new Error('upstream request timed out'))
      reject(new Error('upstream request timed out'))
    }, Math.max(1, remainingMs))
    timer.unref?.()

    const req = transport.request(reqOptions, (res) => {
      if (settled) {
        res.destroy()
        return
      }
      settled = true
      clearTimeout(timer)
      // 头到达后不再有整体限时：上游可以无限期挂住响应体（慢速拖流），
      // 占着 socket 与内存。加一个空闲看门狗：数据流只要还在推进就
      // 续期，彻底停住才掐断。
      const idleTimeout = Math.max(5000, Math.min(remainingMs, 30000))
      let watchdog = setTimeout(destroyStream, idleTimeout)
      watchdog.unref?.()
      function destroyStream() {
        if (!res.destroyed && !res.readableEnded) {
          res.destroy(new Error('upstream response body stalled'))
        }
      }
      res.on('data', () => {
        clearTimeout(watchdog)
        watchdog = setTimeout(destroyStream, idleTimeout)
        watchdog.unref?.()
      })
      res.on('end', () => clearTimeout(watchdog))
      res.on('error', () => clearTimeout(watchdog))
      res.on('close', () => clearTimeout(watchdog))
      const responseHeaders = new Headers()
      for (const [key, val] of Object.entries(res.headers)) {
        if (Array.isArray(val)) {
          for (const item of val) responseHeaders.append(key, item)
        } else if (val !== undefined) {
          responseHeaders.set(key, String(val))
        }
      }
      const webBody = Readable.toWeb(res)
      const response = new Response(webBody, {
        status: res.statusCode || 502,
        statusText: res.statusMessage || '',
        headers: responseHeaders,
      })
      resolve({ response, rawStream: res })
    })
    req.on('error', (error) => {
      if (settled) return
      settled = true
      clearTimeout(timer)
      reject(error)
    })
    if (body !== undefined && body !== null) {
      req.write(body)
    }
    req.end()
  })
}

const REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308])

// 手动跟随重定向，逐跳校验并将已校验 IP 钉死到连接，防止 DNS Rebinding 与 302 探测内网。
async function safeFetch(rawUrl, options = {}) {
  const timeout = Number(options.timeout) > 0 ? Number(options.timeout) : 15000
  const deadline = Date.now() + timeout
  let current = String(rawUrl)
  let method = String(options.method || 'GET').toUpperCase()
  let body = options.body
  const origin = new URL(current).origin
  for (let hop = 0; hop < 4; hop++) {
    const remainingMs = deadline - Date.now()
    if (remainingMs <= 0) throw new Error('upstream request timed out')
    const { parsed, addresses } = await assertPublicUrl(current)
    const headers = normalizeHeaders(options.headers)
    if (parsed.origin !== origin) {
      for (const name of Object.keys(headers)) {
        if (!['user-agent', 'accept', 'range', 'if-range', 'content-type'].includes(name.toLowerCase())) {
          delete headers[name]
        }
      }
    }
    if (method === 'GET' || method === 'HEAD') {
      body = undefined
    }
    const { response, rawStream } = await pinnedRequest(parsed, addresses, {
      method,
      headers,
      body,
      remainingMs,
    })
    if (options.followRedirects !== false && REDIRECT_STATUSES.has(response.status) &&
        response.headers.get('location')) {
      const next = new URL(response.headers.get('location'), current).toString()
      rawStream.destroy()
      await response.body?.cancel().catch(() => {})
      const nextOrigin = new URL(next).origin
      if (response.status === 301 || response.status === 302 || response.status === 303) {
        method = 'GET'
        body = undefined
        for (const name of Object.keys(headers)) {
          if (name.toLowerCase() === 'content-type') delete headers[name]
        }
      } else if (nextOrigin !== parsed.origin && body != null) {
        throw new Error('cross-origin body redirect blocked')
      }
      current = next
      continue
    }
    return { response, finalUrl: current }
  }
  throw new Error('too many redirects')
}

function md5(text) {
  return crypto.createHash('md5').update(String(text), 'utf8').digest('hex')
}

function sendJson(res, status, payload) {
  const body = Buffer.from(JSON.stringify(payload), 'utf8')
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': body.length,
    'Cache-Control': 'no-store',
  })
  res.end(body)
}

function readJson(req, limit = 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = []
    let size = 0
    req.on('data', (chunk) => {
      size += chunk.length
      if (size > limit) {
        reject(new Error('request body too large'))
        req.destroy()
        return
      }
      chunks.push(chunk)
    })
    req.on('end', () => {
      const raw = Buffer.concat(chunks).toString('utf8')
      if (!raw) return resolve({})
      try {
        resolve(JSON.parse(raw))
      } catch (_) {
        reject(new Error('invalid json body'))
      }
    })
    req.on('error', reject)
  })
}

function readBody(req, limit = 4 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = []
    let size = 0
    req.on('data', (chunk) => {
      size += chunk.length
      if (size > limit) {
        reject(new Error('request body too large'))
        req.destroy()
        return
      }
      chunks.push(chunk)
    })
    req.on('end', () => resolve(Buffer.concat(chunks)))
    req.on('error', reject)
  })
}

// fetch 会自动解压，不能只信 content-length；必须按实际读到的字节数截断。
async function readLimitedBuffer(response, limit) {
  if (!response.body) return Buffer.alloc(0)
  const declared = Number(response.headers.get('content-length') || 0)
  if (declared > limit) {
    await response.body.cancel().catch(() => {})
    throw new Error('upstream response too large')
  }
  const reader = response.body.getReader()
  const chunks = []
  let total = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    total += value.byteLength
    if (total > limit) {
      await reader.cancel().catch(() => {})
      throw new Error('upstream response too large')
    }
    chunks.push(Buffer.from(value))
  }
  return Buffer.concat(chunks)
}

async function readLimitedBody(response, limit) {
  return (await readLimitedBuffer(response, limit)).toString('utf8')
}

function log(...args) {
  const ts = new Date().toISOString()
  console.log('[' + ts + ']', ...args)
}

module.exports = {
  ALLOW_PRIVATE,
  assertPublicUrl,
  safeFetch,
  normalizeHeaders,
  md5,
  sendJson,
  readJson,
  readBody,
  readLimitedBuffer,
  readLimitedBody,
  log,
}
