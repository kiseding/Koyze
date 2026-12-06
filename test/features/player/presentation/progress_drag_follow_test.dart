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

/// 进度条拖动必须在一个手势里连续跟手。
///
/// 进度条嵌在播放器的横向 `PageView` 里，两者都是横向拖动识别器。以前用
/// 普通 `GestureDetector`，PageView 会在拖动中途把后续事件抢走，拇指只能
/// 「一段一段」地走，用户不得不靠点击来跳。这里锁住行为：按下即开始、
/// 每次移动都推进比例、松手才提交。
void main() {
  tearDown(() {
    playerRouteProgress.value = 0;
  });

  Widget harness() {
    final music = MusicItem(
      id: 't1',
      name: '测试歌曲名称',
      singer: '测试歌手',
      duration: const Duration(seconds: 200),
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
        durationProvider.overrideWithValue(
          AsyncValue.data(const Duration(seconds: 200)),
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
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFFB8D4FF)),
              const PlayerScreen(),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('按下即跟手，同一个手势里连续推进且不翻页', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    playerRouteProgress.value = 1.0;
    await tester.pumpWidget(harness());
    await tester.pump();

    final bar = find.byType(PlayerProgressBar);
    expect(bar, findsOneWidget);

    double ratio() => tester.widget<PlayerProgressBar>(bar).ratio;

    final gesture = await tester.startGesture(tester.getCenter(bar));
    await tester.pump();
    // 按在中点：比例应当直接跳到 0.5 附近，而不是等滑过 slop 才动。
    expect(ratio(), closeTo(0.5, 0.06));
    expect(tester.widget<PlayerProgressBar>(bar).seeking, isTrue);

    final samples = <double>[];
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(12, 0));
      await tester.pump();
      samples.add(ratio());
    }
    // 每一步都在推进，而且没有被打断（中断会表现为某几步原地不动）。
    for (var i = 1; i < samples.length; i++) {
      expect(
        samples[i],
        greaterThan(samples[i - 1]),
        reason: '第 $i 次移动没有推进比例：拖动被别的识别器抢走了',
      );
    }

    // 拖动期间不能翻到歌词页。
    final pageView = tester.widget<PageView>(find.byType(PageView).first);
    expect(pageView.controller?.page ?? 0, 0);

    final last = samples.last;
    await gesture.up();
    await tester.pumpAndSettle();
    // 松手后退出预览态，交还播放位置。
    expect(
      tester.widget<PlayerProgressBar>(bar).seeking,
      isFalse,
      reason: '松手后必须退出 seek 预览；卡在预览态就等于「进度条停在手拖的位置」',
    );
    expect(last, greaterThan(0.5));
  });
}
