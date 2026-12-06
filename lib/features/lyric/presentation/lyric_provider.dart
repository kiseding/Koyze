import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/state/buildless_notifier.dart';

import '../domain/lyric.dart';
import '../domain/lyric_service.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../search/presentation/search_provider.dart';

final lyricServiceProvider = Provider<LyricService>((ref) {
  // 注入 MusicSourceService 以支持统一的歌词获取逻辑
  final musicSourceService = ref.watch(musicSourceServiceProvider);
  final service = LyricService(musicSourceService);
  ref.onDispose(service.dispose);
  return service;
});

typedef LyricLoader = Future<Lyrics> Function(MusicItem music);

final lyricLoaderProvider = Provider<LyricLoader>((ref) {
  // 必须 watch：`lyricServiceProvider` 会随导入平台变化重建，旧实例连同它
  // 自己的 Dio 一起被关闭。这里若用 read，loader 会一直指向已关闭的服务，
  // 之后每一次取歌词都报「连接已关闭」，看起来像网络故障。
  return ref.watch(lyricServiceProvider).fetchLyric;
});

final currentLyricLoadProvider =
    NotifierProvider<LyricNotifier, LyricLoadState>(LyricNotifier.new);

final currentLyricProvider = Provider<Lyrics>((ref) {
  return ref.watch(currentLyricLoadProvider).lyrics;
});

class LyricLoadState {
  const LyricLoadState({
    required this.lyrics,
    this.isLoading = false,
    this.error,
    this.stackTrace,
  });

  factory LyricLoadState.empty() => LyricLoadState(lyrics: Lyrics.empty());

  final Lyrics lyrics;
  final bool isLoading;
  final Object? error;
  final StackTrace? stackTrace;
}

class LyricNotifier extends BuildlessNotifier<LyricLoadState> {
  LyricNotifier([LyricLoader? load])
    : _loadOverride = load,
      super(LyricLoadState.empty());

  final LyricLoader? _loadOverride;
  LyricLoader get _load =>
      _loadOverride ?? _resolvedLoad ?? (music) async => Lyrics.empty();
  LyricLoader? _resolvedLoad;
  LyricLoader? _lastLoader;
  int _generation = 0;
  MusicItem? _selectedMusic;
  String? _selectedLyricId;

  @override
  LyricLoadState build() {
    if (_loadOverride == null) {
      final loader = ref.watch(lyricLoaderProvider);
      // 平台配置换过之后歌词服务会重建，旧 loader 连同它的客户端一起没了。
      // 只是把新 loader 存下来还不够：当前这首歌此前已经加载过（或加载失败
      // 后停在空态），[select] 的短路会直接返回，用户于是要重启应用才看得
      // 到歌词。所以换 loader 这一趟强制重取一次。
      final swapped = _lastLoader != null && !identical(_lastLoader, loader);
      _lastLoader = loader;
      _resolvedLoad = loader;
      // Follow the current track for the lifetime of the provider.
      ref.listen<MusicItem?>(currentMusicProvider, (_, next) {
        select(next, force: swapped).ignore();
      }, fireImmediately: true);
    }
    return super.build();
  }

  String _lyricId(MusicItem music) {
    final platform = music.platform.isNotEmpty ? music.platform : music.source;
    final songId = music.songmid?.isNotEmpty == true
        ? music.songmid!
        : music.id;
    return '$platform|$songId|${music.id}';
  }

  Future<void> select(MusicItem? music, {bool force = false}) async {
    // 同一首歌的元数据刷新（如封面下载后 patchQueueArtUri 触发 mediaItem
    // 变化）不应清空并重新加载歌词，否则逐字歌词会在播放中突然消失。
    final lyricId = music == null ? null : _lyricId(music);
    if (!force && lyricId == _selectedLyricId && value.lyrics.isNotEmpty) {
      _selectedMusic = music;
      return;
    }
    final generation = ++_generation;
    _selectedMusic = music;
    _selectedLyricId = lyricId;
    publish(LyricLoadState(lyrics: Lyrics.empty(), isLoading: music != null));
    if (music == null) return;

    try {
      final lyrics = await _load(music);
      if (!_owns(generation, lyricId!)) return;
      publish(LyricLoadState(lyrics: lyrics));
    } catch (error, stackTrace) {
      if (!_owns(generation, lyricId!)) return;
      publish(
        LyricLoadState(
          lyrics: Lyrics.empty(),
          error: error,
          stackTrace: stackTrace,
        ),
      );
    }
  }

  Future<void> retry() async {
    final music = _selectedMusic;
    if (music == null) return;
    await select(music);
  }

  bool _owns(int generation, String lyricId) {
    return generation == _generation && lyricId == _selectedLyricId;
  }

  @override
  void onTeardown() {
    _generation++;
    _selectedMusic = null;
    _selectedLyricId = null;
  }
}

/// 播放进度叠加用户校准偏移后的「歌词时间轴」。
///
/// 所有歌词渲染都读它而不是直接读播放进度，偏移因此只在一处生效：换行判定、
/// 逐字填充、锁屏歌词、分享卡片全都跟着走。正值表示歌词整体推后（用户觉得
/// 歌词比人声早），所以这里是**减去**偏移。
final lyricPositionProvider = Provider<Duration>((ref) {
  final position = ref.watch(playerPositionProvider);
  final offsetMs = ref.watch(lyricOffsetProvider);
  // 保留负时间，避免设置正偏移后，0:00 的首句仍立即高亮。
  return position - Duration(milliseconds: offsetMs);
});

/// 显示用的当前行，可以在下一句开始前提前定位。
final currentLineIndexProvider = Provider<int>((ref) {
  final position = ref.watch(lyricPositionProvider);
  final lyrics = ref.watch(currentLyricProvider);
  return lyrics.getCurrentLineIndex(position);
});

/// 起始时间已到的最后一行，用于启用高亮和定位间奏呼吸点。
final timedLineIndexProvider = Provider<int>((ref) {
  final position = ref.watch(lyricPositionProvider);
  final lyrics = ref.watch(currentLyricProvider);
  return lyrics.getTimedLineIndex(position);
});
