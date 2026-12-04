import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/settings/presentation/imported_platform_provider.dart';
import 'package:koyze/features/settings/presentation/platform_api_edit_screen.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late StorageService storage;
  late ImportedPlatformStore store;
  late ImportedPlatform original;

  setUp(() async {
    ImportedPlatformRegistry.clearForTesting();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    storage = StorageService.forTesting(await SharedPreferences.getInstance());
    store = ImportedPlatformStore(storage: () async => storage);
    final source = jsonEncode({
      'platform': 'demo',
      'name': '示例平台',
      'shortName': '示例',
      'baseUrl': 'https://api.example.com',
      'calls': [
        for (final id in ['search', 'album'])
          {
            'id': id,
            'label': id,
            'url': '/$id',
            'response': {
              'listPath': 'songs',
              'fields': {'id': 'id', 'name': 'title'},
            },
          },
      ],
      'leaderboards': [
        {'id': 'weekly', 'name': '周榜'},
      ],
    });
    original = (await store.importJson(source, source: 'file', origin: 'demo.json')).platform;
  });

  tearDown(ImportedPlatformRegistry.clearForTesting);

  Future<void> pumpEditor(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [importedPlatformStoreProvider.overrideWithValue(store)],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(
              builder: (_) => const PlatformApiEditScreen(platformId: 'demo'),
            )),
            child: const Text('open'),
          ),
        )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> openCall(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('platform-api-edit-search'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Future<void> saveCall(WidgetTester tester) async {
    final save = find.widgetWithText(FilledButton, '保存');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
  }

  testWidgets('改名后即时生效，重启能读取改动并保留原导入来源', (tester) async {
    await pumpEditor(tester);
    expect(find.text('编辑接口'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('platform-api-edit-name')), '新的名字');
    await tester.enterText(find.byKey(const ValueKey('platform-api-edit-short-name')), '新名');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('open'), findsOneWidget);
    final current = ImportedPlatformRegistry.get('demo');
    expect(current?.api.name, '新的名字');
    expect(current?.api.shortName, '新名');
    final saved = decodeImportedPlatforms(storage.getString(ImportedPlatformStore.storageKey)).single;
    expect(saved.api.name, '新的名字');
    expect(saved.origin, 'demo.json');
  });

  testWidgets('保存接口地址与超时，并保留响应映射和能力声明', (tester) async {
    await pumpEditor(tester);
    await openCall(tester);
    await tester.enterText(find.byKey(const ValueKey('platform-api-call-url')), 'https://search.example.com/api');
    await tester.enterText(find.byKey(const ValueKey('platform-api-call-timeout')), '7');
    await saveCall(tester);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final api = ImportedPlatformRegistry.get('demo')!.api;
    expect(api.call('search')!.url, 'https://search.example.com/api');
    expect(api.call('search')!.timeoutSeconds, 7);
    expect(api.call('search')!.response!.fields, original.api.call('search')!.response!.fields);
    expect(api.call('album')!.url, '/album');
    expect(api.leaderboards.single.id, 'weekly');
  });

  testWidgets('非法地址停留在弹层，原导入配置保持有效', (tester) async {
    await pumpEditor(tester);
    await openCall(tester);
    await tester.enterText(find.byKey(const ValueKey('platform-api-call-url')), 'http://insecure.example.com');
    await saveCall(tester);

    expect(find.textContaining('HTTPS'), findsOneWidget);
    expect(ImportedPlatformRegistry.get('demo'), same(original));
  });
}
