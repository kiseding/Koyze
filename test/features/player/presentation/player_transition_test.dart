import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/card_expand.dart';
import 'package:koyze/core/player_route_progress.dart';
import 'package:koyze/features/lyric/domain/lyric.dart';
import 'package:koyze/features/lyric/presentation/lyric_provider.dart';
import 'package:koyze/features/lyric/presentation/lyric_view.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/domain/player_service.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/player/presentation/player_screen.dart';

/// 全屏播放器转场的三处回归护栏：
/// 1. 竖屏大封面必须始终正方形并水平居中（矮屏不能压成扁长方形）。
/// 2. 切到歌词页后标题与返回箭头要跟着页码更新。
/// 3. 关闭时封面缩小的过程中，其它元素（标题/歌名/歌词/按钮/背景）
///    要整体淡出，而不是只有封面在动。
void main() {
  tearDown(() {
    playerRouteProgress.value = 0;
    playerRouteDismissLocked = false;
    edgeDragActive = false;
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

  Future<void> settleSnapshot(WidgetTester tester) async {
    // 让首帧抓图走到「失败 / 完成」的稳定态（测试环境抓不到 layer，
    // 很快会翻成 snapshotCaptureFailed）。
    for (var i = 0; i < 20; i++) {
      await tester.pump();
    }
  }

  testWidgets('竖屏大封面在各屏高下都保持正方形并水平居中', (tester) async {
    for (final height in <double>[900, 700, 667, 640, 568]) {
      tester.view.physicalSize = Size(375, height);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      playerRouteProgress.value = 1.0;
      await tester.pumpWidget(harness());
      await settleSnapshot(tester);

      final reveal = find.byKey(const ValueKey('full-player-artwork-reveal'));
      final clip = find
          .descendant(of: reveal, matching: find.byType(ClipRRect))
          .first;
      final rect = tester.getRect(clip);

      expect(
        rect.width,
        closeTo(rect.height, 0.5),
        reason: '屏高 $height：封面必须是正方形，不能是长方形',
      );
      expect(
        rect.center.dx,
        closeTo(375 / 2, 0.5),
        reason: '屏高 $height：封面必须水平居中',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('切到歌词页后标题与返回箭头同步更新', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    playerRouteProgress.value = 1.0;
    await tester.pumpWidget(harness());
    await settleSnapshot(tester);

    // 缓存正文必须随页码更新标题（封面页 = 正在播放）。
    expect(find.text('Now playing'), findsOneWidget);

    // 横滑切到歌词页。
    await tester.drag(find.byType(PageView), const Offset(-360, 0));
    await tester.pumpAndSettle();

    // 标题跟着变成「歌词」，内容也确实是歌词视图。
    expect(find.text('Lyrics'), findsOneWidget);
    expect(find.text('Now playing'), findsNothing);
    expect(find.byType(LyricView), findsOneWidget);

    // 返回箭头在歌词页要转 90°（朝左返回封面）。
    final rotation = tester.widget<AnimatedRotation>(
      find.byType(AnimatedRotation).first,
    );
    expect(rotation.turns, 0.25, reason: '歌词页返回箭头应为返回朝左');
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭时非封面元素随进度整体淡出', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    playerRouteProgress.value = 1.0;
    await tester.pumpWidget(harness());
    await settleSnapshot(tester);

    // 关闭进行中，进度到 0.85：正文（含歌名）应已完全透明，
    // 只剩飞行封面继续收向迷你栏。
    edgeDragActive = true;
    playerRouteProgress.value = 0.85;
    await tester.pump();
    await tester.pump();

    final opacities = find
        .ancestor(of: find.text('测试歌曲名称'), matching: find.byType(Opacity))
        .evaluate()
        .map((element) => (element.widget as Opacity).opacity)
        .toList();
    expect(opacities, contains(0.0), reason: '关闭到 0.85 时正文必须整体淡出，不能只有封面在动');

    // 飞行封面仍在场（负责从大封面收向迷你栏）。
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget.runtimeType.toString() == '_RouteArtworkMorphOverlay',
      ),
      findsOneWidget,
    );

    edgeDragActive = false;
    expect(tester.takeException(), isNull);
  });

  test('播放队列面板用弹层档模糊，并单独采样背景', () {
    final source = File(
      'lib/features/player/presentation/player_screen.dart',
    ).readAsStringSync();
    final start = source.indexOf('void _showPlaylist(BuildContext context)');
    expect(start, greaterThan(0));
    final end = source.indexOf('void _', start + 10);
    final block = source.substring(start, end < 0 ? source.length : end);

    expect(block, contains('style: AppGlassStyle.sheet'));
    expect(block, contains('blurBehind: true'));
    expect(block, contains('shareBackdrop: false'));
    expect(block, isNot(contains('style: AppGlassStyle.regular')));
  });
}
