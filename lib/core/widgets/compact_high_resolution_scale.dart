import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/car_mode/presentation/car_mode_provider.dart';
import '../../features/settings/presentation/settings_provider.dart';
import 'root_shell_layout.dart';

/// Scale used when a small, high-resolution Android panel reports too low a
/// density. Car head units often do this: a 1280×720 or 1920×1080 panel is
/// exposed as mdpi/hdpi, so Flutter lays the UI out in far too many logical
/// pixels and every control looks tiny.
///
/// Phones (high density, short logical side) and correctly configured tablets
/// (density above 1.6) stay at 1. The same thresholds are applied in
/// `MainActivity` before the Flutter view is created.
double compactHighResolutionScale({
  required TargetPlatform platform,
  required Size logicalSize,
  required double devicePixelRatio,
}) {
  if (platform != TargetPlatform.android || devicePixelRatio <= 0) return 1;
  final logicalShortest = logicalSize.shortestSide;
  final physicalShortest = logicalShortest * devicePixelRatio;
  if (physicalShortest < 700 ||
      logicalShortest < 640 ||
      devicePixelRatio > 1.6) {
    return 1;
  }
  const targetLogicalShortest = 520.0;
  final scale = logicalShortest / targetLogicalShortest;
  if (scale <= 1.05) return 1;
  return scale > 2.2 ? 2.2 : scale;
}

/// 计算整套应用根视口的有效缩放比：
///
/// - 竖屏时沿用 [compactHighResolutionScale]；
/// - 横屏时响应用户在设置中选择的 `1.0×` / `1.5×` / `2.0×`：
///   - 低/中密度 Android 车载/大屏（如威朗 Pro 1920×720，无论 ROM 或
///     `MainActivity` 给到 1.0 / 1.3846 / 1.5 / 2.0 dpi），将所选倍率直接
///     映射到真实物理像素密度（1920×720dp / 1280×480dp / 960×360dp）；
///   - 桌面 / iOS / 高密度手机横屏在逻辑尺寸上直接按所选倍率缩放，并确保
///     缩放后短边不低于 300dp，防止小屏手机无法操作。
double resolveAppFrameScale({
  required TargetPlatform platform,
  required Size logicalSize,
  required double devicePixelRatio,
  required bool isLandscape,
  required double landscapeScale,
}) {
  if (!isLandscape) {
    return compactHighResolutionScale(
      platform: platform,
      logicalSize: logicalSize,
      devicePixelRatio: devicePixelRatio,
    );
  }
  if (devicePixelRatio <= 0 || logicalSize.shortestSide <= 0) return 1.0;
  final target = normalizeLandscapeScale(landscapeScale);

  final physicalShortest = logicalSize.shortestSide * devicePixelRatio;
  final isLowDensityAndroidPanel =
      platform == TargetPlatform.android &&
      physicalShortest >= 600 &&
      physicalShortest <= 1200 &&
      devicePixelRatio <= 2.05;
  if (isLowDensityAndroidPanel) {
    return (target / devicePixelRatio).clamp(0.45, 2.5);
  }

  if (target <= 1.0) return 1.0;
  final maxSafeScale = math.max(1.0, logicalSize.shortestSide / 300.0);
  return math.min(target, maxSafeScale);
}

/// Lays the app out in scaled logical pixels and fits it cleanly to the window.
///
/// Supports both automatic high-resolution portrait density compensation and
/// explicit user-selected landscape UI scales (`1.0×`, `1.5×`, `2.0×`).
class CompactHighResolutionFrame extends ConsumerWidget {
  const CompactHighResolutionFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = MediaQuery.of(context);
    final forceLandscape = ref.watch(landscapeShellProvider);
    final isLandscape = shouldUseSideNavigation(
      size: media.size,
      orientation: media.orientation,
      platform: defaultTargetPlatform,
      isWeb: kIsWeb,
      forceLandscape: forceLandscape,
    );
    final userLandscapeScale = ref.watch(landscapeScaleProvider);
    final scale = resolveAppFrameScale(
      platform: defaultTargetPlatform,
      logicalSize: media.size,
      devicePixelRatio: media.devicePixelRatio,
      isLandscape: isLandscape,
      landscapeScale: userLandscapeScale,
    );
    if ((scale - 1.0).abs() < 0.005) return child;
    final size = Size(media.size.width / scale, media.size.height / scale);
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: MediaQuery(
          data: media.copyWith(
            size: size,
            devicePixelRatio: media.devicePixelRatio * scale,
            padding: media.padding / scale,
            viewPadding: media.viewPadding / scale,
            viewInsets: media.viewInsets / scale,
            systemGestureInsets: media.systemGestureInsets / scale,
          ),
          child: child,
        ),
      ),
    );
  }
}
