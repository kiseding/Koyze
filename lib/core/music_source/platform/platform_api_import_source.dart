/// 从链接读取一份平台配置。
///
/// 只接受 HTTPS，且限制响应大小：导入的是几 KB 的 JSON，不该因为给了一个
/// 大文件地址就把内存撑爆。
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import '../../network/source_pinned_transport.dart';
import '../../network/source_request_policy.dart';
import 'platform_api_import.dart';

class PlatformApiRemoteImportException implements Exception {
  const PlatformApiRemoteImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PlatformApiImportSource {
  PlatformApiImportSource({Dio? dio, SourceRequestSandbox? sandbox})
    : _dio = dio,
      _sandbox =
          sandbox ??
          (dio == null
              ? SourceRequestSandbox(
                  policy: SourceRequestPolicy(
                    maximumResponseBytes: maxPlatformImportBytes,
                  ),
                  transport: SourcePinnedTransport().call,
                  maximumRedirects: 5,
                  maximumInFlightBytes: maxPlatformImportBytes,
                  maximumConcurrentResponseBodies: 1,
                  maximumConcurrentRequests: 2,
                )
              : null);

  final Dio? _dio;
  final SourceRequestSandbox? _sandbox;

  Future<String> fetch(String rawUrl) async {
    final url = rawUrl.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const PlatformApiRemoteImportException('链接必须是 HTTPS 地址。');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const PlatformApiRemoteImportException('链接不能包含用户名或密码。');
    }

    late final String rawBody;
    if (_dio != null) {
      late final Response<dynamic> response;
      try {
        response = await _dio.get<dynamic>(
          url,
          options: Options(
            responseType: ResponseType.plain,
            followRedirects: false,
            maxRedirects: 0,
          ),
        );
      } on DioException catch (error) {
        final status = error.response?.statusCode;
        throw PlatformApiRemoteImportException(
          status == null ? '链接打不开：${error.message}' : '链接返回 HTTP $status。',
        );
      }
      if (response.realUri.scheme != 'https') {
        throw const PlatformApiRemoteImportException('链接跳转到了非 HTTPS 地址。');
      }
      rawBody = response.data is String ? response.data as String : '';
    } else {
      try {
        final response = await _sandbox!.request(uri, const {
          'method': 'GET',
          'timeout': 15000,
          'httpsOnly': true,
          'headers': {
            'User-Agent': defaultImportedUserAgent,
            'Accept': 'application/json, text/plain, */*',
          },
        });
        rawBody =
            await withSourceResponseLease(response, (owned) async {
              final status = owned.statusCode ?? 0;
              if (status < 200 || status >= 300) {
                throw PlatformApiRemoteImportException('链接返回 HTTP $status。');
              }
              return utf8.decode(owned.bytes, allowMalformed: false);
            }) ??
            '';
      } on PlatformApiRemoteImportException {
        rethrow;
      } on SourceRequestPolicyException catch (error) {
        if (error.code == 'response_too_large' ||
            error.code == 'response_budget_exceeded') {
          throw const PlatformApiRemoteImportException(
            '链接内容超过 512 KiB，拒绝导入。',
          );
        }
        throw PlatformApiRemoteImportException('链接打不开：${error.message}');
      } on FormatException {
        throw const PlatformApiRemoteImportException('链接返回内容不是有效的 UTF-8 文本。');
      }
    }

    // 静态托管上偶尔会带 UTF-8 BOM，跟本地文件走同一条清理逻辑。
    final text = stripPlatformApiBom(rawBody);
    if (text.trim().isEmpty) {
      throw const PlatformApiRemoteImportException('链接返回了空内容。');
    }
    if (utf8.encode(text).length > maxPlatformImportBytes) {
      throw const PlatformApiRemoteImportException('链接内容超过 512 KiB，拒绝导入。');
    }
    return text;
  }
}
