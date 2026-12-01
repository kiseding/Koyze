import 'package:dio/dio.dart';

import 'platform_api_config.dart';

/// 按接口配置发请求。
///
/// 只负责"把已经渲染好的请求发出去"：方法、地址、查询串、请求头、超时、
/// 响应类型都来自配置；加密后的请求体由平台自己算好通过 [data] 传入。
/// 平台之间的差异（怎么签名、怎么解响应）留在各自的 Source 里，这里保持
/// 一层薄封装，避免又长出一套和配置平行的逻辑。
extension PlatformApiHttp on Dio {
  Future<Response<dynamic>> sendPlatformApi(
    PlatformApiRequest request, {
    Object? data,
    ResponseType? responseType,
  }) {
    final call = request.call;
    final options = Options(
      method: request.method,
      headers: request.headers,
      responseType: responseType ?? _responseTypeOf(call.responseType),
      contentType: _contentTypeOf(call.bodyEncoding),
    );
    final Future<Response<dynamic>> future;
    if (call.method == PlatformApiMethod.get) {
      if (request.query.isEmpty) {
        // 查询串是地址模板自带的（酷我签名、歌词 base64）：整串交给 Dio，
        // 不拆成 queryParameters，否则 `+` 会被当成空格重新编码。
        future = getUri<dynamic>(request.uri, options: options);
      } else {
        // 由配置参数拼出的查询串拆成 path + queryParameters：Dio 的日志、
        // 拦截器与测试都按后者读取参数。
        //
        // `Uri.replace(query: '')` 留下的是一个空查询，`toString()` 会带个
        // 尾巴 `?`，Dio 再拼参数就成了 `...?&w=`。QQ 的 fcgi 见到首个键为
        // 空的查询串会当没收到关键词，回 `query error`（subcode -10003）。
        final base = request.uri.replace(query: '').toString();
        final endpoint = base.endsWith('?')
            ? base.substring(0, base.length - 1)
            : base;
        final query = request.uri.queryParameters;
        future = get<dynamic>(
          endpoint,
          queryParameters: query.isEmpty ? null : query,
          options: options,
        );
      }
    } else {
      future = postUri<dynamic>(
        request.uri,
        data: data ?? request.body,
        options: options,
      );
    }
    return future.timeout(Duration(seconds: call.timeoutSeconds));
  }

  static ResponseType _responseTypeOf(PlatformApiResponseType type) {
    return switch (type) {
      PlatformApiResponseType.json => ResponseType.json,
      PlatformApiResponseType.text => ResponseType.plain,
      PlatformApiResponseType.jsonp => ResponseType.plain,
      PlatformApiResponseType.bytes => ResponseType.bytes,
    };
  }

  static String? _contentTypeOf(PlatformApiBodyEncoding encoding) {
    return switch (encoding) {
      PlatformApiBodyEncoding.form ||
      PlatformApiBodyEncoding.eapi ||
      PlatformApiBodyEncoding.weapi => Headers.formUrlEncodedContentType,
      PlatformApiBodyEncoding.json => Headers.jsonContentType,
      PlatformApiBodyEncoding.none || PlatformApiBodyEncoding.wbd => null,
    };
  }
}
