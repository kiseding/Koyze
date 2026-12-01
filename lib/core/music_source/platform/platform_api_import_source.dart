/// 从链接读取一份平台配置。
///
/// 只接受 HTTPS，且限制响应大小：导入的是几 KB 的 JSON，不该因为给了一个
/// 大文件地址就把内存撑爆。
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import '../../network/app_http_client.dart';
import 'platform_api_import.dart';

class PlatformApiRemoteImportException implements Exception {
  const PlatformApiRemoteImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

class PlatformApiImportSource {
  PlatformApiImportSource({Dio? dio})
    : _dio =
          dio ??
          AppHttpClient.create(
            options: BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 15),
              responseType: ResponseType.plain,
              // 有些静态托管（GitHub Raw、Gist）会拒绝没有 User-Agent 的请求。
              headers: {
                'User-Agent': defaultImportedUserAgent,
                'Accept': 'application/json, text/plain, */*',
              },
            ),
          );

  final Dio _dio;

  Future<String> fetch(String rawUrl) async {
    final url = rawUrl.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const PlatformApiRemoteImportException('链接必须是 HTTPS 地址。');
    }
    if (uri.userInfo.isNotEmpty) {
      throw const PlatformApiRemoteImportException('链接不能包含用户名或密码。');
    }

    late final Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        url,
        options: Options(responseType: ResponseType.plain),
      );
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      throw PlatformApiRemoteImportException(
        status == null ? '链接打不开：${error.message}' : '链接返回 HTTP $status。',
      );
    }

    final data = response.data;
    // 静态托管上偶尔会带 UTF-8 BOM，跟本地文件走同一条清理逻辑。
    final text = stripPlatformApiBom(data is String ? data : '');
    if (text.trim().isEmpty) {
      throw const PlatformApiRemoteImportException('链接返回了空内容。');
    }
    if (utf8.encode(text).length > maxPlatformImportBytes) {
      throw const PlatformApiRemoteImportException('链接内容超过 512 KiB，拒绝导入。');
    }
    if (response.realUri.scheme != 'https') {
      throw const PlatformApiRemoteImportException('链接跳转到了非 HTTPS 地址。');
    }
    return text;
  }
}
