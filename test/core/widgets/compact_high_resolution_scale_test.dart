import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/compact_high_resolution_scale.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('威朗 Pro 1920×720 无论原生或预缩放 DPI，1.0x/1.5x/2.0x 均精准映射物理分辨率', () {
    for (final reportedDpr in [1.0, 720 / 520, 1.5, 2.0]) {
      final logical = Size(1920 / reportedDpr, 720 / reportedDpr);
      for (final target in [1.0, 1.5, 2.0]) {
        final scale = resolveAppFrameScale(
          platform: TargetPlatform.android,
          logicalSize: logical,
          devicePixelRatio: reportedDpr,
          isLandscape: true,
          landscapeScale: target,
        );
        expect(logical.width / scale, closeTo(1920 / target, 1.0));
        expect(logical.height / scale, closeTo(720 / target, 1.0));
      }
    }
  });

  test('高密手机横屏 1.0x 保持原尺寸，选大倍率时短边不低于 300dp', () {
    const phoneLandscape = Size(852, 393);
    expect(
      resolveAppFrameScale(
        platform: TargetPlatform.android,
        logicalSize: phoneLandscape,
        devicePixelRatio: 3.0,
        isLandscape: true,
        landscapeScale: 1.0,
      ),
      1.0,
    );
    final zoomScale = resolveAppFrameScale(
      platform: TargetPlatform.android,
      logicalSize: phoneLandscape,
      devicePixelRatio: 3.0,
      isLandscape: true,
      landscapeScale: 2.0,
    );
    expect(phoneLandscape.height / zoomScale, closeTo(300.0, 0.1));
  });

  testWidgets('CompactHighResolutionFrame 在横屏下随设置实时切换 1.0x / 1.5x / 2.0x', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(1920, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Size? observedSize;
    final container = ProviderContainer();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: CompactHighResolutionFrame(
            child: Builder(
              builder: (context) {
                observedSize = MediaQuery.sizeOf(context);
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(observedSize, const Size(1920, 720));

    await container.read(landscapeScaleProvider.notifier).setScale(1.5);
    await tester.pump();
    expect(observedSize!.width, closeTo(1280, 0.5));
    expect(observedSize!.height, closeTo(480, 0.5));

    await container.read(landscapeScaleProvider.notifier).setScale(2.0);
    await tester.pump();
    expect(observedSize!.width, closeTo(960, 0.5));
    expect(observedSize!.height, closeTo(360, 0.5));

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });
}
