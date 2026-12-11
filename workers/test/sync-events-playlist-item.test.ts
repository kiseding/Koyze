import { describe, expect, it } from 'vitest';
import type { Env } from '../src/lib/response';
import { appendSyncEvents } from '../src/db/sync-events';

describe('sync-events playlist_item.add', () => {
  it('binds playlist_item_id before the EXISTS playlist ownership predicates', async () => {
    const calls: Array<{ sql: string; args: unknown[] }> = [];
    const env = {
      DB: {
        prepare: (sql: string) => ({
          bind: (...args: unknown[]) => {
            calls.push({ sql, args });
            return {
              run: async () => {
                if (sql.includes('INSERT OR IGNORE INTO sync_events')) {
                  return { meta: { changes: 1, last_row_id: 42 } };
                }
                return { meta: { changes: 1 } };
              },
              first: async () => ({ cursor: 42 }),
            };
          },
        }),
      },
    } as unknown as Env;

    const result = await appendSyncEvents(env, 7, [
      {
        eventId: 'evt-add-1',
        deviceId: 'dev-1',
        localUserId: 'local-1',
        eventType: 'playlist_item.add',
        entityId: 'item-uuid-999',
        payload: {
          playlistId: 'pl-abc',
          song: {
            name: 'Song Title',
            singer: 'Artist',
            source: 'tx',
            songmid: 'mid-1',
          },
        },
        createdAt: 1700000000,
      },
    ]);

    expect(result).toEqual({ acceptedEventIds: ['evt-add-1'], cursor: 42 });
    const insertCall = calls.find((entry) =>
      entry.sql.includes('INSERT INTO playlist_songs'),
    );
    expect(insertCall).toBeDefined();
    expect(insertCall!.args[0]).toBe('pl-abc');
    expect(insertCall!.args[1]).toBe(7);
    expect(insertCall!.args[11]).toBe('pl-abc');
    expect(insertCall!.args[12]).toBe(7);
    expect(insertCall!.args[13]).toBe('item-uuid-999');
    expect(insertCall!.args[14]).toBe('pl-abc');
    expect(insertCall!.args[15]).toBe(7);
  });
});
