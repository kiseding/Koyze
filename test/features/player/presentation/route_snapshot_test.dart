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

/// 播放页转场快照：正文只画一次，进度 tick 不再重建整棵子树；
/// 进出场期间缩放的是 RepaintBoundary 抓出来的位图。
void main() {
  tearDown(() {
    playerRouteProgress.value = 0;
    playerRouteDismissLocked = false;
  });

  Widget harness() {
    final music = MusicItem(
      id: 'snapshot-t1',
      name: '快照测试歌曲',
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

  Future<void> pumpAt(WidgetTester tester, double progress) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    playerRouteProgress.value = progress;
    await tester.pumpWidget(harness());
    await tester.pump();
  }

  testWidgets('进度 tick 不重建播放器正文', (tester) async {
    await pumpAt(tester, 0.4);
    // 等首帧抓图完成（抓图会切一次 captureMode 并重建正文）。
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }
    final bodyFinder = find.descendant(
      of: find.byType(PlayerScreen),
      matching: find.byType(Scaffold),
    );
    final before = tester.widgetList<Scaffold>(bodyFinder).single;

    for (final progress in <double>[0.45, 0.5, 0.55, 0.6]) {
      playerRouteProgress.value = progress;
      await tester.pump();
    }

    final after = tester.widgetList<Scaffold>(bodyFinder).single;
    expect(
      identical(before, after),
      isTrue,
      reason: '进度变化只应改外层矩形，正文 Widget 必须复用',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('展开动画中飞行封面独占封面区域', (tester) async {
    await pumpAt(tester, 0.6);
    for (var i = 0; i < 20; i++) {
      await tester.pump();
    }

    final fullArtwork = find.byKey(
      const ValueKey('full-player-artwork-reveal'),
    );
    expect(tester.widget<Opacity>(fullArtwork).opacity, 0);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget.runtimeType.toString() == '_RouteArtworkMorphOverlay',
      ),
      findsOneWidget,
      reason: '飞行封面仍负责承接迷你栏到大封面的转场',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('完全展开后收起时仍只有飞行封面可见', (tester) async {
    await pumpAt(tester, 1.0);
    for (var i = 0; i < 20; i++) {
      await tester.pump();
    }

    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('full-player-artwork-reveal')),
          )
          .opacity,
      1,
    );
    playerRouteProgress.value = 0.75;
    await tester.pump();
    await tester.pump();

    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('full-player-artwork-reveal')),
          )
          .opacity,
      0,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget.runtimeType.toString() == '_RouteArtworkMorphOverlay',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('完全展开时不发起含大封面的快照', (tester) async {
    await pumpAt(tester, 1.0);
    for (var i = 0; i < 20; i++) {
      await tester.pump();
    }

    playerRouteProgress.value = 0.75;
    await tester.pump();
    await tester.pump();

    final snapshots = tester
        .widgetList<RawImage>(
          find.descendant(
            of: find.byType(PlayerScreen),
            matching: find.byType(RawImage),
          ),
        )
        .where((widget) => widget.image != null);
    expect(snapshots, isEmpty, reason: '完全展开时正文封面已显现，因此不应抓取整页快照');
    expect(tester.takeException(), isNull);
  });

  testWidgets('抓图晚到时不接管，避免内容重新淡入一遍', (tester) async {
    // `toImage` 要等 GPU 回读，回来时转场已经走过半程。此刻实时正文是
    // 全亮的（位图必须拍到终态内容），换上位图会让它按 contentOpacity
    // 从 0 重新浮现一次——鸿蒙上打开播放器"走两次转场"就是这么来的。
    await pumpAt(tester, 0.6);
    for (var i = 0; i < 20; i++) {
      await tester.pump();
    }

    final snapshots = tester
        .widgetList<RawImage>(
          find.descendant(
            of: find.byType(PlayerScreen),
            matching: find.byType(RawImage),
          ),
        )
        .where((w) => w.image != null);
    expect(snapshots, isEmpty, reason: '晚到的位图不该接管已经铺开的画面');
    expect(tester.takeException(), isNull);
  });
}
