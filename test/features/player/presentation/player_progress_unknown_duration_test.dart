import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/player_route_progress.dart';
import 'package:koyze/features/lyric/domain/lyric.dart';
import 'package:koyze/features/lyric/presentation/lyric_provider.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/domain/player_service.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/player/presentation/player_screen.dart';
import 'package:koyze/features/player/presentation/widgets/player_progress_bar.dart';

/// 时长未知时进度条必须停在 0，不能显示成满格。
///
/// 旧实现用 1ms 当总时长兜底，`position / 1ms` 被 clamp 成 1.0，进度条
/// 永远满格且不动——用户看到的就是「有声音，但进度条不动」。这条测试把
/// 「没有时长 → 0 比例 + 不允许拖动」钉住。
void main() {
  tearDown(() {
    playerRouteProgress.value = 0;
  });

  Widget harness() {
    final music = MusicItem(
      id: 't1',
      name: '测试歌曲名称',
      singer: '测试歌手',
      source: 'local',
    );
    return ProviderScope(
      overrides: [
        currentMusicProvider.overrideWithValue(music),
        playerServiceProvider.overrideWithValue(PlayerService()),
        currentMediaItemProvider.overrideWith((ref) => Stream.value(null)),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(
            PlaybackState(
              playing: false,
              processingState: AudioProcessingState.idle,
              controls: const [],
              systemActions: const {},
            ),
          ),
        ),
        // 接口没给 duration、引擎也还没回报。
        durationProvider.overrideWithValue(
          const AsyncValue.data(Duration.zero),
        ),
        playModeProvider.overrideWithValue(PlayMode.sequential),
        playerPositionProvider.overrideWith(PositionNotifier.new),
        beginScrubProvider.overrideWithValue(() async => 0),
        finishScrubProvider.overrideWithValue(
          (int gen, Duration target, {required bool resumeAfter}) async {},
        ),
        cancelScrubProvider.overrideWithValue((int gen) async {}),
        currentLyricProvider.overrideWithValue(Lyrics.empty()),
        currentLineIndexProvider.overrideWithValue(-1),
      ],
      child: MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF111111),
            brightness: Brightness.light,
          ),
          scaffoldBackgroundColor: Colors.white,
        ),
        home: const Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: Color(0xFFB8D4FF)),
              PlayerScreen(),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('时长未知时进度条显示 0，且按下去不会开始 seek', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    playerRouteProgress.value = 1.0;
    await tester.pumpWidget(harness());
    await tester.pump();

    final bar = find.byType(PlayerProgressBar);
    expect(bar, findsOneWidget);
    expect(
      tester.widget<PlayerProgressBar>(bar).ratio,
      0.0,
      reason: '没有时长时不能兜成 1ms，否则比例恒为 1（满格不动）',
    );

    final gesture = await tester.startGesture(tester.getCenter(bar));
    await tester.pump();
    expect(
      tester.widget<PlayerProgressBar>(bar).seeking,
      isFalse,
      reason: '没有时长就没有可跳的目标，不该冻结进度进入 seek 状态',
    );
    expect(tester.widget<PlayerProgressBar>(bar).ratio, 0.0);

    await gesture.up();
    await tester.pump();
    expect(tester.widget<PlayerProgressBar>(bar).seeking, isFalse);
  });
}
