import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/built_in_source_manager.dart';
import 'package:koyze/core/music_source/platform/kg_source.dart';
import 'package:koyze/core/music_source/platform/platform_api_catalog.dart';
import 'package:koyze/core/music_source/platform/platform_api_edit.dart';
import 'package:koyze/core/music_source/platform/platform_api_override_store.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(PlatformApiOverrideRegistry.clearForTesting);
  tearDown(PlatformApiOverrideRegistry.clearForTesting);

  PlatformApiOverride renameOnly([String name = '我的酷狗']) {
    return buildPlatformApiOverride(
      base: kugouApi,
      name: name,
      shortName: '酷狗A',
      calls: {for (final call in kugouApi.calls) call.id: call},
      now: DateTime.utc(2026, 12, 1),
    );
  }

  test('保存后写盘、读回、生效，并能恢复默认', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final preferences = await SharedPreferences.getInstance();
    final storage = StorageService.forTesting(preferences);
    final store = PlatformApiOverrideStore(storage: () async => storage);

    await store.save(renameOnly());

    expect(PlatformApiOverrideRegistry.name('kg'), '我的酷狗');
    expect(effectiveBuiltInPlatformApi('kg').name, '我的酷狗');

    final raw = preferences.getString(PlatformApiOverrideStore.storageKey);
    final decoded = decodePlatformApiOverrides(raw);
    expect(decoded, hasLength(1));
    expect(decoded.single.name, '我的酷狗');

    PlatformApiOverrideRegistry.clearForTesting();
    PlatformApiOverrideRegistry.hydrate(decoded);
    expect(effectiveBuiltInPlatformApi('kg').shortName, '酷狗A');

    await store.reset('kg');
    expect(PlatformApiOverrideRegistry.contains('kg'), isFalse);
    expect(effectiveBuiltInPlatformApi('kg').name, kugouApi.name);
    expect(
      decodePlatformApiOverrides(
        preferences.getString(PlatformApiOverrideStore.storageKey),
      ),
      isEmpty,
    );
  });

  test('内置音源读到补丁后的名称与地址', () {
    PlatformApiOverrideRegistry.hydrate([
      PlatformApiOverride(
        platformId: 'kg',
        name: '我的酷狗',
        calls: {
          'search': const PlatformApiCallPatch(
            url: 'https://search.example.com/api',
          ),
        },
        updatedAt: DateTime.utc(2026, 12, 1),
      ),
    ]);

    final kg = BuiltInSourceManager.builtInPlatforms()
        .whereType<KgSource>()
        .single;
    expect(kg.name, '我的酷狗');
    expect(kg.api.call('search')!.url, 'https://search.example.com/api');
    expect(kg.api.call('album')!.url, kugouApi.call('album')!.url);
  });

  test('非可编辑平台拒绝保存', () async {
    final store = PlatformApiOverrideStore(
      storage: () async => throw StateError('不应该写盘'),
    );
    expect(
      () => store.save(
        PlatformApiOverride(
          platformId: 'mg',
          name: '咪咕改',
          updatedAt: DateTime.utc(2026, 12, 1),
        ),
      ),
      throwsA(isA<PlatformApiEditException>()),
    );
  });

  test('四家内置平台都读自己的补丁', () {
    PlatformApiOverrideRegistry.hydrate([
      for (final id in ['tx', 'kw', 'wy'])
        PlatformApiOverride(
          platformId: id,
          name: '$id 改名',
          updatedAt: DateTime.utc(2026, 12, 1),
        ),
    ]);

    final names = {
      for (final platform in BuiltInSourceManager.builtInPlatforms())
        platform.id: platform.name,
    };
    expect(names['tx'], 'tx 改名');
    expect(names['kw'], 'kw 改名');
    expect(names['wy'], 'wy 改名');
    expect(names['kg'], kugouApi.name);
  });

  test('坏掉的存储不会拖垮启动', () {
    expect(decodePlatformApiOverrides('not json'), isEmpty);
    expect(decodePlatformApiOverrides('{"overrides":"nope"}'), isEmpty);
    expect(
      decodePlatformApiOverrides(
        '{"overrides":[{"platform":"kg","name":"A"},{"platform":"kg"}]}',
      ),
      hasLength(1),
    );
  });
}
