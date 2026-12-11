/// 执行用户导入的 [PlatformApi]，按配置发请求和映射元数据。
/// 播放地址由用户导入的音源脚本解析。
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../network/source_request_policy.dart';

import '../../../features/player/domain/music_item.dart';
import '../../../features/song_info/domain/song_comment.dart';
import '../../../features/lyric/domain/lyric.dart';
import 'music_platform.dart';
import 'platform_api_config.dart';
import 'platform_api_http.dart';
import 'platform_api_json.dart';
import 'platform_artwork.dart';
import 'platform_playlist_import.dart';
import 'qrc_decoder.dart';

/// 一次（可能多步的）调用结果：链头、链尾与实际响应。
///
/// 响应映射按「链尾优先、链头兜底」取：多步接口的映射常写在链头（作者眼里
/// 那是「这个接口」），单步接口两者相同。
class _SentCall {
  const _SentCall({
    required this.head,
    required this.call,
    required this.response,
  });

  final PlatformApiCall head;
  final PlatformApiCall call;
  final Response<dynamic> response;

  PlatformApiResponseMap? get responseMap => call.response ?? head.response;
}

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

  @override
  String get shortName => api.shortName.isEmpty ? api.name : api.shortName;

  @override
  String get iconUrl => api.iconUrl;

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

  /// 榜单页按 `<platform>:<id>` 索引分类，歌曲接口只需要平台内的裸 id。
  String _qualifiedLeaderboardId(String raw) {
    final prefix = '${api.platformId}:';
    return raw.startsWith(prefix) ? raw : '$prefix$raw';
  }

  String _bareLeaderboardId(String raw) {
    final prefix = '${api.platformId}:';
    return raw.startsWith(prefix) ? raw.substring(prefix.length) : raw;
  }

  /// 可直接从配置确定的目录；null 表示需要请求接口，空列表表示未配置榜单。
  List<LeaderboardCategory>? get localLeaderboardCategories {
    if (api.leaderboards.isEmpty) {
      return api.call('rankCategories') == null ? const [] : null;
    }
    return [
      for (final board in api.leaderboards)
        LeaderboardCategory(
          id: _qualifiedLeaderboardId(board.id),
          name: board.name,
          platform: api.platformId,
          coverUrl: normalizePlatformArtworkUrl(board.coverUrl),
        ),
    ];
  }

  @override
  Future<List<LeaderboardCategory>> getLeaderboardCategories() async {
    final local = localLeaderboardCategories;
    if (local != null) return local;
    try {
      final sent = await _send('rankCategories', _pagedValues(limit: 100));
      final map = sent?.responseMap;
      if (sent == null || map == null) return const [];
      final payload = _decodePayload(sent.response.data, sent.call);
      if (payload == null) return const [];
      final categories = <LeaderboardCategory>[];
      for (final raw in readPlatformApiList(payload, map.listPath)) {
        if (raw is! Map) continue;
        final id = _mapped(raw, map, 'id');
        final name = _mapped(raw, map, 'name');
        if (id.isEmpty || name.isEmpty) continue;
        final cover = _mapped(raw, map, 'cover').isEmpty
            ? _mapped(raw, map, 'artwork')
            : _mapped(raw, map, 'cover');
        categories.add(
          LeaderboardCategory(
            id: _qualifiedLeaderboardId(id),
            name: name,
            platform: api.platformId,
            coverUrl: normalizePlatformArtworkUrl(cover),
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
    final bare = _bareLeaderboardId(id);
    return _fetchItemsSafely('rankSongs', {
      'rankId': bare,
      'bangid': bare,
      'id': bare,
      'categoryId': id,
      'page': page,
      'pageIndex': page - 1,
      'offset': (page - 1) * limit,
      'limit': limit,
      'size': limit,
    }, playable: true);
  }

  Future<List<MusicItem>> getSimilarSongs(MusicItem music) =>
      _fetchItemsSafely('similar', _songValues(music), playable: true);

  Future<SongCommentsPage?> getComments(MusicItem music) async {
    try {
      final sent = await _send('comments', _songValues(music));
      final mapping = sent?.responseMap;
      if (sent == null || mapping == null) return null;
      final payload = _decodePayload(sent.response.data, sent.call);
      if (payload == null) return null;
      List<SongComment> readComments(String path) => [
        for (final row in readPlatformApiList(payload, path).whereType<Map>())
          if (_mapped(row, mapping, 'content').isNotEmpty)
            SongComment(
              id: _mapped(row, mapping, 'id'),
              userName: _mapped(row, mapping, 'author'),
              content: _mapped(row, mapping, 'content'),
              time: _commentTime(_mapped(row, mapping, 'time')),
              likedCount: int.tryParse(_mapped(row, mapping, 'likes')) ?? 0,
              avatarUrl: normalizePlatformArtworkUrl(
                _mapped(row, mapping, 'avatar'),
              ),
              replyTo: _mapped(row, mapping, 'replyTo'),
              location: _mapped(row, mapping, 'location'),
            ),
      ];
      final hotPath = mapping.fields['hotList'];
      final latest = readComments(mapping.listPath);
      return SongCommentsPage(
        hot: hotPath == null ? const [] : readComments(hotPath),
        latest: latest,
        total:
            int.tryParse(_mappedPayload(payload, mapping, 'total')) ??
            latest.length,
        hasMore: const {
          'true',
          '1',
        }.contains(_mappedPayload(payload, mapping, 'hasMore')),
      );
    } catch (error) {
      noteFailure('comments', error);
      return null;
    }
  }

  static String _mappedPayload(
    Object? payload,
    PlatformApiResponseMap mapping,
    String field,
  ) {
    final path = mapping.fields[field];
    return payload == null || path == null
        ? ''
        : readPlatformApiStringAny(payload, path);
  }

  static DateTime _commentTime(String value) {
    final number = int.tryParse(value);
    if (number != null) {
      final milliseconds = number.abs() < 100000000000 ? number * 1000 : number;
      if (milliseconds.abs() <= 8640000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(milliseconds);
      }
    }
    return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  }

  /// 带翻译的歌词。
  ///
  /// 不能只靠 [getLyric]：那里为了兼容「整段文本就是歌词」的接口，会把主歌词和
  /// 翻译拼成一段文本返回，翻译行没有自己的时间戳，解析时会被整段丢掉。这里
  /// 按配置分别读 `lyric` 与 `translation` 两个字段，交给上层按时间戳对齐。
  ///
  /// 主歌词优先取 `response.fields.lyric` 的候选路径（`yrc.lyric || lrc.lyric`
  /// 这类写法），所以平台只要在配置里声明逐字歌词字段，这里就能拿到逐字数据，
  /// 不需要为某个平台写特判。
  @override
  Future<LyricPayload?> getLyricPayload(MusicItem music) async {
    try {
      final sent = await _send('lyric', _songValues(music));
      if (sent == null) return null;
      final mapping = sent.responseMap;
      final call = sent.call;
      final data = sent.response.data;

      final String main;
      final String translation;
      if (mapping == null) {
        main = _textOf(data, call);
        translation = '';
      } else if (mapping.lyricLines != null) {
        main = _lrcFromLines(data, mapping.lyricLines!);
        translation = '';
      } else {
        final payload = _decodePayload(data, call);
        main = _textOf(
          _mappedPayload(payload, mapping, 'lyric'),
          call,
          decode: mapping.decodeFor('lyric'),
        );
        translation = _textOf(
          _mappedPayload(payload, mapping, 'translation'),
          call,
          decode: mapping.decodeFor('translation'),
        );
      }
      if (main.isEmpty && translation.isEmpty) return null;
      clearFailure();
      return LyricPayload(
        main: main,
        translation: translation.isEmpty ? null : translation,
      );
    } catch (error) {
      noteFailure('lyric', error);
      return null;
    }
  }

  @override
  Future<String?> getLyric(MusicItem music) async {
    try {
      final sent = await _send('lyric', _songValues(music));
      if (sent == null) return null;
      final mapping = sent.responseMap;
      final call = sent.call;
      final data = sent.response.data;
      final String text;
      if (mapping == null) {
        text = _textOf(data, call);
      } else if (mapping.lyricLines != null) {
        text = _lrcFromLines(data, mapping.lyricLines!);
      } else {
        final payload = _decodePayload(data, call);
        final lyric = _textOf(
          _mappedPayload(payload, mapping, 'lyric'),
          call,
          decode: mapping.decodeFor('lyric'),
        );
        final translation = _textOf(
          _mappedPayload(payload, mapping, 'translation'),
          call,
          decode: mapping.decodeFor('translation'),
        );
        text = [
          if (lyric.isNotEmpty) lyric,
          if (translation.isNotEmpty) translation,
        ].join('\n');
      }
      clearFailure();
      return text.isEmpty ? null : text;
    } catch (error) {
      noteFailure('lyric', error);
      return null;
    }
  }

  /// 把「逐行数组」形式的歌词拼成 LRC。
  ///
  /// 有些平台不返回 LRC 文本，而是 `[{time, text}, ...]`；解析器只认 LRC，
  /// 所以这里按时间轴还原，时间统一折成 `[mm:ss.xx]`。
  static String _lrcFromLines(Object? data, PlatformApiLyricLines lines) {
    final rows = readPlatformApiList(
      data,
      lines.path.endsWith('[]') ? lines.path : '${lines.path}[]',
    );
    final buffer = StringBuffer();
    for (final row in rows) {
      if (row is! Map) continue;
      final text = readPlatformApiStringAny(row, lines.text).trim();
      if (text.isEmpty) continue;
      final rawTime = readPlatformApiStringAny(row, lines.time);
      final value = double.tryParse(rawTime);
      if (value == null || value.isNaN || value.isInfinite || value < 0) {
        continue;
      }
      final total = lines.timeUnit == 'milliseconds' ? value / 1000 : value;
      final minutes = total ~/ 60;
      final seconds = total - minutes * 60;
      final stamp =
          '${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toStringAsFixed(2).padLeft(5, '0')}';
      buffer.writeln('[$stamp]$text');
    }
    return buffer.toString().trim();
  }

  /// 能补单曲封面的接口，按尝试顺序排列。
  ///
  /// 不看接口叫什么名字，只看两点：它在 `response.fields.artwork` 里声明了
  /// 「从哪个字段读封面」，并且**按单曲标识定位**（id / songId / songmid /
  /// hash），而不是按关键词、榜单 id 或歌单 id。搜索类接口也带 artwork 字段，
  /// 但它按关键词返回一串结果，拿它补单曲封面会盖成别的歌的图。
  static const _songKeyPlaceholders = {'id', 'songId', 'songmid', 'hash'};

  /// 定位范围是「一批歌」而不是单曲的占位符。
  static const _listScopedPlaceholders = {
    'keyword',
    'q',
    'rankId',
    'rankid',
    'playlistId',
    'songListId',
    'albumId',
    'albummid',
    'albumid',
    'disstid',
    'specialid',
    'pid',
  };

  /// 能用来补封面的接口。
  ///
  /// 两种形态，都按「给一首歌的标识就返回这张图的地址」判断，不看接口叫
  /// 什么名字：
  ///
  /// * 映射了 `fields.artwork`：地址是响应里的某个字段（多数平台）；
  /// * 响应体整体就是地址：`responseType` 为 `text` / `jsonp` 且没有声明
  ///   `fields.artwork`，此时 [_artworkFrom] 直接拿整段文本当 URL。酷我的
  ///   `pic.web` 就是这种——纯文本一行地址，之前因为缺 `fields.artwork`
  ///   被漏掉，`supportsArtwork` 一直是 false，封面永远补不到。
  List<String> get _artworkCallIds => [
    for (final call in api.calls)
      if (_targetsSingleSong(call) && _yieldsArtwork(call)) call.id,
  ];

  /// 这个接口的响应里能不能读出一张封面地址。
  bool _yieldsArtwork(PlatformApiCall call) {
    final map = call.response;
    if (map == null) return false;
    if (map.fields.containsKey('artwork')) return true;
    // 纯文本 / JSONP 响应且没有字段映射：整段响应就是地址。
    return map.fields.isEmpty &&
        call.responseType != PlatformApiResponseType.json;
  }

  /// 这个接口是不是「给一首歌的标识就返回这首歌」的形态。
  bool _targetsSingleSong(PlatformApiCall call) {
    final names = call.placeholderNames;
    if (names.isEmpty) return false;
    if (names.any(_listScopedPlaceholders.contains)) return false;
    return names.any(_songKeyPlaceholders.contains);
  }

  @override
  bool get supportsArtwork => _artworkCallIds.isNotEmpty;

  @override
  String? upgradedArtwork(String? artwork) =>
      upgradedArtworkUrl(artwork, api.artwork);

  @override
  List<String> artworkVariants(String? artwork) =>
      artworkVariantUrls(artwork, api.artwork);

  @override
  Future<String?> getArtwork(MusicItem music) async {
    final callIds = _artworkCallIds;
    if (callIds.isEmpty) return music.artwork;
    for (final callId in callIds) {
      final url = await _artworkFrom(callId, music);
      if (url != null) return url;
    }
    return music.artwork;
  }

  /// 用某一个接口取封面。取不到时返回 null，交给下一个接口。
  Future<String?> _artworkFrom(String callId, MusicItem music) async {
    try {
      final sent = await _send(callId, _songValues(music));
      if (sent == null) return null;
      final payload = _decodePayload(sent.response.data, sent.call);
      if (payload == null) return null;
      final map = sent.responseMap;
      final path = map?.fields['artwork'];
      // 按 id 取详情的接口（网易 /api/v3/song/detail）把结果包在 songs[] 里，
      // 列表型响应取第一条，标量响应直接读字段。
      final row = map == null
          ? payload
          : (readPlatformApiList(
                  payload,
                  map.listPath,
                ).whereType<Map>().firstOrNull ??
                payload);
      if (path != null) {
        final raw = readPlatformApiStringAny(row, path);
        final url =
            normalizePlatformArtworkUrl(raw) ??
            (map == null
                ? null
                : renderPlatformApiArtwork(map.artworkTemplate, {
                    for (final entry in map.fields.entries)
                      entry.key: readPlatformApiStringAny(row, entry.value),
                  }));
        if (url != null) return _finalizeArtwork(url);
      }
      if (sent.response.data is String) {
        final url = normalizePlatformArtworkUrl(sent.response.data as String);
        return url == null ? null : _finalizeArtwork(url);
      }
      return null;
    } catch (error) {
      noteFailure(callId, error);
      return null;
    }
  }

  /// 补到的封面再过一遍平台封面规则。
  ///
  /// 有些 CDN 只在它自己的域名下给图，换个主机名证书就对不上（地址里带的是
  /// 明文 http，规范化又会升到 https）。这类差异用 `artwork.upgrades` 改写，
  /// 规则写在哪家平台的配置里，运行时不认识任何域名。
  String _finalizeArtwork(String url) =>
      upgradedArtworkUrl(url, api.artwork) ?? url;

  // ---------------------------------------------------------------------------
  // 从分享链接导入歌单
  // ---------------------------------------------------------------------------

  /// 这个平台有没有声明「链接导入歌单」规则。
  bool get supportsPlaylistImport => api.playlist != null;

  /// 链接里的域名有没有对上这个平台的规则。
  ///
  /// 只用来排优先级：纯数字 id 的规则谁都能写，域名对得上的那个平台更可能
  /// 是用户想要的。真正的判定仍在 [importPlaylistFromLink] 里。
  bool matchesPlaylistHost(String input) {
    final spec = api.playlist;
    if (spec == null) return false;
    final lower = input.toLowerCase();
    for (final link in spec.links) {
      if (link.hosts.isEmpty) continue;
      if (link.hosts.any((host) => lower.contains(host))) return true;
    }
    return false;
  }

  /// 把一条分享链接（或裸 ID）解析成歌单。
  ///
  /// 返回 null 表示**这个平台不认识这条链接**——不是失败，调用方可以再试
  /// 别的平台。真正取数失败会抛异常，由调用方决定怎么提示。
  Future<PlatformPlaylistResult?> importPlaylistFromLink(
    String input, {
    void Function(int loaded, int total)? onProgress,
  }) async {
    final spec = api.playlist;
    if (spec == null) return null;
    final text = input.trim();
    if (text.isEmpty || text.length > maxPlaylistInputLength) return null;

    final playlistId = await _playlistIdOf(spec, text);
    if (playlistId == null) return null;

    final fieldMap = spec.response ?? _callFieldMap(spec.detail);
    // 歌单名通常就在 detail 的第一页响应里，顺手记下来，避免为了取个名字
    // 再把同一个接口请求一遍。
    Object? detailPayload;
    void capture(Object? payload) => detailPayload ??= payload;
    try {
      final songs = spec.usesBatch
          ? await _playlistSongsByBatch(spec, playlistId, onProgress, capture)
          : await _playlistSongsByDetail(
              spec,
              playlistId,
              fieldMap,
              onProgress,
              capture,
            );
      final name = await _playlistName(spec, playlistId, detailPayload);
      clearFailure();
      return PlatformPlaylistResult(
        platformId: api.platformId,
        playlistId: playlistId,
        name: name.isEmpty ? '${api.shortName}歌单' : name,
        songs: songs,
      );
    } catch (error) {
      throw noteFailure('playlist', error);
    }
  }

  PlatformApiResponseMap? _callFieldMap(String callId) {
    final call = api.call(callId);
    if (call == null) return null;
    return call.terminal.response ?? call.response;
  }

  /// 按配置里的链接规则取歌单 id。
  ///
  /// 域名规则先过一遍再跑正则：同一串数字在酷我和酷狗都能匹配时，域名是
  /// 唯一能分清它们的东西。短链（`followRedirect`）只跟一跳，且必须仍是
  /// https——配置可以让应用去请求任意地址，这一层不能放开。
  Future<String?> _playlistIdOf(PlatformApiPlaylist spec, String text) async {
    final parsedHost = Uri.tryParse(text.trim())?.host.toLowerCase() ?? '';
    for (final link in spec.links) {
      if (link.hosts.isNotEmpty) {
        if (parsedHost.isEmpty) continue;
        final matchesHost = link.hosts.any((domain) {
          final d = domain.toLowerCase();
          return parsedHost == d || parsedHost.endsWith('.$d');
        });
        if (!matchesHost) continue;
      }
      var candidate = text;
      if (link.followRedirect && _looksLikeUrl(candidate)) {
        candidate = await _followRedirect(candidate) ?? candidate;
      }
      for (final pattern in link.idPatterns) {
        final match = RegExp(pattern).firstMatch(candidate);
        if (match == null || match.groupCount < 1) continue;
        final id = match.group(1)?.trim() ?? '';
        if (id.isNotEmpty) return id;
      }
    }
    return null;
  }

  /// 判断输入是不是一条 URL。只认 `://`，不写死协议名——短链跳转只允许
  /// https，明文链接交给正则按原文匹配，不必在这里识别。
  static bool _looksLikeUrl(String value) => value.contains('://');

  /// 读一次跳转的 `Location`。相对地址按原地址补全。
  Future<String?> _followRedirect(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final literal = InternetAddress.tryParse(uri.host);
    if (literal != null && !SourceRequestPolicy.isPublicAddress(literal)) {
      return null;
    }
    try {
      final response = await _dio.get<dynamic>(
        url,
        options: Options(
          followRedirects: false,
          maxRedirects: 0,
          validateStatus: (status) => status != null && status < 400,
        ),
      );
      final location = _responseHeader(response, 'location')?.trim() ?? '';
      if (location.isEmpty) return null;
      final resolved = uri.resolve(location);
      return resolved.scheme == 'https' && resolved.userInfo.isEmpty
          ? resolved.toString()
          : null;
    } catch (_) {
      // 短链服务偶尔直接返回落地页（200）。此时原文里可能已带 id，
      // 交给后面的正则再试一次。
      return null;
    }
  }

  /// 详情接口直接给曲目：单次或按页取满。
  Future<List<MusicItem>> _playlistSongsByDetail(
    PlatformApiPlaylist spec,
    String playlistId,
    PlatformApiResponseMap? fieldMap,
    void Function(int loaded, int total)? onProgress,
    void Function(Object? payload) capture,
  ) async {
    if (fieldMap == null) {
      throw StateError('接口「${spec.detail}」没有字段映射，取不到曲目');
    }
    final paging = spec.paging;
    final items = <MusicItem>[];
    final seen = <String>{};
    if (paging == null) {
      final sent = await _send(spec.detail, {
        ..._playlistValues(playlistId),
        // 不分页说明这个接口一次给全量（酷我 `rn=1000`）。给足上限，
        // 按一页 20 条去请求会把整张歌单截断。
        'limit': 1000,
        'size': 1000,
      });
      if (sent == null) return items;
      capture(_decodePayload(sent.response.data, sent.call));
      _collectSongs(sent, fieldMap, items, seen);
      onProgress?.call(items.length, 0);
      return items;
    }

    for (var index = 0; index < paging.maxPages; index++) {
      final page = paging.startPage + index;
      final values = <String, Object?>{
        ..._playlistValues(playlistId),
        'page': page,
        'pageIndex': page - paging.startPage,
        'offset': index * paging.pageSize,
        'limit': paging.pageSize,
        'size': paging.pageSize,
      };
      // 配置点名的参数名优先：`pn` / `pagesize` 这类名字只有作者知道。
      values[paging.pageParam] = page;
      final sizeParam = paging.sizeParam;
      if (sizeParam != null) values[sizeParam] = paging.pageSize;

      final sent = await _send(spec.detail, values);
      if (sent == null) break;
      capture(_decodePayload(sent.response.data, sent.call));
      final rows = _rowsOf(sent, fieldMap);
      final before = items.length;
      _collectSongs(sent, fieldMap, items, seen);
      onProgress?.call(items.length, 0);
      // 本页没有新曲目（空页或整页重复）就停下，避免在坏接口上空转到上限。
      if (rows.isEmpty || items.length == before) break;
      if (rows.length < paging.pageSize) break;
    }
    return items;
  }

  /// 两段式：详情只给 id 数组，再按批换曲目。
  Future<List<MusicItem>> _playlistSongsByBatch(
    PlatformApiPlaylist spec,
    String playlistId,
    void Function(int loaded, int total)? onProgress,
    void Function(Object? payload) capture,
  ) async {
    final batch = spec.batch;
    if (batch == null) {
      throw StateError('platform.playlist 声明了 trackIds 却没有 batch');
    }
    final sent = await _send(spec.detail, _playlistValues(playlistId));
    if (sent == null) return const [];
    capture(_decodePayload(sent.response.data, sent.call));
    final ids = _idsOf(sent, spec.trackIds);
    if (ids.isEmpty) return const [];
    final callId = batch.call.isEmpty ? spec.detail : batch.call;
    // 字段映射属于「返回曲目的那条接口」，不是 detail：detail 的映射是给
    // trackIds 用的，拿它去解析曲目只会得到空列表。
    final map =
        spec.response ?? _callFieldMap(callId) ?? _callFieldMap(spec.detail);
    if (map == null) {
      throw StateError('批量接口没有字段映射，取不到曲目');
    }

    final chunks = <List<String>>[];
    for (var i = 0; i < ids.length; i += batch.size) {
      chunks.add(ids.sublist(i, (i + batch.size).clamp(0, ids.length)));
    }
    // 按批并发，但要按原顺序拼回去：歌单的顺序是作者排的。
    final results = List<List<MusicItem>>.generate(chunks.length, (_) => []);
    final total = ids.length;
    var loaded = 0;
    var cursor = 0;

    Future<void> worker() async {
      while (true) {
        final index = cursor++;
        if (index >= chunks.length) return;
        final chunk = chunks[index];
        final response = await _send(callId, {
          ..._playlistValues(playlistId),
          batch.idsParam: _encodeBatchIds(batch, chunk),
          'ids': chunk.join(','),
          'limit': chunk.length,
          'size': chunk.length,
        });
        if (response != null) {
          // 这里不去重：同一首歌在歌单里出现两次是作者的编排，不是脏数据。
          _collectSongs(response, map, results[index], <String>{});
        }
        loaded += chunk.length;
        onProgress?.call(loaded, total);
      }
    }

    final workers = batch.concurrency < 1 ? 1 : batch.concurrency;
    await Future.wait([
      for (var i = 0; i < workers && i < chunks.length; i++) worker(),
    ]);
    return [for (final chunk in results) ...chunk];
  }

  /// 把一批 id 变成接口要的参数串。
  ///
  /// 多数接口是 `ids=1,2,3`；网易那类要 `[{"id":1,"v":0}]` 的 JSON，所以
  /// 允许给单条 id 写模板，这里负责渲染成数组再编码。
  static String _encodeBatchIds(
    PlatformApiPlaylistBatch batch,
    List<String> chunk,
  ) {
    final template = batch.itemTemplate;
    if (template == null) {
      return batch.encode == 'json' ? jsonEncode(chunk) : chunk.join(',');
    }
    final encoded = [
      for (final id in chunk)
        // 数字 id 用数字传：网易这类接口会对字符串 id 返回空结果。
        renderPlatformApiValue(template, {'id': int.tryParse(id) ?? id}),
    ];
    return jsonEncode(encoded);
  }

  Map<String, Object?> _playlistValues(String playlistId) => {
    'playlistId': playlistId,
    'songListId': playlistId,
    'id': playlistId,
  };

  /// 曲目行按**字段映射自己的** `listPath` 取。
  ///
  /// 不能直接用 call 上的 response：`playlist.response` 允许覆盖一份映射，
  /// 两份的 listPath 可能不同（例如同一响应里既有一层包装又有裸数组）。
  List<Object?> _rowsOf(_SentCall sent, PlatformApiResponseMap map) {
    final payload = _decodePayload(sent.response.data, sent.call);
    if (payload == null) return const [];
    return readPlatformApiList(payload, map.listPath);
  }

  void _collectSongs(
    _SentCall sent,
    PlatformApiResponseMap map,
    List<MusicItem> into,
    Set<String> seen,
  ) {
    for (final raw in _rowsOf(sent, map)) {
      if (raw is! Map) continue;
      final item = _itemFromMap(raw.cast<String, dynamic>(), map, true);
      if (item == null) continue;
      if (seen.add(item.id)) into.add(item);
    }
  }

  List<String> _idsOf(_SentCall sent, String path) {
    final payload = _decodePayload(sent.response.data, sent.call);
    if (payload == null) return const [];
    final ids = <String>[];
    for (final value in readPlatformApiValues(payload, path)) {
      final text = value is Map
          ? platformApiScalarToString(value['id'])
          : platformApiScalarToString(value);
      if (text.isNotEmpty) ids.add(text);
    }
    return ids;
  }

  /// 歌单名。
  ///
  /// 名字大多和曲目在同一个响应里（[detailPayload]），只有把名字单独放一个
  /// 接口的平台（酷狗 `special/info`）才走 [PlatformApiPlaylist.nameCall]。
  Future<String> _playlistName(
    PlatformApiPlaylist spec,
    String playlistId,
    Object? detailPayload,
  ) async {
    if (spec.name.isEmpty) return '';
    final nameCall = spec.nameCall;
    if (nameCall == null) {
      return detailPayload == null
          ? ''
          : readPlatformApiStringAny(detailPayload, spec.name).trim();
    }
    final sent = await _send(nameCall, _playlistValues(playlistId));
    if (sent == null) return '';
    final payload = _decodePayload(sent.response.data, sent.call);
    if (payload == null) return '';
    return readPlatformApiStringAny(payload, spec.name).trim();
  }

  // ---------------------------------------------------------------------------
  // 请求与解析
  // ---------------------------------------------------------------------------

  @override
  MusicItem parseItem(Map<String, dynamic> raw, String source) {
    final head = api.call('search');
    final map = head == null ? null : (head.terminal.response ?? head.response);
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

  /// 按接口配置发请求，必要时执行后续步骤。
  ///
  /// 上一步的 `extract` 取到的值并入变量表，下一步的模板就能引用；取不到
  /// 值直接抛错——带着空 id 去请求只会拿到空列表，查起来更费劲。
  Future<_SentCall?> _send(String callId, Map<String, Object?> values) async {
    final head = api.call(callId);
    if (head == null) return null;
    var step = head;
    final vars = <String, Object?>{...values};
    var sent = 1;
    while (true) {
      final response = await _dio.sendPlatformApi(api.resolveCall(step, vars));
      final next = step.then;
      if (next == null) {
        return _SentCall(head: head, call: step, response: response);
      }
      if (++sent > maxPlatformApiChainSteps) {
        throw StateError('接口「$callId」超过 $maxPlatformApiChainSteps 步');
      }
      for (final entry in step.extract.entries) {
        vars[entry.key] = _extractValue(step, response, entry.key, entry.value);
      }
      step = next;
    }
  }

  // Web uses a same-origin envelope so an upstream Location cannot redirect
  // the browser and a Set-Cookie cannot write to the application's origin.
  static String? _responseHeader(Response<dynamic> response, String name) =>
      response.headers.value('x-koyze-upstream-${name.toLowerCase()}') ??
      response.headers.value(name);

  static String _extractValue(
    PlatformApiCall step,
    Response<dynamic> response,
    String key,
    String spec,
  ) {
    final trimmed = spec.trim();
    final String value;
    if (trimmed.startsWith('@header.')) {
      value =
          _responseHeader(response, trimmed.substring(8).trim())?.trim() ?? '';
    } else if (trimmed == '@status') {
      value =
          response.headers.value('x-koyze-proxy-status') ??
          '${response.statusCode ?? ''}';
    } else {
      // 这一步只是从响应里取个值给下一步用，不该被链尾的业务失败判定打断。
      value = readPlatformApiStringAny(
        _decodePayloadRaw(response.data, step),
        trimmed,
      );
    }
    if (value.isEmpty) {
      throw ArgumentError('接口「${step.id}」的 extract.$key 没有从 $trimmed 取到值');
    }
    return value;
  }

  /// 文本响应按配置解码。
  ///
  /// [decode] 是该字段自己的解码方式（`response.decode`），没有时用接口级
  /// 的 `decode`。同一份歌词响应里主歌词常常是密文、翻译是 Base64，所以
  /// 两者必须分开决定。
  static String _textOf(
    Object? data,
    PlatformApiCall call, {
    PlatformApiTextDecode? decode,
  }) {
    var text = data is String ? data.trim() : '';
    if (text.isEmpty) return '';
    switch (decode ?? call.textDecode) {
      case PlatformApiTextDecode.none:
        break;
      case PlatformApiTextDecode.base64:
        text = decodePlatformApiBase64(text)?.trim() ?? '';
      case PlatformApiTextDecode.qrc:
        text = applyQrcTextDecode(text).trim();
    }
    return text;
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
    final sent = await _send(callId, values);
    if (sent == null) return const [];
    final map = sent.responseMap;
    if (map == null) return const [];

    final payload = _decodePayload(sent.response.data, sent.call);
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
      return readPlatformApiStringAny(raw, path);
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
    final albumId = mapped('albumId');
    final releaseDate = mapped('albumReleaseDate');
    // 封面有两种来源：字段本身是完整地址，或者是裸 id 需要按模板拼。拼好之后
    // 还要套一遍平台级规则——酷狗返回的是 `.../stdmusic/{size}/...`，不替换
    // {size} 就是个坏地址，图片会一直加载失败。
    final rawArtwork =
        normalizePlatformArtworkUrl(mapped('artwork')) ??
        renderPlatformApiArtwork(map.artworkTemplate, {
          for (final entry in map.fields.entries)
            entry.key: readPlatformApiStringAny(raw, entry.value),
        });
    final artwork = upgradedArtworkUrl(rawArtwork, api.artwork) ?? rawArtwork;

    return MusicItem(
      id: songId,
      name: name,
      singer: singer.isEmpty ? '未知歌手' : singer,
      album: album,
      albumId: albumId.isEmpty ? null : albumId,
      duration: _durationOf(
        map.fields['duration'] == null
            ? null
            : readPlatformApiFirstAny(raw, map.fields['duration']!),
        map.durationUnit,
      ),
      source: api.platformId,
      platform: api.platformId,
      artwork: artwork,
      isPlayable: playable,
      songmid: songmid.isEmpty ? null : songmid,
      hash: hash.isEmpty ? null : hash,
      meta: {...raw, 'albumReleaseDate': releaseDate},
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
      // 有些平台的歌词/详情接口按时长（毫秒）匹配，与秒并存互不影响。
      'durationMs': music.duration.inMilliseconds,
      'page': 1,
      'limit': 20,
    };
  }

  static String _mapped(Map raw, PlatformApiResponseMap map, String key) {
    final path = map.fields[key];
    if (path == null || path.isEmpty) return '';
    return readPlatformApiStringAny(raw, path);
  }

  /// 把响应变成 Map / List。
  ///
  /// Dio 在 `json` 下已经解码；`text` / `jsonp` 返回的是字符串，需要自己
  /// 处理。JSONP 只剥一层 `callback(...)`，不执行任何脚本。
  ///
  /// 解出来后先过一遍业务失败判定：配了 `response.failure` 的接口用 200 回
  /// 错误码时，这里直接抛错，不让空结果冒充成功。
  Object? _decodePayload(Object? data, PlatformApiCall call) {
    final payload = _decodePayloadRaw(data, call);
    final spec = call.response?.failure;
    if (spec != null && payload != null) {
      final code = readPlatformApiStringAny(payload, spec.code);
      if (code.isNotEmpty &&
          (spec.codes.isEmpty || spec.codes.contains(code))) {
        throw StateError('接口「${call.id}」返回失败：$code');
      }
    }
    return payload;
  }

  static Object? _decodePayloadRaw(Object? data, PlatformApiCall call) {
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
      // 不是 JSON 就原样返回文本。声明成 `text` 的接口本来就可能直接回一段
      // 内容——酷我的封面接口回的是一行图片地址，这里返回 null 会让调用方
      // 以为响应为空，永远走不到「整段文本就是值」的分支。
      return call.responseType == PlatformApiResponseType.text ? text : null;
    }
  }
}
