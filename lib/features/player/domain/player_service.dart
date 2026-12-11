import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import '../domain/music_item.dart';
import '../../../core/audio/audio_handler.dart';
import '../../../core/network/outbound_url.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/artwork_disk_cache.dart';
import 'lazy_playlist_order.dart';
import '../../../core/logging/app_log.dart';

/// 按平台配置补封面；返回 null 表示补不到，调用方沿用原样。
typedef ArtworkResolver = Future<String?> Function(MusicItem song);

class PlayerService {
  PlayerService({
    ArtworkDiskCache? artworkCache,
    this._isDisliked,
    this._artworkResolver,
  }) : _artworkCache = artworkCache ?? ArtworkDiskCache.instance;

  static const int dislikedRating = 0;

  final ArtworkDiskCache _artworkCache;
  final Future<bool> Function(MusicItem song)? _isDisliked;

  /// 歌曲本身没有封面时，按平台配置补一张。
  ///
  /// 搜索与榜单给的字段并不总是带封面：网易搜索只回 `album.picId`，拼不出
  /// 地址；酷狗给的是带 `{size}` 占位符的模板。没有这个钩子，这些歌在锁屏
  /// 和播放页上永远是空图。
  final ArtworkResolver? _artworkResolver;
  int _queueGeneration = 0;

  int beginQueueReplacement() => ++_queueGeneration;

  bool ownsQueueReplacement(int generation) => generation == _queueGeneration;

  /// 当前惰性分页歌单 ID；播放列表弹窗据此展示完整分页列表。
  String? currentLazyPlaylistId;

  /// 当前惰性分页歌单的总歌曲数。
  int currentLazyPlaylistSongCount = 0;

  /// 正在播放的榜单 ID（排行榜页播放时设置，其他播放入口清零），
  /// 用于榜单行"正在播放"高亮。
  String? nowPlayingLeaderboardId;

  PlaybackState get playbackState => audioHandler.playbackState.value;
  bool get isPlaying => audioHandler.playbackState.value.playing;
  MediaItem? get mediaItem => audioHandler.mediaItem.value;

  Future<void> setQueue(
    List<MusicItem> songs, {
    int startIndex = 0,
    String? manualPlayName,
    String? leaderboardId,
  }) async {
    await playPlaylist(
      songs,
      index: startIndex,
      manualPlayName: manualPlayName,
      leaderboardId: leaderboardId,
    );
  }

  /// Instant start: no await on artwork download.
  /// [manualPlayName] 非空时立即弹顶部通知（仅手动点击歌曲播放的场景，
  /// 自动切歌 / 会话恢复不传，避免误弹）。
  Future<void> playPlaylist(
    List<MusicItem> songs, {
    int index = 0,
    bool autoplay = true,
    bool userInitiated = true,
    String? manualPlayName,
    String? leaderboardId,
    int? queueGeneration,
  }) async {
    final generation = queueGeneration ?? beginQueueReplacement();
    if (!ownsQueueReplacement(generation)) return;
    if (manualPlayName != null) {
      _notifyManualPlay(manualPlayName);
    }
    // C7: 过滤掉不喜欢的歌后列表会变短，点歌的原索引也会跟着前移。
    // 这里记下每个可播曲目在原列表里的位置，再按「目标位置」重定位，
    // 不再把原索引直接 clamp 进新列表——那会错播后面的歌。
    final (playableSongs, playableOrigins) = await _withoutDislikedIndexed(
      songs,
    );
    if (!ownsQueueReplacement(generation)) return;
    if (playableSongs.isEmpty) {
      currentLazyPlaylistId = null;
      currentLazyPlaylistSongCount = 0;
      nowPlayingLeaderboardId = null;
      if (audioHandler is LxAudioHandler) {
        final handler = audioHandler as LxAudioHandler;
        handler.clearLazyQueue();
        await handler.setPlaylist(const [], playWhenReady: false);
      }
      return;
    }
    var safeIndex = 0;
    if (songs.isNotEmpty) {
      final wanted = index.clamp(0, songs.length - 1);
      // 目标本身被过滤掉时，退到它之后第一首可播的；后面没有了就从头。
      safeIndex = playableOrigins.indexWhere((origin) => origin >= wanted);
      if (safeIndex < 0) safeIndex = 0;
    }
    currentLazyPlaylistId = null;
    currentLazyPlaylistSongCount = 0;
    nowPlayingLeaderboardId = leaderboardId;
    final items = playableSongs.map(_convertToMediaItemSync).toList();
    if (audioHandler is LxAudioHandler) {
      final handler = audioHandler as LxAudioHandler;
      handler.clearLazyQueue();
      await handler.setPlaylist(
        items,
        initialIndex: safeIndex,
        playWhenReady: autoplay,
        userInitiated: userInitiated,
      );
      if (!ownsQueueReplacement(generation)) return;
      nowPlayingLeaderboardId = leaderboardId;
      unawaited(
        _warmArtForQueue(
          playableSongs,
          preferIndex: safeIndex,
          queueGeneration: generation,
        ),
      );
    }
  }

  /// Starts a large playlist without converting every saved song into a native
  /// media queue. A pass covers every global index once; when it ends, sequential
  /// play restarts at the first song and shuffle starts another random pass.
  Future<void> playPagedPlaylist({
    required int songCount,
    required int startIndex,
    required Future<List<MusicItem>> Function(int offset, int limit) loadPage,
    String? playlistId,
    bool autoplay = true,
    bool userInitiated = true,
    bool manual = false,
    int? queueGeneration,
  }) async {
    final generation = queueGeneration ?? beginQueueReplacement();
    if (!ownsQueueReplacement(generation)) return;
    if (audioHandler is! LxAudioHandler) return;
    final handler = audioHandler as LxAudioHandler;
    if (songCount <= 0) {
      currentLazyPlaylistId = null;
      currentLazyPlaylistSongCount = 0;
      nowPlayingLeaderboardId = null;
      handler.clearLazyQueue();
      await handler.setPlaylist(const [], playWhenReady: false);
      return;
    }
    final shuffle =
        handler.playbackState.value.shuffleMode == AudioServiceShuffleMode.all;
    var shuffleEnabled = shuffle;
    final window = LazyPlaylistWindow(
      length: songCount,
      initialIndex: startIndex,
      shuffle: shuffle,
      loadPage: loadPage,
    );
    currentLazyPlaylistId = playlistId;
    currentLazyPlaylistSongCount = songCount;
    nowPlayingLeaderboardId = null;

    Future<List<MediaItem>> mediaItems(
      List<LazyPlaylistEntry> entries,
    ) async => [
      for (final entry in entries)
        if (!await _isSongDisliked(entry.song))
          _convertToMediaItemSync(entry.song, lazyPlaylistIndex: entry.index),
    ];

    final initialEntries = await _playableEntries(
      window,
      count: 9,
      generation: generation,
    );
    if (!ownsQueueReplacement(generation)) return;
    if (initialEntries.isEmpty) {
      currentLazyPlaylistId = null;
      currentLazyPlaylistSongCount = 0;
      handler.clearLazyQueue();
      await handler.setPlaylist(const [], playWhenReady: false);
      return;
    }
    if (manual) {
      _notifyManualPlay(initialEntries.first.song.name);
    }
    handler.configureLazyQueue(
      loadMore: (minimumItems) async {
        if (!ownsQueueReplacement(generation)) return const [];
        var entries = await _playableEntries(
          window,
          count: minimumItems,
          generation: generation,
        );
        if (!ownsQueueReplacement(generation)) return const [];
        if (entries.isEmpty &&
            handler.playbackState.value.repeatMode !=
                AudioServiceRepeatMode.one) {
          final shuffling =
              shuffleEnabled ||
              handler.playbackState.value.shuffleMode ==
                  AudioServiceShuffleMode.all;
          entries = await _playableEntries(
            window,
            count: minimumItems,
            generation: generation,
            nextPass: shuffling ? 'shuffle' : 'sequential',
          );
          if (!ownsQueueReplacement(generation)) return const [];
        }
        return mediaItems(entries);
      },
      rebuildForShuffle: (current, enabled, minimumItems) async {
        if (!ownsQueueReplacement(generation)) return const [];
        shuffleEnabled = enabled;
        final index = current.extras?['_lazyPlaylistIndex'];
        if (index is! int) return const [];
        final entries = await _playableEntries(
          window,
          count: minimumItems,
          generation: generation,
          restartAfterCurrent: (index, enabled),
        );
        return ownsQueueReplacement(generation)
            ? mediaItems(entries)
            : const [];
      },
    );
    if (!ownsQueueReplacement(generation)) return;
    final initialItems = await mediaItems(initialEntries);
    if (!ownsQueueReplacement(generation)) return;
    if (initialItems.isEmpty) {
      currentLazyPlaylistId = null;
      currentLazyPlaylistSongCount = 0;
      handler.clearLazyQueue();
      await handler.setPlaylist(const [], playWhenReady: false);
      return;
    }
    await handler.setPlaylist(
      initialItems,
      playWhenReady: autoplay,
      userInitiated: userInitiated,
    );
    if (!ownsQueueReplacement(generation)) return;
    unawaited(
      _warmArtForQueue(
        initialEntries.map((entry) => entry.song).toList(growable: false),
        preferIndex: 0,
        queueGeneration: generation,
      ),
    );
  }

  Future<List<LazyPlaylistEntry>> _playableEntries(
    LazyPlaylistWindow window, {
    required int count,
    required int generation,
    String? nextPass,
    (int, bool)? restartAfterCurrent,
  }) async {
    final entries = <LazyPlaylistEntry>[];
    final scanLimit = restartAfterCurrent == null
        ? window.length
        : (window.length - 1).clamp(0, window.length);
    var scanned = 0;

    if (restartAfterCurrent != null) {
      final (currentIndex, shuffle) = restartAfterCurrent;
      await window.restartEntriesAfterCurrent(
        currentIndex: currentIndex,
        shuffle: shuffle,
        count: 0,
      );
    }

    while (entries.length < count && scanned < scanLimit) {
      if (!ownsQueueReplacement(generation)) return const [];
      final page = await window.takeEntries(
        (scanLimit - scanned).clamp(1, count - entries.length),
      );
      if (page.isEmpty) break;
      scanned += page.length;
      for (final entry in page) {
        if (!ownsQueueReplacement(generation)) return const [];
        if (!await _isSongDisliked(entry.song)) entries.add(entry);
      }
    }

    if (entries.isNotEmpty || nextPass == null) return entries;
    if (!ownsQueueReplacement(generation)) return const [];
    if (nextPass == 'shuffle') {
      await window.continueShuffled(count: 0);
    } else {
      await window.restartFromBeginning(shuffle: false, count: 0);
    }

    scanned = 0;
    while (entries.length < count && scanned < window.length) {
      if (!ownsQueueReplacement(generation)) return const [];
      final page = await window.takeEntries(
        (window.length - scanned).clamp(1, count - entries.length),
      );
      if (page.isEmpty) break;
      scanned += page.length;
      for (final entry in page) {
        if (!ownsQueueReplacement(generation)) return const [];
        if (!await _isSongDisliked(entry.song)) entries.add(entry);
      }
    }
    return entries;
  }

  Future<bool> _isSongDisliked(MusicItem song) async {
    final isDisliked = _isDisliked;
    if (isDisliked == null) return false;
    try {
      return await isDisliked(song);
    } catch (_) {
      return false;
    }
  }

  /// 过滤掉不喜欢的歌，并返回每首可播曲目在原列表里的索引，
  /// 供 [playPlaylist] 把点歌位置映射到过滤后的新位置（C7）。
  Future<(List<MusicItem>, List<int>)> _withoutDislikedIndexed(
    List<MusicItem> songs,
  ) async {
    if (_isDisliked == null || songs.isEmpty) {
      return (List<MusicItem>.of(songs), [
        for (var i = 0; i < songs.length; i++) i,
      ]);
    }
    final result = <MusicItem>[];
    final origins = <int>[];
    for (var i = 0; i < songs.length; i++) {
      if (!await _isSongDisliked(songs[i])) {
        result.add(songs[i]);
        origins.add(i);
      }
    }
    return (result, origins);
  }

  Future<void> dislikeAndSkipCurrent(
    Future<void> Function(MusicItem song) markDisliked,
  ) async {
    final item = mediaItem;
    final extras = item?.extras;
    if (item == null || extras == null) return;
    final song = MusicItem.fromJson(extras);
    await markDisliked(song);
    await audioHandler.skipToNext();
  }

  Future<void> togglePlay() async {
    unawaited(HapticFeedback.selectionClick());
    // Match the icon the UI is showing (playbackState.playing), not the native
    // engine. Card play / skip pauses the engine while resolving a new URL but
    // keeps the published state as playing; reading player.playing here would
    // treat that as "paused" and call play() again.
    isPlaying ? await audioHandler.pause() : await audioHandler.play();
  }

  /// 幂等地开始播放。给后台调用方（AI、快捷指令）用，不带触感反馈。
  Future<void> play() async {
    if (isPlaying) return;
    await audioHandler.play();
  }

  /// 幂等地暂停。
  Future<void> pause() async {
    if (!isPlaying) return;
    await audioHandler.pause();
  }

  void _notifyManualPlay(String songName) {
    showAppNotification('播放"$songName"', type: AppNotificationType.info);
  }

  MediaItem _convertToMediaItemSync(MusicItem song, {int? lazyPlaylistIndex}) {
    final art = song.artwork;
    return MediaItem(
      id: song.identityKey,
      album: song.album,
      title: song.name,
      artist: song.singer,
      duration: song.duration,
      artUri: (art != null && art.isNotEmpty)
          ? Uri.tryParse(normalizeOutboundUrl(art))
          : null,
      extras: {
        ...song.toJson(),
        if (lazyPlaylistIndex != null) '_lazyPlaylistIndex': lazyPlaylistIndex,
      },
    );
  }

  /// Re-warm lock-screen covers for the current track and the next few
  /// preloaded items. iOS Now Playing / Dynamic Island only display a local
  /// `artCacheFile`; remote NetEase URLs fail without Referer headers.
  Future<void> warmCurrentAndUpcomingArtwork({int ahead = 3}) async {
    if (audioHandler is! LxAudioHandler) return;
    final handler = audioHandler as LxAudioHandler;
    final items = handler.queueItems;
    if (items.isEmpty) return;
    final current = handler.currentQueueIndex;
    final start = current < 0 ? 0 : current;
    MusicItem? songAt(int i) {
      if (i < 0 || i >= items.length) return null;
      final extras = items[i].extras;
      if (extras == null) return null;
      try {
        return MusicItem.fromJson(Map<String, dynamic>.from(extras));
      } catch (_) {
        return null;
      }
    }

    final songs = <MusicItem>[];
    if (start > 0) {
      final previous = songAt(start - 1);
      if (previous != null) songs.add(previous);
    }
    final preferIndex = songs.length;
    for (var i = start; i < items.length && (i - start) <= ahead; i++) {
      final song = songAt(i);
      if (song != null) songs.add(song);
    }
    if (songs.isEmpty) return;
    await _warmArtForQueue(
      songs,
      preferIndex: preferIndex,
      queueGeneration: _queueGeneration,
      ahead: ahead,
    );
  }

  /// 平台 / 音源配置换过之后，清掉队列里还没加载的曲目的旧解析快照。
  ///
  /// 队列项上的 `url` / `remoteUrl` / `actualQuality` 是首次播放时按当时的
  /// 音源算出来的。导入新平台或切换音源后，这些快照可能来自已经不工作的源：
  /// 再播这首时会因为「本地缓存可直接复用」而跳过解析，于是音质栏一直显示
  /// 「未知」、引擎也不再回填时长（进度条不动）——只有重启重新入队才正常。
  ///
  /// 清掉这些字段，让下一次播放按新配置重新解析。正在播放的那一项不动：
  /// 它已经装好源，改 extras 只会让音质栏瞬间变空；下次播放它时同样会重新
  /// 解析。走 [LxAudioHandler.updateQueue] 而不是自己改内部队列，是为了保留
  /// occurrence / 当前曲不变，也不会重载音频源。
  Future<void> refreshQueuePlaybackResolution() async {
    if (audioHandler is! LxAudioHandler) return;
    final handler = audioHandler as LxAudioHandler;
    final items = List<MediaItem>.from(handler.queueItems);
    if (items.isEmpty) return;
    final current = handler.currentQueueIndex;
    var changed = false;
    for (var i = 0; i < items.length; i++) {
      // 当前曲保留：它已经装好源，改 extras 只会让音质栏瞬间变空。
      if (i == current) continue;
      final extras = items[i].extras;
      if (extras == null ||
          (!extras.containsKey('url') &&
              !extras.containsKey('remoteUrl') &&
              !extras.containsKey('cacheKey') &&
              !extras.containsKey('actualQuality'))) {
        continue;
      }
      final next = Map<String, dynamic>.from(extras)
        ..remove('url')
        ..remove('remoteUrl')
        ..remove('cacheKey')
        ..remove('actualQuality')
        ..remove('urlValidUntil')
        ..remove('_playbackCacheDownloadStarted')
        ..remove('_playbackResolutionCancelToken');
      items[i] = items[i].copyWith(extras: next);
      changed = true;
    }
    if (!changed) return;
    await handler.updateQueue(items);
  }

  /// 平台配置换过之后，按新配置重算队列里当前曲附近的封面。
  ///
  /// 队列项上的封面地址是入队那一刻算出来的。配置里后来才补上的 CDN 改写
  /// 规则、或者算地址时用的服务实例已经重建，都会让那张图一直空着，而队列
  /// 不会自己重算——用户只能重启应用重新入队。播放页和锁屏读的都是队列项
  /// 上的 artUri，所以配置一变动就在这里补一次。
  Future<void> refreshQueueArtwork() async {
    if (audioHandler is! LxAudioHandler) return;
    final handler = audioHandler as LxAudioHandler;
    final items = handler.queueItems;
    if (items.isEmpty) return;
    final current = handler.currentQueueIndex;
    final first = current <= 0 ? 0 : current - 1;
    final songs = <MusicItem>[];
    for (var i = first; i < items.length && i <= first + 3; i++) {
      final extras = items[i].extras;
      if (extras == null) continue;
      try {
        songs.add(MusicItem.fromJson(Map<String, dynamic>.from(extras)));
      } catch (error) {
        AppLog.instance.record('player', 'non-MusicItem entry skipped: $error', level: AppLogLevel.warning);
        // 队列项不是从 MusicItem 来的（本地扫描的曲目只有文件路径），跳过。
      }
    }
    if (songs.isEmpty) return;
    await _warmArtForQueue(
      songs,
      preferIndex: 0,
      queueGeneration: _queueGeneration,
    );
  }

  /// Download covers in background; patch file:// artUri for lock screen.
  Future<void> _warmArtForQueue(
    List<MusicItem> songs, {
    required int preferIndex,
    required int queueGeneration,
    int ahead = 3,
  }) async {
    if (!ownsQueueReplacement(queueGeneration) ||
        songs.isEmpty ||
        audioHandler is! LxAudioHandler) {
      return;
    }
    final handler = audioHandler as LxAudioHandler;
    final order = <int>[];
    void add(int i) {
      if (i >= 0 && i < songs.length && !order.contains(i)) order.add(i);
    }

    add(preferIndex);
    for (var i = 1; i <= ahead; i++) {
      add(preferIndex + i);
    }
    add(preferIndex - 1);
    bool ready(MusicItem song) => handler.queueItems.any((item) {
      if (item.id != song.identityKey) return false;
      final cached = item.extras?['artCacheFile']?.toString();
      return item.artUri?.scheme == 'file' &&
          cached != null &&
          cached.isNotEmpty;
    });

    /// 把远程地址落到磁盘并换成 file://；失败返回 false。
    Future<bool> cacheRemote(MusicItem song, String url) async {
      try {
        final local = await _artworkCache.localArtUri(url);
        if (!ownsQueueReplacement(queueGeneration)) return true;
        if (local == null || local.scheme != 'file') return false;
        final handlerNow = audioHandler;
        if (handlerNow is! LxAudioHandler) return false;
        handlerNow.patchQueueArtUri(song.identityKey, local);
        return true;
      } catch (error) {
        AppLog.instance.record(
          'player.artwork',
          'patching queue artwork failed: $error',
          level: AppLogLevel.info,
        );
        return false;
      }
    }

    /// 按当前配置问平台要一张封面，并同步队列项的远程地址。
    Future<String?> resolve(MusicItem song) async {
      final resolved = await _artworkResolver?.call(song);
      if (!ownsQueueReplacement(queueGeneration)) return null;
      if (resolved == null || resolved.isEmpty) return null;
      final uri = Uri.tryParse(normalizeOutboundUrl(resolved));
      final handlerNow = audioHandler;
      if (uri != null && handlerNow is LxAudioHandler) {
        handlerNow.patchQueueArtUri(song.identityKey, uri);
      }
      return resolved;
    }

    for (final i in order) {
      final song = songs[i];
      if (ready(song)) continue;

      var remote = song.artwork ?? '';
      // 没封面、或地址里还留着没替换的占位符时，先问平台要一张。榜单和搜索
      // 的字段覆盖范围不一样，这一步能把"有歌没图"补掉。
      if ((remote.isEmpty || remote.contains('{')) &&
          _artworkResolver != null) {
        remote = await resolve(song) ?? remote;
        if (!ownsQueueReplacement(queueGeneration)) return;
      }
      if (remote.isEmpty) continue;

      var cached = await cacheRemote(song, remote);
      if (!ownsQueueReplacement(queueGeneration)) return;
      if (cached) continue;

      // 地址本身下不下来（证书不匹配、404、防盗链）时，按当前配置再解一次。
      // 队列里留着的旧地址就是这种情况：封面规则后来才写对，或者算地址时
      // 用的服务已经重建，重算一次才能恢复，否则这张图会一直空到重新入队。
      if (_artworkResolver != null) {
        final retried = await resolve(song);
        if (!ownsQueueReplacement(queueGeneration)) return;
        if (retried != null && retried.isNotEmpty && retried != remote) {
          cached = await cacheRemote(song, retried);
          if (!ownsQueueReplacement(queueGeneration)) return;
        }
      }
      if (!cached) {
        AppLog.instance.record(
          'player.artwork',
          'cover unavailable: ${song.identityKey}',
          level: AppLogLevel.info,
        );
      }
    }
  }

  List<MediaItem> get queue {
    if (audioHandler is! LxAudioHandler) return const [];
    return (audioHandler as LxAudioHandler).queueItems;
  }

  int get currentIndex {
    if (audioHandler is! LxAudioHandler) return -1;
    return (audioHandler as LxAudioHandler).currentQueueIndex;
  }

  Future<void> playNext(MusicItem song) async {
    final item = _convertToMediaItemSync(song);
    if (audioHandler is LxAudioHandler) {
      final handler = audioHandler as LxAudioHandler;
      final items = List<MediaItem>.from(handler.queueItems);
      if (items.isEmpty) {
        final generation = beginQueueReplacement();
        handler.clearLazyQueue();
        await handler.setPlaylist([item], userInitiated: true);
        if (!ownsQueueReplacement(generation)) return;
        unawaited(
          _warmArtForQueue([song], preferIndex: 0, queueGeneration: generation),
        );
        return;
      }
      final currentId = handler.mediaItem.value?.id;
      if (currentId == song.identityKey) return;
      final generation = beginQueueReplacement();
      items.removeWhere(
        (queueItem) =>
            _mediaIdentity(queueItem) == song.identityKey ||
            queueItem.id == song.id,
      );
      final currentIndex = items.indexWhere(
        (queueItem) => queueItem.id == currentId,
      );
      final insertIndex = (currentIndex + 1).clamp(0, items.length);
      items.insert(insertIndex, item);
      await handler.updateQueue(items);
      if (!ownsQueueReplacement(generation)) return;
      unawaited(
        _warmArtForQueue([song], preferIndex: 0, queueGeneration: generation),
      );
    }
  }

  String _mediaIdentity(MediaItem item) {
    final extras = item.extras;
    if (extras == null) return item.id;
    try {
      return MusicItem.fromJson(extras).identityKey;
    } catch (_) {
      return item.id;
    }
  }

  /// 把歌曲追加到队列末尾。队列为空时就是一次普通的开播（不自动播放）。
  ///
  /// 供后台调用（AI 助手）使用：不经过界面，也不会弹顶部通知。
  Future<void> enqueueSongs(List<MusicItem> songs) async {
    if (songs.isEmpty || audioHandler is! LxAudioHandler) return;
    final handler = audioHandler as LxAudioHandler;
    final generation = beginQueueReplacement();
    final seen = <String>{
      for (final item in handler.queueItems) _mediaIdentity(item),
    };
    final additions = <MusicItem>[];
    for (final song in songs) {
      if (!seen.add(song.identityKey)) continue;
      additions.add(song);
    }
    if (additions.isEmpty) return;

    final items = [
      ...handler.queueItems,
      for (final song in additions) _convertToMediaItemSync(song),
    ];
    if (handler.queueItems.isEmpty) {
      handler.clearLazyQueue();
      await handler.setPlaylist(
        items,
        playWhenReady: false,
        userInitiated: true,
      );
    } else {
      await handler.updateQueue(items);
    }
    if (!ownsQueueReplacement(generation)) return;
    unawaited(
      _warmArtForQueue(additions, preferIndex: 0, queueGeneration: generation),
    );
  }

  /// 把队列里的 [oldIndex] 挪到 [newIndex]。
  ///
  /// 走 [LxAudioHandler.updateQueue]，它按「当前曲目的 occurrence」重新定位
  /// 播放位置——所以拖动不会打断正在播放的歌，只是后面的顺序变了。
  Future<void> moveInQueue(int oldIndex, int newIndex) async {
    if (audioHandler is! LxAudioHandler) return;
    final handler = audioHandler as LxAudioHandler;
    final items = List<MediaItem>.from(handler.queueItems);
    if (oldIndex < 0 || oldIndex >= items.length) return;
    final target = newIndex.clamp(0, items.length - 1);
    if (target == oldIndex) return;
    final generation = beginQueueReplacement();
    final item = items.removeAt(oldIndex);
    items.insert(target, item);
    await handler.updateQueue(items);
    if (!ownsQueueReplacement(generation)) return;
  }

  /// 从队列里移除一首。当前在播的那首不允许移除：那等于「跳过」，
  /// 而用户点的是「删除」，两者语义不同，容易误触。
  Future<void> removeFromQueue(int index) async {
    if (audioHandler is! LxAudioHandler) return;
    final handler = audioHandler as LxAudioHandler;
    final items = List<MediaItem>.from(handler.queueItems);
    if (index < 0 || index >= items.length) return;
    if (index == handler.currentQueueIndex) return;
    final generation = beginQueueReplacement();
    items.removeAt(index);
    await handler.updateQueue(items);
    if (!ownsQueueReplacement(generation)) return;
  }

  Future<void> next() {
    unawaited(HapticFeedback.selectionClick());
    return audioHandler.skipToNext();
  }

  Future<void> previous() {
    unawaited(HapticFeedback.selectionClick());
    return audioHandler.skipToPrevious();
  }

  Future<void> seek(Duration position) => audioHandler.seek(position);
  Future<void> stop() => audioHandler.stop();

  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    await audioHandler.setRepeatMode(repeatMode);
  }

  Future<void> setShuffleMode(bool enabled) async {
    await audioHandler.setShuffleMode(
      enabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    );
  }
}
