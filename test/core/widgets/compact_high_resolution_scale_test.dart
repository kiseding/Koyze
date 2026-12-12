import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/compact_high_resolution_scale.dart';

void main() {
  test('phone, desktop, and normal tablet densities stay unchanged', () {
    expect(
      compactHighResolutionScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(392, 852),
        devicePixelRatio: 3,
      ),
      1,
    );
    expect(
      compactHighResolutionScale(
        platform: TargetPlatform.iOS,
        logicalSize: const Size(1920, 1080),
        devicePixelRatio: 1,
      ),
      1,
    );
    expect(
      compactHighResolutionScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(800, 1280),
        devicePixelRatio: 2,
      ),
      1,
    );
  });

  test('under-reported car head unit density enlarges the interface', () {
    expect(
      compactHighResolutionScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(1920, 1080),
        devicePixelRatio: 1,
      ),
      closeTo(2.0769, 0.001),
    );
    expect(
      compactHighResolutionScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(1280, 720),
        devicePixelRatio: 1,
      ),
      closeTo(1.3846, 0.001),
    );
    expect(
      compactHighResolutionScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(2560, 1440),
        devicePixelRatio: 1,
      ),
      2.2,
    );
  });

  test('默认 auto 下普通 720p 手机、平板与常规车机绝不被误缩小', () {
    // 720p 千元机 (1600×720, DPR 2.0 → 800×360)
    expect(
      resolveAppFrameScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(800, 360),
        devicePixelRatio: 2.0,
        isLandscape: true,
        landscapeScale: LandscapeUiScale.auto,
      ),
      1.0,
    );
    // 720p 千元机即使手动选 1.0x 也不应缩成半大 (DPR 2.0 > 1.6 不算低密车机)
    expect(
      resolveAppFrameScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(800, 360),
        devicePixelRatio: 2.0,
        isLandscape: true,
        landscapeScale: LandscapeUiScale.x10,
      ),
      1.0,
    );
    // 1200×1920 平板 (DPR 2.0 → 960×600)
    expect(
      resolveAppFrameScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(960, 600),
        devicePixelRatio: 2.0,
        isLandscape: true,
        landscapeScale: LandscapeUiScale.auto,
      ),
      1.0,
    );
    expect(
      resolveAppFrameScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(960, 600),
        devicePixelRatio: 2.0,
        isLandscape: true,
        landscapeScale: LandscapeUiScale.x10,
      ),
      1.0,
    );
    // 800×1280 平板 (DPR 1.33 → 960×600)：默认 auto 保持原尺寸不变
    expect(
      resolveAppFrameScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(960, 600),
        devicePixelRatio: 1.33,
        isLandscape: true,
        landscapeScale: LandscapeUiScale.auto,
      ),
      1.0,
    );
    // 1280×720 车机 (MainActivity 预缩放后 924×520, DPR 1.3846)：默认 auto 不变
    expect(
      resolveAppFrameScale(
        platform: TargetPlatform.android,
        logicalSize: const Size(1280 / (720 / 520), 520),
        devicePixelRatio: 720 / 520,
        isLandscape: true,
        landscapeScale: LandscapeUiScale.auto,
      ),
      1.0,
    );
  });

  test('威朗 Pro 1920×720 低密面板（DPR ≤ 1.6）显式选 1.0x/1.5x/2.0x 精准映射物理分辨率', () {
    for (final reportedDpr in [1.0, 720 / 520, 1.5]) {
      final logical = Size(1920 / reportedDpr, 720 / reportedDpr);
      for (final option in [
        LandscapeUiScale.x10,
        LandscapeUiScale.x15,
        LandscapeUiScale.x20,
      ]) {
        final scale = resolveAppFrameScale(
          platform: TargetPlatform.android,
          logicalSize: logical,
          devicePixelRatio: reportedDpr,
          isLandscape: true,
          landscapeScale: option,
        );
        expect(logical.width / scale, closeTo(1920 / option.factor!, 1.0));
        expect(logical.height / scale, closeTo(720 / option.factor!, 1.0));
      }
    }
  });

  test('小屏手机横屏准确识别不支持 1.5x / 2.0x，大屏全支持', () {
    const phoneLandscape = Size(852, 393);
    expect(
      isLandscapeScaleSupported(
        platform: TargetPlatform.android,
        rawLogicalSize: phoneLandscape,
        rawDevicePixelRatio: 3.0,
        option: LandscapeUiScale.auto,
      ),
      isTrue,
    );
    expect(
      isLandscapeScaleSupported(
        platform: TargetPlatform.android,
        rawLogicalSize: phoneLandscape,
        rawDevicePixelRatio: 3.0,
        option: LandscapeUiScale.x10,
      ),
      isTrue,
    );
    expect(
      isLandscapeScaleSupported(
        platform: TargetPlatform.android,
        rawLogicalSize: phoneLandscape,
        rawDevicePixelRatio: 3.0,
        option: LandscapeUiScale.x15,
      ),
      isFalse,
    );
    expect(
      isLandscapeScaleSupported(
        platform: TargetPlatform.android,
        rawLogicalSize: phoneLandscape,
        rawDevicePixelRatio: 3.0,
        option: LandscapeUiScale.x20,
      ),
      isFalse,
    );
    // 威朗 Pro 1920×720 即使经过 MainActivity 预缩放也全部支持 1.0x / 1.5x / 2.0x
    for (final option in LandscapeUiScale.values) {
      expect(
        isLandscapeScaleSupported(
          platform: TargetPlatform.android,
          rawLogicalSize: const Size(1920 / (720 / 520), 520),
          rawDevicePixelRatio: 720 / 520,
          option: option,
        ),
        isTrue,
      );
    }
  });

  test('core/widgets/compact_high_resolution_scale.dart 不逆向依赖 features 层', () {
    final source = File(
      'lib/core/widgets/compact_high_resolution_scale.dart',
    ).readAsStringSync();
    expect(source, isNot(contains('features/')));
  });

  testWidgets('CompactHighResolutionFrame 随传入倍率实时切换 1.0x / 1.5x / 2.0x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Size? observedSize;
    Size? observedRaw;

    Future<void> pumpScale(LandscapeUiScale scale) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CompactHighResolutionFrame(
            landscapeScale: scale,
            child: Builder(
              builder: (context) {
                observedSize = MediaQuery.sizeOf(context);
                observedRaw = AppFrameRawViewportScope.maybeOf(
                  context,
                )?.rawLogicalSize;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pumpScale(LandscapeUiScale.auto);
    // Android 1920×720 DPR=1.0 下 auto 沿用原生自适应缩放（720/520 = 1.3846×）
    expect(observedSize!.height, closeTo(520, 0.5));
    expect(observedRaw, const Size(1920, 720));

    await pumpScale(LandscapeUiScale.x10);
    expect(observedSize!.width, closeTo(1920, 0.5));
    expect(observedSize!.height, closeTo(720, 0.5));
    expect(observedRaw, const Size(1920, 720));

    await pumpScale(LandscapeUiScale.x15);
    expect(observedSize!.width, closeTo(1280, 0.5));
    expect(observedSize!.height, closeTo(480, 0.5));
    expect(observedRaw, const Size(1920, 720));

    await pumpScale(LandscapeUiScale.x20);
    expect(observedSize!.width, closeTo(960, 0.5));
    expect(observedSize!.height, closeTo(360, 0.5));
    expect(observedRaw, const Size(1920, 720));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
