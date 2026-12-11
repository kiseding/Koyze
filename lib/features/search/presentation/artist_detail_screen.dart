import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../core/widgets/song_artwork.dart';
import '../../../l10n/app_strings.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import '../domain/album_tracks.dart';
import '../domain/artist_albums.dart';
import '../domain/artist_songs.dart';
import 'album_tracks_provider.dart';
import 'artist_detail_provider.dart';
import 'search_provider.dart';

class ArtistDetailScreen extends ConsumerStatefulWidget {
  const ArtistDetailScreen({
    super.key,
    required this.artistName,
    required this.platform,
    required this.source,
  });

  final String artistName;
  final String platform;
  final String source;

  @override
  ConsumerState<ArtistDetailScreen> createState() => _ArtistDetailScreenState();
}

class _ArtistDetailScreenState extends ConsumerState<ArtistDetailScreen> {
  List<MusicItem>? _groupSource;
  List<ArtistAlbumGroup> _albumGroups = const [];
  final Map<String, bool> _expandedAlbums = <String, bool>{};

  List<ArtistAlbumGroup> _groupsFor(List<MusicItem> songs) {
    if (!identical(_groupSource, songs)) {
      _groupSource = songs;
      _albumGroups = groupSongsByAlbum(songs);
    }
    return _albumGroups;
  }

  String _albumSectionKey(ArtistAlbumGroup group) {
    final first = group.songs.isEmpty ? '' : group.songs.first.identityKey;
    final last = group.songs.isEmpty ? '' : group.songs.last.identityKey;
    return '$_platformId:${group.name}:${group.songs.length}:$first:$last';
  }

  ArtistQuery get _query => (
    name: widget.artistName,
    platform: widget.platform,
    source: widget.source,
  );

  String get _platformId =>
      widget.source.isNotEmpty ? widget.source : widget.platform;

  @override
  Widget build(BuildContext context) {
    final songs = ref.watch(artistSongsProvider(_query));
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: KoyzePageAppBar(
        title: widget.artistName,
        actions: [
          songs.maybeWhen(
            data: (items) => items.isEmpty
                ? const SizedBox.shrink()
                : TextButton.icon(
                    onPressed: () => _playAll(ref, items),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.accentTextOf(context),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(S.of(context).playAll),
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: songs.when(
        loading: () => ShellContentFrame(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: koyzeAppBarContentPadding(
              context,
              extra: 8,
              bottom: 16 + bottomInset,
            ),
            child: const KoyzeSongListSkeleton(showIndex: true),
          ),
        ),
        error: (error, _) => EmptyWidget(
          icon: Icons.error_outline_rounded,
          iconColor: AppColors.error,
          message: S.of(context).loadFailed,
          subtitle: '$error',
          actionText: S.of(context).retry,
          onAction: () => ref.invalidate(artistSongsProvider(_query)),
        ),
        data: (items) {
          if (items.isEmpty) {
            return EmptyWidget(
              icon: Icons.person_outline_rounded,
              message: S.of(context).playlistEmpty,
            );
          }
          final groups = _groupsFor(items);
          return ShellContentFrame(
            child: ListView.builder(
              padding: koyzeAppBarContentPadding(
                context,
                extra: 8,
                bottom: 16 + bottomInset,
              ),
              itemCount: groups.length,
              itemBuilder: (context, index) {
                final group = groups[index];
                final key = _albumSectionKey(group);
                return _ArtistAlbumSection(
                  key: ValueKey<String>(key),
                  group: group,
                  artistName: widget.artistName,
                  platformId: _platformId,
                  expanded: _expandedAlbums.putIfAbsent(key, () => true),
                  onExpandedChanged: (value) {
                    _expandedAlbums[key] = value;
                  },
                  onPlay: (songs, songIndex) => _play(ref, songs, songIndex),
                );
              },
            ),
          );
        },
      ),
    );
  }

  void _playAll(WidgetRef ref, List<MusicItem> songs) {
    final ordered = groupSongsByAlbum(
      songs,
    ).expand((group) => group.songs).toList();
    _play(ref, ordered, 0);
  }

  void _play(WidgetRef ref, List<MusicItem> songs, int index) {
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

/// 一张专辑及其可折叠曲目列表。
class _ArtistAlbumSection extends ConsumerStatefulWidget {
  const _ArtistAlbumSection({
    super.key,
    required this.group,
    required this.artistName,
    required this.platformId,
    required this.expanded,
    required this.onExpandedChanged,
    required this.onPlay,
  });

  final ArtistAlbumGroup group;
  final String artistName;
  final String platformId;
  final bool expanded;
  final ValueChanged<bool> onExpandedChanged;
  final void Function(List<MusicItem> songs, int index) onPlay;

  @override
  ConsumerState<_ArtistAlbumSection> createState() =>
      _ArtistAlbumSectionState();
}

class _ArtistAlbumSectionState extends ConsumerState<_ArtistAlbumSection> {
  late bool _expanded = widget.expanded;
  List<MusicItem>? _sourceSongs;
  String? _filteredArtist;

  @override
  void didUpdateWidget(covariant _ArtistAlbumSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded != widget.expanded) {
      _expanded = widget.expanded;
    }
  }

  List<MusicItem> _filteredSongs = const [];

  String get _albumId {
    for (final song in widget.group.songs) {
      final id = albumIdOf(song);
      if (id.isNotEmpty) return id;
    }
    return '';
  }

  Future<void> _playTrack(
    BuildContext context,
    List<MusicItem> songs,
    int index,
  ) async {
    final song = songs[index];
    if (song.isPlayable) {
      widget.onPlay(songs, index);
      return;
    }
    final service = ref.read(musicSourceServiceProvider);
    final match = await resolveAlbumTrack(
      service,
      track: song,
      artistName: widget.artistName,
      platformId: widget.platformId,
    );
    if (!context.mounted || match == null) return;
    widget.onPlay([match], 0);
  }

  @override
  Widget build(BuildContext context) {
    final albumId = _albumId;
    final async = ref.watch(
      artistAlbumTracksProvider((
        albumId: albumId,
        platform: widget.platformId,
        album: widget.group.name,
        artist: widget.artistName,
      )),
    );
    final full = async.valueOrNull;
    final sourceSongs = (full != null && full.isNotEmpty)
        ? full
        : widget.group.songs;
    if (!identical(_sourceSongs, sourceSongs) ||
        _filteredArtist != widget.artistName) {
      _sourceSongs = sourceSongs;
      _filteredArtist = widget.artistName;
      _filteredSongs = sourceSongs
          .where(
            (song) =>
                song.source == 'musicbrainz' ||
                songsForArtist([song], widget.artistName).isNotEmpty,
          )
          .toList(growable: false);
    }
    final songs = _filteredSongs;
    final favoriteSongs =
        ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.cardGap),
      child: GlassSurface(
        style: AppGlassStyle.regular,
        backdrop: false,
        solidBehind: true,
        borderRadius: BorderRadius.circular(AppSpace.cardRadius),
        border: Border.fromBorderSide(
          AppGlass.hairline(context, emphasized: false),
        ),
        child: Column(
          children: [
            _AlbumHeader(
              group: widget.group,
              coverUrl:
                  _firstArtwork(songs) ?? _firstArtwork(widget.group.songs),
              songCount: songs.length,
              loading: async.isLoading,
              expanded: _expanded,
              favorites: favoriteSongs,
              onTap: () {
                final next = !_expanded;
                setState(() => _expanded = next);
                widget.onExpandedChanged(next);
              },
              onFavorite: () => _toggleAlbumFavorite(songs),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Column(
                      children: [
                        Divider(
                          height: 1,
                          thickness: 0.6,
                          indent: 14,
                          endIndent: 14,
                          color: AppColors.hairline(context),
                        ),
                        for (var index = 0; index < songs.length; index++)
                          _ArtistSongRow(
                            song: songs[index],
                            index: index,
                            isFavorite: isFavoriteMusic(
                              songs[index],
                              favoriteSongs,
                            ),
                            onTap: () => _playTrack(context, songs, index),
                          ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleAlbumFavorite(List<MusicItem> songs) async {
    final favorites =
        ref.read(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    final playable = songs.where((song) => song.isPlayable).toList();
    if (playable.isEmpty) return;
    final allFavorited = playable.every(
      (song) => isFavoriteMusic(song, favorites),
    );
    final toggle = ref.read(toggleFavoriteProvider);
    for (final song in playable) {
      if (isFavoriteMusic(song, favorites) == allFavorited) {
        await toggle(song);
      }
    }
    ref.invalidate(favoriteSongsProvider);
  }
}

String? _firstArtwork(List<MusicItem> songs) {
  for (final song in songs) {
    final artwork = song.artwork;
    if (artwork != null && artwork.isNotEmpty) return artwork;
  }
  return null;
}

class _AlbumHeader extends StatelessWidget {
  const _AlbumHeader({
    required this.group,
    required this.coverUrl,
    required this.songCount,
    required this.loading,
    required this.expanded,
    required this.favorites,
    required this.onTap,
    required this.onFavorite,
  });

  final ArtistAlbumGroup group;
  final String? coverUrl;
  final int songCount;
  final bool loading;
  final bool expanded;
  final List<MusicItem> favorites;
  final VoidCallback onTap;
  final VoidCallback onFavorite;

  @override
  Widget build(BuildContext context) {
    final albumSongs = group.songs.where((song) => song.isPlayable).toList();
    final albumFavorited =
        albumSongs.isNotEmpty &&
        albumSongs.every((song) => isFavoriteMusic(song, favorites));
    final time = group.time;
    final releaseDate = time == null
        ? null
        : '${time.year}-${time.month.toString().padLeft(2, '0')}';
    final name = group.name.trim().isEmpty
        ? S.of(context).unknownAlbum
        : group.name;
    final cover = coverUrl;
    final subtitle = [
      if (releaseDate != null) releaseDate,
      S.of(context).songCount(songCount),
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: cover == null || cover.isEmpty
                  ? const ArtworkPlaceholder(extent: 56)
                  : ArtworkImage(
                      cover,
                      width: 56,
                      height: 56,
                      cacheWidth: 168,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const ArtworkPlaceholder(extent: 56),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.cardTitle(
                      AppColors.onScaffold(context),
                    ).copyWith(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption(
                            AppColors.secondaryText(context),
                          ).copyWith(fontFeatures: AppText.tabular),
                        ),
                      ),
                      if (loading) ...[
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 11,
                          height: 11,
                          child: AppLoadingIndicator(
                            strokeWidth: 1.6,
                            color: AppColors.mutedText(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            FxIconButton(
              tooltip: albumFavorited
                  ? S.of(context).unfavorite
                  : S.of(context).favorite,
              onPressed: albumSongs.isEmpty ? null : onFavorite,
              icon: Icon(
                albumFavorited
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 22,
                color: albumFavorited
                    ? AppColors.error
                    : AppColors.secondaryText(context),
              ),
            ),
            AnimatedRotation(
              turns: expanded ? 0.5 : 0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: Icon(
                Icons.expand_more_rounded,
                size: 20,
                color: AppColors.secondaryText(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistSongRow extends ConsumerWidget {
  const _ArtistSongRow({
    required this.song,
    required this.index,
    required this.isFavorite,
    required this.onTap,
  });

  final MusicItem song;
  final int index;
  final bool isFavorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(
      currentMusicProvider.select(
        (current) => current?.identityKey == song.identityKey,
      ),
    );
    final accentText = AppColors.accentTextOf(context);
    final durationLabel = song.duration > Duration.zero
        ? '${song.duration.inMinutes}:${(song.duration.inSeconds % 60).toString().padLeft(2, '0')}'
        : null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: playing
                  ? Icon(Icons.play_arrow_rounded, color: accentText, size: 21)
                  : Text(
                      '${index + 1}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.secondaryText(context),
                        fontSize: 12,
                        fontFeatures: AppText.tabular,
                      ),
                    ),
            ),
            const SizedBox(width: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppSong.coverRadius),
              child: SizedBox(
                width: AppSong.coverExtent,
                height: AppSong.coverExtent,
                child: SongArtwork(
                  song,
                  width: AppSong.coverExtent,
                  height: AppSong.coverExtent,
                  cacheWidth: 132,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body(
                      playing ? accentText : AppColors.onScaffold(context),
                    ).copyWith(fontWeight: playing ? FontWeight.w600 : FontWeight.w500),
                  ),
                  if (song.singer.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      song.singer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption(AppColors.mutedText(context)),
                    ),
                  ],
                ],
              ),
            ),
            if (durationLabel != null) ...[
              const SizedBox(width: 8),
              Text(
                durationLabel,
                style: TextStyle(
                  color: AppColors.mutedText(context),
                  fontSize: 12,
                  fontFeatures: AppText.tabular,
                ),
              ),
            ],
            FavoriteButton(song: song, isFavorite: isFavorite),
          ],
        ),
      ),
    );
  }
}
