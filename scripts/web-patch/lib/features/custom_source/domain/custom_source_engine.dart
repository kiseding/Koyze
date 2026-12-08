// The Web build delegates imported playback scripts to the same-origin server.
import 'dart:async';

import 'package:dio/browser.dart';
import 'package:dio/dio.dart';
import 'package:koyze/core/audio/playback_cache_service.dart';
import 'package:koyze/core/logging/app_log.dart';
import 'package:koyze/core/network/source_request_policy.dart';
import 'package:koyze/features/custom_source/domain/custom_source.dart';
import 'package:koyze/features/custom_source/domain/lx_source_capabilities.dart';
import 'package:koyze/features/player/domain/music_item.dart';

const String customSourceExecutionUnavailableReason =
    'Custom source execution was rejected by the synchronous safety preflight.';

bool get isCustomSourceExecutionSupported => true;

class CustomSourceEngine {
  CustomSourceEngine({
    SourceRequestPolicy? requestPolicy,
    SourceTransport? requestTransport,
  });

  final _events = StreamController<Map<String, dynamic>>.broadcast(sync: true);
  final Dio _client = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 30),
    ),
  )..httpClientAdapter = (BrowserHttpClientAdapter()..withCredentials = true);

  LxSourceCapabilities _capabilities = LxSourceCapabilities.fromInitData(null);
  CustomSource? _currentSource;
  bool _disposed = false;

  Stream<Map<String, dynamic>> get eventStream => _events.stream;
  LxSourceCapabilities get capabilities => _capabilities;

  String? effectiveMusicQuality(String platform, String requested) =>
      capabilities.effectiveQuality(platform, 'musicUrl', requested);

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await _client.post<Map<String, dynamic>>(path, data: body);
    return response.data ?? (throw StateError('empty response from $path'));
  }

  Future<bool> loadSource(CustomSource source) async {
    if (_disposed || source.script.trim().isEmpty) return false;
    if (_currentSource?.id == source.id &&
        _currentSource?.script == source.script &&
        !_capabilities.isEmpty) {
      return true;
    }
    try {
      final data = await _post('/api/sources', {
        'id': source.id,
        'name': source.name,
        'script': source.script,
      });
      if (data['ok'] == false) return false;
      _capabilities = LxSourceCapabilities.fromInitData(data);
      _currentSource = source;
      return !_capabilities.isEmpty;
    } on DioException catch (error) {
      final payload = error.response?.data;
      final reason = payload is Map ? payload['error'] : null;
      AppLog.instance.record(
        'custom_source.engine',
        'failed to register "${source.name}": ${reason ?? error.message}',
        level: AppLogLevel.error,
      );
      return false;
    }
  }

  Future<({String url, String? type})?> getMusicUrlDetailed(
    MusicItem music, {
    String quality = '320k',
  }) async {
    final platform = capabilities.playbackPlatform(music);
    final source = _currentSource;
    if (platform == null || source == null) return null;
    try {
      // 防盗链头由平台配置决定。<audio> 带不了自定义请求头，所以交给
      // 服务端随流 id 一起存放。mediaRequestHeaders 的 Referer 开关依赖
      // 目标 scheme 是 http(s)——注册端强制了这一点，这里传占位地址
      // 即可拿到平台的 UA / Referer。
      final mediaHeaders = mediaRequestHeaders(
        'https://placeholder.invalid',
        platform,
      );
      final data = await _post('/api/url', {
        'scriptId': source.id,
        'source': platform,
        'quality': quality.isEmpty ? '320k' : quality,
        'musicInfo': buildLxMobileMusicInfo(music, platform),
        'userAgent': mediaHeaders['User-Agent'],
        'referer': mediaHeaders['Referer'],
      });
      final rawUrl = data['url'];
      if (rawUrl is! String || rawUrl.isEmpty) return null;
      // /api/url 直接返回 /api/stream?id=<不透明 id>，客户端不再解析
      // 或改写 query。
      return (
        url: Uri.base.resolve(rawUrl).toString(),
        type: data['type']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _disposed = true;
    unawaited(_events.close());
    _client.close(force: true);
  }
}
