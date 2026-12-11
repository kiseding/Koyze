import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:koyze/core/logging/app_log.dart';
import 'package:koyze/features/cloud/domain/cloud_api_client.dart';
import 'package:koyze/features/sync/data/sync_cursor_store.dart';
import 'package:koyze/features/sync/data/sync_identity_store.dart';
import 'package:koyze/features/sync/data/sync_outbox_repository.dart';
import 'package:koyze/features/sync/domain/sync_account.dart';
import 'package:koyze/features/sync/domain/sync_event.dart';
import 'package:koyze/features/sync/domain/sync_phase1_service.dart';
import 'package:koyze/features/sync/domain/sync_state_machine.dart';
import 'package:koyze/features/sync/presentation/cloud_sync_provider.dart';
import 'package:koyze/features/custom_source/domain/custom_source.dart';
import 'package:koyze/features/custom_source/domain/custom_source_service.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/playlist/data/playlist_repository.dart';
import 'package:koyze/features/playlist/domain/playlist.dart';
import 'package:koyze/features/playlist/domain/playlist_service.dart';
import 'package:koyze/features/sync/domain/rating_store.dart';
import 'package:koyze/core/storage/storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'first sync bootstraps from a snapshot instead of replaying history',
    () {
      final source = File(
        'lib/features/sync/domain/sync_phase1_service.dart',
      ).readAsStringSync();
      expect(source, contains('_bootstrapFromSnapshot()'));
      expect(source, contains('_snapshotSong'));
      expect(source, contains('snapshotFavoriteCount == 0 &&'));
      expect(source, contains('localFavoriteCount > 0'));
      expect(source, contains('_discardPendingFavoriteUploads'));
      expect(source, contains('_clearLocalFavorites'));
      expect(source, contains('preserveLocalFavoritesIfCloudEmpty'));
      expect(source, contains('firstSync && cloudHasFavorites'));
      expect(
        source,
        isNot(contains('cloudFavoriteCount < localFavoriteCount')),
      );
      expect(source, isNot(contains('if (firstSync) await cursor.clear();')));
      expect(
        source,
        contains('New devices should land on the compacted cloud state first'),
      );
    },
  );

  test(
    'identity store creates stable anonymous and device identities',
    () async {
      final store = SyncIdentityStore(
        preferences: SharedPreferences.getInstance,
      );
      final first = await store.load();
      final second = await store.load();

      expect(first.localUserId, startsWith('local_'));
      expect(first.deviceId, startsWith('device_'));
      expect(second.localUserId, first.localUserId);
      expect(second.deviceId, first.deviceId);
      expect(first.state, SyncAccountState.anonymous);
    },
  );

  test('first login completion is remembered per account', () async {
    final store = SyncIdentityStore(preferences: SharedPreferences.getInstance);
    expect(await store.hasCompletedFirstLogin('acct_1'), isFalse);
    await store.markFirstLoginCompleted('acct_1');
    expect(await store.hasCompletedFirstLogin('acct_1'), isTrue);
    expect(await store.hasCompletedFirstLogin('acct_2'), isFalse);

    final account = await store.load();
    await store.returnToAnonymous(account);
    expect(await store.hasCompletedFirstLogin('acct_1'), isTrue);
    expect(await store.hasUsedFirstLogin(), isFalse);
    await store.markFirstLoginUsed();
    expect(await store.hasUsedFirstLogin(), isTrue);
  });

  test('event round trip preserves payload and identity fields', () {
    final event = SyncEvent(
      eventId: 'evt_1',
      localUserId: 'local_1',
      deviceId: 'device_1',
      eventType: 'favorite.add',
      entityId: 'song_1',
      payload: {'source': 'tx'},
      createdAt: DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
    );

    final decoded = SyncEvent.fromJson(event.toJson());
    expect(decoded.eventId, event.eventId);
    expect(decoded.deviceId, event.deviceId);
    expect(decoded.accountId, event.accountId);
    expect(decoded.payload, event.payload);
    expect(decoded.createdAt, event.createdAt);
  });

  syncSourceEnablementTests();

  test(
    'outbox append is idempotent and removes accepted events only',
    () async {
      final repo = SyncOutboxRepository(
        preferences: SharedPreferences.getInstance,
      );
      SyncEvent event(String id) => SyncEvent(
        eventId: id,
        localUserId: 'local_1',
        deviceId: 'device_1',
        eventType: 'favorite.add',
        entityId: id,
        payload: const {},
        createdAt: DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
      );

      await repo.append(event('evt_1'));
      await repo.append(event('evt_1'));
      await repo.append(event('evt_2'));
      expect((await repo.load()).map((item) => item.eventId), [
        'evt_1',
        'evt_2',
      ]);

      await repo.removeProcessed(['evt_1']);
      expect((await repo.load()).map((item) => item.eventId), ['evt_2']);
    },
  );

  test('cursor store persists non-negative cursor', () async {
    final store = SyncCursorStore(preferences: SharedPreferences.getInstance);
    expect(await store.read(), 0);
    await store.write(12);
    expect(await store.read(), 12);
    expect(() => store.write(-1), throwsArgumentError);
  });

  test(
    'pushLocalEventsOnly uploads queued favorite events without full sync',
    () async {
      final api = _PushOnlyCloudApi();
      final outbox = SyncOutboxRepository(
        preferences: SharedPreferences.getInstance,
      );
      final service = SyncPhase1Service(api: api, outbox: outbox);
      final recorded = <SyncEvent>[];
      service.onLocalEventRecorded = recorded.add;

      await service.enqueue(
        eventType: 'favorite.add',
        entityId: 'tx:tx:song_1',
        payload: const {'playlistId': 'favorites'},
      );

      expect(recorded.single.eventType, 'favorite.add');
      final report = await service.pushLocalEventsOnly();

      expect(api.fetchAccountStatusCalls, 0);
      expect(api.pullCalls, 0);
      expect(api.pushedEvents.single['eventType'], 'favorite.add');
      expect(api.pushedEvents.single['entityId'], 'tx:tx:song_1');
      expect(await outbox.load(), isEmpty);
      expect(report?.counts, {'收藏': 1});
    },
  );

  test(
    'oversized event is quarantined instead of stalling the queue',
    () async {
      final api = _PushOnlyCloudApi();
      final outbox = SyncOutboxRepository(
        preferences: SharedPreferences.getInstance,
      );
      final service = SyncPhase1Service(api: api, outbox: outbox);
      final log = AppLog.instance..start(installHooks: false);
      addTearDown(() {
        log.stop();
        log.clear();
      });

      await service.enqueue(
        eventType: 'favorite.add',
        entityId: 'tx:tx:song_1',
        payload: const {'playlistId': 'favorites'},
      );
      // 单条事件上限 1.5 MiB，而音源脚本的导入上限是 2 MiB，所以超限是
      // 真实可达的状态。修复前这里会抛 StateError，排在它后面的收藏一条
      // 都传不上去，而且每轮重试都卡在同一条。
      await outbox.append(
        SyncEvent(
          eventId: 'evt_huge',
          localUserId: 'local_1',
          deviceId: 'device_1',
          eventType: 'custom_source.upsert',
          entityId: 'src_huge',
          payload: {
            'source': {
              'id': 'src_huge',
              'name': 'Huge',
              'description': '',
              'version': '1.0.0',
              'author': 'local',
              'script': 'a' * (1700 * 1024),
              'createdAt': '2026-01-01T00:00:00.000Z',
              'updatedAt': '2026-01-01T00:00:00.000Z',
            },
          },
          createdAt: DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
        ),
      );
      await service.enqueue(
        eventType: 'favorite.add',
        entityId: 'tx:tx:song_2',
        payload: const {'playlistId': 'favorites'},
      );

      final report = await service.pushLocalEventsOnly();

      // 超限事件前后的小事件都必须照常上传。
      expect(api.pushedEvents.map((event) => event['entityId']), [
        'tx:tx:song_1',
        'tx:tx:song_2',
      ]);
      expect(report?.counts, {'收藏': 2});
      // 超限事件被移出队列：留着只会在每次重试时重新失败，而它永远不会变小。
      expect(await outbox.load(), isEmpty);
      expect(
        log.entries.value.map((entry) => entry.message).join('\n'),
        contains('跳过 1 条超大事件'),
      );
    },
  );

  test(
    'server-rejected event is quarantined and the rest of its batch still uploads',
    () async {
      final api = _RejectingCloudApi(rejectEntityId: 'bad_setting');
      final outbox = SyncOutboxRepository(
        preferences: SharedPreferences.getInstance,
      );
      final service = SyncPhase1Service(api: api, outbox: outbox);

      // 一条会被服务端判为 payload 非法的事件，夹在两条正常事件中间。
      await service.enqueue(
        eventType: 'favorite.add',
        entityId: 'tx:tx:song_1',
        payload: const {'playlistId': 'favorites'},
      );
      await service.enqueue(
        eventType: 'setting.set',
        entityId: 'bad_setting',
        payload: const {'value': 'x'},
      );
      await service.enqueue(
        eventType: 'favorite.add',
        entityId: 'tx:tx:song_2',
        payload: const {'playlistId': 'favorites'},
      );

      final report = await service.pushLocalEventsOnly();

      // 坏事件被摘掉，两条正常事件照常落库，队列清空。
      expect(api.pushedEntityIds, containsAll(['tx:tx:song_1', 'tx:tx:song_2']));
      expect(api.pushedEntityIds, isNot(contains('bad_setting')));
      expect(report?.counts, {'收藏': 2});
      expect(await outbox.load(), isEmpty);
    },
  );

  test(
    'first login with cloud favorites replaces local favorites and skips upload',
    () async {
      final local = _song('local-1', 'Local Song');
      final cloud = _song('cloud-1', 'Cloud Song');
      final harness = await _FirstLoginHarness.create(
        localFavorites: [local],
        status: const {'hasCloudData': true, 'favoriteCount': 1},
        snapshot: _favoriteSnapshot([cloud], cursor: 12),
      );
      await harness.phase1.enqueue(
        eventType: 'favorite.add',
        entityId: local.identityKey,
        payload: {'playlistId': 'favorites', 'song': local.toJson()},
      );

      await harness.phase1.sync();

      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        ['cloud-1'],
      );
      expect(
        harness.api.pushedEvents.where(
          (event) => event['eventType'] == 'favorite.add',
        ),
        isEmpty,
      );
      expect(harness.api.snapshotCalls, 1);
      expect(await harness.outbox.load(), isEmpty);
      expect(await harness.identity.hasFavoriteBaseline('acct_1'), isTrue);
    },
  );

  test(
    'first login with empty cloud favorites uploads local favorites',
    () async {
      final local = _song('local-2', 'Keep Local');
      final harness = await _FirstLoginHarness.create(
        localFavorites: [local],
        status: const {'hasCloudData': true, 'favoriteCount': 0},
        snapshot: _favoriteSnapshot(const [], cursor: 3),
      );

      await harness.phase1.sync();

      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        ['local-2'],
      );
      expect(
        harness.api.pushedEvents.map((event) => event['eventType']),
        contains('favorite.add'),
      );
      expect(
        harness.api.pushedEvents.map((event) => event['entityId']),
        contains(local.identityKey),
      );
      expect(harness.api.snapshotCalls, 1);
    },
  );

  test(
    'later incremental sync does not clear local favorites when cloud has some',
    () async {
      final cloud = _song('cloud-3', 'Cloud Keep');
      final later = _song('local-3', 'Added After Login');
      final harness = await _FirstLoginHarness.create(
        localFavorites: [_song('stale-local', 'Stale')],
        status: const {'hasCloudData': true, 'favoriteCount': 1},
        snapshot: _favoriteSnapshot([cloud], cursor: 20),
      );

      await harness.phase1.sync();
      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        ['cloud-3'],
      );

      harness.api.snapshotCalls = 0;
      harness.api.pushedEvents.clear();
      await harness.playlists.addSongToPlaylist('favorites', later);
      await harness.phase1.enqueue(
        eventType: 'favorite.add',
        entityId: later.identityKey,
        payload: {'playlistId': 'favorites', 'song': later.toJson()},
      );

      await harness.phase1.sync();

      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        ['local-3', 'cloud-3'],
      );
      expect(harness.api.snapshotCalls, 0);
      expect(
        harness.api.pushedEvents.map((event) => event['entityId']),
        contains(later.identityKey),
      );
    },
  );

  test(
    'starring one song after login uploads only that favorite event',
    () async {
      final cloudA = _song('cloud-a', 'Cloud A');
      final cloudB = _song('cloud-b', 'Cloud B');
      final starred = _song('starred-1', 'Just Starred');
      final harness = await _FirstLoginHarness.create(
        localFavorites: [_song('stale-local', 'Stale')],
        status: const {'hasCloudData': true, 'favoriteCount': 2},
        snapshot: _favoriteSnapshot([cloudA, cloudB], cursor: 20),
      );

      await harness.phase1.sync();
      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        ['cloud-a', 'cloud-b'],
      );

      harness.api.snapshotCalls = 0;
      harness.api.pushedEvents.clear();
      await harness.playlists.addSongToPlaylist('favorites', starred);
      await harness.phase1.enqueue(
        eventType: 'favorite.add',
        entityId: starred.identityKey,
        payload: {'playlistId': 'favorites', 'song': starred.toJson()},
      );

      await harness.phase1.sync();

      final favoriteAdds = harness.api.pushedEvents
          .where((event) => event['eventType'] == 'favorite.add')
          .toList(growable: false);
      expect(harness.api.snapshotCalls, 0);
      expect(favoriteAdds, hasLength(1));
      expect(favoriteAdds.single['entityId'], starred.identityKey);
      expect(
        favoriteAdds.single['eventId']?.toString(),
        isNot(startsWith('evt_favbase_')),
      );
      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        ['starred-1', 'cloud-a', 'cloud-b'],
      );
    },
  );

  test(
    'completed first login does not re-bootstrap after anonymous reset',
    () async {
      final cloud = _song('cloud-keep', 'Cloud Keep');
      final later = _song('local-keep', 'Keep Local');
      final harness = await _FirstLoginHarness.create(
        localFavorites: [_song('stale-local', 'Stale')],
        status: const {'hasCloudData': true, 'favoriteCount': 1},
        snapshot: _favoriteSnapshot([cloud], cursor: 12),
      );

      await harness.phase1.sync();
      expect(await harness.identity.hasCompletedFirstLogin('acct_1'), isTrue);
      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        ['cloud-keep'],
      );

      await harness.phase1.logout();
      expect((await harness.identity.load()).state, SyncAccountState.anonymous);
      expect(await harness.identity.hasCompletedFirstLogin('acct_1'), isTrue);

      await harness.playlists.addSongToPlaylist('favorites', later);
      harness.api.snapshotCalls = 0;
      harness.api.pushedEvents.clear();
      await harness.phase1.sync();

      expect(harness.api.snapshotCalls, 0);
      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        containsAll(['cloud-keep', 'local-keep']),
      );
    },
  );

  test(
    'switching account isolates local favorites and bootstraps new account cleanly',
    () async {
      final cloud = _song('cloud-keep', 'Cloud Keep');
      final later = _song('local-keep', 'Keep Local');
      final harness = await _FirstLoginHarness.create(
        localFavorites: [_song('stale-local', 'Stale')],
        status: const {'hasCloudData': true, 'favoriteCount': 1},
        snapshot: _favoriteSnapshot([cloud], cursor: 12),
      );

      await harness.phase1.sync();
      expect(await harness.identity.hasUsedFirstLogin(), isTrue);
      await harness.phase1.logout();
      await harness.playlists.addSongToPlaylist('favorites', later);

      final acct2Cloud = _song('acct2-cloud', 'Account 2 Cloud');
      harness.api.resolvedAccountId = 'acct_2';
      harness.api.snapshot = _favoriteSnapshot([acct2Cloud], cursor: 30);
      harness.api.snapshotCalls = 0;
      harness.api.pushedEvents.clear();
      await harness.phase1.sync();

      expect(harness.api.snapshotCalls, 1);
      expect(
        harness.api.pushedEvents.where(
          (event) =>
              event['eventType'] == 'favorite.add' &&
              (event['entityId'] == cloud.identityKey ||
                  event['entityId'] == later.identityKey),
        ),
        isEmpty,
      );
      expect(
        (await harness.playlists.getAllSongs(
          'favorites',
        )).map((song) => song.id),
        ['acct2-cloud'],
      );
    },
  );

  test('sync without account id does not treat as first login', () async {
    final local = _song('keep-local', 'Keep Local');
    final harness = await _FirstLoginHarness.create(
      localFavorites: [local],
      status: const {'hasCloudData': true, 'favoriteCount': 1},
      snapshot: _favoriteSnapshot([_song('cloud-x', 'Cloud')], cursor: 4),
      accountId: null,
      username: null,
    );

    await harness.phase1.sync();

    expect(harness.api.snapshotCalls, 0);
    expect(
      (await harness.playlists.getAllSongs('favorites')).map((song) => song.id),
      ['keep-local'],
    );
  });

  test('unloaded session change does not wipe synced identity', () async {
    final harness = await _FirstLoginHarness.create(
      localFavorites: const [],
      status: const {'hasCloudData': false, 'favoriteCount': 0},
      snapshot: _favoriteSnapshot(const [], cursor: 0),
    );
    await harness.phase1.sync();
    expect((await harness.identity.load()).state, SyncAccountState.synced);

    final notifier = CloudSyncNotifier(
      phase1: harness.phase1,
      loggedIn: () => false,
    );
    notifier.sessionChanged(false, loaded: false);
    await pumpEventQueue();
    expect((await harness.identity.load()).state, SyncAccountState.synced);
    expect((await harness.identity.load()).accountId, 'acct_1');

    notifier.sessionChanged(false, loaded: true);
    await pumpEventQueue();
    expect((await harness.identity.load()).state, SyncAccountState.anonymous);
    expect(await harness.identity.hasCompletedFirstLogin('acct_1'), isTrue);
    notifier.dispose();
  });

  test('startup session listen ignores unloaded logout', () {
    final source = File(
      'lib/features/sync/presentation/cloud_sync_provider.dart',
    ).readAsStringSync();
    expect(source, contains('if (!next.loaded) return'));
    expect(source, contains('sessionChanged(next.loggedIn)'));
    expect(source, contains('sourceService.init().then'));
    expect(source, contains('if (!_sourcesReady)'));
  });

  test('state machine rejects skipping merge and sync phases', () {
    final machine = SyncStateMachine();
    const account = SyncAccount(
      localUserId: 'local_1',
      deviceId: 'device_1',
      state: SyncAccountState.anonymous,
    );

    expect(
      () => machine.transition(account, SyncAccountState.synced),
      throwsStateError,
    );
    expect(
      machine.transition(account, SyncAccountState.authenticated).state,
      SyncAccountState.authenticated,
    );
  });
}

final class _PushOnlyCloudApi extends CloudApiClient {
  final pushedEvents = <Map<String, dynamic>>[];
  int fetchAccountStatusCalls = 0;
  int pullCalls = 0;

  @override
  bool get isLoggedIn => true;

  @override
  String? get accountId => 'acct_1';

  @override
  String? get username => 'user';

  @override
  Future<Map<String, dynamic>> pushSyncEvents({
    required String deviceId,
    required List<Map<String, dynamic>> events,
  }) async {
    pushedEvents.addAll(events.map(Map<String, dynamic>.from));
    return {
      'acceptedEventIds': [for (final event in events) event['eventId']],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchSyncAccountStatus() async {
    fetchAccountStatusCalls++;
    return const {};
  }

  @override
  Future<Map<String, dynamic>> pullSyncEvents({required int cursor}) async {
    pullCalls++;
    return const {'events': [], 'hasMore': false, 'cursor': 0};
  }
}

/// 模拟服务端对某条 entityId 的事件返回 400 sync_event_payload_invalid，
/// 其余事件正常接收。用来验证客户端会隔离坏事件、重发同批剩余正常事件。
final class _RejectingCloudApi extends CloudApiClient {
  _RejectingCloudApi({required this.rejectEntityId});

  final String rejectEntityId;
  final pushedEntityIds = <String>[];

  @override
  bool get isLoggedIn => true;

  @override
  String? get accountId => 'acct_1';

  @override
  String? get username => 'user';

  @override
  Future<Map<String, dynamic>> pushSyncEvents({
    required String deviceId,
    required List<Map<String, dynamic>> events,
  }) async {
    for (final event in events) {
      final entityId = event['entityId']?.toString() ?? '';
      if (entityId == rejectEntityId) {
        throw DioException(
          requestOptions: RequestOptions(path: '/api/sync/push'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/sync/push'),
            statusCode: 400,
            data: {
              'error': 'sync_event_payload_invalid',
              'eventType': event['eventType'],
              'eventId': event['eventId'],
              'entityId': entityId,
            },
          ),
        );
      }
    }
    pushedEntityIds.addAll(events.map((event) => event['entityId'].toString()));
    return {
      'acceptedEventIds': [for (final event in events) event['eventId']],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchSyncAccountStatus() async => const {};

  @override
  Future<Map<String, dynamic>> pullSyncEvents({required int cursor}) async =>
      const {'events': [], 'hasMore': false, 'cursor': 0};
}

// 自定义源同步回归：启用状态是设备本地偏好，同步不改变它。
void syncSourceEnablementTests() {
  test(
    'remote upsert keeps local enablement and new sources default disabled',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final sourcesService = CustomSourceService(
        storageLoader: () async => StorageService.instance,
      );
      final phase1 =
          SyncPhase1Service(
              api: CloudApiClient(dio: Dio(), preferences: () async => prefs),
              identity: SyncIdentityStore(preferences: () async => prefs),
              cursor: SyncCursorStore(preferences: () async => prefs),
              outbox: SyncOutboxRepository(preferences: () async => prefs),
            )
            ..attachSources(sourcesService)
            ..attachPlaylists(
              PlaylistService(
                repository: _FakePlaylistRepository(),
                syncRecorder:
                    ({
                      required String eventType,
                      required String entityId,
                      Map<String, dynamic>? payload,
                    }) async {},
              ),
            )
            ..attachRatings(RatingStore(preferences: () async => prefs))
            ..attachSettingApplier((key, value) async {});

      await sourcesService.init();
      final now = DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true);
      // 用 addSource 直接构造源，避免 importLxMusicScript 触发
      // flutter_js runtime 初始化（CI 上慢/超时，与本测试目标无关）。
      await sourcesService.addSource(
        CustomSource(
          id: 'src_a',
          name: 'A',
          description: '',
          version: '1.0.0',
          author: 'local',
          script: _sourceScript('A'),
          createdAt: now,
          updatedAt: now,
          isEnabled: true,
        ),
      );
      await sourcesService.addSource(
        CustomSource(
          id: 'src_b',
          name: 'B',
          description: '',
          version: '1.0.0',
          author: 'local',
          script: _sourceScript('B'),
          createdAt: now,
          updatedAt: now,
          isEnabled: true,
        ),
      );
      final localA = sourcesService.sources.firstWhere((s) => s.name == 'A');
      final localB = sourcesService.sources.firstWhere((s) => s.name == 'B');
      await sourcesService.toggleSource(localB.id);
      expect(sourcesService.enabledSources.length, 1);

      // 远端推送 A（isEnabled=true 的脏数据）与全新源 C。
      final applied = await phase1.applyPulledEvents([
        {
          'eventId': 'evt_a',
          'eventType': 'custom_source.upsert',
          'entityId': localA.id,
          'payload': {'source': localA.copyWith(isEnabled: true).toJson()},
          'createdAt': now.toIso8601String(),
        },
        {
          'eventId': 'evt_c',
          'eventType': 'custom_source.upsert',
          'entityId': 'remote_c',
          'payload': {'source': _remoteSourceJson('remote_c', 'C')},
          'createdAt': now.toIso8601String(),
        },
      ]);
      expect(applied, isTrue);

      // A 保持启用、B 保持禁用、C 默认禁用 → 仍只有 1 个启用。
      expect(sourcesService.sources.where((s) => s.isEnabled).length, 1);
      // 云端推送与本地"同名不同 id"的源（C 复制品 D）也必须保留，
      // 不能被 name|author 去重折叠掉。
      await phase1.applyPulledEvents([
        {
          'eventId': 'evt_d',
          'eventType': 'custom_source.upsert',
          'entityId': 'remote_d',
          'payload': {'source': _remoteSourceJson('remote_d', 'C')},
          'createdAt': now.toIso8601String(),
        },
      ]);
      expect(
        sourcesService.sources.any((s) => s.id == 'remote_d'),
        isTrue,
        reason: '同名不同 id 的云端音源被去重丢弃',
      );
      expect(
        sourcesService.sources.firstWhere((s) => s.id == localA.id).isEnabled,
        isTrue,
      );
      expect(
        sourcesService.sources.firstWhere((s) => s.id == localB.id).isEnabled,
        isFalse,
      );
      expect(
        sourcesService.sources.firstWhere((s) => s.id == 'remote_c').isEnabled,
        isFalse,
      );
    },
  );
}

String _sourceScript(String name) => '/*! @name $name */\nconst api = () => 1;';

Map<String, dynamic> _remoteSourceJson(String id, String name) {
  final now = DateTime.fromMillisecondsSinceEpoch(2000, isUtc: true);
  return {
    'id': id,
    'name': name,
    'description': '',
    'version': '1.0.0',
    'author': 'sync',
    'script': _sourceScript(name),
    'createdAt': now.toIso8601String(),
    'updatedAt': now.toIso8601String(),
  };
}

class _FakePlaylistRepository implements PlaylistRepository {
  @override
  Future<PlaylistSnapshot> load() async =>
      PlaylistSnapshot(schemaVersion: 1, playlists: []);

  @override
  Future<void> save(PlaylistSnapshot snapshot) async {}
}

MusicItem _song(String id, String name) => MusicItem(
  id: id,
  name: name,
  singer: 'Artist',
  source: 'test',
  platform: 'kw',
);

Map<String, dynamic> _favoriteSnapshot(
  List<MusicItem> songs, {
  int cursor = 0,
}) {
  return {
    'cursor': cursor,
    'playlists': [
      {
        'id': 'favorites',
        'name': '收藏列表',
        'songs': [for (final song in songs) song.toJson()],
      },
    ],
    'settings': <String, dynamic>{},
    'sources': <dynamic>[],
    'ratings': <String, dynamic>{},
  };
}

final class _MemoryPlaylistRepository implements PlaylistRepository {
  _MemoryPlaylistRepository(this.snapshot);

  PlaylistSnapshot snapshot;

  @override
  Future<PlaylistSnapshot> load() async => snapshot;

  @override
  Future<void> save(PlaylistSnapshot value) async {
    snapshot = value;
  }
}

final class _FirstLoginHarness {
  _FirstLoginHarness({
    required this.api,
    required this.phase1,
    required this.playlists,
    required this.outbox,
    required this.identity,
  });

  final _FirstLoginCloudApi api;
  final SyncPhase1Service phase1;
  final PlaylistService playlists;
  final SyncOutboxRepository outbox;
  final SyncIdentityStore identity;

  static Future<_FirstLoginHarness> create({
    required List<MusicItem> localFavorites,
    required Map<String, dynamic> status,
    required Map<String, dynamic> snapshot,
    String? accountId = 'acct_1',
    String? username = 'user',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true);
    final playlists = PlaylistService(
      repository: _MemoryPlaylistRepository(
        PlaylistSnapshot(
          schemaVersion: 1,
          playlists: [
            Playlist(
              id: 'favorites',
              name: '收藏列表',
              songs: localFavorites,
              createdAt: now,
              updatedAt: now,
            ),
            Playlist(
              id: 'recent',
              name: '最近播放',
              createdAt: now,
              updatedAt: now,
            ),
            Playlist(id: 'local', name: '本地音乐', createdAt: now, updatedAt: now),
          ],
        ),
      ),
    );
    await playlists.init();
    final identity = SyncIdentityStore(preferences: () async => prefs);
    final outbox = SyncOutboxRepository(preferences: () async => prefs);
    final api = _FirstLoginCloudApi(
      status: status,
      snapshot: snapshot,
      resolvedAccountId: accountId,
      resolvedUsername: username,
    );
    final sources = CustomSourceService(
      storageLoader: () async => StorageService.forTesting(prefs),
    );
    await sources.init();
    final phase1 =
        SyncPhase1Service(
            api: api,
            identity: identity,
            outbox: outbox,
            cursor: SyncCursorStore(preferences: () async => prefs),
          )
          ..attachPlaylists(playlists)
          ..attachRatings(RatingStore(preferences: () async => prefs))
          ..attachSettingApplier((key, value) async {})
          ..attachSources(sources);
    return _FirstLoginHarness(
      api: api,
      phase1: phase1,
      playlists: playlists,
      outbox: outbox,
      identity: identity,
    );
  }
}

final class _FirstLoginCloudApi extends CloudApiClient {
  _FirstLoginCloudApi({
    required this.status,
    required this.snapshot,
    this.resolvedAccountId = 'acct_1',
    this.resolvedUsername = 'user',
  });

  final Map<String, dynamic> status;
  Map<String, dynamic> snapshot;
  String? resolvedAccountId;
  String? resolvedUsername;
  final pushedEvents = <Map<String, dynamic>>[];
  int snapshotCalls = 0;

  @override
  bool get isLoggedIn => true;

  @override
  String? get accountId => resolvedAccountId;

  @override
  String? get username => resolvedUsername;

  @override
  Future<Map<String, dynamic>> pushSyncEvents({
    required String deviceId,
    required List<Map<String, dynamic>> events,
  }) async {
    pushedEvents.addAll(events.map(Map<String, dynamic>.from));
    return {
      'acceptedEventIds': [for (final event in events) event['eventId']],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchSyncAccountStatus() async => status;

  @override
  Future<Map<String, dynamic>> fetchSyncSnapshot() async {
    snapshotCalls++;
    return snapshot;
  }

  @override
  Future<Map<String, dynamic>> pullSyncEvents({required int cursor}) async {
    return {'events': const [], 'hasMore': false, 'cursor': cursor};
  }
}
