import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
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

    test('内置平台 id 不能被导入覆盖', () {
      expect(
        () => parsePlatformApiMap(_sample(id: 'kg')),
        throwsA(
          isA<PlatformApiImportException>().having(
            (error) => error.message,
            'message',
            contains('保留'),
          ),
        ),
      );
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
            contains('明文'),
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
}
