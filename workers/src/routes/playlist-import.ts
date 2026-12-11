import { Env, jsonResponse, readJsonRequest } from '../lib/response';
import { requireAuth } from '../utils/auth';
import { RateLimiter, RateLimiterUnavailableError, getClientIP } from '../middleware/rateLimit';
import type { SongInfo } from '../utils/types';
import { writePlaylistAtomically } from '../db/playlist-staging';
import { advanceSyncRevision } from '../db/sync-state';

const IMPORT_IP_MAX = 30;
const IMPORT_WINDOW_SECONDS = 300;
const PLATFORM_ID = /^[a-z][a-z0-9_]{1,23}$/;

function isPlatformId(value: unknown): value is string {
  return typeof value === 'string' && PLATFORM_ID.test(value);
}

function isResolvedSong(value: unknown): value is SongInfo {
  if (!value || typeof value !== 'object') return false;
  const song = value as Partial<SongInfo>;
  return isPlatformId(song.source) && typeof song.songmid === 'string' &&
    !!song.songmid.trim() && typeof song.name === 'string';
}

// Compatibility for clients that already resolved the songs before saving.
// Upstream resolution takes place in the application using imported configuration.
export async function handlePlaylistImport(request: Request, env: Env): Promise<Response> {
  const auth = await requireAuth(request, env);
  if (auth instanceof Response) return auth;
  const { userId } = auth;
  const parsed = await readJsonRequest(request);
  if (parsed instanceof Response) return parsed;
  const body = parsed.body;

  if (!Array.isArray(body.songs)) {
    return jsonResponse({ error: '请在客户端用导入的平台配置解析歌单后再保存' }, 410);
  }

  const name = typeof body.name === 'string' ? body.name.trim().slice(0, 128) : '';
  const source = body.source;
  const sourceId = typeof body.sourceId === 'string' ? body.sourceId.trim().slice(0, 256) : '';
  const songs = body.songs.filter(isResolvedSong);
  const playlistId = typeof body.playlistId === 'string' ? body.playlistId.slice(0, 128) : '';
  if (!name || name === 'love' || !isPlatformId(source) || !sourceId || !songs.length ||
      playlistId === 'love' || playlistId.startsWith('__stage__:')) {
    return jsonResponse({ error: '歌单数据无效' }, 400);
  }

  const limiter = new RateLimiter(env.RATE_LIMITER);
  // B1: the per-account import bucket lives in its own shard keyed by the user
  // id, so switching IP does not reset the account budget (and a shared NAT
  // does not merge many users' budgets into one IP bucket).
  try {
    const [ipCheck, accountCheck] = await Promise.all([
      limiter.check(getClientIP(request), [
        { key: 'ip', max: IMPORT_IP_MAX, windowSeconds: IMPORT_WINDOW_SECONDS },
      ]),
      limiter.check(getClientIP(request), [
        { key: `account:${userId}`, max: IMPORT_IP_MAX, windowSeconds: IMPORT_WINDOW_SECONDS },
      ], `auth-acct:import:${userId}`),
    ]);
    const rateCheck = ipCheck.allowed ? accountCheck : ipCheck;
    if (!rateCheck.allowed) {
      return jsonResponse({ error: '导入过于频繁，请稍后再试', retryAfter: Math.ceil((rateCheck.resetAt - Date.now()) / 1000) }, 429);
    }
  } catch (error) {
    if (error instanceof RateLimiterUnavailableError) {
      return jsonResponse({ error: '导入服务暂时不可用' }, 503, { 'Retry-After': '60' });
    }
    throw error;
  }

  const id = playlistId || `imp_${Date.now()}_${crypto.randomUUID().slice(0, 8)}`;
  let startPosition = 0;
  let existing: { name: string; position: number; source: string; source_id: string } | null = null;
  if (playlistId) {
    existing = await env.DB.prepare(
      'SELECT name, position, source, source_id FROM playlists WHERE id = ? AND user_id = ?'
    ).bind(id, userId).first();
    if (!existing) return jsonResponse({ error: '目标歌单不存在' }, 404);
    const tail = await env.DB.prepare(
      'SELECT MAX(position) AS m FROM playlist_songs WHERE playlist_id = ? AND user_id = ?'
    ).bind(id, userId).first<{ m: number | null }>();
    startPosition = (tail?.m ?? -1) + 1;
  }

  try {
    await writePlaylistAtomically(env, {
      id, userId,
      name: existing?.name || name,
      position: existing?.position ?? 10,
      source: existing?.source || source,
      sourceId: existing?.source_id || sourceId,
    }, songs, { replace: !playlistId, startPosition });
    const revision = await advanceSyncRevision(env, userId);
    return jsonResponse({ ok: true, revision, playlist: { id, name, source, count: songs.length, appended: !!playlistId } });
  } catch (error) {
    console.error('[import:save]', error);
    return jsonResponse({ error: '保存失败' }, 500);
  }
}
