// Copyright 2024 Koyze Contributors
// Licensed under the Apache License, Version 2.0

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/artwork_collage.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../../core/widgets/pressable.dart';
import '../../../l10n/app_strings.dart';
import '../../player/domain/music_item.dart';
import '../domain/playlist.dart';

/// 歌单详情页的视觉锚点页头。
///
/// 之前这个页面是「AppBar 标题（收藏列表 (892)）+ 直接顶上来的一列歌曲」，
/// 既没有封面体量，也没有显眼的「播放全部 / 随机」主操作——那些操作藏在
/// 右上角小图标和三点菜单里。这里补一块随滚动收起的页头：88pt 封面拼贴
/// + 标题/元信息 + 两枚操作胶囊。
///
/// 为什么不做成可滚动内容里的第一项：列表是按 `itemExtent` 固定行高的
/// 分页列表，页头进列表会把「定位到某首歌」的偏移计算全打乱；同时横屏下
/// 列表是网格，也塞不下一个整宽页头。所以页头固定在列表上方，靠监听滚动
/// 把自己的高度收掉——观感一样，但列表的偏移体系一动不动。
class PlaylistHeroHeader extends StatefulWidget {
  const PlaylistHeroHeader({
    super.key,
    required this.playlist,
    required this.songs,
    required this.scrollController,
    required this.topInset,
    required this.onPlayAll,
    required this.onShuffle,
    this.enabled = true,
  });

  final Playlist playlist;

  /// 当前页歌曲，用来拼封面。空则退回「首字 + 渐变」。
  final List<MusicItem> songs;
  final ScrollController scrollController;

  /// 页头要自己让出顶栏（页面开着 extendBodyBehindAppBar）。
  final double topInset;

  final VoidCallback onPlayAll;
  final VoidCallback onShuffle;

  /// 多选/编辑态下收起页头，把屏幕让给列表。
  final bool enabled;

  /// 展开高度。留 136 是为了让「两行标题 + 元信息 + 两枚胶囊」在窄屏
  /// 也放得下：88 封面 + 上下 8/12 留白之后内容区约 116，正好覆盖
  /// 2×22 标题 + 5 + 16 元信息 + 10 + 32 胶囊。
  static const double expandedExtent = 136;

  @override
  State<PlaylistHeroHeader> createState() => _PlaylistHeroHeaderState();
}

class _PlaylistHeroHeaderState extends State<PlaylistHeroHeader> {
  static const double _collapseDistance = 96.0;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return SizedBox(height: widget.topInset);
    }
    // 直接由 ScrollController 连续驱动高度与淡出，替代原先 8 档阶梯量化导致的
    // 顿挫感，同时省去滚动期间的 setState。
    return AnimatedBuilder(
      animation: widget.scrollController,
      child: Padding(
        padding: EdgeInsets.only(top: widget.topInset),
        child: _body(context),
      ),
      builder: (context, child) {
        final offset = widget.scrollController.hasClients
            ? widget.scrollController.offset
            : 0.0;
        final progress = (offset / _collapseDistance).clamp(0.0, 1.0);
        final height =
            widget.topInset +
            PlaylistHeroHeader.expandedExtent * (1 - progress);
        final opacity = (1 - progress * 1.45).clamp(0.0, 1.0);
        return SizedBox(
          height: height,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              minHeight: widget.topInset + PlaylistHeroHeader.expandedExtent,
              maxHeight: widget.topInset + PlaylistHeroHeader.expandedExtent,
              child: FadeTransition(
                opacity: AlwaysStoppedAnimation<double>(opacity),
                child: Transform.translate(
                  offset: Offset(0, -14 * progress),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context) {
    final playlist = widget.playlist;
    final name = S
        .of(context)
        .builtinPlaylistName(playlist.id, playlist.name);
    final accent = AppColors.accentOf(context);
    final artworks = <String?>[
      if (playlist.coverUrl != null) playlist.coverUrl,
      for (final song in widget.songs) song.artwork,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: AppColors.isDark(context) ? 0.28 : 0.10,
                  ),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ArtworkCollage(
              artworks: artworks,
              size: 88,
              radius: 16,
              artworkBuilder: (url, size) => ArtworkImage(
                url,
                width: size,
                height: size,
                fit: BoxFit.cover,
              ),
              fallback: _playlistFallbackCover(
                context,
                playlist.id,
                name,
                accent,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.pageTitle(
                    AppColors.onScaffold(context),
                  ).copyWith(fontSize: 20),
                ),
                const SizedBox(height: 5),
                Text(
                  S
                      .of(context)
                      .playlistMeta(playlist.songCount, playlist.description),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption(
                    AppColors.secondaryText(context),
                  ).copyWith(fontFeatures: AppText.tabular),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _CapsuleButton(
                      label: S.of(context).playAll,
                      icon: Icons.play_arrow_rounded,
                      filled: true,
                      onTap: playlist.songCount > 0 ? widget.onPlayAll : null,
                    ),
                    const SizedBox(width: 8),
                    _CapsuleButton(
                      label: S.of(context).shufflePlay,
                      icon: Icons.shuffle_rounded,
                      filled: false,
                      onTap: playlist.songCount > 0 ? widget.onShuffle : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Widget _playlistFallbackCover(
  BuildContext context,
  String playlistId,
  String name,
  Color accent, {
  double iconSize = 34,
  double fontSize = 30,
}) {
  final isDark = AppColors.isDark(context);
  final (Color tone, IconData? icon) = switch (playlistId) {
    'local' => (const Color(0xFFAF6BFF), Icons.folder_rounded),
    'recent' => (const Color(0xFF3E8BFF), Icons.history_rounded),
    'favorites' => (const Color(0xFFFF453A), Icons.favorite_rounded),
    _ => (accent, null),
  };
  return DecoratedBox(
    decoration: BoxDecoration(
      color: tone.withValues(alpha: isDark ? 0.22 : 0.14),
      border: Border.all(
        color: tone.withValues(alpha: isDark ? 0.34 : 0.22),
        width: 0.8,
      ),
    ),
    child: Center(
      child: icon != null
          ? Icon(icon, size: iconSize, color: tone)
          : Text(
              name.isEmpty ? '♪' : name.substring(0, 1),
              style: TextStyle(
                color: AppColors.onScaffold(context),
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
              ),
            ),
    ),
  );
}

/// 歌单详情页在横屏/宽屏下的左侧粘性视觉摘要栏。
///
/// 放大展示歌单封面拼贴、标题、元信息与「播放全部 / 随机」双操作胶囊，
/// 让右侧整栏专注歌曲列表；封面通过 [ArtworkImage] 自动遵守入场动效延迟加载。
class PlaylistHeroSidebar extends StatelessWidget {
  const PlaylistHeroSidebar({
    super.key,
    required this.playlist,
    required this.songs,
    required this.onPlayAll,
    required this.onShuffle,
  });

  final Playlist playlist;
  final List<MusicItem> songs;
  final VoidCallback onPlayAll;
  final VoidCallback onShuffle;

  @override
  Widget build(BuildContext context) {
    final name = S
        .of(context)
        .builtinPlaylistName(playlist.id, playlist.name);
    final accent = AppColors.accentOf(context);
    final isDark = AppColors.isDark(context);
    final artworks = <String?>[
      if (playlist.coverUrl != null) playlist.coverUrl,
      for (final song in songs) song.artwork,
    ];
    final playable = playlist.songCount > 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 260.0;
        final heightBudget = MediaQuery.sizeOf(context).height * 0.34;
        final widthBudget = available - 32;
        final rawCover = widthBudget < heightBudget
            ? widthBudget
            : heightBudget;
        final coverSize = rawCover.clamp(96.0, 196.0).toDouble();
        return GlassSurface(
          style: AppGlassStyle.regular,
          backdrop: false,
          solidBehind: true,
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.all(16),
          border: Border.fromBorderSide(
            AppGlass.hairline(context, emphasized: false),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.30 : 0.11,
                        ),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ArtworkCollage(
                    artworks: artworks,
                    size: coverSize,
                    radius: 18,
                    artworkBuilder: (url, size) => ArtworkImage(
                      url,
                      width: size,
                      height: size,
                      fit: BoxFit.cover,
                    ),
                    fallback: _playlistFallbackCover(
                      context,
                      playlist.id,
                      name,
                      accent,
                      iconSize: 44,
                      fontSize: 40,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.pageTitle(
                  AppColors.onScaffold(context),
                ).copyWith(fontSize: 19, height: 1.22),
              ),
              const SizedBox(height: 5),
              Text(
                S
                    .of(context)
                    .playlistMeta(playlist.songCount, playlist.description),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption(
                  AppColors.secondaryText(context),
                ).copyWith(fontFeatures: AppText.tabular),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _CapsuleButton(
                    label: S.of(context).playAll,
                    icon: Icons.play_arrow_rounded,
                    filled: true,
                    onTap: playable ? onPlayAll : null,
                  ),
                  _CapsuleButton(
                    label: S.of(context).shufflePlay,
                    icon: Icons.shuffle_rounded,
                    filled: false,
                    onTap: playable ? onShuffle : null,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 页头里的小胶囊按钮：实心强调色 / 淡描边两种。
class _CapsuleButton extends StatelessWidget {
  const _CapsuleButton({
    required this.label,
    required this.icon,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    final onAccent = AppColors.onAccentOf(context);
    final enabled = onTap != null;
    final fg = filled
        ? onAccent
        : (enabled ? accentText : AppColors.mutedText(context));
    return Pressable(
      semanticLabel: label,
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: filled
              ? accent.withValues(alpha: enabled ? 1 : 0.35)
              : accent.withValues(alpha: enabled ? 0.12 : 0.06),
          borderRadius: BorderRadius.circular(999),
          border: filled
              ? null
              : Border.all(
                  color: accent.withValues(alpha: enabled ? 0.32 : 0.12),
                ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
