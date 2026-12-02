import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/card_expand.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/core/widgets/liquid_glass_filter.dart';

/// 卡片展开 / 收拢的**画面正确性**契约。
///
/// 已有的 card_expand_frames_test 只钉住「窗口宽度有中间态」，
/// card_expand_morph_test 只钉住 opaque / barrier / 时长。两者合起来
/// 仍然漏掉了现场的三个真实症状：
///
/// 1. 打开时首页元素一直盖在详情页上（搜索框、功能卡片、迷你条），
///    因为透明路由不裁剪下层，而转场层只在窗口内部铺底色——窗口之外
///    全透明。录屏 f684~f696 里搜索区与首页像素差只有 0.6。
/// 2. 收拢时窗口把顶栏先裁掉（`Alignment.center`），页面看起来散架。
/// 3. 收尾几帧窗口先收缩（203→163）又反向涨回 201，然后冻结 7 帧，
///    最后硬切——用户说的"收尾闪烁"。
///
/// 本文件分别钉住这三条。
void main() {
  final transitionWindow = find.byKey(const ValueKey('card-reveal-window'));

  List<Rect> transitionWindows() {
    final rects = <Rect>[];
    for (final element in transitionWindow.evaluate()) {
      final box = element.renderObject as RenderBox?;
      if (box == null || !box.hasSize) continue;
      rects.add(box.localToGlobal(Offset.zero) & box.size);
    }
    return rects;
  }

  Future<void> pushExpandable(
    WidgetTester tester, {
    required ValueKey<String> pageKey,
    Rect? sourceRect,
    bool fullWidthSwipe = false,
    Widget body = const ColoredBox(color: Color(0xFF2B7A3D)),
    Widget? backdrop,
    Key? captureKey,
    ThemeData? theme,
  }) async {
    final page = expandablePage(
      pageKey,
      body,
      expandRect: sourceRect,
      fullWidthSwipe: fullWidthSwipe,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: captureKey == null
            ? null
            : (context, child) =>
                  RepaintBoundary(key: captureKey, child: child),
        home: Builder(
          builder: (context) => Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                if (backdrop != null) backdrop,
                Center(
                  child: ElevatedButton(
                    onPressed: () =>
                        Navigator.of(context).push(page.createRoute(context)),
                    child: const Text('open'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
  }

  testWidgets('展开落稳后铺满四角，返回途中恢复卡片圆角', (tester) async {
    debugResetCardExpandOrigins();
    const captureKey = ValueKey('capture-expanded-corners');
    const pageColor = Color(0xFF2B7A3D);
    await pushExpandable(
      tester,
      pageKey: const ValueKey('fullscreen-corners-probe'),
      sourceRect: const Rect.fromLTWH(16, 300, 380, 150),
      body: const ColoredBox(color: pageColor),
      captureKey: captureKey,
    );
    await tester.pumpAndSettle();

    final screenSize = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(tester.getRect(transitionWindow), Offset.zero & screenSize);
    final clip = tester.widget<ClipRRect>(transitionWindow);
    expect(clip.borderRadius, BorderRadius.zero);
    expect(clip.clipBehavior, Clip.none);

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(captureKey),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        for (final point in [
          const Offset(1, 1),
          Offset(image.width - 2, 1),
          Offset(1, image.height - 2),
          Offset(image.width - 2, image.height - 2),
        ]) {
          final index = 4 * (point.dy.toInt() * image.width + point.dx.toInt());
          expect(
            data.getUint32(index),
            0x2B7A3DFF,
            reason: '全屏页面的 $point 必须由页面本身覆盖',
          );
        }
      } finally {
        image.dispose();
      }
    });

    tester.state<NavigatorState>(find.byType(Navigator).last).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final closing = tester.widget<ClipRRect>(transitionWindow);
    final corner = closing.borderRadius.resolve(TextDirection.ltr).topLeft.x;
    expect(corner, greaterThan(0));
    expect(corner, lessThan(18));
    expect(closing.clipBehavior, Clip.antiAlias);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('展开时窗口之外必须有不透明底色，不能露出下层页面', (tester) async {
    debugResetCardExpandOrigins();
    await pushExpandable(
      tester,
      pageKey: const ValueKey('backdrop-probe'),
      sourceRect: const Rect.fromLTWH(16, 300, 380, 150),
    );

    // 取动画中段（约 40%）：这时窗口还远没长满，窗口外一定要有东西挡着。
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    final windows = transitionWindows();
    expect(windows, isNotEmpty, reason: '中段应该有转场窗口');
    final window = windows.first;

    // 找一个明确在窗口之外、又在屏幕之内的点。
    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final screenWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(
      window.bottom,
      lessThan(screenHeight - 8),
      reason: '中段窗口应该还没长到屏幕底部，否则这条断言测不到东西',
    );

    // 判定「窗口之外有没有东西挡着」。
    //
    // 必须在**转场层内部**找，不能扫整棵树：测试脚手架的 Scaffold
    // 自己就有一层 800x600@0,0 的背景，扫全树会把它当成兜底底色。
    //
    // 转场层里可能出现尺寸等于整屏的 ColoredBox 有两种来路：
    //   · 兜底底色 —— 铺在窗口之下，起点在整屏原点
    //   · 窗口内部那层背景被 OverflowBox/Transform 放大回整屏
    //     —— 尺寸也是整屏，但**位置跟着窗口走**（旧实现实测 @4.7,68.9）
    // 所以既要限定在转场层内，又要同时要求起点在原点。
    final expandLayer = find.ancestor(
      of: transitionWindow,
      matching: find.byType(Stack),
    );
    final scopedBoxes = <Element>{
      for (final stack in expandLayer.evaluate())
        ...find
            .descendant(
              of: find.byWidget(stack.widget),
              matching: find.byType(ColoredBox),
            )
            .evaluate(),
    };
    final fullScreenBackdrops = <Rect>[];
    for (final element in scopedBoxes) {
      final box = element.renderObject as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final size = box.size;
      if (size.width < screenWidth - 1) continue;
      if (size.height < screenHeight - 1) continue;
      final origin = box.localToGlobal(Offset.zero);
      // 兜底底色固定在整屏原点；窗口内部的放大会带偏移。
      if (origin.dx.abs() > 1 || origin.dy.abs() > 1) continue;
      fullScreenBackdrops.add(origin & size);
    }
    expect(
      fullScreenBackdrops,
      isNotEmpty,
      reason:
          '中段（窗口 ${window.width.toStringAsFixed(0)}x'
          '${window.height.toStringAsFixed(0)}，还没长满整屏 '
          '${screenWidth.toStringAsFixed(0)}x${screenHeight.toStringAsFixed(0)}）'
          '时，转场层里没有任何**铺满整屏且贴着原点**的底色：'
          '窗口之外直接透明，首页会一直盖在详情页上'
          '（现场症状：搜索框/功能卡片/迷你条在详情页铺满后仍然可见，'
          '录屏 f684~f696 里搜索区与首页的像素差只有 0.6）。',
    );
  });

  testWidgets('收拢时内容顶对齐，窗口变矮不会把顶栏裁掉', (tester) async {
    debugResetCardExpandOrigins();
    await pushExpandable(
      tester,
      pageKey: const ValueKey('align-probe'),
      sourceRect: const Rect.fromLTWH(16, 300, 380, 150),
      body: const _TopMarkedBody(),
    );

    // 跑到接近全屏，再让窗口收缩一小段（不 pop，只读几何）。
    for (var i = 0; i < 19; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    // 内容层是被 Transform.scale 包住的整屏 SizedBox。它的对齐方式决定了
    // 窗口变矮时裁掉哪一头。
    var topAlignedContent = 0;
    var centerAlignedContent = 0;
    for (final element in find.byType(OverflowBox).evaluate()) {
      final box = element.widget as OverflowBox;
      final maxHeight = box.maxHeight;
      if (maxHeight == null || maxHeight < 300) continue;
      if (box.alignment == Alignment.topCenter) {
        topAlignedContent++;
      } else if (box.alignment == Alignment.center) {
        centerAlignedContent++;
      }
    }
    expect(
      topAlignedContent,
      greaterThan(0),
      reason:
          '目的页应顶对齐（topCenter）。用 center 时窗口一矮就先把'
          '标题栏和返回键裁掉，收拢过程看起来像页面散架'
          '（center 对齐的发现 $centerAlignedContent 处）',
    );
  });

  testWidgets('收拢页的玻璃不采样下层 Tab 栏', (tester) async {
    debugResetCardExpandOrigins();
    const captureKey = ValueKey('capture-closing-card');
    final barColor = ValueNotifier(Colors.red);
    addTearDown(barColor.dispose);
    await pushExpandable(
      tester,
      pageKey: const ValueKey('glass-overlap-probe'),
      sourceRect: const Rect.fromLTWH(16, 180, 380, 150),
      captureKey: captureKey,
      backdrop: Align(
        alignment: Alignment.topCenter,
        child: ValueListenableBuilder(
          valueListenable: barColor,
          builder: (context, color, _) => SizedBox(
            width: double.infinity,
            height: 90,
            child: ColoredBox(color: color),
          ),
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ClipRect(
          child: BackdropFilter(
            // Sample across the closing window edge, like a glass filter.
            filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: const SizedBox(width: double.infinity, height: 90),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator).last).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    final window = transitionWindows().single;
    final overlap = Offset(300, window.top.ceilToDouble() + 3);
    const outside = Offset(795, 75);
    expect(window.contains(overlap), isTrue);
    expect(window.contains(outside), isFalse);
    expect(
      tester.getRect(find.byType(BackdropFilter)).contains(overlap),
      isTrue,
    );

    Future<(int, int)> pixels() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      final result = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int at(Offset p) =>
              data.getUint32(4 * (p.dy.toInt() * image.width + p.dx.toInt()));
          return (at(overlap), at(outside));
        } finally {
          image.dispose();
        }
      });
      return result!;
    }

    final red = await pixels();
    barColor.value = Colors.blue;
    await tester.pump(); // Same animation timestamp, different Tab backdrop.
    final blue = await pixels();
    expect(red.$2, isNot(blue.$2), reason: '下层 Tab 栏仍正常绘制');
    expect(red.$1, blue.$1, reason: '收拢页的玻璃不能读到下层 Tab 栏');
    await tester.pumpAndSettle();
  });

  for (final (name, sourceRect, fullWidthSwipe, elapsed) in [
    ('普通子页', null, false, 175),
    ('整页右滑子页', null, true, 175),
    ('卡片子页', const Rect.fromLTWH(16, 260, 368, 90), false, 80),
  ]) {
    testWidgets('$name返回时玻璃下缘跟随标题栏和正文', (tester) async {
      await tester.runAsync(LiquidGlassShader.init);
      expect(LiquidGlassShader.available, isTrue);
      final oldLiquidGlass = GlassEffectConfig.liquidGlass;
      final oldBlur = GlassEffectConfig.surfaceBlur;
      final oldOpacity = GlassEffectConfig.surfaceOpacity;
      addTearDown(() {
        GlassEffectConfig.setLiquidGlass(oldLiquidGlass);
        GlassEffectConfig.setSurfaceBlur(oldBlur);
        GlassEffectConfig.setSurfaceOpacity(oldOpacity);
      });
      GlassEffectConfig.setLiquidGlass(true);
      GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
      GlassEffectConfig.setSurfaceOpacity(0);
      const dpr = 3.0;
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = const Size(400, 800) * dpr;
      tester.view.padding = const FakeViewPadding(top: 48 * dpr);
      addTearDown(tester.view.reset);
      debugResetCardExpandOrigins();
      const captureKey = ValueKey('return-title-frame');
      const titleKey = ValueKey('return-title');
      const bodyKey = ValueKey('return-body');
      const background = Color(0xFF202020);
      await pushExpandable(
        tester,
        pageKey: ValueKey(name),
        sourceRect: sourceRect,
        fullWidthSwipe: fullWidthSwipe,
        captureKey: captureKey,
        theme: ThemeData.dark(),
        body: const Scaffold(
          backgroundColor: background,
          extendBodyBehindAppBar: true,
          appBar: KoyzePageAppBar(key: titleKey, title: 'Detail'),
          body: SizedBox.expand(
            key: bodyKey,
            child: ColoredBox(color: background),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> expectAlignedEdge() async {
        final bar = tester.getRect(find.byKey(titleKey));
        final body = tester.getRect(find.byKey(bodyKey));
        expect(bar.topLeft, body.topLeft);
        expect(bar.width, closeTo(body.width, 0.01));
        final x = ((bar.left + 85) * dpr).floor();
        final edge = ((bar.bottom - 2) * dpr).floor();
        final below = ((bar.bottom + 10) * dpr).floor();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(captureKey),
        );
        final colors = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: dpr);
          try {
            final rgba = (await image.toByteData())!;
            int red(int y) => rgba.getUint8((y * image.width + x) * 4);
            return (red(edge), red(below));
          } finally {
            image.dispose();
          }
        });
        expect(
          colors!.$1,
          greaterThan(colors.$2 + 5),
          reason: '玻璃下缘应该画在标题栏底部，位置 $bar，取样 x=$x，颜色 $colors',
        );
      }

      await expectAlignedEdge();

      final gestureStart = Offset(fullWidthSwipe ? 140 : 4, 240);
      final cancelled = await tester.startGesture(gestureStart);
      await cancelled.moveBy(const Offset(30, 0));
      await cancelled.moveBy(const Offset(42, 0));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(bodyKey)).dx, greaterThan(0));
      await expectAlignedEdge();
      await cancelled.cancel();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(bodyKey)), Offset.zero);
      await expectAlignedEdge();

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(Duration(milliseconds: elapsed));
      expect(tester.getTopLeft(find.byKey(bodyKey)).dx, greaterThan(0));
      await expectAlignedEdge();
      await tester.pumpAndSettle();
      expect(find.byKey(titleKey), findsNothing);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final committed = await tester.startGesture(gestureStart);
      await committed.moveBy(const Offset(30, 0));
      await committed.moveBy(const Offset(110, 0));
      await tester.pump();
      await committed.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getTopLeft(find.byKey(bodyKey)).dx, greaterThan(0));
      await expectAlignedEdge();
      await tester.pumpAndSettle();
      expect(find.byKey(titleKey), findsNothing);
    }, skip: !ui.ImageFilter.isShaderFilterSupported);
  }

  testWidgets('收拢全程窗口宽度单调收缩，不反向增长', (tester) async {
    debugResetCardExpandOrigins();
    await pushExpandable(
      tester,
      pageKey: const ValueKey('monotonic-probe'),
      sourceRect: const Rect.fromLTWH(16, 300, 380, 150),
    );

    // 先跑完展开
    for (var i = 0; i < 22; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final expandedWidth = transitionWindows().isEmpty
        ? null
        : transitionWindows().first.width;
    expect(expandedWidth, isNotNull);
    // 源卡片 380 宽，屏幕 800 宽：展开后窗口应该已经接近整屏。
    expect(expandedWidth!, greaterThan(700));

    final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
    navigator.pop();
    await tester.pump();

    final widths = <double>[];
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final windows = transitionWindows();
      if (windows.isEmpty) break;
      widths.add(windows.first.width);
    }

    expect(
      widths.length,
      greaterThanOrEqualTo(6),
      reason: '收拢应该有中间态，实际只采到 ${widths.length} 帧',
    );

    // 允许极小抖动（亚像素），但绝不允许"先缩小又长大"这种反向。
    //
    // 反向增长意味着两个进度源在打架（路由动画 vs 手势 dismiss 进度），
    // 画面会先缩再涨，然后突然收束——现场录屏里窗口宽度
    // 203→163（收缩）→201（回涨）→冻结 7 帧→归零 就是这个形态。
    var regressions = 0;
    var worst = 0.0;
    for (var i = 1; i < widths.length; i++) {
      final delta = widths[i] - widths[i - 1];
      if (delta > 2.0) {
        regressions++;
        if (delta > worst) worst = delta;
      }
    }
    expect(
      regressions,
      0,
      reason:
          '收拢过程出现 $regressions 次反向增长（最大 +${worst.toStringAsFixed(1)}px）。'
          '宽度序列：${widths.map((w) => w.toStringAsFixed(0)).join(" → ")}',
    );
  });

  testWidgets('收尾窗口贴合源卡片边缘，源页面接棒时无空帧且不重叠', (tester) async {
    debugResetCardExpandOrigins();
    const sourceRect = Rect.fromLTWH(16, 300, 380, 150);
    await pushExpandable(
      tester,
      pageKey: const ValueKey('handoff-probe'),
      sourceRect: sourceRect,
      body: const ColoredBox(color: Color(0xFFFF00FF)),
    );

    for (var i = 0; i < 22; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
    navigator.pop();
    await tester.pump();

    var sawTransition = false;
    var sawHandoff = false;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final windows = transitionWindows();
      if (windows.isNotEmpty) {
        sawTransition = true;
        final window = windows.first;
        if (window.width <= sourceRect.width + 1 &&
            window.height <= sourceRect.height + 1) {
          expect(window.left, closeTo(sourceRect.left, 1));
          expect(window.top, closeTo(sourceRect.top, 1));
          expect(window.right, closeTo(sourceRect.right, 1));
          expect(window.bottom, closeTo(sourceRect.bottom, 1));
        }
      } else if (sawTransition) {
        sawHandoff = true;
        expect(find.byType(ColoredBox), findsWidgets);
        expect(
          cardExpandSourceHidden.value,
          isFalse,
          reason: 'morph 层退场时源卡片必须已恢复，不能再额外等待一帧',
        );
        expect(
          find.text('open'),
          findsOneWidget,
          reason: 'morph 层退出时下层源页面应仍然挂载并立即接管',
        );
        break;
      }
    }

    expect(sawTransition, isTrue, reason: '收拢阶段应保留 morph 窗口');
    expect(sawHandoff, isTrue, reason: '窗口退场后源页面应立即可见并接棒');
    expect(tester.takeException(), isNull);
  });

  testWidgets('收拢节奏均匀：末段每帧仍可见位移，不会越走越慢直到静止', (tester) async {
    debugResetCardExpandOrigins();
    const sourceRect = Rect.fromLTWH(16, 300, 380, 150);
    await pushExpandable(
      tester,
      pageKey: const ValueKey('rhythm-probe'),
      sourceRect: sourceRect,
    );

    for (var i = 0; i < 22; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    final navigator = tester.state<NavigatorState>(find.byType(Navigator).last);
    navigator.pop();
    await tester.pump();

    final widths = <double>[];
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final windows = transitionWindows();
      if (windows.isEmpty) break;
      widths.add(windows.first.width);
    }
    expect(
      widths.length,
      greaterThanOrEqualTo(6),
      reason: '收拢应该有足够多的采样帧，实际 ${widths.length} 帧',
    );

    // 逐帧位移量。这就是"收尾闪烁"的可测量本质：
    //
    // 旧实现的反向曲线是 easeInCubic，`t = 1 - animation.value` 把它翻过来
    // 之后，逐帧位移是 -90, -84, -70, -55, -41, -28, -19, -13, -9, -6——
    // 越走越慢，最后几帧几乎不动。用户先感到"动画已经结束了"，随后路由
    // pop 完成、画面硬切回首页，那一下就是闪烁。
    //
    // 线性反向之后逐帧位移是恒定的（实测 -37 × 11 帧），全程都有变化。
    final deltas = <double>[];
    for (var i = 1; i < widths.length; i++) {
      deltas.add(widths[i] - widths[i - 1]);
    }

    // 每个位移都必须是负的（纯收缩）
    expect(
      deltas.every((d) => d <= 0.5),
      isTrue,
      reason:
          '收拢过程出现反向增长：'
          '${deltas.map((d) => d.toStringAsFixed(0)).join(", ")}',
    );

    // 末帧位移不能塌到接近 0——那意味着最后一段时间画面是静止的。
    //
    // 用「末三段平均位移 / 中段位移」衡量节奏。线性反向下两条曲线相同，
    // 比值应该接近 1；easeInCubic 反向是 -84,-70,-55,-41,-28,-19,-13,-9,-6，
    // 末段只剩中段的 1/3，画面越走越慢直到停住。
    //
    // 阈值 0.7 就是这么定的：新实现实测 ≈1.0，旧实现实测 0.329，
    // 两边都留了余量，不会因为帧率抖动误报。
    final n = deltas.length;
    final mid = deltas[n ~/ 2].abs();
    final tail =
        deltas.sublist(n - 3).map((d) => d.abs()).reduce((a, b) => a + b) / 3;
    expect(
      tail,
      greaterThan(mid * 0.7),
      reason:
          '收拢末段明显减速（中段每帧 ${mid.toStringAsFixed(1)}px，'
          '末段每帧 ${tail.toStringAsFixed(1)}px，比值 '
          '${(tail / mid).toStringAsFixed(2)}）。'
          '位移越走越小、末尾趋近于零 = 动画提前"结束"，之后才硬切——'
          '这就是收尾闪烁。逐帧位移：'
          '${deltas.map((d) => d.toStringAsFixed(0)).join(", ")}',
    );
  });
}

/// 顶部有一块明显标记的内容，用来观察顶栏有没有被裁掉。
class _TopMarkedBody extends StatelessWidget {
  const _TopMarkedBody();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(height: 56, color: const Color(0xFFFF00FF)),
        const Expanded(child: ColoredBox(color: Color(0xFF101820))),
      ],
    );
  }
}
