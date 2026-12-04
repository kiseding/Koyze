import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/theme/app_theme.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/glass_backdrop.dart';
import 'package:koyze/core/widgets/gradient_bar_backgrounds.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/core/widgets/origo_chrome.dart';
import 'package:koyze/features/stats/data/play_history_store.dart';
import 'package:koyze/features/stats/presentation/play_history_provider.dart';
import 'package:koyze/features/stats/presentation/stats_screen.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';

import '../../support/source_text.dart';

/// 从设置 Tab 进去的整页子界面。
///
/// 这里锁两件事：标题栏只从 [KoyzePageAppBar] 出，页面不再自己拼 `AppBar`；
/// 以及这个组件本身的几何 / 排版就是「听歌统计」那一版。
const _pageSources = <String, String>{
  '听歌统计': 'lib/features/stats/presentation/stats_screen.dart',
  '用户条款与免责声明': 'lib/features/settings/presentation/terms_screen.dart',
  '云端账号': 'lib/features/sync/presentation/sync_screen.dart',
  '自定义源': 'lib/features/custom_source/presentation/custom_source_screen.dart',
  'AI 设置': 'lib/features/ai/presentation/ai_settings_screen.dart',
  'AI 定时任务': 'lib/features/ai/presentation/ai_schedules_screen.dart',
  'AI 助手': 'lib/features/ai/presentation/ai_assistant_screen.dart',
  '均衡器': 'lib/features/equalizer/presentation/equalizer_screen.dart',
  '智能歌单': 'lib/features/playlist/presentation/smart_playlists_screen.dart',
  '本地音乐设置': 'lib/features/local_music/presentation/local_music_screen.dart',
  '文件管理':
      'lib/features/local_music/presentation/local_file_manager_screen.dart',
  'NAS 音乐服务器':
      'lib/features/subsonic/presentation/subsonic_settings_screen.dart',
  'NAS 音源服务器实际设置路由': 'lib/features/nas/presentation/nas_settings_screen.dart',
  'NAS 音源库': 'lib/features/nas/presentation/nas_library_screen.dart',
  'NAS 音源集合': 'lib/features/nas/presentation/nas_collection_screen.dart',
  'NAS 歌单详情': 'lib/features/nas/presentation/nas_playlist_detail_screen.dart',
  'Subsonic 音源库':
      'lib/features/subsonic/presentation/subsonic_library_screen.dart',
  'Subsonic 歌单详情':
      'lib/features/subsonic/presentation/subsonic_playlist_detail_screen.dart',
  '歌单详情': 'lib/features/playlist/presentation/playlist_detail_screen.dart',
  '重复歌曲': 'lib/features/playlist/presentation/duplicate_screen.dart',
  '推荐': 'lib/features/recommend/presentation/recommendation_screen.dart',
  '专辑详情': 'lib/features/search/presentation/album_detail_screen.dart',
  '歌手详情': 'lib/features/search/presentation/artist_detail_screen.dart',
  '歌曲列表详情': 'lib/features/search/presentation/song_list_detail_screen.dart',
  '榜单设置':
      'lib/features/leaderboard/presentation/leaderboard_settings_screen.dart',
  '榜单详情': 'lib/features/leaderboard/presentation/leaderboard_screen.dart',
  '下载': 'lib/features/download/presentation/download_screen.dart',
  '下载目录': 'lib/features/download/presentation/download_folder_screen.dart',
  '歌词显示': 'lib/features/lyric/presentation/lyric_display_screen.dart',
};

void main() {
  group('KoyzePageAppBar 与听歌统计保持一致', () {
    testWidgets('工具栏高度与根 Tab 栏同为 60', (tester) async {
      final bodyKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            appBar: const KoyzePageAppBar(title: '听歌统计'),
            body: SizedBox.expand(key: bodyKey),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.preferredSize.height, koyzeToolbarHeight);
      // 状态栏为 0 时，body 的起点就是标题栏的实际高度。
      expect(
        tester.getTopLeft(find.byKey(bodyKey)).dy,
        koyzeToolbarHeight,
        reason: '标题栏不能比 Tab 栏高或矮',
      );
    });

    testWidgets('听歌统计页玻璃背板从状态栏顶端覆盖到工具栏底部', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      final store = PlayHistoryStore(() async => throw StateError('unused'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playHistoryStoreProvider.overrideWithValue(store)],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.darkTheme(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(393, 852),
                padding: EdgeInsets.only(top: 59),
                viewPadding: EdgeInsets.only(top: 59),
              ),
              child: StatsScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final backdrop = find.descendant(
        of: find.byType(StatsScreen),
        matching: find.byType(GlassBackdrop),
      );
      expect(backdrop, findsOneWidget);
      expect(
        tester.getRect(backdrop),
        const Rect.fromLTWH(0, 0, 800, 59 + koyzeToolbarHeight),
        reason: '独立页顶栏材质必须像 Tab 栏一样覆盖状态栏',
      );
      expect(
        tester.widget<AppBar>(find.byType(AppBar)).flexibleSpace,
        isNull,
        reason: '统计页只能使用位于完整页面图层的那一块玻璃',
      );

      store.dispose();
    });

    testWidgets('标题 18 / w600，且不再自带返回按钮', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(
            appBar: KoyzePageAppBar(title: '听歌统计'),
            body: SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      final title = tester.widget<Text>(find.text('听歌统计'));
      expect(title.style?.fontSize, 18);
      expect(title.style?.fontWeight, FontWeight.w600);
      expect(
        appBar.leading,
        isNull,
        reason: '返回键交给 Material 默认实现，不要每页自己拼一个图标按钮',
      );
      expect(appBar.flexibleSpace, isA<GradientAppBarBackground>());
    });

    testWidgets('左对齐标题贴着返回键，默认仍居中', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(
            appBar: KoyzePageAppBar(title: '平台接口', centerTitle: false),
            body: SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.centerTitle, isFalse);
      expect(appBar.titleSpacing, 0, reason: '左对齐时不能留默认 16pt 空白');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(
            appBar: KoyzePageAppBar(title: '听歌统计'),
            body: SizedBox.shrink(),
          ),
        ),
      );
      expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isTrue);
    });

    testWidgets('副标题只加一行小字，标题本身不变形', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(
            appBar: KoyzePageAppBar(
              title: 'AI 助手',
              subtitle: Text('gpt-4o-mini'),
            ),
            body: SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final title = tester.widget<Text>(find.text('AI 助手'));
      expect(title.style?.fontSize, 18);
      expect(title.style?.fontWeight, FontWeight.w600);
      expect(find.text('gpt-4o-mini'), findsOneWidget);
    });
  });

  group('标题栏材质跟随「界面质感」三项设置', () {
    tearDown(() {
      GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
      GlassEffectConfig.setSurfaceOpacity(
        GlassEffectConfig.defaultSurfaceOpacity,
      );
    });

    Widget app() => MaterialApp(
      theme: AppTheme.darkTheme(),
      home: const Scaffold(
        appBar: KoyzePageAppBar(title: '听歌统计'),
        body: SizedBox.expand(),
      ),
    );

    Finder barBackdrop() => find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(GlassBackdrop),
    );

    testWidgets('虚化档位改变标题栏的采样半径', (tester) async {
      GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(barBackdrop(), findsOneWidget, reason: '标题栏必须真的采样背景，不能退成实色');
      final base = tester.widget<GlassBackdrop>(barBackdrop()).sigma;
      expect(base, greaterThan(0));

      GlassEffectConfig.setSurfaceBlur(1);
      await tester.pump();

      final strong = tester.widget<GlassBackdrop>(barBackdrop()).sigma;
      expect(strong, greaterThan(base), reason: '拖到满档必须更糊');
      expect(strong, closeTo(base * 2, 0.01), reason: '满档是半档的两倍');
    });

    testWidgets('不透明度档位改变标题栏的染色浓度', (tester) async {
      double barAlpha() {
        final boxes = tester.widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(GradientFrost),
            matching: find.byType(DecoratedBox),
          ),
        );
        for (final box in boxes) {
          final decoration = box.decoration;
          if (decoration is BoxDecoration && decoration.color != null) {
            return decoration.color!.a;
          }
        }
        return -1;
      }

      GlassEffectConfig.setSurfaceOpacity(0);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final transparent = barAlpha();

      GlassEffectConfig.setSurfaceOpacity(0.8);
      await tester.pump();
      final tinted = barAlpha();

      expect(transparent, greaterThanOrEqualTo(0));
      expect(tinted, greaterThan(transparent), reason: '提高不透明度必须更实');
      expect(tinted, closeTo(0.8, 0.01), reason: '档位即最终值，所见即所得');
    });
  });

  group('标题栏材质调用点共用同一栏基色', () {
    test('GradientAppBarBackground 把调用方基色传给 GradientFrost', () {
      final source = readSourceOrFail(
        'lib/core/widgets/gradient_bar_backgrounds.dart',
      );
      expect(
        source.contains('base: background,'),
        isTrue,
        reason: '调用方传入的栏基色必须实际进入 GradientFrost',
      );
    });

    for (final entry in <String, String>{
      '界面质感预览': 'lib/features/settings/presentation/glass_effect_sheet.dart',
      '榜单平台吸顶栏':
          'lib/features/leaderboard/presentation/leaderboard_screen.dart',
      '非根壳层标题栏': 'lib/core/widgets/frosted_tab_header.dart',
    }.entries) {
      test('${entry.key} 使用公共栏基色', () {
        final source = readSourceOrFail(entry.value);
        expect(
          source.contains('background: koyzeAppBarBackground(context),'),
          isTrue,
          reason: '${entry.key} 没有使用公共栏基色，材质会与实际标题栏分叉',
        );
      });
    }
  });

  group('设置子页不再各自实现标题栏', () {
    for (final entry in _pageSources.entries) {
      test('${entry.key} 使用共享标题栏', () {
        final source = readSourceOrFail(entry.value);
        expect(
          source.contains('KoyzePageAppBar('),
          isTrue,
          reason: '${entry.key} 没有走 KoyzePageAppBar',
        );
        expect(
          source.contains('appBar: AppBar('),
          isFalse,
          reason: '${entry.key} 仍在手写 AppBar，标题栏会再次分叉',
        );
      });
    }
  });
}
