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
        'response': {
          'listPath': 'songs',
          'fields': {'id': 'id', 'name': 'name'},
        },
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
          'listPath': 'songs',
          'fields': {'id': 'id', 'name': 'name'},
        },
      },
    ],
  });

  test('内置 id 的配置也作为普通导入平台进入导入表', () async {
    final result = await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'file',
      origin: 'kg.json',
    );

    expect(result.replacedBuiltIn, isFalse);
    expect(result.platformId, 'kg');
    expect(result.name, '新狗');
    expect(ImportedPlatformRegistry.contains('kg'), isTrue);
    // 不再写进补丁表：补丁只服务于已废弃的内置平台机制。
    expect(storage.getString(PlatformApiOverrideStore.storageKey), isNull);

    final api = ImportedPlatformRegistry.get('kg')!.api;
    expect(api.name, '酷狗（新）');
    final request = api.resolve('search', {'keyword': '周杰伦'});
    expect(request.uri.host, 'new.example.com');
    expect(request.uri.path, '/search');
    expect(request.uri.queryParameters['kw'], '周杰伦');
  });

  test('导入写入本地存储，重启后仍是导入的配置', () async {
    await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'file',
    );

    ImportedPlatformRegistry.clearForTesting();
    final restored = decodeImportedPlatforms(
      storage.getString(ImportedPlatformStore.storageKey),
    );
    ImportedPlatformRegistry.hydrate(restored);
    expect(ImportedPlatformRegistry.get('kg')!.api.name, '酷狗（新）');
  });

  test('不同 id 的配置各自进导入表，互不干扰', () async {
    await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'file',
    );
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
    expect(ImportedPlatformRegistry.contains('kg'), isTrue);
    expect(ImportedPlatformRegistry.get('migu')!.api.name, '咪咕音乐');
  });

  test('编译期示例里含加密字节响应的配置无法作为纯配置导入', () async {
    // 零内置的代价：需要平台私有解码（bytes 响应）或签名的接口无法配置化，
    // 这正是「纯导入」只能覆盖明文接口的能力边界。
    final encrypted = builtInPlatformApis.firstWhere(
      (api) => api.calls.any((call) => call.responseType == 'bytes'),
      orElse: () => builtInPlatformApis.first,
    );
    if (encrypted.calls.any((call) => call.responseType == 'bytes')) {
      await expectLater(
        installPlatformApiJson(
          jsonEncode(encrypted.toJson()),
          importedStore: importedStore,
          overrideStore: overrideStore,
          source: 'file',
        ),
        throwsA(isA<PlatformApiImportException>()),
      );
      expect(ImportedPlatformRegistry.contains(encrypted.platformId), isFalse);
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
    expect(ImportedPlatformRegistry.contains('migu'), isFalse);

    final result = await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'link',
      expectedPlatformId: 'kg',
    );
    expect(result.platformId, 'kg');
    expect(ImportedPlatformRegistry.get('kg')!.api.name, '酷狗（新）');
  });

  test('链接读到的配置同样导入，带 BOM 也不影响', () async {
    final result = await installPlatformApiJson(
      '\uFEFF${kgJson()}',
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'link',
      origin: 'example.com',
    );

    expect(result.platformId, 'kg');
    expect(ImportedPlatformRegistry.contains('kg'), isTrue);
    expect(ImportedPlatformRegistry.get('kg')!.api.name, '酷狗（新）');
  });

  test('配置本身出错时不会留下半份状态', () async {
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
    expect(ImportedPlatformRegistry.contains('kg'), isFalse);
    expect(storage.getString(ImportedPlatformStore.storageKey), isNull);
  });

  test('同 id 再次导入会覆盖旧记录', () async {
    await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'file',
    );
    final result = await installPlatformApiJson(
      kgJson(),
      importedStore: importedStore,
      overrideStore: overrideStore,
      source: 'file',
    );

    expect(result.replaced, isTrue);
    expect(
      decodeImportedPlatforms(storage.getString(ImportedPlatformStore.storageKey))
          .length,
      1,
    );
  });
}
