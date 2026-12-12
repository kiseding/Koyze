import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/lyric/domain/lyric.dart';
import 'package:koyze/features/lyric/presentation/lyric_provider.dart';
import 'package:koyze/features/lyric/presentation/lyric_view.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';

void main() {
  testWidgets('shows loading state while the current lyric request is pending',
      (tester) async {
    final pending = Completer<Lyrics>();
    await _pumpView(tester, (_) => pending.future);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading lyrics'), findsOneWidget);
    expect(find.text('No lyrics'), findsNothing);
  });

  testWidgets('shows safe actionable error without exposing exception details',
      (tester) async {
    await _pumpView(
      tester,
      (_) => Future<Lyrics>.error(
        StateError('Authorization: Bearer secret-token'),
      ),
    );
    await tester.pump();

    expect(find.text('Could not load lyrics'), findsOneWidget);
    expect(find.text('Check the connection and try again'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('secret-token'), findsNothing);
    expect(find.textContaining('Authorization'), findsNothing);
  });

  testWidgets('shows the existing empty state when loading returns no lyrics',
      (tester) async {
    await _pumpView(tester, (_) async => Lyrics.empty());
    await tester.pump();

    expect(find.text('No lyrics'), findsOneWidget);
    expect(find.text('Search lyrics'), findsOneWidget);
    expect(find.text('Could not load lyrics'), findsNothing);
  });

  testWidgets('error retry starts the injected loader and renders its result',
      (tester) async {
    final retried = Completer<Lyrics>();
    var calls = 0;
    await _pumpView(tester, (_) {
      if (calls++ == 0) {
        return Future<Lyrics>.error(StateError('first failure'));
      }
      return retried.future;
    });
    await tester.pump();

    await tester.tap(find.text('Retry'));
    await tester.pump();

    expect(calls, 2);
    expect(find.text('Loading lyrics'), findsOneWidget);

    retried.complete(_lyrics('retry success'));
    await tester.pump();

    expect(find.text('retry success'), findsOneWidget);
    expect(find.text('Could not load lyrics'), findsNothing);
  });

  testWidgets('手动上下滚动歌词时清除景深虚化并提高远行清晰度，点选后恢复', (tester) async {
    final lines = [
      for (var i = 0; i < 16; i++)
        LyricLine(time: Duration(seconds: i * 4), text: '第 $i 行歌词'),
    ];
    final sought = <Duration>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMusicProvider.overrideWithValue(_music('scroll-song')),
          currentLineIndexProvider.overrideWithValue(0),
          timedLineIndexProvider.overrideWithValue(0),
          playerPositionProvider.overrideWith(PositionNotifier.new),
          lyricLoaderProvider.overrideWithValue(
            (_) async => Lyrics(raw: 'scroll-lyrics', lines: lines),
          ),
          lyricBlurProvider.overrideWith(() => _FixedLyricBlurNotifier(1.0)),
          seekProvider.overrideWithValue((position) async {
            sought.add(position);
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(body: LyricView(isFullScreen: true)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 静止跟唱态：远离当前行的歌词带有 ImageFiltered 景深虚化。
    expect(find.byType(ImageFiltered), findsWidgets);

    // 手动向上拖动歌词列表查看后面的歌词：虚化必须立即清除，远行歌词保持高可读性。
    await tester.drag(find.byType(ListView), const Offset(0, -340));
    await tester.pumpAndSettle();

    expect(
      find.byType(ImageFiltered),
      findsNothing,
      reason: '手动滚动浏览歌词时不应被景深虚化糊住',
    );
    final distantFinder = find.text('第 8 行歌词');
    expect(distantFinder, findsOneWidget);
    final distantStyle = tester
        .widget<AnimatedDefaultTextStyle>(
          find
              .ancestor(
                of: distantFinder,
                matching: find.byType(AnimatedDefaultTextStyle),
              )
              .first,
        )
        .style;
    expect(
      distantStyle.color!.a,
      greaterThanOrEqualTo(0.70),
      reason: '手动滚动时远行歌词也应清晰可见，不能淡到看不清',
    );

    // 点击远行歌词跳转后立刻退出手动浏览态并恢复景深虚化。
    await tester.tap(distantFinder);
    await tester.pumpAndSettle();
    expect(sought, [const Duration(seconds: 32)]);
    expect(find.byType(ImageFiltered), findsWidgets);

    // 显式卸载以取消内部倒计时器。
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _FixedLyricBlurNotifier extends LyricBlurNotifier {
  _FixedLyricBlurNotifier(this.initial);

  final double initial;

  @override
  double build() => initial;
}

Future<void> _pumpView(WidgetTester tester, LyricLoader loader) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentMusicProvider.overrideWithValue(_music('A')),
        currentLineIndexProvider.overrideWithValue(-1),
        playerPositionProvider.overrideWith(PositionNotifier.new),
        lyricLoaderProvider.overrideWithValue(loader),
      ],
      child: const MaterialApp(
        home: Scaffold(body: LyricView()),
      ),
    ),
  );
}

MusicItem _music(String id) => MusicItem(
      id: id,
      name: id,
      singer: 'artist',
      source: 'tx',
      platform: 'tx',
    );

Lyrics _lyrics(String value) => Lyrics(
      raw: value,
      lines: [LyricLine(time: Duration.zero, text: value)],
    );
