import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/theme/app_tokens.dart';
import 'package:koyze/core/theme/effect_policy.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/glass_backdrop.dart';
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

  testWidgets('卡片等比缩放时玻璃尺寸随变换更新，固定原点不漂移', (tester) async {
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
    final full = render.shaderBounds;
    await tester.pumpWidget(surface(0.5));
    expect(render.shaderBounds.topLeft, full.topLeft);
    expect(render.shaderBounds.size, const Size(50, 20));
  });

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
      expect(tester.widget<LiquidGlassBackdrop>(toolbar).frost, 0);
      final barFrost = find.descendant(
        of: find.byType(GradientFrost),
        matching: find.byType(BackdropFilter),
      );
      expect(barFrost, blur > 0 ? findsOneWidget : findsNothing);
      if (blur > 0) {
        final filter = tester
            .widget<BackdropFilter>(barFrost)
            .filterConfig!
            .resolve(const ImageFilterContext(bounds: Rect.zero));
        final sigma = GlassEffectConfig.scaleSurfaceBlur(16);
        expect(
          filter,
          ui.ImageFilter.compose(
            outer: ui.ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.mirror,
            ),
            inner: ui.ColorFilter.matrix(
              glassSaturationMatrix(AppGlass.saturate),
            ),
          ),
        );
      }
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

  testWidgets('Impeller 顶栏满档虚化时下缘仍能折射清晰的颜色', (tester) async {
    await tester.runAsync(LiquidGlassShader.init);
    expect(LiquidGlassShader.available, isTrue);
    const frame = ValueKey('frosted-toolbar-frame');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(240, 220);
    addTearDown(tester.view.reset);
    addTearDown(() {
      GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
      GlassEffectConfig.setSurfaceOpacity(
        GlassEffectConfig.defaultSurfaceOpacity,
      );
    });
    GlassEffectConfig.setSurfaceBlur(1);
    GlassEffectConfig.setSurfaceOpacity(0);
    GlassEffectConfig.setLiquidGlass(false);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const RepaintBoundary(
          key: frame,
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: Color(0xFF202020))),
              Positioned(
                top: 20,
                left: 0,
                right: 0,
                height: 20,
                child: ColoredBox(color: Color(0xFF00FF00)),
              ),
              Positioned(
                top: 77,
                left: 0,
                right: 0,
                height: 10,
                child: ColoredBox(color: Color(0xFF00FF00)),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 100,
                child: GradientFrost(
                  shareBackdrop: false,
                  child: SizedBox.expand(),
                ),
              ),
            ],
          ),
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

    int greenContrast(ByteData image, int y) {
      final i = (y * 240 + 120) * 4;
      return image.getUint8(i + 1) - image.getUint8(i);
    }

    final frosted = await pixels();
    GlassEffectConfig.setLiquidGlass(true);
    await tester.pump();
    final liquid = await pixels();
    expect(
      greenContrast(liquid, 92),
      greaterThan(greenContrast(frosted, 92) + 60),
      reason: '下缘应读到折射后的绿条，而不是对已经糊掉的纹理只描一条高光',
    );
    expect(
      greenContrast(liquid, 30),
      inInclusiveRange(10, 100),
      reason: '状态栏区域仍然虚化，不能直接透出原始色条',
    );
    expect(
      (greenContrast(liquid, 80) - greenContrast(liquid, 81)).abs(),
      lessThan(15),
      reason: '折射带淡入虚化层，不应形成另一条清晰的边界',
    );

    GlassEffectConfig.setSurfaceBlur(0);
    await tester.pump();
    final clearLiquid = await pixels();
    expect(greenContrast(clearLiquid, 92), greaterThan(100));
    expect(greenContrast(clearLiquid, 30), greaterThan(150));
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

      // 0、1 为输入纹理尺寸；2..19 由 RenderLiquidGlass 写入。
      addTearDown(shader.dispose);
      for (var index = 0; index < 20; index++) {
        expect(
          () => shader.setFloat(index, 1),
          returnsNormally,
          reason: 'uniform $index 越界，说明 shader 的参数表比 Dart 侧短',
        );
      }
      // 防止着色器新增参数却没有同步 Dart 写入端。
      expect(() => shader.setFloat(20, 1), throwsRangeError);
    });

    test('栏底与卡片直边的折射一致，栏顶和两侧保持原背景', () async {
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
          ..shader = ui.Gradient.linear(Offset.zero, rect.bottomRight, [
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
          0, // uFrostedEdgeOverlay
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

      for (var y = height - 20; y < height - 2; y++) {
        expect(
          pixel(bar, width ~/ 2, y),
          pixel(card, width ~/ 2, y),
          reason: '栏底第 ${height - y} 行应与卡片直边相同',
        );
      }
      // 越过旧的 12 像素边界也还有折射，避免两者只是同时没有画出来。
      expect(pixel(bar, 60, 46), isNot(pixel(source, 60, 46)));
      for (final (x, y) in [(60, 2), (2, 30), (117, 30)]) {
        expect(pixel(bar, x, y), pixel(source, x, y));
      }
      int alpha(ByteData data, int x, int y) =>
          data.getUint8((y * width + x) * 4 + 3);
      expect(alpha(bar, 60, 57), 255);
      expect(alpha(bar, 60, 58), lessThan(255));
      expect(alpha(bar, 60, 59), lessThan(alpha(bar, 60, 58)));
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
