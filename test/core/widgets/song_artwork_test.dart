import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/artwork_image.dart';
import 'package:koyze/core/widgets/song_artwork.dart';
import 'package:koyze/features/player/domain/music_item.dart';

MusicItem _song(String id, {String? artwork}) => MusicItem(
  id: id,
  name: '歌 $id',
  singer: '歌手',
  album: '',
  duration: const Duration(seconds: 200),
  source: 'kw',
  platform: 'kw',
  artwork: artwork,
);

void main() {
  group('ArtworkFill', () {
    test('已有封面的歌不发请求', () async {
      var calls = 0;
      final fill = ArtworkFill((song) async {
        calls++;
        return 'https://img.example.com/filled.jpg';
      });

      final url = await fill.resolve(_song('1', artwork: 'https://a/1.jpg'));

      expect(url, 'https://a/1.jpg');
      expect(calls, 0);
    });

    test('同一首歌只问一次，结果被记住', () async {
      var calls = 0;
      final fill = ArtworkFill((song) async {
        calls++;
        return 'https://img.example.com/${song.id}.jpg';
      });

      final song = _song('9');
      expect(await fill.resolve(song), 'https://img.example.com/9.jpg');
      expect(await fill.resolve(song), 'https://img.example.com/9.jpg');
      expect(fill.cachedFor(song), 'https://img.example.com/9.jpg');
      expect(calls, 1);
    });

    test('并发请求不会超过上限', () async {
      var active = 0;
      var peak = 0;
      final gates = <Completer<String?>>[];
      final fill = ArtworkFill(
        (song) {
          active++;
          peak = peak > active ? peak : active;
          final gate = Completer<String?>();
          gates.add(gate);
          return gate.future.whenComplete(() => active--);
        },
        maxConcurrent: 2,
      );

      final futures = [
        for (var i = 0; i < 5; i++) fill.resolve(_song('$i')),
      ];
      await Future<void>.delayed(Duration.zero);
      expect(gates.length, 2);

      // 逐个放行：每放开一个，才会有一个新的排进来。
      while (gates.isNotEmpty) {
        gates.removeAt(0).complete('https://img.example.com/x.jpg');
        await Future<void>.delayed(Duration.zero);
      }
      await Future.wait(futures);

      expect(peak, lessThanOrEqualTo(2));
    });

    test('拿不到封面时不缓存，可以再试', () async {
      var calls = 0;
      final fill = ArtworkFill((song) async {
        calls++;
        return null;
      });

      final song = _song('empty');
      expect(await fill.resolve(song), isNull);
      expect(fill.cachedFor(song), isNull);
      expect(await fill.resolve(song), isNull);
      expect(calls, 2);
    });

    test('平台换过之后清掉旧地址', () async {
      var calls = 0;
      final fill = ArtworkFill((song) async {
        calls++;
        return 'https://img.example.com/$calls.jpg';
      });

      final song = _song('7');
      expect(await fill.resolve(song), 'https://img.example.com/1.jpg');
      fill.clear();
      expect(fill.cachedFor(song), isNull);
      expect(await fill.resolve(song), 'https://img.example.com/2.jpg');
    });
  });

  group('SongArtwork', () {
    testWidgets('缺封面时先画占位图，补到之后换图', (tester) async {
      final gate = Completer<String?>();
      final fill = ArtworkFill((song) => gate.future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [artworkFillProvider.overrideWithValue(fill)],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 48,
                height: 48,
                child: SongArtwork(
                  _song('1'),
                  placeholder: const Icon(Icons.music_note),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(ArtworkPlaceholder), findsNothing);
      expect(find.byIcon(Icons.music_note), findsOneWidget);
      expect(find.byType(ArtworkImage), findsNothing);

      gate.complete('https://img.example.com/1.jpg');
      await tester.pump();

      final image = tester.widget<ArtworkImage>(find.byType(ArtworkImage));
      expect(image.url, 'https://img.example.com/1.jpg');
    });

    testWidgets('歌曲自带封面时直接显示，不等补图', (tester) async {
      var calls = 0;
      final fill = ArtworkFill((song) async {
        calls++;
        return null;
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [artworkFillProvider.overrideWithValue(fill)],
          child: MaterialApp(
            home: Scaffold(
              body: SongArtwork(
                _song('1', artwork: 'https://a/cover.jpg'),
                placeholder: const Icon(Icons.music_note),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final image = tester.widget<ArtworkImage>(find.byType(ArtworkImage));
      expect(image.url, 'https://a/cover.jpg');
      expect(calls, 0);
    });
  });
}
