import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Stable decorative colors from arbitrary platform IDs.
Color platformBrandHue(String platform) => HSLColor.fromAHSL(
  1,
  platform.trim().toLowerCase().codeUnits
      .fold<int>(0, (hash, unit) => (hash * 31 + unit) % 360)
      .toDouble(),
  0.62,
  0.54,
).toColor();

/// Keep white text readable regardless of the generated hue.
Color platformBrandFill(String platform) =>
    HSLColor.fromColor(platformBrandHue(platform)).withLightness(0.30).toColor();

Color platformBrandColor(BuildContext context, String platform) {
  final fill = platformBrandFill(platform);
  return AppColors.isDark(context) ? Color.lerp(fill, Colors.white, 0.40)! : fill;
}

double platformBrandFillContrast(String platform) =>
    1.05 / (platformBrandFill(platform).computeLuminance() + 0.05);
