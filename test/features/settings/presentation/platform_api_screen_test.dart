import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_import_source.dart';
import 'package:koyze/core/music_source/platform/platform_api_override_store.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/settings/presentation/imported_platform_provider.dart';
import 'package:koyze/features/settings/presentation/platform_api_screen.dart';
import 'package:koyze/features/settings/presentation/platform_override_provider.dart';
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
    PlatformApiOverrideRegistry.clearForTesting();
  });

  testWidgets('换 API 按钮位于平台信息右侧，窄屏不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PlatformApiScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final name = tester.getRect(find.text('QQ音乐'));
    final details = tester.getRect(find.textContaining('https://'));
    final replace = tester.getRect(find.text('换 API'));

    expect(replace.left, greaterThan(name.right));
    expect(replace.left, greaterThan(details.right));
    expect(replace.bottom, greaterThan(name.top));
    expect(replace.top, lessThan(details.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('平台接口页按平台切换并展开接口详情', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const PlatformApiScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 默认展示第一个平台 QQ，四个平台都可切换。
    expect(find.text('QQ'), findsOneWidget);
    expect(find.text('酷我'), findsOneWidget);
    expect(find.text('网易'), findsOneWidget);
    expect(find.text('酷狗'), findsOneWidget);
    expect(find.text('QQ音乐'), findsOneWidget);

    // 四家内置平台都能改接口，页头都有编辑按钮；默认选中的 QQ 也一样。
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

    await tester.tap(find.text('酷狗'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

    await tester.tap(find.text('酷我'));
    await tester.pumpAndSettle();
    expect(find.text('酷我音乐'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

    // 展开搜索接口：参数名与备注都应该出现。
    final card = find.byKey(const ValueKey('platform-api-kw-search'));
    await tester.tapAt(tester.getTopLeft(card) + const Offset(40, 30));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(find.text('参数'), findsOneWidget);
    expect(find.text('client'), findsOneWidget);
    expect(find.text('all'), findsOneWidget);
    expect(find.text('搜索、专辑、歌单搜索共用一个 /r.s 接口，靠 st / ft 参数区分。'), findsOneWidget);
    expect(find.text('rn 有隐藏上限：传 100 及以上反而只返回 10 首。'), findsOneWidget);

    // 导入入口：文件与链接两种来源。
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(find.text('从文件导入'), findsOneWidget);
    expect(find.text('从链接导入'), findsOneWidget);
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
          platformApiOverrideStoreProvider.overrideWithValue(
            PlatformApiOverrideStore(storage: () async => storage),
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
    // 链接读到的配置写进了补丁表，没有变成导入平台。
    expect(builtInPlatformIsReplaced('kg'), isTrue);
    expect(ImportedPlatformRegistry.contains('kg'), isFalse);
    expect(effectiveBuiltInPlatformApi('kg').name, '酷狗（链接）');
    expect(builtInPlatformShortName('kg'), '链接狗');
    expect(
      effectiveBuiltInPlatformApi(
        'kg',
      ).resolve('search', {'keyword': '周杰伦'}).uri.host,
      'link.example.com',
    );
    // 页面停在刚替换的平台，并标出「已替换」。
    expect(find.text('酷狗（链接）'), findsOneWidget);
    expect(find.text('已替换'), findsOneWidget);
  });

  testWidgets('四个内置平台都有换 API 入口，可用链接整份替换', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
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
            'url': '/search',
            'query': {'kw': '{keyword}'},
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
          platformApiOverrideStoreProvider.overrideWithValue(
            PlatformApiOverrideStore(storage: () async => storage),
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

    // 四家内置平台逐个切过去，摘要里都能看到「换 API」。
    for (final name in ['QQ', '酷我', '网易', '酷狗']) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(find.text('换 API'), findsOneWidget, reason: name);
    }

    await tester.tap(find.text('换 API'));
    await tester.pumpAndSettle();
    // 入口收窄到当前平台：标题和两个选项都写「替换」。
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
    expect(builtInPlatformIsReplaced('kg'), isTrue);
    expect(effectiveBuiltInPlatformApi('kg').name, '酷狗（换了）');
    // 页面切到刚替换的平台，并标出「已替换」。
    expect(find.text('酷狗（换了）'), findsOneWidget);
    expect(find.text('已替换'), findsOneWidget);
  });

  testWidgets('换 API 时选到别的平台会被拒绝', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    // 在酷狗页给了一份 QQ 的配置。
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
            'url': '/search',
            'query': {'w': '{keyword}'},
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
          platformApiOverrideStoreProvider.overrideWithValue(
            PlatformApiOverrideStore(storage: () async => storage),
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

    await tester.tap(find.text('酷狗'));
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

    // 提示需要 AppNotificationHost 才可见，这里直接看状态：两份配置都没被写。
    // 弹层停在原地，用户可以换一份正确的配置重试。
    expect(find.text('从链接替换'), findsOneWidget);
    expect(builtInPlatformIsReplaced('kg'), isFalse);
    expect(builtInPlatformIsReplaced('tx'), isFalse);
    expect(PlatformApiOverrideRegistry.contains('kg'), isFalse);
    expect(PlatformApiOverrideRegistry.contains('tx'), isFalse);
  });
}
