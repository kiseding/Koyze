import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_override_store.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/settings/presentation/imported_platform_provider.dart';
import 'package:koyze/features/settings/presentation/platform_api_screen.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    ImportedPlatformRegistry.clearForTesting();
    PlatformApiOverrideRegistry.clearForTesting();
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

    // 只有酷狗可以改接口，其他三家的页头不出现编辑按钮。
    expect(find.byIcon(Icons.edit_outlined), findsNothing);

    await tester.tap(find.text('酷狗'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);

    await tester.tap(find.text('酷我'));
    await tester.pumpAndSettle();
    expect(find.text('酷我音乐'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);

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
}
