import 'package:flutter/material.dart';

import '../../../core/motion/motion_tokens.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/koyze_menu.dart';
import 'search_provider.dart';

/// 标题栏里的音源下拉。
///
/// 搜索页原来的做法是把所有来源铺成一条可横滑的胶囊，占掉标题栏下面
/// 整整一行。来源一多（四家内置 + 导入 + 本地/收藏/NAS）那一排永远滑不到
/// 头，用户看不出总共几个源。这里收成一颗贴着标题栏的胶囊：当前源常驻
/// 可见，点开是完整的玻璃菜单，顺带把搜索框的位置让出来。
class SearchSourceSelectButton extends StatefulWidget {
  const SearchSourceSelectButton({
    super.key,
    required this.sources,
    required this.selectedId,
    required this.onSelected,
    this.height = 40,
  });

  final List<SearchSourceItem> sources;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final double height;

  @override
  State<SearchSourceSelectButton> createState() =>
      _SearchSourceSelectButtonState();
}

class _SearchSourceSelectButtonState extends State<SearchSourceSelectButton> {
  bool _open = false;

  String get _label {
    for (final source in widget.sources) {
      if (source.id == widget.selectedId) return source.name;
    }
    return widget.sources.isEmpty ? '' : widget.sources.first.name;
  }

  Future<void> _show() async {
    if (_open || widget.sources.isEmpty) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    setState(() => _open = true);
    try {
      final picked = await showKoyzeMenu<String>(
        context: context,
        anchor: anchor,
        initialValue: widget.selectedId,
        constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
        anchorRadius: widget.height / 2,
        items: [
          for (final source in widget.sources)
            PopupMenuItem<String>(value: source.id, child: Text(source.name)),
        ],
      );
      if (!mounted) return;
      setState(() => _open = false);
      if (picked != null && picked != widget.selectedId) {
        widget.onSelected(picked);
      }
    } finally {
      if (mounted && _open) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final primary = AppColors.onScaffold(context);
    final accent = AppColors.accentOf(context);
    final radius = BorderRadius.circular(widget.height / 2);
    return SizedBox(
      height: widget.height,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _show,
          borderRadius: radius,
          child: Container(
            padding: const EdgeInsets.only(left: 13, right: 9),
            decoration: BoxDecoration(
              // 与输入行同一族的半透明填充，不额外叠模糊：标题栏本身
              // 已经是玻璃面，第二层模糊只会把层次糊平。
              color: primary.withValues(alpha: isDark ? 0.07 : 0.05),
              borderRadius: radius,
              border: Border.all(
                color: AppColors.cardBorder(context).withValues(alpha: 0.7),
                width: 0.9,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primary,
                      fontSize: 14,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: motionDuration(context, MotionDuration.micro),
                  curve: MotionCurve.easeOutQuart,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: AppColors.secondaryText(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 输入行右侧的提交键。
///
/// 提交从输入框里搬到了外面：搜索页要同时放下输入、音源和结果分类，
/// 输入框内部再塞一颗圆键会让一整行挤成三个焦点。空输入时不清空按钮，
/// 而是换成「还没什么可搜」的弱化态——按钮忽隐忽现比灰着更让人困惑。
class SearchGoButton extends StatelessWidget {
  const SearchGoButton({
    super.key,
    required this.enabled,
    required this.onTap,
    required this.tooltip,
    this.size = 48,
  });

  final bool enabled;
  final VoidCallback onTap;
  final String tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final primary = AppColors.onScaffold(context);
    // 不直接用 onPrimary：浅色主题里强调色偏亮，白字对比度不够。
    final ink = ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : const Color(0xFF08130C);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled ? accent : primary.withValues(alpha: 0.06),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: Icon(
                Icons.search_rounded,
                size: 21,
                color: enabled
                    ? ink
                    : AppColors.mutedText(context).withValues(alpha: 0.8),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 结果分类标签的一格。
class SearchTabSpec {
  const SearchTabSpec({required this.label, this.count});

  final String label;

  /// 该分类下的条数。未知（例如歌单还没请求过）时不显示角标。
  final int? count;
}

/// 「歌曲 / 艺术家 / 专辑 / 歌单」分段控件。
///
/// 四格等分，选中格用强调色淡底 + 强调色文字；角标只在有数字时出现，
/// 避免出现「歌单 ?」这种让人点进去试一下才知道的写法。
class SearchResultTabs extends StatelessWidget {
  const SearchResultTabs({
    super.key,
    required this.tabs,
    required this.index,
    required this.onSelected,
    this.height = 32,
  });

  final List<SearchTabSpec> tabs;
  final int index;
  final ValueChanged<int> onSelected;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (tabs.isEmpty) return const SizedBox.shrink();
    final isDark = AppColors.isDark(context);
    final primary = AppColors.onScaffold(context);
    final accent = AppColors.accentOf(context);
    final radius = BorderRadius.circular(11);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: primary.withValues(alpha: isDark ? 0.05 : 0.035),
        borderRadius: radius,
        border: Border.all(
          color: AppColors.cardBorder(context).withValues(alpha: 0.45),
          width: 0.7,
        ),
      ),
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelected(i),
                child: AnimatedContainer(
                  duration: motionDuration(context, MotionDuration.micro),
                  curve: MotionCurve.easeOutQuart,
                  decoration: BoxDecoration(
                    color: i == index
                        ? accent.withValues(alpha: isDark ? 0.20 : 0.13)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8.5),
                    border: Border.all(
                      color: i == index
                          ? accent.withValues(alpha: 0.34)
                          : Colors.transparent,
                      width: 0.7,
                    ),
                  ),
                  child: Center(
                    child: Row(
                      // 标签宽度由四等分决定，长标签（英文、放大字号）必须
                      // 能自己收窄，否则这一行会顶出格子外。
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            tabs[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: i == index
                                  ? accent
                                  : AppColors.secondaryText(context),
                              fontSize: 12.5,
                              height: 1.0,
                              fontWeight: i == index
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ),
                        if (tabs[i].count != null) ...[
                          const SizedBox(width: 4),
                          Text(
                            '${tabs[i].count}',
                            maxLines: 1,
                            style: TextStyle(
                              color:
                                  (i == index
                                          ? accent
                                          : AppColors.mutedText(context))
                                      .withValues(alpha: 0.72),
                              fontSize: 11.5,
                              height: 1.0,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
