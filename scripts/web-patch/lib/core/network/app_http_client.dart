// Web 版：与原生版公开 API 完全一致，多挂一个跨域重写拦截器。
//
// 浏览器会阻止部分跨域请求，也不允许脚本设置某些请求头。
// 统一改写到同源 /api/proxy，由 Node 服务代发配置里指定的请求头。

import 'package:dio/browser.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../logging/app_log.dart';

final class AppHttpClient {
  static Dio create({BaseOptions? options}) {
    final client = Dio(options ?? BaseOptions());
    if (kIsWeb) {
      // 服务端口令走 HttpOnly cookie 会话；浏览器适配器默认不带 cookie，
      // 不打开这个开关，设了 KOYZE_TOKEN 之后所有 /api 请求都会 401。
      client.httpClientAdapter = BrowserHttpClientAdapter()
        ..withCredentials = true;
      client.interceptors.add(_WebProxyInterceptor());
    }
    client.interceptors.add(_DiagnosticNetworkInterceptor());
    return client;
  }

  static Dio createDownload() => create(
    options: BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 5),
      followRedirects: true,
      maxRedirects: 5,
      validateStatus: (status) => status != null && status >= 200 && status < 400,
    ),
  );
}

/// 浏览器禁止脚本直接设置的请求头。代发请求保留显式声明的上游值。
const Set<String> _forbiddenHeaders = {
  'accept-charset',
  'accept-encoding',
  'access-control-request-headers',
  'access-control-request-method',
  'connection',
  'content-length',
  'cookie',
  'cookie2',
  'date',
  'dnt',
  'expect',
  'host',
  'keep-alive',
  'origin',
  'referer',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
  'user-agent',
  'via',
};

bool _isForbiddenHeader(String key) {
  final lower = key.toLowerCase();
  return _forbiddenHeaders.contains(lower) ||
      lower.startsWith('proxy-') ||
      lower.startsWith('sec-');
}

/// Carry explicit upstream headers without sending the Web session to upstream.
Map<String, Object?> relayUpstreamHeaders(Map<String, Object?> headers) => {
  for (final entry in headers.entries)
    if (const {'user-agent', 'referer', 'origin', 'cookie', 'authorization'}
        .contains(entry.key.toLowerCase()))
      'X-Koyze-Upstream-${entry.key.toLowerCase()}': entry.value,
};

/// 把发往第三方域名的请求改写成同源代理请求。
final class _WebProxyInterceptor extends Interceptor {
  static final Uri _base = Uri.base;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final uri = _base.resolveUri(options.uri);
    final sameOrigin = uri.host == _base.host &&
        uri.port == _base.port &&
        uri.scheme == _base.scheme;
    final proxy = !sameOrigin && (uri.scheme == 'http' || uri.scheme == 'https');
    final upstream = proxy ? relayUpstreamHeaders(options.headers) : const <String, Object?>{};
    options.headers.removeWhere((key, _) => _isForbiddenHeader(key));
    if (!proxy) return handler.next(options);

    options.headers.removeWhere((key, _) => key.toLowerCase() == 'authorization');
    options.headers.addAll(upstream);
    final target = _base.replace(path: '/api/proxy', queryParameters: {
      'url': uri.toString(),
      if (!options.followRedirects) 'redirect': 'manual',
    }, fragment: '');
    // uri already contains the complete upstream query. Do not append it again.
    options.queryParameters.clear();
    options.path = target.toString();
    handler.next(options);
  }
}

final class _DiagnosticNetworkInterceptor extends Interceptor {
  static const _startedAtKey = '_diagnosticRequestStartedAt';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_startedAtKey] = DateTime.now();
    AppLog.instance.record(
      'network.request',
      '${options.method} ${_target(options)}',
    );
    handler.next(options);
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    final statusCode = response.statusCode;
    AppLog.instance.record(
      'network.response',
      '${response.requestOptions.method} ${_target(response.requestOptions)} '
          'status=$statusCode elapsed=${_elapsed(response.requestOptions)}ms',
      level: statusCode != null && statusCode >= 400
          ? AppLogLevel.warning
          : AppLogLevel.info,
    );
    handler.next(response);
  }

  @override
  void onError(DioException error, ErrorInterceptorHandler handler) {
    final responseStatus = error.response?.statusCode;
    final cancelled = error.type == DioExceptionType.cancel;
    AppLog.instance.record(
      cancelled ? 'network.cancel' : 'network.error',
      '${error.requestOptions.method} ${_target(error.requestOptions)} '
          'type=${error.type.name} status=$responseStatus '
          'elapsed=${_elapsed(error.requestOptions)}ms error=${error.message}',
      level: cancelled ? AppLogLevel.info : AppLogLevel.error,
    );
    handler.next(error);
  }

  String _target(RequestOptions options) {
    final uri = options.uri;
    final port = uri.hasPort ? ':${uri.port}' : '';
    final path = uri.path.isEmpty ? '/' : uri.path;
    return '${uri.scheme}://${uri.host}$port$path';
  }

  int _elapsed(RequestOptions options) {
    final startedAt = options.extra[_startedAtKey];
    if (startedAt is! DateTime) return -1;
    return DateTime.now().difference(startedAt).inMilliseconds;
  }
}
