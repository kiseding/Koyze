import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../../core/widgets/card_play_button.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/koyze_song_tile.dart';
import '../../../core/widgets/landscape_split_pane.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../l10n/app_strings.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import 'album_tracks_provider.dart';
import 'search_provider.dart';

/// 专辑详情页。
///
/// 曲目优先来自导入的平台专辑接口，取不到时显示同专辑的搜索结果。
class AlbumDetailScreen extends ConsumerStatefulWidget {
  const AlbumDetailScreen({
    super.key,
    required this.albumName,
    required this.artistName,
    required this.albumId,
    required this.platform,
    required this.source,
    this.year,
  });

  final String albumName;
  final String artistName;
  final String albumId;
  final String platform;
  final String source;
  final int? year;

  @override
  ConsumerState<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends ConsumerState<AlbumDetailScreen> {
  AlbumQuery get _query => (
    album: widget.albumName,
    artist: widget.artistName,
    albumId: widget.albumId,
    platform: widget.platform,
    source: widget.source,
    year: widget.year,
  );

  /// MusicBrainz 曲目正在回平台匹配音源的那一行（用曲目序号标记）。
  int? _matching;

  String get _platformId =>
      widget.source.isNotEmpty ? widget.source : widget.platform;

  @override
  Widget build(BuildContext context) {
    final tracks = ref.watch(albumTracksProvider(_query));
    final favoriteSongs =
        ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: AppColors.scaffold(context),
      extendBodyBehindAppBar: true,
      appBar: KoyzePageAppBar(
        title: widget.albumName.isEmpty
            ? S.of(context).unknownAlbum
            : widget.albumName,
        actions: [
          tracks.maybeWhen(
            data: (list) => list.playable && list.songs.isNotEmpty
                ? TextButton.icon(
                    onPressed: () => _playFrom(list.songs, 0),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.accentTextOf(context),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(S.of(context).playAll),
                  )
                : const SizedBox.shrink(),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: ShellContentFrame(
        maxWidth: 1180,
        child: Builder(
          builder: (context) {
            final topInset = koyzeAppBarExtent(context);
            final compactScroll = CustomScrollView(
              semanticChildCount: tracks.valueOrNull?.songs.length,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: topInset)),
                ...tracks.when<List<Widget>>(
                  loading: () => const [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(0, 12, 0, 16),
                        child: KoyzeSongListSkeleton(showIndex: true),
                      ),
                    ),
                  ],
                  error: (error, _) => [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: EmptyWidget(
                        icon: Icons.error_outline_rounded,
                        iconColor: AppColors.error,
                        message: S.of(context).loadFailed,
                        subtitle: '$error',
                        actionText: S.of(context).retry,
                        onAction: () =>
                            ref.invalidate(albumTracksProvider(_query)),
                      ),
                    ),
                  ],
                  data: (list) {
                    if (list.songs.isEmpty) {
                      return [
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                S.of(context).albumTracksEmpty,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.mutedText(context),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ];
                    }
                    return [
                      SliverToBoxAdapter(
                        child: _AlbumSummary(
                          list: list,
                          onPlayAll: list.playable && list.songs.isNotEmpty
                              ? () => _playFrom(list.songs, 0)
                              : null,
                        ),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          AppSpace.pageHorizontal,
                          4,
                          AppSpace.pageHorizontal,
                          16 + bottomInset,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: _buildTrackCard(context, list, favoriteSongs),
                        ),
                      ),
                    ];
                  },
                ),
              ],
            );

            final dataList = tracks.valueOrNull;
            if (dataList == null || dataList.songs.isEmpty) {
              return compactScroll;
            }
            return LandscapeSplitPane(
              breakpoint: 620,
              leadingFraction: 0.34,
              minLeadingWidth: 228,
              maxLeadingWidth: 316,
              gap: 18,
              leadingPadding: EdgeInsets.fromLTRB(
                AppSpace.pageHorizontal,
                topInset + 10,
                0,
                20 + bottomInset,
              ),
              leading: _AlbumSidebarCard(
                list: dataList,
                onPlayAll: dataList.playable && dataList.songs.isNotEmpty
                    ? () => _playFrom(dataList.songs, 0)
                    : null,
              ),
              trailing: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  0,
                  topInset + 10,
                  AppSpace.pageHorizontal,
                  20 + bottomInset,
                ),
                child: _buildTrackCard(context, dataList, favoriteSongs),
              ),
              compact: compactScroll,
            );
          },
        ),
      ),
    );
  }

  Widget _buildTrackCard(
    BuildContext context,
    AlbumTrackList list,
    List<MusicItem> favoriteSongs,
  ) {
    return GlassSurface(
      style: AppGlassStyle.regular,
      backdrop: false,
      solidBehind: true,
      borderRadius: BorderRadius.circular(AppSpace.cardRadius),
      border: Border.fromBorderSide(
        AppGlass.hairline(context, emphasized: false),
      ),
      child: Column(
        children: [
          for (var index = 0; index < list.songs.length; index++) ...[
            if (index > 0)
              Divider(
                height: 1,
                thickness: 0.5,
                indent: 46,
                endIndent: 14,
                color: AppColors.hairline(context),
              ),
            _AlbumTrackRow(
              song: list.songs[index],
              index: index,
              busy: _matching == index,
              isFavorite: isFavoriteMusic(list.songs[index], favoriteSongs),
              onTap: () => _onTrackTap(list, index),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _onTrackTap(AlbumTrackList list, int index) async {
    if (list.playable) {
      _playFrom(list.songs, index);
      return;
    }
    // 曲目来自搜索兜底时可能缺少播放所需字段，点击时回平台按歌名匹配一次。
    if (_matching != null) return;
    setState(() => _matching = index);
    final track = list.songs[index];
    try {
      final resolved = await resolveAlbumTrack(
        ref.read(musicSourceServiceProvider),
        track: track,
        artistName: list.artistName,
        platformId: _platformId,
      );
      if (!mounted) return;
      if (resolved == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(S.of(context).albumTracksEmpty)));
        return;
      }
      await ref
          .read(playerServiceProvider)
          .setQueue([resolved], startIndex: 0, manualPlayName: resolved.name);
    } finally {
      if (mounted) setState(() => _matching = null);
    }
  }

  void _playFrom(List<MusicItem> songs, int index) {
    final playable = songs.where((song) => song.isPlayable).toList();
    if (playable.isEmpty) return;
    final selected = songs[index];
    final playableIndex = playable.indexWhere(
      (song) => song.identityKey == selected.identityKey,
    );
    ref
        .read(playerServiceProvider)
        .setQueue(
          playable,
          startIndex: playableIndex < 0 ? 0 : playableIndex,
          manualPlayName: selected.name,
        );
  }
}

class _AlbumSidebarCard extends StatelessWidget {
  const _AlbumSidebarCard({required this.list, this.onPlayAll});

  final AlbumTrackList list;
  final VoidCallback? onPlayAll;

  Widget _coverFallback(BuildContext context, double extent) => Container(
    width: extent,
    height: extent,
    color: AppColors.cardAlt(context),
    child: Icon(
      Icons.album_rounded,
      color: AppColors.secondaryText(context),
      size: (extent * 0.34).clamp(32.0, 56.0),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final onAccent = AppColors.onAccentOf(context);
    final isDark = AppColors.isDark(context);
    final artwork = list.songs
        .map((song) => song.artwork)
        .firstWhere((url) => url != null && url.isNotEmpty, orElse: () => null);
    final year = list.year;
    final meta = [
      if (year != null) '$year',
      S.of(context).songCount(list.songs.length),
    ].join(' · ');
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
        final coverSize = rawCover.clamp(96.0, 206.0).toDouble();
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
                          alpha: isDark ? 0.32 : 0.11,
                        ),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: artwork == null
                        ? _coverFallback(context, coverSize)
                        : ArtworkImage(
                            artwork,
                            width: coverSize,
                            height: coverSize,
                            cacheWidth: 420,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                _coverFallback(context, coverSize),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                list.albumName.isEmpty
                    ? S.of(context).unknownAlbum
                    : list.albumName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.onScaffold(context),
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  height: 1.24,
                ),
              ),
              if (list.artistName.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  list.artistName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.secondaryText(context),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.mutedText(context),
                  fontSize: 12,
                  height: 1.35,
                  fontFeatures: AppText.tabular,
                ),
              ),
              if (onPlayAll != null) ...[
                const SizedBox(height: 14),
                Pressable(
                  semanticLabel: S.of(context).playAll,
                  onTap: onPlayAll,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.play_arrow_rounded,
                          size: 19,
                          color: onAccent,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          S.of(context).playAll,
                          style: TextStyle(
                            color: onAccent,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.0,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AlbumSummary extends StatelessWidget {
  const _AlbumSummary({required this.list, this.onPlayAll});

  final AlbumTrackList list;
  final VoidCallback? onPlayAll;

  Widget _coverFallback(BuildContext context) => Container(
    width: 88,
    height: 88,
    color: AppColors.cardAlt(context),
    child: Icon(
      Icons.album_rounded,
      color: AppColors.secondaryText(context),
      size: 32,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final artwork = list.songs
        .map((song) => song.artwork)
        .firstWhere((url) => url != null && url.isNotEmpty, orElse: () => null);
    final year = list.year;
    final meta = [
      if (year != null) '$year',
      S.of(context).songCount(list.songs.length),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(AppSpace.cardRadius),
        padding: const EdgeInsets.all(14),
        solidBehind: true,
        border: Border.fromBorderSide(
          AppGlass.hairline(context, emphasized: false),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: artwork == null
                  ? _coverFallback(context)
                  : ArtworkImage(
                      artwork,
                      width: 88,
                      height: 88,
                      cacheWidth: 264,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _coverFallback(context),
                    ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    list.albumName.isEmpty
                        ? S.of(context).unknownAlbum
                        : list.albumName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.onScaffold(context),
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                  if (list.artistName.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      list.artistName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.secondaryText(context),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.mutedText(context),
                      fontSize: 12,
                      height: 1.35,
                      fontFeatures: AppText.tabular,
                    ),
                  ),
                ],
              ),
            ),
            if (onPlayAll != null) ...[
              const SizedBox(width: 10),
              CardPlayButton(
                size: 42,
                color: AppColors.onAccentOf(context),
                backgroundColor: accent,
                onPressed: onPlayAll,
                icon: Icon(
                  Icons.play_arrow_rounded,
                  color: AppColors.onAccentOf(context),
                  size: 24,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AlbumTrackRow extends StatelessWidget {
  const _AlbumTrackRow({
    required this.song,
    required this.index,
    required this.busy,
    required this.isFavorite,
    required this.onTap,
  });

  final MusicItem song;
  final int index;
  final bool busy;
  final bool isFavorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accentText = AppColors.accentTextOf(context);
    final rawSinger = song.singer.trim();
    final subtitle = rawSinger == '未知歌手' ? '' : rawSinger;
    return KoyzeSongTile(
      song: song,
      index: index,
      showArtwork: false,
      style: KoyzeSongTileStyle.embedded,
      subtitle: subtitle,
      showDuration: true,
      onTap: busy ? null : onTap,
      leadingOverride: busy
          ? SizedBox(
              width: 30,
              height: 30,
              child: Center(
                child: SizedBox(
                  width: 15,
                  height: 15,
                  child: AppLoadingIndicator(
                    strokeWidth: 2,
                    color: accentText,
                  ),
                ),
              ),
            )
          : null,
      trailing: FavoriteButton(song: song, isFavorite: isFavorite),
    );
  }
}
