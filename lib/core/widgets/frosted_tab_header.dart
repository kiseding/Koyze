import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'gradient_bar_backgrounds.dart';
import 'pressable.dart';
import 'root_tab_bar.dart';
import 'origo_chrome.dart';

/// 根页面的顶部 chrome。
///
/// 在根壳层里（存在 [RootTabScope]）它只有一行：图标 tab（[RootTabBar]）
/// 占住原来标题的位置，动作按钮留在右侧。选中的那一项展开后本身就是这一页
/// 的名字，不必再写一遍大标题。不在根壳层里（独立预览、推送页）退回原来的
/// 标题栏。
class FrostedTabHeader extends StatelessWidget {
  const FrostedTabHeader({
    super.key,
    required this.title,
    this.titleKey,
    this.leadingIcon,
    this.actions = const [],
    this.bottom,
    this.blur,
    this.vivid = true,
  });

  final String title;
  final Key? titleKey;
  final IconData? leadingIcon;
  final List<Widget> actions;
  final Widget? bottom;
  final double? blur;
  final bool vivid;

  /// 根壳层里的状态栏以下高度：一条导航行。
  static const double barHeight = koyzeToolbarHeight;

  static const double _topPadding = 6;
  static const double _bottomPadding = 8;
  static const double _navRowHeight = barHeight - _topPadding - _bottomPadding;

  static const double bottomPadding = 10;

  static double extent(BuildContext context, {double extra = 0}) {
    return MediaQuery.paddingOf(context).top + barHeight + extra;
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final tabs = RootTabScope.maybeOf(context);
    if (tabs != null) {
      return _buildTabHeader(context, top: top);
    }
    return _buildPlainHeader(context, top: top);
  }

  Widget _buildTabHeader(BuildContext context, {required double top}) {
    return Stack(
      children: [
        // 状态栏和导航行共用一块全宽背板；根 Tab 与子页 AppBar 使用相同的
        // GradientAppBarBackground 材质。图标、胶囊和操作按钮都画在背板上方。
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: top + barHeight,
          child: IgnorePointer(
            child: GradientAppBarBackground(
              background: koyzeAppBarBackground(context),
              blur: blur,
              vivid: vivid,
              shareBackdrop: false,
              keepGlassDuringRouteTransition: true,
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            top + _topPadding,
            12,
            _bottomPadding,
          ),
          child: SizedBox(
            height: _navRowHeight,
            child: KeyedSubtree(
              key: titleKey,
              child: Row(
                children: [
                  // tab 条从左起排。展开项会让整条变宽，窄屏上等比缩一下，
                  // 比让 Row 溢出好看。
                  const Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: RootTabBar(),
                      ),
                    ),
                  ),
                  if (actions.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    for (final action in actions)
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(child: action),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlainHeader(BuildContext context, {required double top}) {
    final accent = AppColors.accentOf(context);
    final isDark = AppColors.isDark(context);
    return GradientAppBarBackground(
      background: koyzeAppBarBackground(context),
      blur: blur,
      vivid: vivid,
      keepGlassDuringRouteTransition: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, top + _topPadding, 14, _bottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _navRowHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (leadingIcon != null) ...[
                    OrigoChromeSurface(
                      borderRadius: BorderRadius.circular(19),
                      padding: const EdgeInsets.all(10),
                      accent: accent,
                      emphasized: true,
                      child: Icon(leadingIcon, color: accent, size: 21),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      key: titleKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        height: 1.05,
                        letterSpacing: -0.4,
                        color: AppColors.onScaffold(context),
                        shadows: [
                          Shadow(
                            color: AppColors.scaffold(
                              context,
                            ).withValues(alpha: isDark ? 0.62 : 0.42),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (final action in actions) ...[
                    const SizedBox(width: 8),
                    action,
                  ],
                ],
              ),
            ),
            if (bottom != null) ...[const SizedBox(height: 6), bottom!],
          ],
        ),
      ),
    );
  }
}

class FrostedHeaderButton extends StatelessWidget {
  const FrostedHeaderButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.semanticLabel,
    this.dimmed = false,
    this.solid = false,
    this.iconSize = 20,
    this.padding = const EdgeInsets.all(8),
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? semanticLabel;

  /// Unselected side-rail tabs keep the button visible, with a quieter icon.
  final bool dimmed;

  /// Opaque fill for the side rail. Glass there blurs the wrong surface
  /// and does not follow light and dark themes.
  final bool solid;
  final double iconSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.secondaryText(context);
    final iconWidget = Icon(
      icon,
      color: dimmed ? color.withValues(alpha: 0.38) : color,
      size: iconSize,
    );
    if (solid) {
      return Pressable(
        semanticLabel: semanticLabel,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.isDark(context)
                ? const Color(0x14FFFFFF)
                : const Color(0x14000000),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(padding: padding, child: iconWidget),
        ),
      );
    }
    // 按钮已位于毛玻璃/液态玻璃顶栏之上，使用轻量半透明底 + 细高光边即可融入顶栏，
    // 避免在顶栏之上二次叠加 BackdropFilter / 液态玻璃着色器导致双倍 GPU 采样。
    final isDark = AppColors.isDark(context);
    return Pressable(
      semanticLabel: semanticLabel,
      onTap: onTap,
      borderRadius: BorderRadius.circular(19),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.white.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(19),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.14)
                : const Color(0xFF3C3C43).withValues(alpha: 0.10),
            width: 0.8,
          ),
        ),
        child: Padding(padding: padding, child: iconWidget),
      ),
    );
  }
}
