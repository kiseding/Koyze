import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/theme/effect_policy.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/glass_backdrop.dart';
import 'package:koyze/core/widgets/liquid_glass_filter.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 液态玻璃：开关状态、往回退的那条路，以及圆角折算。
///
/// `flutter_tester` 不支持 `ImageFilter.shader`，所以组件会退回普通毛玻璃。
/// 着色器仍可用 `Paint.shader` 和固定纹理绘制，用来检查折射像素。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    GlassEffectConfig.setLiquidGlass(GlassEffectConfig.defaultLiquidGlass);
    GlassScrollActivity.reset();
    GlassScrollActivity.resetPositionRevision();
  });

  group('着色器不可用时的退化', () {
    test('不支持背景着色器滤镜的后端初始化后仍走降级', () async {
      expect(ui.ImageFilter.isShaderFilterSupported, isFalse);
      await LiquidGlassShader.init();
      // 这条断言是给后来者看的：如果哪天 flutter_tester 支持了，下面那些
      // 「退回毛玻璃」的用例就不再成立，需要改成显式关闭着色器再验。
      expect(LiquidGlassShader.available, isFalse);
      expect(GlassEffectConfig.liquidGlass, isFalse);
    });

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

  testWidgets('滚动开始和结束都会让液态玻璃重新绘制位置参数', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LiquidGlassBackdrop(
            radius: 16,
            frost: 0,
            child: SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    final renderObject = tester.renderObject<RenderLiquidGlass>(
      find.byType(LiquidGlassBackdrop),
    );
    addTearDown(GlassScrollActivity.reset);

    GlassScrollActivity.set(true);
    await tester.pump();

    GlassScrollActivity.positionChanged();
    expect(renderObject.debugNeedsPaint, isTrue);
    await tester.pump();
    expect(renderObject.debugNeedsPaint, isFalse);

    GlassScrollActivity.positionChanged();
    expect(renderObject.debugNeedsPaint, isTrue);
    await tester.pump();
    expect(renderObject.debugNeedsPaint, isFalse);
    GlassScrollActivity.set(false);
  });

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

  group('着色器本身', () {
    test('引擎能加载，且 uniform 布局与写入顺序一致', () async {
      // flutter_tester 不支持背景着色器滤镜，但仍可加载 FragmentProgram。
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass.frag',
      );
      final shader = program.fragmentShader();

      // 0、1 为输入纹理尺寸；2..17 由 RenderLiquidGlass.paint 写入。
      addTearDown(shader.dispose);
      for (var index = 0; index < 18; index++) {
        expect(
          () => shader.setFloat(index, 1),
          returnsNormally,
          reason: 'uniform $index 越界，说明 shader 的参数表比 Dart 侧短',
        );
      }
      // 防止着色器新增参数却没有同步 Dart 写入端。
      expect(() => shader.setFloat(18, 1), throwsRangeError);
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
        Rect shape = rect,
      }) async {
        final shader = program.fragmentShader();
        addTearDown(shader.dispose);
        final uniforms = <double>[
          rect.width, rect.height, // uSize
          shape.width, shape.height, // uShape
          radius, 1, // uRadius, uDpr
          20, 1, 7, 0.9, // 厚度、折射、色散、高光
          0, 2, // uTint, uRoundness
          0, 0, // uOrigin：子通道内的玻璃原点（本用例裁剪余量为 0）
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

      // The shader works in the backdrop subpass, whose origin follows the
      // layer. A card moving left during a swipe, or a mini bar resting near
      // the screen bottom, must not shift the glass inside that subpass.
      for (final shape in [
        const Rect.fromLTWH(-28, 0, 120, 60),
        const Rect.fromLTWH(12, 900, 120, 60),
      ]) {
        final local = await renderGlass(
          radius: 16,
          bottomEdgeOnly: false,
          shape: shape,
        );
        for (final (x, y) in [(3, 30), (60, 30), (87, 30)]) {
          expect(
            pixel(local, x, y),
            pixel(card, x, y),
            reason: '玻璃不能跟着屏幕位置 $shape 跑出采样区',
          );
        }
      }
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
