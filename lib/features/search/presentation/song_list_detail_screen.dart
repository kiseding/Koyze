import 'package:flutter/material.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/adaptive_song_list.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../core/widgets/song_artwork.dart';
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

  @override
  Widget build(BuildContext context) {
    final favoriteSongs =
        ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final accentText = AppColors.accentTextOf(context);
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
                onPressed: () {
                  final playerService = ref.read(playerServiceProvider);
                  playerService.setQueue(
                    _songs,
                    startIndex: 0,
                    manualPlayName: _songs.first.name,
                  );
                },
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
              : AdaptiveSongList.builder(
                  padding: koyzeAppBarContentPadding(
                    context,
                    extra: 12,
                    bottom: 16 + bottomInset,
                  ),
                  landscapeItemExtent: 88,
                  itemCount: _songs.length,
                  itemBuilder: (context, index) {
                    final song = _songs[index];
                    return _SongListRow(
                      song: song,
                      index: index,
                      isFavorite: isFavoriteMusic(song, favoriteSongs),
                      onTap: () {
                        final playerService = ref.read(playerServiceProvider);
                        playerService.setQueue(
                          _songs,
                          startIndex: index,
                          manualPlayName: song.name,
                        );
                      },
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _SongListRow extends ConsumerWidget {
  const _SongListRow({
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
    final isPlaying = ref.watch(
      currentMusicProvider.select(
        (current) => current?.identityKey == song.identityKey,
      ),
    );
    final accentText = AppColors.accentTextOf(context);
    final subtitleParts = <String>[
      if (song.singer.trim().isNotEmpty) song.singer.trim(),
      if (song.album.trim().isNotEmpty) song.album.trim(),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassSurface(
        style: AppGlassStyle.regular,
        borderRadius: BorderRadius.circular(16),
        // 行背后是纯色页面底，模糊与实色完全相同；搜索结果动辄几十上百行，
        // 每行一次背景采样在滑动时是纯浪费。
        //
        // 必须用 solidBehind：只写 backdrop: false 挡不住虚化档——那一档开着
        //（出厂即开）时这些行又会长回来采样，滑动立刻变贵。
        backdrop: false,
        solidBehind: true,
        border: Border.fromBorderSide(
          AppGlass.hairline(context, emphasized: false),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: isPlaying
                      ? Icon(
                          Icons.play_arrow_rounded,
                          size: 22,
                          color: accentText,
                        )
                      : Text(
                          '${index + 1}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.secondaryText(context),
                            fontSize: 13,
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
                    children: [
                      Text(
                        song.name,
                        style: AppText.body(
                          isPlaying
                              ? accentText
                              : AppColors.onScaffold(context),
                        ).copyWith(
                          fontWeight: isPlaying
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitleParts.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitleParts.join(' · '),
                          style: AppText.caption(
                            AppColors.secondaryText(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                FavoriteButton(song: song, isFavorite: isFavorite),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
