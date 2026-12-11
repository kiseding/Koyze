import 'package:flutter/material.dart';

/// 主题色板。
///
/// 结构性颜色（页面底、卡片、描边、文字）是固定的中性灰阶，不随主题色变化：
/// 换一支强调色时页面不应该整体发蓝或发绿，只有关键元素跟着变。
/// 强调色本身请用 [accentOf]（读 `colorScheme.primary`），不要再新增静态常量。
abstract final class AppColors {
  // ---------------- 深色 =================
  /// ColorScheme.surface
  static const Color bg = Color(0xFF111318);

  /// ColorScheme.surfaceContainer（卡片 / 对话框底色）
  static const Color surfaceDark = Color(0xFF1D2024);

  /// ColorScheme.surfaceContainerHigh
  static const Color surfaceVariant = Color(0xFF282A2F);

  /// 8% 白色填充，压在深色底上的轻量面
  static const Color surface = Color(0x14FFFFFF);

  /// 12% 白色填充
  static const Color surface2 = Color(0x1FFFFFFF);

  /// outlineVariant：M3 的卡片描边 / 分隔线
  static const Color border = Color(0xFF43474E);

  /// ColorScheme.onSurface
  static const Color textPrimary = Color(0xFFE1E2E9);

  /// ColorScheme.onSurfaceVariant
  static const Color textSecondary = Color(0xFFC3C6CF);

  /// outline：第三层信息
  static const Color textMuted = Color(0xFF8D9199);

  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);

  // 语义色不参与种子生成：红/绿/橙在深浅两个主题里都要一眼认出。
  static const Color success = Color(0xFF34C759);
  static const Color warning = Color(0xFFFF9F0A);
  static const Color error = Color(0xFFFF453A); // iOS system red
  static const Color info = Color(0xFF0A84FF);

  // ---------------- 浅色 =================
  /// ColorScheme.surface（浅色画布底：微冷灰，衬出白色卡片层级）
  static const Color lightBg = Color(0xFFF3F4F9);
  static const Color lightSurface = Color(0xFFFFFFFF); // surfaceContainerLowest
  static const Color lightSurface2 = Color(0xFFECEEF5); // surfaceContainerLow
  static const Color lightSurfaceVariant = Color(0xFFE4E6EE);
  static const Color lightBorder = Color(0xFFC3C6CF); // outlineVariant

  /// ColorScheme.onSurface（浅色）
  static const Color lightText = Color(0xFF191C20);
  static const Color lightTextSecondary = Color(0xFF43474E);
  static const Color lightTextMuted = Color(0xFF74777F); // outline

  static const Color lightMiniBar = Color(0xF2FFFFFF);

  static bool isDark(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark;

  static Color scaffold(BuildContext c) => isDark(c) ? bg : lightBg;
  static Color onScaffold(BuildContext c) =>
      isDark(c) ? textPrimary : lightText;
  static Color secondaryText(BuildContext c) =>
      isDark(c) ? textSecondary : lightTextSecondary;
  static Color mutedText(BuildContext c) =>
      isDark(c) ? textMuted : lightTextMuted;
  static Color card(BuildContext c) => isDark(c) ? surfaceDark : lightSurface;
  /// 静置实色卡片在页面画布上的基础抬升底色（即使玻璃不透明度设为 0%，
  /// 卡片依然保有清晰的纸面层级，不与页面底色融成线框）。
  static Color cardSurface(BuildContext c) =>
      isDark(c) ? const Color(0xFF181B21) : lightSurface;
  static Color cardAlt(BuildContext c) =>
      isDark(c) ? surfaceVariant : lightSurfaceVariant;
  static Color cardBorder(BuildContext c) => isDark(c) ? border : lightBorder;

  /// 柔和分割线 / 卡片细边：深色用低透明度白线、浅色用低透明度黑线，
  /// 替代高对比实色灰线带来的硬线框感。
  static Color hairline(BuildContext c) => isDark(c)
      ? Colors.white.withValues(alpha: 0.09)
      : const Color(0xFF191C20).withValues(alpha: 0.08);

  static Color fill(BuildContext c) =>
      isDark(c) ? surface : const Color(0x14787880);
  static Color fill2(BuildContext c) =>
      isDark(c) ? surface2 : const Color(0x29787880);
  static Color accentOf(BuildContext c) => Theme.of(c).colorScheme.primary;
  static Color onAccentOf(BuildContext c) => Theme.of(c).colorScheme.onPrimary;

  /// 强调色用于文字/小图标时的可读性兜底：浅色模式下将过亮的品牌色（如
  /// `#1DB954`）适度压深至 ≥4.5:1 对比度；深色模式保持原色。
  static Color accentTextOf(BuildContext c) {
    final accent = accentOf(c);
    if (isDark(c)) return accent;
    if (accent.computeLuminance() <= 0.24) return accent;
    final hsl = HSLColor.fromColor(accent);
    return hsl.withLightness((hsl.lightness * 0.72).clamp(0.24, 0.36)).toColor();
  }
  static Color miniBar(BuildContext c) =>
      isDark(c) ? const Color(0xF21D2024) : lightMiniBar;
  static Color dialogBg(BuildContext c) =>
      isDark(c) ? surfaceDark : lightSurface;
}
