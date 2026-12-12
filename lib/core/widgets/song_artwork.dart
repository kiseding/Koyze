import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/player/domain/music_item.dart';
import '../../features/search/presentation/search_provider.dart';
import 'artwork_image.dart';

/// 补齐「列表里拿不到封面」的歌。
///
/// 有些平台的列表接口根本不返回封面字段（榜单只给 id / albumid，歌单只给
/// 歌名和专辑名），封面要按单曲再问一次平台。播放页和锁屏有 [PlayerService]
/// 那条路补，列表行却没有——于是同一首歌「大图有、小图没有」。
///
/// 这里做的事与平台无关：只看歌曲自己有没有可用封面，没有就调一次
/// `resolveArtwork`，把结果记住。同一首歌只问一次；同时最多几个请求，
/// 免得滚动列表时一屏十几行一起打出去。
class ArtworkFill {
  ArtworkFill(this._resolve, {this.maxConcurrent = 4})
    : assert(maxConcurrent > 0);

  final Future<String?> Function(MusicItem song) _resolve;
  final int maxConcurrent;

  final Map<String, String> _resolved = {};
  final Map<String, Future<String?>> _inflight = {};
  int _active = 0;
  final List<Completer<void>> _waiters = [];

  /// 当前已知可用的封面；没有则返回 null。
  ///
  /// 歌曲自带可用地址时直接用它，不必等补图。
  String? cachedFor(MusicItem song) {
    final direct = _usable(song.artwork);
    if (direct != null) return direct;
    return _resolved[song.identityKey];
  }

  /// 取封面。带地址的歌原样返回，不产生请求。
  Future<String?> resolve(MusicItem song) {
    final direct = _usable(song.artwork);
    if (direct != null) return Future<String?>.value(direct);

    final key = song.identityKey;
    final known = _resolved[key];
    if (known != null) return Future<String?>.value(known);
    final pending = _inflight[key];
    if (pending != null) return pending;

    final future = _run(song, key);
    _inflight[key] = future;
    return future;
  }

  /// 平台配置换过之后，之前算出来的地址可能失效（CDN 规则后来才写对），
  /// 丢掉重新算。
  void clear() {
    _resolved.clear();
    _inflight.clear();
  }

  Future<String?> _run(MusicItem song, String key) async {
    await _acquire();
    try {
      final url = _usable(await _resolve(song));
      if (url != null) _resolved[key] = url;
      return url;
    } catch (_) {
      return null;
    } finally {
      _release();
      // removeWhere 而不是 remove：Map 的值是 Future，`remove` 的返回值也是
      // 一个 Future，直接丢弃会触发 unawaited_futures。
      _inflight.removeWhere((pendingKey, _) => pendingKey == key);
    }
  }

  /// 地址里还留着 `{size}` 这类没替换的占位符时算「没有封面」。
  static String? _usable(String? artwork) {
    if (artwork == null) return null;
    final trimmed = artwork.trim();
    if (trimmed.isEmpty || trimmed.contains('{')) return null;
    return trimmed;
  }

  Future<void> _acquire() {
    if (_active < maxConcurrent) {
      _active++;
      return Future<void>.value();
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    return waiter.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      // 名额直接交给排队的那一个，_active 不变。
      _waiters.removeAt(0).complete();
      return;
    }
    _active--;
  }
}

final artworkFillProvider = Provider<ArtworkFill>((ref) {
  final fill = ArtworkFill(
    // 惰性转发：源服务会随导入平台重建，闭包里现取才不会打到已关闭的客户端。
    (song) => ref.read(musicSourceServiceProvider).resolveArtwork(song),
  );
  ref.listen(musicSourceServiceProvider, (_, _) => fill.clear());
  return fill;
});

/// 会自己补封面的歌曲封面图。
///
/// 用在「列表行 / 迷你播放栏」这类拿不到封面的地方；已有封面的歌与
/// [ArtworkImage] 行为一致。
class SongArtwork extends ConsumerStatefulWidget {
  const SongArtwork(
    this.song, {
    super.key,
    this.width,
    this.height,
    this.cacheWidth,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.placeholder,
    this.deferDuringEntrance = true,
  });

  final MusicItem song;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final Widget? placeholder;
  final bool deferDuringEntrance;

  @override
  ConsumerState<SongArtwork> createState() => _SongArtworkState();
}

class _SongArtworkState extends ConsumerState<SongArtwork> {
  String? _resolved;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(SongArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.identityKey != widget.song.identityKey ||
        oldWidget.song.artwork != widget.song.artwork) {
      _resolved = null;
      _requested = false;
      _request();
    }
  }

  void _request() {
    final fill = ref.read(artworkFillProvider);
    final known = fill.cachedFor(widget.song);
    if (known != null) {
      _resolved = known;
      return;
    }
    if (_requested) return;
    _requested = true;
    unawaited(
      fill.resolve(widget.song).then((url) {
        if (!mounted || url == null || url.isEmpty) return;
        setState(() => _resolved = url);
      }),
    );
  }

  String? get _url => _resolved ?? widget.song.artwork;

  @override
  Widget build(BuildContext context) {
    final url = _url;
    final placeholder = widget.placeholder;
    final Widget fallback =
        placeholder ??
        ArtworkPlaceholder(
          extent: widget.width ?? widget.height ?? 48,
        );
    if (url == null || url.trim().isEmpty) return fallback;
    return ArtworkImage(
      url,
      width: widget.width,
      height: widget.height,
      cacheWidth: widget.cacheWidth,
      fit: widget.fit,
      alignment: widget.alignment,
      deferDuringEntrance: widget.deferDuringEntrance,
      // 不把自定义占位传给 ArtworkImage：入场动效期间它应该用统一的中性
      // 占位，自定义图标只用于「确实没有封面」的情况。
      errorBuilder: (_, __, ___) => fallback,
    );
  }
}
