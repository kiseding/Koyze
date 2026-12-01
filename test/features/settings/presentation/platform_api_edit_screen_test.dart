import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_catalog.dart';
import 'package:koyze/core/music_source/platform/platform_api_edit.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_override_store.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/settings/presentation/platform_api_edit_screen.dart';
import 'package:koyze/features/settings/presentation/platform_override_provider.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late StorageService storage;

  setUp(() async {
    PlatformApiOverrideRegistry.clearForTesting();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    storage = StorageService.forTesting(await SharedPreferences.getInstance());
  });

  tearDown(PlatformApiOverrideRegistry.clearForTesting);

  Future<void> pumpEditor(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformApiOverrideStoreProvider.overrideWithValue(
            PlatformApiOverrideStore(storage: () async => storage),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const PlatformApiEditScreen(platformId: 'kg'),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('改名后保存，补丁写进注册表并返回上一页', (tester) async {
    await pumpEditor(tester);

    expect(find.text('编辑接口'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('platform-api-edit-name')),
      '我的酷狗',
    );
    await tester.enterText(
      find.byKey(const ValueKey('platform-api-edit-short-name')),
      '酷狗A',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final override = PlatformApiOverrideRegistry.get('kg');
    expect(override, isNotNull);
    expect(override!.name, '我的酷狗');
    expect(override.shortName, '酷狗A');
    expect(override.applyTo(kugouApi).name, '我的酷狗');
    expect(find.text('open'), findsOneWidget);

    // 写盘后重启也能读回来。
    final decoded = decodePlatformApiOverrides(
      storage.getString(PlatformApiOverrideStore.storageKey),
    );
    expect(decoded.single.name, '我的酷狗');
  });

  testWidgets('改一条接口的地址与超时，整页保存后生效', (tester) async {
    await pumpEditor(tester);

    final row = find.byKey(const ValueKey('platform-api-edit-search'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('platform-api-call-url')),
      'https://search.example.com/api',
    );
    await tester.enterText(
      find.byKey(const ValueKey('platform-api-call-timeout')),
      '7',
    );
    final sheetSave = find.widgetWithText(FilledButton, '保存');
    await tester.ensureVisible(sheetSave);
    await tester.tap(sheetSave);
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final override = PlatformApiOverrideRegistry.get('kg');
    expect(override, isNotNull);
    final patch = override!.calls['search'];
    expect(patch, isNotNull);
    expect(patch!.url, 'https://search.example.com/api');
    expect(patch.timeoutSeconds, 7);

    final applied = override.applyTo(kugouApi);
    expect(applied.call('search')!.url, 'https://search.example.com/api');
    expect(applied.call('search')!.timeoutSeconds, 7);
    // 没碰过的接口保持原样。
    expect(applied.call('album')!.url, kugouApi.call('album')!.url);
  });

  testWidgets('非法地址会拦在弹层里，不会写入补丁', (tester) async {
    await pumpEditor(tester);

    final row = find.byKey(const ValueKey('platform-api-edit-search'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('platform-api-call-url')),
      'http://insecure.example.com',
    );
    final sheetSave = find.widgetWithText(FilledButton, '保存');
    await tester.ensureVisible(sheetSave);
    await tester.tap(sheetSave);
    await tester.pumpAndSettle();

    expect(find.textContaining('HTTPS'), findsOneWidget);
    expect(PlatformApiOverrideRegistry.contains('kg'), isFalse);
  });

  testWidgets('替换后的平台按导入的配置编辑，保存后替换仍在', (tester) async {
    final replacement = parsePlatformApiMap({
      'platform': 'kg',
      'name': '导入版酷狗',
      'shortName': '导入狗',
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
    }, mode: PlatformApiParseMode.builtInReplacement);
    PlatformApiOverrideRegistry.hydrate([
      PlatformApiOverride(
        platformId: 'kg',
        replacement: replacement,
        updatedAt: DateTime.utc(2026, 12, 1),
      ),
    ]);

    await pumpEditor(tester);

    // 页面上看到的是替换后的名字与接口，而不是内置的那一套。
    expect(find.text('导入版酷狗'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('platform-api-edit-search')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('platform-api-edit-album')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('platform-api-edit-name')),
      '再改一次',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final override = PlatformApiOverrideRegistry.get('kg');
    expect(override, isNotNull);
    expect(override!.replacement, isNotNull);
    expect(override.name, '再改一次');
    final applied = override.applyTo(kugouApi);
    expect(applied.name, '再改一次');
    expect(applied.call('search')!.url, '/search');
    expect(applied.call('album'), isNull);
  });
}
