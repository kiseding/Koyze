import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:koyze/core/audio/equalizer_bridge.dart';
import 'package:koyze/core/player_route_progress.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/widgets/adaptive_song_list.dart';
import 'package:koyze/core/widgets/compact_high_resolution_scale.dart';
import 'package:koyze/core/widgets/frosted_tab_header.dart';
import 'package:koyze/core/widgets/gradient_bar_backgrounds.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/core/widgets/landscape_split_pane.dart';
import 'package:koyze/core/widgets/play_pulse_button.dart';
import 'package:koyze/core/widgets/root_shell_layout.dart';
import 'package:koyze/features/cloud/presentation/cloud_provider.dart';
import 'package:koyze/features/download/domain/download_task.dart';
import 'package:koyze/features/download/presentation/download_provider.dart';
import 'package:koyze/features/download/presentation/download_screen.dart';
import 'package:koyze/features/equalizer/presentation/equalizer_provider.dart';
import 'package:koyze/features/home/presentation/home_hero_card.dart';
import 'package:koyze/features/home/presentation/home_screen.dart';
import 'package:koyze/features/home/presentation/independent_side_rail.dart';
import 'package:koyze/features/home/presentation/main_scaffold.dart';
import 'package:koyze/features/lyric/domain/lyric.dart';
import 'package:koyze/features/lyric/presentation/lyric_provider.dart';
import 'package:koyze/features/lyric/presentation/lyric_view.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/domain/player_service.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/player/presentation/player_screen.dart';
import 'package:koyze/features/playlist/data/playlist_repository.dart';
import 'package:koyze/features/playlist/domain/playlist.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/features/playlist/presentation/playlist_screen.dart';
import 'package:koyze/features/search/domain/album_tracks.dart';
import 'package:koyze/features/search/presentation/album_detail_screen.dart';
import 'package:koyze/features/search/presentation/album_tracks_provider.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:koyze/features/settings/presentation/settings_screen.dart';
import 'package:koyze/features/stats/data/play_history_store.dart';
import 'package:koyze/features/stats/presentation/play_history_provider.dart';
import 'package:koyze/features/stats/presentation/stats_screen.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';

class _MemoryPlaylistRepository implements PlaylistRepository {
  _MemoryPlaylistRepository(this.snapshot);

  PlaylistSnapshot snapshot;

  @override
  Future<PlaylistSnapshot> load() async => snapshot;

  @override
  Future<void> save(PlaylistSnapshot value) async => snapshot = value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    playerRouteProgress.value = 1;
  });

  tearDown(() {
    playerRouteProgress.value = 0;
  });

  Widget playerHarness({required MusicItem music, double textScale = 1.0}) {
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
          const AsyncValue.data(Duration(seconds: 210)),
        ),
        playModeProvider.overrideWithValue(PlayMode.sequential),
        playerPositionProvider.overrideWith(PositionNotifier.new),
        beginScrubProvider.overrideWithValue(() async => 0),
        finishScrubProvider.overrideWithValue(
          (int gen, Duration target, {required bool resumeAfter}) async {},
        ),
        cancelScrubProvider.overrideWithValue((int gen) async {}),
        currentLyricProvider.overrideWithValue(
          const Lyrics(
            raw: '[00:05.00]Studio landscape first lyric line',
            lines: [
              LyricLine(
                time: Duration(seconds: 5),
                text: 'Studio landscape first lyric line',
              ),
              LyricLine(
                time: Duration(seconds: 12),
                text: 'Studio landscape second lyric line',
              ),
            ],
          ),
        ),
        currentLineIndexProvider.overrideWithValue(0),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const PlayerScreen(),
      ),
    );
  }

  testWidgets('桌面/平板横屏全屏播放器启用 Studio 双栏舞台并可切换歌词与队列', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final music = MusicItem(
      id: 'studio-1',
      name: 'Studio Song',
      singer: 'Studio Artist',
      duration: const Duration(seconds: 210),
      source: 'local',
    );

    await tester.pumpWidget(playerHarness(music: music));
    await tester.pump(const Duration(milliseconds: 300));

    final rightStage = find.byKey(const ValueKey('studio-player-right-stage'));
    expect(rightStage, findsOneWidget);
    expect(find.byKey(const ValueKey('studio-stage-lyrics')), findsOneWidget);
    expect(find.byType(LyricView), findsOneWidget);
    expect(find.text('Studio Song'), findsWidgets);

    // 右侧舞台严格在左侧播放台右侧
    expect(tester.getTopLeft(rightStage).dx, greaterThan(450));

    // 点击顶栏分段胶囊切换到内联队列
    await tester.tap(find.byIcon(Icons.queue_music_rounded).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('studio-stage-queue')), findsOneWidget);
    expect(find.byType(LyricView), findsNothing);

    // 切回歌词
    await tester.tap(find.byIcon(Icons.lyrics_outlined).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('studio-stage-lyrics')), findsOneWidget);
    expect(find.byType(LyricView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机矮横屏放大字体下全屏播放器不发生溢出', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final music = MusicItem(
      id: 'phone-1',
      name: 'Very Long Landscape Track Title That Wraps Or Ellipsizes',
      singer: 'Phone Landscape Artist',
      duration: const Duration(seconds: 185),
      source: 'local',
    );

    await tester.pumpWidget(playerHarness(music: music, textScale: 1.35));
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const ValueKey('studio-player-right-stage')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏首页在桌面视口启用双栏布局并保留卡片管理按钮', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playlistsProvider.overrideWithValue(const [])],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RootShellLayout(
            usesSideNavigation: true,
            child: Scaffold(body: HomeScreen()),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HomeHeroCard), findsOneWidget);
    expect(find.byType(FrostedHeaderButton), findsOneWidget);
    expect(find.text('卡片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏歌单页无自建歌单时采用全宽 2+3 对称 Bento 布局且不显示空自定义栏', (tester) async {
    tester.view.physicalSize = const Size(1280, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        playlistRepositoryProvider.overrideWithValue(
          _MemoryPlaylistRepository(
            PlaylistSnapshot(schemaVersion: 1, playlists: const []),
          ),
        ),
      ],
    );
    await container.read(playlistServiceProvider).init();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RootShellLayout(
            usesSideNavigation: true,
            child: Scaffold(body: PlaylistScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final s = S.fromLocale(const Locale('zh'));
    // 第一行 2 卡（收藏 + 推荐）并排
    final favorites = find.text(s.favorites);
    final recommend = find.text(s.forYou);
    expect(favorites, findsOneWidget);
    expect(recommend, findsOneWidget);
    expect(
      (tester.getTopLeft(favorites).dy - tester.getTopLeft(recommend).dy).abs(),
      lessThan(2),
    );
    expect(
      tester.getTopLeft(recommend).dx,
      greaterThan(tester.getTopRight(favorites).dx),
    );

    // 第二行 3 卡（本地 + 自建曲库 + 最近播放）同排等宽分布
    final local = find.text(s.localMusic);
    final subsonic = find.text(s.nasLibrary);
    final recent = find.text(s.recentPlays);
    expect(local, findsOneWidget);
    expect(subsonic, findsOneWidget);
    expect(recent, findsOneWidget);
    expect(
      tester.getTopLeft(subsonic).dx,
      greaterThan(tester.getTopRight(local).dx),
    );
    expect(
      tester.getTopLeft(recent).dx,
      greaterThan(tester.getTopRight(subsonic).dx),
    );

    // 无自建歌单时不显示空自定义栏，顶栏直接提供新建与导入入口
    expect(find.text(s.customPlaylists), findsNothing);
    expect(find.text(s.create), findsOneWidget);
    expect(find.text(s.importAction), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('横屏歌单页有自建歌单时上方全宽 Bento 下方多列展示自建歌单', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.utc(2026);
    final customPlaylist = Playlist(
      id: 'custom-1',
      name: '夜听歌单',
      createdAt: now,
      updatedAt: now,
    );
    final container = ProviderContainer(
      overrides: [
        playlistRepositoryProvider.overrideWithValue(
          _MemoryPlaylistRepository(
            PlaylistSnapshot(schemaVersion: 1, playlists: [customPlaylist]),
          ),
        ),
      ],
    );
    await container.read(playlistServiceProvider).init();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RootShellLayout(
            usesSideNavigation: true,
            child: Scaffold(body: PlaylistScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final favorites = find.text('收藏列表');
    final custom = find.text('夜听歌单');
    expect(favorites, findsOneWidget);
    expect(custom, findsOneWidget);
    // 自建歌单紧随全宽内置 Bento 区下方展示，不再产生半屏空洞
    expect(
      tester.getTopLeft(custom).dy,
      greaterThan(tester.getBottomLeft(favorites).dy),
    );
    expect(find.text('导入'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('横屏侧栏在充裕高度下填充快捷曲库入口不再留大片空白', (tester) async {
    tester.view.physicalSize = const Size(1280, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tappedRoutes = <String>[];
    final container = ProviderContainer(
      overrides: [
        cloudSessionProvider.overrideWith(
          () => CloudSessionNotifier(autoRefresh: false),
        ),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 260,
              height: 456,
              child: RootSideNav(
                selectedIndex: 0,
                headers: RootHeaderController(),
                onTap: (_) {},
                currentPath: '/',
                onOpenSync: () {},
                onPushLocation: tappedRoutes.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('搜索'), findsOneWidget);
    expect(find.text('收藏列表'), findsOneWidget);
    await tester.tap(find.text('收藏列表'));
    await tester.pump();
    expect(tappedRoutes, ['/playlist/favorites']);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('横屏设置页采用平衡双列并保留搜索入口', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [
        equalizerBridgeProvider.overrideWithValue(
          const UnsupportedEqualizerBridge(),
        ),
        equalizerStorageProvider.overrideWithValue(() async => storage),
        settingsDeviceIdProvider.overrideWith((ref) async => 'device_test'),
        sleepTimerProvider.overrideWith(() => SleepTimerNotifier(() async {})),
        playerSpectrumSupportedProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RootShellLayout(
            usesSideNavigation: true,
            child: Scaffold(body: SettingsScreen()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('搜索'), findsOneWidget);
    // AI 与 曲库与音源 分别落在左右两列
    final ai = find.text('AI');
    final source = find.text('曲库与音源');
    expect(ai, findsOneWidget);
    expect(source, findsOneWidget);
    expect(
      (tester.getTopLeft(ai).dx - tester.getTopLeft(source).dx).abs(),
      greaterThan(250),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('横屏专辑详情启用左右分栏', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          albumTracksProvider.overrideWith(
            (ref, query) async => AlbumTrackList(
              origin: AlbumTracksOrigin.search,
              albumName: 'Midnight Tape',
              artistName: 'Echoes',
              songs: List.generate(
                10,
                (i) => MusicItem(
                  id: 'a-$i',
                  name: 'Album Track $i',
                  singer: 'Echoes',
                  source: 'tx',
                ),
              ),
            ),
          ),
          currentMusicProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AlbumDetailScreen(
            albumName: 'Midnight Tape',
            artistName: 'Echoes',
            albumId: 'al-1',
            platform: 'tx',
            source: 'tx',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LandscapeSplitPane), findsOneWidget);
    final albumCover = find.byIcon(Icons.album_rounded);
    final albumTrack = find.text('Album Track 0');
    expect(
      tester.getTopLeft(albumTrack).dx,
      greaterThan(tester.getTopRight(albumCover).dx),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏下载管理启用左进度摘要右任务流分栏', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadTasksProvider.overrideWithValue([
            for (var i = 0; i < 6; i++)
              DownloadTask(
                id: 'd-$i',
                musicId: 'm-$i',
                name: 'Download Track $i',
                singer: 'Artist',
                createdAt: DateTime.utc(2026),
              ),
          ]),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DownloadScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LandscapeSplitPane), findsOneWidget);
    final progressBar = find.byType(LinearProgressIndicator);
    final downloadTrack = find.text('Download Track 0');
    expect(
      tester.getTopLeft(downloadTrack).dx,
      greaterThan(tester.getTopRight(progressBar).dx),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('横屏听歌统计启用左图表右榜单仪表盘分栏', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = PlayHistoryStore(() async => throw StateError('unused'))
      ..record(
        songId: 'st-1',
        songTitle: '仪表盘测试曲',
        artistName: '测试音乐人',
        albumTitle: '测试专',
        source: 'tx',
        startedAt: DateTime.now(),
        listenedSec: 120,
      );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playHistoryStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: StatsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LandscapeSplitPane), findsOneWidget);
    final hourChart = find.text('一天中的收听分布');
    final topSong = find.text('仪表盘测试曲');
    expect(
      tester.getTopLeft(topSong).dx,
      greaterThan(tester.getTopLeft(hourChart).dx + 200),
    );
    expect(tester.takeException(), isNull);

    // 显式释放 store，在 testWidgets 检查挂起定时器前取消 2 秒防抖保存定时器。
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  test('威朗 Pro 1920×720 8:3 超宽屏几何参数与四列断点正确', () {
    expect(isUltraWideViewport(const Size(1920, 720)), isTrue);
    expect(isUltraWideViewport(const Size(1280, 480)), isTrue);
    expect(isUltraWideViewport(const Size(998, 432)), isTrue);
    expect(isUltraWideViewport(const Size(844, 390)), isFalse);
    expect(isUltraWideViewport(const Size(1280, 800)), isFalse);

    expect(AdaptiveSongList.columnCountFor(1520), 4);
    expect(AdaptiveSongList.columnCountFor(1080), 3);
    expect(AdaptiveSongList.columnCountFor(900), 2);

    // 8:3 超宽屏悬浮迷你播放条不再被收窄到 900pt
    expect(
      miniPlayerSideInset(
        pageWidth: 1580,
        usesSideNavigation: true,
        ultraWide: true,
      ),
      closeTo((1580 - 1360) / 2, 0.01),
    );
  });

  testWidgets('威朗 Pro 1920×720 (1.5x 带车机栏 998×432) 启用三分区座舱全屏播放器', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(998, 432);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final music = MusicItem(
      id: 'verano-1',
      name: 'Verano Cockpit Track',
      singer: 'Buick Drive',
      duration: const Duration(seconds: 225),
      source: 'local',
    );

    await tester.pumpWidget(playerHarness(music: music));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('cockpit-player-body')), findsOneWidget);
    final cover = find.byKey(const ValueKey('full-player-artwork-reveal'));
    final title = find.text('Verano Cockpit Track').first;
    final rightStage = find.byKey(const ValueKey('studio-player-right-stage'));

    expect(cover, findsOneWidget);
    expect(rightStage, findsOneWidget);
    expect(find.byType(LyricView), findsOneWidget);

    // 左大封面 -> 中播控 -> 右歌词三分区严格从左到右排列，且封面尺寸充裕
    final coverRect = tester.getRect(cover);
    final titleRect = tester.getRect(title);
    final stageRect = tester.getRect(rightStage);
    expect(coverRect.width, greaterThanOrEqualTo(220));
    expect(titleRect.left, greaterThan(coverRect.right));
    expect(stageRect.left, greaterThan(titleRect.left));

    // 可一键切换队列且无溢出
    await tester.tap(find.byIcon(Icons.queue_music_rounded).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('studio-stage-queue')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('威朗 Pro 2.0x 高缩放 (749×360 右侧视口) 通过作用域仍启用座舱三分区且零溢出', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(749, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final music = MusicItem(
      id: 'verano-2x',
      name: 'High DPI Cockpit Track',
      singer: 'Artist',
      duration: const Duration(seconds: 200),
      source: 'local',
    );

    await tester.pumpWidget(
      UltraWideCockpitScope(
        isUltraWide: true,
        child: playerHarness(music: music),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('cockpit-player-body')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('studio-player-right-stage')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('威朗 Pro 8:3 首页 3×2 免滚快捷网格与专辑详情首屏可见播放全部', (tester) async {
    tester.view.physicalSize = const Size(998, 432);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. 首页 8:3 看板
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('verano-home'),
        overrides: [playlistsProvider.overrideWithValue(const [])],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UltraWideCockpitScope(
            isUltraWide: true,
            child: RootShellLayout(
              usesSideNavigation: true,
              obscuredBottom: 88,
              child: Scaffold(body: HomeScreen()),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomeHeroCard), findsOneWidget);
    expect(find.text('卡片'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. 专辑详情在 432dp 矮屏下，左侧播放全部按钮首屏直接可见无需滚动
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('verano-album'),
        overrides: [
          albumTracksProvider.overrideWith(
            (ref, query) async => AlbumTrackList(
              origin: AlbumTracksOrigin.search,
              albumName: 'Cruising Night',
              artistName: 'Verano',
              songs: List.generate(
                8,
                (i) => MusicItem(
                  id: 'v-$i',
                  name: 'Drive Track $i',
                  singer: 'Verano',
                  source: 'tx',
                ),
              ),
            ),
          ),
          currentMusicProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AlbumDetailScreen(
            albumName: 'Cruising Night',
            artistName: 'Verano',
            albumId: 'va-1',
            platform: 'tx',
            source: 'tx',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final playAllButtons = find.text('播放全部');
    expect(playAllButtons, findsWidgets);
    // 左侧详情卡片内的「播放全部」按钮底部必须在 432dp 屏幕高度内
    final sidebarPlayAll = playAllButtons.last;
    expect(tester.getBottomLeft(sidebarPlayAll).dy, lessThanOrEqualTo(432));
    expect(tester.takeException(), isNull);
  });

  testWidgets('威朗 Pro 1920×720 原生 1x (右侧 1600×720) 设置页解锁三列平衡排布', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [
        equalizerBridgeProvider.overrideWithValue(
          const UnsupportedEqualizerBridge(),
        ),
        equalizerStorageProvider.overrideWithValue(() async => storage),
        settingsDeviceIdProvider.overrideWith((ref) async => 'device_test'),
        sleepTimerProvider.overrideWith(() => SleepTimerNotifier(() async {})),
        playerSpectrumSupportedProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UltraWideCockpitScope(
            isUltraWide: true,
            child: RootShellLayout(
              usesSideNavigation: true,
              child: Scaffold(body: SettingsScreen()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 前三组（AI、曲库与音源、下载）应落在 3 个不同的水平列中
    final xs = {
      tester.getTopLeft(find.text('AI')).dx.round(),
      tester.getTopLeft(find.text('曲库与音源')).dx.round(),
      tester.getTopLeft(find.text('下载')).dx.round(),
    };
    expect(xs.length, 3);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('威朗 Pro 1.0x 原生 1920×720 (右侧 1600×720) 放大座舱播放器封面与首页竖排快捷卡', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 1. 全屏播放器在 1.0x 大座舱下封面放大至 >= 400dp
    final music = MusicItem(
      id: 'verano-1x',
      name: 'Verano 1.0x HD Track',
      singer: 'Buick Studio',
      duration: const Duration(seconds: 240),
      source: 'local',
    );
    await tester.pumpWidget(
      UltraWideCockpitScope(
        isUltraWide: true,
        child: playerHarness(music: music),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final cover = find.byKey(const ValueKey('full-player-artwork-reveal'));
    final actualCoverRect = tester.getRect(cover);
    expect(actualCoverRect.width, greaterThanOrEqualTo(400));
    // 校验飞行封面 morph 终点与真实封面几何严格对齐（误差 <= 1.0px，消除最后一帧跳动）
    final expectedRect = fullArtworkRectForTesting(
      tester.element(cover),
      screenW: 1600,
      screenH: 720,
    );
    expect((actualCoverRect.left - expectedRect.left).abs(), lessThanOrEqualTo(1.0));
    expect((actualCoverRect.top - expectedRect.top).abs(), lessThanOrEqualTo(1.0));
    expect((actualCoverRect.width - expectedRect.width).abs(), lessThanOrEqualTo(1.0));
    // 1.0x 座舱播放器主播放键放大至 72dp 保障车机触控安全
    final playBtn = tester.getSize(find.byType(PlayPulseButton));
    expect(playBtn.width, greaterThanOrEqualTo(72));
    expect(tester.takeException(), isNull);

    // 2. 首页在 1.0x (1600×720) 下快捷卡自然撑高至 >= 150dp 与主卡齐平
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('verano-1x-home'),
        overrides: [playlistsProvider.overrideWithValue(const [])],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UltraWideCockpitScope(
            isUltraWide: true,
            child: RootShellLayout(
              usesSideNavigation: true,
              obscuredBottom: 94,
              child: Scaffold(body: HomeScreen()),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final heroRect = tester.getRect(find.byType(HomeHeroCard));
    final firstQuick = tester.getRect(find.byKey(const ValueKey('quick-ai')));
    final lastQuick = tester.getRect(find.byKey(const ValueKey('quick-theme')));
    expect(firstQuick.height, greaterThanOrEqualTo(150));
    expect(heroRect.height, greaterThanOrEqualTo(540));
    expect(heroRect.top, closeTo(34.0, 1.0));
    expect((heroRect.bottom - lastQuick.bottom).abs(), lessThanOrEqualTo(24));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('设置页「横屏缩放」仅在横屏下可见，并支持切换 1.0× / 1.5× / 2.0×', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [
        equalizerBridgeProvider.overrideWithValue(
          const UnsupportedEqualizerBridge(),
        ),
        equalizerStorageProvider.overrideWithValue(() async => storage),
        settingsDeviceIdProvider.overrideWith((ref) async => 'dev-scale'),
        sleepTimerProvider.overrideWith(() => SleepTimerNotifier(() async {})),
        playerSpectrumSupportedProvider.overrideWithValue(false),
      ],
    );

    // 1. 竖屏下不显示「横屏缩放」
    tester.view.physicalSize = const Size(390, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SettingsScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('横屏缩放'), findsNothing);

    // 2. 进入横屏后显示「横屏缩放」，默认「自动」，点开可选择 自动 / 1.0× / 1.5× / 2.0×
    tester.view.physicalSize = const Size(1600, 1400);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UltraWideCockpitScope(
            isUltraWide: true,
            child: RootShellLayout(
              usesSideNavigation: true,
              child: Scaffold(body: SettingsScreen()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scaleRow = find.text('横屏缩放');
    expect(scaleRow, findsOneWidget);
    expect(find.text('自动'), findsOneWidget);

    await tester.tap(scaleRow);
    await tester.pumpAndSettle();
    expect(find.text('1.0×'), findsOneWidget);
    expect(find.text('1.5×'), findsOneWidget);
    expect(find.text('2.0×'), findsOneWidget);

    await tester.tap(find.text('1.5×'));
    await tester.pumpAndSettle();
    expect(container.read(landscapeScaleProvider), LandscapeUiScale.x15);
    expect(tester.takeException(), isNull);

    // 3. 小屏手机横屏（852×393）打开选择器时 1.5× / 2.0× 诚实置灰不可点，绝不误选
    tester.view.physicalSize = const Size(852, 393);
    tester.view.devicePixelRatio = 1.0;
    await container.read(landscapeScaleProvider.notifier).setScale(
      LandscapeUiScale.auto,
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AppFrameRawViewportScope(
            rawLogicalSize: Size(852, 393),
            rawDevicePixelRatio: 3.0,
            child: RootShellLayout(
              usesSideNavigation: true,
              child: Scaffold(body: SettingsScreen()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('横屏缩放'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('横屏缩放'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.5×'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(container.read(landscapeScaleProvider), LandscapeUiScale.auto);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('1.0x 无顶栏时左侧栏距顶 34dp 且呈 2×3 宫格，右侧子页标题栏保持 60dp 不虚胖', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    double? rightTopPadding;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cloudSessionProvider.overrideWith(
            () => CloudSessionNotifier(autoRefresh: false),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) =>
              IndependentSideRail(child: child ?? const SizedBox.shrink()),
          home: Builder(
            builder: (context) {
              rightTopPadding = MediaQuery.paddingOf(context).top;
              return const Scaffold(
                appBar: KoyzePageAppBar(title: '详情'),
                body: SizedBox.expand(),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 右侧子页不注入伪造 padding.top，KoyzePageAppBar 保持清爽 60dp 而非 94dp 玻璃块
    expect(rightTopPadding, 0.0);
    expect(tester.getSize(find.byType(KoyzePageAppBar)).height, koyzeToolbarHeight);
    expect(find.text('HI-RES'), findsOneWidget);
    final firstTile = tester.getTopLeft(find.text('搜索'));
    final secondTile = tester.getTopLeft(find.text('收藏列表'));
    expect((firstTile.dy - secondTile.dy).abs(), lessThanOrEqualTo(1.0));
    expect(secondTile.dx, greaterThan(firstTile.dx + 40));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('侧栏 2×3 宫格在 560–666dp 各临界高度下绝不溢出', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    for (final h in <double>[560, 590, 600, 610, 620, 635, 650, 666]) {
      tester.view.physicalSize = Size(1200, h);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cloudSessionProvider.overrideWith(
              () => CloudSessionNotifier(autoRefresh: false),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 268,
                height: h,
                child: RootSideNav(
                  selectedIndex: 0,
                  headers: RootHeaderController(),
                  onTap: (_) {},
                  currentPath: '/',
                  onOpenSync: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'height=$h overflowed');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
