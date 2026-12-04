import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/configured_platform.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';

void main() {
  test('configured tracks retain unmapped fields for source scripts', () {
    final api = parsePlatformApiMap({
      'platform': 'demo',
      'name': 'Demo',
      'calls': [
        {
          'id': 'search',
          'url': 'https://example.com/search',
          'response': {
            'listPath': 'tracks',
            'fields': {'id': 'trackId', 'name': 'title', 'singer': 'artist'},
          },
        },
      ],
    });
    final source = ConfiguredPlatform(api: api);
    addTearDown(source.dispose);
    final raw = <String, dynamic>{
      'trackId': 'track-1',
      'title': 'Song',
      'artist': 'Singer',
      'playbackKey': 'opaque-key',
      'options': {'quality': 'lossless'},
    };

    final song = source.parseItem(raw, 'demo');

    expect(song.id, 'track-1');
    expect(song.platform, 'demo');
    expect(song.meta, containsPair('playbackKey', 'opaque-key'));
    expect(song.meta, containsPair('options', {'quality': 'lossless'}));
  });
}
