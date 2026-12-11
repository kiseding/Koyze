import 'package:flutter/material.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/adaptive_song_list.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/koyze_song_tile.dart';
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
                  landscapeItemExtent: AppSong.rowExtent + 2,
                  itemCount: _songs.length,
                  itemBuilder: (context, index) {
                    final song = _songs[index];
                    return KoyzeSongTile(
                      song: song,
                      index: index,
                      showAlbum: true,
                      margin: const EdgeInsets.only(bottom: 8),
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
                ),
        ),
      ),
    );
  }
}
