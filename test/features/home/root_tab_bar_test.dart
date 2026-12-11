import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:koyze/core/theme/app_colors.dart';
import 'package:koyze/core/theme/app_theme.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/liquid_glass.dart';
import 'package:koyze/core/widgets/root_tab_bar.dart';
import 'package:koyze/l10n/app_strings.dart';

void main() {
  const screen = Size(390, 844);
  const barWidth = 360.0;

  tearDown(() {
    GlassEffectConfig.setSurfaceOpacity(
      GlassEffectConfig.defaultSurfaceOpacity,
    );
  });

  Future<void> pumpBar(
    WidgetTester tester, {
    required void Function(int) onTap,
    int selected = 0,
    bool settle = true,
    ThemeData? theme,
  }) async {
    // 两个通知器是全局的，用例之间必须归零，否则上一条的残留会污染下一条。
    rootBranchDragPosition.value = null;
    rootBranchSettle.value = null;
    addTearDown(() {
      rootBranchDragPosition.value = null;
      rootBranchSettle.value = null;
    });
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.darkTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: RootTabScope(
                selectedIndex: selected,
                onTap: onTap,
                child: const SizedBox(width: barWidth, child: RootTabBar()),
              ),
            ),
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  S stringsOf(WidgetTester tester) {
    return S.of(tester.element(find.byType(RootTabBar)));
  }

  List<String> labelsOf(WidgetTester tester) {
    final s = stringsOf(tester);
    return <String>[s.home, s.charts, s.playlists, s.settings];
  }

  Finder tabFinder(int index) =>
      find.byKey(ValueKey<String>('root-tab-$index'));

  Color pillFill(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: tabFinder(0), matching: find.byType(DecoratedBox)),
    );
    return (box.decoration as BoxDecoration).color!;
  }

  Size tabSize(WidgetTester tester, int index) =>
      tester.getSize(tabFinder(index));

  /// 文字外面那层 Opacity 就是它的显隐。收起态是 0 而不是「不存在」——
  /// 文字始终在树上，这样展开时才有得淡入，也不会在切 tab 时长出来。
  double textOpacity(WidgetTester tester, String label) {
    final finder = find.ancestor(
      of: find.text(label),
      matching: find.byType(Opacity),
    );
    return tester.widget<Opacity>(finder.first).opacity;
  }

  testWidgets('未选中只有图标，选中项才把名字显出来', (tester) async {
    await pumpBar(tester, onTap: (_) {});

    final labels = labelsOf(tester);
    // 四个名字都在树上，但只有选中那个不透明。
    expect(textOpacity(tester, labels[0]), 1);
    for (final label in labels.skip(1)) {
      expect(textOpacity(tester, label), 0, reason: label);
    }

    // 图标：选中是实心，其余是描边。
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.byIcon(Icons.home_outlined), findsNothing);
    expect(find.byIcon(Icons.leaderboard_outlined), findsOneWidget);
    expect(find.byIcon(Icons.leaderboard_rounded), findsNothing);
  });

  testWidgets('选中项向外展开，收起项只有图标那么宽', (tester) async {
    await pumpBar(tester, onTap: (_) {});

    final selected = tabSize(tester, 0);
    final idle = tabSize(tester, 1);
    expect(selected.width, greaterThan(idle.width + 20));
    expect(selected.height, kRootTabBarHeight);
    expect(idle.height, kRootTabBarHeight);

    // 整条从左起排，和标题同一条轴线。
    final barLeft = tester.getTopLeft(find.byType(RootTabBar)).dx;
    expect(tester.getTopLeft(tabFinder(0)).dx, barLeft);
  });

  testWidgets('切换时一收一放走同一条时间线，中间态确实在动', (tester) async {
    await pumpBar(tester, onTap: (_) {});
    final openWidth = tabSize(tester, 0).width;
    final idleWidth = tabSize(tester, 1).width;

    await pumpBar(tester, onTap: (_) {}, selected: 1, settle: false);
    // 起点仍在原处：动画刚起步。
    expect(tabSize(tester, 0).width, closeTo(openWidth, 0.5));

    await tester.pump(const Duration(milliseconds: 110));
    final leaving = tabSize(tester, 0).width;
    final arriving = tabSize(tester, 1).width;
    // 两边都停在中间，而不是瞬切。
    expect(leaving, lessThan(openWidth));
    expect(leaving, greaterThan(idleWidth));
    expect(arriving, greaterThan(idleWidth));

    await tester.pumpAndSettle();
    expect(tabSize(tester, 0).width, closeTo(idleWidth, 0.5));
    expect(tabSize(tester, 1).width, greaterThan(idleWidth + 20));
    expect(textOpacity(tester, labelsOf(tester)[1]), 1);
    expect(textOpacity(tester, labelsOf(tester)[0]), 0);
  });

  testWidgets('连续快速点选：新动画从眼前的中间态接着走，不先补满再收', (tester) async {
    await pumpBar(tester, onTap: (_) {});
    final openWidth = tabSize(tester, 0).width;
    final idleWidth = tabSize(tester, 1).width;

    // 切到 1，动画只跑了 40ms。
    await pumpBar(tester, onTap: (_) {}, selected: 1, settle: false);
    await tester.pump(const Duration(milliseconds: 40));
    final mid = tabSize(tester, 1).width;
    expect(mid, greaterThan(idleWidth + 4), reason: '1 号正在张开');
    expect(mid, lessThan(openWidth - 4), reason: '还没张满');

    // 动画没跑完就再切到 2。旧实现会把 1 号当成「已经张满」的起点，
    // 于是它先瞬间补到全宽再收缩——连点两下就看见中间那颗跳一下。
    await pumpBar(tester, onTap: (_) {}, selected: 2, settle: false);
    expect(
      tabSize(tester, 1).width,
      closeTo(mid, 1.5),
      reason: '起播那一帧必须等于眼前的中间态，不能瞬跳到全宽',
    );

    await tester.pumpAndSettle();
    expect(tabSize(tester, 1).width, closeTo(idleWidth, 0.5));
    expect(tabSize(tester, 2).width, greaterThan(idleWidth + 20));
  });

  testWidgets('落定之后不再补播一遍展开动画', (tester) async {
    await pumpBar(tester, onTap: (_) {});
    final openWidth = tabSize(tester, 0).width;
    final idleWidth = tabSize(tester, 1).width;

    // 模拟位移动画已经把胶囊送到 1 号。
    rootBranchDragPosition.value = 1;
    await tester.pump();
    expect(tabSize(tester, 1).width, greaterThan(idleWidth + 20));

    // 位移动画结束：壳层先落定、再撤掉坐标。
    rootBranchSettle.value = 1;
    rootBranchDragPosition.value = null;
    await tester.pump();

    // 同一帧就该是终态——没有弹回旧 tab，也没有 300ms 的重播。
    expect(tabSize(tester, 1).width, greaterThan(idleWidth + 20));
    expect(tabSize(tester, 0).width, closeTo(idleWidth, 0.5));
    expect(textOpacity(tester, labelsOf(tester)[1]), 1);

    // 再放几帧，宽度不能有任何变化（重播会表现为宽度从 50 慢慢长开）。
    await tester.pump(const Duration(milliseconds: 16));
    expect(tabSize(tester, 1).width, greaterThan(idleWidth + 20));
    await tester.pump(const Duration(milliseconds: 120));
    expect(tabSize(tester, 1).width, greaterThan(idleWidth + 20));
    expect(tabSize(tester, 0).width, closeTo(idleWidth, 0.5));
    expect(openWidth, greaterThan(idleWidth + 20));
  });

  testWidgets('四个图标加一个展开项不会撑破整条', (tester) async {
    await pumpBar(tester, onTap: (_) {});

    // 展开宽度由文字宽度决定，中英文都不该把整条撑到溢出。
    final total = [
      for (var i = 0; i < 4; i++) tabSize(tester, i).width,
    ].fold<double>(0, (a, b) => a + b);
    expect(total, lessThan(barWidth));
  });

  testWidgets('点击回调带正确索引，图标本身就是热区', (tester) async {
    var tapped = -1;
    await pumpBar(tester, onTap: (index) => tapped = index);

    await tester.tap(find.byIcon(Icons.leaderboard_outlined));
    expect(tapped, 1);

    await tester.tap(find.byIcon(Icons.settings_outlined));
    expect(tapped, 3);
  });

  testWidgets('当前页那颗的图标和文字用主题色，其余仍是次要色', (tester) async {
    await pumpBar(tester, onTap: (_) {});

    final context = tester.element(find.byType(RootTabBar));
    final accent = AppColors.accentOf(context);
    final idle = AppColors.secondaryText(context);

    // 选中的 0 号：图标与名字都蘸主题色。
    expect(
      tester.widget<Icon>(find.byIcon(Icons.home_rounded)).color,
      accent,
      reason: '当前 tab 页的图标应该是主题色',
    );
    final labels = labelsOf(tester);
    expect(
      tester.widget<Text>(find.text(labels[0])).style?.color,
      accent,
      reason: '当前 tab 页的名字应该是主题色',
    );

    // 其余仍是次要色，不能跟着一起染色。
    expect(
      tester.widget<Icon>(find.byIcon(Icons.leaderboard_outlined)).color,
      idle,
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.settings_outlined)).color,
      idle,
    );

    // 换到别的 tab，颜色跟着走。
    await pumpBar(tester, onTap: (_) {}, selected: 1);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.leaderboard_rounded)).color,
      accent,
    );
    expect(tester.widget<Icon>(find.byIcon(Icons.home_outlined)).color, idle);
  });

  testWidgets('深色选中胶囊默认有半透明的主题深色底，随滑杆变实', (tester) async {
    final theme = AppTheme.darkTheme();
    await pumpBar(tester, onTap: (_) {}, theme: theme);

    final base = theme.colorScheme.surfaceContainerHigh;
    final initial = pillFill(tester);
    expect(initial.withValues(alpha: 1), base);
    expect(initial.a, allOf(greaterThan(0), lessThan(1)));

    GlassEffectConfig.setSurfaceOpacity(0.5);
    await tester.pump();
    expect(pillFill(tester).a, allOf(greaterThan(initial.a), lessThan(1)));

    GlassEffectConfig.setSurfaceOpacity(1);
    await tester.pump();
    expect(pillFill(tester), base);
  });

  testWidgets('浅色胶囊默认保留柔和半透明白底，并随不透明度滑杆变实', (tester) async {
    await pumpBar(tester, onTap: (_) {}, theme: AppTheme.lightTheme());
    final initial = pillFill(tester);
    expect(initial.withValues(alpha: 1), Colors.white);
    expect(initial.a, allOf(greaterThan(0.7), lessThan(1)));

    GlassEffectConfig.setSurfaceOpacity(0.5);
    await tester.pump();
    expect(pillFill(tester).a, allOf(greaterThan(initial.a), lessThan(1)));

    GlassEffectConfig.setSurfaceOpacity(1);
    await tester.pump();
    expect(pillFill(tester), Colors.white);
  });

  testWidgets('导航不再铺玻璃，也不再是分段轨道', (tester) async {
    await pumpBar(tester, onTap: (_) {});

    expect(find.byType(LiquidGlassSurface), findsNothing);
    expect(tester.getSize(find.byType(RootTabBar)).height, kRootTabBarHeight);
  });
}
