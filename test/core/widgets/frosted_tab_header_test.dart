import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/theme/effect_policy.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/frosted_tab_header.dart';
import 'package:koyze/core/widgets/glass_backdrop.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/core/widgets/gradient_bar_backgrounds.dart';
import 'package:koyze/core/widgets/origo_chrome.dart';
import 'package:koyze/core/widgets/root_tab_bar.dart';

/// 根壳层的 tab 标题栏必须真的采样背后。
///
/// 它以前只铺一条纯色渐变：`surface` 乘上不透明度之后确实会变淡，但背后
/// 从来没有被糊过——「虚化」滑杆拖到 100%，这一栏一动不动，看起来就是
/// 「tab 栏没用上虚化」。这些用例把「有没有建 BackdropFilter」钉住：虚化
/// 关掉时可以退回平涂，虚化打开时必须和独立页面的标题栏一样真的采样。
Widget _host(Widget child) {
  return MaterialApp(
    home: MediaQuery(
      data: const MediaQueryData(
        size: Size(393, 852),
        padding: EdgeInsets.only(top: 59),
        viewPadding: EdgeInsets.only(top: 59),
      ),
      child: Scaffold(
        extendBodyBehindAppBar: true,
        body: Stack(
          children: [
            child,
            // 顶上盖一段彩色内容，采样才有东西可糊。
            const SizedBox(height: 200),
          ],
        ),
      ),
    ),
  );
}

Widget _tabHeader() {
  return RootTabScope(
    selectedIndex: 0,
    onTap: (_) {},
    child: const FrostedTabHeader(title: ''),
  );
}

void main() {
  tearDown(() {
    GlassEffectConfig.setSurfaceOpacity(
      GlassEffectConfig.defaultSurfaceOpacity,
    );
    GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
  });

  group('tab 标题栏的虚化', () {
    testWidgets('虚化打开时整条背板采样', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      await tester.pumpWidget(_host(_tabHeader()));
      expect(
        find.descendant(
          of: find.byType(GradientFrost),
          matching: find.byType(BackdropFilter),
        ),
        findsOneWidget,
        reason: 'tab 标题栏没有建 BackdropFilter，虚化档对它完全无效',
      );
    });

    testWidgets('虚化为 0 时退回平涂，不白花一次全宽采样', (tester) async {
      GlassEffectConfig.setSurfaceBlur(0);
      await tester.pumpWidget(_host(_tabHeader()));
      expect(
        find.descendant(
          of: find.byType(GradientFrost),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
    });

    testWidgets('虚化由全宽背板承担，胶囊不另采样', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      await tester.pumpWidget(_host(_tabHeader()));
      expect(
        find.descendant(
          of: find.byType(RootTabBar),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
      );
      expect(find.byType(BackdropFilter), findsOneWidget);

      final filter = tester.getRect(find.byType(BackdropFilter));
      expect(filter.topLeft, Offset.zero);
      expect(filter.width, tester.getSize(find.byType(FrostedTabHeader)).width);
      expect(filter.height, 59 + FrostedTabHeader.barHeight);
    });

    testWidgets('滚动中与停手后半径一致，不跟着手势变', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      addTearDown(GlassScrollActivity.reset);
      await tester.pumpWidget(_host(_tabHeader()));
      final idle = _backdropSigma(tester);

      // 只置位不会触发重建（现在的实现已经不监听它了），所以手动把
      // GradientFrost 标脏再 pump——模拟「滚动中这一帧真的重建了」。
      // 少了这一步，即使实现里读 `isScrolling` 也测不出来。
      GlassScrollActivity.set(true);
      _rebuildFrost(tester);
      await tester.pump();
      final scrolling = _backdropSigma(tester);

      GlassScrollActivity.set(false);
      _rebuildFrost(tester);
      await tester.pump();

      // 早先滚动期 sigma 乘 0.5，手指一抬模糊度就跳一下。更糟的是独立页面
      // 的标题栏不在 `GlassScrollObserver` 范围内（它只包了根壳层），所以
      // 同一个组件在 tab 里会变、在收藏列表里不变——同一套材质两种观感。
      expect(scrolling, idle, reason: '滚动期把标题栏半径打了折，停手时会看到模糊度跳变');
      expect(_backdropSigma(tester), idle);
    });

    testWidgets('拖不透明度滑杆时当帧重画', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      await tester.pumpWidget(_host(_tabHeader()));
      final before = _tintAlpha(tester);

      GlassEffectConfig.setSurfaceOpacity(0.9);
      await tester.pump();

      expect(_tintAlpha(tester), greaterThan(before));
    });
  });

  group('根 Tab 栏与独立子页标题栏使用同一材质', () {
    testWidgets('两者都走 GradientFrost', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      await tester.pumpWidget(_host(_tabHeader()));
      expect(
        find.descendant(
          of: find.byType(FrostedTabHeader),
          matching: find.byType(GradientFrost),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _host(const GradientAppBarBackground(background: Colors.transparent)),
      );
      expect(find.byType(GradientFrost), findsOneWidget);
    });

    testWidgets('Tab 栏与独立页面标题栏使用相同的实际材质参数', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      GlassEffectConfig.setSurfaceOpacity(0.65);
      await tester.pumpWidget(_host(_tabHeader()));
      final tabFrost = _frost(tester);
      final tabBackdrop = tester.widget<GlassBackdrop>(
        find.descendant(
          of: find.byType(GradientFrost),
          matching: find.byType(GlassBackdrop),
        ),
      );
      final tabTint = _tintLayer(tester);

      await tester.pumpWidget(
        _host(
          const Scaffold(
            extendBodyBehindAppBar: true,
            appBar: KoyzePageAppBar(title: 'Title'),
            body: SizedBox.expand(),
          ),
        ),
      );
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      final appBarFrost = _frost(tester);
      final appBarBackdrop = tester.widget<GlassBackdrop>(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(GlassBackdrop),
        ),
      );
      final appBarTint = _tintLayer(tester);

      expect(appBar.toolbarHeight, koyzeToolbarHeight);
      expect(appBarFrost.sigma, tabFrost.sigma);
      expect(appBarFrost.base, tabFrost.base);
      expect(appBarFrost.shareBackdrop, tabFrost.shareBackdrop);
      expect(appBarFrost.keepGlassDuringRouteTransition, isTrue);
      expect(appBarBackdrop.sigma, tabBackdrop.sigma);
      expect(appBarBackdrop.radius, tabBackdrop.radius);
      expect(appBarBackdrop.bottomEdgeOnly, tabBackdrop.bottomEdgeOnly);
      expect(appBarBackdrop.legible, tabBackdrop.legible);
      expect(appBarTint.color, tabTint.color);
      expect(appBarTint.gradient, tabTint.gradient);
      expect(
        tester.getRect(find.byType(GlassBackdrop)),
        tester.getRect(find.byType(GradientFrost)),
      );
      expect(
        tester.getSize(find.byType(GradientFrost)).height,
        59 + koyzeToolbarHeight,
      );
    });

    testWidgets('染色层是纯色，没有栏下渐隐', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      GlassEffectConfig.setSurfaceOpacity(0.65);
      await tester.pumpWidget(_host(_tabHeader()));

      // 早先 tab 栏比栏本体高 28pt 并把那一截淡出到 0，导致栏下三分之一是
      // 半透明的，滚到那里的封面会透上来。收藏列表没有这截渐隐，两相对比
      // 就显出「tab 栏更淡」。现在两边都是纯色平涂。
      final layer = _tintLayer(tester);
      expect(layer.color, isNotNull, reason: '染色层不该是渐变');
      expect(layer.gradient, isNull);
    });

    testWidgets('Tab 栏与独立标题栏使用全尺寸玻璃，折射仅在底缘', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      final appBar = const GradientAppBarBackground(
        background: Colors.transparent,
      );
      for (final header in [_tabHeader(), appBar]) {
        await tester.pumpWidget(_host(header));
        if (identical(header, appBar)) {
          expect(_frost(tester).keepGlassDuringRouteTransition, isTrue);
        }
        final backdrop = find.byType(GlassBackdrop);
        expect(backdrop, findsOneWidget);
        final glass = tester.widget<GlassBackdrop>(backdrop);
        expect(glass.radius, 0, reason: '矩形顶栏也必须接入液态着色器');
        expect(glass.bottomEdgeOnly, isTrue);
        expect(
          tester.getRect(backdrop),
          tester.getRect(find.byType(GradientFrost)),
          reason: '不能只在底缘另裁一条背景滤镜',
        );
      }
    });

    testWidgets('Tab、回退标题栏和原有 AppBar 同高且各只有一块玻璃', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      const statusBar = 59.0;
      await tester.pumpWidget(_host(_tabHeader()));
      final height = tester.getSize(find.byType(GradientFrost)).height;
      expect(height, statusBar + koyzeToolbarHeight);

      await tester.pumpWidget(_host(const FrostedTabHeader(title: 'Title')));
      expect(tester.getSize(find.byType(FrostedTabHeader)).height, height);
      expect(find.byType(GlassBackdrop), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              padding: EdgeInsets.only(top: statusBar),
            ),
            child: Scaffold(
              appBar: AppBar(
                toolbarHeight: koyzeToolbarHeight,
                title: const Text('Title'),
                flexibleSpace: const GradientAppBarBackground(
                  background: Colors.transparent,
                ),
              ),
              body: const SizedBox.expand(),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(AppBar)).height, height);
      expect(find.byType(GlassBackdrop), findsOneWidget);
      expect(
        tester.getRect(find.byType(GlassBackdrop)),
        tester.getRect(find.byType(AppBar)),
      );
    });

    testWidgets('背景层高度就是栏本体，不多留一截', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      await tester.pumpWidget(_host(_tabHeader()));

      final top = 59.0; // _host 里的状态栏高度
      final frostBox = tester.getSize(
        find.descendant(
          of: find.byType(FrostedTabHeader),
          matching: find.byType(GradientFrost),
        ),
      );
      expect(frostBox.height, top + FrostedTabHeader.barHeight);
    });
  });

  group('重构后的 Tab 栏右侧胶囊按钮', () {
    testWidgets('带两字标签时与左侧 Tab 胶囊等高且不新增背景采样', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      var tapped = 0;
      await tester.pumpWidget(
        _host(
          RootTabScope(
            selectedIndex: 2,
            onTap: (_) {},
            child: FrostedTabHeader(
              title: '',
              actions: [
                FrostedHeaderButton(
                  icon: Icons.playlist_add_rounded,
                  label: '导入',
                  semanticLabel: '导入歌单',
                  onTap: () => tapped++,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('导入'), findsOneWidget);
      expect(find.byIcon(Icons.playlist_add_rounded), findsOneWidget);
      expect(
        tester.getSize(find.byType(FrostedHeaderButton)).height,
        kRootTabBarHeight,
      );
      expect(
        tester.getSize(find.byType(FrostedHeaderButton)).width,
        greaterThan(kRootTabBarHeight),
      );
      // 顶栏仍保持单次 BackdropFilter 采样，按钮不叠第二层玻璃采样。
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.tap(find.text('导入'));
      await tester.pumpAndSettle();
      expect(tapped, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('320px 窄屏下 Tab 栏与右侧带字按钮并排不溢出', (tester) async {
      GlassEffectConfig.setSurfaceBlur(1);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              padding: EdgeInsets.only(top: 20),
              viewPadding: EdgeInsets.only(top: 20),
            ),
            child: Scaffold(
              body: RootTabScope(
                selectedIndex: 0,
                onTap: (_) {},
                child: FrostedTabHeader(
                  title: '',
                  actions: [
                    FrostedHeaderButton(
                      icon: Icons.tune_rounded,
                      label: '卡片',
                      emphasized: true,
                      onTap: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('卡片'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

/// 当前树里第一个 [GradientFrost]（tab 栏和独立页面各自只有一个）。
GradientFrost _frost(WidgetTester tester) {
  return tester.widget<GradientFrost>(find.byType(GradientFrost).first);
}

/// 标题栏此刻真正喂给 `BackdropFilter` 的高斯半径。
double _backdropSigma(WidgetTester tester) {
  final backdrop = tester.widget<GlassBackdrop>(
    find
        .descendant(
          of: find.byType(GradientFrost),
          matching: find.byType(GlassBackdrop),
        )
        .first,
  );
  return backdrop.sigma;
}

/// 把 [GradientFrost] 标脏，逼它重新走一遍 build。
void _rebuildFrost(WidgetTester tester) {
  tester.element(find.byType(GradientFrost).first).markNeedsBuild();
}

/// [GradientFrost] 里那层染色（Stack 的最上层之外，直接带 color/gradient 的盒子）。
BoxDecoration _tintLayer(WidgetTester tester) {
  final boxes = tester.widgetList<DecoratedBox>(
    find.descendant(
      of: find.byType(GradientFrost),
      matching: find.byType(DecoratedBox),
    ),
  );
  for (final box in boxes) {
    final decoration = box.decoration;
    if (decoration is! BoxDecoration) continue;
    if (decoration.color != null || decoration.gradient != null) {
      return decoration;
    }
  }
  fail('GradientFrost 下面没有找到染色层');
}

/// 顶栏染色层此刻的 alpha。虚化打开时染色层是一个渐变色，取它最浓的一端。
double _tintAlpha(WidgetTester tester) {
  final boxes = tester.widgetList<DecoratedBox>(
    find.descendant(
      of: find.byType(GradientFrost),
      matching: find.byType(DecoratedBox),
    ),
  );
  for (final box in boxes) {
    final decoration = box.decoration;
    if (decoration is! BoxDecoration) continue;
    final color = decoration.color;
    if (color != null) return color.a;
    final gradient = decoration.gradient;
    if (gradient is LinearGradient && gradient.colors.isNotEmpty) {
      return gradient.colors.first.a;
    }
  }
  fail('GradientFrost 下面没有找到染色层');
}
