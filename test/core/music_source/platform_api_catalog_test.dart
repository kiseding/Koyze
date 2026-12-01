import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_catalog.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/tx_source.dart';

class _CapturingAdapter implements HttpClientAdapter {
  RequestOptions? request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      '{"data":{"song":{"list":[]}}}',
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
  group('平台接口目录', () {
    test('四个内置平台齐全且 id 与平台标识一致', () {
      expect(builtInPlatformApis.map((api) => api.platformId).toList(), [
        'tx',
        'kw',
        'wy',
        'kg',
      ]);
      for (final api in builtInPlatformApis) {
        expect(platformApiFor(api.platformId), same(api));
      }
    });

    test('每个平台都覆盖核心接口且接口 id 不重复', () {
      for (final api in builtInPlatformApis) {
        final ids = api.callIds;
        expect(
          ids.toSet().length,
          ids.length,
          reason: '${api.platformId} 的接口 id 必须唯一',
        );
        // 网易榜单是两步（先 trackIds 再详情），其余平台是一条 rankSongs。
        final hasRanking =
            ids.contains('rankSongs') ||
            (ids.contains('rankPlaylist') && ids.contains('rankDetail'));
        // QQ 歌词分 QRC 与旧版，酷狗分搜索与下载，其余平台一条 lyric。
        final hasLyric =
            ids.contains('lyric') ||
            (ids.contains('lyricQrc') && ids.contains('lyricLegacy')) ||
            (ids.contains('lyricSearch') && ids.contains('lyricDownload'));
        expect(
          ids.contains('search') &&
              ids.contains('album') &&
              hasLyric &&
              hasRanking,
          isTrue,
          reason: '${api.platformId} 缺少核心接口：$ids',
        );
      }
    });

    test('所有接口都能用示例值渲染成 https 请求', () {
      for (final api in builtInPlatformApis) {
        for (final call in api.calls) {
          final request = api.resolve(call.id, platformApiSampleValues);
          expect(
            request.uri.scheme,
            'https',
            reason: '${api.platformId}.${call.id} 必须走 HTTPS',
          );
          expect(
            request.uri.host,
            isNotEmpty,
            reason: '${api.platformId}.${call.id} 缺少域名',
          );
          expect(
            request.uri.toString(),
            isNot(contains('{')),
            reason: '${api.platformId}.${call.id} 还有没填的占位符',
          );
          expect(
            request.body.isEmpty ? '' : jsonEncode(request.body),
            isNot(contains(RegExp(r'\{[A-Za-z_][A-Za-z0-9_]*\}'))),
            reason: '${api.platformId}.${call.id} 请求体还有没填的占位符',
          );
        }
      }
    });

    test('参数模板缺值直接报错，不会带着占位符发请求', () {
      expect(() => kugouApi.resolve('search', const {}), throwsArgumentError);
    });

    test('单占位符保留原类型，多位占位符拼成字符串', () {
      expect(renderPlatformApiValue('{total}', {'total': true}), isTrue);
      expect(renderPlatformApiValue('{page}', {'page': 2}), 2);
      expect(renderPlatformApiValue('[{ids}]', {'ids': '1,2'}), '[1,2]');
    });

    test('酷狗搜索参数保持翻页约定', () {
      final request = kugouApi.resolve('search', {
        'keyword': '晴天',
        'page': 3,
        'limit': 20,
      });
      expect(request.uri.host, 'songsearch.kugou.com');
      expect(request.query['keyword'], '晴天');
      expect(request.query['page'], 3);
      expect(request.query['pagesize'], 20);
      expect(request.headers['Referer'], 'https://www.kugou.com/');
    });

    test('酷我搜索用 0 基页码，榜单带签名占位', () {
      final search = kuwoApi.resolve('search', {
        'keyword': '晴天',
        'pageIndex': 2,
        'limit': 20,
      });
      expect(search.query['pn'], 2);
      expect(search.query['ft'], 'music');

      final rank = kuwoApi.resolve('rankSongs', {
        'rankId': '16',
        'pageIndex': 0,
        'limit': 100,
        'signedParams': 'appId=x&sign=y',
      });
      expect(rank.uri.query, contains('sign=y'));
      expect(rank.body['id'], '16');
      expect(rank.body['pn'], 0);
    });

    test('网易搜索的布尔与偏移量保持类型', () {
      final request = neteaseApi.resolve('search', {
        'keyword': '晴天',
        'offset': 20,
        'firstPage': false,
        'limit': 20,
      });
      expect(request.body['total'], isFalse);
      expect(request.body['offset'], 20);
      expect(request.signPath, '/api/search/song/list/page');
      expect(
        request.headers['Content-Type'],
        contains('x-www-form-urlencoded'),
      );
    });

    test('网易榜单详情的 ids / c 按原格式拼接', () {
      final request = neteaseApi.resolve('rankDetail', {
        'songIdList': '101,102',
        'songRefs': '{"id":101},{"id":102}',
      });
      expect(request.body['ids'], '[101,102]');
      expect(request.body['c'], '[{"id":101},{"id":102}]');
    });

    test('导出的 JSON 带请求、响应映射与备注', () {
      final json = jsonDecode(kugouApi.toPrettyJson()) as Map<String, dynamic>;
      expect(json['platform'], 'kg');
      expect(json['calls'], isA<List>());
      final search = (json['calls'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((call) => call['id'] == 'search');
      expect(search['method'], 'GET');
      expect(search['url'], contains('songsearch.kugou.com'));
      expect(search['query']['keyword'], '{keyword}');
      expect(search['response']['listPath'], 'data.lists');
      expect(search['response']['fields']['singer'], 'Singers[].name');
    });
  });

  group('配置驱动请求', () {
    test('注入的接口配置决定实际请求地址与参数', () async {
      const customApi = PlatformApi(
        platformId: 'tx',
        name: 'QQ音乐',
        shortName: 'QQ',
        baseUrl: 'https://example.test',
        userAgent: 'test-agent',
        referer: 'https://example.test/',
        calls: [
          PlatformApiCall(
            id: 'search',
            label: '搜索',
            method: PlatformApiMethod.get,
            url: 'https://example.test/search',
            query: {'w': '{keyword}', 'p': '{page}', 'n': '{limit}'},
            timeoutSeconds: 5,
          ),
        ],
      );
      final adapter = _CapturingAdapter();
      final source = TxSource(
        dio: Dio()..httpClientAdapter = adapter,
        api: customApi,
      );
      addTearDown(source.dispose);

      await source.search('晴天', page: 2, limit: 5);

      expect(adapter.request?.uri.host, 'example.test');
      expect(adapter.request?.uri.path, '/search');
      expect(adapter.request?.queryParameters['w'], '晴天');
      expect(adapter.request?.queryParameters['p'], '2');
      expect(adapter.request?.queryParameters['n'], '5');
      expect(adapter.request?.headers['User-Agent'], 'test-agent');
    });
  });
}
