import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/cloud/domain/cloud_api_client.dart';
import 'package:koyze/features/custom_source/domain/custom_source_service.dart';
import 'package:koyze/features/playlist/data/playlist_repository.dart';
import 'package:koyze/features/playlist/domain/playlist_service.dart';
import 'package:koyze/features/sync/data/sync_cursor_store.dart';
import 'package:koyze/features/sync/data/sync_identity_store.dart';
import 'package:koyze/features/sync/data/sync_outbox_repository.dart';
import 'package:koyze/features/sync/domain/rating_store.dart';
import 'package:koyze/features/sync/domain/sync_event.dart';
import 'package:koyze/features/sync/domain/sync_phase1_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 导入平台的跨设备同步。
///
/// 这条链路的坑和自定义音源不同：音源比的是几个标量字段，平台比的是整份
/// 「怎么发请求」的描述（正则、参数、签名全在里面）。所以这里重点盯两件事：
/// 上行要传完整份配置、下行要能原样落地且不因本地上限被截断。
Map<String, dynamic> _platformJson(String id, {String name = '远端平台'}) => {
  'platform': id,
  'name': name,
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

PlatformApi _api(String id, {String name = '远端平台'}) =>
    parsePlatformApiMap(_platformJson(id, name: name));

class _FakePlaylistRepository implements PlaylistRepository {
  @override
  Future<PlaylistSnapshot> load() async =>
      PlaylistSnapshot(schemaVersion: 1, playlists: []);

  @override
  Future<void> save(PlaylistSnapshot snapshot) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    StorageService.resetInstanceForTesting();
    ImportedPlatformRegistry.clearForTesting();
    prefs = await SharedPreferences.getInstance();
  });

  /// applyPulledEvents 要求播放列表/评分/设置/音源全部就位才认定「同步目标
  /// 已初始化」，否则整轮返回 false。这里把它们都挂上，只把平台换成我们要
  /// 测的对象——这正是真实运行时的装配形态。
  SyncPhase1Service newService({ImportedPlatformStore? platforms}) {
    final service = SyncPhase1Service(
      api: CloudApiClient(dio: Dio(), preferences: () async => prefs),
      identity: SyncIdentityStore(preferences: () async => prefs),
      cursor: SyncCursorStore(preferences: () async => prefs),
      outbox: SyncOutboxRepository(preferences: () async => prefs),
    )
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
      ..attachSources(
        CustomSourceService(storageLoader: () async => StorageService.instance),
      )
      ..attachSettingApplier((key, value) async {});
    if (platforms != null) service.attachPlatforms(platforms);
    return service;
  }

  ImportedPlatformStore newStore() =>
      ImportedPlatformStore(storage: () => StorageService.instance);

  ImportedPlatform remote(String id, {String name = '远端平台'}) =>
      ImportedPlatform(
        api: _api(id, name: name),
        importedAt: DateTime.utc(2026, 5, 1),
        source: 'file',
        origin: 'remote.json',
      );

  test('上行事件带整份配置，实体 id 用平台标识', () async {
    final service = newService();
    final recorded = <SyncEvent>[];
    service.onLocalEventRecorded = recorded.add;

    await service.recordPlatform(remote('migu'));

    final event = recorded.single;
    expect(event.eventType, 'platform_api.upsert');
    expect(event.entityId, 'migu');
    // 整份描述一起走：只传 id 或半份字段，另一台设备拼不出可用配置。
    final api = event.payload['api'] as Map;
    expect(api['platform'], 'migu');
    expect(api['calls'] as List, hasLength(1));
    expect(event.payload['importedAt'], '2026-05-01T00:00:00.000Z');
  });

  test('下行事件把平台落进本地注册表与存储', () async {
    final store = newStore();
    final service = newService(platforms: store);

    final applied = await service.applyPulledEvents([
      {
        'eventId': 'evt_p1',
        'eventType': 'platform_api.upsert',
        'entityId': 'migu',
        'payload': {
          'api': _platformJson('migu'),
          'importedAt': '2026-05-01T00:00:00.000Z',
        },
        'createdAt': DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
      },
    ]);

    expect(applied, isTrue);
    expect(ImportedPlatformRegistry.contains('migu'), isTrue);
    expect(ImportedPlatformRegistry.displayName('migu'), 'MIGU');

    // 落盘：重新解析存储里的原文能读回同一份配置。
    final storage = await StorageService.instance;
    final reloaded = decodeImportedPlatforms(
      storage.getString(ImportedPlatformStore.storageKey),
    );
    expect(reloaded.map((item) => item.id), contains('migu'));
  });

  test('删除事件清掉本地平台', () async {
    final store = newStore();
    await store.applyRemoteSnapshot([remote('migu')]);
    final service = newService(platforms: store);

    await service.applyPulledEvents([
      {
        'eventId': 'evt_p2',
        'eventType': 'platform_api.remove',
        'entityId': 'migu',
        'payload': const <String, dynamic>{},
        'createdAt': DateTime.utc(2026, 5, 2).millisecondsSinceEpoch,
      },
    ]);

    expect(ImportedPlatformRegistry.contains('migu'), isFalse);
  });

  test('坏掉的远端配置被跳过，不影响其它平台', () async {
    final store = newStore();
    final service = newService(platforms: store);

    await service.applyPulledEvents([
      {
        'eventId': 'evt_bad',
        'eventType': 'platform_api.upsert',
        'entityId': 'broken',
        // 缺 platform 字段，parsePlatformApiMap 会拒绝。
        'payload': {'api': <String, dynamic>{'name': '坏配置'}},
        'createdAt': DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
      },
      {
        'eventId': 'evt_ok',
        'eventType': 'platform_api.upsert',
        'entityId': 'migu',
        'payload': {'api': _platformJson('migu')},
        'createdAt': DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
      },
    ]);

    expect(ImportedPlatformRegistry.contains('broken'), isFalse);
    expect(ImportedPlatformRegistry.contains('migu'), isTrue);
  });

  test('服务暴露当前平台列表供报告计数', () async {
    final store = newStore();
    await store.applyRemoteSnapshot([remote('migu'), remote('kuwo2')]);
    final service = newService(platforms: store);

    expect(service.platforms.map((item) => item.id).toSet(), {
      'migu',
      'kuwo2',
    });
  });

  test('未挂接 store 时下行事件安全跳过', () async {
    final service = newService();
    // 没有 attachPlatforms：不该抛空指针，也不该把整轮同步搞挂。
    final applied = await service.applyPulledEvents([
      {
        'eventId': 'evt_p3',
        'eventType': 'platform_api.upsert',
        'entityId': 'migu',
        'payload': {'api': _platformJson('migu')},
        'createdAt': DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
      },
    ]);
    expect(applied, isTrue);
    expect(ImportedPlatformRegistry.contains('migu'), isFalse);
  });
}
