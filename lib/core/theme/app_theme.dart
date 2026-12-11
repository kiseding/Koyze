import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/gradient_bar_backgrounds.dart';
import 'app_colors.dart';
import 'app_themes.dart';
import 'app_tokens.dart';

/// 中英文混排跨平台字体回退链，避免 Windows/Linux/鸿蒙上字重与基线跳动。
const List<String> kKoyzeFontFallback = <String>[
  'PingFang SC',
  'HarmonyOS Sans SC',
  'Noto Sans CJK SC',
  'Microsoft YaHei UI',
];

/// 主题构建，照搬 origo-x：一个种子色 + Material 3 默认组件外观。
abstract final class AppTheme {
  static ThemeData darkTheme({
    Color seedColor = AppThemes.defaultAccentColor,
  }) => _build(seedColor, Brightness.dark);

  static ThemeData lightTheme({
    Color seedColor = AppThemes.defaultAccentColor,
  }) => _build(seedColor, Brightness.light);

  static TextStyle _mergeFallback(TextStyle? base, TextStyle overlay) {
    return (base ?? const TextStyle())
        .merge(overlay)
        .copyWith(fontFamilyFallback: kKoyzeFontFallback);
  }

  static ThemeData _build(Color seedColor, Brightness brightness) {
    final scheme = brightness == Brightness.dark
        ? AppThemes.darkScheme(seedColor)
        : AppThemes.lightScheme(seedColor);
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    );
    final isDark = brightness == Brightness.dark;
    final radius = BorderRadius.circular(12);
    final hairlineColor = isDark
        ? Colors.white.withValues(alpha: 0.09)
        : const Color(0xFF191C20).withValues(alpha: 0.08);

    // 通过 merge 保留平台默认字体度量，同时为全量字阶挂上 CJK 回退链。
    final fallbackTheme = base.textTheme.apply(
      fontFamilyFallback: kKoyzeFontFallback,
    );

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      dividerColor: hairlineColor,
      textTheme: fallbackTheme.copyWith(
        headlineSmall: _mergeFallback(
          fallbackTheme.headlineSmall,
          AppText.pageTitle(scheme.onSurface),
        ),
        titleMedium: _mergeFallback(
          fallbackTheme.titleMedium,
          AppText.cardTitle(scheme.onSurface),
        ),
        titleSmall: _mergeFallback(
          fallbackTheme.titleSmall,
          AppText.sectionTitle(scheme.onSurfaceVariant),
        ),
        bodyMedium: _mergeFallback(
          fallbackTheme.bodyMedium,
          AppText.body(scheme.onSurface),
        ),
        bodySmall: _mergeFallback(
          fallbackTheme.bodySmall,
          AppText.caption(scheme.onSurfaceVariant),
        ),
        labelMedium: _mergeFallback(
          fallbackTheme.labelMedium,
          AppText.micro(scheme.onSurfaceVariant),
        ),
      ),
      appBarTheme: const AppBarTheme(toolbarHeight: koyzeToolbarHeight).copyWith(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      cardTheme: CardThemeData(
        color: isDark ? const Color(0xFF181B21) : AppColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpace.cardRadius),
          side: BorderSide(color: hairlineColor, width: 0.8),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: hairlineColor, width: 0.8),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(color: scheme.onSurface),
        position: PopupMenuPosition.under,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        menuPadding: const EdgeInsets.symmetric(vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        // 聚焦只用中性色描边：主题级强调色描边会在搜索面板、重命名、
        // 自定义音源这些浮层输入框上同时亮成一圈，很刺眼。
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outline, width: 1.2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: scheme.primary,
        dividerColor: Colors.transparent,
        dividerHeight: 0,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
    );
  }
}
