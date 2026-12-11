import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:audio_service/audio_service.dart';

import '../../../core/audio/audio_handler.dart';
import '../../../core/storage/storage_service.dart';
import '../../player/data/playable_song_store.dart';
import '../../player/domain/music_item.dart';
import '../data/play_history_store.dart';

final playHistoryStoreProvider = Provider<PlayHistoryStore>((ref) {
  final store = PlayHistoryStore(() => StorageService.instance);
  unawaited(store.load());
  ref.onDispose(() => unawaited(store.disposeAsync()));
  return store;
});

/// 播放历史 revision 流，供 UI 订阅刷新。
final playHistoryRevisionProvider = StreamProvider<int>((ref) {
  final store = ref.watch(playHistoryStoreProvider);
  return store.stream.map((_) => 1);
});

/// 自动记录播放历史：定时读取当前歌曲 + 进度，驱动三段式 session。
///
/// 只在「有曲目且正在播放」时才开这条 1 秒表。以前它从启动一直跑到进程结束，
/// 是后台播放时唯一还在周期性醒 CPU + 写 flash 的常驻任务；空闲（没歌/暂停/
/// 锁屏）时彻底停表，恢复播放再续上同一个 session。
final playHistoryRecorderProvider = Provider<void>((ref) {
  final store = ref.read(playHistoryStoreProvider);
  final songs = ref.read(playableSongStoreProvider);
  Timer? timer;

  void stop() {
    timer?.cancel();
    timer = null;
  }

  void tick() {
    final mediaItem = audioHandler.mediaItem.value;
    if (mediaItem == null) {
      stop();
      store.endSession();
      return;
    }
    if (!audioHandler.playbackState.value.playing) {
      // 暂停时进度不动，这一秒没有可记的；恢复播放再续上。
      stop();
      return;
    }
    final position = audioHandler is LxAudioHandler
        ? (audioHandler as LxAudioHandler).engine.position
        : Duration.zero;
    // 先直接比对曲目 ID，避免每秒重复拷贝 Map 并执行 MusicItem.fromJson。
    final songId = mediaItem.extras?['id']?.toString() ?? mediaItem.id;
    if (songId != store.currentSongId) {
      final music = _musicFromMedia(mediaItem);
      store.beginSession(
        songId: music.id,
        songTitle: music.name,
        artistName: music.singer,
        albumTitle: music.album,
        source: music.source,
      );
      // 播放历史只留文字，重新解析播放地址需要完整曲目，故另存一份档案。
      unawaited(songs.remember(music));
    }
    store.tick(position);
  }

  void ensureRunning() {
    if (timer != null) return;
    if (audioHandler.mediaItem.value == null) return;
    if (!audioHandler.playbackState.value.playing) return;
    timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  // 歌被清掉就收尾并停表；有歌且开始播放才启动。
  final itemSub = audioHandler.mediaItem.listen((item) {
    if (item == null) {
      stop();
      store.endSession();
    } else {
      ensureRunning();
    }
  });
  final stateSub = audioHandler.playbackState.listen((state) {
    if (state.playing) {
      ensureRunning();
    } else {
      stop();
    }
  });
  ensureRunning();

  ref.onDispose(() {
    unawaited(itemSub.cancel());
    unawaited(stateSub.cancel());
    stop();
    store.endSession();
  });
});

MusicItem _musicFromMedia(MediaItem mediaItem) {
  if (mediaItem.extras != null) {
    return MusicItem.fromJson(Map<String, dynamic>.from(mediaItem.extras!));
  }
  return MusicItem(
    id: mediaItem.id,
    name: mediaItem.title,
    singer: mediaItem.artist ?? '未知歌手',
    album: mediaItem.album ?? '',
    duration: mediaItem.duration ?? Duration.zero,
    source: 'unknown',
    artwork: mediaItem.artUri?.toString(),
  );
}
