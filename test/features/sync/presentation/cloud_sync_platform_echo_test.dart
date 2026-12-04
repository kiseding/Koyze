import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/cloud/domain/cloud_api_client.dart';
import 'package:koyze/features/sync/data/sync_cursor_store.dart';
import 'package:koyze/features/sync/data/sync_identity_store.dart';
import 'package:koyze/features/sync/data/sync_outbox_repository.dart';
import 'package:koyze/features/sync/domain/sync_phase1_service.dart';
import 'package:koyze/features/sync/presentation/cloud_sync_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 平台变更的差分上报与回声抑制。
///
/// 这里不测「配置内容对不对」（那是 storage 层的活），只测上行的**时机**：
/// 什么时候该记一条事件、什么时候一条都不该记。回声是同步链路最常见的坏法
/// ——远端把自己刚拿到的配置又当成用户改动传回去，两台设备来回推同一份。
Map<String, dynamic> _platformJson(String id, {String name = '平台'}) => {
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

ImportedPlatform _platform(String id, {String name = '平台'}) => ImportedPlatform(
  api: parsePlatformApiMap(_platformJson(id, name: name)),
  importedAt: DateTime.utc(2026, 5, 1),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    StorageService.resetInstanceForTesting();
    ImportedPlatformRegistry.clearForTesting();
    prefs = await SharedPreferences.getInstance();
  });

  Future<_Harness> harness() async {
    final phase1 = SyncPhase1Service(
      api: CloudApiClient(dio: Dio(), preferences: () async => prefs),
      identity: SyncIdentityStore(preferences: () async => prefs),
      cursor: SyncCursorStore(preferences: () async => prefs),
      outbox: SyncOutboxRepository(preferences: () async => prefs),
    );
    final notifier = CloudSyncNotifier(phase1: phase1, loggedIn: () => true);
    return _Harness(phase1: phase1, notifier: notifier);
  }

  test('新增平台记录一条 upsert，实体 id 是平台标识', () async {
    final h = await harness();
    h.notifier.platformsChanged([_platform('migu')]);
    await h.settle();

    final pending = await h.phase1.outbox.load();
    expect(pending, hasLength(1));
    expect(pending.single.eventType, 'platform_api.upsert');
    expect(pending.single.entityId, 'migu');
    // 整份配置都在 payload 里，不是只传 id。
    final api = pending.single.payload['api'] as Map;
    expect(jsonEncode(api), contains('"platform":"migu"'));
    h.notifier.dispose();
  });

  test('同一份配置再次上报不产生事件', () async {
    final h = await harness();
    h.notifier.platformsChanged([_platform('migu')]);
    await h.settle();
    h.notifier.platformsChanged([_platform('migu')]);
    await h.settle();

    expect(await h.phase1.pendingCount(), 1, reason: '内容没变就不该再记一条');
    h.notifier.dispose();
  });

  test('配置内容变化才记录，改导入时间不算', () async {
    final h = await harness();
    h.notifier.platformsChanged([_platform('migu', name: '旧名')]);
    await h.settle();

    // 只换 importedAt：指纹一致（只比 api 内容），不该产生事件。
    h.notifier.platformsChanged([
      ImportedPlatform(
        api: parsePlatformApiMap(_platformJson('migu', name: '旧名')),
        importedAt: DateTime.utc(2030, 1, 1),
      ),
    ]);
    await h.settle();
    expect(await h.phase1.pendingCount(), 1);

    // 改短名：内容变了，应当记一条。
    h.notifier.platformsChanged([_platform('migu', name: '新名')]);
    await h.settle();
    expect(await h.phase1.pendingCount(), 2);
    h.notifier.dispose();
  });

  test('删除平台记录 remove 事件', () async {
    final h = await harness();
    h.notifier.platformsChanged([_platform('migu')]);
    await h.settle();
    h.notifier.platformsChanged(const []);
    await h.settle();

    final pending = await h.phase1.outbox.load();
    expect(pending.map((event) => event.eventType), [
      'platform_api.upsert',
      'platform_api.remove',
    ]);
    expect(pending.last.entityId, 'migu');
    h.notifier.dispose();
  });

  test('应用远端期间不回声', () async {
    final h = await harness();
    h.notifier.platformsChanged([_platform('migu')]);
    await h.settle();
    final before = await h.phase1.pendingCount();

    // 模拟回灌：远端让本地多了一个平台，但这段变化不是用户改的。
    h.notifier.onApplyingRemote(true);
    h.notifier.platformsChanged([_platform('migu'), _platform('kuwo2')]);
    h.notifier.onApplyingRemote(false);
    await h.settle();

    expect(
      await h.phase1.pendingCount(),
      before,
      reason: '回灌期间的变化不该被当成用户改动再传回去',
    );
    h.notifier.dispose();
  });

  test('应用结束后基线已对齐，同一份远端列表不会被重复上传', () async {
    final h = await harness();
    h.notifier.onApplyingRemote(true);
    // 回灌期间即使监听没触发，基线也要在结束时对齐。
    h.notifier.onApplyingRemote(false);

    // 现在把「本地」写成与远端一致的样子，再报一次：应当没有事件。
    await ImportedPlatformStore(
      storage: () => StorageService.instance,
    ).applyRemoteSnapshot([_platform('migu')]);
    h.notifier.platformsChanged([_platform('migu')]);
    await h.settle();

    expect(await h.phase1.pendingCount(), 1, reason: '基线错位会重复上传一次');
    h.notifier.dispose();
  });
}

final class _Harness {
  _Harness({required this.phase1, required this.notifier});

  final SyncPhase1Service phase1;
  final CloudSyncNotifier notifier;

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }
}
