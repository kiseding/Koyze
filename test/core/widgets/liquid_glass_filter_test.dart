import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/theme/effect_policy.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/glass_backdrop.dart';
import 'package:koyze/core/widgets/gradient_bar_backgrounds.dart';
import 'package:koyze/core/widgets/koyze_modal.dart';
import 'package:koyze/core/widgets/koyze_sheet.dart';
import 'package:koyze/core/widgets/liquid_glass.dart';
import 'package:koyze/core/widgets/liquid_glass_filter.dart';
import 'package:koyze/core/widgets/origo_chrome.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 液态玻璃：开关状态、往回退的那条路，以及圆角折算。
///
/// 默认渲染后端验证普通毛玻璃降级，`--enable-impeller` 验证真实背景滤镜。
/// 两种后端都能用 `Paint.shader` 检查固定纹理上的折射像素。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    GlassEffectConfig.setLiquidGlass(GlassEffectConfig.defaultLiquidGlass);
    GlassScrollActivity.reset();
  });

  group('着色器不可用时的退化', () {
    test('不支持背景着色器滤镜的后端初始化后仍走降级', () async {
      await LiquidGlassShader.init();
      expect(LiquidGlassShader.available, isFalse);
      expect(GlassEffectConfig.liquidGlass, isFalse);
    }, skip: ui.ImageFilter.isShaderFilterSupported);

    testWidgets('仍画一整块毛玻璃，而不是留一块透明板', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GlassBackdrop(
              sigma: 12,
              allowBlur: true,
              radius: 16,
              child: SizedBox(width: 100, height: 40),
            ),
          ),
        ),
      );

      expect(find.byType(LiquidGlassBackdrop), findsNothing);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('开关打开也照样退回', (tester) async {
      GlassEffectConfig.setLiquidGlass(true);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GlassBackdrop(
              sigma: 12,
              allowBlur: true,
              radius: 0,
              child: SizedBox(width: 100, height: 40),
            ),
          ),
        ),
      );

      expect(find.byType(LiquidGlassBackdrop), findsNothing);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('没有圆角信息时不走液态玻璃', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GlassBackdrop(
              sigma: 12,
              allowBlur: true,
              child: SizedBox(width: 100, height: 40),
            ),
          ),
        ),
      );

      expect(find.byType(LiquidGlassBackdrop), findsNothing);
    });
  });

  testWidgets('Impeller 保留图层滚动时高光随玻璃一起移动', (tester) async {
    await tester.runAsync(LiquidGlassShader.init);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(240, 320);
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const frame = ValueKey('moving-glass-frame');
    const surface = ValueKey('moving-glass-surface');
    for (final frost in [0.0, 5.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: frame,
            child: ColoredBox(
              color: const Color(0xFF202020),
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  const SizedBox(height: 120),
                  LiquidGlassBackdrop(
                    key: surface,
                    radius: 16,
                    frost: frost,
                    child: const SizedBox(height: 120),
                  ),
                  const SizedBox(height: 360),
                ],
              ),
            ),
          ),
        ),
      );
      controller.jumpTo(0);
      await tester.pump();

      Future<void> checkEdge(int expectedY) async {
        expect(tester.getTopLeft(find.byKey(surface)).dy, expectedY);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(frame),
        );
        final pixels = (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            return (await image.toByteData())!;
          } finally {
            image.dispose();
          }
        }))!;
        int red(int y) => pixels.getUint8((y * 240 + 120) * 4);
        expect(
          red(expectedY + 2),
          greaterThan(red(expectedY + 30) + 5),
          reason: 'frost=$frost, y=$expectedY',
        );
        expect(red(expectedY + 60), closeTo(red(expectedY + 30), 2));
      }

      final layer = tester.layers.whereType<BackdropFilterLayer>().single;
      final originalFilter = layer.filter;
      expect(originalFilter, isNotNull);
      await checkEdge(120);

      controller.jumpTo(60);
      await tester.pump();
      // Verify the submitted frame before toImage builds another scene.
      expect(
        tester.layers.whereType<BackdropFilterLayer>().single,
        same(layer),
      );
      expect(layer.filter, isNotNull);
      expect(layer.filter, isNot(same(originalFilter)));
      await checkEdge(60);
    }
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets('Impeller 锚定浮层的玻璃下缘跟随浮层', (tester) async {
    await tester.runAsync(LiquidGlassShader.init);
    expect(LiquidGlassShader.available, isTrue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(240, 320);
    addTearDown(tester.view.reset);
    final link = LayerLink();
    final anchor = ValueNotifier(const Offset(70, 120));
    addTearDown(anchor.dispose);
    const frame = ValueKey('linked-glass-frame');
    const surface = ValueKey('linked-glass-surface');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: RepaintBoundary(
          key: frame,
          child: ColoredBox(
            color: const Color(0xFF202020),
            child: Stack(
              children: [
                ValueListenableBuilder(
                  valueListenable: anchor,
                  builder: (context, offset, child) => Positioned(
                    left: offset.dx,
                    top: offset.dy,
                    child: child!,
                  ),
                  child: CompositedTransformTarget(
                    link: link,
                    child: const SizedBox(width: 1, height: 1),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  child: CompositedTransformFollower(
                    link: link,
                    child: const RepaintBoundary(
                      child: LiquidGlassBackdrop(
                        key: surface,
                        radius: 0,
                        frost: 0,
                        bottomEdgeOnly: true,
                        child: SizedBox(width: 90, height: 45),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final render = tester.renderObject<RenderLiquidGlass>(find.byKey(surface));

    Future<void> expectAlignedEdge() async {
      final bounds = tester.getRect(find.byKey(surface));
      expect(bounds.topLeft, anchor.value);
      // Check the submitted scene before toImage submits another one.
      expect(render.debugShaderBounds, bounds);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(frame),
      );
      final colors = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final pixels = (await image.toByteData())!;
          int red(double y) => pixels.getUint8(
            (y.toInt() * image.width + bounds.center.dx.toInt()) * 4,
          );
          return (red(bounds.bottom - 2), red(bounds.bottom + 8));
        } finally {
          image.dispose();
        }
      });
      expect(colors!.$1, greaterThan(colors.$2 + 5));
    }

    await expectAlignedEdge();
    anchor.value = const Offset(108, 176);
    await tester.pump();
    await expectAlignedEdge();
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets('卡片等比缩放时玻璃尺寸随变换更新，固定原点不漂移', (tester) async {
    await tester.runAsync(LiquidGlassShader.init);
    Widget surface(double scale) => MaterialApp(
      home: Center(
        child: Transform.scale(
          alignment: Alignment.topLeft,
          scale: scale,
          child: const LiquidGlassBackdrop(
            radius: 16,
            frost: 0,
            child: SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    await tester.pumpWidget(surface(1));
    final render = tester.renderObject<RenderLiquidGlass>(
      find.byType(LiquidGlassBackdrop),
    );
    final full = render.debugShaderBounds!;
    await tester.pumpWidget(surface(0.5));
    expect(render.debugShaderBounds, full.topLeft & const Size(50, 20));
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets('Impeller 背景滤镜覆盖底部控件和视口顶缘', (tester) async {
    await tester.runAsync(LiquidGlassShader.init);
    expect(LiquidGlassShader.available, isTrue);
    const frame = ValueKey('glass-frame');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(240, 320);
    addTearDown(tester.view.reset);
    addTearDown(
      () => GlassEffectConfig.setSurfaceBlur(
        GlassEffectConfig.defaultSurfaceBlur,
      ),
    );
    for (final (dpr, blur, scrolling) in [
      (1.0, 0.0, false),
      (1.0, 0.5, true),
      (1.0, 0.5, false),
      (2.625, 0.5, false),
      (2.625, 1.0, true),
    ]) {
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(240 * dpr, 320 * dpr);
      GlassEffectConfig.setSurfaceBlur(blur);
      GlassScrollActivity.set(scrolling);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: frame,
              child: SizedBox(
                width: 240,
                height: 320,
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0xFF202020)),
                    ),
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 60,
                      child: GradientFrost(
                        shareBackdrop: false,
                        child: SizedBox.expand(),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 8,
                      height: 66,
                      child: LiquidGlassSurface(
                        borderRadius: BorderRadius.circular(20),
                        blur: 22,
                        keepBlurWhileScrolling: true,
                        sheen: false,
                        borderColor: Colors.transparent,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(frame),
      );
      final pixels = (await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: dpr);
        try {
          return (await image.toByteData())!;
        } finally {
          image.dispose();
        }
      }))!;
      int red(int x, int y) => pixels.getUint8(
        ((y * dpr).floor() * (240 * dpr).round() + (x * dpr).floor()) * 4,
      );
      final mode = 'DPR=$dpr, blur=$blur, scrolling=$scrolling';
      final toolbar = find.descendant(
        of: find.byType(GradientFrost),
        matching: find.byType(LiquidGlassBackdrop),
      );
      final barFrost = tester.widget<LiquidGlassBackdrop>(toolbar).frost;
      expect(barFrost, closeTo(13.2 * blur, 0.001));
      expect(
        find.descendant(
          of: find.byType(GradientFrost),
          matching: find.byType(BackdropFilter),
        ),
        findsNothing,
        reason: '独立磨砂层会被较锐利的折射结果盖住',
      );
      final mini = find.descendant(
        of: find.byType(LiquidGlassSurface),
        matching: find.byType(LiquidGlassBackdrop),
      );
      expect(
        tester.widget<LiquidGlassBackdrop>(mini).frost,
        closeTo(13.2 * blur, 0.001),
      );
      expect(red(120, 247), greaterThan(red(120, 270) + 8), reason: mode);
      expect(red(120, 0), closeTo(red(120, 12), 2), reason: mode);
      expect(red(120, 12), greaterThan(45), reason: mode);
      expect(red(0, 12), closeTo(red(120, 12), 2), reason: mode);
    }
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets('Impeller 顶栏和迷你控制栏的虚化与不透明度一致', (tester) async {
    await tester.runAsync(LiquidGlassShader.init);
    expect(LiquidGlassShader.available, isTrue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(384, 160);
    addTearDown(tester.view.reset);
    addTearDown(() {
      GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
      GlassEffectConfig.setSurfaceOpacity(
        GlassEffectConfig.defaultSurfaceOpacity,
      );
    });
    GlassEffectConfig.setLiquidGlass(true);
    GlassEffectConfig.setSurfaceBlur(0);
    GlassEffectConfig.setSurfaceOpacity(0);

    const frame = ValueKey('matched-glass-frame');
    const barLeft = 18.0;
    const miniLeft = 204.0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: RepaintBoundary(
          key: frame,
          child: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: Color(0xFF202020)),
              ),
              // For a vertical stripe, the bar's vertical face refraction
              // does not affect these readings. Only frost and tint should.
              for (final left in [barLeft, miniLeft])
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: left + 64,
                  width: 18,
                  child: const ColoredBox(color: Color(0xFFE0E0E0)),
                ),
              Positioned(
                top: 40,
                left: barLeft,
                width: 162,
                height: 80,
                child: Builder(
                  builder: (context) => GradientAppBarBackground(
                    background: koyzeAppBarBackground(context),
                  ),
                ),
              ),
              Positioned(
                top: 40,
                left: miniLeft,
                width: 162,
                height: 80,
                child: LiquidGlassSurface(
                  borderRadius: BorderRadius.circular(20),
                  blur: GlassEffectConfig.controlBarBlur,
                  saturation: GlassEffectConfig.controlBarSaturation,
                  keepBlurWhileScrolling: true,
                  sheen: false,
                  borderColor: Colors.transparent,
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(frame),
    );
    Future<(int, int)> materialSamples({
      required double blur,
      required double opacity,
    }) async {
      GlassEffectConfig.setSurfaceBlur(blur);
      GlassEffectConfig.setSurfaceOpacity(opacity);
      await tester.pump();
      final data = (await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          return (await image.toByteData())!;
        } finally {
          image.dispose();
        }
      }))!;
      int red(double left, int x) =>
          data.getUint8((68 * 384 + left.toInt() + x) * 4);
      for (final x in [52, 68, 73, 80, 86, 93]) {
        expect(
          red(barLeft, x),
          closeTo(red(miniLeft, x), 3),
          reason: 'x=$x, blur=$blur, opacity=$opacity',
        );
      }
      // Sample the stripe's center and immediately outside its edge, where
      // the blur both reduces the peak and spreads the highlight outward.
      return (red(barLeft, 73), red(barLeft, 86));
    }

    final (clearStripe, clearBg) = await materialSamples(blur: 0, opacity: 0);
    final (softStripe, softBg) = await materialSamples(blur: 0.5, opacity: 0);
    final (frostedStripe, frostedBg) = await materialSamples(
      blur: 1,
      opacity: 0,
    );
    expect(clearStripe - clearBg, greaterThan(softStripe - softBg + 20));
    expect(softStripe - softBg, greaterThan(frostedStripe - frostedBg + 20));
    expect(frostedStripe, greaterThan(frostedBg + 10));

    const tintRed = 0x14;
    final (halfStripe, halfBg) = await materialSamples(blur: 1, opacity: 0.5);
    expect(halfStripe, closeTo((frostedStripe + tintRed) / 2, 2));
    expect(halfBg, closeTo((frostedBg + tintRed) / 2, 2));
    final (solidStripe, solidBg) = await materialSamples(blur: 1, opacity: 1);
    expect(solidStripe, tintRed);
    expect(solidBg, tintRed);
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  testWidgets(
    'Impeller 顶栏满档虚化时状态栏、导航区和下缘都有折射',
    (tester) async {
      await tester.runAsync(LiquidGlassShader.init);
      expect(LiquidGlassShader.available, isTrue);
      const frame = ValueKey('frosted-toolbar-frame');
      const bandWidth = 120.0;
      const width = 360;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(width * 1.0, 220);
      addTearDown(tester.view.reset);
      addTearDown(() {
        GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
        GlassEffectConfig.setSurfaceOpacity(
          GlassEffectConfig.defaultSurfaceOpacity,
        );
      });
      GlassEffectConfig.setSurfaceBlur(1);
      GlassEffectConfig.setSurfaceOpacity(0);
      GlassEffectConfig.setLiquidGlass(true);
      Widget toolbarScene({required bool refracted}) => MaterialApp(
        theme: ThemeData.dark(),
        home: RepaintBoundary(
          key: frame,
          child: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: Color(0xFF202020)),
              ),
              const Positioned(
                top: 18,
                left: 0,
                width: bandWidth,
                height: 16,
                child: ColoredBox(color: Color(0xFF00FF00)),
              ),
              const Positioned(
                top: 60,
                left: bandWidth,
                width: bandWidth,
                height: 14,
                child: ColoredBox(color: Color(0xFF00FF00)),
              ),
              const Positioned(
                top: 87,
                left: bandWidth * 2,
                width: bandWidth,
                height: 16,
                child: ColoredBox(color: Color(0xFF00FF00)),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 120,
                child: refracted
                    ? const GradientFrost(
                        shareBackdrop: false,
                        child: SizedBox.expand(),
                      )
                    : LiquidGlassBackdrop(
                        radius: 0,
                        frost: GlassEffectConfig.liquidFrost(
                          GlassEffectConfig.scaleSurfaceBlur(
                            GlassEffectConfig.controlBarBlur,
                          ),
                        ),
                        opacity: 0,
                        bottomEdgeOnly: true,
                        shareBackdrop: false,
                        child: const SizedBox.expand(),
                      ),
              ),
            ],
          ),
        ),
      );

      Future<ByteData> pixels() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(frame),
        );
        return (await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            return (await image.toByteData())!;
          } finally {
            image.dispose();
          }
        }))!;
      }

      int greenContrast(ByteData image, int x, int y) {
        final i = (y * width + x) * 4;
        return image.getUint8(i + 1) - image.getUint8(i);
      }

      // Keep the input blur identical in both frames. Switching to frosted
      // glass would also change the blur radius and saturation.
      await tester.pumpWidget(toolbarScene(refracted: false));
      final frosted = await pixels();
      await tester.pumpWidget(toolbarScene(refracted: true));
      final liquid = await pixels();
      // Separate the source bands so their blur halos cannot overlap, then
      // probe equally far above and below each band for a directional shift.
      const probes = [
        (60, 15, 36, 30, '状态栏'),
        (180, 56, 77, 30, '导航区'),
        (300, 73, 116, 55, '下缘'),
      ];
      int downwardBias(ByteData image, int x, int above, int below) =>
          greenContrast(image, x, below) - greenContrast(image, x, above);
      for (final (x, above, below, gain, region) in probes) {
        // Measure the shift independently of the legibility tint, which
        // lowers the peak contrast but cannot shift the band down.
        expect(
          downwardBias(liquid, x, above, below) -
              downwardBias(frosted, x, above, below),
          greaterThan(gain),
          reason: '$region 应有定向折射',
        );
        expect(
          greenContrast(liquid, x, below),
          greaterThan(60),
          reason: '$region 满档虚化后仍能看见下移的绿条',
        );
      }
      expect(
        greenContrast(liquid, 60, 25),
        lessThan(150),
        reason: '状态栏仍须柔化背后的高对比度内容',
      );
      expect(
        (greenContrast(liquid, 300, 99) - greenContrast(liquid, 300, 100))
            .abs(),
        lessThan(18),
        reason: '整面折射过渡到玻璃底缘时保持平滑',
      );

      GlassEffectConfig.setSurfaceBlur(0);
      await tester.pump();
      final clearLiquid = await pixels();
      for (final (x, _, below, _, region) in probes) {
        expect(
          greenContrast(clearLiquid, x, below),
          greaterThan(150),
          reason: region,
        );
      }
    },
    skip: !ui.ImageFilter.isShaderFilterSupported,
  );

  testWidgets('Impeller 设置面板里的预览顶栏仍有整面折射', (tester) async {
    await tester.runAsync(LiquidGlassShader.init);
    expect(LiquidGlassShader.available, isTrue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 440);
    addTearDown(tester.view.reset);
    GlassEffectConfig.setLiquidGlass(true);
    GlassEffectConfig.setSurfaceBlur(0.5);
    GlassEffectConfig.setSurfaceOpacity(0);
    addTearDown(() {
      GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
      GlassEffectConfig.setSurfaceOpacity(
        GlassEffectConfig.defaultSurfaceOpacity,
      );
    });
    const frame = ValueKey('preview-frame');
    const bar = ValueKey('preview-bar');
    const open = ValueKey('open-preview');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => RepaintBoundary(key: frame, child: child),
        home: Scaffold(
          backgroundColor: const Color(0xFF202020),
          body: Builder(
            builder: (context) => TextButton(
              key: open,
              onPressed: () => showKoyzeSheet<void>(
                context: context,
                isScrollControlled: true,
                separateGlassBackdrop: true,
                builder: (_) => const Padding(
                  padding: EdgeInsets.all(20),
                  child: SizedBox(
                    height: 150,
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(16)),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ColoredBox(color: Color(0xFF202020)),
                          ),
                          Positioned(
                            top: 10,
                            left: 0,
                            right: 0,
                            height: 16,
                            child: ColoredBox(color: Color(0xFF00FF00)),
                          ),
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: 60,
                            child: GradientFrost(
                              key: bar,
                              shareBackdrop: false,
                              child: SizedBox.expand(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(open));
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(frame),
    );
    Future<int> contrastBelowBand() async {
      final bounds = tester.getRect(find.byKey(bar));
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final data = (await image.toByteData())!;
          final x = bounds.center.dx.floor();
          final y = (bounds.top + 29).floor();
          final i = (y * image.width + x) * 4;
          return data.getUint8(i + 1) - data.getUint8(i);
        } finally {
          image.dispose();
        }
      }))!;
    }

    final liquid = await contrastBelowBand();
    GlassEffectConfig.setLiquidGlass(false);
    await tester.pump();
    final frosted = await contrastBelowBand();
    expect(liquid, greaterThan(frosted + 24), reason: '预览栏面应折射出下移的绿条');
  }, skip: !ui.ImageFilter.isShaderFilterSupported);

  for (final sheet in [false, true]) {
    testWidgets(
      'Impeller ${sheet ? 'sheet' : 'dialog'} keeps its optical edge',
      (tester) async {
        await tester.runAsync(LiquidGlassShader.init);
        GlassEffectConfig.setLiquidGlass(true);
        GlassEffectConfig.setSurfaceBlur(0);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 640);
        addTearDown(tester.view.reset);
        addTearDown(
          () => GlassEffectConfig.setSurfaceBlur(
            GlassEffectConfig.defaultSurfaceBlur,
          ),
        );
        const frame = ValueKey('modal-frame');
        const open = ValueKey('open-modal');
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) =>
                RepaintBoundary(key: frame, child: child),
            home: Scaffold(
              backgroundColor: const Color(0xFF202020),
              body: Builder(
                builder: (context) => TextButton(
                  key: open,
                  onPressed: () {
                    if (sheet) {
                      showKoyzeSheet<void>(
                        context: context,
                        builder: (_) => const SizedBox(height: 160),
                      );
                    } else {
                      showKoyzeDialog<void>(
                        context: context,
                        builder: (_) =>
                            const KoyzeDialog(content: SizedBox(height: 160)),
                      );
                    }
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        Future<void> checkEdge(String phase) async {
          final glass = find.byType(LiquidGlassBackdrop);
          expect(glass, findsOneWidget);
          final bounds = tester.getRect(glass);
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(frame),
          );
          final pixels = (await tester.runAsync(() async {
            final image = await boundary.toImage();
            try {
              return (await image.toByteData())!;
            } finally {
              image.dispose();
            }
          }))!;
          int red(double x, double y) =>
              pixels.getUint8((y.floor() * 360 + x.floor()) * 4);
          expect(
            red(bounds.center.dx, bounds.top + 2),
            greaterThan(red(bounds.center.dx, bounds.top + 24) + 3),
            reason:
                '$phase $bounds ${List.generate(32, (i) => red(bounds.center.dx, bounds.top + i))}',
          );
        }

        await tester.tap(find.byKey(open));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        await checkEdge('opening');
        await tester.pumpAndSettle();
        await checkEdge('settled');
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        await checkEdge('closing');
        await tester.pumpAndSettle();
      },
      skip: !ui.ImageFilter.isShaderFilterSupported,
    );
  }

  group('着色器本身', () {
    test('引擎能加载，且 uniform 布局与写入顺序一致', () async {
      // flutter_tester 不支持背景着色器滤镜，但仍可加载 FragmentProgram。
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass.frag',
      );
      final shader = program.fragmentShader();

      // 0、1 为输入纹理尺寸；2..18 由 RenderLiquidGlass 写入。
      addTearDown(shader.dispose);
      for (var index = 0; index < 19; index++) {
        expect(
          () => shader.setFloat(index, 1),
          returnsNormally,
          reason: 'uniform $index 越界，说明 shader 的参数表比 Dart 侧短',
        );
      }
      // 防止着色器新增参数却没有同步 Dart 写入端。
      expect(() => shader.setFloat(19, 1), throwsRangeError);
    });

    test('通栏整面折射，只有下缘有玻璃收边', () async {
      const width = 120;
      const height = 60;
      const rect = Rect.fromLTWH(0, 0, 120, 60);

      Future<ui.Image> rasterize(Paint paint) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(rect, paint);
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(width, height);
        } finally {
          picture.dispose();
        }
      }

      final background = await rasterize(
        Paint()
          ..shader = ui.Gradient.linear(Offset.zero, rect.bottomLeft, [
            const Color(0xFF181818),
            const Color(0xFFE8E8E8),
          ]),
      );
      addTearDown(background.dispose);
      final source = (await background.toByteData())!;
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass.frag',
      );

      Future<ByteData> renderGlass({
        required double radius,
        required bool bottomEdgeOnly,
      }) async {
        final shader = program.fragmentShader();
        addTearDown(shader.dispose);
        final uniforms = <double>[
          rect.width, rect.height, // uSize
          rect.width, rect.height, // uShape
          radius, 1, // uRadius, uDpr
          20, 1, 7, 0.9, // 厚度、折射、色散、高光
          0, 1, 2, // uTint, uOpacity, uRoundness
          0, 0, // uOrigin: the shape starts at the texture origin.
          bottomEdgeOnly ? 1 : 0,
          1, 1, 1, // uTintColor
        ];
        for (var i = 0; i < uniforms.length; i++) {
          shader.setFloat(i, uniforms[i]);
        }
        shader.setImageSampler(0, background);
        final image = await rasterize(Paint()..shader = shader);
        addTearDown(image.dispose);
        return (await image.toByteData())!;
      }

      final card = await renderGlass(radius: 16, bottomEdgeOnly: false);
      final bar = await renderGlass(radius: 0, bottomEdgeOnly: true);
      int pixel(ByteData data, int x, int y) =>
          data.getUint32((y * width + x) * 4);

      int red(ByteData data, int y) => data.getUint8((y * width + 60) * 4);
      for (final y in [12, 30]) {
        expect(
          red(bar, y),
          lessThan(red(source, y) - 8),
          reason: '栏面向上采样，应折射出渐变中更深的颜色',
        );
      }
      expect(red(bar, 2), lessThanOrEqualTo(red(source, 2)));
      for (final y in [2, 12, 30, 46, 55]) {
        for (final x in [2, 117]) {
          for (var channel = 0; channel < 4; channel++) {
            // Allow for gradient dithering amplified by the lower rim's glare.
            expect(
              bar.getUint8((y * width + x) * 4 + channel),
              closeTo(bar.getUint8((y * width + 60) * 4 + channel), 4),
              reason: '同一行的折射不随左右边缘变化 (x=$x, y=$y)',
            );
          }
        }
      }
      // 通栏的下缘与卡片（迷你控制栏）逐像素一致：同一套 SDF 切断加菲涅尔
      // 收边，不再为「横贯整屏」单独压淡或摊宽。
      int alpha(ByteData data, int x, int y) =>
          data.getUint8((y * width + x) * 4 + 3);
      for (var y = height - 6; y < height; y++) {
        expect(
          pixel(bar, 60, y),
          pixel(card, 60, y),
          reason: '通栏底缘的折射与透明度都和卡片底边一致',
        );
        expect(alpha(bar, 60, y), alpha(card, 60, y));
      }
      expect(alpha(bar, 60, 0), 255);
    });
  });

  group('圆角折算', () {
    test('四角同半径才折算得出', () {
      expect(uniformGlassRadius(BorderRadius.circular(12)), 12);
      expect(uniformGlassRadius(BorderRadius.zero), 0);
    });

    test('上圆下方的面板折算不出来', () {
      // 底部面板常见形状：着色器只认一个半径，硬套会让折射边和裁剪对不上。
      expect(
        uniformGlassRadius(
          const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        isNull,
      );
    });

    test('椭圆角折算不出来', () {
      expect(
        uniformGlassRadius(const BorderRadius.all(Radius.elliptical(12, 8))),
        isNull,
      );
    });
  });

  group('开关状态', () {
    test('默认打开', () {
      expect(GlassEffectConfig.defaultLiquidGlass, isTrue);
      expect(GlassEffectConfig.liquidGlassPreferred, isTrue);
    });

    test('整体关闭玻璃效果时不生效', () {
      GlassEffectConfig.setDisableAllGlassEffects(true);
      addTearDown(() => GlassEffectConfig.setDisableAllGlassEffects(false));

      expect(GlassEffectConfig.liquidGlassPreferred, isFalse);
      expect(GlassEffectConfig.liquidGlass, isFalse);
    });

    test('改了会通知已经建好的玻璃面', () {
      var notified = 0;
      void listener() => notified++;
      GlassEffectConfig.liquidGlassListenable.addListener(listener);
      addTearDown(
        () => GlassEffectConfig.liquidGlassListenable.removeListener(listener),
      );

      GlassEffectConfig.setLiquidGlass(false);
      expect(notified, 1);

      // 写同一个值不该再触发一次重建。
      GlassEffectConfig.setLiquidGlass(false);
      expect(notified, 1);
    });

    test('虚化折算：满档也只到「柔和」材质的量级', () {
      // 顶栏基线 15 × 模糊系数 0.85 ≈ 12.75，折算后约 3.8。
      expect(GlassEffectConfig.liquidFrost(12.75), closeTo(3.825, 0.001));
      // 0 档就是完全清透，纯靠折射成形。
      expect(GlassEffectConfig.liquidFrost(0), 0);
    });
  });

  group('持久化', () {
    Future<StorageService> storageWith(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      return StorageService.forTesting(await SharedPreferences.getInstance());
    }

    test('空存储退到出厂值（开）', () async {
      final storage = await storageWith(<String, Object>{});
      final notifier = LiquidGlassNotifier(storage: () async => storage);
      await Future<void>.delayed(Duration.zero);

      expect(notifier.value, GlassEffectConfig.defaultLiquidGlass);
    });

    test('读回关闭状态', () async {
      final storage = await storageWith({'liquid_glass_enabled': false});
      final notifier = LiquidGlassNotifier(storage: () async => storage);
      await Future<void>.delayed(Duration.zero);

      expect(notifier.value, isFalse);
    });

    test('切换会落盘', () async {
      final storage = await storageWith(<String, Object>{});
      final notifier = LiquidGlassNotifier(storage: () async => storage);
      await Future<void>.delayed(Duration.zero);

      notifier.setEnabled(false);
      await Future<void>.delayed(Duration.zero);

      expect(storage.getBool('liquid_glass_enabled'), isFalse);
      expect(notifier.value, isFalse);
    });
  });
}
