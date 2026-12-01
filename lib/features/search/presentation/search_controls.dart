import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/motion/motion_tokens.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import 'search_provider.dart';

/// 搜索页和设置搜索共用的胶囊输入行。
///
/// 左侧是放大镜，清除与提交按钮随输入出现在右侧。聚焦时用更亮的中性边、
/// 微微加深的投影和变成强调色的放大镜表示。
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

  static const double height = 48;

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
    final radius = BorderRadius.circular(SearchFieldBar.height / 2);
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
            height: SearchFieldBar.height,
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
                    color: _focused ? accent : muted,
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
                                  background: primary.withValues(alpha: 0.10),
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 13,
                                    color: primary.withValues(alpha: 0.72),
                                  ),
                                  onTap: widget.onClear,
                                ),
                                if (widget.inlineSubmit) ...[
                                  const SizedBox(width: 6),
                                  _CircleAction(
                                    tooltip: widget.submitTooltip ?? '',
                                    size: 28,
                                    background: accent,
                                    icon: Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 16,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onPrimary,
                                    ),
                                    onTap: () =>
                                        widget.onSubmit(widget.controller.text),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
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
    required this.background,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final double size;
  final Color background;
  final Widget icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: background,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(child: icon),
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
      height: SearchFieldBar.height,
      child: GlassSurface(
        style: AppGlassStyle.chrome,
        borderRadius: BorderRadius.circular(SearchFieldBar.height / 2),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(SearchFieldBar.height / 2),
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

/// 音源平台切换。下拉菜单把可选平台藏进一次点击里，横排胶囊让「还有
/// 哪些源」直接可见，也顺手解决了窄屏上平台名被截断的问题。
///
/// 来源不止四家内置平台：导入的平台紧跟在它们后面，本地 / 收藏 / NAS 在
/// 更后面。一排装不下，所以这里要保证三件事：
///
/// * 当前选中的胶囊一定在视野内（默认平台、上次选择都可能是排在末尾的
///   导入平台，开场就停在最左边等于让人以为没选中任何源）；
/// * 鼠标能拖动这一排。Flutter 桌面端默认不把鼠标算进 `dragDevices`，
///   不额外放开就只能靠触控板横滑；
/// * 只有一颗滚轮的鼠标，垂直滚动映射成横向滚动，否则这一排在桌面上
///   根本滑不动。
class SearchSourceChips extends StatefulWidget {
  const SearchSourceChips({
    super.key,
    required this.sources,
    required this.selectedId,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final List<SearchSourceItem> sources;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final EdgeInsetsGeometry padding;

  static const double height = 32;

  @override
  State<SearchSourceChips> createState() => _SearchSourceChipsState();
}

class _SearchSourceChipsState extends State<SearchSourceChips> {
  final ScrollController _scroll = ScrollController();
  final Map<String, GlobalKey> _chipKeys = {};
  bool _revealScheduled = false;

  /// 胶囊离视口边缘至少留这么多，贴着边看不出是「一整颗被滚进来了」。
  static const double _revealMargin = 14;

  @override
  void initState() {
    super.initState();
    // 首帧不算动效：这一排本来就该一出现就是对的横向位置。
    _scheduleReveal(animate: false);
  }

  @override
  void didUpdateWidget(covariant SearchSourceChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selectedChanged = oldWidget.selectedId != widget.selectedId;
    final sourcesChanged = oldWidget.sources.length != widget.sources.length;
    if (selectedChanged || sourcesChanged) {
      _pruneKeys();
      _scheduleReveal(animate: selectedChanged);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pruneKeys() {
    final ids = {for (final source in widget.sources) source.id};
    _chipKeys.removeWhere((id, _) => !ids.contains(id));
  }

  GlobalKey _keyFor(String id) => _chipKeys.putIfAbsent(id, GlobalKey.new);

  void _scheduleReveal({required bool animate}) {
    if (_revealScheduled) return;
    _revealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealScheduled = false;
      if (!mounted) return;
      _revealSelected(animate: animate);
    });
  }

  /// 把选中的胶囊滚进视野；已经完整可见时一动不动。
  void _revealSelected({required bool animate}) {
    if (!_scroll.hasClients) return;
    final viewport = context.findRenderObject();
    final chip = _chipKeys[widget.selectedId]?.currentContext
        ?.findRenderObject();
    if (viewport is! RenderBox || chip is! RenderBox || !chip.hasSize) return;
    if (!chip.attached || !viewport.attached) return;

    final origin = viewport.globalToLocal(chip.localToGlobal(Offset.zero));
    final left = origin.dx;
    final right = left + chip.size.width;
    final width = viewport.size.width;
    // 右端那 7% 是渐隐区，胶囊停在那里会被削掉一角，所以要退到渐隐之前。
    final double rightLimit = (width - width * 0.07 - 6)
        .clamp(_revealMargin + 1, width)
        .toDouble();
    var delta = 0.0;
    if (left < _revealMargin) {
      delta = left - _revealMargin;
    } else if (right > rightLimit) {
      delta = right - rightLimit;
    }
    if (delta == 0) return;

    final position = _scroll.position;
    final target = (_scroll.offset + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - _scroll.offset).abs() < 0.5) return;
    if (!animate) {
      _scroll.jumpTo(target);
      return;
    }
    _scroll.animateTo(
      target,
      duration: motionDuration(context, MotionDuration.normal),
      curve: MotionCurve.easeOutQuart,
    );
  }

  /// 垂直滚轮 -> 横向滚动。横向的滚轮（触控板左右滑）照常交给滚动视图。
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (event.scrollDelta.dx.abs() >= event.scrollDelta.dy.abs()) return;
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final target = (position.pixels + event.scrollDelta.dy).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < 0.5) return;
    _scroll.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: SearchSourceChips.height,
      child: Listener(
        onPointerSignal: _onPointerSignal,
        child: ScrollConfiguration(
          // 桌面端默认只有触摸能拖动滚动视图，鼠标拖不动这一排。
          behavior: ScrollConfiguration.of(context).copyWith(
            dragDevices: const {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            },
            scrollbars: false,
          ),
          // 右端渐隐：平台比一屏多时，被裁掉的半个胶囊比一条生硬的切口
          // 更能说明「这里还能滑」。
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Colors.white, Colors.white, Colors.transparent],
              stops: [0, 0.93, 1],
            ).createShader(rect),
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: widget.padding,
              physics: const BouncingScrollPhysics(),
              // 来源最多也就二三十个（四家内置 + 导入上限 20 + 本地三类），
              // 全部构建出来比 ListView 更省事：选中项即使排在很后面也一定
              // 有 RenderObject，滚动定位不用靠估算。
              child: Row(
                children: [
                  for (
                    var index = 0;
                    index < widget.sources.length;
                    index++
                  ) ...[
                    if (index > 0) const SizedBox(width: 8),
                    _SourceChip(
                      key: _keyFor(widget.sources[index].id),
                      label: widget.sources[index].name,
                      selected: widget.sources[index].id == widget.selectedId,
                      onTap: () => widget.onSelected(widget.sources[index].id),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final primary = AppColors.onScaffold(context);
    final border = AppColors.cardBorder(context);
    // AnimatedDefaultTextStyle 的样式是整体替换而非合并；自己拼一个裸
    // TextStyle 会把主题字体（以及中文回退）一起丢掉。
    final base = DefaultTextStyle.of(context).style;
    // 平台上直接叠磨砂会和面板自身的模糊打架（尤其浅色下会发灰），
    // 用同族色的半透明填充 + 细边线就能在玻璃上站住。
    final background = selected
        ? accent.withValues(alpha: AppColors.isDark(context) ? 0.18 : 0.10)
        : primary.withValues(alpha: AppColors.isDark(context) ? 0.035 : 0.025);
    final side = selected
        ? accent.withValues(alpha: 0.46)
        : border.withValues(alpha: 0.42);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: motionDuration(context, MotionDuration.normal),
        curve: MotionCurve.easeOutQuart,
        height: SearchSourceChips.height,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: side, width: selected ? 0.8 : 0.45),
        ),
        child: AnimatedDefaultTextStyle(
          duration: motionDuration(context, MotionDuration.normal),
          curve: MotionCurve.easeOutQuart,
          style: base.copyWith(
            color: selected ? accent : AppColors.secondaryText(context),
            fontSize: 12.5,
            height: 1.0,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            letterSpacing: -0.1,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}
