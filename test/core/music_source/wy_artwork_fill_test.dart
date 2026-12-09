// 网易云（wy）搜索结果没有封面字段——平台 JSON 的搜索响应只有 album.picId，
// 拼图片地址要算 hash。JSON 里的约定是：「列表页先用占位图；缺封面时运行时
// 调 songDetail 用 al.picUrl 补一张」。这个测试锁住软件侧的补图链路对真实
// 配置确实走得通（配置取值快照自 koyze-source 的 platforms-five-bundle.json，
// 只保留影响链路的字段）：
//
// 1. 搜索映射确实产不出封面——补图的前提成立；
// 2. 带 artwork 字段但非单曲形态的接口（playlistTracks 的 {c}、rankSongs 的
//    {rankId}）会被排除，补图只选中 songDetail；
// 3. 响应里的 al.picUrl 会按 artwork.upgrades 升级成大图。
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/configured_platform.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/features/player/domain/music_item.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.body);

  final String body;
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
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 网易云配置里与封面链路有关的部分，取值与平台 JSON 一致。
PlatformApi _wyApi() => parsePlatformApiMap({
  'platform': 'wy',
  'name': '网易云音乐',
  'shortName': '网易',
  'baseUrl': 'https://interface.music.163.com',
  'artwork': {
    'hosts': ['126.net', 'music.163.com'],
    'upgrades': [
      {'pattern': r'(\?.*)?$', 'replace': '?param=1000y1000'},
    ],
    'fallbacks': [
      {'pattern': r'(\?.*)?$', 'replace': '?param=500y500'},
      {'pattern': r'\?.*$', 'replace': ''},
    ],
  },
  'calls': [
    {
      'id': 'search',
      'label': '搜索歌曲',
      'method': 'GET',
      'url': 'https://music.163.com/api/search/get/web',
      'query': {
        's': '{keyword}',
        'type': '1',
        'offset': '{offset}',
        'total': 'true',
        'limit': '{limit}',
      },
      'responseType': 'json',
      'response': {
        'listPath': 'result.songs',
        'fields': {
          'id': 'id',
          'name': 'name',
          'singer': 'artists[].name',
          'album': 'album.name',
          'duration': 'duration',
          'songmid': 'id',
        },
        'durationUnit': 'milliseconds',
      },
      'timeoutSeconds': 10,
    },
    {
      'id': 'playlistTracks',
      'label': '歌单曲目详情',
      'method': 'POST',
      'url': 'https://interface3.music.163.com/api/v3/song/detail',
      'body': {'c': '{c}'},
      'responseType': 'json',
      'response': {
        'listPath': 'songs',
        'fields': {
          'id': 'id',
          'name': 'name',
          'singer': 'ar[].name',
          'album': 'al.name',
          'duration': 'dt',
          'artwork': 'al.picUrl',
          'songmid': 'id',
        },
        'durationUnit': 'milliseconds',
      },
    },
    {
      'id': 'rankSongs',
      'label': '榜单歌曲',
      'method': 'POST',
      'url': 'https://music.163.com/api/playlist/detail',
      'body': {'id': '{rankId}'},
      'responseType': 'json',
      'response': {
        'listPath': 'result.tracks',
        'fields': {
          'id': 'id',
          'name': 'name',
          'singer': 'artists[].name',
          'album': 'album.name',
          'duration': 'duration',
          'artwork': 'album.picUrl',
          'songmid': 'id',
        },
        'durationUnit': 'milliseconds',
      },
    },
    {
      'id': 'songDetail',
      'label': '歌曲详情',
      'method': 'GET',
      'url': 'https://music.163.com/api/v3/song/detail',
      'query': {'c': '[{"id":{id}}]'},
      'headers': {'Referer': 'https://music.163.com/'},
      'responseType': 'json',
      'timeoutSeconds': 10,
      'response': {
        'listPath': 'songs[]',
        'fields': {
          'id': 'id',
          'name': 'name',
          'singer': 'ar[].name',
          'album': 'al.name',
          'duration': 'dt',
          'artwork': 'al.picUrl',
          'songmid': 'id',
        },
        'durationUnit': 'milliseconds',
      },
    },
  ],
});

ConfiguredPlatform _platform(_StubAdapter adapter) => ConfiguredPlatform(
  api: _wyApi(),
  dio: Dio()..httpClientAdapter = adapter,
);

void main() {
  test('wy 搜索映射产不出封面，补图前提成立', () async {
    final adapter = _StubAdapter(
      '{"result":{"songs":[{"id":186016,"name":"晴天",'
      '"artists":[{"name":"周杰伦"}],'
      '"album":{"name":"叶惠美","picId":109951170413587092},'
      '"duration":269000}]}}',
    );

    final items = await _platform(adapter).search('晴天', limit: 5);

    expect(items.single.name, '晴天');
    // 搜索接口只给 album.picId 数字：没有封面字段可映射。
    expect(items.single.artwork, isNull);
  });

  test('wy getArtwork 只选中 songDetail 并补出大图', () async {
    final adapter = _StubAdapter(
      '{"code":200,"songs":[{"name":"晴天","ar":[{"name":"周杰伦"}],'
      '"al":{"id":1,"name":"叶惠美",'
      '"picUrl":"https://p2.music.126.net/abc/109951170413587092.jpg"},'
      '"dt":269000}]}',
    );
    final music = MusicItem(
      id: '186016',
      name: '晴天',
      singer: '周杰伦',
      source: 'wy',
      platform: 'wy',
      songmid: '186016',
    );

    final url = await _platform(adapter).getArtwork(music);

    // artwork.upgrades 把地址升级成 1000x1000 大图。
    expect(
      url,
      'https://p2.music.126.net/abc/109951170413587092.jpg?param=1000y1000',
    );
    // 请求按歌单详情接口的形态带上歌曲 id（JSON 数组）。
    expect(adapter.lastRequest!.uri.path, '/api/v3/song/detail');
    expect(adapter.lastRequest!.uri.queryParameters['c'], '[{"id":186016}]');
  });
}