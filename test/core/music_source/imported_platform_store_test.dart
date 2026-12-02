import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _platformJson(String id, {String name = '示例平台'}) => {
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

PlatformApi _api(String id) => parsePlatformApiMap(_platformJson(id));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StorageService storage;

  setUp(() async {
    ImportedPlatformRegistry.clearForTesting();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    storage = StorageService.forTesting(await SharedPreferences.getInstance());
  });

  ImportedPlatformStore newStore({int maxPlatforms = 20}) =>
      ImportedPlatformStore(
        storage: () async => storage,
        maxPlatforms: maxPlatforms,
      );

  test('导入后写入本地并进入注册表', () async {
    final outcome = await newStore().importJson(
      jsonEncode(_platformJson('migu')),
      source: 'file',
      origin: 'migu.json',
    );

    expect(outcome.replaced, isFalse);
    expect(outcome.platform.id, 'migu');
    expect(ImportedPlatformRegistry.contains('migu'), isTrue);
    expect(ImportedPlatformRegistry.displayName('migu'), 'MIGU');

    final stored = decodeImportedPlatforms(
      storage.getString(ImportedPlatformStore.storageKey),
    );
    expect(stored, hasLength(1));
    expect(stored.single.api.platformId, 'migu');
    expect(stored.single.origin, 'migu.json');
  });

  test('同 id 再次导入视为更新，不会出现两份', () async {
    final store = newStore();
    await store.importApi(_api('migu'), source: 'file');
    final outcome = await store.importApi(
      _api('migu'),
      source: 'link',
      origin: 'example.com',
    );

    expect(outcome.replaced, isTrue);
    expect(ImportedPlatformRegistry.platforms, hasLength(1));
    expect(ImportedPlatformRegistry.platforms.single.source, 'link');
    expect(ImportedPlatformRegistry.platforms.single.origin, 'example.com');
  });

  test('删除后注册表与本地存储一起清掉', () async {
    final store = newStore();
    await store.importApi(_api('migu'), source: 'file');

    await store.remove('migu');

    expect(ImportedPlatformRegistry.contains('migu'), isFalse);
    expect(
      decodeImportedPlatforms(
        storage.getString(ImportedPlatformStore.storageKey),
      ),
      isEmpty,
    );
  });

  test('超过上限时拒绝导入', () async {
    final store = newStore(maxPlatforms: 1);
    await store.importApi(_api('migu'), source: 'file');

    expect(
      () => store.importApi(_api('kugou2'), source: 'file'),
      throwsA(isA<PlatformApiImportException>()),
    );
    expect(ImportedPlatformRegistry.platforms, hasLength(1));
  });

  test('曾被视为内置的平台 id 在存储层可正常导入', () async {
    // 应用不内置平台，tx 只是普通 id。
    await newStore().importApi(_api('tx'), source: 'file');
    expect(ImportedPlatformRegistry.get('tx'), isNotNull);
  });

  test('本地数据损坏时整体退回空列表', () {
    expect(decodeImportedPlatforms('{broken'), isEmpty);
    expect(decodeImportedPlatforms(null), isEmpty);
  });

  test('跳过校验不过的单条记录，保留其余', () {
    final raw = jsonEncode({
      'version': 1,
      'platforms': [
        {'api': _platformJson('migu'), 'importedAt': '2026-01-01T00:00:00Z'},
        // all 是虚拟来源 id，仍被拒绝；曾被视为内置的 kg 现在是合法导入 id。
        {'api': _platformJson('all')},
        {'nonsense': true},
      ],
    });

    final decoded = decodeImportedPlatforms(raw);
    expect(decoded, hasLength(1));
    expect(decoded.single.id, 'migu');
  });

  test('兼容没有 version 外壳的旧列表', () {
    final raw = jsonEncode([
      {'api': _platformJson('migu')},
    ]);
    expect(decodeImportedPlatforms(raw), hasLength(1));
  });
}
