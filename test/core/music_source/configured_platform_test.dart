import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/configured_platform.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/features/player/domain/music_item.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(
    this.body, {
    this.contentType = 'application/json; charset=utf-8',
  });

  final String body;
  final String contentType;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

PlatformApi _api() => parsePlatformApiMap({
  'platform': 'migu',
  'name': '咪咕音乐',
  'shortName': '咪咕',
  'baseUrl': 'https://api.example.com',
  'calls': [
    {
      'id': 'search',
      'label': '搜索',
      'method': 'GET',
      'url': 'https://api.example.com/search',
      'query': {'q': '{keyword}', 'page': '{page}', 'limit': '{limit}'},
      'response': {
        'listPath': 'data.songs',
        'fields': {
          'id': 'id',
          'name': 'name',
          'singer': 'singers[].name',
          'album': 'album.name',
          'duration': 'durationMs',
          'hash': 'hash',
        },
        'durationUnit': 'milliseconds',
        'artworkTemplate': 'https://img.example.com/{id}.jpg',
      },
    },
    {
      'id': 'album',
      'label': '专辑曲目',
      'method': 'GET',
      'url': 'https://api.example.com/album',
      'query': {'albumId': '{albumId}'},
      'response': {
        'listPath': 'data.songs',
        'fields': {'id': 'id', 'name': 'name', 'singer': 'singer'},
      },
    },
    {
      'id': 'lyric',
      'label': '歌词',
      'method': 'GET',
      'url': 'https://api.example.com/lyric',
      'query': {'id': '{songId}'},
      'responseType': 'text',
    },
    {
      'id': 'rankCategories',
      'label': '榜单分类',
      'method': 'GET',
      'url': 'https://api.example.com/ranks',
      'response': {
        'listPath': 'data.ranks',
        'fields': {'id': 'rid', 'name': 'title', 'cover': 'pic'},
      },
    },
  ],
});

ConfiguredPlatform _platform(_StubAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  return ConfiguredPlatform(api: _api(), dio: dio);
}

void main() {
  const searchBody =
      '{"data":{"songs":['
      '{"id":101,"name":"晴天","singers":[{"name":"周杰伦"},{"name":"测试"}],'
      '"album":{"name":"叶惠美"},"durationMs":269000,"hash":"abc"},'
      '{"id":102,"name":"","singers":[{"name":"无名"}],"durationMs":1000}'
      ']}}';

  test('按配置发请求并把嵌套字段映射成歌曲', () async {
    final adapter = _StubAdapter(searchBody);
    final items = await _platform(adapter).search('晴天', page: 2, limit: 30);

    expect(items, hasLength(1));
    final item = items.single;
    expect(item.id, '101');
    expect(item.name, '晴天');
    expect(item.singer, '周杰伦/测试');
    expect(item.album, '叶惠美');
    expect(item.duration, const Duration(seconds: 269));
    expect(item.platform, 'migu');
    expect(item.source, 'migu');
    expect(item.hash, 'abc');
    // 模板里的 {id} 用映射出的 id 填充。
    expect(item.artwork, 'https://img.example.com/101.jpg');

    final request = adapter.lastRequest!;
    expect(request.uri.path, '/search');
    expect(request.uri.queryParameters['q'], '晴天');
    expect(request.uri.queryParameters['page'], '2');
    expect(request.uri.queryParameters['limit'], '30');
  });

  test('专辑接口复用同一套列表映射', () async {
    final adapter = _StubAdapter(
      '{"data":{"songs":[{"id":"a1","name":"以父之名","singer":"周杰伦"}]}}',
    );
    final items = await _platform(adapter).getAlbumSongs('88');

    expect(items.single.name, '以父之名');
    expect(adapter.lastRequest!.uri.queryParameters['albumId'], '88');
  });

  test('文本歌词原样返回', () async {
    final adapter = _StubAdapter(
      '[00:00.00]故事的小黄花',
      contentType: 'text/plain; charset=utf-8',
    );
    final platform = _platform(adapter);
    final lyric = await platform.getLyric(_music());

    expect(lyric, '[00:00.00]故事的小黄花');
    expect(adapter.lastRequest!.uri.queryParameters['id'], '101');
  });

  test('榜单分类带上平台标识与封面', () async {
    final adapter = _StubAdapter(
      '{"data":{"ranks":[{"rid":"1","title":"飙升榜",'
      '"pic":"//img.example.com/rank.jpg"}]}}',
    );
    final categories = await _platform(adapter).getLeaderboardCategories();

    expect(categories, hasLength(1));
    expect(categories.single.id, '1');
    expect(categories.single.name, '飙升榜');
    expect(categories.single.platform, 'migu');
    expect(categories.single.coverUrl, 'https://img.example.com/rank.jpg');
  });

  test('配置里没有的接口降级为空，而不是抛错', () async {
    final adapter = _StubAdapter('{}');
    final platform = _platform(adapter);

    expect(await platform.getSongListDetail('1'), isEmpty);
    expect(await platform.searchSongLists('晴天'), isEmpty);
    expect(await platform.getArtwork(_music()), isNull);
  });

  test('响应结构对不上时返回空列表', () async {
    final adapter = _StubAdapter('{"data":{"songs":"not-a-list"}}');
    expect(await _platform(adapter).search('晴天'), isEmpty);
  });

  test('歌曲缺少 id 或歌名时跳过', () async {
    final adapter = _StubAdapter(
      '{"data":{"songs":[{"id":1},{"id":2,"name":"有歌名"}]}}',
    );
    final items = await _platform(adapter).search('x');
    expect(items.map((item) => item.name), ['有歌名']);
  });
}

MusicItem _music() => MusicItem(
  id: '101',
  name: '晴天',
  singer: '周杰伦',
  source: 'migu',
  platform: 'migu',
);
