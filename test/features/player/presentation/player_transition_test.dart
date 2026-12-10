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
          const AsyncValue.data(Duration(seconds: 200)),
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

  testWidgets('打开时位图接管不把整页压暗再淡入', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 打开到 0.4 就停住：此时实时正文已被位图接管压到 1%，位图必须是全亮的。
    playerRouteProgress.value = 0.4;
    await tester.pumpWidget(harness());
    for (var i = 0; i < 20; i++) {
      await tester.pump();
    }

    final snapshot = tester
        .widgetList<RawImage>(
          find.descendant(
            of: find.byType(PlayerScreen),
            matching: find.byType(RawImage),
          ),
        )
        .where((widget) => widget.image != null);
    if (snapshot.isEmpty) return; // 测试环境抓不到 layer 时走实时正文，跳过
    final opacity = tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.byWidget(snapshot.first),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(
      opacity,
      1.0,
      reason: '位图接管时必须全亮；跟着 contentOpacity 会是 0，整页闪一下再淡回来',
    );

    // 交错淡入也不该在抓图后回退：标题/歌名要一直处在终态。
    final stagger = find.ancestor(
      of: find.text('测试歌曲名称'),
      matching: find.byType(Opacity),
    );
    final staggerOpacities = tester
        .widgetList<Opacity>(stagger)
        .map((widget) => widget.opacity)
        .toList();
    expect(
      staggerOpacities,
      isNot(contains(0.0)),
      reason: '打开阶段控件不能先消失再淡入',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('打开时无位图正文随进度淡入，不首帧落位', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // 慢回读设备（真机常见）：抓图迟迟不回或翻成 failed，打开全程没有位图，
    // 实时正文是唯一画面。旧代码这一支写死 1.0，首帧整页就全亮落位——顶栏
    // 「正在播放」先于 morph 成形出现。现在正文应随进度淡入。
    playerRouteProgress.value = 0.2;
    await tester.pumpWidget(harness());
    await settleSnapshot(tester);

    // 若意外抓到了位图，说明走的是位图接管路径，本测试前提（无位图）不成立。
    final hasBitmap = tester
        .widgetList<RawImage>(
          find.descendant(
            of: find.byType(PlayerScreen),
            matching: find.byType(RawImage),
          ),
        ).any((widget) => widget.image != null);
    if (hasBitmap) return;

    double minBodyOpacity() => find
        .ancestor(
          of: find.text('测试歌曲名称'),
          matching: find.byType(Opacity),
        )
        .evaluate()
        .map((element) => (element.widget as Opacity).opacity)
        .reduce((a, b) => a < b ? a : b);

    expect(
      minBodyOpacity(),
      lessThanOrEqualTo(0.05),
      reason: '进度 0.2 时正文应几乎不可见（淡入下限 1%），不能首帧全亮落位',
    );

    // 进度走完：正文应已浮现。
    playerRouteProgress.value = 0.95;
    await tester.pump();
    await tester.pump();
    expect(
      minBodyOpacity(),
      greaterThanOrEqualTo(0.9),
      reason: '进度 0.95 时正文应基本浮现',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('关到一半时位图与 chrome 一起淡出', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    playerRouteProgress.value = 1.0;
    await tester.pumpWidget(harness());
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }

    edgeDragActive = true;
    playerRouteProgress.value = 0.5;
    await tester.pump();
    await tester.pump();

    final opacities = find
        .ancestor(of: find.text('测试歌曲名称'), matching: find.byType(Opacity))
        .evaluate()
        .map((element) => (element.widget as Opacity).opacity)
        .toList();
    expect(opacities, contains(0.0), reason: '关闭中正文应已淡出');
    edgeDragActive = false;
    expect(tester.takeException(), isNull);
  });

  testWidgets('首次下滑关闭时飞行封面全程留在屏幕内', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    playerRouteProgress.value = 1.0;
    await tester.pumpWidget(harness());
    await settleSnapshot(tester);

    // 先从左缘起手右滑（EdgeSwipeDismiss 也在监听横向手势），
    // 再垂直往下拖：这是「首次下滑」最容易撞上 morph 记账错位的路径。
    edgeDragActive = true;
    await tester.pump();
    edgeDragActive = false;
    await tester.pump();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PlayerScreen)),
    );
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 36));
      await tester.pump(const Duration(milliseconds: 16));

      final flight = find.byKey(
        const ValueKey('full-player-flight-artwork'),
      );
      if (flight.evaluate().isEmpty) continue;
      final box = tester.renderObject<RenderBox>(flight);
      final rect = box.localToGlobal(Offset.zero) & box.size;
      expect(
        rect.left,
        greaterThanOrEqualTo(-1),
        reason: '关闭过程中封面不能跑到屏幕左侧之外（rect=$rect）',
      );
      expect(
        rect.right,
        lessThanOrEqualTo(420 + 1),
        reason: '关闭过程中封面不能跑到屏幕右侧之外（rect=$rect）',
      );
    }
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  test('飞行封面终点不用屏幕外的记录值', () {
    // `_recordMorphTargets` 只在封面页可见时记录 `_artworkKey`；切到歌词页
    // 后 PageView 会把封面页平移到屏幕左侧，坐标变负。源码护栏：两条规则
    // 都必须在，否则首次下滑关闭会让封面飞出屏幕左边。
    final source = File(
      'lib/features/player/presentation/player_screen.dart',
    ).readAsStringSync();
    final start = source.indexOf('void _recordMorphTargets()');
    expect(start, greaterThan(0));
    final end = source.indexOf('bool _isSaneArtworkRect', start);
    final block = source.substring(start, end);
    expect(
      block,
      contains('if (_currentPage == 0)'),
      reason: '只在封面页记录封面矩形',
    );
    expect(
      block,
      contains('_isSaneArtworkRect'),
      reason: '记录到的矩形必须过屏内与正方形校验',
    );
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
