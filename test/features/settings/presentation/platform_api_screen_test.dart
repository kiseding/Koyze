import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_import_source.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/settings/presentation/imported_platform_provider.dart';
import 'package:koyze/features/settings/presentation/platform_api_screen.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 链接导入的来源换成固定文本，避免测试里真的发网络请求。
class _StubImportSource extends PlatformApiImportSource {
  _StubImportSource(this.payload) : super(dio: Dio());

  final String payload;
  final List<String> fetched = <String>[];

  @override
  Future<String> fetch(String rawUrl) async {
    fetched.add(rawUrl);
    return payload;
  }
}

void main() {
  setUp(() {
    ImportedPlatformRegistry.clearForTesting();
  });

  testWidgets('导入的平台会出现在列表里，并可以删除', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    ImportedPlatformRegistry.upsert(
      ImportedPlatform(
        api: parsePlatformApiMap({
          'platform': 'migu',
          'name': '咪咕音乐',
          'shortName': '咪咕',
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
        }),
        importedAt: DateTime(2026, 1, 1),
        source: 'file',
        origin: 'migu.json',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          importedPlatformStoreProvider.overrideWithValue(
            ImportedPlatformStore(storage: () async => storage),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PlatformApiScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('咪咕'), findsOneWidget);
    await tester.tap(find.text('咪咕'));
    await tester.pumpAndSettle();

    expect(find.text('咪咕音乐'), findsOneWidget);
    expect(find.text('导入'), findsOneWidget);
    expect(find.text('来源：migu.json'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(ImportedPlatformRegistry.contains('migu'), isFalse);
    expect(find.text('咪咕'), findsNothing);
  });

  testWidgets('从链接导入内置平台 id 时整份替换，不进导入表', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final source = _StubImportSource(
      jsonEncode({
        'platform': 'kg',
        'name': '酷狗（链接）',
        'shortName': '链接狗',
        'baseUrl': 'https://link.example.com',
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
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          importedPlatformStoreProvider.overrideWithValue(
            ImportedPlatformStore(storage: () async => storage),
          ),
          platformApiImportSourceProvider.overrideWithValue(source),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PlatformApiScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从链接导入'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'https://example.com/kg.json',
    );
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();

    expect(source.fetched, ['https://example.com/kg.json']);
    // 链接读到的配置作为普通导入平台保存（不再有内置替换）。
    expect(ImportedPlatformRegistry.contains('kg'), isTrue);
    final api = ImportedPlatformRegistry.get('kg')!.api;
    expect(api.name, '酷狗（链接）');
    expect(api.shortName, '链接狗');
    expect(
      api.resolve('search', {'keyword': '周杰伦'}).uri.host,
      'link.example.com',
    );
    // 页面停在刚导入的平台。
    expect(find.text('酷狗（链接）'), findsOneWidget);
  });

  testWidgets('导入平台有换 API 入口，可用链接重新导入同 id 配置', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    // 先导入一个平台，设置页才会列出它。
    ImportedPlatformRegistry.upsert(
      ImportedPlatform(
        api: parsePlatformApiMap({
          'platform': 'kg',
          'name': '酷狗音乐',
          'shortName': '酷狗',
          'baseUrl': 'https://old.example.com',
          'calls': [
            {
              'id': 'search',
              'label': '搜索',
              'method': 'GET',
              'url': 'https://old.example.com/search',
              'response': {
                'listPath': 'songs',
                'fields': {'id': 'id', 'name': 'name'},
              },
            },
          ],
        }),
        importedAt: DateTime(2026, 1, 1),
      ),
    );
    addTearDown(ImportedPlatformRegistry.clearForTesting);
    final source = _StubImportSource(
      jsonEncode({
        'platform': 'kg',
        'name': '酷狗（换了）',
        'shortName': '换了',
        'baseUrl': 'https://swap.example.com',
        'calls': [
          {
            'id': 'search',
            'label': '搜索',
            'method': 'GET',
            'url': 'https://swap.example.com/search',
            'response': {
              'listPath': 'songs',
              'fields': {'id': 'id', 'name': 'name'},
            },
          },
        ],
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          importedPlatformStoreProvider.overrideWithValue(
            ImportedPlatformStore(storage: () async => storage),
          ),
          platformApiImportSourceProvider.overrideWithValue(source),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PlatformApiScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 导入的平台有「换 API」入口。
    expect(find.text('换 API'), findsOneWidget);
    await tester.tap(find.text('换 API'));
    await tester.pumpAndSettle();
    expect(find.text('替换「酷狗音乐」的 API'), findsOneWidget);
    expect(find.text('从文件替换'), findsOneWidget);
    expect(find.text('从链接替换'), findsOneWidget);

    await tester.tap(find.text('从链接替换'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'https://example.com/kg.json',
    );
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();

    expect(source.fetched, ['https://example.com/kg.json']);
    expect(ImportedPlatformRegistry.get('kg')!.api.name, '酷狗（换了）');
    expect(find.text('酷狗（换了）'), findsOneWidget);
  });

  testWidgets('换 API 时选到别的平台会被拒绝', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    // 先导入 kg，再在 kg 页尝试换进一份 tx 配置，应被拒绝。
    ImportedPlatformRegistry.upsert(
      ImportedPlatform(
        api: parsePlatformApiMap({
          'platform': 'kg',
          'name': '酷狗音乐',
          'shortName': '酷狗',
          'baseUrl': 'https://old.example.com',
          'calls': [
            {
              'id': 'search',
              'label': '搜索',
              'method': 'GET',
              'url': 'https://old.example.com/search',
              'response': {
                'listPath': 'songs',
                'fields': {'id': 'id', 'name': 'name'},
              },
            },
          ],
        }),
        importedAt: DateTime(2026, 1, 1),
      ),
    );
    addTearDown(ImportedPlatformRegistry.clearForTesting);
    final source = _StubImportSource(
      jsonEncode({
        'platform': 'tx',
        'name': 'QQ 音乐',
        'shortName': 'QQ',
        'baseUrl': 'https://tx.example.com',
        'calls': [
          {
            'id': 'search',
            'label': '搜索',
            'method': 'GET',
            'url': 'https://tx.example.com/search',
            'response': {
              'listPath': 'songs',
              'fields': {'id': 'id', 'name': 'name'},
            },
          },
        ],
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          importedPlatformStoreProvider.overrideWithValue(
            ImportedPlatformStore(storage: () async => storage),
          ),
          platformApiImportSourceProvider.overrideWithValue(source),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PlatformApiScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('换 API'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从链接替换'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'https://example.com/tx.json',
    );
    await tester.tap(find.text('替换'));
    await tester.pumpAndSettle();

    // 弹层停在原地，kg 没被改，tx 也没被偷偷导入。
    expect(find.text('从链接替换'), findsOneWidget);
    expect(ImportedPlatformRegistry.get('kg')!.api.name, '酷狗音乐');
    expect(ImportedPlatformRegistry.contains('tx'), isFalse);
  });

  testWidgets('平台接口标题左对齐贴着返回键', (tester) async {
    final api = parsePlatformApiMap({
      'platform': 'migu',
      'name': '咪咕音乐',
      'shortName': '咪咕',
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
    });

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PlatformApiScreen(apis: [api]),
      ),
    );
    await tester.pumpAndSettle();

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.centerTitle, isFalse);
    expect(appBar.titleSpacing, 0);
    expect(find.text('平台接口'), findsOneWidget);
  });
}
