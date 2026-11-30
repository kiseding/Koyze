import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:koyze/core/card_expand.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/theme/app_tokens.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/gradient_bar_backgrounds.dart';
import 'package:koyze/core/widgets/liquid_glass_filter.dart';
import 'package:koyze/features/download/domain/download_task.dart';
import 'package:koyze/features/download/presentation/download_provider.dart';
import 'package:koyze/features/local_music/domain/local_file_system.dart';
import 'package:koyze/features/local_music/domain/local_music_library.dart';
import 'package:koyze/features/local_music/domain/local_music_scanner.dart';
import 'package:koyze/features/local_music/presentation/local_file_manager_provider.dart';
import 'package:koyze/features/local_music/presentation/local_music_provider.dart';
import 'package:koyze/features/local_music/presentation/local_music_screen.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/playlist/data/playlist_repository.dart';
import 'package:koyze/features/playlist/domain/playlist_service.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _BlockingScanner extends LocalMusicScanner {
  final Completer<void> scanStarted = Completer<void>();
  final Completer<void> finishScan = Completer<void>();

  @override
  Future<List<LocalTrack>> scanDirectory(
    String directoryPath, {
    Future<bool> Function(String path)? shouldSkip,
    void Function(String path)? onDiscoveredPath,
    void Function(int scanned, int total)? onProgress,
  }) async {
    if (!scanStarted.isCompleted) scanStarted.complete();
    await finishScan.future;
    return const [];
  }
}

class _EmptyPlaylistRepository implements PlaylistRepository {
  @override
  Future<PlaylistSnapshot> load() async =>
      PlaylistSnapshot(schemaVersion: 1, playlists: const []);

  @override
  Future<void> save(PlaylistSnapshot snapshot) async {}
}

/// 让歌单同步卡住，用来验证目录行不会因为等落库而留在界面上。
class _BlockingPlaylistService extends PlaylistService {
  _BlockingPlaylistService() : super(repository: _EmptyPlaylistRepository());

  final Completer<void> release = Completer<void>();

  @override
  Future<bool> replaceLocalSongs(List<MusicItem> songs) async {
    await release.future;
    return true;
  }
}

class _RouteRecorder extends NavigatorObserver {
  final List<Route<dynamic>> pushed = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
    super.didPush(route, previousRoute);
  }
}

void main() {
  const downloads = '/data/downloads';
  const musicDir = '/storage/Music';

  const frameKey = ValueKey('local-music-frame');

  Future<void> pumpScreen(
    WidgetTester tester, {
    double height = 844,
    double topInset = 0,
    List<String> extraDirectories = const [],
  }) async {
    tester.view.physicalSize = Size(390, height);
    tester.view.padding = FakeViewPadding(top: topInset);
    tester.view.viewPadding = FakeViewPadding(top: topInset);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'local_music_download_dir_v1': downloads,
      'local_music_dirs_v1': <String>[downloads, musicDir, ...extraDirectories],
    });
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final library = LocalMusicLibrary(storage: storage);
    await library.init();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localMusicLibraryProvider.overrideWith((ref) async => library),
        ],
        child: MaterialApp(
          builder: (_, child) => RepaintBoundary(key: frameKey, child: child),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LocalMusicScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('重扫入口位于独立卡片行而非 AppBar，并保留忙碌禁用状态', (tester) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'local_music_download_dir_v1': downloads,
      'local_music_dirs_v1': <String>[downloads, musicDir],
    });
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final scanner = _BlockingScanner();
    final library = LocalMusicLibrary(storage: storage, scanner: scanner);
    await library.init();
    final container = ProviderContainer(
      overrides: [
        localMusicLibraryProvider.overrideWith((ref) async => library),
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
          home: LocalMusicScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rescanLabel = find.text('刷新并刮削');
    expect(rescanLabel, findsOneWidget);
    expect(
      find.ancestor(of: rescanLabel, matching: find.byType(AppBar)),
      findsNothing,
    );
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    for (final description in ['更新本地音乐曲库', '已配置 2 个目录']) {
      final text = tester.widget<Text>(find.text(description));
      expect(text.maxLines, 1);
      expect(text.overflow, TextOverflow.ellipsis);
    }
    expect(tester.takeException(), isNull);

    await tester.tap(rescanLabel);
    await tester.runAsync(() => scanner.scanStarted.future);
    await tester.pump();
    await tester.pump();

    final rescanCard = find.ancestor(
      of: rescanLabel,
      matching: find.byType(GlassSurface),
    );
    final inkWell = find.descendant(
      of: rescanCard,
      matching: find.byType(InkWell),
    );
    expect(tester.widget<InkWell>(inkWell).onTap, isNull);
    expect(
      find.descendant(of: rescanCard, matching: find.text('正在重新扫描本地音乐来源…')),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);

    scanner.finishScan.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('列表滚过标题栏状态区与工具栏，材质与 Tab 栏一致', (tester) async {
    const statusInset = 59.0;
    GlassEffectConfig.setSurfaceOpacity(0);
    GlassEffectConfig.setSurfaceBlur(0);
    GlassEffectConfig.setLiquidGlass(false);
    addTearDown(() {
      GlassEffectConfig.setSurfaceOpacity(
        GlassEffectConfig.defaultSurfaceOpacity,
      );
      GlassEffectConfig.setSurfaceBlur(GlassEffectConfig.defaultSurfaceBlur);
      GlassEffectConfig.setLiquidGlass(GlassEffectConfig.defaultLiquidGlass);
    });
    await pumpScreen(
      tester,
      height: 500,
      topInset: statusInset,
      extraDirectories: List.generate(12, (i) => '/music/folder-$i'),
    );

    final list = find.byType(ListView);
    final barBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    final firstCard = find.byType(GlassSurface).first;
    expect(barBottom, statusInset + koyzeToolbarHeight);
    expect(tester.getTopLeft(list).dy, 0);
    expect(tester.getTopLeft(firstCard).dy, barBottom + 8);

    final frame = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(frameKey),
    );
    Future<List<int>> pixels(ui.Rect rect) async {
      return (await tester.runAsync(() async {
        final image = await frame.toImage();
        try {
          final data = (await image.toByteData())!;
          return [
            for (var y = rect.top.toInt(); y < rect.bottom; y++)
              for (var x = rect.left.toInt(); x < rect.right; x++)
                data.getUint32((y * image.width + x) * 4),
          ];
        } finally {
          image.dispose();
        }
      }))!;
    }

    // The first card icon crosses this part of the status bar and toolbar.
    // Both regions sample the same moving content through one full-height glass.
    const status = ui.Rect.fromLTWH(33, 12, 46, 43);
    const toolbar = ui.Rect.fromLTWH(33, 80, 46, 36);
    final statusBefore = await pixels(status);
    final toolbarBefore = await pixels(toolbar);
    final scrollable = find.descendant(
      of: list,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(75);
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(firstCard).dy, lessThan(statusInset));
    final statusAfter = await pixels(status);
    final toolbarAfter = await pixels(toolbar);
    int changed = 0;
    for (var i = 0; i < toolbarAfter.length; i++) {
      if (toolbarAfter[i] != toolbarBefore[i]) changed++;
    }
    expect(changed, greaterThan(100));
    int statusChanged = 0;
    for (var i = 0; i < statusAfter.length; i++) {
      if (statusAfter[i] != statusBefore[i]) statusChanged++;
    }
    expect(statusChanged, greaterThan(20), reason: '状态栏必须与 Tab 栏一样采样滚过的内容');

    GlassEffectConfig.setSurfaceBlur(0.5);
    await tester.pumpAndSettle();
    expect(await pixels(toolbar), isNot(toolbarAfter));
    expect(await pixels(status), isNot(statusAfter));

    final mediumBlurStatus = await pixels(status);
    GlassEffectConfig.setSurfaceBlur(0);
    GlassEffectConfig.setSurfaceOpacity(1);
    await tester.pumpAndSettle();
    expect(await pixels(toolbar), isNot(toolbarAfter));
    expect(await pixels(status), isNot(mediumBlurStatus));

    if (ui.ImageFilter.isShaderFilterSupported) {
      await tester.runAsync(LiquidGlassShader.init);
      GlassEffectConfig.setSurfaceOpacity(0);
      GlassEffectConfig.setLiquidGlass(true);
      await tester.pumpAndSettle();
      final liquidBar = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(LiquidGlassBackdrop),
      );
      expect(liquidBar, findsOneWidget);
      final liquid = tester.widget<LiquidGlassBackdrop>(liquidBar);
      expect(liquid.frost, 0);
      expect(liquid.bottomEdgeOnly, isTrue);
      expect(await pixels(toolbar), isNot(toolbarAfter));
      expect(await pixels(status), isNot(mediumBlurStatus));
    }
  });

  testWidgets('目录长在「本地音乐库」卡片里，且同一路径不重复出现', (tester) async {
    await pumpScreen(tester);

    // 下载目录已经在 _directories 里，来源行不能再渲染一遍。
    expect(find.text(downloads), findsOneWidget);
    expect(find.text(musicDir), findsOneWidget);

    final libraryCard = find
        .ancestor(of: find.text(downloads), matching: find.byType(GlassSurface))
        .first;

    // 同一条祖先链里既有「本地音乐库」标题，说明目录确实在卡片内部，
    // 而不是卡片外一行平级的设置项。
    expect(
      find.descendant(of: libraryCard, matching: find.text('On this device')),
      findsOneWidget,
      reason: '目录必须收在库卡片里，否则用户会读成两个互不相干的设置',
    );

    // 手动添加的目录可以移除；下载目录由下载功能托管，不给移除按钮。
    expect(
      find.descendant(of: libraryCard, matching: find.byIcon(Icons.close)),
      findsOneWidget,
    );
  });

  testWidgets('下载目录那一行可点，直接进下载目录页面', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // 转场原点也是全局记录，测试之间必须清掉。
    debugResetCardExpandOrigins();
    addTearDown(debugResetCardExpandOrigins);

    SharedPreferences.setMockInitialValues({
      'local_music_download_dir_v1': downloads,
      'local_music_dirs_v1': <String>[downloads, musicDir],
    });
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final library = LocalMusicLibrary(storage: storage);
    await library.init();

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const LocalMusicScreen(),
        ),
        GoRoute(
          path: '/download-folder',
          pageBuilder: (context, state) => expandablePage(
            state.pageKey,
            const Scaffold(body: Text('download-folder')),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localMusicLibraryProvider.overrideWith((ref) async => library),
        ],
        child: MaterialApp.router(
          // 下载目录这一行的标题带着「· 自动收录」，按英文断言更明确。
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Downloads · added automatically'));
    await tester.pumpAndSettle();

    expect(find.text('download-folder'), findsOneWidget);
  });

  testWidgets('文件管理入口沿用设置页的卡片展开转场', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // 这个页面自己的展开原点也是全局记录，测试之间必须清掉。
    debugResetCardExpandOrigins();
    addTearDown(debugResetCardExpandOrigins);

    SharedPreferences.setMockInitialValues({
      'local_music_download_dir_v1': downloads,
      'local_music_dirs_v1': <String>[downloads, musicDir],
    });
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final library = LocalMusicLibrary(storage: storage);
    await library.init();

    final recorder = _RouteRecorder();
    final router = GoRouter(
      observers: [recorder],
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const LocalMusicScreen(),
        ),
        GoRoute(
          path: '/local-file-manager',
          pageBuilder: (context, state) => expandablePage(
            state.pageKey,
            const Scaffold(body: Text('file-manager')),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localMusicLibraryProvider.overrideWith((ref) async => library),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('File manager').last);
    await tester.pumpAndSettle();

    expect(find.text('file-manager'), findsOneWidget);
    // expandablePage 只有拿到源矩形才把路由设成透明（卡片矩形 morph）；
    // 拿不到就退化成不透明页 + 上滑淡入，也就是"和设置页手感不一样"。
    expect(
      (recorder.pushed.last as ModalRoute<dynamic>).opaque,
      isFalse,
      reason: '入口必须先 captureCardExpandOrigin，否则转场退回上滑淡入',
    );
  });

  testWidgets('「导出已下载的歌」在本地音乐设置页，数量只算下完的', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'local_music_download_dir_v1': downloads,
      'local_music_dirs_v1': <String>[downloads, musicDir],
    });
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final library = LocalMusicLibrary(storage: storage);
    await library.init();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localMusicLibraryProvider.overrideWith((ref) async => library),
          // 桌面端没有「导出」这一步（下载直接落公共目录）。要验证这张卡，
          // 得先站到一个本来会显示它的平台上。
          localFileSystemProvider.overrideWithValue(
            AndroidFileSystem(channel: const MethodChannel('test')),
          ),
          // 真身要构造 DownloadService（连 Connectivity 插件），测试里直接
          // 给一份固定任务列表。
          downloadTasksProvider.overrideWithValue([
            DownloadTask(
              id: 'done',
              musicId: 'm1',
              name: 'Downloaded',
              singer: 'Someone',
              savePath: '/x/downloaded.flac',
              status: DownloadStatus.completed,
              createdAt: DateTime(2026, 11, 18),
            ),
            // 没下完的不算：它还没有文件可导。
            DownloadTask(
              id: 'pending',
              musicId: 'm2',
              name: 'Still going',
              singer: 'Someone',
              status: DownloadStatus.downloading,
              createdAt: DateTime(2026, 11, 18),
            ),
          ]),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LocalMusicScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Export downloaded songs'), findsOneWidget);
    expect(find.text('1 ready to export'), findsOneWidget);
  });

  testWidgets('移除目录时该行立刻消失，不等歌单同步完成', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({
      'local_music_download_dir_v1': downloads,
      'local_music_dirs_v1': <String>[downloads, musicDir],
    });
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final library = LocalMusicLibrary(storage: storage);
    await library.init();
    final playlistService = _BlockingPlaylistService();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localMusicLibraryProvider.overrideWith((ref) async => library),
          playlistServiceProvider.overrideWithValue(playlistService),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LocalMusicScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(musicDir), findsOneWidget);
    final libraryCard = find
        .ancestor(of: find.text(musicDir), matching: find.byType(GlassSurface))
        .first;
    await tester.tap(
      find.descendant(of: libraryCard, matching: find.byIcon(Icons.close)),
    );
    // 歌单同步还卡在 Completer 上，这里只推进一帧。
    await tester.pump();

    expect(
      find.text(musicDir),
      findsNothing,
      reason: '点了移除就该立刻从列表撤下，不能等整条落库链路跑完',
    );
    expect(find.text(downloads), findsOneWidget);
    expect(library.directories, isNot(contains(musicDir)));

    playlistService.release.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
