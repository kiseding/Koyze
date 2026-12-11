import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:koyze/l10n/app_strings.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../download/presentation/download_provider.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../domain/nas_library_groups.dart';
import 'nas_library_screen.dart';
import '../../../core/logging/app_log.dart';

/// 专辑 / 艺术家 / 文件夹的详情页。三者结构一样，只是标题和来源不同。
class NasCollectionScreen extends ConsumerWidget {
  const NasCollectionScreen({super.key, required this.collection});

  final NasCollection collection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = AppColors.onScaffold(context);
    final muted = AppColors.mutedText(context);
    final accent = AppColors.accentOf(context);
    final songs = collection.songs;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: KoyzePageAppBar(
        title: collection.title,
        actions: [
          FxIconButton(
            tooltip: S.of(context).downloadCollection,
            icon: Icon(Icons.download_outlined, color: on),
            onPressed: () => _downloadAll(context, ref, songs),
          ),
          FxIconButton(
            tooltip: S.of(context).playAll,
            icon: Icon(Icons.play_circle_fill, color: accent, size: 28),
            onPressed: songs.isEmpty ? null : () => _play(ref, songs, 0),
          ),
        ],
      ),
      extendBodyBehindAppBar: true,
      body: NasLibraryScrollView(
        semanticChildCount: songs.length,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: GlassSurface(
                style: AppGlassStyle.regular,
                backdrop: false,
                solidBehind: true,
                borderRadius: BorderRadius.circular(AppSpace.cardRadius),
                border: Border.fromBorderSide(
                  AppGlass.hairline(context, emphasized: false),
                ),
                child: SizedBox(
                  height: 72,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          foregroundDecoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.hairline(context),
                              width: 0.6,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: collection.artwork == null
                                ? ColoredBox(
                                    color: AppGlass.fill(
                                      context,
                                      style: AppGlassStyle.regular,
                                    ),
                                    child: Icon(
                                      Icons.album_outlined,
                                      color: muted,
                                      size: 26,
                                    ),
                                  )
                                : ArtworkImage(
                                    collection.artwork!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Icon(
                                      Icons.album_outlined,
                                      color: muted,
                                      size: 26,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                collection.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: on,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  if (collection.subtitle.trim().isNotEmpty)
                                    collection.subtitle,
                                  S.of(context).songCountValue(songs.length),
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 12.5,
                                  fontFeatures: AppText.tabular,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          NasSongSliver(
            padding: EdgeInsets.fromLTRB(
              AppSpace.pageHorizontal,
              0,
              AppSpace.pageHorizontal,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            songs: songs,
            onPlay: (index) => _play(ref, songs, index),
          ),
        ],
      ),
    );
  }

  Future<void> _play(WidgetRef ref, List<MusicItem> songs, int index) async {
    if (songs.isEmpty) return;
    try {
      await ref
          .read(playerServiceProvider)
          .playPlaylist(songs, index: index, manualPlayName: songs[index].name);
    } catch (error) {
      AppLog.instance.record('nas', 'collection load failed: $error', level: AppLogLevel.warning);
      // 播放失败由播放器自己提示。
    }
  }

  Future<void> _downloadAll(
    BuildContext context,
    WidgetRef ref,
    List<MusicItem> songs,
  ) async {
    if (songs.isEmpty) return;
    try {
      // 和单曲下载用同一档下载音质；NAS 侧再按服务器设置映射成码率上限。
      final quality = ref.read(downloadQualityProvider);
      await ref
          .read(downloadServiceProvider)
          .addTasks(songs, quality: audioQualityToken(quality));
      ref.read(downloadVersionProvider.notifier).state++;
      if (context.mounted) {
        showAppNotification(S.of(context).downloadQueued(songs.length));
      }
    } catch (error) {
      if (context.mounted) {
        showAppNotification(
          '${S.of(context).downloadFailed}: $error',
          type: AppNotificationType.error,
        );
      }
    }
  }
}
