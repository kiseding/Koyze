import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart' show IconData, Icons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import '../../../core/audio/audio_enhancement.dart';
import '../../../core/audio/audio_handler.dart';
import '../../../core/audio/playback_command_coordinator.dart';
import '../../../core/audio/playback_engine.dart';
import '../../../core/logging/ohos_hilog.dart';
import '../../../core/state/buildless_notifier.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/audio/replay_gain.dart';
import '../../local_music/presentation/local_music_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import '../../search/presentation/search_provider.dart';
import '../../sync/presentation/sync_phase1_provider.dart';
import '../domain/music_item.dart';
import '../domain/playback_session.dart';
import '../domain/playback_session_store.dart';
import '../domain/player_service.dart';
import 'fire_and_forget_observer.dart';
import '../../../core/logging/app_log.dart';

/// Keeps the native player loudness aligned with [playbackVolumeProvider].
final playbackVolumeBindingProvider = Provider<void>((ref) {
  ref.listen<double>(playbackVolumeProvider, (_, volume) {
    final handler = audioHandler;
    if (handler is LxAudioHandler) {
      handler.applyPlaybackVolume(volume);
    }
  }, fireImmediately: true);
});

/// 把倍速同步到当前（以及重建后的）原生播放器。
///
/// 播放器被重建时新实例的速率会回到 1.0，所以这里既要跟随设置变化，
/// 也要跟随 [LxAudioHandler.playerStream]——只监听设置的话，一次自动恢复
/// 就会悄悄把用户调好的 1.5× 变回正常速度。
final playbackSpeedBindingProvider = Provider<void>((ref) {
  void apply(double speed) {
    try {
      final handler = audioHandler;
      if (handler is LxAudioHandler) {
        unawaited(handler.setPlaybackSpeed(speed));
      }
    } catch (error) {
      AppLog.instance.record(
        'player',
        'audioHandler not initialized yet: $error',
        level: AppLogLevel.warning,
      );
      // 启动引导还没完成，audioHandler 仍是未初始化的 late 变量。
    }
  }

  ref.listen<double>(playbackSpeedProvider, (_, speed) => apply(speed));
  try {
    final handler = audioHandler;
    if (handler is LxAudioHandler) {
      apply(ref.read(playbackSpeedProvider));
      final subscription = handler.playerStream.listen(
        (_) => apply(ref.read(playbackSpeedProvider)),
      );
      ref.onDispose(subscription.cancel);
    }
  } catch (error) {
    AppLog.instance.record(
      'player',
      'audioHandler not initialized yet: $error',
      level: AppLogLevel.warning,
    );
    // 同上：引导完成前没有处理器可用。
  }
});

/// 音调 / 跳过静音 / 淡入淡出。
///
/// 三者都是「设置项 → 原生播放器」的即时同步，且都在播放器重建后需要重新
/// 施加（重建时的恢复在 `_replaceNativePlayer` 里做，这里只负责设置变更）。
final playbackTuningBindingProvider = Provider<void>((ref) {
  void apply() {
    try {
      final handler = audioHandler;
      if (handler is! LxAudioHandler) return;
      handler.playbackFade = ref.read(playbackFadeEnabledProvider);
      unawaited(
        handler.setPlaybackPitch(
          pitchFactorForSemitones(ref.read(pitchSemitonesProvider)),
        ),
      );
      unawaited(handler.setSkipSilence(ref.read(skipSilenceEnabledProvider)));
    } catch (error) {
      AppLog.instance.record(
        'player',
        'audioHandler not initialized yet: $error',
        level: AppLogLevel.warning,
      );
      // 启动引导还没完成，audioHandler 仍是未初始化的 late 变量。
    }
  }

  ref.listen<double>(pitchSemitonesProvider, (_, _) => apply());
  ref.listen<bool>(skipSilenceEnabledProvider, (_, _) => apply());
  ref.listen<bool>(playbackFadeEnabledProvider, (_, _) => apply());
  apply();
});

/// 音频增强（交叉馈送 / 响度均衡 / 限幅）是否可用。
final audioEnhancementSupportedProvider = Provider<bool>((ref) {
  try {
    final handler = audioHandler;
    if (handler is LxAudioHandler) return handler.enhancement.isSupported;
  } catch (error) {
    AppLog.instance.record(
      'player',
      'audioHandler not initialized yet: $error',
      level: AppLogLevel.warning,
    );
    // 启动引导还没完成。
  }
  return false;
});

/// 实时频谱是否可用。
///
/// 只有 mpv 才有 `stream.fft`，Web 与 just_audio 回退路径都拿不到数据。
/// 界面据此决定要不要显示频谱条目——留一个拨了没反应的开关比不显示更糟。
final playerSpectrumSupportedProvider = Provider<bool>((ref) {
  try {
    final handler = audioHandler;
    if (handler is LxAudioHandler) return handler.spectrum.available;
  } catch (error) {
    AppLog.instance.record(
      'player',
      'audioHandler not initialized yet: $error',
      level: AppLogLevel.warning,
    );
    // 启动引导还没完成。
  }
  return false;
});

/// 把音频增强设置同步到播放引擎。
///
/// 和均衡器一样，这些是 mpv `af` 链上的开关，改一次就写一次属性；
/// 引擎重建后的重新施加在 `_replaceNativePlayer` 里做。
final audioEnhancementBindingProvider = Provider<void>((ref) {
  void apply() {
    try {
      final handler = audioHandler;
      if (handler is! LxAudioHandler) return;
      handler.applyEnhancements(ref.read(audioEnhancementProvider));
    } catch (error) {
      AppLog.instance.record(
        'player',
        'audioHandler not initialized yet: $error',
        level: AppLogLevel.warning,
      );
      // 同上。
    }
  }

  ref.listen<AudioEnhancementSettings>(
    audioEnhancementProvider,
    (_, _) => apply(),
  );
  apply();
});

/// 把当前曲目的 ReplayGain 应用到音量上。
///
/// 只对本地文件生效：在线音源的响度由服务端归一，我们没有它们的标签。
/// 查库是异步的，用 generation 防止切换过快时旧结果覆盖新歌。
final replayGainBindingProvider = Provider<void>((ref) {
  var generation = 0;

  Future<void> apply(MusicItem? music) async {
    final current = ++generation;
    final handler = audioHandler;
    if (handler is! LxAudioHandler) return;
    if (music == null || music.source != 'local') {
      handler.applyTrackGain(1);
      return;
    }
    try {
      final library = await ref.read(localMusicLibraryProvider.future);
      await library.init();
      if (current != generation) return;
      final db = ref.read(replayGainEnabledProvider)
          ? library.replayGainForSongId(music.id)
          : null;
      if (current != generation) return;
      handler.applyTrackGain(db == null ? 1 : replayGainFactor(db));
    } catch (_) {
      if (current != generation) return;
      handler.applyTrackGain(1);
    }
  }

  ref.listen<MusicItem?>(currentMusicProvider, (_, next) {
    unawaited(apply(next));
  }, fireImmediately: true);
  // 开关本身也要立刻重算：否则拨动之后要等到下一首才听得出差别，
  // 用户会认为这个设置没生效。
  ref.listen<bool>(replayGainEnabledProvider, (_, _) {
    unawaited(apply(ref.read(currentMusicProvider)));
  });
});

final playerServiceProvider = Provider<PlayerService>((ref) {
  // 取封面走同一个源服务：搜索接口不给封面时（网易只回 picId、酷狗给的是
  // 带 {size} 的模板），锁屏和播放页会一直是空图。
  //
  // 这里必须惰性转发，不能 `ref.read` 之后把 `sources.resolveArtwork` 存起来：
  // 源服务会随导入平台变化重建，旧实例连带它的 Dio 一起关闭。存下来的闭包
  // 之后每次调用都打在一个已关闭的客户端上，封面于是永远补不到——日志里
  // 看到的「Dio can't establish a new connection after it was closed」就是它。
  final service = PlayerService(
    artworkResolver: (song) =>
        ref.read(musicSourceServiceProvider).resolveArtwork(song),
    isDisliked: (song) async {
      final ratings = await ref.read(ratingServiceProvider).store.load();
      return ratings[song.identityKey] == PlayerService.dislikedRating;
    },
  );
  // 平台配置换过之后，队列里已经算好的封面地址可能失效了（配置里后来才补
  // 上的 CDN 规则、或算地址时用的服务实例已经重建）。这里按新配置补一次，
  // 否则用户得重启应用重新入队才看得到封面。
  ref.listen(musicSourceServiceProvider, (_, _) {
    unawaited(service.refreshQueueArtwork());
    // 同一时刻也要把队列项上的旧播放解析快照清掉：导入平台 / 换音源后，
    // 队列里早先入队的歌如果直接复用旧缓存地址，会跳过解析，音质栏一直
    // 显示「未知」、时长也补不回来——只有重启重新入队才正常。
    unawaited(service.refreshQueuePlaybackResolution());
  });
  return service;
});

final playbackSessionStoreProvider = Provider<PlaybackSessionStore>((ref) {
  return PlaybackSessionStore(() => StorageService.instance);
});

// 监听当前的 MediaItem (来自 audio_service)
final currentMediaItemProvider = StreamProvider<MediaItem?>((ref) {
  return audioHandler.mediaItem;
});

/// Keep iOS Now Playing artwork in lockstep with skip / auto-next. Playlist
/// start only warms the first window; preloaded tracks otherwise publish a
/// remote `artUri` without `artCacheFile`.
final queueArtworkWarmerProvider = Provider<void>((ref) {
  ref.listen<AsyncValue<MediaItem?>>(currentMediaItemProvider, (
    previous,
    next,
  ) {
    final nextId = next.value?.id;
    if (nextId == null || previous?.value?.id == nextId) return;
    unawaited(ref.read(playerServiceProvider).warmCurrentAndUpcomingArtwork());
  }, fireImmediately: true);
});

// 转换 MediaItem 为项目通用的 MusicItem
final currentMusicProvider = Provider<MusicItem?>((ref) {
  final mediaItem = ref.watch(currentMediaItemProvider).value;
  if (mediaItem == null) return null;

  // 从 extras 中恢复 MusicItem 对象（含 actualQuality 等扩展字段）
  if (mediaItem.extras != null) {
    var item = MusicItem.fromJson(mediaItem.extras!);
    // 保证 platform 字段可用
    final p = mediaItem.extras!['platform']?.toString();
    if (p != null && p.isNotEmpty && item.platform != p) {
      item = item.copyWith(platform: p);
    }
    // extras 里没带封面时退回 MediaItem.artUri：取色、分享卡片都靠这个字段，
    // 空着会让"主题色跟随封面"直接退回手选色。
    final art = mediaItem.artUri?.toString();
    if ((item.artwork == null || item.artwork!.isEmpty) &&
        art != null &&
        art.isNotEmpty) {
      item = item.copyWith(artwork: art);
    }
    return item;
  }

  // 如果没有 extras，手动构建
  return MusicItem(
    id: mediaItem.id,
    name: mediaItem.title,
    singer: mediaItem.artist ?? '未知歌手',
    album: mediaItem.album ?? '',
    duration: mediaItem.duration ?? Duration.zero,
    source: 'unknown',
    artwork: mediaItem.artUri?.toString(),
  );
});

// 监听播放状态
final playbackStateProvider = StreamProvider<PlaybackState>((ref) {
  return audioHandler.playbackState;
});

// 实时进度：用 Timer 轮询 just_audio 的 position（比 StreamProvider 更可靠）
final playerPositionProvider = NotifierProvider<PositionNotifier, Duration>(
  PositionNotifier.new,
);

// 适配 MiniPlayer 的别名提供者
final positionProvider = playerPositionProvider;

// 播放状态简化
final isPlayingProvider = Provider<AsyncValue<bool>>((ref) {
  final state = ref.watch(playbackStateProvider);
  return state.whenData((s) => s.playing);
});

// 播放器实际音频时长（从 just_audio 获取）
final audioDurationProvider = StreamProvider<Duration?>((ref) {
  if (audioHandler is LxAudioHandler) {
    return (audioHandler as LxAudioHandler).playerStream.switchMap(
      (player) => player.durationStream,
    );
  }
  return Stream.value(null);
});

// 当前歌曲时长：优先使用播放器实际时长，回退到元数据时长
final durationProvider = Provider<AsyncValue<Duration>>((ref) {
  final audioDuration = ref.watch(audioDurationProvider).value;
  if (audioDuration != null && audioDuration > Duration.zero) {
    return AsyncValue.data(audioDuration);
  }
  final music = ref.watch(currentMusicProvider);
  return AsyncValue.data(music?.duration ?? Duration.zero);
});

// 播放模式枚举
enum PlayMode {
  repeatOne, // 单曲循环
  sequential, // 顺序播放
  shuffle, // 随机播放
}

PlayMode playModeFromPlaybackState(PlaybackState state) {
  if (state.shuffleMode == AudioServiceShuffleMode.all) {
    return PlayMode.shuffle;
  }
  if (state.repeatMode == AudioServiceRepeatMode.one) {
    return PlayMode.repeatOne;
  }
  return PlayMode.sequential;
}

/// 点击播放模式按钮时循环切换的下一个模式。
///
/// 这个状态机放在模块级而不是 Widget 私有方法里，是为了能被单元测试直接覆盖：
/// 它是最容易被"顺手改一下顺序"改坏、却只有在真机上点三下才能发现的地方。
PlayMode nextPlayMode(PlayMode current) {
  switch (current) {
    case PlayMode.repeatOne:
      return PlayMode.sequential;
    case PlayMode.sequential:
      return PlayMode.shuffle;
    case PlayMode.shuffle:
      return PlayMode.repeatOne;
  }
}

/// 每种播放模式对应的图标。
///
/// 图标本身就是用户唯一能看到的模式指示，因此单独暴露以便测试钉住
/// 「哪个模式配哪个图标」这一映射关系。
IconData playModeIcon(PlayMode mode) {
  switch (mode) {
    case PlayMode.repeatOne:
      return Icons.repeat_one;
    case PlayMode.sequential:
      return Icons.repeat;
    case PlayMode.shuffle:
      return Icons.shuffle;
  }
}

// 播放模式只读 handler 已发布的 repeat/shuffle 状态。
final playModeProvider = Provider<PlayMode>((ref) {
  final state = ref.watch(playbackStateProvider).value;
  return state == null ? PlayMode.sequential : playModeFromPlaybackState(state);
});

/// 切歌瞬间的引擎位置闸门。
///
/// 换歌时播放器并不会立刻把 `position` 归零：mpv 的 `time-pos` 要等新文件
/// 装载完成才变成 0，这中间的几百毫秒里它仍然报告上一首的位置。如果进度条
/// 照单全收，时间轴就会「愣在原地」，然后突然跳回开头。
///
/// 闸门只做一件事：换歌后先挡住明显属于上一首的读数，等到有一个「新曲目
/// 才可能出现的」小位置再放行。挡住期间由 [PositionNotifier] 自己把进度
/// 发布成 0，所以视觉上是立刻回到开头的。
class TrackStartGate {
  TrackStartGate({
    this.window = const Duration(seconds: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// 换歌后仍然可信的位置上限。新曲目从 0 起播，超过这个数的读数只能来自
  /// 上一首的残留；设成 2 秒是给「起播就已经在 1 秒多」的慢速音源留余量。
  final Duration window;

  final DateTime Function() _clock;

  bool _awaiting = false;

  /// 装源后开始计时的时刻：过了 [window] 还没等到小位置就放行，见 [accepts]。
  DateTime? _sourceInstalledAt;

  /// 是否正在等新曲目的第一个可信位置。
  bool get awaiting => _awaiting;

  /// 换歌：开始挡。
  void arm() {
    _awaiting = true;
    _sourceInstalledAt = null;
  }

  /// 引擎上报的位置是否可以采信。放行时自动结束等待。
  ///
  /// 装源后最多再等 [window]：如果这期间引擎位置始终没落回新曲开头，说明
  /// 「超过 2 秒」不是上一首的残留，而是新曲自己的播放已经走过去了（切歌
  /// 卡顿、界面被长任务拖住时，第一次采信往往已经晚了）。继续挡下去只会让
  /// 进度条永远停在 0——表现就是「有声音，但进度条不动」。宁可放行一帧旧
  /// 位置，也不能把时间轴锁死。
  ///
  /// 还有一条更糟的路径：队列里早先入队的歌在导入音源 / 换源后重播时，
  /// 有时源一直没被标成 authoritative（`sourceInstalled` 永远为 false），
  /// 而引擎其实已经正常出声。这种情况下同样会「有声音但进度条不动」，所以
  /// 只要 [playing] 为真且过了 [window]，也放行。
  bool accepts(
    Duration position, {
    required bool sourceInstalled,
    bool playing = false,
  }) {
    if (!_awaiting) return true;
    final now = _clock();
    final installedAt = _sourceInstalledAt ??= now;
    if (sourceInstalled && position <= window) {
      _awaiting = false;
      return true;
    }
    if (now.difference(installedAt) >= window && (sourceInstalled || playing)) {
      _awaiting = false;
      return true;
    }
    return false;
  }
}

/// 播放位置唯一真相：just_audio position + seek 不连续事件。
/// 进度条 / 时间 / 歌词全部只读这里，禁止各自维护另一套时钟。
class PositionNotifier extends BuildlessNotifier<Duration>
    implements ScrubPosition {
  /// The handler is injected by tests. Provider-hosted instances pass nothing
  /// and pick up the global [audioHandler] from [build].
  PositionNotifier([LxAudioHandler? handler])
    : _injectedHandler = handler,
      super(Duration.zero) {
    // Direct instantiation (tests) has no provider to build, so tracking
    // starts here; provider-hosted instances start it from [build].
    if (handler != null) _startTracking(handler);
  }

  final LxAudioHandler? _injectedHandler;
  PlaybackEngine? _player;
  Timer? _timer;
  StreamSubscription<PlaybackEngine>? _playerSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<void>? _discSub;
  StreamSubscription<MediaItem?>? _itemSub;
  StreamSubscription<PlaybackState>? _stateSub;
  final TrackStartGate _trackStartGate = TrackStartGate();
  LxAudioHandler? _handler;
  String? _activeItemId;
  int? _activeOccurrenceId;
  bool _frozen = false;
  bool _trackingStarted = false;
  bool _backgrounded = false;
  bool _isPlaying = false;
  int _playerBindingGeneration = 0;

  @override
  Duration build() {
    if (!_trackingStarted && _injectedHandler == null) {
      // `audioHandler` is a `late` global; reading it before bootstrap throws.
      // A widget test that overrides this provider has no handler at all.
      try {
        final handler = audioHandler;
        if (handler is LxAudioHandler) _startTracking(handler);
      } catch (error) {
        AppLog.instance.record(
          'player',
          'no handler yet, position stays zero: $error',
          level: AppLogLevel.warning,
        );
        // No handler yet: stay at zero until the provider is rebuilt.
      }
    }
    return super.build();
  }

  void _startTracking(LxAudioHandler handler) {
    if (_trackingStarted) return;
    _trackingStarted = true;
    _handler = handler;
    _activeItemId = handler.mediaItem.value?.id;
    _activeOccurrenceId = handler.activePlaybackOccurrenceId;
    if (_activeItemId != null && !handler.hasInstalledPositionSource) {
      _trackStartGate.arm();
    }
    _bindPlayer(handler.engine);
    _playerSub = handler.playerStream.listen(_bindPlayer);
    _itemSub = handler.mediaItem.listen((_) => _syncTrack());

    // 兜底轮询，覆盖部分 iOS 场景下 positionStream 间歇停更。
    // 只在真正播放时跑：暂停/停止时位置本来就不动，每 100ms 醒一次纯属空转
    // ——锁屏后台播放时这条定时器是最大的空闲耗电项。播放状态翻转时开关它。
    _stateSub = handler.playbackState.listen((state) {
      _syncPolling(state.playing);
    });
    _syncPolling(handler.playbackState.value.playing);
  }

  /// 按播放状态和前后台切换兜底轮询频率：前台 250ms（4Hz），后台 1s（1Hz），
  /// 暂停/停止时完全停表。
  void _syncPolling(bool playing) {
    _isPlaying = playing;
    _timer?.cancel();
    _timer = null;
    if (!playing) return;
    final interval = _backgrounded
        ? const Duration(seconds: 1)
        : const Duration(milliseconds: 250);
    _timer = Timer.periodic(interval, _pollPosition);
  }

  /// 应用进入后台时将位置更新压低至 1Hz（兼顾后台悬浮窗/锁屏歌词），回到前台立刻恢复。
  void setAppBackgrounded(bool backgrounded) {
    if (_backgrounded == backgrounded) return;
    _backgrounded = backgrounded;
    if (_isPlaying) {
      _syncPolling(true);
    }
    if (!backgrounded && mounted && !_frozen) {
      final p = _player?.position;
      if (p != null && _acceptEnginePosition(p)) {
        update(p);
      }
    }
  }

  void _pollPosition(_) {
    if (!mounted || _frozen) return;
    final player = _player;
    if (player == null) return;
    final p = player.position;
    if (!_acceptEnginePosition(p)) return;
    final minDeltaMs = _backgrounded ? 900 : 180;
    if ((p - value).inMilliseconds.abs() >= minDeltaMs) update(p);
  }

  /// 换歌：立刻把进度发布成 0，并挡住引擎残留的旧位置。
  ///
  /// 不做这件事的后果是进度条停在上一首的位置上，等新文件装载完成后再跳回
  /// 开头——用户看到的就是「切歌后时间轴没有第一时间归零」。
  void _syncTrack() {
    final handler = _handler;
    if (!mounted || handler == null) return;
    final id = handler.mediaItem.value?.id;
    final occurrenceId = handler.activePlaybackOccurrenceId;
    if (id == null ||
        (id == _activeItemId && occurrenceId == _activeOccurrenceId)) {
      return;
    }
    final hadTrack = _activeItemId != null;
    _activeItemId = id;
    _activeOccurrenceId = occurrenceId;
    // 首次装载可能带有会话恢复位置。
    if (!hadTrack) return;
    _trackStartGate.arm();
    if (!_frozen) update(Duration.zero);
  }

  bool _acceptEnginePosition(Duration position) {
    _syncTrack();
    final handler = _handler;
    return _trackStartGate.accepts(
      position,
      sourceInstalled: handler?.hasInstalledPositionSource ?? false,
      // 引擎已出声却始终没被标成 authoritative 时，也必须能放行，
      // 否则时间轴会永远停在 0（有声音但进度条不动）。
      playing: handler?.playbackState.value.playing ?? false,
    );
  }

  void _bindPlayer(PlaybackEngine player) {
    if (!mounted || identical(_player, player)) return;
    final bindingGeneration = ++_playerBindingGeneration;
    final oldPositionSubscription = _posSub;
    final oldDiscontinuitySubscription = _discSub;
    _posSub = null;
    _discSub = null;
    _player = player;
    if (oldPositionSubscription != null) {
      unawaited(oldPositionSubscription.cancel());
    }
    if (oldDiscontinuitySubscription != null) {
      unawaited(oldDiscontinuitySubscription.cancel());
    }
    if (!_frozen && _acceptEnginePosition(player.position)) {
      update(player.position);
    }
    _posSub = player.positionStream.listen((_) {
      if (!mounted ||
          _frozen ||
          bindingGeneration != _playerBindingGeneration) {
        return;
      }
      // Read the current snapshot. A queued callback can carry a sample from
      // before the new source was installed.
      final position = player.position;
      if (!_acceptEnginePosition(position)) return;
      // 前台按 ~5.5Hz（180ms）发布，后台压低至 1Hz（900ms）；逐字 KTV 由
      // 本地 Ticker 插值推进，无需 30Hz 驱动全树 Riverpod 监听者。
      final minDeltaMs = _backgrounded ? 900 : 180;
      if ((position - value).inMilliseconds.abs() >= minDeltaMs) {
        update(position);
      }
    });
    _discSub = player.positionDiscontinuityStream.listen((_) {
      if (!mounted ||
          _frozen ||
          bindingGeneration != _playerBindingGeneration) {
        return;
      }
      // 切歌瞬间 playing 的翻转也会走到这里，那时 `player.position` 还是
      // 上一首的读数；闸门挡住它，否则进度条会被这一下重新拉回去。
      final position = player.position;
      if (!_acceptEnginePosition(position)) return;
      update(position);
    });
  }

  Duration get position => value;

  void update(Duration next) {
    if (!mounted || next == value) return;
    publish(next);
  }

  @override
  void freeze() {
    _frozen = true;
  }

  @override
  void unfreeze(Duration position) {
    _frozen = false;
    _syncTrack();
    if (_trackStartGate.awaiting) {
      final current = _player?.position ?? Duration.zero;
      update(_acceptEnginePosition(current) ? current : Duration.zero);
      return;
    }
    update(position);
  }

  void jumpTo(Duration position) {
    if (_frozen) return;
    _syncTrack();
    if (_trackStartGate.awaiting) return;
    update(position);
  }

  @override
  void onTeardown() {
    _playerBindingGeneration++;
    _timer?.cancel();
    _playerSub?.cancel();
    _posSub?.cancel();
    _discSub?.cancel();
    _itemSub?.cancel();
    _stateSub?.cancel();
    _stateSub = null;
    _handler = null;
  }
}

// 监听当前歌曲变化，保存可恢复的播放会话（歌单/队列 + 歌曲，不含进度）
final playbackSessionRecorderProvider = Provider<void>((ref) {
  final music = ref.watch(currentMusicProvider);
  if (music == null) return;
  final playerService = ref.read(playerServiceProvider);
  final store = ref.read(playbackSessionStoreProvider);
  final mediaItem = audioHandler.mediaItem.value;
  final lazyIndex = mediaItem?.extras?['_lazyPlaylistIndex'];
  final playlistId = playerService.currentLazyPlaylistId;
  final currentIndex = lazyIndex is int
      ? lazyIndex
      : playerService.currentIndex >= 0
      ? playerService.currentIndex
      : 0;
  final fullQueue = <MusicItem>[];
  if (playlistId == null) {
    for (final item in playerService.queue) {
      final extras = item.extras;
      if (extras == null) continue;
      fullQueue.add(MusicItem.fromJson(extras));
    }
  }
  final queue = <MusicItem>[];
  var startIndex = currentIndex;
  if (fullQueue.length > 300) {
    final windowStart = (currentIndex - 150)
        .clamp(0, fullQueue.length - 300)
        .toInt();
    queue.addAll(fullQueue.sublist(windowStart, windowStart + 300));
    startIndex = currentIndex - windowStart;
  } else {
    queue.addAll(fullQueue);
  }
  final session = PlaybackSession(
    playlistId: playlistId,
    startIndex: startIndex,
    song: music,
    queue: List.unmodifiable(queue),
  );
  unawaited(store.save(session));
});

/// 启动时恢复上次播放会话：默认只加载队列并暂停，autoplay 由设置控制。
Future<void> restorePlaybackSession({
  required ProviderContainer container,
  required bool autoplay,
}) async {
  final store = container.read(playbackSessionStoreProvider);
  final playerService = container.read(playerServiceProvider);
  final queueGeneration = playerService.beginQueueReplacement();
  final session = await store.load();
  if (session == null || !playerService.ownsQueueReplacement(queueGeneration)) {
    return;
  }
  final playlistService = container.read(playlistServiceProvider);
  try {
    final playlistId = session.playlistId;
    if (playlistId != null) {
      final songCount = playlistService.getPlaylist(playlistId)?.songCount ?? 0;
      if (songCount <= 0) {
        await store.clear();
        return;
      }
      final startIndex = session.startIndex.clamp(0, songCount - 1).toInt();
      await playerService.playPagedPlaylist(
        songCount: songCount,
        startIndex: startIndex,
        playlistId: playlistId,
        autoplay: autoplay,
        userInitiated: false,
        loadPage: (offset, limit) async {
          final page = await playlistService.getSongsPage(
            playlistId,
            offset: offset,
            limit: limit,
          );
          return page.songs;
        },
        queueGeneration: queueGeneration,
      );
      return;
    }
    final queue = session.queue;
    if (queue.isEmpty) {
      await playerService.playPlaylist(
        [session.song],
        index: 0,
        autoplay: autoplay,
        userInitiated: false,
        queueGeneration: queueGeneration,
      );
    } else {
      final startIndex = session.startIndex.clamp(0, queue.length - 1).toInt();
      await playerService.playPlaylist(
        queue,
        index: startIndex,
        autoplay: autoplay,
        userInitiated: false,
        queueGeneration: queueGeneration,
      );
    }
  } catch (_) {
    if (playerService.ownsQueueReplacement(queueGeneration)) {
      await store.clear();
    }
  }
}

// 监听当前歌曲变化，自动记录到最近播放
final recentPlayRecorderProvider = Provider<void>((ref) {
  final music = ref.watch(currentMusicProvider);
  if (music != null) {
    final playlistService = ref.read(playlistServiceProvider);
    unawaited(playlistService.addToRecent(music));
  }
});

// 定时停止播放
sealed class SleepTimerState {
  const SleepTimerState();

  DateTime? get endTime => null;
}

final class SleepTimerIdle extends SleepTimerState {
  const SleepTimerIdle();
}

final class SleepTimerRunning extends SleepTimerState {
  const SleepTimerRunning(
    this.duration,
    this.scheduledEndTime, {
    this.fadeOut = true,
  });

  final Duration duration;
  final DateTime scheduledEndTime;

  /// 结束前是否渐弱，避免在安静的段落里突然静音。
  final bool fadeOut;

  @override
  DateTime get endTime => scheduledEndTime;
}

/// 播完当前这首就停。没有结束时间，界面不显示倒计时。
final class SleepTimerUntilTrackEnd extends SleepTimerState {
  const SleepTimerUntilTrackEnd({this.fadeOut = true});

  final bool fadeOut;
}

enum SleepTimerFailureReason { pauseFailed }

final class SleepTimerFailed extends SleepTimerState {
  const SleepTimerFailed(this.reason, this.duration);

  final SleepTimerFailureReason reason;
  final Duration duration;
}

class SleepTimerNotifier extends BuildlessNotifier<SleepTimerState> {
  /// The pause callback is injected by tests. Provider-hosted instances pass
  /// nothing and use the global [audioHandler] from [build].
  SleepTimerNotifier([Future<void> Function()? pause])
    : _pauseOverride = pause,
      _pause = pause ?? (() async {}),
      super(const SleepTimerIdle());

  /// 渐弱时长。太短听不出来，太长会掐掉整段副歌。
  static const Duration fadeDuration = Duration(seconds: 10);

  final Future<void> Function()? _pauseOverride;
  Future<void> Function() _pause;
  Timer? _timer;
  Timer? _fadeTimer;
  int _generation = 0;
  int _fadeGeneration = 0;
  bool _awaitingTrackEnd = false;
  bool _fadeStarted = false;

  /// 最近一次启动时的渐弱选择。`SleepTimerFailed` 里不带这个字段，
  /// 重试时若不记住它，用户关掉的渐弱会悄悄回弹成开启。
  bool _lastFadeOut = true;

  @override
  SleepTimerState build() {
    if (_pauseOverride != null) {
      _pause = _pauseOverride;
    } else {
      // `audioHandler` is a `late` global; a widget test can mount the sleep
      // timer sheet before bootstrap has assigned it.
      try {
        _pause = audioHandler.pause;
      } catch (error) {
        AppLog.instance.record(
          'player',
          'pause is a no-op for now: $error',
          level: AppLogLevel.warning,
        );
        // Leave the no-op pause in place.
      }
    }
    // 「播完这首就停」只能靠曲目切换来判断：引擎在播放结束时会立刻续上
    // 下一首，等不到 completed 状态。代价是下一首可能已经播了几十毫秒。
    ref.listen<AsyncValue<MediaItem?>>(currentMediaItemProvider, (
      previous,
      next,
    ) {
      if (!_awaitingTrackEnd) return;
      final previousId = previous?.value?.id;
      final nextId = next.value?.id;
      if (previousId == null || nextId == null || previousId == nextId) return;
      unawaited(_finish());
    });
    ref.listen<Duration>(playerPositionProvider, (_, position) {
      if (!_awaitingTrackEnd || _fadeStarted) return;
      final music = ref.read(currentMusicProvider);
      final total = music?.duration;
      if (total == null || total == Duration.zero) return;
      if (total - position <= fadeDuration) _beginFade();
    });
    return super.build();
  }

  void startTimer(Duration duration, {bool fadeOut = true}) {
    _timer?.cancel();
    _lastFadeOut = fadeOut;
    _stopFade(restore: true);
    _awaitingTrackEnd = false;
    final generation = ++_generation;
    publish(
      SleepTimerRunning(
        duration,
        DateTime.now().add(duration),
        fadeOut: fadeOut,
      ),
    );
    if (fadeOut && duration > fadeDuration * 2) {
      final delay = duration - fadeDuration;
      // 渐弱本身用独立的一次性定时器，到点才开始压音量。
      _fadeTimer?.cancel();
      _fadeTimer = Timer(delay, () {
        if (!mounted || generation != _generation) return;
        _beginFade();
      });
    }

    _timer = Timer(duration, () async {
      try {
        await _pause();
        if (!mounted || generation != _generation) return;
        _timer = null;
        _stopFade(restore: true);
        publish(const SleepTimerIdle());
      } catch (_) {
        if (!mounted || generation != _generation) return;
        _timer = null;
        _stopFade(restore: true);
        publish(
          SleepTimerFailed(SleepTimerFailureReason.pauseFailed, duration),
        );
      }
    });
  }

  /// 播完当前曲目后暂停。切歌、手动跳转都会终止定时。
  void startUntilTrackEnd({bool fadeOut = true}) {
    _timer?.cancel();
    _lastFadeOut = fadeOut;
    _timer = null;
    _stopFade(restore: true);
    _generation++;
    _awaitingTrackEnd = true;
    _fadeStarted = false;
    publish(SleepTimerUntilTrackEnd(fadeOut: fadeOut));
  }

  void retryTimer() {
    switch (value) {
      case SleepTimerFailed(:final duration):
        startTimer(duration, fadeOut: _lastFadeOut);
      case SleepTimerRunning(:final duration, :final fadeOut):
        startTimer(duration, fadeOut: fadeOut);
      case _:
        break;
    }
  }

  void cancelTimer() {
    _generation++;
    _awaitingTrackEnd = false;
    _timer?.cancel();
    _timer = null;
    _stopFade(restore: true);
    publish(const SleepTimerIdle());
  }

  bool get _shouldFade => switch (value) {
    SleepTimerRunning(:final fadeOut) => fadeOut,
    SleepTimerUntilTrackEnd(:final fadeOut) => fadeOut,
    _ => false,
  };

  void _beginFade() {
    if (!_shouldFade || _fadeStarted) return;
    _fadeStarted = true;
    final generation = ++_fadeGeneration;
    const steps = 20;
    final interval = fadeDuration ~/ steps;
    var step = 0;
    _fadeTimer?.cancel();
    _fadeTimer = Timer.periodic(interval, (timer) {
      if (!mounted || generation != _fadeGeneration) {
        timer.cancel();
        return;
      }
      step++;
      _applyTemporaryGain((1 - step / steps).clamp(0.0, 1.0).toDouble());
      if (step >= steps) timer.cancel();
    });
  }

  void _stopFade({required bool restore}) {
    _fadeGeneration++;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeStarted = false;
    if (restore) _applyTemporaryGain(1);
  }

  void _applyTemporaryGain(double gain) {
    try {
      final handler = audioHandler;
      if (handler is LxAudioHandler) handler.applyTemporaryGain(gain);
    } catch (error) {
      AppLog.instance.record(
        'player',
        'audioHandler not initialized yet: $error',
        level: AppLogLevel.warning,
      );
      // 引导还没完成，没有处理器可写。
    }
  }

  Future<void> _finish() async {
    if (!mounted) return;
    _awaitingTrackEnd = false;
    _generation++;
    try {
      await _pause();
      if (!mounted) return;
      _stopFade(restore: true);
      publish(const SleepTimerIdle());
    } catch (_) {
      if (!mounted) return;
      _stopFade(restore: true);
      publish(
        const SleepTimerFailed(
          SleepTimerFailureReason.pauseFailed,
          Duration.zero,
        ),
      );
    }
  }

  @override
  void onTeardown() {
    _generation++;
    _awaitingTrackEnd = false;
    _timer?.cancel();
    _timer = null;
    _stopFade(restore: true);
  }
}

final sleepTimerProvider =
    NotifierProvider<SleepTimerNotifier, SleepTimerState>(
      SleepTimerNotifier.new,
    );

/// 睡眠定时结束前是否渐弱。会话内有效，不落盘——它只是一个夜间开关，
/// 没有跨设备同步的价值。
final sleepTimerFadeProvider = StateProvider<bool>((ref) => true);

// 全局播放消息通知（用于展示顶部通知）
final playerMessageProvider = StateProvider<String?>((ref) => null);

abstract interface class ScrubPlayback {
  bool get playing;
  Duration get position;
  int get sourceGeneration;
  int get userIntentGeneration;
  int get interruptionGeneration;
  int get playbackStartBlockGeneration;

  Future<PreservingPauseOwner?> pauseForScrub({
    required int sourceGeneration,
    required int userIntentGeneration,
    required bool Function() stillOwnsScrub,
  });
  Future<Duration?> seekConfirmed(Duration position);
  Future<void> releaseAfterScrub(
    PreservingPauseOwner? owner, {
    required bool resumeAfter,
    required int sourceGeneration,
    required int userIntentGeneration,
    required int interruptionGeneration,
    required int startBlockGeneration,
  });
}

abstract interface class ScrubPosition {
  void freeze();
  void unfreeze(Duration position);
}

class ScrubCoordinator {
  final ScrubPlayback _playback;
  final ScrubPosition _position;
  int _generation = 0;
  final Map<int, _ScrubTransaction> _transactions = {};

  /// 暂停与 seek 的等待预算。
  ///
  /// 这条链路是「先暂停 → 再 seek → 再决定要不要恢复」，每一步都要等引擎
  /// 回话。只要其中一步的 Future 不完成，`finish` 就会一直挂在 `await` 上，
  /// 而 `_position.freeze()` 已经生效——表现就是**进度条停在被拖的位置、
  /// 时间不再走动、切歌也不刷新**（位置更新全被冻结吞掉）。
  ///
  /// 所以每一步都必须有上限：超时就当作「这一步没成功」，继续往下走，
  /// 至少把解冻和 UI 复位做完。宁可丢一次 seek，也不能让播放器卡死。
  static const pauseBudget = Duration(seconds: 2);
  static const seekBudget = Duration(seconds: 3);

  final Duration _pauseBudget;

  ScrubCoordinator(this._playback, this._position, {Duration? pauseBudget})
    : _pauseBudget = pauseBudget ?? ScrubCoordinator.pauseBudget;

  Future<int> begin() async {
    final previousTransactions = _transactions.values.toList();
    final generation = ++_generation;
    final sourceGeneration = _playback.sourceGeneration;
    final userIntentGeneration = _playback.userIntentGeneration;
    final interruptionGeneration = _playback.interruptionGeneration;
    final startBlockGeneration = _playback.playbackStartBlockGeneration;

    final pauseHeldByPrevious = previousTransactions
        .where(
          (transaction) =>
              transaction.pauseRequested && transaction.owns(_playback),
        )
        .toList(growable: false);
    final shouldPause = _playback.playing || pauseHeldByPrevious.isNotEmpty;
    // 恢复意图要在暂停**之前**取：一旦 `pauseForScrub` 生效，`playing`
    // 就变 false 了，那时再问只会得到「本来就没在播」。
    //
    // 暂停已经被前一个事务接管时（正播着拖动，中途又开了一次手势），
    // 此刻 `playing` 同样是 false，但「本来在播」这个事实只留在前一个
    // 事务里——要继承它的意图，否则连续拖动会把播放状态吃掉。
    final resumeOnRelease =
        _playback.playing ||
        pauseHeldByPrevious.any((transaction) => transaction.resumeOnRelease);
    Future<PreservingPauseOwner?> pauseFuture;
    if (shouldPause) {
      var pauseTimedOut = false;
      final rawPauseFuture = _playback.pauseForScrub(
        sourceGeneration: sourceGeneration,
        userIntentGeneration: userIntentGeneration,
        stillOwnsScrub: () => !pauseTimedOut && generation == _generation,
      );
      unawaited(
        rawPauseFuture.then(
          (lateOwner) {
            if (pauseTimedOut && lateOwner != null) {
              unawaited(
                _playback
                    .releaseAfterScrub(
                      lateOwner,
                      resumeAfter: resumeOnRelease,
                      sourceGeneration: sourceGeneration,
                      userIntentGeneration: userIntentGeneration,
                      interruptionGeneration: interruptionGeneration,
                      startBlockGeneration: startBlockGeneration,
                    )
                    .catchError((Object _, StackTrace __) {}),
              );
            }
          },
          onError: (Object _, StackTrace __) {},
        ),
      );
      pauseFuture = rawPauseFuture
          // 暂停迟迟不返回时不再等：null 等于「没拿到暂停所有权」，
          // 后面的 seek 与解冻照常进行；若底层稍后才返回 owner，上面会自动回收，
          // 防止 PreservingPauseOwner 永久泄漏导致播放死锁。
          .timeout(
            _pauseBudget,
            onTimeout: () {
              pauseTimedOut = true;
              return null;
            },
          );
    } else {
      pauseFuture = Future<PreservingPauseOwner?>.value();
    }
    // Don't freeze if a synchronous backend read or pause dispatch throws.
    _position.freeze();
    _transactions[generation] = _ScrubTransaction(
      generation: generation,
      sourceGeneration: sourceGeneration,
      userIntentGeneration: userIntentGeneration,
      interruptionGeneration: interruptionGeneration,
      startBlockGeneration: startBlockGeneration,
      pauseFuture: pauseFuture,
      pauseRequested: shouldPause,
      resumeOnRelease: resumeOnRelease,
    );
    for (final transaction in previousTransactions) {
      unawaited(
        // 按该事务开始时记录的意图释放，而不是一律恢复播放：连续拖动时
        // 旧事务本来就该「回到它来之前的样子」——它来时在暂停，就该留在
        // 暂停。
        _releaseTransaction(
          transaction,
          resumeAfter: transaction.resumeOnRelease,
        ).catchError((Object _, StackTrace __) {}),
      );
    }
    try {
      await pauseFuture;
    } catch (_) {
      if (generation == _generation) {
        _position.unfreeze(_playback.position);
      }
      _transactions.remove(generation);
      rethrow;
    }
    return generation;
  }

  Future<void> finish(
    int generation,
    Duration position, {
    required bool resumeAfter,
  }) async {
    final transaction = _transactions[generation];
    if (transaction == null) {
      ohosLog('KoyzeSeek', 'scrub finish missing transaction=$generation');
      return;
    }
    if (generation != _generation) {
      ohosLog(
        'KoyzeSeek',
        'scrub finish superseded=$generation by=$_generation',
      );
      // 已被后来者取代：按它自己的意图收尾，不要替它决定「恢复播放」。
      await _releaseTransaction(
        transaction,
        resumeAfter: transaction.resumeOnRelease,
      );
      return;
    }
    Duration? confirmed;
    try {
      await transaction.pauseFuture;
      if (generation != _generation) return;
      if (!transaction.owns(_playback)) {
        ohosLog(
          'KoyzeSeek',
          'scrub lost ownership '
              'source=${transaction.sourceGeneration}/${_playback.sourceGeneration} '
              'intent=${transaction.userIntentGeneration}/${_playback.userIntentGeneration}',
        );
        return;
      }
      ohosLog('KoyzeSeek', 'scrub dispatch generation=$generation');
      confirmed = await _playback
          .seekConfirmed(position)
          .timeout(
            seekBudget,
            onTimeout: () {
              ohosLog(
                'KoyzeSeek',
                'scrub seek timed out generation=$generation',
              );
              return null;
            },
          );
      if (generation != _generation) return;
    } finally {
      // 解冻放在释放之前：`_releaseTransaction` 同样是「等引擎回话」，
      // 万一它挂住，位置不能陪着一起卡死。顺序反过来就是「拖完进度条，
      // 时间永远不动」那个 bug。
      if (generation == _generation) {
        final actual =
            transaction.sourceGeneration == _playback.sourceGeneration
            ? confirmed ?? _playback.position
            : _playback.position;
        _position.unfreeze(actual);
      }
      await _releaseTransaction(
        transaction,
        // seek 失败时不假装播完就没播过：`confirmed == null` 说明引擎没
        // 确认落点，这时恢复播放会让界面显示的位置与实际声音对不上。
        //
        // `resumeAfter` 是调用方的否决权，`transaction.resumeOnRelease` 是
        // 「开始时本来在播」这个事实，两者都成立才恢复：
        // - 入参由调用方在抬手那一刻读取，和 `begin()` 之间隔着一次异步
        //   暂停，期间 `playing` 已经变成 false，单看它永远是「不要恢复」；
        // - 反过来只听事务里的记录，调用方显式要求「留在暂停」就会被无视。
        resumeAfter:
            resumeAfter &&
            confirmed != null &&
            transaction.resumeOnRelease &&
            transaction.owns(_playback),
      ).timeout(_pauseBudget, onTimeout: () {});
    }
  }

  Future<void> cancel(int generation) async {
    final transaction = _transactions[generation];
    if (transaction == null) return;
    final ownsCurrent = generation == _generation;
    if (ownsCurrent) _generation++;
    // 先解冻再释放，理由同 [finish]：释放要等引擎，不能让它拖住位置。
    if (ownsCurrent && _generation == generation + 1) {
      _position.unfreeze(_playback.position);
    }
    await _releaseTransaction(
      transaction,
      // 手势被打断 = 什么都没发生，回到它来之前的状态。
      resumeAfter: transaction.resumeOnRelease,
    ).timeout(_pauseBudget, onTimeout: () {});
  }

  Future<void> cancelAll() async {
    final transactions = _transactions.values.toList(growable: false);
    if (transactions.isEmpty) return;
    final cancelledGeneration = _generation;
    _generation++;
    if (_generation == cancelledGeneration + 1) {
      _position.unfreeze(_playback.position);
    }
    await Future.wait(
      transactions.map(
        (transaction) => _releaseTransaction(
          transaction,
          resumeAfter: transaction.resumeOnRelease,
        ),
      ),
    ).timeout(_pauseBudget, onTimeout: () => const <void>[]);
  }

  Future<void> _releaseTransaction(
    _ScrubTransaction transaction, {
    required bool resumeAfter,
  }) {
    return transaction.releaseFuture ??= () async {
      try {
        final owner = await transaction.pauseFuture;
        await _playback.releaseAfterScrub(
          owner,
          resumeAfter: resumeAfter,
          sourceGeneration: transaction.sourceGeneration,
          userIntentGeneration: transaction.userIntentGeneration,
          interruptionGeneration: transaction.interruptionGeneration,
          startBlockGeneration: transaction.startBlockGeneration,
        );
      } finally {
        if (identical(_transactions[transaction.generation], transaction)) {
          _transactions.remove(transaction.generation);
        }
      }
    }();
  }
}

class _ScrubTransaction {
  final int generation;
  final int sourceGeneration;
  final int userIntentGeneration;
  final int interruptionGeneration;
  final int startBlockGeneration;
  final Future<PreservingPauseOwner?> pauseFuture;

  /// 本次事务是否真的向引擎发起了暂停。
  ///
  /// 注意它不等于「事务开始时在播放」：拖动手势连续触发 [ScrubCoordinator.begin]
  /// 时，后一个事务会因为前一个还没释放而同样返回 true（它要接管那次暂停）。
  /// 判断「该不该恢复播放」必须看 [resumeOnRelease]。
  final bool pauseRequested;

  /// 释放这个事务时是否应恢复播放。
  ///
  /// 在 [ScrubCoordinator.begin] 里按**那一刻**引擎是否在播固定下来，
  /// 之后不再改。原来的实现把释放处的 `resumeAfter` 硬编码成 true，
  /// 于是「暂停状态下拖动进度条」会被强行开始播放——用户只想看看拖到
  /// 哪里，松手却响了起来。
  final bool resumeOnRelease;

  Future<void>? releaseFuture;

  _ScrubTransaction({
    required this.generation,
    required this.sourceGeneration,
    required this.userIntentGeneration,
    required this.interruptionGeneration,
    required this.startBlockGeneration,
    required this.pauseFuture,
    required this.pauseRequested,
    required this.resumeOnRelease,
  });

  bool owns(ScrubPlayback playback) =>
      sourceGeneration == playback.sourceGeneration &&
      userIntentGeneration == playback.userIntentGeneration;
}

class _HandlerScrubPlayback implements ScrubPlayback {
  final LxAudioHandler? _handler;
  final PlayerService _fallback;
  final PositionNotifier _position;

  _HandlerScrubPlayback(this._handler, this._fallback, this._position);

  @override
  bool get playing => _handler?.engine.playing ?? false;

  @override
  Duration get position => _handler?.engine.position ?? _position.position;

  @override
  int get sourceGeneration => _handler?.sourceGeneration ?? 0;

  @override
  int get userIntentGeneration => _handler?.userIntentGeneration ?? 0;

  @override
  int get interruptionGeneration => _handler?.interruptionGeneration ?? 0;

  @override
  int get playbackStartBlockGeneration =>
      _handler?.playbackStartBlockGeneration ?? 0;

  @override
  Future<PreservingPauseOwner?> pauseForScrub({
    required int sourceGeneration,
    required int userIntentGeneration,
    required bool Function() stillOwnsScrub,
  }) =>
      _handler?.pauseForScrub(
        sourceGeneration: sourceGeneration,
        userIntentGeneration: userIntentGeneration,
        stillOwnsScrub: stillOwnsScrub,
      ) ??
      Future<PreservingPauseOwner?>.value();

  @override
  Future<Duration?> seekConfirmed(Duration position) async {
    final handler = _handler;
    if (handler != null) return handler.seekConfirmed(position);
    await _fallback.seek(position);
    return null;
  }

  @override
  Future<void> releaseAfterScrub(
    PreservingPauseOwner? owner, {
    required bool resumeAfter,
    required int sourceGeneration,
    required int userIntentGeneration,
    required int interruptionGeneration,
    required int startBlockGeneration,
  }) =>
      _handler?.releaseAfterScrub(
        owner,
        resumeAfter: resumeAfter,
        sourceGeneration: sourceGeneration,
        userIntentGeneration: userIntentGeneration,
        interruptionGeneration: interruptionGeneration,
        startBlockGeneration: startBlockGeneration,
      ) ??
      Future<void>.value();
}

final scrubCoordinatorProvider = Provider<ScrubCoordinator>((ref) {
  final observe = FireAndForgetObserver();
  final position = ref.read(playerPositionProvider.notifier);
  final handler = audioHandler is LxAudioHandler
      ? audioHandler as LxAudioHandler
      : null;
  final coordinator = ScrubCoordinator(
    _HandlerScrubPlayback(handler, ref.read(playerServiceProvider), position),
    position,
  );
  ref.onDispose(() => observe(coordinator.cancelAll()));
  return coordinator;
});

final beginScrubProvider = Provider<Future<int> Function()>((ref) {
  return ref.read(scrubCoordinatorProvider).begin;
});

final finishScrubProvider =
    Provider<Future<void> Function(int, Duration, {required bool resumeAfter})>(
      (ref) {
        return ref.read(scrubCoordinatorProvider).finish;
      },
    );

final cancelScrubProvider = Provider<Future<void> Function(int)>((ref) {
  return ref.read(scrubCoordinatorProvider).cancel;
});

/// 点击歌词行：使用同一 seek 事务，避免另一套时钟。
final seekProvider = Provider<Future<void> Function(Duration)>((ref) {
  return (Duration position) async {
    final h = audioHandler is LxAudioHandler
        ? audioHandler as LxAudioHandler
        : null;
    final wasPlaying = h?.engine.playing ?? false;
    final generation = await ref.read(beginScrubProvider)();
    await ref.read(finishScrubProvider)(
      generation,
      position,
      resumeAfter: wasPlaying,
    );
  };
});
