import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 横屏/宽屏通用的左右双栏布局基座。
///
/// 左侧为固定比例的粘性信息/操作栏（自带安全滚动，矮屏与大字体均不溢出），
/// 右侧为独立滚动的主内容区（歌曲列表、任务列表、排行榜或详情区）。
/// 当可用宽度小于 [breakpoint] 时，自动回落到 [compact] 竖排布局。
class LandscapeSplitPane extends StatelessWidget {
  const LandscapeSplitPane({
    super.key,
    required this.leading,
    required this.trailing,
    required this.compact,
    this.breakpoint = 620,
    this.leadingFraction = 0.34,
    this.minLeadingWidth = 224,
    this.maxLeadingWidth = 304,
    this.gap = 18,
    this.leadingPadding = EdgeInsets.zero,
    this.scrollableLeading = true,
    this.showDivider = false,
  });

  final Widget leading;
  final Widget trailing;
  final Widget compact;

  /// 启用双栏布局的最小可用宽度。
  final double breakpoint;

  /// 左侧栏占可用宽度的比例，受 [minLeadingWidth] 与 [maxLeadingWidth] 约束。
  final double leadingFraction;
  final double minLeadingWidth;
  final double maxLeadingWidth;
  final double gap;
  final EdgeInsetsGeometry leadingPadding;

  /// 是否自动为左侧栏包一层 [SingleChildScrollView]，确保 360–390pt 矮横屏
  /// 与放大字体下绝不发生 RenderFlex 溢出。
  final bool scrollableLeading;

  /// 是否在左右栏之间绘制 0.6px 细分隔线。
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        if (available < breakpoint) {
          return compact;
        }
        final leadingWidth = (available * leadingFraction)
            .clamp(minLeadingWidth, maxLeadingWidth)
            .toDouble();
        final leftChild = scrollableLeading
            ? SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                padding: leadingPadding,
                child: leading,
              )
            : Padding(padding: leadingPadding, child: leading);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: leadingWidth, child: leftChild),
            if (showDivider) ...[
              SizedBox(width: gap / 2),
              VerticalDivider(
                width: 1,
                thickness: 0.6,
                color: AppColors.hairline(context),
              ),
              SizedBox(width: gap / 2),
            ] else
              SizedBox(width: gap),
            Expanded(child: trailing),
          ],
        );
      },
    );
  }
}
