import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';

Map<String, dynamic> _sample({
  String id = 'migu',
  List<Map<String, dynamic>>? calls,
}) {
  return {
    'platform': id,
    'name': '咪咕音乐',
    'shortName': '咪咕',
    'baseUrl': 'https://api.example.com',
    'userAgent': 'KoyzeTest/1.0',
    'referer': 'https://music.example.com/',
    'headers': {'Accept': 'application/json'},
    'notes': ['示例平台，仅用于测试。'],
    'calls':
        calls ??
        [
          {
            'id': 'search',
            'label': '搜索',
            'method': 'GET',
            'url': 'https://api.example.com/search',
            'query': {'q': '{keyword}', 'page': '{page}', 'limit': '{limit}'},
            'response': {
              'listPath': 'data.songs',
              'fields': {'id': 'id', 'name': 'name', 'singer': 'singer'},
            },
          },
        ],
  };
}

Map<String, dynamic> _searchCall({Map<String, dynamic>? override}) {
  return {
    'id': 'search',
    'label': '搜索',
    'method': 'GET',
    'url': 'https://api.example.com/search',
    'query': {'q': '{keyword}'},
    'response': {
      'listPath': 'data.songs',
      'fields': {'id': 'id', 'name': 'name'},
    },
    ...?override,
  };
}

void main() {
  group('平台配置导入', () {
    test('解析最小值配置并保留请求细节', () {
      final api = parsePlatformApiMap(_sample());

      expect(api.platformId, 'migu');
      expect(api.name, '咪咕音乐');
      expect(api.shortName, '咪咕');
      expect(api.callIds, ['search']);
      expect(api.defaultHeaders['User-Agent'], 'KoyzeTest/1.0');
      expect(api.defaultHeaders['Referer'], 'https://music.example.com/');
      expect(api.defaultHeaders['Accept'], 'application/json');

      final request = api.resolve('search', {
        'keyword': '周杰伦',
        'page': 2,
        'limit': 30,
      });
      expect(request.method, 'GET');
      expect(request.uri.host, 'api.example.com');
      expect(request.uri.queryParameters['q'], '周杰伦');
      expect(request.uri.queryParameters['page'], '2');
    });

    test('toJson 的结果可以再次导入', () {
      final api = parsePlatformApiMap(_sample());
      final roundTrip = parsePlatformApiJson(api.toPrettyJson());

      expect(roundTrip.toJson(), api.toJson());
    });

    test('iconUrl 被解析、原样导出，非 HTTPS 拒绝', () {
      final withIcon = _sample();
      withIcon['iconUrl'] = 'https://img.example.com/migu.png';
      final api = parsePlatformApiMap(withIcon);
      expect(api.iconUrl, 'https://img.example.com/migu.png');
      // 导出往返：iconUrl 写进 toJson，还能再解析回来。
      expect(parsePlatformApiJson(api.toPrettyJson()).iconUrl, api.iconUrl);

      // 没写时是空串，导出也不带这个键。
      final plain = parsePlatformApiMap(_sample());
      expect(plain.iconUrl, '');
      expect(plain.toJson().containsKey('iconUrl'), isFalse);

      expect(
        () => parsePlatformApiMap(
          _sample()..['iconUrl'] = 'http://img.example.com/migu.png',
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('HTTPS'),
          ),
        ),
      );
    });

    test('逐行歌词声明可以导出并再次导入', () {
      final api = parsePlatformApiMap(
        _sample(
          calls: [
            _searchCall(),
            {
              'id': 'lyric',
              'label': '歌词',
              'method': 'GET',
              'url': '/lyric',
              'query': {'id': '{songmid|digits}'},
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
          ],
        ),
      );

      final lines = api.call('lyric')!.response!.lyricLines!;
      expect(lines.path, 'data.lrclist');
      expect(lines.time, 'time');
      expect(lines.text, 'lineLyric');
      expect(lines.timeUnit, 'seconds');

      final roundTrip = parsePlatformApiJson(api.toPrettyJson());
      expect(roundTrip.toJson(), api.toJson());
    });

    test('逐行歌词缺少 time 或 text 时拒绝导入', () {
      expect(
        () => parsePlatformApiMap(
          _sample(
            calls: [
              _searchCall(),
              {
                'id': 'lyric',
                'method': 'GET',
                'url': '/lyric',
                'response': {
                  'listPath': 'data.lrclist',
                  'lyricLines': {'path': 'data.lrclist', 'text': 'lineLyric'},
                },
              },
            ],
          ),
        ),
        throwsA(isA<PlatformApiImportException>()),
      );
    });

    test('兼容带外壳的导入文件', () {
      final api = parsePlatformApiMap({
        'format': 'koyze-platform',
        'version': 1,
        'platform': _sample(),
      });
      expect(api.platformId, 'migu');
    });

    test('缺少 search 时拒绝导入', () {
      expect(
        () => parsePlatformApiMap(
          _sample(
            calls: [
              {
                'id': 'album',
                'label': '专辑',
                'method': 'GET',
                'url': 'https://api.example.com/album',
                'response': {'listPath': 'data.songs'},
              },
            ],
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('search'),
          ),
        ),
      );
    });

    test('曾被视为内置的平台 id 现在可作为普通 id 导入', () {
      expect(parsePlatformApiMap(_sample(id: 'kg')).platformId, 'kg');
    });

    test('只接受 HTTPS', () {
      expect(
        () => parsePlatformApiMap(
          _sample(
            calls: [
              _searchCall(override: {'url': 'http://cdn.example.com/s'}),
            ],
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('HTTPS'),
          ),
        ),
      );
    });

    test('加密接口不能导入', () {
      expect(
        () => parsePlatformApiMap(
          _sample(
            calls: [
              _searchCall(
                override: {
                  'bodyEncoding': 'eapi',
                  'method': 'POST',
                  'body': {'params': '{params}'},
                },
              ),
            ],
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('bodyEncoding'),
          ),
        ),
      );
    });

    test('接口 id 重复时拒绝', () {
      expect(
        () =>
            parsePlatformApiMap(_sample(calls: [_searchCall(), _searchCall()])),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('重复'),
          ),
        ),
      );
    });

    test('响应字段写错名字时给出可用字段', () {
      expect(
        () => parsePlatformApiMap(
          _sample(
            calls: [
              _searchCall(
                override: {
                  'response': {
                    'listPath': 'data.songs',
                    'fields': {'id': 'id', 'songName': 'name'},
                  },
                },
              ),
            ],
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            allOf(contains('songName'), contains('name')),
          ),
        ),
      );
    });

    test('JSON 歌词接口必须指明 lyric 路径', () {
      expect(
        () => parsePlatformApiMap(
          _sample(
            calls: [
              _searchCall(),
              {
                'id': 'lyric',
                'label': '歌词',
                'method': 'GET',
                'url': 'https://api.example.com/lyric',
                'query': {'id': '{songId}'},
              },
            ],
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('lyric'),
          ),
        ),
      );
    });

    test('整体不是 JSON 时报可读错误', () {
      expect(
        () => parsePlatformApiJson('{not json'),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('JSON'),
          ),
        ),
      );
    });

    test('请求头不允许换行', () {
      final payload = jsonEncode(
        _sample(
          calls: [
            _searchCall(
              override: {
                'headers': {'X-Test': 'a\r\nInjected: b'},
              },
            ),
          ],
        ),
      );
      expect(
        () => parsePlatformApiJson(payload),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('换行'),
          ),
        ),
      );
    });
  });

  group('通用接口描述', () {
    Map<String, dynamic> chainSample({
      Map<String, dynamic>? searchOverride,
      Map<String, dynamic>? then,
      String url = '/search',
    }) {
      return _sample(
        calls: [
          {
            'id': 'search',
            'label': '搜索',
            'method': 'GET',
            'url': url,
            'query': {'kw': '{keyword}'},
            'sign': {
              'algorithm': 'md5',
              'template': '{keyword}{now}',
              'field': 'sign',
              'uppercase': true,
            },
            'extract': {'token': 'data.token'},
            'then':
                then ??
                {
                  'method': 'GET',
                  'url': '/detail',
                  'query': {'token': '{token}'},
                  'response': {
                    'listPath': 'result.list',
                    'fields': {'id': 'sid', 'name': 'sname'},
                  },
                },
            ...?searchOverride,
          },
        ],
      );
    }

    test('相对地址、签名、多步与解码都能导入并原样导出', () {
      final api = parsePlatformApiMap({
        ...chainSample(),
        'calls': [
          {
            'id': 'search',
            'label': '搜索',
            'method': 'GET',
            'url': '/search',
            'query': {'kw': '{keyword}'},
            'sign': {
              'algorithm': 'hmac-sha1',
              'template': '{signQuery}',
              'field': 'X-Sign',
              'target': 'header',
              'encoding': 'base64',
              'key': 'secret',
            },
            'extract': {'token': 'data.token'},
            'then': {
              'method': 'GET',
              'url': '/detail',
              'query': {'token': '{token}'},
              'response': {
                'listPath': 'result.list',
                'fields': {
                  'id': 'sid',
                  'name': ['sname', 'title'],
                },
              },
            },
          },
        ],
      });

      final search = api.call('search')!;
      expect(search.chainLength, 2);
      expect(search.sign!.algorithm, PlatformApiSignAlgorithm.hmacSha1);
      expect(search.sign!.carriesSecret, isTrue);
      expect(search.then!.url, '/detail');
      expect(api.baseUrl, 'https://api.example.com');

      // 字段候选路径统一成 `||`，导出后仍是同一个形状。
      expect(search.then!.response!.fields['name'], 'sname||title');
      final roundTrip = parsePlatformApiJson(api.toPrettyJson());
      expect(roundTrip.toJson(), api.toJson());
    });

    test('超过三步的调用链被拒绝', () {
      final payload = jsonEncode(
        chainSample(
          then: {
            'method': 'GET',
            'url': '/step2',
            'then': {
              'method': 'GET',
              'url': '/step3',
              'then': {
                'method': 'GET',
                'url': '/step4',
                'response': {
                  'listPath': 'list',
                  'fields': {'id': 'id', 'name': 'name'},
                },
              },
            },
          },
        ),
      );
      expect(
        () => parsePlatformApiJson(payload),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('最多'),
          ),
        ),
      );
    });

    test('extract 没有 then 时被拒绝', () {
      final payload = jsonEncode(
        _sample(
          calls: [
            _searchCall(
              override: {
                'extract': {'token': 'data.token'},
              },
            ),
          ],
        ),
      );
      expect(
        () => parsePlatformApiJson(payload),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('then'),
          ),
        ),
      );
    });

    test('hmac 缺密钥被拒绝', () {
      final payload = jsonEncode(
        _sample(
          calls: [
            _searchCall(
              override: {
                'sign': {
                  'algorithm': 'hmac-sha256',
                  'template': '{keyword}',
                  'field': 'sign',
                },
              },
            ),
          ],
        ),
      );
      expect(
        () => parsePlatformApiJson(payload),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('key'),
          ),
        ),
      );
    });

    test('相对地址缺 baseUrl 被拒绝', () {
      final payload = jsonEncode({
        ..._sample(
          calls: [
            _searchCall(override: {'url': '/search'}),
          ],
        ),
        'baseUrl': '',
      });
      expect(
        () => parsePlatformApiJson(payload),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('baseUrl'),
          ),
        ),
      );
    });

    test('JSON 响应不能声明 base64 解码', () {
      final payload = jsonEncode(
        _sample(
          calls: [
            _searchCall(override: {'decode': 'base64'}),
          ],
        ),
      );
      expect(
        () => parsePlatformApiJson(payload),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('base64'),
          ),
        ),
      );
    });

    test('多步展开后仍受接口条数上限约束', () {
      final calls = <Map<String, dynamic>>[];
      for (var index = 0; index < 39; index++) {
        calls.add({
          'id': index == 0 ? 'search' : 'call$index',
          'label': '接口 $index',
          'method': 'GET',
          'url': '/call$index',
          'response': {
            'listPath': 'list',
            'fields': {'id': 'id', 'name': 'name'},
          },
          if (index == 0)
            'then': {
              'method': 'GET',
              'url': '/search-detail',
              'then': {
                'method': 'GET',
                'url': '/search-detail-2',
                'response': {
                  'listPath': 'list',
                  'fields': {'id': 'id', 'name': 'name'},
                },
              },
            },
        });
      }
      expect(
        () => parsePlatformApiMap(_sample(calls: calls)),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('步'),
          ),
        ),
      );
    });
  });

  group('导入配置的统一校验', () {
    test('所有平台都需要可解析的搜索响应', () {
      final call = _searchCall()..remove('response');
      for (final id in ['demo', 'tx', 'kw', 'wy', 'kg']) {
        expect(
          () => parsePlatformApiMap(_sample(id: id, calls: [call])),
          throwsA(isA<PlatformApiImportException>()),
          reason: id,
        );
      }
    });

    test('虚拟来源 id 仍被拒绝，音乐平台 id 一律开放', () {
      expect(
        () => parsePlatformApiMap(_sample(id: 'all')),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('保留'),
          ),
        ),
      );
      for (final id in ['tx', 'kw', 'wy', 'kg', 'qishui']) {
        final api = parsePlatformApiMap(_sample(id: id));
        expect(api.platformId, id);
        expect(parsePlatformApiJson(api.toPrettyJson()).toJson(), api.toJson());
      }
    });

    test('peekPlatformApiId 兼容外层包裹，坏 JSON 返回 null', () {
      expect(peekPlatformApiId(jsonEncode(_sample(id: 'kg'))), 'kg');
      expect(
        peekPlatformApiId(
          jsonEncode({
            'format': 'koyze-platform',
            'platform': _sample(id: 'wy'),
          }),
        ),
        'wy',
      );
      expect(peekPlatformApiId('{'), isNull);
      expect(peekPlatformApiId('[]'), isNull);
    });

    test('带 UTF-8 BOM 的配置照样能认出平台 id 并解析', () {
      // 链接里的文本不会像文件那样由调用方剪掉 BOM，这里兜住。
      expect(peekPlatformApiId('\uFEFF${jsonEncode(_sample(id: 'kg'))}'), 'kg');
      final api = parsePlatformApiJson(
        '\uFEFF${jsonEncode(_sample(id: 'migu'))}',
      );
      expect(api.platformId, 'migu');
    });
  });

  group('歌单与封面规则', () {
    final calls = [
      _searchCall(),
      {
        'id': 'songList',
        'method': 'GET',
        'url': 'https://api.example.com/playlist',
        'query': {'pid': '{playlistId}'},
        'response': {
          'listPath': 'data.songs',
          'fields': {'id': 'id', 'name': 'name'},
        },
      },
      {
        'id': 'songDetail',
        'method': 'POST',
        'url': 'https://api.example.com/song',
        'bodyEncoding': 'form',
        'body': {'c': '{c}'},
        'response': {
          'listPath': 'songs',
          'fields': {'id': 'id', 'name': 'name'},
        },
      },
    ];

    Map<String, dynamic> sample({
      Map<String, dynamic>? playlist,
      Map<String, dynamic>? artwork,
    }) {
      final map = _sample(calls: calls);
      if (playlist != null) map['playlist'] = playlist;
      if (artwork != null) map['artwork'] = artwork;
      return map;
    }

    test('解析完整歌单规则并原样导出', () {
      final api = parsePlatformApiMap(
        sample(
          playlist: {
            'links': [
              {
                'hosts': ['example.com'],
                'idPatterns': [r'playlist/(\d+)'],
                'followRedirect': true,
              },
            ],
            'detail': 'songList',
            'name': 'data.name',
            'nameCall': 'songDetail',
            'trackIds': 'data.trackIds[].id',
            'batch': {
              'call': 'songDetail',
              'size': 50,
              'idsParam': 'c',
              'encode': 'json',
              'itemTemplate': {'id': '{id}'},
            },
          },
          artwork: {
            'upgrades': [
              {'pattern': r'/w\d+/', 'replace': '/w1000/'},
            ],
          },
        ),
      );

      expect(api.playlist, isNotNull);
      expect(api.playlist!.detail, 'songList');
      expect(api.playlist!.links.single.followRedirect, isTrue);
      expect(api.playlist!.batch!.size, 50);
      expect(api.artwork!.upgrades.single.replace, '/w1000/');
      // 导出的 JSON 能原样导回来：查看页复制出来的配置要能直接分享。
      final round = parsePlatformApiMap(api.toJson());
      expect(round.toJson(), api.toJson());
    });

    test('声明了 trackIds 却没给 batch 时报错', () {
      expect(
        () => parsePlatformApiMap(
          sample(
            playlist: {
              'links': [
                {
                  'hosts': ['example.com'],
                  'idPatterns': [r'p/(\d+)'],
                },
              ],
              'detail': 'songList',
              'trackIds': 'data.trackIds[].id',
            },
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('playlist.batch'),
          ),
        ),
      );
    });

    test('batch 没有 trackIds 时报错，避免写了却没生效', () {
      expect(
        () => parsePlatformApiMap(
          sample(
            playlist: {
              'links': [
                {
                  'hosts': ['example.com'],
                  'idPatterns': [r'p/(\d+)'],
                },
              ],
              'detail': 'songList',
              'batch': {'call': 'songDetail'},
            },
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('trackIds'),
          ),
        ),
      );
    });

    test('detail 指向不存在的接口时报错', () {
      expect(
        () => parsePlatformApiMap(
          sample(
            playlist: {
              'links': [
                {
                  'hosts': ['example.com'],
                  'idPatterns': [r'p/(\d+)'],
                },
              ],
              'detail': 'nope',
            },
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('不存在'),
          ),
        ),
      );
    });

    test('嵌套量词的正则会被拒绝', () {
      expect(
        () => parsePlatformApiMap(
          sample(
            playlist: {
              'links': [
                {
                  'hosts': ['example.com'],
                  'idPatterns': [r'playlist/(\d+)+'],
                },
              ],
              'detail': 'songList',
            },
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('嵌套量词'),
          ),
        ),
      );
    });

    test('artwork 规则为空数组时报错', () {
      expect(
        () => parsePlatformApiMap(sample(artwork: {'upgrades': []})),
        throwsA(isA<PlatformApiImportException>()),
      );
    });
  });

  group('业务失败判定', () {
    test('解析 failure 并原样导出', () {
      final api = parsePlatformApiMap(
        _sample(
          calls: [
            {
              'id': 'search',
              'label': '搜索',
              'method': 'GET',
              'url': 'https://api.example.com/search',
              'query': {'q': '{keyword}'},
              'response': {
                'listPath': 'data.songs',
                'fields': {'id': 'id', 'name': 'name'},
                'failure': {
                  'code': 'status_info.status_msg',
                  'codes': ['ERR_RESOURCE_NOT_FOUND'],
                },
              },
            },
          ],
        ),
      );
      final failure = api.call('search')!.response!.failure;
      expect(failure, isNotNull);
      expect(failure!.code, 'status_info.status_msg');
      expect(failure.codes, ['ERR_RESOURCE_NOT_FOUND']);
      expect(failure.toJson()['codes'], ['ERR_RESOURCE_NOT_FOUND']);
    });

    test('failure 缺 code 时报错', () {
      expect(
        () => parsePlatformApiMap(
          _sample(
            calls: [
              {
                'id': 'search',
                'label': '搜索',
                'method': 'GET',
                'url': 'https://api.example.com/search',
                'query': {'q': '{keyword}'},
                'response': {
                  'listPath': 'data.songs',
                  'fields': {'id': 'id', 'name': 'name'},
                  'failure': {
                    'codes': ['ERR_X'],
                  },
                },
              },
            ],
          ),
        ),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('failure.code'),
          ),
        ),
      );
    });

    test('codes 留空时「有值即失败」', () {
      final api = parsePlatformApiMap(
        _sample(
          calls: [
            {
              'id': 'search',
              'label': '搜索',
              'method': 'GET',
              'url': 'https://api.example.com/search',
              'query': {'q': '{keyword}'},
              'response': {
                'listPath': 'data.songs',
                'fields': {'id': 'id', 'name': 'name'},
                'failure': {'code': 'errmsg'},
              },
            },
          ],
        ),
      );
      expect(api.call('search')!.response!.failure!.codes, isEmpty);
    });
  });
}
