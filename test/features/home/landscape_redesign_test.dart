import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:koyze/core/audio/equalizer_bridge.dart';
import 'package:koyze/core/player_route_progress.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/widgets/frosted_tab_header.dart';
import 'package:koyze/core/widgets/landscape_split_pane.dart';
import 'package:koyze/core/widgets/root_shell_layout.dart';
import 'package:koyze/features/download/domain/download_task.dart';
import 'package:koyze/features/download/presentation/download_provider.dart';
import 'package:koyze/features/download/presentation/download_screen.dart';
import 'package:koyze/features/equalizer/presentation/equalizer_provider.dart';
import 'package:koyze/features/home/presentation/home_hero_card.dart';
import 'package:koyze/features/home/presentation/home_screen.dart';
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
import 'package:koyze/features/settings/presentation/settings_screen.dart';
import 'package:koyze/features/stats/data/play_history_store.dart';
import 'package:koyze/features/stats/presentation/play_history_provider.dart';
import 'package:koyze/features/stats/presentation/stats_screen.dart';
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

  testWidgets('横屏歌单页启用左内置右自建双区分栏并保留导入按钮', (tester) async {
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
    addTearDown(container.dispose);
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
    // 自建歌单在右侧分栏，位于内置歌单卡片右侧
    expect(
      tester.getTopLeft(custom).dx,
      greaterThan(tester.getTopRight(favorites).dx),
    );
    expect(find.text('导入'), findsOneWidget);
    expect(tester.takeException(), isNull);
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
    // AI 与 音源 分别落在左右两列
    final ai = find.text('AI');
    final source = find.text('音源');
    expect(ai, findsOneWidget);
    expect(source, findsOneWidget);
    expect(
      (tester.getTopLeft(ai).dx - tester.getTopLeft(source).dx).abs(),
      greaterThan(250),
    );
    expect(tester.takeException(), isNull);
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
    addTearDown(store.dispose);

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
  });
}
