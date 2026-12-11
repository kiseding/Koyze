import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../l10n/app_strings.dart';
import '../../local_music/presentation/local_music_provider.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import '../../stats/presentation/play_history_provider.dart';

/// 规则歌单依赖的本地歌曲，按「最近添加」排好序。
final _librarySongsProvider = FutureProvider<List<MusicItem>>((ref) async {
  final library = await ref.watch(localMusicLibraryProvider.future);
  await library.init();
  ref.watch(localMusicRevisionProvider);
  return library.songsByRecentlyAdded;
});

/// 智能歌单：不存歌单本体，每次打开按规则现算。
///
/// 存下来的规则歌单需要一套「什么时候重算」的机制（扫描后 / 听完一首后 /
/// 跨天后），每一处漏掉都会让用户看到过期的列表。现算没有这个问题，
/// 代价只是打开页面时读一次索引。
class SmartPlaylistsScreen extends ConsumerWidget {
  const SmartPlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final songsAsync = ref.watch(_librarySongsProvider);
    // 播放历史变化时要重算「最常播放 / 从未播放」。
    ref.watch(playHistoryRevisionProvider);
    final favorites =
        ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];

    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: KoyzePageAppBar(title: s.smartPlaylists),
        body: songsAsync.when(
          loading: () => _buildLoadingSkeleton(context),
          error: (error, _) => KoyzeAppBarBody(
            child: EmptyWidget(
              icon: Icons.error_outline_rounded,
              message: s.loadFailed,
              subtitle: '$error',
              actionText: s.retry,
              onAction: () => ref.invalidate(_librarySongsProvider),
            ),
          ),
          data: (songs) {
            final store = ref.read(playHistoryStoreProvider);
            final playCounts = <String, int>{};
            for (final entry in store.entries) {
              playCounts.update(
                entry.songId,
                (value) => value + 1,
                ifAbsent: () => 1,
              );
            }
            final played =
                songs.where((song) => playCounts.containsKey(song.id)).toList()
                  ..sort(
                    (a, b) => (playCounts[b.id] ?? 0).compareTo(
                      playCounts[a.id] ?? 0,
                    ),
                  );
            final neverPlayed = songs
                .where((song) => !playCounts.containsKey(song.id))
                .toList();
            final rules = <_SmartRule>[
              _SmartRule(
                icon: Icons.fiber_new_rounded,
                tone: const Color(0xFF3E8BFF),
                title: s.smartRecentlyAdded,
                subtitle: s.smartRecentlyAddedHint,
                songs: songs,
              ),
              _SmartRule(
                icon: Icons.whatshot_rounded,
                tone: const Color(0xFFFF9F2E),
                title: s.smartMostPlayed,
                subtitle: s.smartMostPlayedHint,
                songs: played,
              ),
              _SmartRule(
                icon: Icons.music_off_rounded,
                tone: const Color(0xFFAF6BFF),
                title: s.smartNeverPlayed,
                subtitle: s.smartNeverPlayedHint,
                songs: neverPlayed,
              ),
              _SmartRule(
                icon: Icons.favorite_rounded,
                tone: const Color(0xFFFF453A),
                title: s.favorites,
                subtitle: s.smartFavoritesHint,
                songs: favorites,
              ),
            ];
            return ShellContentFrame(
              child: ListView(
                // 这里必须走统一换算：body 内的 MediaQuery.padding.top 已经把
                // 60 点工具栏算进去了，再手动加一次 koyzeToolbarHeight，标题栏
                // 下面就会凭空多出一条空带。
                padding: koyzeAppBarContentPadding(
                  context,
                  extra: 8,
                  bottom: 32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  for (final rule in rules) ...[
                    _SmartRuleCard(rule: rule),
                    const SizedBox(height: AppSpace.cardGap),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLoadingSkeleton(BuildContext context) {
    final fill = AppColors.fill(context);
    return ShellContentFrame(
      child: KoyzeShimmer(
        child: ListView(
          padding: koyzeAppBarContentPadding(context, extra: 8, bottom: 32),
          children: [
            for (var i = 0; i < 4; i++) ...[
              Container(
                height: 82,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(AppSpace.cardRadius),
                ),
              ),
              const SizedBox(height: AppSpace.cardGap),
            ],
          ],
        ),
      ),
    );
  }
}

class _SmartRule {
  const _SmartRule({
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.songs,
  });

  final IconData icon;
  final Color tone;
  final String title;
  final String subtitle;
  final List<MusicItem> songs;
}

class _SmartRuleCard extends ConsumerWidget {
  const _SmartRuleCard({required this.rule});

  final _SmartRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final enabled = rule.songs.isNotEmpty;
    final isDark = AppColors.isDark(context);
    final iconFg = isDark
        ? rule.tone
        : Color.lerp(rule.tone, Colors.black, 0.14)!;
    return Opacity(
      opacity: enabled ? 1.0 : 0.62,
      child: GlassSurface(
        style: AppGlassStyle.regular,
        backdrop: false,
        solidBehind: true,
        borderRadius: BorderRadius.circular(AppSpace.cardRadius),
        border: Border.fromBorderSide(AppGlass.hairline(context)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppSpace.cardRadius),
            onTap: enabled
                ? () {
                    HapticFeedback.selectionClick();
                    ref
                        .read(playerServiceProvider)
                        .setQueue(
                          rule.songs,
                          startIndex: 0,
                          manualPlayName: rule.songs.first.name,
                        );
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: rule.tone.withValues(alpha: isDark ? 0.18 : 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(rule.icon, color: iconFg, size: 23),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                rule.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.cardTitle(
                                  AppColors.onScaffold(context),
                                ),
                              ),
                            ),
                            if (enabled) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.fill(context),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  s.smartSongCount(rule.songs.length),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.secondaryText(context),
                                    fontFeatures: AppText.tabular,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          enabled ? rule.subtitle : s.smartEmpty,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: AppColors.mutedText(context),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    Icons.play_circle_fill_rounded,
                    color: enabled
                        ? AppColors.accentOf(context)
                        : AppColors.mutedText(context).withValues(alpha: 0.45),
                    size: 32,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
