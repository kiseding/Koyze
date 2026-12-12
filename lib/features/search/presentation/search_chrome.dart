import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/motion/motion_tokens.dart';
import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/platform_colors.dart';
import '../../../core/widgets/koyze_menu.dart';
import '../../../core/widgets/platform_icon.dart';
import 'search_provider.dart';

/// 标题栏里的音源下拉。
///
/// 搜索页原来的做法是把所有来源铺成一条可横滑的胶囊，占掉标题栏下面
/// 整整一行。来源一多（导入平台 + 本地/收藏/NAS）那一排永远滑不到头，
/// 用户看不出总共几个源。这里收成一颗贴着标题栏的紧凑胶囊：当前源带图标
/// 常驻可见，点开是紧致贴合内容宽度的玻璃菜单。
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

  SearchSourceItem? get _selectedSource {
    for (final source in widget.sources) {
      if (source.id == widget.selectedId) return source;
    }
    return widget.sources.isEmpty ? null : widget.sources.first;
  }

  Future<void> _show() async {
    if (_open || widget.sources.isEmpty) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final menuWidth = _measureMenuWidth(context, anchor.width);
    setState(() => _open = true);
    try {
      final picked = await showKoyzeMenu<String>(
        context: context,
        anchor: anchor,
        initialValue: widget.selectedId,
        constraints: BoxConstraints(minWidth: menuWidth, maxWidth: menuWidth),
        anchorRadius: widget.height / 2,
        items: [
          for (final source in widget.sources)
            PopupMenuItem<String>(
              value: source.id,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SearchSourceIcon(source: source, size: 18),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(
                      source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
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

  /// 按当前来源列表最长标题实测所需宽度（含 18dp 图标、9dp 间距、左右内边距和
  /// 选中勾），避免下拉菜单在短平台名下右侧大片留空。
  double _measureMenuWidth(BuildContext context, double anchorWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    const style = TextStyle(fontSize: 14, fontWeight: FontWeight.w700);
    var widest = 0.0;
    for (final source in widget.sources) {
      final painter = TextPainter(
        text: TextSpan(text: source.name, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
    }
    // 16 浮层内边距 + 24 行内边距 + 27 图标与间距 + 27 选中勾 + 4 余量 = 98
    final fitted = widest.ceilToDouble() + 98;
    final lower = math.min(math.max(128.0, anchorWidth), 188.0);
    return fitted.clamp(lower, 188.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final primary = AppColors.onScaffold(context);
    final radius = BorderRadius.circular(widget.height / 2);
    final selected = _selectedSource;
    return SizedBox(
      height: widget.height,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _show,
          borderRadius: radius,
          child: Container(
            padding: const EdgeInsets.only(left: 11, right: 8),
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
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected != null) ...[
                  _SearchSourceIcon(source: selected, size: 17),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    selected?.name ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primary,
                      fontSize: 13.5,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: motionDuration(context, MotionDuration.micro),
                  curve: MotionCurve.easeOutQuart,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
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

/// 搜索来源图标：外部导入平台优先使用平台 JSON 声明的 `iconUrl`；
/// 内置源（全网 / 本地 / 收藏 / NAS）及未配置图标的外部平台使用语义图标。
class _SearchSourceIcon extends StatelessWidget {
  const _SearchSourceIcon({required this.source, required this.size});

  final SearchSourceItem source;
  final double size;

  @override
  Widget build(BuildContext context) {
    final effectiveUrl = source.iconUrl.isNotEmpty
        ? source.iconUrl
        : (ImportedPlatformRegistry.get(source.id)?.api.iconUrl ?? '');
    final fallback = _fallbackIcon(context);
    if (effectiveUrl.isNotEmpty) {
      return PlatformIcon(url: effectiveUrl, size: size, fallback: fallback);
    }
    return fallback;
  }

  Widget _fallbackIcon(BuildContext context) {
    final (IconData icon, Color color) = switch (source.id) {
      'all' => (Icons.public_rounded, AppColors.accentOf(context)),
      'local' => (Icons.folder_rounded, const Color(0xFFAF6BFF)),
      'favorites' => (Icons.favorite_rounded, const Color(0xFFFF453A)),
      'subsonic' => (Icons.cloud_queue_rounded, const Color(0xFF06B6D4)),
      _ => (Icons.music_note_rounded, platformBrandColor(context, source.id)),
    };
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: Icon(icon, size: size * 0.94, color: color),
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
    final ink = AppColors.onAccentOf(context);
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
