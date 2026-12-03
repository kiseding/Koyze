import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/widgets/artwork_disk_cache.dart';
import 'package:koyze/core/widgets/artwork_image.dart';

final class _CountingArtworkLoader extends ArtworkBytesLoader {
  _CountingArtworkLoader(this.gate);

  final Completer<void> gate;
  final started = Completer<void>();
  int calls = 0;

  @override
  Future<Uint8List> load(
    Uri uri,
    Map<String, String> headers,
    void Function(int, int?) onProgress,
  ) async {
    calls++;
    if (!started.isCompleted) started.complete();
    await gate.future;
    return Uint8List.fromList([1, 2, 3, 4]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'same artwork download is deduplicated and leaves no partial file',
    () async {
      final root = await Directory.systemTemp.createTemp('artwork_cache_');
      addTearDown(() => root.delete(recursive: true));
      final gate = Completer<void>();
      final loader = _CountingArtworkLoader(gate);
      final cache = ArtworkDiskCache(loader: loader, rootOverride: root.path);
      await cache.ensureReady();

      final first = cache.ensureLocalFile('https://images.example/cover.jpg');
      final second = cache.ensureLocalFile('https://images.example/cover.jpg');
      await loader.started.future;
      expect(loader.calls, 1);
      gate.complete();

      final files = await Future.wait([first, second]);
      expect(files.first?.path, files.last?.path);
      expect(await files.first!.readAsBytes(), [1, 2, 3, 4]);
      expect(
        root.listSync().where((entity) => entity.path.endsWith('.part')),
        isEmpty,
      );
    },
  );

  test('configured fallback rendition is cached under the original URL',
      () async {
    // 降级候选来自平台配置，而不是代码里认识的 CDN。
    ImportedPlatformRegistry.hydrate([
      ImportedPlatform(
        api: const PlatformApi(
          platformId: 'tx',
          name: 'tx',
          shortName: 'tx',
          baseUrl: 'https://y.qq.com/',
          userAgent: 'UA',
          referer: 'https://y.qq.com/',
          calls: [],
          artwork: PlatformApiArtwork(
            hosts: ['gtimg.cn'],
            fallbacks: [
              PlatformApiArtworkRule(
                pattern: 'R1000x1000',
                replace: 'R500x500',
              ),
            ],
          ),
        ),
        importedAt: DateTime(2026),
      ),
    ]);
    addTearDown(ImportedPlatformRegistry.clearForTesting);

    final root = await Directory.systemTemp.createTemp('artwork_cache_');
    addTearDown(() => root.delete(recursive: true));
    const requested =
        'https://y.gtimg.cn/music/photo_new/T002R1000x1000M000abc.jpg';
    const fallback =
        'https://y.gtimg.cn/music/photo_new/T002R500x500M000abc.jpg';
    final loader = _UrlMapArtworkLoader({
      requested: () => throw NetworkImageLoadException(
            statusCode: 404,
            uri: Uri.parse(requested),
          ),
      fallback: () => Uint8List.fromList([9, 8, 7, 6]),
    });
    final cache = ArtworkDiskCache(loader: loader, rootOverride: root.path);
    await cache.ensureReady();

    final file = await cache.ensureLocalFile(requested);
    expect(file, isNotNull);
    expect(await file!.readAsBytes(), [9, 8, 7, 6]);
    expect(loader.urls, [requested, fallback]);
    expect(await cache.bytesForUrl(requested), [9, 8, 7, 6]);
  });
}

final class _UrlMapArtworkLoader extends ArtworkBytesLoader {
  _UrlMapArtworkLoader(this.responses);

  final Map<String, Uint8List Function()> responses;
  final urls = <String>[];

  @override
  Future<Uint8List> load(
    Uri uri,
    Map<String, String> headers,
    void Function(int, int?) onProgress,
  ) async {
    final key = uri.toString();
    urls.add(key);
    final response = responses[key];
    if (response == null) {
      throw StateError('unexpected artwork url $key');
    }
    return response();
  }
}
