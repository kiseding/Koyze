import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_install.dart';
import 'package:koyze/core/music_source/platform/platform_api_override_store.dart';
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
  late PlatformApiOverrideStore overrideStore;

  setUp(() async {
    ImportedPlatformRegistry.clearForTesting();
    PlatformApiOverrideRegistry.clearForTesting();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    storage = StorageService.forTesting(await SharedPreferences.getInstance());
    importedStore = ImportedPlatformStore(storage: () async => storage);
    overrideStore = PlatformApiOverrideStore(storage: () async => storage);
  });

  tearDown(() {
    ImportedPlatformRegistry.clearForTesting();
    PlatformApiOverrideRegistry.clearForTesting();
  });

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
        overrideStore: overrideStore,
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
          overrideStore: overrideStore,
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
        overrideStore: overrideStore,
        source: 'file',
      );
      final bundle = await installPlatformApisJson(
        _bundleJson([_platform('alpha', name: 'alpha 改名'), _platform('beta')]),
        importedStore: importedStore,
        overrideStore: overrideStore,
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
          overrideStore: overrideStore,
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
          overrideStore: overrideStore,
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
        overrideStore: overrideStore,
        source: 'file',
      );

      expect(result.platformId, 'solo');
      expect(result.replaced, isFalse);
    });

    test('仓库里的示例平台包能导入，且带歌单与封面规则', () {
      // docs/platforms-bundle.json 是发给用户看的「一次装两个平台」示例，
      // 改了解析规则忘了同步它，用户照着复制就会导入失败。
      final raw = File('docs/platforms-bundle.json').readAsStringSync();
      final apis = parsePlatformApisJson(raw);

      expect(apis.map((api) => api.platformId), ['qishui', 'demo']);
      final demo = apis.last;
      expect(demo.playlist, isNotNull);
      expect(demo.playlist!.links.single.hosts, ['example.com']);
      expect(demo.playlist!.paging!.pageSize, 100);
      expect(demo.artwork!.upgrades, isNotEmpty);
    });
  });
}
