import 'dart:convert';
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
    // 榜单页按 <platform>:<id> 索引，歌曲接口再剥掉这层前缀。
    expect(categories.single.id, 'migu:1');
    expect(categories.single.name, '飙升榜');
    expect(categories.single.platform, 'migu');
    expect(categories.single.coverUrl, 'https://img.example.com/rank.jpg');
  });

  test('导入平台自带榜单目录时无需请求分类接口', () async {
    final adapter = _QueueAdapter([]);
    final api = parsePlatformApiMap({
      'platform': 'demo3',
      'name': '示例平台',
      'shortName': '示例',
      'baseUrl': 'https://api.example.com',
      'leaderboards': [
        {'id': '100', 'name': '热歌榜'},
        {
          'id': 'demo3:200',
          'name': '新歌榜',
          'coverUrl': 'https://img.example.com/new.jpg',
        },
      ],
      'calls': [
        _minimalSearchCall(),
        {
          'id': 'rankSongs',
          'method': 'GET',
          'url': '/rank',
          'query': {'id': '{id}'},
          'response': {
            'listPath': 'data.songs',
            'fields': {'id': 'id', 'name': 'name'},
          },
        },
      ],
    });
    final categories = await _platformWith(
      api,
      adapter,
    ).getLeaderboardCategories();

    expect(categories.map((e) => e.id), ['demo3:100', 'demo3:200']);
    expect(categories.last.coverUrl, 'https://img.example.com/new.jpg');
    expect(adapter.requests, isEmpty);
  });

  test('榜单歌曲请求只带平台内的裸 id', () async {
    final adapter = _QueueAdapter([
      const _FakeResponse('{"data":{"songs":[{"id":"1","name":"晴天"}]}}'),
    ]);
    final api = parsePlatformApiMap({
      'platform': 'demo3',
      'name': '示例平台',
      'shortName': '示例',
      'baseUrl': 'https://api.example.com',
      'calls': [
        _minimalSearchCall(),
        {
          'id': 'rankSongs',
          'method': 'GET',
          'url': '/rank',
          'query': {'id': '{id}', 'categoryId': '{categoryId}'},
          'response': {
            'listPath': 'data.songs',
            'fields': {'id': 'id', 'name': 'name'},
          },
        },
      ],
    });
    final items = await _platformWith(
      api,
      adapter,
    ).getLeaderboardSongs('demo3:100');

    expect(items.single.name, '晴天');
    expect(adapter.requests.last.uri.queryParameters['id'], '100');
    expect(
      adapter.requests.last.uri.queryParameters['categoryId'],
      'demo3:100',
    );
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

  group('按需补封面', () {
    // 只有「按单曲标识取详情」的接口才能补封面。搜索接口也带 artwork 字段，
    // 但它按关键词给一串结果，用它会拿错歌的图。
    ConfiguredPlatform withCalls(
      List<Map<String, dynamic>> calls,
      _QueueAdapter adapter,
    ) => _platformWith(_queueApi(calls), adapter);

    test('搜索接口不参与补封面，没有详情接口时不支持', () {
      final platform = withCalls([
        _minimalSearchCall()..['response']['fields']['artwork'] = 'pic',
      ], _QueueAdapter([const _FakeResponse('{}')]));

      expect(platform.supportsArtwork, isFalse);
    });

    test('按歌曲 id 取详情的接口可以补封面', () async {
      final adapter = _QueueAdapter([
        const _FakeResponse(
          '{"songs":[{"id":"9","al":{"picUrl":"https://img.example.com/9.jpg"}}]}',
        ),
      ]);
      final platform = withCalls([
        _minimalSearchCall(),
        {
          'id': 'songDetail',
          'label': '歌曲详情',
          'method': 'GET',
          'url': '/song/detail',
          'query': {'c': '[{"id":{id}}]'},
          'response': {
            'listPath': 'songs[]',
            'fields': {'id': 'id', 'name': 'name', 'artwork': 'al.picUrl'},
          },
        },
      ], adapter);

      expect(platform.supportsArtwork, isTrue);
      expect(
        await platform.getArtwork(_music()),
        'https://img.example.com/9.jpg',
      );
    });

    test('详情接口拿不到封面时保留歌曲原有的封面', () async {
      final adapter = _QueueAdapter([const _FakeResponse('{"songs":[]}')]);
      final platform = withCalls([
        _minimalSearchCall(),
        {
          'id': 'songDetail',
          'method': 'GET',
          'url': '/song/detail',
          'query': {'id': '{id}'},
          'response': {
            'fields': {'id': 'id', 'artwork': 'al.picUrl'},
          },
        },
      ], adapter);
      final music = MusicItem(
        id: '101',
        name: '晴天',
        singer: '周杰伦',
        source: 'demo2',
        platform: 'demo2',
        artwork: 'https://img.example.com/original.jpg',
      );

      expect(await platform.getArtwork(music), music.artwork);
    });

    test('相对路径封面按模板补前缀后可访问', () async {
      final adapter = _QueueAdapter([
        const _FakeResponse(
          '{"data":{"songs":[{"id":"9","name":"晴天","pic":"120/75/54/9.jpg"}]}}',
        ),
      ]);
      final platform = withCalls([
        {
          'id': 'search',
          'method': 'GET',
          'url': '/search',
          'query': {'kw': '{keyword}'},
          'response': {
            'listPath': 'data.songs',
            'fields': {'id': 'id', 'name': 'name', 'artwork': 'pic'},
            'artworkTemplate': 'https://img.example.com/cover/{artwork}',
          },
        },
      ], adapter);

      final items = await platform.search('晴天');
      expect(
        items.single.artwork,
        'https://img.example.com/cover/120/75/54/9.jpg',
      );
    });

    test('纯文本响应直接就是地址时也能补封面', () async {
      // 酷我 pic.web 就是这种形态：`responseType: text`，响应体一行图片地址，
      // 没有任何字段映射。早期只认 `fields.artwork`，这类接口被判成
      // 不支持补封面，封面于是永远空着。
      final adapter = _QueueAdapter([
        const _FakeResponse('https://img.example.com/pic/9.jpg'),
      ]);
      final platform = withCalls([
        _minimalSearchCall(),
        {
          'id': 'artwork',
          'label': '封面',
          'method': 'GET',
          'url': '/pic',
          'query': {'rid': '{songId}'},
          'responseType': 'text',
          'response': const <String, dynamic>{},
        },
      ], adapter);

      expect(platform.supportsArtwork, isTrue);
      expect(
        await platform.getArtwork(_music()),
        'https://img.example.com/pic/9.jpg',
      );
    });

    test('纯文本接口回的不是地址时不补封面', () async {
      final adapter = _QueueAdapter([const _FakeResponse('not a url')]);
      final platform = withCalls([
        _minimalSearchCall(),
        {
          'id': 'artwork',
          'method': 'GET',
          'url': '/pic',
          'query': {'rid': '{songId}'},
          'responseType': 'text',
          'response': const <String, dynamic>{},
        },
      ], adapter);

      expect(await platform.getArtwork(_music()), _music().artwork);
    });

    test('纯文本接口仍要按单曲标识定位，搜索形态不参与', () {
      // 只有关键词、没有歌曲标识的纯文本接口不是「这张歌的封面」，
      // 不能拿来给别人配图。
      final platform = withCalls([
        {
          'id': 'search',
          'method': 'GET',
          'url': '/search',
          'query': {'kw': '{keyword}'},
          'responseType': 'text',
          'response': const <String, dynamic>{},
        },
      ], _QueueAdapter([const _FakeResponse('https://img.example.com/x.jpg')]));

      expect(platform.supportsArtwork, isFalse);
    });

    test('补到的封面也套用平台封面规则', () async {
      // 有的 CDN 只在自家域名下给图，接口回的是明文 http，规范化升到 https
      // 后证书对不上。差异交给 `artwork.upgrades` 改写，运行时不认识域名。
      // 改写落到的域名要声明进 `artwork.hosts`：跨域改写不声明会被安全闸
      // 拒掉（见 platform_artwork_test 的 non-https / undeclared hosts 用例）。
      final adapter = _QueueAdapter([
        const _FakeResponse('http://img.cdn.example.net/cover/9.jpg'),
      ]);
      final api = parsePlatformApiMap({
        'platform': 'demo2',
        'name': '示例平台',
        'baseUrl': 'https://api.example.com',
        'artwork': {
          'hosts': ['img.example.com'],
          'upgrades': [
            {
              'pattern': r'^https?://img\.cdn\.example\.net/',
              'replace': 'https://img.example.com/',
            },
          ],
        },
        'calls': [
          _minimalSearchCall(),
          {
            'id': 'artwork',
            'method': 'GET',
            'url': '/pic',
            'query': {'rid': '{songId}'},
            'responseType': 'text',
            'response': const <String, dynamic>{},
          },
        ],
      });
      final platform = _platformWith(api, adapter);

      expect(
        await platform.getArtwork(_music()),
        'https://img.example.com/cover/9.jpg',
      );
    });

    test('解析歌曲时套用平台级封面规则替换尺寸占位符', () async {
      // 酷狗榜单就是这种形态：封面字段本身就是完整地址，只是尺寸位置留着
      // `{size}`，要靠平台级 artwork.upgrades 换成实际尺寸。
      final adapter = _QueueAdapter([
        const _FakeResponse(
          '{"data":{"songs":[{"id":"9","name":"晴天",'
          '"img":"https://img.example.com/stdmusic/{size}/9.jpg"}]}}',
        ),
      ]);
      final api = parsePlatformApiMap({
        'platform': 'demo2',
        'name': '示例平台',
        'baseUrl': 'https://api.example.com',
        'artwork': {
          'upgrades': [
            {'pattern': r'\{size\}', 'replace': '480'},
            {'pattern': r'^http://', 'replace': 'https://'},
          ],
        },
        'calls': [
          {
            'id': 'search',
            'method': 'GET',
            'url': '/search',
            'query': {'kw': '{keyword}'},
            'response': {
              'listPath': 'data.songs',
              'fields': {'id': 'id', 'name': 'name', 'artwork': 'img'},
            },
          },
        ],
      });
      final platform = _platformWith(api, adapter);

      final items = await platform.search('晴天');
      expect(
        items.single.artwork,
        'https://img.example.com/stdmusic/480/9.jpg',
      );
    });
  });

  test('歌曲缺少 id 或歌名时跳过', () async {
    final adapter = _StubAdapter(
      '{"data":{"songs":[{"id":1},{"id":2,"name":"有歌名"}]}}',
    );
    final items = await _platform(adapter).search('x');
    expect(items.map((item) => item.name), ['有歌名']);
  });

  group('多步请求与响应解码', () {
    test('逐字主歌词与翻译分开返回，不会拼成一段', () async {
      // 网易 yrc + tlyric 的形态：主歌词是逐字标签，翻译是独立 LRC。
      // 之前 getLyric 把两者用换行拼起来，翻译行没有自己的时间戳，
      // 解析时会被整段丢掉——这就是"收藏里的歌没有逐字也没有翻译"的来源。
      final adapter = _QueueAdapter([
        _FakeResponse(
          jsonEncode({
            'yrc': {'lyric': '[1000,1800](1000,200,0)爱(1200,300,0)你'},
            'lrc': {'lyric': '[00:01.00]爱你'},
            'tlyric': {'lyric': '[00:01.00]love you'},
          }),
        ),
      ]);
      final platform = _platformWith(
        _queueApi([
          _minimalSearchCall(),
          {
            'id': 'lyric',
            'label': '歌词',
            'method': 'GET',
            'url': '/lyric',
            'query': {'id': '{songId}', 'yv': '-1'},
            'responseType': 'json',
            'response': {
              'fields': {
                'lyric': 'yrc.lyric || lrc.lyric',
                'translation': 'tlyric.lyric',
              },
            },
          },
        ]),
        adapter,
      );

      final payload = await platform.getLyricPayload(_music());
      expect(payload, isNotNull);
      // 有逐字就用逐字，而不是退回 lrc。
      expect(payload!.main, startsWith('[1000,1800]'));
      expect(payload.main, contains('(1000,200,0)'));
      expect(payload.translation, '[00:01.00]love you');
      // yv 参数要真的发出去，否则服务端根本不返回 yrc。
      expect(adapter.requests.last.uri.queryParameters['yv'], '-1');
    });

    test('没有逐字字段时退回 lrc 纯文本', () async {
      final adapter = _QueueAdapter([
        _FakeResponse(
          jsonEncode({
            'lrc': {'lyric': '[00:01.00]爱你'},
            'tlyric': {'lyric': ''},
          }),
        ),
      ]);
      final platform = _platformWith(
        _queueApi([
          _minimalSearchCall(),
          {
            'id': 'lyric',
            'label': '歌词',
            'method': 'GET',
            'url': '/lyric',
            'query': {'id': '{songId}'},
            'responseType': 'json',
            'response': {
              'fields': {
                'lyric': 'yrc.lyric || lrc.lyric',
                'translation': 'tlyric.lyric',
              },
            },
          },
        ]),
        adapter,
      );

      final payload = await platform.getLyricPayload(_music());
      expect(payload!.main, '[00:01.00]爱你');
      expect(payload.translation, isNull);
    });

    test('两步搜索：先取 token，再拿 token 查详情', () async {
      final adapter = _QueueAdapter([
        const _FakeResponse('{"data":{"token":"tk-1"}}'),
        const _FakeResponse(
          '{"result":{"list":[{"sid":"9","sname":"晴天","singer":"周杰伦"}]}}',
        ),
      ]);
      final platform = _platformWith(_queueApi([_chainSearchCall()]), adapter);
      final items = await platform.search('晴天');

      expect(items, hasLength(1));
      expect(items.single.id, '9');
      expect(items.single.name, '晴天');
      expect(items.single.platform, 'demo2');

      expect(adapter.requests, hasLength(2));
      expect(adapter.requests.first.uri.path, '/find');
      expect(adapter.requests.first.uri.queryParameters['kw'], '晴天');
      expect(adapter.requests.last.uri.path, '/detail');
      expect(adapter.requests.last.uri.queryParameters['token'], 'tk-1');
      expect(adapter.requests.last.uri.queryParameters['kw'], '晴天');
    });

    test('上一步的值可以从响应头里取', () async {
      final adapter = _QueueAdapter([
        const _FakeResponse('{"ok":true}', headers: {'X-Lyric-Token': 'tk-9'}),
        const _FakeResponse(
          '[00:00.00]故事的小黄花',
          contentType: 'text/plain; charset=utf-8',
        ),
      ]);
      final platform = _platformWith(
        _queueApi([_minimalSearchCall(), _lyricChainCall()]),
        adapter,
      );

      expect(await platform.getLyric(_music()), '[00:00.00]故事的小黄花');
      expect(
        adapter.requests.last.uri.toString(),
        'https://api.example.com/lyric?t=tk-9',
      );
    });

    test('base64 歌词自动解码', () async {
      final adapter = _QueueAdapter([
        _FakeResponse(
          base64.encode(utf8.encode('[00:00.00]解码后的歌词')),
          contentType: 'text/plain; charset=utf-8',
        ),
      ]);
      final platform = _platformWith(
        _queueApi([_minimalSearchCall(), _lyricChainCall(decode: 'base64')]),
        adapter,
      );

      expect(await platform.getLyric(_music()), '[00:00.00]解码后的歌词');
      expect(adapter.requests.last.uri.queryParameters['id'], '101');
    });

    test('JSON 外壳里的 base64 歌词按字段解码', () async {
      final adapter = _QueueAdapter([
        _FakeResponse(
          jsonEncode({
            'content': base64.encode(utf8.encode('[00:00.00]外壳里的歌词')),
          }),
        ),
      ]);
      final platform = _platformWith(
        _queueApi([
          _minimalSearchCall(),
          {
            'id': 'lyric',
            'label': '歌词',
            'method': 'GET',
            'url': '/lyric',
            'query': {'id': '{songId}'},
            'responseType': 'json',
            'decode': 'base64',
            'response': {
              'fields': {'lyric': 'content'},
            },
          },
        ]),
        adapter,
      );

      expect(await platform.getLyric(_music()), '[00:00.00]外壳里的歌词');
    });

    test('逐行数组的歌词按时间轴拼成 LRC', () async {
      final adapter = _QueueAdapter([
        _FakeResponse(
          jsonEncode({
            'data': {
              'lrclist': [
                {'time': '0.0', 'lineLyric': '故事的小黄花'},
                {'time': '4.41', 'lineLyric': '从出生那年就飘着'},
                {'time': '', 'lineLyric': '时间缺失的行被跳过'},
              ],
            },
          }),
        ),
      ]);
      final platform = _platformWith(
        _queueApi([
          _minimalSearchCall(),
          {
            'id': 'lyric',
            'label': '歌词',
            'method': 'GET',
            'url': '/lyric',
            'query': {'id': '{songId}'},
            'response': {
              'listPath': 'data.lrclist',
              'lyricLines': {
                'path': 'data.lrclist',
                'time': 'time',
                'text': 'lineLyric',
                'timeUnit': 'seconds',
              },
            },
          },
        ]),
        adapter,
      );

      final lyric = await platform.getLyric(_music());
      expect(lyric, '[00:00.00]故事的小黄花\n[00:04.41]从出生那年就飘着');
    });

    test('逐行数组可按毫秒声明时间单位', () async {
      final adapter = _QueueAdapter([
        _FakeResponse(
          jsonEncode({
            'lines': [
              {'t': 65000, 's': '一分零五秒'},
            ],
          }),
        ),
      ]);
      final platform = _platformWith(
        _queueApi([
          _minimalSearchCall(),
          {
            'id': 'lyric',
            'label': '歌词',
            'method': 'GET',
            'url': '/lyric',
            'response': {
              'listPath': 'lines',
              'lyricLines': {
                'path': 'lines',
                'time': 't',
                'text': 's',
                'timeUnit': 'milliseconds',
              },
            },
          },
        ]),
        adapter,
      );

      expect(await platform.getLyric(_music()), '[01:05.00]一分零五秒');
    });

    test('字段候选路径按顺序回退', () async {
      final adapter = _QueueAdapter([
        const _FakeResponse('{"data":{"songs":[{"id":1,"title":"只有备选字段"}]}}'),
      ]);
      final platform = _platformWith(
        _queueApi([_minimalSearchCall(), _fallbackCall()]),
        adapter,
      );
      final items = await platform.getLeaderboardSongs('r1');

      expect(items.single.name, '只有备选字段');
    });
  });

  group('业务失败判定', () {
    late _StubAdapter adapter;

    ConfiguredPlatform platformFor(Object? failure) {
      final dio = Dio()..httpClientAdapter = adapter;
      return ConfiguredPlatform(
        api: _queueApi([
          {
            'id': 'search',
            'label': '搜索',
            'method': 'GET',
            'url': 'https://api.example.com/search',
            'query': {'q': '{keyword}'},
            'response': {
              'listPath': 'data.songs',
              'fields': {'id': 'id', 'name': 'name'},
              if (failure != null) 'failure': failure,
            },
          },
        ]),
        dio: dio,
      );
    }

    test('命中错误码时抛错，不返回空列表', () async {
      adapter = _StubAdapter(
        '{"status_info":{"status_msg":"ERR_RESOURCE_NOT_FOUND"}}',
      );
      final platform = platformFor({
        'code': 'status_info.status_msg',
        'codes': ['ERR_RESOURCE_NOT_FOUND'],
      });

      await expectLater(platform.search('晴天'), throwsA(isA<Exception>()));
    });

    test('错误码不在名单里时照常返回', () async {
      adapter = _StubAdapter(
        '{"status_info":{"status_msg":"OK"},'
        '"data":{"songs":[{"id":"1","name":"晴天"}]}}',
      );
      final platform = platformFor({
        'code': 'status_info.status_msg',
        'codes': ['ERR_RESOURCE_NOT_FOUND'],
      });

      final items = await platform.search('晴天');
      expect(items.single.name, '晴天');
    });

    test('没配 failure 时错误码不影响解析', () async {
      adapter = _StubAdapter(
        '{"status_info":{"status_msg":"ERR_SOMETHING"},'
        '"data":{"songs":[{"id":"1","name":"晴天"}]}}',
      );
      final platform = platformFor(null);

      final items = await platform.search('晴天');
      expect(items.single.name, '晴天');
    });
  });
}

PlatformApi _queueApi(List<Map<String, dynamic>> calls) => parsePlatformApiMap({
  'platform': 'demo2',
  'name': '示例平台',
  'shortName': '示例',
  'baseUrl': 'https://api.example.com',
  'calls': calls,
});

Map<String, dynamic> _minimalSearchCall() => {
  'id': 'search',
  'label': '搜索',
  'method': 'GET',
  'url': '/search',
  'query': {'kw': '{keyword}'},
  'response': {
    'listPath': 'data.songs',
    'fields': {'id': 'id', 'name': 'name'},
  },
};

ConfiguredPlatform _platformWith(PlatformApi api, _QueueAdapter adapter) {
  final dio = Dio()..httpClientAdapter = adapter;
  return ConfiguredPlatform(api: api, dio: dio);
}

Map<String, dynamic> _chainSearchCall() => {
  'id': 'search',
  'label': '搜索',
  'method': 'GET',
  'url': '/find',
  'query': {'kw': '{keyword}'},
  'extract': {'token': 'data.token'},
  'then': {
    'method': 'GET',
    'url': '/detail',
    'query': {'token': '{token}', 'kw': '{keyword}'},
    'response': {
      'listPath': 'result.list',
      'fields': {'id': 'sid', 'name': 'sname', 'singer': 'singer'},
    },
  },
};

Map<String, dynamic> _lyricChainCall({String? decode}) {
  final plain = decode != null;
  return {
    'id': 'lyric',
    'label': '歌词',
    'method': 'GET',
    'url': plain ? '/lyric' : '/token',
    if (plain) 'query': {'id': '{songId}'},
    'responseType': plain ? 'text' : 'json',
    if (plain) 'decode': decode,
    if (!plain) 'extract': {'lyricToken': '@header.X-Lyric-Token'},
    if (!plain)
      'then': {
        'method': 'GET',
        'url': '/lyric?t={lyricToken}',
        'responseType': 'text',
      },
  };
}

Map<String, dynamic> _fallbackCall() => {
  'id': 'rankSongs',
  'label': '榜单曲目',
  'method': 'GET',
  'url': '/rank',
  'response': {
    'listPath': 'data.songs',
    'fields': {
      'id': 'id',
      'name': ['title', 'name'],
    },
  },
};

class _FakeResponse {
  const _FakeResponse(
    this.body, {
    this.headers = const {},
    this.contentType = 'application/json; charset=utf-8',
  });

  final String body;
  final Map<String, String> headers;
  final String contentType;
}

class _QueueAdapter implements HttpClientAdapter {
  _QueueAdapter(this.responses);

  final List<_FakeResponse> responses;
  final List<RequestOptions> requests = [];
  var _index = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final item = responses[_index++];
    return ResponseBody.fromString(
      item.body,
      200,
      headers: {
        Headers.contentTypeHeader: [item.contentType],
        for (final entry in item.headers.entries) entry.key: [entry.value],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

MusicItem _music() => MusicItem(
  id: '101',
  name: '晴天',
  singer: '周杰伦',
  source: 'migu',
  platform: 'migu',
);
