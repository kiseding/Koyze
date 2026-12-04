import 'package:dio/dio.dart';

import 'platform_api_config.dart';

/// 按接口配置发请求。
///
/// 方法、地址、查询串、请求头、超时和响应类型均来自已渲染的配置。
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
      // The rendered URI can mix literal signed parameters and repeated values.
      // Send it intact so neither ordering nor encoding changes.
      future = getUri<dynamic>(request.uri, options: options);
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
      PlatformApiResponseType.text || PlatformApiResponseType.jsonp =>
        ResponseType.plain,
    };
  }

  static String? _contentTypeOf(PlatformApiBodyEncoding encoding) {
    return switch (encoding) {
      PlatformApiBodyEncoding.form => Headers.formUrlEncodedContentType,
      PlatformApiBodyEncoding.json => Headers.jsonContentType,
      PlatformApiBodyEncoding.none => null,
    };
  }
}
