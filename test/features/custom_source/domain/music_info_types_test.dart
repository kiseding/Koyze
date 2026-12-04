import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/network/play_url_result.dart';
import 'package:koyze/features/custom_source/domain/custom_source_engine.dart';
import 'package:koyze/features/custom_source/domain/lx_source_capabilities.dart';
import 'package:koyze/features/player/domain/music_item.dart';

void main() {
  test('the requested quality stays at the front of LX types', () {
    for (final info in <Map<String, dynamic>>[
      {},
      {'types': ['128k', '320k']},
    ]) {
      final types = ensureMusicInfoTypes(info, 'flac');
      expect(types.first, 'flac');
      expect(types, containsAll(['320k', '128k']));
    }
  });

  test('normalizeScriptQuality accepts common script labels', () {
    expect(normalizeScriptQuality('flac'), 'flac');
    expect(normalizeScriptQuality('320k'), '320k');
    expect(normalizeScriptQuality('SQ'), 'flac');
    expect(normalizeScriptQuality('mp3'), '128k');
  });

  test('LX fields follow the live configuration for an arbitrary platform', () {
    addTearDown(ImportedPlatformRegistry.clearForTesting);

    void configure(String fieldPath) => ImportedPlatformRegistry.upsert(
      ImportedPlatform(
        api: PlatformApi(
          platformId: 'example_music',
          name: 'Example Music',
          shortName: 'Example',
          baseUrl: 'https://example.com',
          userAgent: 'Koyze',
          referer: '',
          calls: const [],
          scriptFields: {
            'hashHigh': fieldPath,
            'providerSongId': 'payload.identity',
            'missing': 'payload.empty',
            'source': 'payload.identity',
          },
        ),
        importedAt: DateTime.utc(2026),
      ),
    );

    final original = MusicItem(
      id: 'track-1',
      name: 'Track',
      singer: 'Artist',
      source: 'script',
      platform: 'example_music',
      songmid: 'track-mid',
      hash: 'HASH128',
      albumId: 'album-1',
      meta: const {
        'payload': {
          'identity': 17,
          'empty': '',
          'hq': 'HIGH',
          'lossless': 'LOSSLESS',
        },
        'types': ['flac', '320k'],
      },
    );
    final song = MusicItem.fromJson(original.toJson());
    configure('payload.empty || payload.hq');
    final first = buildLxMobileMusicInfo(song, song.platform);
    expect(first['songmid'], 'track-mid');
    expect(first['hash'], 'HASH128');
    expect(first['albumId'], 'album-1');
    expect(first['hashHigh'], 'HIGH');
    expect(first['providerSongId'], 17);
    expect(first['source'], 'example_music');
    expect(first['types'], ['flac', '320k']);
    expect(first, isNot(contains('missing')));

    configure('payload.lossless');
    expect(buildLxMobileMusicInfo(song, song.platform)['hashHigh'], 'LOSSLESS');

    ImportedPlatformRegistry.clearForTesting();
    expect(buildLxMobileMusicInfo(song, song.platform), isNot(contains('hashHigh')));
  });
}
