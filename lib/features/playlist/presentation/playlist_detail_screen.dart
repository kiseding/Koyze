import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../l10n/app_strings.dart';
import '../../../core/animations/micro_animations.dart';
import '../../../core/motion/motion_tokens.dart';
import '../../../core/pagination/page_range.dart';
import '../../../core/platform/save_file_target.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/koyze_song_tile.dart';
import '../../../core/widgets/koyze_swipe_action_tile.dart';
import '../../../core/widgets/song_artwork.dart';
import '../../../core/widgets/auto_text_input.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/adaptive_song_list.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/landscape_split_pane.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/page_navigation_bar.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../data/playlist_repository.dart';
import '../domain/playlist.dart';
import '../domain/m3u_playlist.dart';
import 'playlist_hero_header.dart';
import 'playlist_occurrence.dart';
import 'playlist_provider.dart';
import '../../download/presentation/download_provider.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/koyze_menu.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/core/widgets/koyze_modal.dart';

final localArtworkPromptStorageProvider = Provider<Future<StorageService>>(
  (ref) => StorageService.instance,
);

class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    this.focusSongId,
  });

  final String playlistId;
  final String? focusSongId;

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  bool _isEditing = false;
  final List<PlaylistSongOccurrence> _reorderedSongs = [];
  String? _reorderedPlaylistId;
  final ScrollController _scrollController = ScrollController();
  final KoyzeSwipeController _swipeController = KoyzeSwipeController();
  bool _initialFocusStarted = false;
  int? _pendingCenteredSongIndex;
  int? _pendingPageScrollReset;
  int _lastListColumns = 1;
  int _pageIndex = 0;
  final Set<String> _selectedFavoriteIds = {};
  bool _selectionBusy = false;
  bool _localArtworkPromptCheckStarted = false;
  bool _localArtworkPromptShown = false;

  static const _localArtworkPromptDismissedKey =
      'local_music_artwork_prompt_dismissed';

  @override
  void didUpdateWidget(covariant PlaylistDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlistId != widget.playlistId) {
      _selectedFavoriteIds.clear();
      _swipeController.close();
    }
  }

  @override
  void dispose() {
    _swipeController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Playlist? _resolvePlaylist() {
    ref.watch(playlistRevisionProvider);
    return ref.watch(playlistServiceProvider).getPlaylist(widget.playlistId);
  }

  void _syncReorderedSongs(Playlist playlist, {bool force = false}) {
    if (!force &&
        _isEditing &&
        _reorderedPlaylistId == playlist.id &&
        _reorderedSongs.isNotEmpty) {
      return;
    }
    _reorderedPlaylistId = playlist.id;
    _reorderedSongs
      ..clear()
      ..addAll(buildPlaylistOccurrences(playlist.id, playlist.songs));
  }

  void _prepareInitialFocus(Playlist playlist, dynamic playerService) {
    if (_initialFocusStarted) return;
    _initialFocusStarted = true;

    final focusId = widget.focusSongId;
    if (focusId != null) {
      final index = playlist.songs.indexWhere((song) => song.id == focusId);
      if (index >= 0) {
        _setInitialFocusIndex(index);
      } else if (playlist.songCount > 0) {
        _loadFocusPage(playlist, focusId);
      }
      return;
    }

    if (playerService.currentLazyPlaylistId != playlist.id) return;
    final index = playerService.mediaItem?.extras?['_lazyPlaylistIndex'];
    if (index is int && index >= 0 && index < playlist.songCount) {
      _setInitialFocusIndex(index);
    }
  }

  void _setInitialFocusIndex(int index) {
    _pageIndex = PageRange.pageForItem(index: index);
    _pendingCenteredSongIndex = index;
  }

  Future<void> _loadFocusPage(Playlist playlist, String focusId) async {
    try {
      final songs = await ref
          .read(playlistServiceProvider)
          .getAllSongs(playlist.id);
      final index = songs.indexWhere((song) => song.id == focusId);
      if (!mounted || index < 0) return;
      setState(() => _setInitialFocusIndex(index));
    } catch (error) {
      if (mounted) _showMutationError(S.of(context).locateFailed, error);
    }
  }

  void _centerInitialSong(PageRange range) {
    final pageToReset = _pendingPageScrollReset;
    if (pageToReset == range.pageIndex && _scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.jumpTo(0);
        _pendingPageScrollReset = null;
      });
      return;
    }

    final index = _pendingCenteredSongIndex;
    if (index == null ||
        PageRange.pageForItem(index: index) != range.pageIndex) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final columns = _lastListColumns.clamp(1, 3);
      final itemExtent = columns > 1 ? AppSong.rowExtent + 12 : AppSong.rowExtent;
      final position = _scrollController.position;
      final row = (index % PageRange.defaultPageSize) ~/ columns;
      final itemTop = row * itemExtent;
      final offset = (itemTop - (position.viewportDimension - itemExtent) / 2)
          .clamp(0.0, position.maxScrollExtent);
      _scrollController.jumpTo(offset);
      _pendingCenteredSongIndex = null;
    });
  }

  /// 列表顶部要让出的高度。
  ///
  /// 所有歌单现在都开着 `extendBodyBehindAppBar`，列表从屏幕最顶开始画，
  /// 所以统一让出一个状态栏 + 工具栏。以前收藏 / 最近 / 本地这三个只让 4pt
  /// （它们那时没有磨砂栏、body 也不延伸到栏下），现在并入同一套。
  double _listTopInset(BuildContext context) {
    return koyzeAppBarExtent(context);
  }

  PageRange _pageRangeFor(int itemCount) {
    return PageRange(itemCount: itemCount, pageIndex: _pageIndex);
  }

  void _setPage(int pageIndex, int itemCount) {
    final targetPage = PageRange(
      itemCount: itemCount,
      pageIndex: pageIndex,
    ).pageIndex;
    setState(() {
      _pendingCenteredSongIndex = null;
      _pendingPageScrollReset = targetPage;
      _selectedFavoriteIds.clear();
      _swipeController.close();
      _pageIndex = PageRange(
        itemCount: itemCount,
        pageIndex: pageIndex,
      ).pageIndex;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    });
  }

  void _checkLocalArtworkCoverage(Playlist playlist) {
    if (playlist.id != 'local' ||
        playlist.songCount == 0 ||
        _localArtworkPromptCheckStarted) {
      return;
    }
    _localArtworkPromptCheckStarted = true;
    unawaited(_maybeShowLocalArtworkPrompt(playlist));
  }

  Future<void> _maybeShowLocalArtworkPrompt(Playlist playlist) async {
    try {
      final storage = await ref.read(localArtworkPromptStorageProvider);
      if (!mounted ||
          storage.getBool(_localArtworkPromptDismissedKey) == true) {
        return;
      }

      final songs = await ref
          .read(playlistServiceProvider)
          .getAllSongs(playlist.id);
      if (!mounted || songs.isEmpty) return;
      final missingArtwork = songs
          .where((song) => song.artwork?.trim().isNotEmpty != true)
          .length;
      if (missingArtwork * 10 < songs.length * 3 || _localArtworkPromptShown) {
        return;
      }

      _localArtworkPromptShown = true;
      final action = await showKoyzeDialog<String>(
        context: context,
        builder: (dialogContext) => KoyzeDialog(
          icon: const Icon(Icons.image_search_outlined),
          title: Text(S.of(dialogContext).localArtworkMissingTitle),
          content: Text(S.of(dialogContext).localArtworkMissingBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'dismiss'),
              child: Text(S.of(dialogContext).dontRemindAgain),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'open'),
              child: Text(S.of(dialogContext).goToLocalMusic),
            ),
          ],
        ),
      );

      if (!mounted) return;
      if (action == 'dismiss') {
        await storage.setBool(_localArtworkPromptDismissedKey, true);
      } else if (action == 'open') {
        await context.push('/local-music');
      }
    } catch (error) {
      if (mounted) _showMutationError(S.of(context).loadSongsFailed, error);
    }
  }

  Widget _buildPageNavigation(PageRange range) {
    return PageNavigationBar(
      pageIndex: range.pageIndex,
      pageCount: range.pageCount,
      onPageChanged: (pageIndex) => _setPage(pageIndex, range.itemCount),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playlist = _resolvePlaylist();
    final playerService = ref.watch(playerServiceProvider);
    final focusId = widget.focusSongId;

    if (playlist == null) {
      return Container(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: KoyzePageAppBar(title: S.of(context).playlists),
          body: Center(
            child: Text(
              S.of(context).playlistMissing,
              style: TextStyle(color: AppColors.mutedText(context)),
            ),
          ),
        ),
      );
    }

    if (_reorderedPlaylistId != playlist.id) {
      _syncReorderedSongs(playlist, force: true);
    }
    _prepareInitialFocus(playlist, playerService);
    _checkLocalArtworkCoverage(playlist);
    final range = _pageRangeFor(playlist.songCount);
    final isFavorites = playlist.id == 'favorites';
    final isSelectionMode = isFavorites && _selectedFavoriteIds.isNotEmpty;
    final songsRequest = PlaylistSongsPageRequest(
      playlistId: playlist.id,
      pageIndex: range.pageIndex,
    );
    // 先要同步页：列表必须和页面一起出现在第一帧，不能等异步 provider
    // 补上来——那一下会落在入场动画放到一半的位置，看起来就是卡一下。
    final cachedSongsPage = !_isEditing && playlist.songCount > 0
        ? ref.watch(playlistSongsPageCacheProvider(songsRequest))
        : null;
    final songsPage = !_isEditing && playlist.songCount > 0
        ? cachedSongsPage != null
              ? AsyncData(cachedSongsPage)
              : ref.watch(playlistSongsPageProvider(songsRequest))
        : null;
    final optimisticFavorites = isFavorites
        ? ref.watch(optimisticFavoritePageProvider)
        : null;
    final visibleSongsPage = songsPage == null || optimisticFavorites == null
        ? songsPage
        : AsyncData(
            PlaylistSongPage(
              total: optimisticFavorites.total,
              offset:
                  songsPage.valueOrNull?.offset ?? optimisticFavorites.offset,
              songs: [
                for (final song
                    in songsPage.valueOrNull?.songs ?? const <MusicItem>[])
                  if (optimisticFavorites.songs.any(
                    (item) => item.isSameCatalogTrack(song),
                  ))
                    song,
              ],
            ),
          );
    final currentPageSongs =
        visibleSongsPage?.valueOrNull?.songs ?? const <MusicItem>[];
    final currentPageIds = currentPageSongs
        .map((song) => song.identityKey)
        .toSet();
    final isAllFavoritesSelected =
        isSelectionMode &&
        currentPageIds.isNotEmpty &&
        currentPageIds.every(_selectedFavoriteIds.contains);

    return PopScope(
      canPop: !isSelectionMode && !_isEditing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (isSelectionMode) {
          setState(_selectedFavoriteIds.clear);
        } else if (_isEditing) {
          setState(() {
            _isEditing = false;
            _syncReorderedSongs(playlist, force: true);
          });
        }
      },
      child: Container(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Scaffold(
        backgroundColor: Colors.transparent,
        // 所有歌单（含收藏 / 最近播放 / 本地音乐）列表都滚进磨砂顶栏。
        //
        // 这三个系统列表早先被单独排除在外：顶栏不铺磨砂、body 也不延伸到
        // 栏下，整页是一块实心底色。当时这么写是为了「系统列表看着更稳」，
        // 代价是它们成为全 App 唯一不吃「虚化」档的标题栏——滑杆拖到 100%
        // 这三个页面毫无变化。统一之后每个页面的顶部都是同一块材质。
        extendBodyBehindAppBar: true,
        appBar: KoyzePageAppBar(
          // 只能放一个按钮：AppBar 把 leading 约束成 56pt 宽，塞两个 48pt 的
          // 图标按钮时第二个会溢出到标题上——画得出来，但点击落在盒子外，
          // 命中不了。多出来的动作一律进 actions。
          leading: FxIconButton(
            tooltip: isSelectionMode
                ? S.of(context).exitMultiSelect
                : _isEditing
                ? S.of(context).cancelEdit
                : S.of(context).back,
            icon: AnimatedIconSwitch(
              icon: isSelectionMode
                  ? Icons.close
                  : _isEditing
                  ? Icons.close
                  : Icons.arrow_back,
              keyValue: isSelectionMode
                  ? Icons.close
                  : _isEditing
                  ? Icons.close
                  : Icons.arrow_back,
              color: AppColors.onScaffold(context),
            ),
            onPressed: () {
              if (isSelectionMode) {
                setState(_selectedFavoriteIds.clear);
              } else if (_isEditing) {
                setState(() {
                  _isEditing = false;
                  _syncReorderedSongs(playlist, force: true);
                });
              } else {
                Navigator.pop(context);
              }
            },
          ),
          title: isSelectionMode
              ? S.of(context).selectedCount(_selectedFavoriteIds.length)
              : _isEditing
              ? S.of(context).editPlaylist
              : S
                    .of(context)
                    .playlistTitleCount(
                      S
                          .of(context)
                          .builtinPlaylistName(playlist.id, playlist.name),
                      playlist.songCount,
                    ),
          actions: [
            if (isSelectionMode) ...[
              FxIconButton(
                tooltip: isAllFavoritesSelected
                    ? S.of(context).deselectAll
                    : S.of(context).selectAll,
                onPressed: _selectionBusy || currentPageSongs.isEmpty
                    ? null
                    : () => _toggleAllFavoriteSelection(
                        currentPageSongs,
                        allSelected: isAllFavoritesSelected,
                      ),
                icon: Icon(
                  isAllFavoritesSelected ? Icons.deselect : Icons.select_all,
                  color: AppColors.accentOf(context),
                ),
              ),
              FxIconButton(
                tooltip: S.of(context).downloadSelected,
                onPressed: _selectionBusy
                    ? null
                    : () => _downloadSelectedFavorites(playlist),
                icon: Icon(
                  Icons.download_outlined,
                  color: AppColors.accentOf(context),
                ),
              ),
              _BatchUnfavoriteButton(
                count: _selectedFavoriteIds.length,
                busy: _selectionBusy,
                onPressed: () => _removeSelectedFavorites(playlist),
              ),
            ] else if (!_isEditing && !isFavorites && playlist.songCount > 0)
              // 收藏页不再放右上角播放键：「播放全部」在三点菜单里已经有一项，
              // 两个入口做同一件事只会让这一行挤成图标走廊。普通歌单页保留，
              // 因为那里的常用操作不该埋在二级菜单里。
              FxIconButton(
                tooltip: S.of(context).playAll,
                onPressed: () => _playSong(playerService, playlist, 0),
                icon: Icon(
                  Icons.play_circle_fill,
                  color: AppColors.accentOf(context),
                  size: 28,
                ),
              ),
            if (!isSelectionMode && _isEditing)
              TextButton(
                onPressed: () async {
                  try {
                    await ref
                        .read(playlistServiceProvider)
                        .updatePlaylist(
                          id: playlist.id,
                          songs: _reorderedSongs
                              .map((entry) => entry.song)
                              .toList(),
                        );
                    if (mounted) setState(() => _isEditing = false);
                  } catch (error) {
                    if (!context.mounted) return;
                    _showMutationError(S.of(context).saveFailed, error);
                  }
                },
                child: Text(
                  S.of(context).save,
                  style: TextStyle(color: AppColors.accentOf(context)),
                ),
              )
            else if (!isSelectionMode)
              KoyzePopupMenuButton<String>(
                tooltip: S.of(context).more,
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: AppColors.onScaffold(context),
                ),
                color: AppColors.dialogBg(context),
                onSelected: (value) async {
                  try {
                    switch (value) {
                      case 'play_all':
                        if (playlist.songCount > 0) {
                          await _playSong(playerService, playlist, 0);
                        }
                      case 'favorite_all':
                        final added = await ref
                            .read(playlistServiceProvider)
                            .addAllSongsToFavorites(playlist.id);
                        if (context.mounted) {
                          showAppNotification(
                            added > 0
                                ? S.of(context).favoritedSongs(added)
                                : S.of(context).alreadyFavorited,
                            type: AppNotificationType.success,
                          );
                        }
                      case 'duplicates':
                        await context.push('/duplicates');
                      case 'clear_favorites':
                        await _showClearFavoritesDialog(context, ref, playlist);
                      case 'edit':
                        _showEditDialog(context, ref, playlist);
                      case 'sort_name':
                        await ref
                            .read(playlistServiceProvider)
                            .sortSongsByName(playlist.id);
                        if (!mounted) return;
                        setState(() {
                          final latest = ref
                              .read(playlistServiceProvider)
                              .getPlaylist(playlist.id);
                          if (latest != null) {
                            _syncReorderedSongs(latest, force: true);
                          }
                        });
                      case 'sort_artist':
                        await ref
                            .read(playlistServiceProvider)
                            .sortSongsByArtist(playlist.id);
                        if (!mounted) return;
                        setState(() {
                          final latest = ref
                              .read(playlistServiceProvider)
                              .getPlaylist(playlist.id);
                          if (latest != null) {
                            _syncReorderedSongs(latest, force: true);
                          }
                        });
                      case 'sort_duration':
                        await ref
                            .read(playlistServiceProvider)
                            .sortSongsByDuration(playlist.id);
                        if (!mounted) return;
                        setState(() {
                          final latest = ref
                              .read(playlistServiceProvider)
                              .getPlaylist(playlist.id);
                          if (latest != null) {
                            _syncReorderedSongs(latest, force: true);
                          }
                        });
                      case 'reorder':
                        final songs = await ref
                            .read(playlistServiceProvider)
                            .getAllSongs(playlist.id);
                        if (!mounted) return;
                        setState(() {
                          _isEditing = true;
                          _syncReorderedSongs(
                            playlist.copyWith(songs: songs),
                            force: true,
                          );
                        });
                      case 'export_m3u':
                        await _exportM3u(context, ref, playlist);
                      case 'delete':
                        _showDeleteDialog(context, ref, playlist);
                    }
                  } catch (error) {
                    if (!context.mounted) return;
                    _showMutationError(S.of(context).actionFailedShort, error);
                  }
                },
                itemBuilder: (context) {
                  final on = AppColors.onScaffold(context);
                  return [
                    PopupMenuItem(
                      value: 'play_all',
                      child: Text(
                        S.of(context).playAll,
                        style: TextStyle(color: on),
                      ),
                    ),
                    if (playlist.id == 'local')
                      PopupMenuItem(
                        value: 'favorite_all',
                        child: Text(
                          S.of(context).favoriteAll,
                          style: TextStyle(color: on),
                        ),
                      ),
                    if (playlist.id != 'recent')
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(
                          S.of(context).editInfo,
                          style: TextStyle(color: on),
                        ),
                      ),
                    PopupMenuItem(
                      value: 'reorder',
                      child: Text(
                        S.of(context).manualSort,
                        style: TextStyle(color: on),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'sort_name',
                      child: Text(
                        S.of(context).sortByTitle,
                        style: TextStyle(color: on),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'sort_artist',
                      child: Text(
                        S.of(context).sortByArtist,
                        style: TextStyle(color: on),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'sort_duration',
                      child: Text(
                        S.of(context).sortByDuration,
                        style: TextStyle(color: on),
                      ),
                    ),
                    if (playlist.id != 'favorites' &&
                        playlist.id != 'recent' &&
                        playlist.id != 'local')
                      PopupMenuItem(
                        value: 'export_m3u',
                        child: Text(
                          S.of(context).exportM3u,
                          style: TextStyle(color: on),
                        ),
                      ),
                    if (playlist.id != 'favorites' &&
                        playlist.id != 'recent' &&
                        playlist.id != 'local')
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          S.of(context).deletePlaylist,
                          style: TextStyle(color: on),
                        ),
                      ),
                    if (playlist.id == 'favorites')
                      PopupMenuItem(
                        value: 'duplicates',
                        child: Text(
                          S.of(context).duplicateSongs,
                          style: TextStyle(color: on),
                        ),
                      ),
                    if (playlist.id == 'favorites' && playlist.songCount > 0)
                      PopupMenuItem(
                        value: 'clear_favorites',
                        child: Text(
                          S.of(context).clearFavorites,
                          style: const TextStyle(color: AppColors.error),
                        ),
                      ),
                  ];
                },
              ),
          ],
        ),
        body: playlist.songCount == 0
            ? playlist.id == 'local'
                  ? EmptyWidget(
                      icon: Icons.folder_open_rounded,
                      iconColor: const Color(0xFFAF6BFF),
                      message: S.of(context).localMusic,
                      subtitle: S.of(context).chooseFolderToScan,
                      actionText: S.of(context).addLocalMusicFolder,
                      onAction: () => context.push('/local-music'),
                    )
                  : EmptyWidget(
                      icon: playlist.id == 'favorites'
                          ? Icons.favorite_rounded
                          : playlist.id == 'recent'
                          ? Icons.history_rounded
                          : Icons.queue_music_rounded,
                      iconColor: playlist.id == 'favorites'
                          ? const Color(0xFFFF453A)
                          : playlist.id == 'recent'
                          ? const Color(0xFF3E8BFF)
                          : null,
                      message: S.of(context).noSongs,
                    )
            : _isEditing
            ? _buildEditableList(playlist)
            : visibleSongsPage!.when(
                skipLoadingOnRefresh: true,
                data: (page) => _buildNormalList(
                  playerService,
                  playlist,
                  page.songs,
                  range,
                  focusId,
                  isFavorites: isFavorites,
                  isSelectionMode: isSelectionMode,
                ),
                loading: () => _buildPageLoading(range),
                error: (error, _) => Center(
                  child: Text('${S.of(context).loadSongsFailed}: $error'),
                ),
              ),
      ),
    ),
    );
  }

  Widget _buildEditableList(Playlist playlist) {
    final range = _pageRangeFor(_reorderedSongs.length);
    final songs = pageSlice(_reorderedSongs, range);
    // 列表可滚动到栏内部；顶部/底部预留栏空间，避免内容被栏遮挡。
    final topInset = _listTopInset(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Stack(
      children: [
        Positioned.fill(
          child: ShellContentFrame(
            child: ReorderableListView.builder(
            itemCount: songs.length,
            padding: EdgeInsets.only(
              top: topInset,
              // 页码栏是悬浮控件，列表继续延伸到屏幕底部；
              // 不再按页码栏整块高度扣除，避免胶囊下方出现空白。
              bottom:
                  bottomInset +
                  (range.pageCount > 1
                      ? PageNavigationBar.listBottomPadding
                      : 0),
            ),
            onReorderItem: (oldIndex, newIndex) {
              setState(() {
                final item = _reorderedSongs.removeAt(range.start + oldIndex);
                _reorderedSongs.insert(range.start + newIndex, item);
              });
            },
            itemBuilder: (context, index) {
              final entry = songs[index];
              final song = entry.song;
              return Padding(
                key: ValueKey(entry.key),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.pageHorizontal,
                  vertical: 4,
                ),
                child: GlassSurface(
                  style: AppGlassStyle.regular,
                  backdrop: false,
                  solidBehind: true,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.fromBorderSide(
                    AppGlass.hairline(context, emphasized: false),
                  ),
                  child: ListTile(
                    minTileHeight: 62,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    leading: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.drag_handle_rounded,
                          color: AppColors.mutedText(context),
                        ),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 28,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${range.start + index + 1}',
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.mutedText(context),
                                  fontFeatures: AppText.tabular,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppSong.coverRadius,
                          ),
                          child: SizedBox(
                            width: AppSong.coverExtent,
                            height: AppSong.coverExtent,
                            child: SongArtwork(
                              song,
                              width: AppSong.coverExtent,
                              height: AppSong.coverExtent,
                              cacheWidth: 96,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ],
                    ),
                    title: KoyzeCoverAlignedText(
                      title: Text(
                        song.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textHeightBehavior: koyzeFlushTextHeightBehavior,
                        style: TextStyle(
                          color: AppColors.onScaffold(context),
                          fontSize: 14.5,
                          height: 1.18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        song.singer,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textHeightBehavior: koyzeFlushTextHeightBehavior,
                        style: TextStyle(
                          color: AppColors.mutedText(context),
                          fontSize: 12,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _buildPageNavigation(range),
        ),
      ],
    );
  }

  Widget _buildNormalList(
    dynamic playerService,
    Playlist playlist,
    List<MusicItem> songs,
    PageRange range,
    String? focusId, {
    required bool isFavorites,
    required bool isSelectionMode,
  }) {
    _centerInitialSong(range);
    // 页面级一次性读取收藏集合，行内直接查 Set，避免滚动时每行创建异步查询。
    final favoriteSongs = isFavorites
        ? const <MusicItem>[]
        : ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    // 列表全屏可滚动到栏内部；顶部/底部预留栏空间，滚动时才进入渐变区。
    final topInset = _listTopInset(context);
    final showHero = !isFavorites;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final listBottomPad =
        bottomInset +
        (range.pageCount > 1 ? PageNavigationBar.listBottomPadding : 16);

    Widget buildSongList({
      required double top,
      required bool splitMode,
      required double listWidth,
    }) {
      final maxCols = splitMode ? 2 : null;
      final columns = AdaptiveSongList.columnCountFor(
        listWidth,
        maxColumns: maxCols,
      );
      _lastListColumns = columns;
      final multiCol = columns > 1;
      return NotificationListener<ScrollStartNotification>(
        onNotification: (_) {
          _swipeController.close();
          return false;
        },
        child: AdaptiveSongList.builder(
          key: PageStorageKey('playlist-${playlist.id}-${range.pageIndex}'),
          controller: _scrollController,
          itemExtent: AppSong.rowExtent,
          landscapeItemExtent: AppSong.rowExtent + 4,
          crossAxisSpacing: 12,
          mainAxisSpacing: 8,
          maxColumns: maxCols,
          itemCount: songs.length,
          padding: EdgeInsets.only(
            left: multiCol ? (splitMode ? 0 : AppSpace.pageHorizontal) : 0,
            right: multiCol ? AppSpace.pageHorizontal : 0,
            top: top,
            // 页码栏是悬浮控件，列表继续延伸到屏幕底部。
            bottom: listBottomPad,
          ),
          itemBuilder: (context, index) {
            final song = songs[index];
            final songIndex = range.start + index;
            final focused = focusId != null && song.id == focusId;
            final selected = _selectedFavoriteIds.contains(song.identityKey);
            return KoyzeSwipeActionTile(
              itemKey: '${playlist.id}:$songIndex:${song.identityKey}',
              controller: _swipeController,
              enabled: !isSelectionMode,
              margin: multiCol
                  ? EdgeInsets.zero
                  : EdgeInsets.fromLTRB(
                      splitMode ? 0 : AppSpace.pageHorizontal,
                      4,
                      AppSpace.pageHorizontal,
                      4,
                    ),
              actionLabel: S.of(context).remove,
              onAction: () => _removeSongFromPlaylist(playlist.id, songIndex),
              child: KoyzeSongTile(
                song: song,
                index: isSelectionMode ? null : songIndex,
                focused: focused,
                selected: selected,
                showAlbum: true,
                showDuration: !isSelectionMode,
                playFeedbackOnTap: !isSelectionMode,
                onLongPress: isFavorites
                    ? () => _toggleFavoriteSelection(song)
                    : null,
                onTap: isSelectionMode
                    ? () => _toggleFavoriteSelection(song)
                    : () => _playSong(playerService, playlist, songIndex),
                leadingOverride: isSelectionMode
                    ? SizedBox(
                        width: AppSong.coverExtent,
                        height: AppSong.coverExtent,
                        child: Center(
                          child: Checkbox(
                            value: selected,
                            activeColor: AppColors.accentOf(context),
                            onChanged: (_) => _toggleFavoriteSelection(song),
                          ),
                        ),
                      )
                    : null,
                // 所有歌单歌曲行统一去掉右侧三点菜单：右侧仅保留简洁的时长 + 收藏心形，
                // 需要从当前歌单移除歌曲时通过左滑手势露出红色「移除」操作。
                trailing: isSelectionMode
                    ? null
                    : FavoriteButton(
                        song: song,
                        isFavorite: isFavorites
                            ? true
                            : isFavoriteMusic(song, favoriteSongs),
                      ),
              ),
            );
          },
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: ShellContentFrame(
            maxWidth: 1180,
            child: RepaintBoundary(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final availableWidth = constraints.maxWidth;
                  final useSplit =
                      showHero && !isSelectionMode && availableWidth >= 640;
                  final compactBody = Column(
                    children: [
                      // 视觉锚点页头（封面拼贴 + 标题/元信息 + 播放全部/随机），
                      // 随滚动把自己收起。列表的 itemExtent 偏移体系不受影响。
                      // 收藏页不放页头：它的标题（收藏列表 (892)）和「播放全部」
                      // 已经在顶栏与三点菜单里，再来一块大封面 + 两枚播放按钮
                      // 就是同一件事说三遍；而且收藏页的主场是多选管理，不是
                      // 打开就播。所以页头只给普通歌单。
                      if (showHero)
                        PlaylistHeroHeader(
                          playlist: playlist,
                          songs: songs,
                          scrollController: _scrollController,
                          topInset: topInset,
                          enabled: !isSelectionMode,
                          onPlayAll: () =>
                              _playSong(playerService, playlist, 0),
                          onShuffle: () => _playShuffled(playerService, playlist),
                        ),
                      Expanded(
                        child: buildSongList(
                          // 有页头时，顶栏那一截由页头让出来，这里只留页头下的呼吸量；
                          // 没有页头（收藏页）时列表照旧从顶栏下缘开始，滚到栏背后。
                          top: showHero ? 8 : topInset,
                          splitMode: false,
                          listWidth: availableWidth,
                        ),
                      ),
                    ],
                  );
                  if (!useSplit) return compactBody;
                  const gap = 18.0;
                  final maxLeading = availableWidth >= 1200 ? 364.0 : 296.0;
                  final leadingWidth = (availableWidth * 0.30)
                      .clamp(224.0, maxLeading)
                      .toDouble();
                  final trailingWidth = math.max(
                    0.0,
                    availableWidth - leadingWidth - gap,
                  );
                  return LandscapeSplitPane(
                    breakpoint: 640,
                    leadingFraction: 0.30,
                    minLeadingWidth: 224,
                    maxLeadingWidth: maxLeading,
                    gap: gap,
                    leadingPadding: EdgeInsets.fromLTRB(
                      AppSpace.pageHorizontal,
                      topInset + 10,
                      0,
                      listBottomPad,
                    ),
                    leading: PlaylistHeroSidebar(
                      playlist: playlist,
                      songs: songs,
                      onPlayAll: () => _playSong(playerService, playlist, 0),
                      onShuffle: () => _playShuffled(playerService, playlist),
                    ),
                    trailing: buildSongList(
                      top: topInset + 6,
                      splitMode: true,
                      listWidth: trailingWidth,
                    ),
                    compact: compactBody,
                  );
                },
              ),
            ),
          ),
        ),
        // 底栏悬浮在列表之上（栏高度不变），列表可滚动到栏内部。
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _buildPageNavigation(range),
        ),
      ],
    );
  }

  Widget _buildPageLoading(PageRange range) {
    return Stack(
      children: [
        Positioned.fill(
          child: ShellContentFrame(
            maxWidth: 1180,
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              padding: koyzeAppBarContentPadding(context, extra: 12, bottom: 88),
              child: const KoyzeSongListSkeleton(showIndex: true),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _buildPageNavigation(range),
        ),
      ],
    );
  }

  void _toggleFavoriteSelection(MusicItem song) {
    _swipeController.close();
    setState(() {
      if (!_selectedFavoriteIds.add(song.identityKey)) {
        _selectedFavoriteIds.remove(song.identityKey);
      }
    });
  }

  Future<void> _removeSongFromPlaylist(
    String playlistId,
    int songIndex,
  ) async {
    try {
      await ref
          .read(playlistServiceProvider)
          .removeSongOccurrence(playlistId, songIndex);
    } catch (error) {
      if (!mounted) return;
      _showMutationError(S.of(context).removeFailed, error);
    }
  }

  void _toggleAllFavoriteSelection(
    List<MusicItem> currentPageSongs, {
    required bool allSelected,
  }) {
    if (_selectionBusy) return;
    if (allSelected) {
      final currentPageIds = currentPageSongs.map((song) => song.identityKey);
      setState(() => _selectedFavoriteIds.removeAll(currentPageIds));
      return;
    }

    setState(() {
      _selectedFavoriteIds
        ..clear()
        ..addAll(currentPageSongs.map((song) => song.identityKey));
    });
  }

  Future<List<MusicItem>> _selectedFavoriteSongs(Playlist playlist) async {
    final selectedIds = Set<String>.from(_selectedFavoriteIds);
    if (selectedIds.isEmpty) return const [];
    final songs = await ref
        .read(playlistServiceProvider)
        .getAllSongs(playlist.id);
    return songs
        .where((song) => selectedIds.contains(song.identityKey))
        .toList(growable: false);
  }

  Future<void> _downloadSelectedFavorites(Playlist playlist) async {
    if (_selectedFavoriteIds.isEmpty || _selectionBusy) return;
    setState(() => _selectionBusy = true);
    try {
      final songs = await _selectedFavoriteSongs(playlist);
      final download = ref.read(downloadSongProvider);
      for (final song in songs) {
        await download(song);
      }
      if (!mounted) return;
      showAppNotification(
        songs.isEmpty
            ? S.of(context).nothingSelectedToDownload
            : S.of(context).queuedDownloads(songs.length),
        type: songs.isEmpty
            ? AppNotificationType.info
            : AppNotificationType.success,
      );
    } catch (error) {
      _showMutationError(S.of(context).downloadFailed, error);
    } finally {
      if (mounted) setState(() => _selectionBusy = false);
    }
  }

  Future<void> _removeSelectedFavorites(Playlist playlist) async {
    if (_selectedFavoriteIds.isEmpty || _selectionBusy) return;
    final selectedIds = _selectedFavoriteIds.toList(growable: false);
    setState(() => _selectionBusy = true);
    try {
      final removed = await ref
          .read(playlistServiceProvider)
          .removeSongsFromPlaylist(playlist.id, selectedIds);
      if (!mounted) return;
      setState(() => _selectedFavoriteIds.removeAll(selectedIds));
      showAppNotification(
        removed > 0
            ? S.of(context).unfavoritedSongs(removed)
            : S.of(context).nothingSelectedToUnfavorite,
        type: removed > 0
            ? AppNotificationType.success
            : AppNotificationType.info,
      );
    } catch (error) {
      _showMutationError(S.of(context).unfavoriteFailed, error);
    } finally {
      if (mounted) setState(() => _selectionBusy = false);
    }
  }

  Future<void> _playSong(
    dynamic playerService,
    Playlist playlist,
    int index,
  ) async {
    try {
      if (playlist.songCount <= 0) return;
      await playerService.playPagedPlaylist(
        songCount: playlist.songCount,
        startIndex: index,
        playlistId: playlist.id,
        manual: true,
        loadPage: (offset, limit) async {
          final page = await ref
              .read(playlistServiceProvider)
              .getSongsPage(playlist.id, offset: offset, limit: limit);
          return page.songs;
        },
      );
    } catch (error) {
      // State.context 需用 State 自身的 mounted 守护（见 linter 说明）。
      if (!mounted) return;
      _showMutationError(S.of(context).loadSongsFailed, error);
    }
  }

  /// 随机播放：先切到 shuffle，再从随机一首起播。
  ///
  /// 不 shuffle 队列本身——`playPagedPlaylist` 按需拉页，队列是懒加载的，
  /// 交给播放器的 shuffle 模式更稳，也不会和分页冲突。
  Future<void> _playShuffled(dynamic playerService, Playlist playlist) async {
    if (playlist.songCount <= 0) return;
    playerService.setShuffleMode(true);
    playerService.setRepeatMode(AudioServiceRepeatMode.none);
    final start = math.Random().nextInt(playlist.songCount);
    await _playSong(playerService, playlist, start);
  }

  void _showEditDialog(BuildContext context, WidgetRef ref, Playlist playlist) {
    final nameController = TextEditingController(text: playlist.name);
    final descController = TextEditingController(
      text: playlist.description ?? '',
    );
    final nameFocus = FocusNode();
    final descFocus = FocusNode();
    var keyboardRequested = false;

    showKoyzeDialog(
      context: context,
      builder: (ctx) {
        if (!keyboardRequested) {
          keyboardRequested = true;
          requestTextInput(
            nameFocus,
            initialDelay: const Duration(milliseconds: 280),
            retryDelay: const Duration(milliseconds: 220),
          );
        }
        return KoyzeDialog(
          backgroundColor: AppColors.dialogBg(ctx),
          title: Text(
            S.of(context).editPlaylist,
            style: TextStyle(color: AppColors.onScaffold(ctx)),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                focusNode: nameFocus,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => descFocus.requestFocus(),
                style: TextStyle(color: AppColors.onScaffold(ctx)),
                decoration: InputDecoration(
                  hintText: S.of(context).playlistName,
                  hintStyle: TextStyle(color: AppColors.mutedText(ctx)),
                ),
              ),
              TextField(
                controller: descController,
                focusNode: descFocus,
                textInputAction: TextInputAction.done,
                style: TextStyle(color: AppColors.onScaffold(ctx)),
                decoration: InputDecoration(
                  hintText: S.of(context).descriptionLabel,
                  hintStyle: TextStyle(color: AppColors.mutedText(ctx)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                S.of(context).cancel,
                style: TextStyle(color: AppColors.mutedText(ctx)),
              ),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await ref
                      .read(playlistServiceProvider)
                      .updatePlaylist(
                        id: playlist.id,
                        name: nameController.text,
                        description: descController.text,
                      );
                } catch (error) {
                  if (context.mounted) {
                    _showMutationError(S.of(context).saveFailed, error);
                  }
                  return;
                }
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
              },
              child: Text(S.of(context).save),
            ),
          ],
        );
      },
    ).whenComplete(() {
      nameController.dispose();
      descController.dispose();
      nameFocus.dispose();
      descFocus.dispose();
    });
  }

  Future<void> _showClearFavoritesDialog(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final confirmed = await showKoyzeDialog<bool>(
      context: context,
      builder: (ctx) => KoyzeDialog(
        backgroundColor: AppColors.dialogBg(context),
        title: Text(
          S.of(context).clearFavoritesTitle,
          style: TextStyle(color: AppColors.onScaffold(context)),
        ),
        content: Text(
          S.of(context).clearFavoritesBody(playlist.songCount),
          style: TextStyle(color: AppColors.secondaryText(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              S.of(context).cancel,
              style: TextStyle(color: AppColors.mutedText(context)),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(S.of(context).confirmClear),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final playlistService = ref.read(playlistServiceProvider);
      final songs = await playlistService.getAllSongs('favorites');
      final removed = await playlistService.removeSongsFromPlaylist(
        'favorites',
        songs.map((song) => song.identityKey),
      );
      if (!mounted) return;
      setState(() {
        _pageIndex = 0;
        _pendingCenteredSongIndex = null;
        _syncReorderedSongs(
          playlist.copyWith(songs: const <MusicItem>[]),
          force: true,
        );
      });
      if (!context.mounted) return;
      showAppNotification(
        removed > 0
            ? S.of(context).unfavoritedSongs(removed)
            : S.of(context).favoritesAlreadyEmpty,
        type: AppNotificationType.success,
      );
    } catch (error) {
      if (!context.mounted) return;
      _showMutationError(S.of(context).unfavoriteFailed, error);
    }
  }

  /// 把歌单写成 M3U8 交给系统的「另存为」。
  ///
  /// 本地曲目导出真实文件路径（换到 foobar2000 / 车机都能直接用）；网络
  /// 曲目导出它当前的直链，虽然会过期，但至少保留了标题歌手，重新导入时
  /// 还能按名字匹配。
  Future<void> _exportM3u(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final s = S.of(context);
    final full =
        ref.read(playlistServiceProvider).getPlaylist(playlist.id) ?? playlist;
    if (full.songs.isEmpty) {
      showAppNotification(s.exportM3uEmpty, type: AppNotificationType.info);
      return;
    }
    final entries = <M3uEntry>[];
    for (final song in full.songs) {
      final filePath = song.meta?['filePath']?.toString();
      final location = (filePath != null && filePath.isNotEmpty)
          ? filePath
          : (song.url ?? '');
      if (location.isEmpty) continue;
      entries.add(
        M3uEntry(
          location: location,
          title: song.name,
          artist: song.singer,
          duration: song.duration,
        ),
      );
    }
    final bytes = Uint8List.fromList(utf8.encode(buildM3u(entries)));
    final fileName = '${_safeFileName(full.name)}.m3u8';
    try {
      final path = await FilePicker.saveFile(
        dialogTitle: s.exportM3u,
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['m3u8', 'm3u'],
        // 移动端（含鸿蒙）的 saveFile 由原生侧落盘，字节必须一起传；
        // 桌面端只返回路径，内容要自己写。判据见 save_file_target.dart。
        bytes: saveFileNeedsBytes ? bytes : null,
      );
      if (path == null) return;
      if (callerWritesSavedFile) {
        await File(path).writeAsBytes(bytes);
      }
      if (!context.mounted) return;
      showAppNotification(s.exportM3uSaved, type: AppNotificationType.success);
    } catch (error) {
      if (!context.mounted) return;
      showAppNotification(
        s.exportM3uFailed('$error'),
        type: AppNotificationType.error,
      );
    }
  }

  /// 去掉文件名里不能出现的字符。歌单名常带 `/` 和 `:`（「周杰伦: 精选」）。
  static String _safeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'playlist' : cleaned;
  }

  void _showDeleteDialog(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) {
    showKoyzeDialog(
      context: context,
      builder: (ctx) => KoyzeDialog(
        backgroundColor: AppColors.dialogBg(context),
        title: Text(
          S.of(context).deletePlaylist,
          style: TextStyle(color: AppColors.onScaffold(context)),
        ),
        content: Text(
          S.of(context).deletePlaylistConfirm(playlist.name),
          style: TextStyle(color: AppColors.secondaryText(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              S.of(context).cancel,
              style: TextStyle(color: AppColors.mutedText(context)),
            ),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await ref
                    .read(playlistServiceProvider)
                    .deletePlaylist(playlist.id);
              } catch (error) {
                if (context.mounted) {
                  _showMutationError(S.of(context).deleteFailed, error);
                }
                return;
              }
              if (!ctx.mounted || !context.mounted) return;
              Navigator.pop(ctx);
              Navigator.pop(context);
            },
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(S.of(context).delete),
          ),
        ],
      ),
    );
  }

  void _showMutationError(String action, Object error) {
    if (!mounted) return;
    showAppNotification('$action: $error', type: AppNotificationType.error);
  }
}

/// 批量取消收藏：选中模式下唯一一个「成批破坏性」动作。
///
/// 原来是一个和旁边「全选」「下载」长得一模一样的裸图标按钮——三个 48pt
/// 图标并排，只有图标形状和颜色不同，`favorite_border` 和
/// `download_outlined` 在深色小尺寸下几乎分不出来。这个动作一次会抹掉
/// 整批收藏、且不可撤销，辨识度必须最高。
///
/// 视觉上给它一个专属底座：error 色淡底 + 同色描边 + 实心心形，和旁边
/// 两个透明底的普通操作形成「实体按钮 vs 图标」的层级差；选中数量直接写
/// 在按钮里，点之前就知道会影响多少首。按压反馈用 Pressable，与 App
/// 其他主操作一致。
class _BatchUnfavoriteButton extends StatelessWidget {
  const _BatchUnfavoriteButton({
    required this.count,
    required this.busy,
    required this.onPressed,
  });

  /// 当前选中的歌曲数。0 表示还没选，按钮置灰不可点。
  final int count;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final enabled = count > 0 && !busy;
    // 置灰时不保留 error 色：一颗灰掉的红色按钮读起来像「出错了」，
    // 而这里只是「还没选东西」。降成 muted 才不会误判。
    final color = enabled ? AppColors.error : AppColors.mutedText(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Tooltip(
        message: s.unfavoriteSelected,
        child: Pressable(
          semanticLabel: s.unfavoriteSelected,
          onTap: enabled ? onPressed : null,
          scale: 0.95,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: motionDuration(context, MotionDuration.micro),
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: enabled ? 0.13 : 0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: color.withValues(alpha: enabled ? 0.55 : 0.22),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 实心而不是描边：空心的心形在这个尺寸下和旁边的图标混成一片。
                Icon(Icons.favorite, size: 15, color: color),
                if (count > 0) ...[
                  const SizedBox(width: 4),
                  Text(
                    '$count',
                    style: TextStyle(
                      color: color,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      // 数字等宽，选中数量在 9→10 跳动时按钮不会左右抖。
                      fontFeatures: const [FontFeature.tabularFigures()],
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
}
