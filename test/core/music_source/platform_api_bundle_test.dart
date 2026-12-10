import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_install.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _platform(String id, {String? name}) => {
  'platform': id,
  'name': name ?? '$id 平台',
  'shortName': id,
  'baseUrl': 'https://$id.example.com',
  'calls': [
    {
      'id': 'search',
      'label': '搜索',
      'method': 'GET',
      'url': '/search',
      'query': {'kw': '{keyword}'},
      'response': {
        'listPath': 'songs',
        'fields': {'id': 'id', 'name': 'name'},
      },
    },
  ],
};

String _bundleJson(List<Map<String, Object?>> platforms) =>
    jsonEncode({'format': 'koyze-platform-api/1', 'platforms': platforms});

void main() {
  late StorageService storage;
  late ImportedPlatformStore importedStore;

  setUp(() async {
    ImportedPlatformRegistry.clearForTesting();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    storage = StorageService.forTesting(await SharedPreferences.getInstance());
    importedStore = ImportedPlatformStore(storage: () async => storage);
  });

  tearDown(ImportedPlatformRegistry.clearForTesting);

  group('平台包解析', () {
    test('platforms 数组能一次解析出多个平台', () {
      final apis = parsePlatformApisJson(
        _bundleJson([_platform('alpha'), _platform('beta')]),
      );

      expect(apis.map((api) => api.platformId), ['alpha', 'beta']);
      expect(apis.first.name, 'alpha 平台');
    });

    test('顶层数组也算平台包', () {
      final apis = parsePlatformApisJson(
        jsonEncode([_platform('alpha'), _platform('beta')]),
      );

      expect(apis.map((api) => api.platformId), ['alpha', 'beta']);
    });

    test('单平台配置仍然只解析出一个', () {
      final apis = parsePlatformApisJson(jsonEncode(_platform('solo')));

      expect(apis.single.platformId, 'solo');
      // 旧的单平台入口保持可用。
      expect(
        parsePlatformApiJson(jsonEncode(_platform('solo'))).platformId,
        'solo',
      );
    });

    test('单平台入口遇到平台包会明确报错，而不是只装第一个', () {
      expect(
        () => parsePlatformApiJson(
          _bundleJson([_platform('alpha'), _platform('beta')]),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('2 个平台'),
          ),
        ),
      );
    });

    test('空平台包、重复 id、非对象项都会被拒', () {
      expect(
        () => parsePlatformApisJson(jsonEncode({'platforms': []})),
        throwsA(isA<PlatformApiImportException>()),
      );
      expect(
        () => parsePlatformApisJson(
          _bundleJson([_platform('alpha'), _platform('alpha')]),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('不止一次'),
          ),
        ),
      );
      expect(
        () => parsePlatformApisJson(
          jsonEncode({
            'platforms': ['not-a-map'],
          }),
        ),
        throwsA(isA<PlatformApiImportException>()),
      );
      expect(
        () => parsePlatformApisJson(jsonEncode({'platforms': 'oops'})),
        throwsA(isA<PlatformApiImportException>()),
      );
    });

    test('peek 能读出多个 id，坏配置返回空', () {
      expect(
        peekPlatformApiIds(
          _bundleJson([_platform('alpha'), _platform('beta')]),
        ),
        ['alpha', 'beta'],
      );
      expect(peekPlatformApiIds('{}'), isEmpty);
      expect(peekPlatformApiIds('not json'), isEmpty);
    });
  });

  group('平台包安装', () {
    test('一包装入全部平台', () async {
      final bundle = await installPlatformApisJson(
        _bundleJson([_platform('alpha'), _platform('beta')]),
        importedStore: importedStore,
        source: 'file',
        origin: 'bundle.json',
      );

      expect(bundle.count, 2);
      expect(bundle.isSingle, isFalse);
      expect(bundle.platformIds, ['alpha', 'beta']);
      expect(
        ImportedPlatformRegistry.platforms.map((item) => item.id),
        containsAll(['alpha', 'beta']),
      );
      expect(ImportedPlatformRegistry.get('alpha')!.origin, 'bundle.json');
    });

    test('包里有一个坏平台时整包不落地', () async {
      final raw = jsonEncode({
        'platforms': [
          _platform('alpha'),
          // 少了 calls，解析必然失败。
          {'platform': 'broken', 'name': '坏的', 'baseUrl': 'https://x.test'},
        ],
      });

      await expectLater(
        installPlatformApisJson(
          raw,
          importedStore: importedStore,
            source: 'file',
        ),
        throwsA(isA<PlatformApiImportException>()),
      );
      expect(ImportedPlatformRegistry.platforms, isEmpty);
    });

    test('同 id 视为更新，并报告更新数量', () async {
      await installPlatformApisJson(
        _bundleJson([_platform('alpha')]),
        importedStore: importedStore,
        source: 'file',
      );
      final bundle = await installPlatformApisJson(
        _bundleJson([_platform('alpha', name: 'alpha 改名'), _platform('beta')]),
        importedStore: importedStore,
        source: 'file',
      );

      expect(bundle.updatedCount, 1);
      expect(ImportedPlatformRegistry.get('alpha')!.api.name, 'alpha 改名');
    });

    test('换 API 入口不接受平台包', () async {
      await expectLater(
        installPlatformApisJson(
          _bundleJson([_platform('alpha'), _platform('beta')]),
          importedStore: importedStore,
            source: 'file',
          expectedPlatformId: 'alpha',
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('换 API'),
          ),
        ),
      );
      expect(ImportedPlatformRegistry.platforms, isEmpty);
    });

    test('超出平台总数上限时整包拒绝', () async {
      final small = ImportedPlatformStore(
        storage: () async => storage,
        maxPlatforms: 1,
      );

      await expectLater(
        installPlatformApisJson(
          _bundleJson([_platform('alpha'), _platform('beta')]),
          importedStore: small,
            source: 'file',
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('最多只能导入'),
          ),
        ),
      );
      expect(ImportedPlatformRegistry.platforms, isEmpty);
    });

    test('单平台配置走单平台结果，兼容旧调用', () async {
      final result = await installPlatformApiJson(
        jsonEncode(_platform('solo')),
        importedStore: importedStore,
        source: 'file',
      );

      expect(result.platformId, 'solo');
      expect(result.replaced, isFalse);
    });

    test('五个平台组成的包在一次注册表更新中发布并可重新加载', () async {
      const ids = ['alpha', 'beta', 'gamma', 'delta', 'epsilon'];
      final changes = ImportedPlatformRegistry.changes;
      final updates = <List<String>>[];
      void onChange() => updates.add(changes.value.map((item) => item.id).toList());
      changes.addListener(onChange);
      addTearDown(() => changes.removeListener(onChange));

      await installPlatformApisJson(
        _bundleJson([for (final id in ids) _platform(id)]),
        importedStore: importedStore,
        source: 'file',
      );

      expect(updates, [ids]);
      final persisted = decodeImportedPlatforms(
        storage.getString(ImportedPlatformStore.storageKey),
      );
      expect(persisted.map((item) => item.id), ids);
    });

    test('勾选后只导入被勾选的平台', () async {
      final bundle = await installPlatformApisJson(
        _bundleJson([_platform('alpha'), _platform('beta')]),
        importedStore: importedStore,
        source: 'file',
        platformIds: {'beta'},
      );

      expect(bundle.count, 1);
      expect(bundle.platformIds, ['beta']);
      expect(
        ImportedPlatformRegistry.platforms.map((item) => item.id),
        ['beta'],
      );
    });

    test('勾选顺序决定导入平台顺序，搜索与榜单都按它排列', () async {
      final bundle = await installPlatformApisJson(
        _bundleJson([_platform('alpha'), _platform('beta'), _platform('gamma')]),
        importedStore: importedStore,
        source: 'file',
        platformIds: ['gamma', 'alpha'],
      );

      expect(bundle.platformIds, ['gamma', 'alpha']);
      expect(
        ImportedPlatformRegistry.platforms.map((item) => item.id),
        ['gamma', 'alpha'],
      );
      final persisted = decodeImportedPlatforms(
        storage.getString(ImportedPlatformStore.storageKey),
      );
      expect(persisted.map((item) => item.id), ['gamma', 'alpha']);
    });

    test('重新导入已有平台时按新顺序整体换位，其它平台相对顺序不变', () async {
      await installPlatformApisJson(
        _bundleJson([_platform('alpha'), _platform('beta'), _platform('gamma')]),
        importedStore: importedStore,
        source: 'file',
      );

      // 把 alpha/beta 调整成 beta、alpha：这一组整体留在原来的位置（最前），
      // gamma 不动。
      await installPlatformApisJson(
        _bundleJson([_platform('alpha'), _platform('beta')]),
        importedStore: importedStore,
        source: 'file',
        platformIds: ['beta', 'alpha'],
      );

      expect(
        ImportedPlatformRegistry.platforms.map((item) => item.id),
        ['beta', 'alpha', 'gamma'],
      );
    });

    test('一个都不勾选时直接拒绝，不落盘', () async {
      await expectLater(
        installPlatformApisJson(
          _bundleJson([_platform('alpha'), _platform('beta')]),
          importedStore: importedStore,
          source: 'file',
          platformIds: const <String>{},
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('没有勾选'),
          ),
        ),
      );
      expect(ImportedPlatformRegistry.platforms, isEmpty);
    });
  });
}
