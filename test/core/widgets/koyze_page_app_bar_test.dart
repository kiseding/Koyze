import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/theme/app_theme.dart';
import 'package:koyze/core/widgets/gradient_bar_backgrounds.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';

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
