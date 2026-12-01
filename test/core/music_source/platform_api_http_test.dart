import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_http.dart';

/// 只记录请求、固定回一段 JSON 的适配器。
class _RecordingAdapter implements HttpClientAdapter {
  RequestOptions? request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      '{"code":0}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

PlatformApi _apiWith(PlatformApiCall call) => PlatformApi(
  platformId: 'probe',
  name: '探针',
  shortName: '探针',
  baseUrl: 'https://u.y.qq.com',
  userAgent: 'probe-agent',
  referer: 'https://y.qq.com/',
  calls: [call],
);

void main() {
  test('GET 参数拼出的查询串不留空键', () async {
    // Dart 的 `replace(query: '')` 会留下 `...?`，Dio 再拼参就成了 `?&w=`；
    // QQ 的 fcgi 会把这种请求当没带关键词，回 query error。
    final adapter = _RecordingAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final api = _apiWith(
      const PlatformApiCall(
        id: 'search',
        method: PlatformApiMethod.get,
        url: 'https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp',
        query: {'w': '{keyword}', 'p': '{page}'},
      ),
    );

    await dio.sendPlatformApi(
      api.resolve('search', {'keyword': '周杰伦', 'page': 1}),
    );

    final uri = adapter.request!.uri;
    expect(uri.toString(), isNot(contains('?&')));
    expect(uri.query, startsWith('w='));
    expect(uri.queryParameters, {'w': '周杰伦', 'p': '1'});
  });

  test('地址自带的查询串原样发出，加号不被重编码', () async {
    final adapter = _RecordingAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final api = _apiWith(
      const PlatformApiCall(
        id: 'lyric',
        method: PlatformApiMethod.get,
        url: 'https://c.y.qq.com/lyric?data=abc+def&format=json',
      ),
    );

    await dio.sendPlatformApi(api.resolve('lyric', const {}));

    final uri = adapter.request!.uri.toString();
    expect(uri, contains('data=abc+def'));
    expect(uri, isNot(contains('abc%20def')));
    expect(uri, isNot(contains('?&')));
  });
}
