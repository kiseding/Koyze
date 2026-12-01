import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_catalog.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_install.dart';
import 'package:koyze/core/music_source/platform/platform_api_override_store.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  String kgJson() => jsonEncode({
    'platform': 'kg',
    'name': '酷狗（新）',
    'shortName': '新狗',
    'baseUrl': 'https://new.example.com',
    'calls': [
      {
        'id': 'search',
        'label': '搜索',
        'method': 'GET',
        'url': '/search',
        'query': {'kw': '{keyword}'},
      },
    ],
  });

  String miguJson() => jsonEncode({
    'platform': 'migu',
    'name': '咪咕音乐',
    'shortName': '咪咕',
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
  });

  test('内置 id 的文件写成整份替换，不进导入表', () async {
    final result = await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'file',
      origin: 'kg.json',
    );

    expect(result.replacedBuiltIn, isTrue);
    expect(result.platformId, 'kg');
    expect(result.name, '新狗');
    expect(ImportedPlatformRegistry.contains('kg'), isFalse);

    final effective = effectiveBuiltInPlatformApi('kg');
    expect(effective.name, '酷狗（新）');
    final request = effective.resolve('search', {'keyword': '周杰伦'});
    expect(request.uri.host, 'new.example.com');
    expect(request.uri.path, '/search');
    expect(request.uri.queryParameters['kw'], '周杰伦');
    // 替换里没有的接口不会回落到内置值。
    expect(effective.call('album'), isNull);
  });

  test('替换写入本地存储，重启后仍是替换后的配置', () async {
    await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'file',
    );

    PlatformApiOverrideRegistry.clearForTesting();
    final raw = storage.getString(PlatformApiOverrideStore.storageKey);
    PlatformApiOverrideRegistry.hydrate(decodePlatformApiOverrides(raw));
    expect(effectiveBuiltInPlatformApi('kg').name, '酷狗（新）');
    expect(builtInPlatformIsReplaced('kg'), isTrue);
    expect(builtInPlatformShortName('kg'), '新狗');
  });

  test('其它 id 仍然走导入表，两份存储互不干扰', () async {
    final result = await installPlatformApiJson(
      miguJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'link',
      origin: 'example.com',
    );

    expect(result.replacedBuiltIn, isFalse);
    expect(result.platformId, 'migu');
    expect(result.replaced, isFalse);
    expect(ImportedPlatformRegistry.contains('migu'), isTrue);
    expect(PlatformApiOverrideRegistry.contains('migu'), isFalse);
    expect(storage.getString(PlatformApiOverrideStore.storageKey), isNull);
  });

  test('四家内置平台导出的配置都能整份替换回来', () async {
    for (final api in builtInPlatformApis) {
      PlatformApiOverrideRegistry.clearForTesting();
      final result = await installPlatformApiJson(
        jsonEncode(api.toJson()),
        importedStore: importedStore,
        overrideStore: overrideStore,
        source: 'file',
        origin: '${api.platformId}.json',
      );

      expect(result.replacedBuiltIn, isTrue, reason: api.platformId);
      expect(result.platformId, api.platformId);
      expect(builtInPlatformIsReplaced(api.platformId), isTrue);
      expect(
        effectiveBuiltInPlatformApi(api.platformId).calls.length,
        api.calls.length,
        reason: api.platformId,
      );
      expect(ImportedPlatformRegistry.contains(api.platformId), isFalse);
    }
  });

  test('指定平台时，只接受这个平台的配置', () async {
    await expectLater(
      installPlatformApiJson(
        miguJson(),
        importedStore: importedStore,
        overrideStore: overrideStore,
        source: 'file',
        expectedPlatformId: 'kg',
      ),
      throwsA(
        isA<PlatformApiImportException>().having(
          (error) => error.message,
          'message',
          allOf(contains('migu'), contains('酷狗')),
        ),
      ),
    );
    expect(PlatformApiOverrideRegistry.contains('kg'), isFalse);
    expect(ImportedPlatformRegistry.contains('migu'), isFalse);

    final result = await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'link',
      expectedPlatformId: 'kg',
    );
    expect(result.replacedBuiltIn, isTrue);
    expect(effectiveBuiltInPlatformApi('kg').name, '酷狗（新）');
  });

  test('链接读到的配置同样整份替换，带 BOM 也不影响', () async {
    final result = await installPlatformApiJson(
      '\uFEFF${kgJson()}',
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'link',
      origin: 'example.com',
    );

    expect(result.replacedBuiltIn, isTrue);
    expect(PlatformApiOverrideRegistry.contains('kg'), isTrue);
    expect(effectiveBuiltInPlatformApi('kg').name, '酷狗（新）');
    expect(ImportedPlatformRegistry.contains('kg'), isFalse);
  });

  test('替换配置本身出错时不会留下半份状态', () async {
    final broken = jsonEncode({
      'platform': 'kg',
      'name': '酷狗',
      'calls': [
        {
          'id': 'search',
          'label': '搜索',
          'method': 'GET',
          'url': 'http://insecure.example.com/search',
        },
      ],
    });

    await expectLater(
      installPlatformApiJson(
        broken,
        importedStore: importedStore,
        overrideStore: overrideStore,
        source: 'file',
      ),
      throwsA(isA<PlatformApiImportException>()),
    );
    expect(PlatformApiOverrideRegistry.contains('kg'), isFalse);
    expect(ImportedPlatformRegistry.contains('kg'), isFalse);
  });

  test('旧版本留下的同 id 导入记录会被替换流程清掉', () async {
    ImportedPlatformRegistry.upsert(
      ImportedPlatform(
        api: parsePlatformApiMap(
          jsonDecode(kgJson()).cast<String, dynamic>(),
          mode: PlatformApiParseMode.builtInReplacement,
        ),
        importedAt: DateTime.utc(2026, 1, 1),
      ),
    );

    final result = await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'file',
    );

    expect(result.replacedBuiltIn, isTrue);
    expect(ImportedPlatformRegistry.contains('kg'), isFalse);
    expect(
      decodeImportedPlatforms(
        storage.getString(ImportedPlatformStore.storageKey),
      ),
      isEmpty,
    );
  });
}
