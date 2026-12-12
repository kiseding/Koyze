import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/koyze_song_tile.dart';
import 'package:koyze/core/widgets/song_artwork.dart';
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

  testWidgets('歌名与封面在同一高度内垂直居中，大字体缩放亦不溢出', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: KoyzeSongTile(
              song: sampleSong,
              index: 0,
              showAlbum: true,
              showDuration: true,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final coverRect = tester.getRect(find.byType(SongArtwork));
    final titleRect = tester.getRect(find.text('晴天'));
    final subtitleRect = tester.getRect(find.text('周杰伦 · 叶惠美'));
    final coverCenter = coverRect.center.dy;
    // 文字块（歌名 + 副标题）整体的中心应与封面中心对齐，而不是歌名贴住封面顶边。
    final textBlockCenter = (titleRect.top + subtitleRect.bottom) / 2;
    expect(
      textBlockCenter,
      closeTo(coverCenter, 4),
      reason: '两行文字块应与封面在同一高度内垂直居中，不应贴顶或下沉',
    );

    // 系统放大字体 1.5x 时容器自然撑高，不发生溢出。
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: KoyzeSongTile(
                song: sampleSong,
                index: 0,
                showAlbum: true,
                showDuration: true,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('行槽比卡片高时，序号/封面/文字仍以卡片中心垂直对齐', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 76,
              child: KoyzeSongTile(
                song: sampleSong,
                index: 0,
                showAlbum: true,
                showDuration: true,
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cardCenter = tester.getRect(find.byType(KoyzeSongTile)).center.dy;
    final coverCenter = tester.getRect(find.byType(SongArtwork)).center.dy;
    final titleRect = tester.getRect(find.text('晴天'));
    final subtitleRect = tester.getRect(find.text('周杰伦 · 叶惠美'));
    final textBlockCenter = (titleRect.top + subtitleRect.bottom) / 2;
    final rankCenter = tester.getRect(find.text('1')).center.dy;

    expect(coverCenter, closeTo(cardCenter, 1), reason: '封面应与卡片中心对齐');
    expect(rankCenter, closeTo(cardCenter, 1), reason: '序号应与卡片中心对齐');
    expect(textBlockCenter, closeTo(cardCenter, 2), reason: '文字块应与卡片中心对齐');
  });
}
