import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_import_source.dart';

class _TextAdapter implements HttpClientAdapter {
  _TextAdapter(this.body, {this.status = 200});

  final String body;
  final int status;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/plain; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

PlatformApiImportSource _source(_TextAdapter adapter) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
    ),
  )..httpClientAdapter = adapter;
  return PlatformApiImportSource(dio: dio);
}

void main() {
  test('拒绝非 HTTPS 链接', () async {
    final adapter = _TextAdapter('{}');
    expect(
      () => _source(adapter).fetch('http://example.com/platform.json'),
      throwsA(isA<PlatformApiRemoteImportException>()),
    );
    expect(adapter.lastRequest, isNull);
  });

  test('读取 HTTPS 链接的原文', () async {
    final adapter = _TextAdapter('{"platform":"migu"}');
    final text = await _source(
      adapter,
    ).fetch('https://example.com/platform.json');

    expect(text, '{"platform":"migu"}');
    expect(adapter.lastRequest!.uri.scheme, 'https');
  });

  test('HTTP 错误转成可读提示', () async {
    final adapter = _TextAdapter('not found', status: 404);
    expect(
      () => _source(adapter).fetch('https://example.com/missing.json'),
      throwsA(
        isA<PlatformApiRemoteImportException>().having(
          (error) => error.message,
          'message',
          contains('404'),
        ),
      ),
    );
  });

  test('空内容拒绝导入', () async {
    final adapter = _TextAdapter('   ');
    expect(
      () => _source(adapter).fetch('https://example.com/empty.json'),
      throwsA(isA<PlatformApiRemoteImportException>()),
    );
  });

  test('去掉链接返回的 UTF-8 BOM', () async {
    final adapter = _TextAdapter('\uFEFF{"platform":"kg"}');
    final text = await _source(adapter).fetch('https://example.com/kg.json');

    // BOM 留着会让后面的 jsonDecode 认不出平台 id，替换也就走不到。
    expect(text, '{"platform":"kg"}');
  });
}
