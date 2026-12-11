import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../network/artwork_load_gate.dart';
import '../network/outbound_url.dart';
import '../storage/ttl_cache.dart';
import 'artwork_image.dart';
import '../logging/app_log.dart';

/// Disk + memory artwork cache with last-access TTL (default 12h).
class ArtworkDiskCache {
  ArtworkDiskCache({
    this.ttl = TtlCache.defaultTtl,
    ArtworkBytesLoader? loader,
    DateTime Function()? clock,
    this._rootOverride,
  }) : _loader = loader ?? ArtworkBytesLoader(),
       _clock = clock ?? DateTime.now,
       _memory = TtlCache<Uint8List>(
         ttl: ttl,
         clock: clock,
         maxEntries: 60, // 防止长会话封面字节无限膨胀
       );

  final Duration ttl;
  final ArtworkBytesLoader _loader;
  final DateTime Function() _clock;
  final String? _rootOverride;
  final TtlCache<Uint8List> _memory;
  final Map<String, DateTime> _diskTouched = {};
  final Map<String, Future<File?>> _inflight = {};
  int _writeGeneration = 0;
  String? _root;
  Future<void>? _ready;

  static ArtworkDiskCache instance = ArtworkDiskCache();

  static void configureRoot(String? root) {
    if (root == null || root.isEmpty) return;
    instance = ArtworkDiskCache(rootOverride: root);
  }

  Future<void> ensureReady() {
    return _ready ??= _init();
  }

  Future<void> _init() async {
    final base =
        _rootOverride ??
        '${(await getApplicationSupportDirectory()).path}/artwork_cache';
    final dir = Directory(base);
    await dir.create(recursive: true);
    _root = dir.path;
    // 启动时清扫上次会话崩溃/断电留下的 .part 临时文件——put() 只在
    // 正常路径的 finally 里删它们，异常退出后没人回收（C6）。
    unawaited(_sweepPartFiles(dir));
  }

  Future<void> _sweepPartFiles(Directory dir) async {
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        // 只回收自己命名的 <sha1>.<generation>.part；目录里理论上没有
        // 别的东西，但按前缀+后缀收敛，避免误删。
        final dotPart = name.lastIndexOf('.part');
        if (dotPart < 0 || dotPart + '.part'.length != name.length) continue;
        final stem = name.substring(0, dotPart);
        if (stem.length != 41 || !stem.contains('.')) continue;
        await entity.delete();
      }
    } catch (error) {
      AppLog.instance.record(
        'cache.artwork',
        'sweeping part files failed: $error',
        level: AppLogLevel.info,
      );
    }
  }

  String _keyFor(String url) =>
      sha1.convert(utf8.encode(normalizeOutboundUrl(url))).toString();

  Future<File?> fileForUrl(String url) async {
    await ensureReady();
    final root = _root;
    if (root == null) return null;
    final key = _keyFor(url);
    // 用图片扩展名 .jpg：iOS 锁屏/灵动岛的 audio_service 用
    // `UIImage imageWithContentsOfFile` 读取 artCacheFile，该 API 按扩展名
    // 识别图片格式，`.img` 会导致 artImage 为 nil、锁屏封面缺失。
    final file = File('$root/$key.jpg');
    if (!await file.exists()) return null;
    final touched = _diskTouched[key] ?? await file.lastModified();
    if (_clock().difference(touched) > ttl) {
      try {
        await file.delete();
      } catch (error) {
        AppLog.instance.record('cache.artwork', 'deleting expired artwork file failed: $error', level: AppLogLevel.info);
      }
      _diskTouched.remove(key);
      _memory.remove(key);
      return null;
    }
    final now = _clock();
    // 命中缓存时仅在距离上次触碰超过 1 小时才回写 mtime，避免每次滚动都做闪存元数据写。
    if (now.difference(touched) > const Duration(hours: 1)) {
      _diskTouched[key] = now;
      try {
        await file.setLastModified(now);
      } catch (error) {
        AppLog.instance.record(
          'cache.artwork',
          'touching artwork mtime failed: $error',
          level: AppLogLevel.info,
        );
      }
    } else {
      _diskTouched.putIfAbsent(key, () => touched);
    }
    return file;
  }

  Future<Uint8List?> bytesForUrl(String url) async {
    final key = _keyFor(url);
    final mem = _memory.get(key);
    if (mem != null) return mem;
    final file = await fileForUrl(url);
    if (file == null) return null;
    try {
      final bytes = await file.readAsBytes();
      _memory.set(key, bytes);
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<File?> put(String url, Uint8List bytes) async {
    await ensureReady();
    final root = _root;
    if (root == null) return null;
    final key = _keyFor(url);
    final file = File('$root/$key.jpg');
    final temporary = File('$root/$key.${_writeGeneration++}.part');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      try {
        await temporary.rename(file.path);
      } on FileSystemException {
        // Windows does not replace an existing destination during rename.
        if (await file.exists()) await file.delete();
        await temporary.rename(file.path);
      }
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
    _diskTouched[key] = _clock();
    _memory.set(key, bytes);
    return file;
  }

  Future<File?> ensureLocalFile(String url) async {
    final existing = await fileForUrl(url);
    if (existing != null) return existing;
    final key = _keyFor(url);
    final active = _inflight[key];
    if (active != null) return active;
    final operation = _downloadAndPut(url);
    _inflight[key] = operation;
    try {
      return await operation;
    } finally {
      if (identical(_inflight[key], operation)) {
        unawaited(_inflight.remove(key));
      }
    }
  }

  Future<File?> _downloadAndPut(String url) async {
    final requested = normalizeOutboundUrl(url);
    final candidates = <String>{
      requested,
      ...artworkFallbackUrls(requested),
    };
    Object? lastError;
    for (final candidate in candidates) {
      try {
        final resolved = normalizeOutboundUrl(candidate);
        final uri = Uri.parse(resolved);
        final headers = artworkRequestHeaders(resolved);
        // 与列表里的封面共用一份并发名额，别在预热时把带宽全占掉。
        final bytes = await artworkLoadGate.run(
          () => _loader.load(uri, headers, (_, __) {}),
        );
        if (bytes.isEmpty) continue;
        // Cache under the originally requested URL so a 404ing 1000px
        // scrape result still hits on the next lookup.
        return await put(requested, bytes);
      } catch (error) {
        lastError = error;
      }
    }
    debugPrint(
      '[ArtworkDiskCache] download failed url=$url '
      'headers=${artworkRequestHeaders(url).keys.toList()} '
      'error=$lastError',
    );
    return null;
  }

  Future<Uri?> localArtUri(String? remoteUrl) async {
    if (remoteUrl == null || remoteUrl.isEmpty) return null;
    final file = await ensureLocalFile(remoteUrl);
    if (file == null) return Uri.tryParse(normalizeOutboundUrl(remoteUrl));
    return Uri.file(file.path);
  }

  Future<void> clear() async {
    await ensureReady();
    _memory.clear();
    _diskTouched.clear();
    final root = _root;
    if (root == null) return;
    final directory = Directory(root);
    await directory.create(recursive: true);
    await for (final entity in directory.list(followLinks: false)) {
      await entity.delete(recursive: true);
    }
  }
}
