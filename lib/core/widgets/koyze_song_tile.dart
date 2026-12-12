import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/player/domain/music_item.dart';
import '../../features/player/presentation/player_provider.dart';
import '../motion/motion_tokens.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'artwork_image.dart';
import 'song_artwork.dart';

/// 安全读取当前歌曲是否正在播放。
///
/// 播放器的 `audioHandler` 是启动后才初始化的 `late` 全局量；在极早期或
/// 只验证列表排版的组件测试中直接读可能抛出 `LateInitializationError`，
/// 这里兜底返回 `false`，并仅订阅当前这一首歌的变化避免整表重建。
bool watchIsCurrentSong(WidgetRef ref, MusicItem song) {
  try {
    return ref.watch(
      currentMusicProvider.select(
        (current) => current?.identityKey == song.identityKey,
      ),
    );
  } catch (_) {
    return false;
  }
}

/// 统一把时长格式化成 `mm:ss`（空/零时长返回空串）。
String formatSongDuration(Duration duration) {
  if (duration <= Duration.zero) return '';
  final minutes = duration.inMinutes;
  final seconds = duration.inSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// 拼接歌曲副标题：`歌手` 或 `歌手 · 专辑`（自动过滤空段，不残留孤立分隔点）。
String formatSongSubtitle(MusicItem song, {bool includeAlbum = false}) {
  final singer = song.singer.trim();
  final album = includeAlbum ? song.album.trim() : '';
  if (singer.isEmpty) return album;
  if (album.isEmpty) return singer;
  return '$singer · $album';
}

/// 去除首行上方与末行下方多余行距，让歌名墨迹顶边与封面顶部严格平齐。
const TextHeightBehavior koyzeFlushTextHeightBehavior = TextHeightBehavior(
  applyHeightToFirstAscent: false,
  applyHeightToLastDescent: false,
);

/// 让歌曲名与歌手在封面高度内垂直居中的排版容器。
///
/// 容器最小高度对齐到 [coverExtent]，文字块在其中垂直居中，视觉重心与封面
/// 一致。系统放大字体时容器自然撑高，不会溢出。
class KoyzeCoverAlignedText extends StatelessWidget {
  const KoyzeCoverAlignedText({
    super.key,
    required this.title,
    this.subtitle,
    this.coverExtent = AppSong.coverExtent,
    this.gap = 6,
  });

  final Widget title;
  final Widget? subtitle;
  final double coverExtent;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: coverExtent),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          if (subtitle != null) ...[
            SizedBox(height: gap),
            subtitle!,
          ],
        ],
      ),
    );
  }
}

enum KoyzeSongTileStyle {
  /// 独立圆角玻璃卡片行（适用于歌单详情、榜单、推荐、NAS/Subsonic 等独立歌曲列表）。
  card,

  /// 嵌入已有分组卡片内部的透明行（适用于专辑详情、歌手专辑卡等分组容器）。
  embedded,
}

/// 全应用统一的歌曲列表行：
/// * 统一 44×44 圆角封面（含细描边与统一缺图占位）、标题/副标题字阶与等宽数字；
/// * 自动高亮当前播放曲目（柔色底 + 左侧强调色竖条 + 均衡器图标指示）；
/// * 点击播放时提供即时的按压缩放、行内强调色脉冲闪光、封面扩散光环与触感反馈；
/// * 底层保留 [ListTile] 语义与结构，并采用 `solidBehind: true` 避免多余模糊开销。
class KoyzeSongTile extends ConsumerStatefulWidget {
  const KoyzeSongTile({
    super.key,
    required this.song,
    this.onTap,
    this.onLongPress,
    this.playFeedbackOnTap = true,
    this.index,
    this.highlightTopThree = false,
    this.rankAccentColor,
    this.isPlaying,
    this.focused = false,
    this.selected = false,
    this.showArtwork = true,
    this.leadingOverride,
    this.titleWidget,
    this.subtitle,
    this.showAlbum = false,
    this.showDuration = false,
    this.trailing,
    this.style = KoyzeSongTileStyle.card,
    this.margin,
    this.contentPadding,
    this.borderRadius,
    this.deferArtworkDuringEntrance = true,
  });

  final MusicItem song;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 点击时是否播放「起播脉冲」视觉与触感反馈（多选模式下应关闭）。
  final bool playFeedbackOnTap;

  /// 0 基序号；非空时显示 `index + 1`（正在播放时切换为均衡器图标）。
  final int? index;

  /// 前 3 名是否使用强调色加粗（榜单、推荐等场景）。
  final bool highlightTopThree;

  /// 自定义序号强调色（默认走 `AppColors.accentTextOf(context)`）。
  final Color? rankAccentColor;

  /// 外部显式覆盖当前播放态；为 null 时自动安全订阅 `currentMusicProvider`。
  final bool? isPlaying;
  final bool focused;
  final bool selected;
  final bool showArtwork;
  final Widget? leadingOverride;
  final Widget? titleWidget;
  final String? subtitle;
  final bool showAlbum;
  final bool showDuration;
  final Widget? trailing;
  final KoyzeSongTileStyle style;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? contentPadding;
  final BorderRadius? borderRadius;
  final bool deferArtworkDuringEntrance;

  @override
  ConsumerState<KoyzeSongTile> createState() => _KoyzeSongTileState();
}

class _KoyzeSongTileState extends ConsumerState<KoyzeSongTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _playPulse;
  bool _pressed = false;
  Offset? _downPosition;

  @override
  void initState() {
    super.initState();
    _playPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
  }

  @override
  void dispose() {
    _playPulse.dispose();
    super.dispose();
  }

  void _handleTap() {
    final callback = widget.onTap;
    if (callback == null) return;
    if (widget.playFeedbackOnTap) {
      HapticFeedback.selectionClick();
      if (!reduceMotion(context)) {
        _playPulse.forward(from: 0);
      }
    }
    callback();
  }

  @override
  Widget build(BuildContext context) {
    final effectivePlaying =
        widget.isPlaying ?? watchIsCurrentSong(ref, widget.song);
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    final isDark = AppColors.isDark(context);
    final radius =
        widget.borderRadius ??
        BorderRadius.circular(
          widget.style == KoyzeSongTileStyle.card ? 16 : 12,
        );
    final emphasized = effectivePlaying || widget.selected || widget.focused;
    final subtitleText =
        widget.subtitle ??
        formatSongSubtitle(widget.song, includeAlbum: widget.showAlbum);
    final durationText = widget.showDuration
        ? formatSongDuration(widget.song.duration)
        : '';

    final Widget? leading = _buildLeading(
      context,
      effectivePlaying: effectivePlaying,
      accent: accent,
      accentText: accentText,
    );

    final Widget? composedTrailing = _buildTrailing(
      context,
      durationText: durationText,
    );

    final titleWidget =
        widget.titleWidget ??
        Text(
          widget.song.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textHeightBehavior: koyzeFlushTextHeightBehavior,
          style: TextStyle(
            color: effectivePlaying
                ? accentText
                : AppColors.onScaffold(context),
            fontSize: 14.5,
            height: 1.18,
            letterSpacing: -0.1,
            fontWeight: emphasized ? FontWeight.w700 : FontWeight.w600,
          ),
        );
    final subtitleWidget = subtitleText.isEmpty
        ? null
        : Text(
            subtitleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textHeightBehavior: koyzeFlushTextHeightBehavior,
            style: TextStyle(
              color: effectivePlaying
                  ? AppColors.secondaryText(context)
                  : AppColors.mutedText(context),
              fontSize: 12,
              height: 1.2,
            ),
          );

    final tile = ListTile(
      dense: false,
      minTileHeight: 62,
      minVerticalPadding: 4,
      horizontalTitleGap: 12,
      shape: RoundedRectangleBorder(borderRadius: radius),
      contentPadding:
          widget.contentPadding ??
          EdgeInsets.fromLTRB(
            widget.index != null ? 10 : 12,
            0,
            composedTrailing != null ? 6 : 12,
            0,
          ),
      onTap: widget.onTap == null ? null : _handleTap,
      onLongPress: widget.onLongPress,
      leading: leading,
      title: widget.showArtwork
          ? KoyzeCoverAlignedText(
              title: titleWidget,
              subtitle: subtitleWidget,
              coverExtent: AppSong.coverExtent,
            )
          : titleWidget,
      subtitle: widget.showArtwork ? null : subtitleWidget,
      trailing: composedTrailing,
    );

    final Color? stateFill = widget.selected
        ? accent.withValues(alpha: isDark ? 0.20 : 0.13)
        : widget.focused
        ? accent.withValues(alpha: isDark ? 0.16 : 0.10)
        : effectivePlaying
        ? accent.withValues(alpha: isDark ? 0.13 : 0.08)
        : null;

    final Border? stateBorder = widget.style == KoyzeSongTileStyle.card
        ? (emphasized
              ? Border.all(
                  color: accent.withValues(alpha: isDark ? 0.38 : 0.26),
                  width: 0.9,
                )
              : Border.fromBorderSide(
                  AppGlass.hairline(context, emphasized: false),
                ))
        : null;

    Widget surface = Stack(
      // 行槽给的通常是紧约束，让 Stack 撑满整张卡片，下面的 Align 才能以
      // 卡片中心为准；无界高度时 passthrough 保持原样。
      fit: StackFit.passthrough,
      children: [
        if (stateFill != null)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: stateFill,
                  borderRadius: radius,
                ),
              ),
            ),
          ),
        // 点击播放瞬间的高亮脉冲层（纯色透明度过渡，无渐变暗角）。
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _playPulse,
              builder: (context, _) {
                final t = _playPulse.value;
                if (t <= 0 || t >= 1) return const SizedBox.shrink();
                final flash = _flashCurve(t);
                return DecoratedBox(
                  key: const ValueKey('song-play-feedback-flash'),
                  decoration: BoxDecoration(
                    color: accent.withValues(
                      alpha: flash * (isDark ? 0.22 : 0.15),
                    ),
                    borderRadius: radius,
                    border: Border.all(
                      color: accent.withValues(alpha: flash * 0.56),
                      width: 1.2,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        // ListTile 只按自身 minTileHeight(62) 排版，卡片被行槽撑到 68 时它会
        // 贴顶，内容整体比卡片中心高 3px。这里把 ListTile 在卡片内居中，
        // 让封面、序号、歌名和收藏按钮都以卡片中心对齐；无界高度下
        // heightFactor 1.0 会收缩到内容高度，不影响单独使用。
        Align(
          alignment: Alignment.center,
          heightFactor: 1.0,
          child: tile,
        ),
        if (effectivePlaying)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  key: const ValueKey('song-playing-indicator-bar'),
                  width: 3,
                  height: 22,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (widget.style == KoyzeSongTileStyle.card) {
      surface = GlassSurface(
        style: AppGlassStyle.regular,
        backdrop: false,
        solidBehind: true,
        borderRadius: radius,
        border: stateBorder,
        child: surface,
      );
    } else {
      surface = Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        child: surface,
      );
    }

    final reduced = reduceMotion(context);
    final interactive = widget.onTap != null;
    Widget wrapped = surface;
    if (interactive && !reduced) {
      wrapped = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (!mounted) return;
          _downPosition = event.position;
          if (!_pressed) setState(() => _pressed = true);
        },
        onPointerMove: (event) {
          if (!mounted || !_pressed) return;
          final origin = _downPosition;
          if (origin != null && (event.position - origin).distanceSquared > 64) {
            setState(() => _pressed = false);
          }
        },
        onPointerUp: (_) {
          _downPosition = null;
          if (mounted && _pressed) setState(() => _pressed = false);
        },
        onPointerCancel: (_) {
          _downPosition = null;
          if (mounted && _pressed) setState(() => _pressed = false);
        },
        child: AnimatedScale(
          scale: _pressed ? 0.985 : 1.0,
          duration: MotionDuration.micro,
          curve: Curves.easeOutCubic,
          child: surface,
        ),
      );
    }

    if (widget.margin != null) {
      wrapped = Padding(padding: widget.margin!, child: wrapped);
    }

    return RepaintBoundary(child: wrapped);
  }

  Widget? _buildLeading(
    BuildContext context, {
    required bool effectivePlaying,
    required Color accent,
    required Color accentText,
  }) {
    if (widget.leadingOverride != null) {
      return widget.leadingOverride;
    }

    final indexSlot = widget.index == null
        ? null
        : _buildRankBadge(
            context,
            index: widget.index!,
            effectivePlaying: effectivePlaying,
            accent: accent,
            accentText: accentText,
          );

    if (!widget.showArtwork) {
      if (indexSlot == null) return null;
      return SizedBox(
        width: 30,
        height: 30,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            _buildHaloRing(accent: accent, baseSize: 28),
            indexSlot,
          ],
        ),
      );
    }

    final cover = _buildArtworkBox(
      context,
      effectivePlaying: effectivePlaying,
      showOverlayPlayingBadge: widget.index == null,
      accent: accent,
    );

    if (indexSlot == null) return cover;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [indexSlot, const SizedBox(width: 8), cover],
    );
  }

  Widget _buildRankBadge(
    BuildContext context, {
    required int index,
    required bool effectivePlaying,
    required Color accent,
    required Color accentText,
  }) {
    final isTop = widget.highlightTopThree && index < 3;
    final rankColor = isTop
        ? (widget.rankAccentColor ?? accentText)
        : AppColors.mutedText(context);
    return SizedBox(
      width: 28,
      child: Center(
        child: effectivePlaying
            ? Icon(Icons.graphic_eq_rounded, size: 18, color: accentText)
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${index + 1}',
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isTop ? FontWeight.w700 : FontWeight.w600,
                    color: rankColor,
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildArtworkBox(
    BuildContext context, {
    required bool effectivePlaying,
    required bool showOverlayPlayingBadge,
    required Color accent,
  }) {
    const extent = AppSong.coverExtent;
    final coverRadius = BorderRadius.circular(AppSong.coverRadius);
    return SizedBox(
      width: extent,
      height: extent,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          _buildHaloRing(accent: accent, baseSize: extent),
          Container(
            width: extent,
            height: extent,
            foregroundDecoration: BoxDecoration(
              borderRadius: coverRadius,
              border: Border.all(color: AppColors.hairline(context), width: 0.6),
            ),
            child: ClipRRect(
              borderRadius: coverRadius,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SongArtwork(
                    widget.song,
                    width: extent,
                    height: extent,
                    cacheWidth: 96,
                    fit: BoxFit.cover,
                    deferDuringEntrance: widget.deferArtworkDuringEntrance,
                    placeholder: const ArtworkPlaceholder(extent: extent),
                  ),
                  if (effectivePlaying && showOverlayPlayingBadge)
                    ColoredBox(
                      color: Colors.black.withValues(alpha: 0.44),
                      child: const Center(
                        child: Icon(
                          Icons.graphic_eq_rounded,
                          size: 19,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // 点击播放时在封面上闪现一枚圆润的播放徽章。
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _playPulse,
              builder: (context, child) {
                final t = _playPulse.value;
                if (t <= 0 || t >= 1) return const SizedBox.shrink();
                final opacity = t < 0.22
                    ? (t / 0.22)
                    : (1.0 - (t - 0.22) / 0.78).clamp(0.0, 1.0);
                final scale = t < 0.28
                    ? 0.55 + 0.53 * Curves.easeOutBack.transform(t / 0.28)
                    : 1.08 - 0.16 * ((t - 0.28) / 0.72);
                return Opacity(
                  key: const ValueKey('song-play-feedback-badge'),
                  opacity: opacity * 0.96,
                  child: Transform.scale(scale: scale, child: child),
                );
              },
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.play_arrow_rounded,
                  size: 16,
                  color: AppColors.onAccentOf(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHaloRing({required Color accent, required double baseSize}) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _playPulse,
        builder: (context, _) {
          final t = _playPulse.value;
          if (t <= 0 || t >= 1) return const SizedBox.shrink();
          final progress = Curves.easeOutCubic.transform(t);
          return Opacity(
            key: const ValueKey('song-play-feedback-ring'),
            opacity: ((1 - progress) * 0.72).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: 0.90 + progress * 0.34,
              child: Container(
                width: baseSize,
                height: baseSize,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppSong.coverRadius + 3),
                  border: Border.all(color: accent, width: 1.8),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget? _buildTrailing(
    BuildContext context, {
    required String durationText,
  }) {
    if (durationText.isEmpty) return widget.trailing;
    final durationLabel = Text(
      durationText,
      style: TextStyle(
        fontSize: 12,
        color: AppColors.mutedText(context),
        fontFeatures: AppText.tabular,
      ),
    );
    if (widget.trailing == null) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: durationLabel,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        durationLabel,
        const SizedBox(width: 4),
        widget.trailing!,
      ],
    );
  }

  static double _flashCurve(double t) {
    if (t < 0.18) return Curves.easeOut.transform(t / 0.18);
    return (1.0 - Curves.easeOutCubic.transform((t - 0.18) / 0.82)).clamp(
      0.0,
      1.0,
    );
  }
}

/// 给保留自定义结构的歌曲行（如搜索结果高亮行）套上同款点击播放脉冲反馈。
class KoyzeSongPlayFeedback extends StatefulWidget {
  const KoyzeSongPlayFeedback({
    super.key,
    required this.child,
    required this.onPlay,
    this.enabled = true,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
  });

  final Widget Function(BuildContext context, VoidCallback triggerPlay) child;
  final VoidCallback onPlay;
  final bool enabled;
  final BorderRadius borderRadius;

  @override
  State<KoyzeSongPlayFeedback> createState() => _KoyzeSongPlayFeedbackState();
}

class _KoyzeSongPlayFeedbackState extends State<KoyzeSongPlayFeedback>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _pressed = false;
  Offset? _downPosition;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 440),
    );
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _trigger() {
    if (widget.enabled) {
      HapticFeedback.selectionClick();
      if (!reduceMotion(context)) {
        _pulse.forward(from: 0);
      }
    }
    widget.onPlay();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final isDark = AppColors.isDark(context);
    final content = Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, _) {
                final t = _pulse.value;
                if (t <= 0 || t >= 1) return const SizedBox.shrink();
                final flash = t < 0.18
                    ? Curves.easeOut.transform(t / 0.18)
                    : (1.0 - Curves.easeOutCubic.transform((t - 0.18) / 0.82))
                          .clamp(0.0, 1.0);
                return DecoratedBox(
                  key: const ValueKey('song-play-feedback-flash'),
                  decoration: BoxDecoration(
                    color: accent.withValues(
                      alpha: flash * (isDark ? 0.20 : 0.14),
                    ),
                    borderRadius: widget.borderRadius,
                  ),
                );
              },
            ),
          ),
        ),
        widget.child(context, _trigger),
      ],
    );

    if (!widget.enabled || reduceMotion(context)) return content;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (!mounted) return;
        _downPosition = event.position;
        if (!_pressed) setState(() => _pressed = true);
      },
      onPointerMove: (event) {
        if (!mounted || !_pressed) return;
        final origin = _downPosition;
        if (origin != null && (event.position - origin).distanceSquared > 64) {
          setState(() => _pressed = false);
        }
      },
      onPointerUp: (_) {
        _downPosition = null;
        if (mounted && _pressed) setState(() => _pressed = false);
      },
      onPointerCancel: (_) {
        _downPosition = null;
        if (mounted && _pressed) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1.0,
        duration: MotionDuration.micro,
        curve: Curves.easeOutCubic,
        child: content,
      ),
    );
  }
}
