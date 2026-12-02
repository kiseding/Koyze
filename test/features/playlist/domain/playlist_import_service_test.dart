import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_manager.dart';
import 'package:koyze/features/playlist/domain/playlist_import_service.dart';

void main() {
  test('empty input is rejected before platform requests', () async {
    final service = PlaylistImportService(platforms: PlatformManager());

    expect(() => service.import(input: '  '), throwsA(isA<FormatException>()));
  });

  test('missing playlist configuration reports an actionable error', () async {
    final service = PlaylistImportService(platforms: PlatformManager());

    expect(
      () => service.import(input: 'https://example.com/playlist/1'),
      throwsA(
        predicate<FormatException>(
          (error) => error.message.contains('平台 JSON 配置'),
        ),
      ),
    );
  });

  test('imported playlist keeps the configured platform identity', () {
    const playlist = ImportedPlaylist(
      name: 'Demo',
      source: 'demo',
      sourceId: '42',
      songs: [],
    );

    expect(playlist.name, 'Demo');
    expect(playlist.source, 'demo');
    expect(playlist.sourceId, '42');
    expect(playlist.songs, isEmpty);
  });
}
