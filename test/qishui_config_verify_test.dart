import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/configured_platform.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_json.dart';

/// 汽水车机端搜索的真实响应样本（2026-12-01 在线抓取的一条结果）。
const _carTrack = {
  'base_info': {
    'id': '7711205818964117558',
    'name': '晴天（杰伦）',
    'duration_ms': 209664,
  },
  'related_info': {
    'artist_links': [
      {'name': '哇欣'},
    ],
    'album_link': {'name': '晴天（杰伦）'},
  },
  'display_info': {
    'cover_url': {
      'uri': 'tos-cn-v-2774c002/osZA5AMrCyAIqABrG7DFEYLAIBkf3AvHfgDbtE',
    },
  },
};

/// 网页端榜单的真实歌曲样本，字段结构与榜单/歌单接口一致。
const _chartTrack = {
  'id': '7707574371884632065',
  'name': '慌啥子嘛（赵本山版）',
  'artists': [
    {'id': '6818416771607824386', 'name': '赵本山'},
  ],
  'album': {
    'id': '7707574464686344193',
    'name': '慌啥子嘛（赵本山版）',
    'url_cover': {
      'uri': 'tos-cn-v-2774c002/oMeQNQf8MYOtRAhbe0sPAGQgNVW2Aff4rAKXAn',
    },
  },
  'duration': 189767,
};

class _QishuiAdapter implements HttpClientAdapter {
  _QishuiAdapter(this.body);

  final String body;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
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

void main() {
  final file = File(
    const String.fromEnvironment('KOYZE_PLATFORM_BUNDLE', defaultValue: 'docs/platforms-five-bundle.json'),
  );
  if (!file.existsSync()) {
    test('本地五平台交付文件的集成验证', () {}, skip: '平台配置由用户单独导入，不随仓库发布。');
    return;
  }

  late String raw;
  setUpAll(() {
    final apis = parsePlatformApisJson(file.readAsStringSync());
    expect(apis.map((api) => api.platformId), ['tx', 'kw', 'wy', 'kg', 'qishui']);
    raw = apis.singleWhere((api) => api.platformId == 'qishui').toPrettyJson();
  });

  test('汽水配置可被导入器解析，search 是取 token + 搜索的两步链', () {
    final api = parsePlatformApiJson(raw);
    expect(api.platformId, 'qishui');
    expect(api.name, '汽水音乐');

    final search = api.call('search');
    expect(search, isNotNull);
    expect(search!.chainLength, 2);
    expect(search.extract['clientToken'], 'client_token');
    expect(search.then, isNotNull);
    expect(search.terminal.response, isNotNull);
  });

  test('汽水声明了四个官方榜单且能被导入器保留', () {
    final api = parsePlatformApiJson(raw);
    expect(api.leaderboards.map((e) => e.id), [
      '7036274230471712007',
      '7060812597884869927',
      '7061475546400005410',
      '7415959718721494311',
    ]);
    expect(api.leaderboards.first.name, '热歌榜');
    // 导入平台的榜单目录要能持久化，重启后才不会凭空消失。
    final roundTrip = parsePlatformApiJson(api.toPrettyJson());
    expect(
      roundTrip.leaderboards.map((e) => e.id),
      api.leaderboards.map((e) => e.id),
    );
  });

  test('第一步渲染出真实可用的匿名 token 请求', () {
    final api = parsePlatformApiJson(raw);
    final req = api.resolve('search', {'keyword': '晴天', 'offset': 0});

    expect(req.method, 'GET');
    expect(req.uri.scheme, 'https');
    expect(req.uri.host, 'open.qishui.com');
    expect(req.uri.path, '/api/luna/v1/platform/client/token/get/');
    expect(req.query['trigger_type'], 'cold_start');
    expect(req.query['aid'], '765213');
    expect(req.query['device_platform'], 'android');
    expect(req.query['_timestamp'], isNotNull);
    expect(req.query['_nonce'], isNotNull);
    expect(req.headers.containsKey('Cookie'), isFalse);
  });

  test('第二步渲染出真实可用的车机搜索请求', () {
    final api = parsePlatformApiJson(raw);
    final search = api.call('search')!;
    final req = api.resolveCall(search.then!, {
      'keyword': '晴天',
      'offset': 0,
      'clientToken': 'test-token',
    });

    expect(req.method, 'POST');
    expect(req.uri.scheme, 'https');
    expect(req.uri.host, 'open.douyin.com');
    expect(req.uri.path, '/api/luna/v1/platform/search/');
    expect(req.query['aid'], '765213');
    expect(req.headers['access-token'], 'test-token');
    expect(req.body['q'], '晴天');
    expect('${req.body['cursor']}', '0');
    expect(req.body['search_type'], 'track');
    expect(req.body['common_params'], isA<Map>());
    // 匿名 client token 不是 Cookie，也不是客户端签名。
    expect(req.headers.containsKey('Cookie'), isFalse);
    expect(req.headers.containsKey('X-Helios'), isFalse);
  });

  test('车机搜索的字段映射能从真实响应解析出完整歌曲', () {
    final api = parsePlatformApiJson(raw);
    final map = api.call('search')!.terminal.response!;

    final payload = {
      'data': {
        'result_groups': [
          {
            'data': [
              {
                'entity': {'track': _carTrack},
              },
            ],
          },
        ],
      },
    };
    final rows = readPlatformApiList(payload, map.listPath);
    expect(rows.length, 1);
    final first = rows.first as Map;

    String field(String key) =>
        readPlatformApiStringAny(first, map.fields[key]!);

    expect(field('id'), '7711205818964117558');
    expect(field('name'), '晴天（杰伦）');
    expect(field('singer'), '哇欣');
    expect(field('album'), '晴天（杰伦）');
    expect(field('duration'), '209664');
    expect(
      field('artwork'),
      'tos-cn-v-2774c002/osZA5AMrCyAIqABrG7DFEYLAIBkf3AvHfgDbtE',
    );
    expect(map.durationUnit, 'milliseconds');

    final cover = renderPlatformApiArtwork(map.artworkTemplate, {
      for (final entry in map.fields.entries)
        entry.key: readPlatformApiStringAny(first, entry.value),
    });
    expect(
      cover,
      'https://p3-luna.douyinpic.com/img/tos-cn-v-2774c002/osZA5AMrCyAIqABrG7DFEYLAIBkf3AvHfgDbtE~tplv-b829550vbb-resize:500:500.jpg',
    );
  });

  test('榜单字段映射能从真实榜单响应解析出歌曲', () {
    final api = parsePlatformApiJson(raw);
    final map = api.call('rankSongs')!.response!;

    final payload = {
      'chart': {
        'track_ranks': [
          {
            'rank': {'rank': 1},
            'track': _chartTrack,
          },
        ],
      },
    };
    final rows = readPlatformApiList(payload, map.listPath);
    expect(rows.length, 1);
    final first = rows.first as Map;
    expect(readPlatformApiStringAny(first, map.fields['name']!), '慌啥子嘛（赵本山版）');
  });

  test('歌单搜索字段映射能从真实歌单对象解析', () {
    final api = parsePlatformApiJson(raw);
    final map = api.call('songListSearch')!.response!;
    final playlist = {
      'id': '7263726100978532363',
      'title': '汽水热歌',
      'owner': {'nickname': '汽水音乐'},
      'url_cover': {'uri': 'tos-cn-i-b829550vbb/cover'},
    };
    expect(readPlatformApiStringAny(playlist, map.fields['name']!), '汽水热歌');
    expect(readPlatformApiStringAny(playlist, map.fields['singer']!), '汽水音乐');
    final cover = renderPlatformApiArtwork(map.artworkTemplate, {
      for (final entry in map.fields.entries)
        entry.key: readPlatformApiStringAny(playlist, entry.value),
    });
    expect(
      cover,
      'https://p3-luna.douyinpic.com/img/tos-cn-i-b829550vbb/cover~tplv-b829550vbb-resize:500:500.jpg',
    );
  });

  test('汽水声明了可执行的歌单分享链接导入配置', () {
    final api = parsePlatformApiJson(raw);
    final playlist = api.playlist;

    expect(playlist, isNotNull);
    expect(playlist!.detail, 'playlistDetail');
    expect(playlist.name, 'playlist.title');
    expect(playlist.paging!.pageParam, 'cursor');
    expect(playlist.paging!.sizeParam, 'count');
    expect(playlist.paging!.pageSize, 50);
    expect(playlist.paging!.startPage, 0);
    expect(playlist.paging!.maxPages, 1);

    final request = api.resolve('playlistDetail', {
      'playlistId': '7096700219496368135',
      'limit': 50,
      'cursor': 0,
    });
    expect(request.method, 'POST');
    expect(request.uri.scheme, 'https');
    expect(request.uri.host, 'beta-luna.douyin.com');
    expect(request.uri.path, '/luna/playlist/detail');
    expect(request.body['playlist_id'], '7096700219496368135');
    expect(request.body['count'], 50);
    expect(request.body['cursor'], 0);

    final map = api.call('playlistDetail')!.response!;
    expect(map.listPath, 'media_resources[].entity.track_wrapper.track');
    expect(map.fields['id'], 'id');
    expect(map.fields['name'], 'name');
    expect(map.fields['singer'], 'artists[].name');
    expect(map.fields['album'], 'album.name');
    expect(map.fields['duration'], 'duration');
    expect(map.fields['artwork'], 'album.url_cover.uri');
    expect(map.fields['songmid'], 'id');
    expect(map.durationUnit, 'milliseconds');
  });

  test('汽水歌单可完整走过分享链接、请求体与曲目映射链路', () async {
    final api = parsePlatformApiJson(raw);
    final adapter = _QishuiAdapter(
      jsonEncode({
        'playlist': {'title': '测试歌单'},
        'media_resources': [
          {
            'entity': {
              'track_wrapper': {
                'track': {
                  'id': '6732580534901278722',
                  'name': 'Hora',
                  'artists': [
                    {'name': '红色公园'},
                  ],
                  'album': {
                    'name': 'Nesshou Summer',
                    'url_cover': {'uri': 'tos-cn-v-2774c002/example'},
                  },
                  'duration': 218133,
                },
              },
            },
          },
        ],
      }),
    );
    final platform = ConfiguredPlatform(
      api: api,
      dio: Dio()..httpClientAdapter = adapter,
    );

    final result = await platform.importPlaylistFromLink(
      'https://music.douyin.com/playlist/7096700219496368135',
    );

    expect(result, isNotNull);
    expect(result!.platformId, 'qishui');
    expect(result.playlistId, '7096700219496368135');
    expect(result.name, '测试歌单');
    expect(result.songs, hasLength(1));
    final song = result.songs.single;
    expect(song.id, '6732580534901278722');
    expect(song.songmid, '6732580534901278722');
    expect(song.name, 'Hora');
    expect(song.singer, '红色公园');
    expect(song.album, 'Nesshou Summer');
    expect(song.duration, const Duration(milliseconds: 218133));
    expect(
      song.artwork,
      'https://p3-luna.douyinpic.com/img/tos-cn-v-2774c002/example~tplv-b829550vbb-resize:500:500.jpg',
    );

    expect(adapter.requests, hasLength(1));
    final request = adapter.requests.single;
    expect(request.method, 'POST');
    expect(request.uri.host, 'beta-luna.douyin.com');
    expect(request.uri.path, '/luna/playlist/detail');
    expect(request.data, isA<Map>());
    final body = (request.data as Map).cast<String, Object?>();
    expect(body['playlist_id'], '7096700219496368135');
    expect(body['count'], 50);
    expect(body['cursor'], 0);

    platform.dispose();
  });

  test('汽水声明了歌词接口，按 track_id 取 KRC 文本', () {
    final api = parsePlatformApiJson(raw);
    final lyric = api.call('lyric');
    expect(lyric, isNotNull);

    final req = api.resolveCall(lyric!, {'id': '7707574371884632065'});
    expect(req.method, 'GET');
    expect(req.uri.scheme, 'https');
    expect(req.uri.host, 'beta-luna.douyin.com');
    expect(req.uri.path, '/luna/h5/seo_track');
    expect(req.uri.queryParameters['track_id'], '7707574371884632065');
    expect(req.uri.queryParameters['aid'], '386088');
    expect(req.uri.queryParameters['device_platform'], 'web');

    final map = lyric.response!;
    expect(map.fields['lyric'], 'lyric.content');

    const payload = {
      'lyric': {'type': 'krc', 'content': '[13760,1310]<0,280,0>哎<280,200,0>呀'},
    };
    expect(
      readPlatformApiStringAny(payload, map.fields['lyric']!),
      '[13760,1310]<0,280,0>哎<280,200,0>呀',
    );
  });
}
