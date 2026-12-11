import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/koyze_song_tile.dart';
import 'package:koyze/features/player/domain/music_item.dart';

void main() {
  final sampleSong = MusicItem(
    id: 'track-1',
    name: '晴天',
    singer: '周杰伦',
    album: '叶惠美',
    source: 'kw',
    platform: 'kw',
    duration: const Duration(minutes: 4, seconds: 29),
  );

  testWidgets('点击歌曲行播放时触发高亮脉冲与封面扩散光环动效', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: KoyzeSongTile(
              song: sampleSong,
              showAlbum: true,
              showDuration: true,
              onTap: () => tapped++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ListTile), findsOneWidget);
    expect(find.text('晴天'), findsOneWidget);
    expect(find.text('周杰伦 · 叶惠美'), findsOneWidget);
    expect(find.text('4:29'), findsOneWidget);
    expect(find.byKey(const ValueKey('song-play-feedback-flash')), findsNothing);

    await tester.tap(find.text('晴天'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));

    expect(tapped, 1);
    expect(
      find.byKey(const ValueKey('song-play-feedback-flash')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('song-play-feedback-badge')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('song-play-feedback-ring')),
      findsOneWidget,
    );

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('song-play-feedback-flash')), findsNothing);
  });

  testWidgets('关闭播放反馈（如多选模式）时点击不触发播放脉冲', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: KoyzeSongTile(
              song: sampleSong,
              playFeedbackOnTap: false,
              selected: true,
              onTap: () => tapped++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('晴天'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));

    expect(tapped, 1);
    expect(find.byKey(const ValueKey('song-play-feedback-flash')), findsNothing);
  });

  testWidgets('播放中状态展示左侧指示条与均衡器图标', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: KoyzeSongTile(
              song: sampleSong,
              index: 0,
              isPlaying: true,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('song-playing-indicator-bar')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
  });

  testWidgets('高序号歌曲（如 1024）单行缩放不换行不溢出', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: KoyzeSongTile(
              song: sampleSong,
              index: 1023,
              showAlbum: true,
              showDuration: true,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1024'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
