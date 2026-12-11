import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/playlist/data/playlist_repository.dart';
import 'package:koyze/features/playlist/domain/playlist_service.dart';
import 'package:koyze/features/settings/domain/playlist_backup.dart';
import 'package:koyze/features/sync/domain/syncable_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 备份/恢复对「用户内容」与「同步目录设置」的覆盖。
///
/// 重点三件事：
/// * 顶层设置键不与 `additional_settings` 重复，也不漏；
/// * 恢复时 `additional_settings` 只放行设置目录内的键（外部文件不能改凭据）；
/// * 空集合不覆盖本机内容。
PlaylistSnapshot _emptyPlaylists() =>
    PlaylistSnapshot(schemaVersion: 1, playlists: []);

Map<String, dynamic> _platformJson(String id) => {
  'platform': id,
  'name': '同步平台',
  'shortName': id.toUpperCase(),
  'baseUrl': 'https://api.example.com',
  'calls': [
    {
      'id': 'search',
      'label': '搜索',
      'method': 'GET',
      'url': 'https://api.example.com/search',
      'query': {'q': '{keyword}'},
      'response': {
        'listPath': 'data.songs',
        'fields': {'id': 'id', 'name': 'name'},
      },
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StorageService storage;
  late PlaylistService playlists;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    StorageService.resetInstanceForTesting();
    ImportedPlatformRegistry.clearForTesting();
    storage = await StorageService.instance;
    playlists = PlaylistService(repository: _MemoryRepository(_emptyPlaylists()));
    await playlists.init();
  });

  BackupRestoreCoordinator coordinator(void Function(BackupData) published) =>
      BackupRestoreCoordinator(
        storage: storage,
        playlists: playlists,
        publishCommitted: published,
      );

  test('备份顶层设置键与同步目录不重复', () {
    // 顶层 5 项本来就在同步目录里，靠 kTopLevelBackupSettingKeys 排除；
    // 断言排除集合确实落在同步目录内，否则备份会漏项。
    for (final key in kTopLevelBackupSettingKeys) {
      expect(kSyncableSettingKeys, contains(key));
    }
  });

  test('解码评分丢弃越界与非法条目，保留合法项', () {
    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
        'ratings': {'a': 5, 'b': 0, 'c': 9, 'd': -1, 'e': 'x', '': 3},
      }),
    );

    expect(data.ratings, {'a': 5, 'b': 0});
  });

  test('解码用户内容列表，并按上限拒绝超长数组', () {
    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
        'imported_platforms': [
          {'api': _platformJson('migu')},
        ],
        'ai_schedules': [
          {'id': 't1', 'title': '定时'},
        ],
        'play_history': [
          {'songId': 's1', 'playedAt': '2026-01-01T00:00:00Z'},
        ],
        'music_scrape': [
          {'key': '/a.mp3', 'artwork': 'https://x/y.jpg'},
        ],
        'equalizer_settings': {'bands': [1, 2]},
        'local_scan_rules': {'minSize': 1024},
        'recommendation_tuning': {'pinned': []},
        'playable_songs': {'kw|1': {'id': '1'}},
      }),
    );

    expect(data.importedPlatforms, hasLength(1));
    expect(data.aiSchedules, hasLength(1));
    expect(data.playHistory, hasLength(1));
    expect(data.musicScrape, hasLength(1));
    expect(data.equalizerSettings, isNotEmpty);
    expect(data.localScanRules, isNotEmpty);
    expect(data.recommendationTuning, isNotEmpty);
    expect(data.playableSongs, isNotEmpty);

    expect(
      () => decodeBackup(
        jsonEncode({
          'version': 1,
          'playlists': jsonDecode(
            const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
          ),
          'imported_platforms': [
            for (var i = 0; i < 30; i++) {'api': _platformJson('p$i')},
          ],
        }),
      ),
      throwsFormatException,
    );
  });

  test('恢复写入用户内容，并让寄存器看到导入平台', () async {
    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
        'ratings': {'s1': 4},
        'imported_platforms': [
          {'api': _platformJson('migu')},
        ],
        'ai_schedules': [
          {'id': 't1', 'title': '定时'},
        ],
        'play_history': [
          {'songId': 's1', 'playedAt': '2026-01-01T00:00:00Z'},
        ],
      }),
    );

    await coordinator((_) {}).restore(data);

    expect(jsonDecode(storage.getString('sync_ratings_v1')!), {'s1': 4});
    expect(storage.getJsonList('ai_schedules_v1'), hasLength(1));
    expect(storage.getJsonList('play_history_v1'), hasLength(1));
    expect(ImportedPlatformRegistry.platforms.single.id, 'migu');
    expect(
      decodeImportedPlatforms(storage.getString('imported_platforms_v1')),
      hasLength(1),
    );
  });

  test('空集合不覆盖本机的用户内容', () async {
    await storage.setString('sync_ratings_v1', jsonEncode({'keep': 5}));
    await storage.setJsonList('play_history_v1', [
      {'songId': 'keep'},
    ]);

    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
      }),
    );
    await coordinator((_) {}).restore(data);

    expect(jsonDecode(storage.getString('sync_ratings_v1')!), {'keep': 5});
    expect(storage.getJsonList('play_history_v1'), hasLength(1));
  });

  test('additional_settings 只放行设置目录内的键', () async {
    await storage.setString('subsonic_config', '{"host":"secret"}');
    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
        'additional_settings': {
          'lyric_scale': 1.25,
          'glass_surface_blur': 0.6,
          'subsonic_config': '{"host":"evil"}',
          'ai_config': '{"baseUrl":"evil"}',
        },
      }),
    );

    await coordinator((_) {}).restore(data);

    expect(storage.getDouble('lyric_scale'), 1.25);
    expect(storage.getDouble('glass_surface_blur'), 0.6);
    expect(storage.getString('subsonic_config'), '{"host":"secret"}');
    expect(storage.getString('ai_config'), isNull);
  });

  test('double 与 JSON 对象的设置项都能写回', () async {
    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
        'additional_settings': {
          'precache_recent_count': 12,
          'audio_enhancement_v1': {'enabled': true},
        },
      }),
    );

    await coordinator((_) {}).restore(data);

    expect(storage.getInt('precache_recent_count'), 12);
    expect(storage.getJson('audio_enhancement_v1'), {'enabled': true});
  });

  test('未知顶层键仍然拒绝，避免吞掉拼错的备份', () {
    expect(
      () => decodeBackup(
        jsonEncode({
          'version': 1,
          'playlists': jsonDecode(
            const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
          ),
          'rating': {'a': 1},
        }),
      ),
      throwsFormatException,
    );
  });

  test('null additional_settings entries do not wipe local sources or dirs',
      () async {
    await storage.setStringList('local_music_dirs_v1', ['/music']);
    await storage.setString('custom_sources', '[{"id":"s1"}]');
    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
        'additional_settings': {
          'local_music_dirs_v1': null,
          'custom_sources': null,
        },
      }),
    );

    await coordinator((_) {}).restore(data);

    expect(storage.getStringList('local_music_dirs_v1'), ['/music']);
    expect(storage.getString('custom_sources'), '[{"id":"s1"}]');
  });

  test('type-mismatched additional_settings rolls back restore atomically',
      () async {
    await storage.setDouble('glass_surface_blur', 0.5);
    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
        'additional_settings': {'glass_surface_blur': 'not-a-number'},
      }),
    );

    await expectLater(
      coordinator((_) {}).restore(data),
      throwsFormatException,
    );
    expect(storage.getDouble('glass_surface_blur'), 0.5);
  });

  test('validates custom_sources over 64KB, forces disabled, and rejects unsafe loops',
      () async {
    final longScript = 'const x = "${'a' * 70000}";';
    final validEncoded = jsonEncode([
      {
        'id': 'big-src',
        'name': 'Big Source',
        'description': '',
        'version': '1.0.0',
        'author': 'test',
        'script': longScript,
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-01T00:00:00.000Z',
        'isEnabled': true,
      },
    ]);
    final data = decodeBackup(
      jsonEncode({
        'version': 1,
        'playlists': jsonDecode(
          const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
        ),
        'additional_settings': {'custom_sources': validEncoded},
      }),
    );

    await coordinator((_) {}).restore(data);

    final restored = jsonDecode(storage.getString('custom_sources')!) as List;
    expect(restored, hasLength(1));
    expect((restored.single as Map)['isEnabled'], isFalse);

    expect(
      () => decodeBackup(
        jsonEncode({
          'version': 1,
          'playlists': jsonDecode(
            const PlaylistSnapshotCodec().encode(_emptyPlaylists()),
          ),
          'additional_settings': {
            'custom_sources': [
              {
                'id': 'evil',
                'name': 'Evil',
                'description': '',
                'version': '1.0.0',
                'author': 'test',
                'script': 'while(true){}',
                'createdAt': '2026-01-01T00:00:00.000Z',
                'updatedAt': '2026-01-01T00:00:00.000Z',
              },
            ],
          },
        }),
      ),
      throwsFormatException,
    );
  });
}

final class _MemoryRepository implements PlaylistRepository {
  _MemoryRepository(this.snapshot);

  PlaylistSnapshot snapshot;

  @override
  Future<PlaylistSnapshot> load() async => snapshot;

  @override
  Future<void> save(PlaylistSnapshot value) async {
    snapshot = value;
  }
}