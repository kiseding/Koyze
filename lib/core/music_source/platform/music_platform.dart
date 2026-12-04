import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../network/app_http_client.dart';
import '../../../features/lyric/domain/lyric.dart';
import '../../../features/player/domain/music_item.dart';
import 'search_suggestion.dart';

enum SourceFailureKind { offline, timeout, http, unexpected }

/// A failed source call that search can show instead of an empty song list.
class SourceFailure implements Exception {
  const SourceFailure({
    required this.platformId,
    required this.operation,
    required this.kind,
    required this.cause,
    this.statusCode,
  });

  final String platformId;
  final String operation;
  final SourceFailureKind kind;
  final Object cause;
  final int? statusCode;

  static SourceFailure classify(
    String platformId,
    String operation,
    Object error,
  ) {
    if (error is SourceFailure) return error;
    if (error is TimeoutException) {
      return SourceFailure(
        platformId: platformId,
        operation: operation,
        kind: SourceFailureKind.timeout,
        cause: error,
      );
    }
    if (error is SocketException) {
      return SourceFailure(
        platformId: platformId,
        operation: operation,
        kind: SourceFailureKind.offline,
        cause: error,
      );
    }
    if (error is DioException) {
      final status = error.response?.statusCode;
      final type = error.type;
      if (type == DioExceptionType.receiveTimeout ||
          type == DioExceptionType.sendTimeout) {
        return SourceFailure(
          platformId: platformId,
          operation: operation,
          kind: SourceFailureKind.timeout,
          cause: error,
        );
      }
      final offline =
          type == DioExceptionType.connectionError ||
          type == DioExceptionType.connectionTimeout ||
          (type == DioExceptionType.unknown && error.error is SocketException);
      if (offline) {
        return SourceFailure(
          platformId: platformId,
          operation: operation,
          kind: SourceFailureKind.offline,
          cause: error,
        );
      }
      if (status != null) {
        return SourceFailure(
          platformId: platformId,
          operation: operation,
          kind: SourceFailureKind.http,
          cause: error,
          statusCode: status,
        );
      }
    }
    return SourceFailure(
      platformId: platformId,
      operation: operation,
      kind: SourceFailureKind.unexpected,
      cause: error,
    );
  }

  String get message {
    switch (kind) {
      case SourceFailureKind.offline:
        return '网络不可用，请检查连接后再试';
      case SourceFailureKind.timeout:
        return '音源响应超时';
      case SourceFailureKind.http:
        return statusCode == null ? '音源接口返回错误' : '音源接口返回错误（$statusCode）';
      case SourceFailureKind.unexpected:
        return '音源暂时不可用';
    }
  }

  @override
  String toString() => message;
}

class LeaderboardCategory {
  final String id;
  final String name;
  final String? platform;
  final String? coverUrl;
  const LeaderboardCategory({
    required this.id,
    required this.name,
    this.platform,
    this.coverUrl,
  });

  LeaderboardCategory copyWith({
    String? id,
    String? name,
    String? platform,
    String? coverUrl,
  }) {
    return LeaderboardCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      coverUrl: coverUrl ?? this.coverUrl,
    );
  }
}

abstract class MusicPlatform {
  String get id;
  String get name;

  /// 界面上的短名（胶囊、下拉）。没单独给时就用全名。
  String get shortName => name;

  /// Last classified failure. Search throws it; other calls keep a degraded
  /// empty result but leave this set so the UI can tell "no such song" from
  /// "the source failed".
  SourceFailure? lastFailure;

  SourceFailure noteFailure(String operation, Object error) {
    final failure = SourceFailure.classify(id, operation, error);
    lastFailure = failure;
    debugPrint('[source:$id] $operation ${failure.kind.name} ${failure.cause}');
    return failure;
  }

  void clearFailure() => lastFailure = null;

  Future<List<MusicItem>> search(
    String keyword, {
    int page = 1,
    int limit = 20,
  });

  /// 搜索建议。默认从搜索结果里抽取歌名，任何导入平台都自动具备该能力；
  /// 有专门建议接口的平台可以覆盖它。
  Future<List<SearchSuggestion>> searchSuggestions(String keyword) async {
    try {
      final items = await search(keyword, page: 1, limit: 8);
      final seen = <String>{};
      final result = <SearchSuggestion>[];
      for (final item in items) {
        final text = item.name.trim();
        if (text.isEmpty || !seen.add(text.toLowerCase())) continue;
        result.add(SearchSuggestion(text: text, type: 'song'));
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  // 平台只提供元数据（搜索、歌单、榜单、歌词、封面）。
  //
  // 本项目不内置、也不实现任何音频地址解析：播放链接一律由用户自行导入
  // 并在设置中启用的音源脚本提供。故意不在这里定义 getMusicUrl 之类的
  // 方法，避免以后又把取址逻辑塞回内置平台。
  Future<String?> getLyric(MusicItem music);

  /// 带翻译 / 音译的歌词。
  ///
  /// 默认实现只是把 [getLyric] 包一层，实现方按需覆盖：只有能一次请求同时
  /// 拿到多个字段的平台（目前是网易）才值得重写，其他平台维持原样即可。
  Future<LyricPayload?> getLyricPayload(MusicItem music) async {
    final main = await getLyric(music);
    if (main == null || main.isEmpty) return null;
    return LyricPayload(main: main);
  }

  Future<String?> getArtwork(MusicItem music) async => null;

  /// 能否为封面单独补一次请求。
  ///
  /// 刮削据此决定「搜索结果里的封面是不是缩略图、要不要再问一次高清地址」。
  /// 判断依据是平台声明了 `artwork` 接口，不看平台 id。
  bool get supportsArtwork => false;

  /// 按平台配置改写封面地址（升级到更大尺寸）。没有规则时返回 null。
  String? upgradedArtwork(String? artwork) => null;

  /// 封面备用候选地址，供播放器逐个重试。
  List<String> artworkVariants(String? artwork) =>
      artwork == null || artwork.isEmpty ? const [] : [artwork];

  // 歌单搜索接口（可选实现）
  Future<List<MusicItem>> searchSongLists(
    String keyword, {
    int page = 1,
    int limit = 20,
  }) async => [];
  // 歌单详情接口（可选实现）
  Future<List<MusicItem>> getSongListDetail(
    String songListId, {
    int page = 1,
    int limit = 50,
  }) async => [];

  /// 专辑曲目（可选实现）。
  ///
  /// 与搜索的区别是：专辑接口按专辑自身返回完整曲目和正规顺序，
  /// 不受搜索命中率影响。[albumId] 由各平台自己的字段提供
  /// （QQ 的 albummid、网易的专辑 id、酷狗的 AlbumID）。
  /// 平台不支持或请求失败时返回空列表，由调用方回退。
  Future<List<MusicItem>> getAlbumSongs(
    String albumId, {
    int limit = 300,
  }) async => [];

  // 排行榜接口（可选实现）
  Future<List<LeaderboardCategory>> getLeaderboardCategories() async => [];
  Future<List<MusicItem>> getLeaderboardSongs(
    String leaderboardId, {
    int page = 1,
    int limit = 100,
  }) async => [];

  Dio createDio() {
    return AppHttpClient.create(
      options: BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
        },
      ),
    );
  }

  final Map<String, Dio> _reusedServiceClients = {};

  Dio createDioForService({
    Duration? connectTimeout,
    Duration? receiveTimeout,
    Map<String, dynamic>? headers,
  }) {
    final connect = connectTimeout ?? const Duration(seconds: 8);
    final receive = receiveTimeout ?? const Duration(seconds: 10);
    final headerEntries = (headers ?? const <String, dynamic>{}).entries.toList(
      growable: false,
    )..sort((a, b) => a.key.compareTo(b.key));
    final key =
        '${connect.inMilliseconds}|${receive.inMilliseconds}|'
        '${headerEntries.map((entry) => '${entry.key}=${entry.value}').join('&')}';
    return _reusedServiceClients.putIfAbsent(key, () {
      return AppHttpClient.create(
        options: BaseOptions(
          connectTimeout: connect,
          receiveTimeout: receive,
          headers: headers,
        ),
      );
    });
  }

  void closeReusedServiceClients() {
    for (final client in _reusedServiceClients.values) {
      client.close(force: true);
    }
    _reusedServiceClients.clear();
  }

  MusicItem parseItem(Map<String, dynamic> raw, String source);
}
