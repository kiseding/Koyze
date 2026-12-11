import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/animations/micro_animations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../domain/duplicate_detector.dart';
import '../domain/playlist.dart';
import 'playlist_provider.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/loading_widget.dart';

class DuplicateScreen extends ConsumerStatefulWidget {
  const DuplicateScreen({super.key});

  @override
  ConsumerState<DuplicateScreen> createState() => _DuplicateScreenState();
}

class _DuplicateScreenState extends ConsumerState<DuplicateScreen> {
  bool _removing = false;

  /// `null` 表示还没用手动改过，沿用每组「推荐保留以外」的默认勾选。
  Set<String>? _userSelection;

  @override
  Widget build(BuildContext context) {
    final playlistsAsync = ref.watch(hydratedPlaylistsProvider);

    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // 列表可滚动到栏内部（栏高度不变），顶栏磨砂才可见。
        extendBodyBehindAppBar: true,
        appBar: KoyzePageAppBar(title: S.of(context).duplicateSongs),
        body: playlistsAsync.when(
          loading: () => ShellContentFrame(
            child: KoyzeSongListSkeleton(
              padding: koyzeAppBarContentPadding(context, extra: 8, bottom: 24),
            ),
          ),
          error: (_, __) => KoyzeAppBarBody(
            child: EmptyWidget(
              icon: Icons.error_outline_rounded,
              message: S.of(context).loadFailed,
            ),
          ),
          data: (playlists) {
            final groups = _detectGroups(playlists);
            if (groups.isEmpty) {
              return KoyzeAppBarBody(
                child: EmptyWidget(
                  icon: Icons.task_alt_rounded,
                  message: S.of(context).noDuplicateFavorites,
                ),
              );
            }
            final selected = _selectionFor(groups);
            return Column(
              children: [
                Expanded(
                  child: ShellContentFrame(
                    child: ListView.separated(
                      padding: koyzeAppBarContentPadding(
                        context,
                        extra: 8,
                        bottom: 20,
                      ),
                      itemCount: groups.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) =>
                          _buildGroup(context, groups[index], groups, selected),
                    ),
                  ),
                ),
                _buildBottomActionBar(context, groups, selected),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomActionBar(
    BuildContext context,
    List<DuplicateGroup> groups,
    Set<String> selected,
  ) {
    final accentText = AppColors.accentTextOf(context);
    return GlassSurface(
      style: AppGlassStyle.bar,
      border: Border(
        top: BorderSide(color: AppColors.hairline(context), width: 0.6),
      ),
      child: SafeArea(
        top: false,
        child: ShellContentFrame(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                if (_userSelection != null) ...[
                  TextButton(
                    onPressed: _removing
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            setState(() => _userSelection = null);
                          },
                    style: TextButton.styleFrom(
                      foregroundColor: accentText,
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: Text(
                      S.of(context).selectRecommended,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _removing || selected.isEmpty
                        ? null
                        : () => _removeSongIds(selected.toList(growable: false)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text(
                      _removing
                          ? S.of(context).working
                          : S.of(context).removeSelected,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 重复检测仅针对收藏列表。
  List<DuplicateGroup> _detectGroups(List<Playlist> playlists) {
    final favorites = playlists.where((p) => p.id == 'favorites').toList();
    final songs = favorites.isEmpty
        ? const <MusicItem>[]
        : favorites.first.songs;
    final ids = songs.map((s) => s.identityKey).toSet();
    return DuplicateDetector(songs: songs, favoriteIds: ids).detect();
  }

  Set<String> _selectionFor(List<DuplicateGroup> groups) {
    if (_userSelection != null) return _userSelection!;
    return {
      for (final group in groups)
        for (final song in group.redundantSongs) song.identityKey,
    };
  }

  Widget _buildGroup(
    BuildContext context,
    DuplicateGroup group,
    List<DuplicateGroup> groups,
    Set<String> selected,
  ) {
    final groupSelected = [
      for (final song in group.songs)
        if (selected.contains(song.identityKey)) song.identityKey,
    ];
    return GlassSurface(
      style: AppGlassStyle.regular,
      solidBehind: true,
      borderRadius: BorderRadius.circular(18),
      border: Border.fromBorderSide(
        AppGlass.hairline(context, emphasized: false),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.cardTitle(AppColors.onScaffold(context)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      S.of(context).duplicateGroup(group.artist, group.count),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.mutedText(context),
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                  ],
                ),
              ),
              FxIconButton(
                tooltip: S.of(context).play,
                icon: Icon(
                  Icons.play_arrow_rounded,
                  size: 22,
                  color: AppColors.accentTextOf(context),
                ),
                onPressed: () => ref
                    .read(playerServiceProvider)
                    .playPlaylist(
                      group.songs,
                      index: 0,
                      manualPlayName: group.songs.first.name,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(
            height: 1,
            thickness: 0.6,
            color: AppColors.hairline(context),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final size = MediaQuery.sizeOf(context);
              final landscape = size.width > size.height;
              final itemWidth = landscape
                  ? (constraints.maxWidth - 8) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: landscape ? 8 : 0,
                children: [
                  for (final song in group.songs)
                    SizedBox(
                      width: itemWidth,
                      child: _buildSongRow(
                        context,
                        group,
                        song,
                        groups,
                        selected,
                      ),
                    ),
                ],
              );
            },
          ),
          if (groupSelected.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _removing
                    ? null
                    : () => _removeSongIds(groupSelected),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.error,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: Text(
                  _removing
                      ? S.of(context).working
                      : S.of(context).removeGroupSelected,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSongRow(
    BuildContext context,
    DuplicateGroup group,
    MusicItem song,
    List<DuplicateGroup> groups,
    Set<String> selected,
  ) {
    final isBest = song.identityKey == group.bestSong.identityKey;
    final isSelected = selected.contains(song.identityKey);
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _removing ? null : () => _toggleSelected(song, groups),
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(
              children: [
                Checkbox(
                  value: isSelected,
                  activeColor: accent,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  onChanged: _removing
                      ? null
                      : (_) => _toggleSelected(song, groups),
                ),
                AnimatedIconSwitch(
                  icon: isBest ? Icons.star_rounded : Icons.music_note_rounded,
                  keyValue: isBest
                      ? Icons.star_rounded
                      : Icons.music_note_rounded,
                  size: 18,
                  color: isBest ? accentText : AppColors.mutedText(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _songLabel(song),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: isBest ? FontWeight.w600 : FontWeight.w400,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                ),
                if (isBest) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      S.of(context).keepSuggested,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: accentText,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _songLabel(MusicItem song) {
    final platform = song.platform.toUpperCase();
    return '${song.name} · $platform'
        '${(song.lyricsUrl?.isNotEmpty ?? false) ? S.of(context).hasLyricsMark : ''}';
  }

  void _toggleSelected(MusicItem song, List<DuplicateGroup> groups) {
    HapticFeedback.selectionClick();
    setState(() {
      final next = {..._selectionFor(groups)};
      if (!next.add(song.identityKey)) {
        next.remove(song.identityKey);
      }
      _userSelection = next;
    });
  }

  Future<void> _removeSongIds(List<String> songIds) async {
    if (songIds.isEmpty) return;
    setState(() => _removing = true);
    try {
      final service = ref.read(playlistServiceProvider);
      final removed = await service.removeSongsFromPlaylist(
        'favorites',
        songIds,
      );
      if (!mounted) return;
      setState(() {
        final leftover = _userSelection;
        if (leftover != null) {
          leftover.removeAll(songIds);
          if (leftover.isEmpty) _userSelection = null;
        }
      });
      showAppNotification(
        S.of(context).removedDuplicates(removed),
        type: AppNotificationType.success,
      );
    } catch (e) {
      if (!mounted) return;
      showAppNotification(
        '${S.of(context).removeFailed}: $e',
        type: AppNotificationType.error,
      );
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }
}
