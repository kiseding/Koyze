import 'package:flutter/material.dart';

import '../../../core/motion/motion_tokens.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';

/// 搜索页和设置搜索共用的胶囊输入行。
///
/// 左侧是放大镜，清除与提交按钮随输入出现在右侧。聚焦时用更亮的中性边、
/// 微微加深的投影和变成强调色的放大镜表示。搜索页把提交键画在行外
/// （`inlineSubmit: false`），设置搜索仍在行内。
class SearchFieldBar extends StatefulWidget {
  const SearchFieldBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.hintText,
    required this.onSubmit,
    required this.onClear,
    this.onChanged,
    this.onCancel,
    this.cancelLabel,
    this.clearTooltip,
    this.submitTooltip,
    this.autofocus = false,
    this.inlineSubmit = true,
    this.height = defaultHeight,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hintText;
  final ValueChanged<String> onSubmit;
  final VoidCallback onClear;
  final ValueChanged<String>? onChanged;

  /// 输入行右侧的可选玻璃胶囊，例如设置搜索的「取消」。
  final VoidCallback? onCancel;
  final String? cancelLabel;
  final String? clearTooltip;
  final String? submitTooltip;
  final bool autofocus;

  /// 输入行内部是否画圆形提交键。
  final bool inlineSubmit;

  /// 行高。搜索页把提交键挪到了行外，横向空间更紧，横屏时会压到 42。
  final double height;

  static const double defaultHeight = 48;

  @override
  State<SearchFieldBar> createState() => _SearchFieldBarState();
}

class _SearchFieldBarState extends State<SearchFieldBar> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant SearchFieldBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChanged);
      widget.focusNode.addListener(_onFocusChanged);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    if (widget.focusNode.hasFocus == _focused) return;
    setState(() => _focused = widget.focusNode.hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final muted = AppColors.mutedText(context);
    final primary = AppColors.onScaffold(context);
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    final radius = BorderRadius.circular(widget.height / 2);
    // 输入行的底子直接画在这层玻璃上，不再套第二个 BackdropFilter：
    // 两层模糊叠在一起会把面板的层次糊平，聚焦时还会出现"环套环"。
    final fill = isDark
        ? Colors.white.withValues(alpha: _focused ? 0.105 : 0.07)
        : const Color(0xFF3C3C43).withValues(alpha: _focused ? 0.075 : 0.05);
    final edge = isDark
        ? Colors.white.withValues(alpha: _focused ? 0.24 : 0.14)
        : const Color(0xFF3C3C43).withValues(alpha: _focused ? 0.20 : 0.13);

    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: widget.height,
            child: AnimatedContainer(
              duration: motionDuration(context, MotionDuration.micro),
              curve: MotionCurve.easeOutQuart,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: radius,
                border: Border.all(color: edge, width: 0.9),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: isDark
                          ? (_focused ? 0.22 : 0.14)
                          : (_focused ? 0.07 : 0.04),
                    ),
                    blurRadius: _focused ? 14 : 9,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const SizedBox(width: 15),
                  Icon(
                    Icons.search_rounded,
                    size: 17,
                    color: _focused ? accentText : muted,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: widget.focusNode,
                      autofocus: widget.autofocus,
                      textInputAction: TextInputAction.search,
                      onChanged: widget.onChanged,
                      onSubmitted: widget.onSubmit,
                      cursorColor: accent,
                      cursorWidth: 1.6,
                      cursorRadius: const Radius.circular(2),
                      style: TextStyle(
                        color: primary,
                        fontSize: 15,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.1,
                      ),
                      decoration: InputDecoration(
                        hintText: widget.hintText,
                        hintStyle: TextStyle(
                          color: muted.withValues(alpha: 0.86),
                          fontSize: 15,
                          height: 1.2,
                          fontWeight: FontWeight.w400,
                        ),
                        // 主题里的 focusedBorder 会盖掉 border，所以每个状态
                        // 都要显式清空——否则聚焦时会在胶囊内部再描一圈
                        // 主题色的圆角框，看着像套了个塑料壳。
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        isDense: true,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                  // 清除 / 提交都用直径小于行高的圆形按钮：靠右对齐时
                  // 视觉重心才落在输入行中线上。
                  // 直接监听 controller：父级是否 setState 都不会漏掉
                  // 「有 / 无文字」，也不必为两个小按钮重建整个页面。
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: widget.controller,
                    builder: (context, value, _) => AnimatedSize(
                      duration: motionDuration(context, MotionDuration.micro),
                      curve: MotionCurve.easeOutQuart,
                      alignment: Alignment.centerRight,
                      child: value.text.isEmpty
                          ? const SizedBox.shrink()
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _CircleAction(
                                  tooltip: widget.clearTooltip ?? '',
                                  size: 20,
                                  hitSize: 36,
                                  background: primary.withValues(alpha: 0.10),
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 13,
                                    color: primary.withValues(alpha: 0.72),
                                  ),
                                  onTap: widget.onClear,
                                ),
                                if (widget.inlineSubmit) ...[
                                  const SizedBox(width: 4),
                                  _CircleAction(
                                    tooltip: widget.submitTooltip ?? '',
                                    size: 28,
                                    hitSize: 36,
                                    background: accent,
                                    icon: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 16,
                                      color: AppColors.onAccentOf(context),
                                    ),
                                    onTap: () =>
                                        widget.onSubmit(widget.controller.text),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
        ),
        if (widget.onCancel != null) ...[
          const SizedBox(width: 8),
          SearchCancelButton(
            label: widget.cancelLabel ?? '取消',
            onTap: widget.onCancel!,
          ),
        ],
      ],
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.tooltip,
    required this.size,
    this.hitSize,
    required this.background,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final double size;
  final double? hitSize;
  final Color background;
  final Widget icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final targetExtent = hitSize ?? size;
    final button = Material(
      type: MaterialType.transparency,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: targetExtent,
          height: targetExtent,
          child: Center(
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: background,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: icon,
            ),
          ),
        ),
      ),
    );
    if (tooltip.isEmpty) return button;
    return Tooltip(message: tooltip, child: button);
  }
}

/// 独立的「取消」玻璃胶囊。
///
/// 竖屏时挂在输入行右侧；横屏可用高度紧张，输入行和平台胶囊要挤在一行，
/// 它会被搬到最右端，所以做成公开组件而不是输入行的私有部分。
class SearchCancelButton extends StatelessWidget {
  const SearchCancelButton({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: SearchFieldBar.defaultHeight,
      child: GlassSurface(
        style: AppGlassStyle.chrome,
        borderRadius: BorderRadius.circular(SearchFieldBar.defaultHeight / 2),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(SearchFieldBar.defaultHeight / 2),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    color: AppColors.secondaryText(context),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
