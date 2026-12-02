import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/configured_platform.dart';
import 'package:koyze/core/music_source/platform/platform_api_catalog.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_manager.dart';

class _Fake {
  const _Fake(this.body, {this.status = 200, this.headers = const {}});

  final String body;
  final int status;
  final Map<String, String> headers;
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.responses);

  final List<_Fake> responses;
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
      item.status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        for (final entry in item.headers.entries) entry.key: [entry.value],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

typedef _Fixture = ({ConfiguredPlatform platform, _Adapter adapter});

_Fixture _fixture(String json, List<_Fake> responses) {
  final adapter = _Adapter(responses);
  final api = parsePlatformApiMap(jsonDecode(json) as Map<String, dynamic>);
  return (
    platform: ConfiguredPlatform(api: api, dio: Dio()..httpClientAdapter = adapter),
    adapter: adapter,
  );
}

/// 最小可用的搜索接口：导入校验要求必须有 search。
const String _searchCall = '''
{
  "id": "search",
  "method": "GET",
  "url": "https://api.example.com/search",
  "query": {"q": "{keyword}"},
  "response": {"listPath": "data.songs", "fields": {"id": "id", "name": "name"}}
}
''';

String _config({required String calls, required String playlist}) => '''
{
  "platform": "demo",
  "name": "示例平台",
  "shortName": "示例",
  "baseUrl": "https://api.example.com",
  "calls": [$_searchCall, $calls],
  "playlist": $playlist
}
''';

/// 单次取全量的歌单接口，字段映射按各家最常见的写法。
String _detailCall(String extraQuery, String fields) => '''
{
  "id": "songList",
  "method": "GET",
  "url": "https://api.example.com/playlist",
  "query": {"pid": "{playlistId}"$extraQuery},
  "response": {"listPath": "$fields", "fields": {"id": "id", "name": "name"}}
}
''';

void main() {
  group('从分享链接导入歌单', () {
    test('单次取全量：宿主匹配取 id，名字与曲目来自同一响应', () async {
      final fixture = _fixture(
        _config(
          calls: _detailCall(', "rn": "{limit}"', 'musiclist'),
          playlist: '''
{
  "links": [{"hosts": ["example.com"], "idPatterns": ["playlist/(\\\\d+)"]}],
  "detail": "songList",
  "name": "title"
}
''',
        ),
        [
          const _Fake(
            '{"title":"我的歌单","musiclist":['
            '{"id":"1","name":"晴天","duration":269},'
            '{"id":"2","name":"以父之名","duration":342}]}',
          ),
        ],
      );

      final result = await fixture.platform.importPlaylistFromLink(
        'https://www.example.com/playlist/7788',
      );

      expect(result, isNotNull);
      expect(result!.playlistId, '7788');
      expect(result.name, '我的歌单');
      expect(result.songs.map((song) => song.id), ['1', '2']);
      final request = fixture.adapter.requests.single;
      expect(request.uri.queryParameters['pid'], '7788');
      // 不分页时给足上限，避免整张歌单被一页 20 条截断。
      expect(request.uri.queryParameters['rn'], '1000');
    });

    test('分页取满：本页不满就停，页码按 startPage 递增', () async {
      final fixture = _fixture(
        _config(
          calls: _detailCall(', "page": "{page}", "pagesize": "{limit}"', 'data.songs'),
          playlist: '''
{
  "links": [{"hosts": ["example.com"], "idPatterns": ["p/(\\\\d+)"]}],
  "detail": "songList",
  "paging": {"pageParam": "page", "sizeParam": "pagesize", "pageSize": 2, "maxPages": 5}
}
''',
        ),
        [
          const _Fake(
            '{"data":{"songs":[{"id":"1","name":"a"},{"id":"2","name":"b"}]}}',
          ),
          const _Fake('{"data":{"songs":[{"id":"3","name":"c"}]}}'),
        ],
      );

      final result = await fixture.platform.importPlaylistFromLink(
        'https://example.com/p/9',
      );

      expect(result!.songs, hasLength(3));
      final pages = fixture.adapter.requests
          .map((request) => request.uri.queryParameters['page'])
          .toList();
      expect(pages, ['1', '2']);
    });

    test('分页遇到整页重复会停下，不会空转到上限', () async {
      final fixture = _fixture(
        _config(
          calls: _detailCall(', "page": "{page}", "pagesize": "{limit}"', 'data.songs'),
          playlist: '''
{
  "links": [{"hosts": ["example.com"], "idPatterns": ["p/(\\\\d+)"]}],
  "detail": "songList",
  "paging": {"pageParam": "page", "sizeParam": "pagesize", "pageSize": 2, "maxPages": 5}
}
''',
        ),
        [
          const _Fake(
            '{"data":{"songs":[{"id":"1","name":"a"},{"id":"2","name":"b"}]}}',
          ),
          const _Fake(
            '{"data":{"songs":[{"id":"1","name":"a"},{"id":"2","name":"b"}]}}',
          ),
        ],
      );

      final result = await fixture.platform.importPlaylistFromLink(
        'https://example.com/p/9',
      );

      expect(result!.songs, hasLength(2));
      expect(fixture.adapter.requests, hasLength(2));
    });

    test('两段式：先取 id 数组，再分批换详情并按原顺序拼回', () async {
      final fixture = _fixture(
        _config(
          calls: '''
{
  "id": "songList",
  "method": "POST",
  "url": "https://api.example.com/playlist",
  "bodyEncoding": "form",
  "body": {"id": "{playlistId}"},
  "response": {"listPath": "playlist.trackIds", "fields": {"id": "id"}}
},
{
  "id": "songDetail",
  "method": "POST",
  "url": "https://api.example.com/song",
  "bodyEncoding": "form",
  "body": {"c": "{c}"},
  "response": {
    "listPath": "songs",
    "fields": {"id": "id", "name": "name", "duration": "dt"},
    "durationUnit": "milliseconds"
  }
}
''',
          playlist: '''
{
  "links": [{"hosts": ["example.com"], "idPatterns": ["playlist/(\\\\d+)"]}],
  "detail": "songList",
  "name": "playlist.name",
  "trackIds": "playlist.trackIds[].id",
  "batch": {
    "call": "songDetail",
    "size": 2,
    "concurrency": 1,
    "idsParam": "c",
    "encode": "json",
    "itemTemplate": {"id": "{id}", "v": 0}
  }
}
''',
        ),
        [
          const _Fake(
            '{"playlist":{"name":"两段式","trackIds":'
            '[{"id":11},{"id":22},{"id":33}]}}',
          ),
          const _Fake(
            '{"songs":[{"id":11,"name":"a","dt":1000},'
            '{"id":22,"name":"b","dt":2000}]}',
          ),
          const _Fake('{"songs":[{"id":33,"name":"c","dt":3000}]}'),
        ],
      );

      final result = await fixture.platform.importPlaylistFromLink(
        'https://example.com/playlist/5',
      );

      expect(result!.name, '两段式');
      expect(result.songs.map((song) => song.id), ['11', '22', '33']);
      expect(result.songs.first.duration, const Duration(seconds: 1));

      final bodies = fixture.adapter.requests
          .skip(1)
          .map((request) => (request.data as Map)['c'] as String)
          .toList();
      // 数字 id 要以数字传：字符串 id 会被这类接口当成无效值。
      expect(bodies.first, '[{"id":11,"v":0},{"id":22,"v":0}]');
      expect(bodies.last, '[{"id":33,"v":0}]');
    });

    test('短链先读 Location 再取 id', () async {
      final fixture = _fixture(
        _config(
          calls: _detailCall('', 'songs'),
          playlist: '''
{
  "links": [{"hosts": ["short.tv"], "idPatterns": ["playlist/(\\\\d+)"], "followRedirect": true}],
  "detail": "songList",
  "name": "name"
}
''',
        ),
        [
          const _Fake(
            '',
            status: 302,
            headers: {'location': 'https://api.example.com/playlist/88'},
          ),
          const _Fake('{"name":"短链","songs":[{"id":"88","name":"x"}]}'),
        ],
      );

      final result = await fixture.platform.importPlaylistFromLink(
        'https://short.tv/abc',
      );

      expect(result!.playlistId, '88');
      expect(result.songs.single.id, '88');
      expect(fixture.adapter.requests.first.followRedirects, isFalse);
    });

    test('不认识的链接返回 null，且一个请求都不发', () async {
      final fixture = _fixture(
        _config(
          calls: _detailCall('', 'songs'),
          playlist: '''
{
  "links": [{"hosts": ["example.com"], "idPatterns": ["playlist/(\\\\d+)"]}],
  "detail": "songList"
}
''',
        ),
        const [],
      );

      expect(
        await fixture.platform.importPlaylistFromLink(
          'https://other.com/playlist/1',
        ),
        isNull,
      );
      expect(fixture.adapter.requests, isEmpty);
    });
  });

  group('内置平台的歌单规则', () {
    test('四家内置配置都能从真实分享链接里取出歌单 id', () async {
      final cases = {
        qqApi: 'https://y.qq.com/n/ryqq/playlist/7011264342',
        kuwoApi: 'https://www.kuwo.cn/playlist_detail/3487654321',
        kugouApi: 'https://www.kugou.com/yy/special/single/1234567.html',
        neteaseApi: 'https://music.163.com/#/playlist?id=24381616',
      };
      for (final entry in cases.entries) {
        final adapter = _Adapter([
          const _Fake('{"code":0,"data":[],"playlist":{"trackIds":[]}}'),
          const _Fake('{"data":[]}'),
          const _Fake('{"songs":[]}'),
        ]);
        final platform = ConfiguredPlatform(
          api: entry.key,
          dio: Dio()..httpClientAdapter = adapter,
        );
        final result = await platform.importPlaylistFromLink(entry.value);
        expect(
          result?.playlistId,
          isNotEmpty,
          reason: '${entry.key.platformId} 没从链接里取到 id',
        );
        expect(adapter.requests, isNotEmpty);
      }
    });

    test('管理器优先试用户选中的平台', () async {
      final qq = ConfiguredPlatform(
        api: qqApi,
        dio: Dio()
          ..httpClientAdapter = _Adapter([
            const _Fake(
              '{"code":0,"cdlist":[{"dissname":"QQ 歌单","songlist":[]}]}',
            ),
          ]),
      );
      final kuwo = ConfiguredPlatform(
        api: kuwoApi,
        dio: Dio()..httpClientAdapter = _Adapter(const []),
      );

      final result = await PlatformManager(
        platforms: [kuwo, qq],
      ).importPlaylist('https://y.qq.com/n/ryqq/playlist/42', hint: 'tx');

      expect(result!.platformId, 'tx');
      expect(result.name, 'QQ 歌单');
    });

    test('平台管理器只列声明了 playlist 的平台', () {
      final qq = ConfiguredPlatform(api: qqApi, dio: Dio());
      final bare = parsePlatformApiMap({
        'platform': 'demo',
        'name': '示例',
        'calls': [jsonDecode(_searchCall)],
      });
      final manager = PlatformManager(
        platforms: [qq, ConfiguredPlatform(api: bare, dio: Dio())],
      );

      expect(manager.playlistImporters.map((item) => item.id), ['tx']);
    });
  });
}
