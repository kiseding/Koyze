import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../features/player/domain/music_item.dart';
import 'music_platform.dart';
import 'platform_api_catalog.dart';
import 'platform_api_config.dart';
import 'platform_api_http.dart';
import 'qrc_decoder.dart';

class SearchSuggestion {
  const SearchSuggestion({required this.text, required this.type});

  final String text;
  final String type;

  @override
  bool operator ==(Object other) =>
      other is SearchSuggestion && other.text == text && other.type == type;

  @override
  int get hashCode => Object.hash(text, type);
}

class TxSource extends MusicPlatform {
  TxSource({Dio? dio, PlatformApi? api}) : api = api ?? qqApi {
    _dio = dio ?? createDio();
    _dio.options.baseUrl = 'https://u.y.qq.com';
  }

  /// 这个平台用到的接口配置。默认是 [qqApi]。
  final PlatformApi api;

  @override
  String get id => api.platformId;

  @override
  String get name => api.name;

  late final Dio _dio;

  Future<List<SearchSuggestion>> searchSuggestions(String keyword) async {
    try {
      final response = await _dio.sendPlatformApi(
        api.resolve('suggestions', {'keyword': keyword}),
      );
      final suggestions = await compute(parseSearchSuggestions, response.data);
      clearFailure();
      return suggestions;
    } catch (error) {
      throw noteFailure('searchSuggestions', error);
    }
  }

  static List<SearchSuggestion> parseSearchSuggestions(dynamic data) {
    final body = data is String ? jsonDecode(data) : data;
    if (body is! Map ||
        (body['code'] != 0 && body['code'] != '0') ||
        body['data'] is! Map) {
      return const [];
    }
    final payload = body['data'] as Map;
    final declaredOrder = payload['order'];
    final types = declaredOrder is List
        ? declaredOrder.map((type) => type.toString()).toList()
        : const ['song', 'singer', 'album'];
    final suggestions = <SearchSuggestion>[];
    final seen = <String>{};
    for (final type in types) {
      final section = payload[type];
      final items = section is Map ? section['itemlist'] : null;
      if (items is! List) continue;
      for (final item in items) {
        if (item is! Map) continue;
        final text = item['name']?.toString().trim() ?? '';
        if (text.isEmpty || !seen.add(text.toLowerCase())) continue;
        suggestions.add(SearchSuggestion(text: text, type: type));
        if (suggestions.length == 8) return suggestions;
      }
    }
    return suggestions;
  }

  @override
  Future<List<MusicItem>> search(
    String keyword, {
    int page = 1,
    int limit = 20,
  }) async {
    try {
      final response = await _dio.sendPlatformApi(
        api.resolve('search', {
          'keyword': keyword,
          'page': page,
          'limit': limit,
        }),
      );

      final data = response.data;
      if (data == null) return [];

      final results = await compute(_parseSearchResult, data);
      clearFailure();
      return results;
    } catch (e) {
      throw noteFailure('search', e);
    }
  }

  /// 专辑曲目：`fcg_v8_album_info_cp` 一次返回整张专辑，顺序即专辑顺序。
  /// 返回项与搜索结果同构，`_staticHandleResult` 可直接复用。
  @override
  Future<List<MusicItem>> getAlbumSongs(
    String albumId, {
    int limit = 300,
  }) async {
    final mid = albumId.trim();
    if (mid.isEmpty) return const [];
    try {
      final response = await _dio.sendPlatformApi(
        api.resolve('album', {'albumId': mid}),
      );

      final raw = response.data;
      final data = raw is String ? jsonDecode(raw) : raw;
      final body = data is Map ? data['data'] : null;
      if (body is! Map) return const [];
      final list = body['list'];
      if (list is! List || list.isEmpty) return const [];

      final songs = _staticHandleResult(list);
      // 专辑接口不重复返回公开时间，这里补进 meta，供专辑页显示年份。
      final albumDate = body['aDate']?.toString().trim() ?? '';
      final albumName = body['name']?.toString().trim() ?? '';
      final cover = body['mid']?.toString().trim() ?? mid;
      clearFailure();
      if (albumDate.isEmpty && albumName.isEmpty) return songs;
      return songs
          .map((song) {
            final meta = Map<String, dynamic>.from(song.meta ?? const {});
            if (albumDate.isNotEmpty) meta['publishDate'] = albumDate;
            if (albumName.isNotEmpty) meta['albumName'] = albumName;
            return song.copyWith(
              album: song.album.isEmpty ? albumName : song.album,
              artwork: song.artwork == null || song.artwork!.isEmpty
                  ? 'https://y.gtimg.cn/music/photo_new/T002R500x500M000$cover.jpg'
                  : song.artwork,
              meta: meta,
            );
          })
          .toList(growable: false);
    } catch (e) {
      noteFailure('album', e);
      return const [];
    }
  }

  static List<MusicItem> _parseSearchResult(dynamic data) {
    final body = data is String ? jsonDecode(data) : data;
    if (body is! Map) return [];

    final song = body['data']?['song'];
    if (song is! Map) return [];

    final list = song['list'] as List<dynamic>?;
    if (list == null || list.isEmpty) return [];

    return _staticHandleResult(list);
  }

  static List<MusicItem> _staticHandleResult(List<dynamic> rawList) {
    final list = <MusicItem>[];
    for (final item in rawList) {
      final map = item as Map<String, dynamic>;

      final songmid = map['songmid'] as String? ?? '';
      if (songmid.isEmpty) continue;

      final singerList = map['singer'] as List<dynamic>? ?? [];
      final albumName = map['albumname'] as String? ?? '';
      final albumMid = map['albummid'] as String? ?? '';
      final interval = int.tryParse(map['interval']?.toString() ?? '0') ?? 0;

      list.add(
        MusicItem(
          id: songmid,
          name: (map['songname'] as String? ?? '').trim(),
          singer: _staticFormatSingerName(singerList, nameKey: 'name'),
          source: 'tx',
          platform: 'tx',
          artwork: albumMid.isNotEmpty && albumMid != '空'
              ? 'https://y.gtimg.cn/music/photo_new/T002R500x500M000$albumMid.jpg'
              : '',
          url: '',
          songmid: songmid,
          duration: Duration(seconds: interval),
          album: albumName,
          // 自定义洛雪源会读取 strMediaMid、file、pay 等平台原始字段来签发 URL。
          meta: Map<String, dynamic>.from(map),
        ),
      );
    }
    return list;
  }

  static String _staticFormatSingerName(
    List<dynamic> singers, {
    String nameKey = 'name',
  }) {
    if (singers.isEmpty) return '未知歌手';
    return singers
        .map((s) => (s as Map)[nameKey]?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .join('、');
  }

  List<MusicItem> _handleResult(List<dynamic> rawList) {
    return _staticHandleResult(rawList);
  }

  static Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) {
      return data.map((key, value) => MapEntry(key.toString(), value));
    }
    if (data is String) {
      try {
        var text = data;
        final callback = text.indexOf('(');
        if (callback != -1 && text.endsWith(')')) {
          text = text.substring(callback + 1, text.length - 1);
        }
        final decoded = jsonDecode(text);
        return decoded is Map
            ? decoded.map((key, value) => MapEntry(key.toString(), value))
            : null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  @override
  Future<String?> getLyric(MusicItem music) async {
    try {
      final qrc = await _getQrcLyric(music);
      if (qrc != null && qrc.isNotEmpty) return qrc;
    } catch (e) {
      debugPrint('[TX] QRC lyric failed: $e');
    }
    return _getLegacyLyric(music);
  }

  Future<String?> _getQrcLyric(MusicItem music) async {
    final songmid = music.songmid ?? music.id;
    if (songmid.isEmpty) return null;

    final songId = await _getSongId(songmid);
    if (songId == null) return null;

    final response = await _dio.sendPlatformApi(
      api.resolve('lyricQrc', {'songId': songId}),
    );

    final body = _asMap(response.data);
    if (body == null || body['code'] != 0) return null;

    final req = body['req'];
    if (req is! Map || req['code'] != 0) return null;
    final data = req['data'];
    if (data is! Map) return null;

    final hex = data['lyric']?.toString();
    if (hex == null || hex.isEmpty) return null;
    return decryptQrc(hex);
  }

  Future<int?> _getSongId(String songmid) async {
    final response = await _dio.sendPlatformApi(
      api.resolve('songDetail', {'songmid': songmid}),
    );
    final body = _asMap(response.data);
    final trackInfo = body?['req']?['data']?['track_info'];
    if (trackInfo is! Map) return null;
    final id = trackInfo['id'];
    if (id is int) return id;
    return int.tryParse(id?.toString() ?? '');
  }

  Future<String?> _getLegacyLyric(MusicItem music) async {
    try {
      final songmid = music.songmid ?? music.id;
      if (songmid.isEmpty) return null;

      final response = await _dio.sendPlatformApi(
        api.resolve('lyricLegacy', {'songmid': songmid}),
      );

      final body = _asMap(response.data);
      if (body == null) return null;

      final lyricBase64 = body['lyric'] as String?;
      if (lyricBase64 == null || lyricBase64.isEmpty) return null;

      return utf8.decode(base64Decode(lyricBase64));
    } catch (e) {
      noteFailure('lyric', e);
      return null;
    }
  }

  @override
  MusicItem parseItem(Map<String, dynamic> raw, String source) {
    final list = _handleResult([raw]);
    return list.isNotEmpty
        ? list.first
        : MusicItem(id: '', name: '', singer: '', source: 'tx', platform: 'tx');
  }

  @override
  Future<List<LeaderboardCategory>> getLeaderboardCategories() async {
    final base = const [
      LeaderboardCategory(id: 'tx:4', name: '流行指数榜', platform: 'tx'),
      LeaderboardCategory(id: 'tx:26', name: '热歌榜', platform: 'tx'),
      LeaderboardCategory(id: 'tx:27', name: '新歌榜', platform: 'tx'),
      LeaderboardCategory(id: 'tx:62', name: '飙升榜', platform: 'tx'),
      LeaderboardCategory(id: 'tx:28', name: '网络歌曲榜', platform: 'tx'),
      LeaderboardCategory(id: 'tx:5', name: '内地榜', platform: 'tx'),
      LeaderboardCategory(id: 'tx:3', name: '欧美榜', platform: 'tx'),
      LeaderboardCategory(id: 'tx:16', name: '韩国榜', platform: 'tx'),
    ];
    // 分类接口只返回静态分类：为 8 个榜各拉一次歌曲只为了拿一张封面，
    // 首屏要多等 8 个请求，封面由消费方按需取（榜单页用热歌榜首曲）。
    return base;
  }

  @override
  Future<List<MusicItem>> getLeaderboardSongs(
    String leaderboardId, {
    int page = 1,
    int limit = 100,
  }) async {
    try {
      final parts = leaderboardId.split(':');
      final topid = int.parse(parts.length == 2 ? parts[1] : leaderboardId);

      debugPrint('[TX] getLeaderboardSongs: topid=$topid');

      final response = await _dio.sendPlatformApi(
        api.resolve('rankSongs', {'rankId': topid, 'limit': limit}),
      );

      final body = response.data;
      debugPrint('[TX] getLeaderboardSongs response: ${body.runtimeType}');

      final bodyMap = _asMap(body);
      if (bodyMap == null) return [];

      if (bodyMap['code'] != 0) {
        debugPrint('[TX] getLeaderboardSongs: code=${bodyMap['code']}');
        return [];
      }

      final songList =
          bodyMap['toplist']?['data']?['songInfoList'] as List<dynamic>?;
      if (songList == null) {
        debugPrint('[TX] getLeaderboardSongs: no songInfoList');
        return [];
      }

      debugPrint('[TX] getLeaderboardSongs: ${songList.length} songs');

      return songList
          .map((item) => _parseItem(item as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('[TX] getLeaderboardSongs error: $e');
      return [];
    }
  }

  MusicItem _parseItem(Map<String, dynamic> item) {
    final singer = item['singer'] as List<dynamic>?;
    final singerName = singer?.map((s) => s['name'] as String).join('、') ?? '';

    final file = item['file'] as Map<String, dynamic>?;
    final albumName = item['album']?['name'] as String? ?? '';
    final albumMid = item['album']?['mid'] as String? ?? '';

    // 桌面版: 专辑名为空时用歌手封面
    String artwork;
    if (albumName.isEmpty || albumName == '空') {
      final singerMid = (singer != null && singer.isNotEmpty)
          ? singer[0]['mid'] as String? ?? ''
          : '';
      artwork = singerMid.isNotEmpty
          ? 'https://y.gtimg.cn/music/photo_new/T001R500x500M000$singerMid.jpg'
          : '';
    } else {
      artwork =
          'https://y.gtimg.cn/music/photo_new/T002R500x500M000$albumMid.jpg';
    }

    // songmid 必须是歌曲 mid。
    // 勿把 file.media_mid 写入 hash：自定义源（如聆澜）常用
    //   songId = musicInfo.hash ?? musicInfo.songmid
    // media_mid 是文件 ID，会解析出无效地址 http://wx.music.tc.qq.com/
    final songmid = item['mid']?.toString() ?? '';
    final mediaMid = file?['media_mid']?.toString() ?? '';
    return MusicItem(
      id: songmid,
      name: item['title'] as String? ?? '',
      singer: singerName,
      album: albumName,
      duration: Duration(seconds: item['interval'] as int? ?? 0),
      source: 'tx',
      platform: 'tx',
      songmid: songmid,
      hash: null,
      artwork: artwork,
      meta: {
        ...item,
        if (mediaMid.isNotEmpty) 'strMediaMid': mediaMid,
        if (mediaMid.isNotEmpty) 'media_mid': mediaMid,
        if (file != null) 'file': file,
      },
    );
  }

  void dispose() {
    _dio.close();
    closeReusedServiceClients();
  }
}
