import 'package:flutter/material.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/adaptive_song_list.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/koyze_song_tile.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import '../domain/nas_kind.dart';
import 'nas_provider.dart';

class NasPlaylistDetailScreen extends ConsumerWidget {
  const NasPlaylistDetailScreen({
    super.key,
    required this.kind,
    required this.playlistId,
    this.playlistName,
  });

  final NasKind kind;
  final String playlistId;
  final String? playlistName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = NasPlaylistSongsKey(kind, playlistId);
    final songsAsync = ref.watch(nasPlaylistSongsProvider(key));
    final favoriteSongs =
        ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    final title = playlistName?.trim().isNotEmpty == true
        ? playlistName!
        : S.of(context).nasPlaylistTitle(kind.title);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      extendBodyBehindAppBar: true,
      appBar: KoyzePageAppBar(
        title: title,
        actions: [
          songsAsync.maybeWhen(
            data: (songs) => songs.isEmpty
                ? const SizedBox.shrink()
                : FxIconButton(
                    tooltip: S.of(context).playAll,
                    icon: Icon(
                      Icons.play_circle_fill,
                      color: AppColors.accentOf(context),
                      size: 28,
                    ),
                    onPressed: () => _play(context, ref, songs, 0),
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: songsAsync.when(
        loading: () => ShellContentFrame(
          child: SingleChildScrollView(
            physics: const NeverScrollableScrollPhysics(),
            padding: koyzeAppBarContentPadding(context, extra: 8, bottom: 24),
            child: const KoyzeSongListSkeleton(showIndex: true),
          ),
        ),
        error: (error, _) => KoyzeAppBarBody(
          child: EmptyWidget(
            icon: Icons.error_outline_rounded,
            iconColor: AppColors.error,
            message: S.of(context).loadFailed,
            subtitle: '$error',
            actionText: S.of(context).retry,
            onAction: () => ref.invalidate(nasPlaylistSongsProvider(key)),
          ),
        ),
        data: (songs) {
          if (songs.isEmpty) {
            return KoyzeAppBarBody(
              child: EmptyWidget(
                icon: Icons.queue_music_rounded,
                message: S.of(context).playlistEmptyNas,
              ),
            );
          }
          return ShellContentFrame(
            child: AdaptiveSongList.builder(
              padding: koyzeAppBarContentPadding(
                context,
                extra: 8,
                horizontal: AppSpace.pageHorizontal,
                bottom: 32 + MediaQuery.paddingOf(context).bottom,
              ),
              landscapeItemExtent: AppSong.rowExtent + 2,
              itemCount: songs.length,
              itemBuilder: (context, index) {
                final song = songs[index];
                return KoyzeSongTile(
                  song: song,
                  index: index,
                  showAlbum: true,
                  showDuration: true,
                  margin: const EdgeInsets.only(bottom: 8),
                  onTap: () => _play(context, ref, songs, index),
                  trailing: FavoriteButton(
                    song: song,
                    isFavorite: isFavoriteMusic(song, favoriteSongs),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _play(
    BuildContext context,
    WidgetRef ref,
    List<MusicItem> songs,
    int index,
  ) async {
    try {
      await ref
          .read(playerServiceProvider)
          .playPlaylist(songs, index: index, manualPlayName: songs[index].name);
    } catch (error) {
      if (!context.mounted) return;
      showAppNotification(
        '${S.of(context).playFailed}: $error',
        type: AppNotificationType.error,
      );
    }
  }
}
