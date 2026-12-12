import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'root_shell_layout.dart';

/// 横屏界面显示倍率选项。
///
/// - [auto]：默认跟随设备原生/系统密度，不改变普通手机、平板与桌面的外观；
/// - [x10] / [x15] / [x20]：用户主动选择的横屏显示倍率。
enum LandscapeUiScale {
  auto(null, 0.0),
  x10(1.0, 1.0),
  x15(1.5, 1.5),
  x20(2.0, 2.0);

  const LandscapeUiScale(this.factor, this.storageValue);

  /// 显式倍率；[auto] 为 null。
  final double? factor;

  /// 写入本地存储的数值（`0.0` 代表自动，兼容历史 `1.0 / 1.5 / 2.0`）。
  final double storageValue;
}

/// 解析持久化存储值；非法或 `<= 0` 回落到 [LandscapeUiScale.auto]。
LandscapeUiScale landscapeUiScaleFromStorage(double? raw) {
  if (raw == null || !raw.isFinite || raw <= 0.25) {
    return LandscapeUiScale.auto;
  }
  const explicit = <LandscapeUiScale>[
    LandscapeUiScale.x10,
    LandscapeUiScale.x15,
    LandscapeUiScale.x20,
  ];
  var best = explicit.first;
  var bestDiff = (raw - best.factor!).abs();
  for (final option in explicit.skip(1)) {
    final diff = (raw - option.factor!).abs();
    if (diff < bestDiff) {
      best = option;
      bestDiff = diff;
    }
  }
  return best;
}

/// 缩放后仍保持可操作的最小逻辑短边高度（dp）。
const double kMinScaledLogicalShortSide = 300.0;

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

/// 判断是否为低密度 Android 车载/大屏面板（DPR ≤ 1.6 且物理短边 ≥ 640px）。
///
/// 严格收紧到 `devicePixelRatio <= 1.6`，与 [compactHighResolutionScale] 和
/// `MainActivity` 口径完全一致，绝不会误伤 DPR 2.0 的 720p 手机或平板。
bool isLowDensityAndroidPanel({
  required TargetPlatform platform,
  required Size logicalSize,
  required double devicePixelRatio,
}) {
  if (platform != TargetPlatform.android || devicePixelRatio <= 0) {
    return false;
  }
  final physicalShortest = logicalSize.shortestSide * devicePixelRatio;
  return devicePixelRatio <= 1.6 && physicalShortest >= 640;
}

/// 给定原始窗口尺寸，计算某档 [LandscapeUiScale] 生效后的逻辑短边高度。
double effectiveLandscapeShortSide({
  required TargetPlatform platform,
  required Size rawLogicalSize,
  required double rawDevicePixelRatio,
  required LandscapeUiScale option,
}) {
  if (rawLogicalSize.shortestSide <= 0 || rawDevicePixelRatio <= 0) return 0;
  final factor = option.factor;
  if (factor == null) {
    final autoScale = compactHighResolutionScale(
      platform: platform,
      logicalSize: rawLogicalSize,
      devicePixelRatio: rawDevicePixelRatio,
    );
    return rawLogicalSize.shortestSide / autoScale;
  }
  if (isLowDensityAndroidPanel(
    platform: platform,
    logicalSize: rawLogicalSize,
    devicePixelRatio: rawDevicePixelRatio,
  )) {
    final physicalShortest = rawLogicalSize.shortestSide * rawDevicePixelRatio;
    return physicalShortest / factor;
  }
  return rawLogicalSize.shortestSide / factor;
}

/// 当前物理屏幕是否真正支持 [option] 档位（切换后短边 ≥ 300dp 且不会被悄悄钳位）。
bool isLandscapeScaleSupported({
  required TargetPlatform platform,
  required Size rawLogicalSize,
  required double rawDevicePixelRatio,
  required LandscapeUiScale option,
}) {
  if (option == LandscapeUiScale.auto || option == LandscapeUiScale.x10) {
    return true;
  }
  final shortSide = effectiveLandscapeShortSide(
    platform: platform,
    rawLogicalSize: rawLogicalSize,
    rawDevicePixelRatio: rawDevicePixelRatio,
    option: option,
  );
  return shortSide >= kMinScaledLogicalShortSide - 0.5;
}

/// 计算整套应用根视口的有效缩放比：
///
/// - 竖屏或用户保持 [LandscapeUiScale.auto] 时，100% 沿用 [compactHighResolutionScale]，
///   不改变普通 720p 手机、平板与桌面的原有逻辑尺寸；
/// - 仅在横屏且用户显式选择 `1.0×` / `1.5×` / `2.0×` 时生效：
///   - 低密度 Android 车机/大屏（DPR ≤ 1.6，含 `MainActivity` 预缩放后的 1.3846）：
///     按真实物理像素映射到 1.0× / 1.5× / 2.0×（如威朗 Pro 1920×720 → 1920×720 /
///     1280×480 / 960×360dp）；
///   - 其它设备（桌面、iOS、高密手机/平板）在逻辑尺寸上直接缩放，并守住 300dp 短边底线。
double resolveAppFrameScale({
  required TargetPlatform platform,
  required Size logicalSize,
  required double devicePixelRatio,
  required bool isLandscape,
  required LandscapeUiScale landscapeScale,
}) {
  if (!isLandscape || landscapeScale == LandscapeUiScale.auto) {
    return compactHighResolutionScale(
      platform: platform,
      logicalSize: logicalSize,
      devicePixelRatio: devicePixelRatio,
    );
  }
  if (devicePixelRatio <= 0 || logicalSize.shortestSide <= 0) return 1.0;
  final target = landscapeScale.factor!;

  if (isLowDensityAndroidPanel(
    platform: platform,
    logicalSize: logicalSize,
    devicePixelRatio: devicePixelRatio,
  )) {
    final relative = target / devicePixelRatio;
    final maxSafe = math.max(
      0.45,
      logicalSize.shortestSide / kMinScaledLogicalShortSide,
    );
    return relative.clamp(0.45, maxSafe);
  }

  if (target <= 1.0) return 1.0;
  final maxSafeScale = math.max(
    1.0,
    logicalSize.shortestSide / kMinScaledLogicalShortSide,
  );
  return math.min(target, maxSafeScale);
}

/// 向下游暴露未缩放前的真实窗口尺寸与 DPR，供设置页准确判断哪些倍率档位可用
/// （即使当前已处于 2.0× 缩放态也不会误判）。
class AppFrameRawViewportScope extends InheritedWidget {
  const AppFrameRawViewportScope({
    super.key,
    required this.rawLogicalSize,
    required this.rawDevicePixelRatio,
    required super.child,
  });

  final Size rawLogicalSize;
  final double rawDevicePixelRatio;

  static AppFrameRawViewportScope? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppFrameRawViewportScope>();
  }

  @override
  bool updateShouldNotify(AppFrameRawViewportScope oldWidget) =>
      rawLogicalSize != oldWidget.rawLogicalSize ||
      rawDevicePixelRatio != oldWidget.rawDevicePixelRatio;
}

/// Lays the app out in scaled logical pixels and fits it cleanly to the window.
///
/// Pure `core` widget: receives [forceLandscape] and [landscapeScale] from the
/// app composition root without importing any feature modules.
class CompactHighResolutionFrame extends StatelessWidget {
  const CompactHighResolutionFrame({
    super.key,
    required this.child,
    this.forceLandscape = false,
    this.landscapeScale = LandscapeUiScale.auto,
  });

  final Widget child;
  final bool forceLandscape;
  final LandscapeUiScale landscapeScale;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isLandscape = shouldUseSideNavigation(
      size: media.size,
      orientation: media.orientation,
      platform: defaultTargetPlatform,
      isWeb: kIsWeb,
      forceLandscape: forceLandscape,
    );
    final scale = resolveAppFrameScale(
      platform: defaultTargetPlatform,
      logicalSize: media.size,
      devicePixelRatio: media.devicePixelRatio,
      isLandscape: isLandscape,
      landscapeScale: landscapeScale,
    );
    final wrappedChild = AppFrameRawViewportScope(
      rawLogicalSize: media.size,
      rawDevicePixelRatio: media.devicePixelRatio,
      child: child,
    );
    if ((scale - 1.0).abs() < 0.005) return wrappedChild;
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
          child: wrappedChild,
        ),
      ),
    );
  }
}
