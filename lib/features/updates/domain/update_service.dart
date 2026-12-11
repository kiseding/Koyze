import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/app_version.dart';
import '../../../core/network/app_http_client.dart';

/// 一个可用的更新。
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.tag,
    required this.notes,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.publishedAt,
    this.assetName,
    this.checksumsUrl,
  });

  final String version;
  final String tag;
  final String notes;
  final String? downloadUrl;
  final int sizeBytes;
  final DateTime? publishedAt;
  final String? assetName;
  final String? checksumsUrl;

  bool get hasAsset => downloadUrl != null && downloadUrl!.isNotEmpty;
}

/// 应用内更新。
///
/// 版本源是 GitHub Releases：CI 已经在推 tag 的时候校验 tag 与 pubspec 版本
/// 一致（`build-android.yml`），所以 `releases/latest` 的 tag 就是一份可信的
/// 版本号，不需要额外维护一个更新清单。
///
/// 只做「检查 + 下载 + 交给系统安装器」三件事：签名校验交给 Android 自己
/// （同签名的包才能覆盖安装），这里不重复实现一遍。
class UpdateService {
  UpdateService({
    Dio? dio,
    this.owner = 'kiseding',
    this.repo = 'Koyze',
    this.currentVersion = kAppVersion,
  }) : _dio =
           dio ??
           AppHttpClient.create(
             options: BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 20),
               headers: {
                 'Accept': 'application/vnd.github+json',
                 'User-Agent': 'Koyze-Updater',
               },
             ),
           );

  final Dio _dio;
  final String owner;
  final String repo;
  final String currentVersion;

  static const MethodChannel _channel = MethodChannel(
    'koyze/android_file_access',
  );

  /// 检查更新。返回 null 表示已是最新或无法判断（网络/解析失败）。
  Future<AppUpdate?> check() async {
    try {
      final response = await _dio.get<dynamic>(
        'https://api.github.com/repos/$owner/$repo/releases/latest',
      );
      final body = response.data;
      final map = body is String ? jsonDecode(body) : body;
      if (map is! Map) return null;
      final tag = map['tag_name']?.toString() ?? '';
      final version = _normalize(tag);
      if (version.isEmpty) return null;
      if (_compare(version, currentVersion) <= 0) return null;

      String? apkUrl;
      String? assetName;
      String? checksumsUrl;
      var size = 0;
      final assets = map['assets'];
      if (assets is List) {
        for (final asset in assets.whereType<Map>()) {
          final rawName = asset['name']?.toString() ?? '';
          final name = rawName.toLowerCase();
          final assetUrl = asset['browser_download_url']?.toString();
          if (name == 'sha256sums.txt' &&
              assetUrl != null &&
              isTrustedReleaseUrl(assetUrl)) {
            checksumsUrl = assetUrl;
            continue;
          }
          if (apkUrl == null &&
              name.endsWith('.apk') &&
              assetUrl != null &&
              isTrustedReleaseUrl(assetUrl)) {
            apkUrl = assetUrl;
            assetName = rawName;
            size = asset['size'] is num ? (asset['size'] as num).toInt() : 0;
          }
        }
      }

      return AppUpdate(
        version: version,
        tag: tag,
        notes: map['body']?.toString() ?? '',
        downloadUrl: apkUrl,
        sizeBytes: size,
        publishedAt: DateTime.tryParse(map['published_at']?.toString() ?? ''),
        assetName: assetName,
        checksumsUrl: checksumsUrl,
      );
    } catch (_) {
      return null;
    }
  }

  static const Set<String> _trustedReleaseHosts = {
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };

  @visibleForTesting
  static bool isTrustedReleaseUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    return _trustedReleaseHosts.contains(host);
  }

  /// 下载到 cache/update 下并返回本地路径。
  ///
  /// 目录必须与 `res/xml/updater_paths.xml` 里声明的 `cache-path` 一致，
  /// 否则 FileProvider 会拒绝把文件暴露给安装器。
  Future<String> download(
    AppUpdate update, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final url = update.downloadUrl;
    if (url == null || url.isEmpty || !isTrustedReleaseUrl(url)) {
      throw StateError('更新安装包地址不受信任或不可用');
    }
    final cache = await getTemporaryDirectory();
    final dir = Directory('${cache.path}${Platform.pathSeparator}update');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final safeVersion = update.version.replaceAll(
      RegExp(r'[^0-9A-Za-z._-]'),
      '_',
    );
    final file = '${dir.path}${Platform.pathSeparator}koyze-$safeVersion.apk';
    final partPath = '$file.part';
    final partFile = File(partPath);
    if (await partFile.exists()) await partFile.delete();

    try {
      await _dio.download(
        url,
        partPath,
        cancelToken: cancelToken,
        onReceiveProgress: onProgress,
        options: Options(
          headers: {'Accept': 'application/octet-stream'},
          receiveTimeout: const Duration(minutes: 5),
        ),
      );
      if (!await partFile.exists()) {
        throw StateError('更新安装包写入失败');
      }
      final actualSize = await partFile.length();
      if (actualSize <= 0 ||
          (update.sizeBytes > 0 && actualSize != update.sizeBytes)) {
        throw StateError('更新安装包大小校验失败');
      }
      final checksumUrl = update.checksumsUrl;
      final assetName = update.assetName;
      if (checksumUrl != null &&
          assetName != null &&
          isTrustedReleaseUrl(checksumUrl)) {
        final expectedSha256 = await _fetchExpectedSha256(
          checksumUrl,
          assetName,
          cancelToken: cancelToken,
        );
        if (expectedSha256 != null) {
          final digest = await sha256.bind(partFile.openRead()).first;
          if (digest.toString().toLowerCase() != expectedSha256.toLowerCase()) {
            throw StateError('更新安装包 SHA-256 校验失败');
          }
        }
      }
      final targetFile = File(file);
      if (await targetFile.exists()) await targetFile.delete();
      await partFile.rename(file);
      return file;
    } catch (_) {
      if (await partFile.exists()) await partFile.delete();
      rethrow;
    }
  }

  Future<String?> _fetchExpectedSha256(
    String checksumUrl,
    String assetName, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get<String>(
        checksumUrl,
        cancelToken: cancelToken,
        options: Options(responseType: ResponseType.plain),
      );
      final body = response.data;
      if (body == null || body.isEmpty) return null;
      for (final line in const LineSplitter().convert(body)) {
        final match = RegExp(
          r'^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$',
        ).firstMatch(line);
        if (match == null) continue;
        final fileName = match.group(2)!.split('/').last;
        if (fileName == assetName) return match.group(1);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// 交给系统安装器。返回 false 表示没装起来（常见原因：未授予安装权限，
  /// 此时系统已经跳到授权页）。
  Future<bool> install(String path) async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>('installApk', {
        'path': path,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  static String _normalize(String tag) {
    var value = tag.trim();
    if (value.startsWith('v') || value.startsWith('V')) {
      value = value.substring(1);
    }
    // 只保留数字与点：tag 里可能带 -beta、+build 之类的后缀。
    final match = RegExp(r'^\d+(\.\d+)*').firstMatch(value);
    return match?.group(0) ?? '';
  }

  /// 逐段比较版本号，缺失的段按 0 处理。
  static int _compare(String a, String b) {
    final left = a.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final right = b.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final length = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final l = i < left.length ? left[i] : 0;
      final r = i < right.length ? right[i] : 0;
      if (l != r) return l.compareTo(r);
    }
    return 0;
  }

  @visibleForTesting
  static int compareVersions(String a, String b) => _compare(a, b);
}
