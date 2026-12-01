/// 由配置驱动的音源。
///
/// 内置四家各有一个手写 Source：字段嵌套、回退、音质 hash 都写在代码里。
/// 导入的平台没有这些代码，只有一份 `PlatformApi`：能发哪些请求、响应里
/// 哪条路径是歌名、哪个字段是 id。[ConfiguredPlatform] 就是把这份配置执行
/// 成一个 [MusicPlatform]。
///
/// 边界：
///
/// * 只做明文请求。加密接口在导入时就被拒绝，这里不处理 eapi / weapi / wbd；
/// * 只做一次请求。像酷狗「先搜歌词 id 再下载」、网易「先 trackIds 再详情」
///   这种两步接口不在导入配置的能力范围内；
/// * 拿不到音频地址。播放仍由用户导入的音源脚本解析，与内置平台一致。
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../features/player/domain/music_item.dart';
import 'music_platform.dart';
import 'platform_api_config.dart';
import 'platform_api_http.dart';
import 'platform_api_json.dart';

class ConfiguredPlatform extends MusicPlatform {
  ConfiguredPlatform({required this.api, Dio? dio}) {
    _dio = dio ?? createDio();
  }

  final PlatformApi api;
  late final Dio _dio;

  @override
  String get id => api.platformId;

  @override
  String get name => api.name;

  void dispose() => _dio.close(force: true);

  // ---------------------------------------------------------------------------
  // 搜索
  // ---------------------------------------------------------------------------

  @override
  Future<List<MusicItem>> search(
    String keyword, {
    int page = 1,
    int limit = 20,
  }) async {
    try {
      final items = await _fetchItems(
        'search',
        _pagedValues(keyword: keyword, page: page, limit: limit),
        playable: true,
      );
      clearFailure();
      return items;
    } catch (error) {
      throw noteFailure('search', error);
    }
  }

  @override
  Future<List<MusicItem>> getAlbumSongs(
    String albumId, {
    int limit = 300,
  }) async {
    final id = albumId.trim();
    if (id.isEmpty) return const [];
    return _fetchItemsSafely('album', {
      'albumId': id,
      'albumid': id,
      'id': id,
      'limit': limit,
      'size': limit,
    }, playable: true);
  }

  @override
  Future<List<MusicItem>> searchSongLists(
    String keyword, {
    int page = 1,
    int limit = 20,
  }) async {
    return _fetchItemsSafely(
      'songListSearch',
      _pagedValues(keyword: keyword, page: page, limit: limit),
      playable: false,
    );
  }

  @override
  Future<List<MusicItem>> getSongListDetail(
    String songListId, {
    int page = 1,
    int limit = 50,
  }) async {
    final id = songListId.trim();
    if (id.isEmpty) return const [];
    return _fetchItemsSafely('songListDetail', {
      'songListId': id,
      'playlistId': id,
      'id': id,
      'page': page,
      'pageIndex': page - 1,
      'offset': (page - 1) * limit,
      'limit': limit,
      'size': limit,
    }, playable: true);
  }

  // ---------------------------------------------------------------------------
  // 榜单
  // ---------------------------------------------------------------------------

  @override
  Future<List<LeaderboardCategory>> getLeaderboardCategories() async {
    final call = api.call('rankCategories');
    if (call == null) return const [];
    try {
      final response = await _dio.sendPlatformApi(
        api.resolve('rankCategories', _pagedValues(limit: 100)),
      );
      final payload = _decodePayload(response.data, call);
      final map = call.response;
      if (payload == null || map == null) return const [];
      final categories = <LeaderboardCategory>[];
      for (final raw in readPlatformApiList(payload, map.listPath)) {
        if (raw is! Map) continue;
        final id = _mapped(raw, map, 'id');
        final name = _mapped(raw, map, 'name');
        if (id.isEmpty || name.isEmpty) continue;
        categories.add(
          LeaderboardCategory(
            id: id,
            name: name,
            platform: api.platformId,
            coverUrl: normalizePlatformArtworkUrl(
              _mapped(raw, map, 'cover').isEmpty
                  ? _mapped(raw, map, 'artwork')
                  : _mapped(raw, map, 'cover'),
            ),
          ),
        );
      }
      if (categories.isNotEmpty) clearFailure();
      return categories;
    } catch (error) {
      noteFailure('rankCategories', error);
      return const [];
    }
  }

  @override
  Future<List<MusicItem>> getLeaderboardSongs(
    String leaderboardId, {
    int page = 1,
    int limit = 100,
  }) async {
    final id = leaderboardId.trim();
    if (id.isEmpty) return const [];
    return _fetchItemsSafely('rankSongs', {
      'rankId': id,
      'bangid': id,
      'id': id,
      'page': page,
      'pageIndex': page - 1,
      'offset': (page - 1) * limit,
      'limit': limit,
      'size': limit,
    }, playable: true);
  }

  // ---------------------------------------------------------------------------
  // 歌词与封面
  // ---------------------------------------------------------------------------

  @override
  Future<String?> getLyric(MusicItem music) async {
    final call = api.call('lyric');
    if (call == null) return null;
    try {
      final response = await _dio.sendPlatformApi(
        api.resolve('lyric', _songValues(music)),
      );
      clearFailure();
      final data = response.data;
      if (call.responseType == PlatformApiResponseType.text ||
          call.responseType == PlatformApiResponseType.jsonp) {
        final text = data is String ? data.trim() : '';
        return text.isEmpty ? null : text;
      }
      final payload = _decodePayload(data, call);
      final path = call.response?.fields['lyric'];
      if (payload == null || path == null) return null;
      final text = readPlatformApiString(payload, path).trim();
      return text.isEmpty ? null : text;
    } catch (error) {
      noteFailure('lyric', error);
      return null;
    }
  }

  @override
  Future<String?> getArtwork(MusicItem music) async {
    final call = api.call('artwork');
    if (call == null) return music.artwork;
    try {
      final response = await _dio.sendPlatformApi(
        api.resolve('artwork', _songValues(music)),
      );
      clearFailure();
      final payload = _decodePayload(response.data, call);
      final path = call.response?.fields['artwork'];
      if (payload != null && path != null) {
        final url = normalizePlatformArtworkUrl(
          readPlatformApiString(payload, path),
        );
        if (url != null) return url;
      }
      if (response.data is String) {
        final url = normalizePlatformArtworkUrl(response.data as String);
        if (url != null) return url;
      }
      return music.artwork;
    } catch (error) {
      noteFailure('artwork', error);
      return music.artwork;
    }
  }

  // ---------------------------------------------------------------------------
  // 请求与解析
  // ---------------------------------------------------------------------------

  @override
  MusicItem parseItem(Map<String, dynamic> raw, String source) {
    final map = api.call('search')?.response;
    final item = map == null ? null : _itemFromMap(raw, map, true);
    return item ??
        MusicItem(
          id: '',
          name: '',
          singer: '',
          source: api.platformId,
          platform: api.platformId,
        );
  }

  Future<List<MusicItem>> _fetchItemsSafely(
    String callId,
    Map<String, Object?> values, {
    required bool playable,
  }) async {
    try {
      return await _fetchItems(callId, values, playable: playable);
    } catch (error) {
      noteFailure(callId, error);
      return const [];
    }
  }

  Future<List<MusicItem>> _fetchItems(
    String callId,
    Map<String, Object?> values, {
    required bool playable,
  }) async {
    final call = api.call(callId);
    if (call == null) return const [];
    final map = call.response;
    if (map == null) return const [];

    final response = await _dio.sendPlatformApi(api.resolve(callId, values));
    final payload = _decodePayload(response.data, call);
    if (payload == null) return const [];

    final items = <MusicItem>[];
    final seen = <String>{};
    for (final raw in readPlatformApiList(payload, map.listPath)) {
      if (raw is! Map) continue;
      final item = _itemFromMap(raw.cast<String, dynamic>(), map, playable);
      if (item == null) continue;
      if (!seen.add(item.id)) continue;
      items.add(item);
    }
    return items;
  }

  MusicItem? _itemFromMap(
    Map<String, dynamic> raw,
    PlatformApiResponseMap map,
    bool playable,
  ) {
    String mapped(String key) {
      final path = map.fields[key];
      if (path == null || path.isEmpty) return '';
      return readPlatformApiString(raw, path);
    }

    final name = mapped('name');
    if (name.isEmpty) return null;

    var songId = mapped('id');
    final songmid = mapped('songmid');
    final hash = mapped('hash');
    if (songId.isEmpty) songId = songmid;
    if (songId.isEmpty) songId = hash;
    if (songId.isEmpty) return null;

    final singer = mapped('singer');
    final album = mapped('album');
    final artwork =
        normalizePlatformArtworkUrl(mapped('artwork')) ??
        renderPlatformApiArtwork(map.artworkTemplate, {
          for (final entry in map.fields.entries)
            entry.key: readPlatformApiString(raw, entry.value),
        });

    return MusicItem(
      id: songId,
      name: name,
      singer: singer.isEmpty ? '未知歌手' : singer,
      album: album,
      duration: _durationOf(
        map.fields['duration'] == null
            ? null
            : readPlatformApiFirst(raw, map.fields['duration']!),
        map.durationUnit,
      ),
      source: api.platformId,
      platform: api.platformId,
      artwork: artwork,
      isPlayable: playable,
      songmid: songmid.isEmpty ? null : songmid,
      hash: hash.isEmpty ? null : hash,
      meta: raw,
    );
  }

  static Duration _durationOf(Object? value, String unit) {
    final numeric = switch (value) {
      null => null,
      final num number => number.toDouble(),
      final String text => double.tryParse(text.trim()),
      _ => null,
    };
    if (numeric == null || numeric <= 0) return Duration.zero;
    if (unit == 'milliseconds') {
      return Duration(milliseconds: numeric.round());
    }
    return Duration(seconds: numeric.round());
  }

  Map<String, Object?> _pagedValues({
    String? keyword,
    int page = 1,
    int limit = 20,
  }) {
    return {
      if (keyword != null) ...{
        'keyword': keyword,
        'query': keyword,
        'word': keyword,
      },
      'page': page,
      'pageIndex': page - 1,
      'offset': (page - 1) * limit,
      'limit': limit,
      'size': limit,
    };
  }

  Map<String, Object?> _songValues(MusicItem music) {
    return {
      'id': music.id,
      'songId': music.id,
      'songmid': music.songmid ?? '',
      'hash': music.hash ?? '',
      'name': music.name,
      'title': music.name,
      'singer': music.singer,
      'artist': music.singer,
      'album': music.album,
      'keyword': '${music.name} ${music.singer}'.trim(),
      'duration': music.duration.inSeconds,
      'page': 1,
      'limit': 20,
    };
  }

  static String _mapped(Map raw, PlatformApiResponseMap map, String key) {
    final path = map.fields[key];
    if (path == null || path.isEmpty) return '';
    return readPlatformApiString(raw, path);
  }

  /// 把响应变成 Map / List。
  ///
  /// Dio 在 `json` 下已经解码；`text` / `jsonp` 返回的是字符串，需要自己
  /// 处理。JSONP 只剥一层 `callback(...)`，不执行任何脚本。
  static Object? _decodePayload(Object? data, PlatformApiCall call) {
    if (data is Map || data is List) return data;
    if (data is! String) return null;
    final text = data.trim();
    if (text.isEmpty) return null;
    try {
      if (call.responseType == PlatformApiResponseType.jsonp) {
        final start = text.indexOf('(');
        final end = text.lastIndexOf(')');
        if (start >= 0 && end > start) {
          return jsonDecode(text.substring(start + 1, end));
        }
      }
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }
}
