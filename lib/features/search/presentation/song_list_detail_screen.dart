import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/adaptive_song_list.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/koyze_song_tile.dart';
import '../../../core/widgets/landscape_split_pane.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import '../../search/presentation/search_provider.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/loading_widget.dart';

class SongListDetailScreen extends ConsumerStatefulWidget {
  final MusicItem songList;
  const SongListDetailScreen({super.key, required this.songList});

  @override
  ConsumerState<SongListDetailScreen> createState() =>
      _SongListDetailScreenState();
}

class _SongListDetailScreenState extends ConsumerState<SongListDetailScreen> {
  final List<MusicItem> _songs = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _songs.clear();
    });
    try {
      final musicSourceService = ref.read(musicSourceServiceProvider);
      final platform = widget.songList.platform.isNotEmpty
          ? widget.songList.platform
          : widget.songList.source;
      final songs = await musicSourceService.getSongListDetail(
        platform,
        widget.songList.id,
      );
      if (mounted) {
        setState(() {
          _songs.addAll(songs);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  void _playAll() {
    if (_songs.isEmpty) return;
    ref
        .read(playerServiceProvider)
        .setQueue(_songs, startIndex: 0, manualPlayName: _songs.first.name);
  }

  void _playShuffled() {
    if (_songs.isEmpty) return;
    final shuffled = List<MusicItem>.of(_songs)..shuffle(math.Random());
    ref
        .read(playerServiceProvider)
        .setQueue(shuffled, startIndex: 0, manualPlayName: shuffled.first.name);
  }

  @override
  Widget build(BuildContext context) {
    final favoriteSongs =
        ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final accentText = AppColors.accentTextOf(context);
    final topInset = koyzeAppBarExtent(context);
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // 列表可滚动到栏内部（栏高度不变），顶栏磨砂才可见。
        extendBodyBehindAppBar: true,
        appBar: KoyzePageAppBar(
          title: widget.songList.name,
          actions: [
            if (_songs.isNotEmpty)
              TextButton.icon(
                onPressed: _playAll,
                icon: Icon(
                  Icons.play_arrow_rounded,
                  color: accentText,
                  size: 20,
                ),
                label: Text(
                  S.of(context).playAll,
                  style: TextStyle(
                    color: accentText,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        body: ShellContentFrame(
          maxWidth: 1180,
          child: _isLoading
              ? SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  padding: koyzeAppBarContentPadding(
                    context,
                    extra: 12,
                    bottom: 16 + bottomInset,
                  ),
                  child: const KoyzeSongListSkeleton(showIndex: true),
                )
              : _error != null
              ? EmptyWidget(
                  icon: Icons.error_outline_rounded,
                  iconColor: AppColors.error,
                  message: S.of(context).loadFailed,
                  subtitle: _error,
                  actionText: S.of(context).retry,
                  onAction: _loadDetail,
                )
              : _songs.isEmpty
              ? EmptyWidget(
                  icon: Icons.queue_music_rounded,
                  message: S.of(context).playlistEmpty,
                )
              : LandscapeSplitPane(
                  breakpoint: 640,
                  leadingFraction: 0.30,
                  minLeadingWidth: 224,
                  maxLeadingWidth: 364,
                  gap: 18,
                  leadingPadding: EdgeInsets.fromLTRB(
                    AppSpace.pageHorizontal,
                    topInset + 10,
                    0,
                    20 + bottomInset,
                  ),
                  leading: _SongListSidebar(
                    songList: widget.songList,
                    songs: _songs,
                    onPlayAll: _playAll,
                    onShuffle: _playShuffled,
                  ),
                  trailing: _buildSongList(
                    context,
                    favoriteSongs,
                    padding: EdgeInsets.fromLTRB(
                      0,
                      topInset + 10,
                      AppSpace.pageHorizontal,
                      20 + bottomInset,
                    ),
                  ),
                  compact: _buildSongList(
                    context,
                    favoriteSongs,
                    padding: koyzeAppBarContentPadding(
                      context,
                      extra: 12,
                      bottom: 16 + bottomInset,
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildSongList(
    BuildContext context,
    List<MusicItem> favoriteSongs, {
    required EdgeInsets padding,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final multiCol =
            AdaptiveSongList.columnCountFor(constraints.maxWidth) > 1;
        return AdaptiveSongList.builder(
          padding: padding,
          landscapeItemExtent: AppSong.rowExtent + 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 8,
          maxColumns: 2,
          itemCount: _songs.length,
          itemBuilder: (context, index) {
            final song = _songs[index];
            return KoyzeSongTile(
              song: song,
              index: index,
              showAlbum: true,
              margin: multiCol
                  ? EdgeInsets.zero
                  : const EdgeInsets.only(bottom: 8),
              onTap: () {
                final playerService = ref.read(playerServiceProvider);
                playerService.setQueue(
                  _songs,
                  startIndex: index,
                  manualPlayName: song.name,
                );
              },
              trailing: FavoriteButton(
                song: song,
                isFavorite: isFavoriteMusic(song, favoriteSongs),
              ),
            );
          },
        );
      },
    );
  }
}

class _SongListSidebar extends StatelessWidget {
  const _SongListSidebar({
    required this.songList,
    required this.songs,
    required this.onPlayAll,
    required this.onShuffle,
  });

  final MusicItem songList;
  final List<MusicItem> songs;
  final VoidCallback onPlayAll;
  final VoidCallback onShuffle;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    final onAccent = AppColors.onAccentOf(context);
    final isDark = AppColors.isDark(context);
    final cover = (songList.artwork?.isNotEmpty ?? false)
        ? songList.artwork
        : songs
              .map((s) => s.artwork)
              .firstWhere((u) => u != null && u.isNotEmpty, orElse: () => null);
    final creator = songList.singer.trim();
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 260.0;
        final heightBudget = MediaQuery.sizeOf(context).height * 0.36;
        final widthBudget = available - 32;
        final rawCover = widthBudget < heightBudget
            ? widthBudget
            : heightBudget;
        final coverSize = rawCover.clamp(96.0, 260.0).toDouble();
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
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: cover == null || cover.isEmpty
                        ? ArtworkPlaceholder(extent: coverSize)
                        : ArtworkImage(
                            cover,
                            width: coverSize,
                            height: coverSize,
                            cacheWidth: 420,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                ArtworkPlaceholder(extent: coverSize),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                songList.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.pageTitle(
                  AppColors.onScaffold(context),
                ).copyWith(fontSize: 18, height: 1.24),
              ),
              if (creator.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  creator,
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
                S.of(context).songCount(songs.length),
                style: AppText.caption(
                  AppColors.mutedText(context),
                ).copyWith(fontFeatures: AppText.tabular),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Pressable(
                    semanticLabel: S.of(context).playAll,
                    onTap: onPlayAll,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.play_arrow_rounded,
                            size: 18,
                            color: onAccent,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            S.of(context).playAll,
                            style: TextStyle(
                              color: onAccent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Pressable(
                    semanticLabel: S.of(context).shufflePlay,
                    onTap: onShuffle,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.32),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.shuffle_rounded,
                            size: 17,
                            color: accentText,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            S.of(context).shufflePlay,
                            style: TextStyle(
                              color: accentText,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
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
