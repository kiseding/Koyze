/**
 * Shared types and utilities
 */

// AbortSignal.timeout polyfill for environments that ship AbortSignal
// but not the .timeout() static (Node < 17.3, older V8). Cloudflare
// Workers' V8 supports it natively, but local wrangler dev / unit tests
// against older Node may not. Idempotent: skipped when present.
if(typeof AbortSignal!=='undefined' && typeof AbortSignal.timeout!=='function'){
  // eslint-disable-next-line no-extend-native
  AbortSignal.timeout = function timeout(ms: number): AbortSignal {
    const ac = new AbortController();
    setTimeout(() => ac.abort(), ms);
    return ac.signal;
  };
}

/** Bindings for the slim cloud API used by the iOS app Sync screen. */
export interface Env {
  DB: D1Database;
  CACHE: KVNamespace;
  RATE_LIMITER: DurableObjectNamespace;
  /** Bootstrap admin (wrangler secret / GitHub Actions). */
  ADMIN_USERNAME?: string;
  ADMIN_PASSWORD?: string;
  /** Optional legacy gate; unset = disabled. */
  PLAYER_PASSWORD?: string;
  /** Optional Netease import via TinyAPI when set. */
}

export function jsonResponse(data: unknown, status = 200, extraHeaders?: HeadersInit): Response {
  // charset=utf-8 is required so non-ASCII characters in error messages
  // (Chinese / emoji / accented Latin) survive the browser's strict-mode
  // JSON parsing without the SyntaxError fallback that fires when
  // Content-Type lacks a charset and the browser guesses Latin-1 / GBK
  // for non-ASCII bytes.
  const headers = new Headers(extraHeaders);
  headers.set('Content-Type', 'application/json; charset=utf-8');
  return new Response(JSON.stringify(data), { status, headers });
}

export interface ErrorContext {
  requestId: string;
  method: string;
  path: string;
}

export function internalServerError(error: unknown, context: ErrorContext): Response {
  console.error({
    event: 'unhandled_request_error',
    ...context,
    error: error instanceof Error ? error.message : String(error),
    stack: error instanceof Error ? error.stack : undefined,
  });
  return jsonResponse(
    { error: '服务器错误', requestId: context.requestId },
    500,
    { 'X-Request-ID': context.requestId },
  );
}

export function requireJsonContentType(request: Request): Response | null {
  const ct = request.headers.get('Content-Type') || '';
  if (!/^application\/json\b/i.test(ct.trim())) {
    return jsonResponse({ error: 'Content-Type must be application/json' }, 400);
  }
  return null;
}

/** Parse a JSON request body into a non-null object, returning a 400 on invalid input. */
const MAX_JSON_BODY_BYTES = 256 * 1024;

/**
 * Sync payloads carry custom-source scripts, which the client allows up to
 * 2 MiB. Events also land in D1 (`sync_events.payload`), and D1 caps a single
 * row at 2 MB, so this is the ceiling that actually holds end to end.
 * Other endpoints keep the 256 KiB default.
 */
export const MAX_SYNC_BODY_BYTES = 2 * 1024 * 1024;

/**
 * The full-state endpoint uploads every custom source in one body, so it needs
 * more room than a single event. It only writes to KV (25 MiB per value), never
 * to a D1 row, so this ceiling is the relevant one there.
 */
export const MAX_SYNC_STATE_BODY_BYTES = 16 * 1024 * 1024;

export async function readJsonBody(
  request: Request,
  maxBytes = MAX_JSON_BODY_BYTES,
): Promise<{ body: Record<string, unknown> } | Response> {
  const contentLength = Number(request.headers.get('Content-Length'));
  if (Number.isFinite(contentLength) && contentLength > maxBytes) {
    return jsonResponse({ error: '请求体过大' }, 413);
  }

  // Read the body as a stream and abort as soon as the cap is exceeded.
  // request.arrayBuffer() would buffer the whole body in memory first, so a
  // chunked request with no Content-Length could force a full (potentially
  // huge) allocation before the 413 is ever produced.
  let bytes: Uint8Array;
  try {
    const capped = await readBodyCapped(request, maxBytes);
    if (capped instanceof Response) return capped;
    bytes = capped;
  } catch {
    return jsonResponse({ error: '无效请求' }, 400);
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    return jsonResponse({ error: '无效请求' }, 400);
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
    return jsonResponse({ error: '无效请求' }, 400);
  }
  return { body: parsed as Record<string, unknown> };
}

/** Stream up to maxBytes from the request body, or a 413 once it overflows. */
async function readBodyCapped(request: Request, maxBytes: number): Promise<Uint8Array | Response> {
  const reader = request.body?.getReader();
  if (!reader) return new Uint8Array(0);
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    if (!value) continue;
    total += value.byteLength;
    if (total > maxBytes) {
      // Stop consuming: the runtime tears the connection down once we cancel.
      await reader.cancel().catch(() => {});
      return jsonResponse({ error: '请求体过大' }, 413);
    }
    chunks.push(value);
  }
  const out = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return out;
}

export async function readJsonRequest(
  request: Request,
  maxBytes = MAX_JSON_BODY_BYTES,
): Promise<{ body: Record<string, unknown> } | Response> {
  const contentError = requireJsonContentType(request);
  return contentError ?? readJsonBody(request, maxBytes);
}
