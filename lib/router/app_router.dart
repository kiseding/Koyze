import 'package:flutter/material.dart';
import 'dart:async';

import 'package:go_router/go_router.dart';
import '../core/logging/app_log.dart';
import '../core/card_expand.dart';
import '../core/player_route_progress.dart';
import '../core/motion/motion_tokens.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/home/presentation/main_scaffold.dart';
import '../features/player/presentation/player_screen.dart';
import '../features/search/presentation/search_screen.dart';
import '../features/search/presentation/artist_detail_screen.dart';
import '../features/search/presentation/album_detail_screen.dart';
import '../features/search/presentation/song_list_detail_screen.dart';
import '../features/player/domain/music_item.dart';
import '../features/playlist/presentation/playlist_screen.dart';
import '../features/playlist/presentation/playlist_detail_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/settings/presentation/platform_api_edit_screen.dart';
import '../features/settings/presentation/platform_api_screen.dart';
import '../features/settings/presentation/terms_screen.dart';
import '../features/download/presentation/download_screen.dart';
import '../features/download/presentation/download_folder_screen.dart';
import '../features/custom_source/presentation/custom_source_screen.dart';
import '../features/ai/presentation/ai_assistant_screen.dart';
import '../features/ai/presentation/ai_schedules_screen.dart';
import '../features/ai/presentation/ai_settings_screen.dart';
import '../features/equalizer/presentation/equalizer_screen.dart';
import '../features/leaderboard/presentation/leaderboard_screen.dart';
import '../features/leaderboard/presentation/leaderboard_settings_screen.dart';
import '../features/sync/presentation/sync_screen.dart';
import '../features/playlist/presentation/smart_playlists_screen.dart';
import '../features/stats/presentation/stats_screen.dart';
import '../features/playlist/presentation/duplicate_screen.dart';
import '../features/recommend/presentation/recommendation_screen.dart';
import '../features/local_music/presentation/local_music_screen.dart';
import '../features/local_music/presentation/local_file_manager_screen.dart';
import '../features/nas/domain/nas_kind.dart';
import '../features/nas/domain/self_hosted_kind.dart';
import '../features/nas/presentation/nas_library_screen.dart';
import '../features/nas/presentation/nas_playlist_detail_screen.dart';
import '../features/nas/presentation/nas_settings_screen.dart';
import '../features/nas/domain/nas_library_groups.dart';
import '../features/nas/presentation/nas_collection_screen.dart';
import '../features/subsonic/presentation/subsonic_library_screen.dart';
import '../features/subsonic/presentation/subsonic_playlist_detail_screen.dart';
import '../features/subsonic/presentation/subsonic_settings_screen.dart';
import '../features/lyric/presentation/lyric_display_screen.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<SwipeBranchContainerState> _swipeBranchKey =
    GlobalKey<SwipeBranchContainerState>();

bool _playerRoutePushInFlight = false;
Timer? _playerRoutePushTimeout;

/// 左缘右滑收拢成型后锁定播放器路由反向动画：pop 后进度保持、
/// 迷你栏无缝接管，避免先弹回全屏再播放关闭动效。
void _lockPlayerRouteDismiss() {
  playerRouteDismissLocked = true;
}

bool _isCurrentRoute(String path) => routerMatchIs(path);

/// `push` puts the player on the root navigator as an imperative match.
/// [GoRouterState.uri] ignores those matches, so the shell path stays `/`.
bool routerHasFullscreenPlayer() => routerMatchIs('/player');

bool routerMatchIs(String path) {
  final configuration = appRouter.routerDelegate.currentConfiguration;
  if (configuration.uri.path == path) return true;
  return _matchesLocation(configuration.matches, path);
}

bool _matchesLocation(List<RouteMatchBase> matches, String path) {
  for (final match in matches) {
    final location = match.matchedLocation;
    if (location == path || location.startsWith('$path/')) return true;
    if (match is ImperativeRouteMatch &&
        _matchesLocation(match.matches.matches, path)) {
      return true;
    }
    if (match is ShellRouteMatch && _matchesLocation(match.matches, path)) {
      return true;
    }
  }
  return false;
}

const _rootBranchLocations = ['/', '/leaderboard', '/playlist', '/settings'];

/// Switch tabs from the side rail. A page covering the right pane is closed
/// first, so the rail never has to draw that page itself.
void selectRootBranch(int index) {
  final location = _rootBranchLocations[index];
  final path = appRouter.routerDelegate.currentConfiguration.uri.path;
  if (!_rootBranchLocations.contains(path)) {
    appRouter.go(location);
    return;
  }
  final state = _swipeBranchKey.currentState;
  if (state != null) {
    state.select(index);
  } else {
    appRouter.go(location);
  }
}

Future<void> pushPlayerRoute(
  BuildContext context, {
  required bool hasSong,
  bool openLyrics = false,
}) async {
  if (!hasSong || _isCurrentRoute('/player') || _playerRoutePushInFlight) {
    return;
  }
  _playerRoutePushInFlight = true;
  _playerRoutePushTimeout?.cancel();
  _playerRoutePushTimeout = Timer(const Duration(seconds: 2), () {
    _playerRoutePushInFlight = false;
  });
  try {
    await context.push(openLyrics ? '/player?lyrics=1' : '/player');
  } finally {
    _playerRoutePushTimeout?.cancel();
    _playerRoutePushTimeout = null;
    _playerRoutePushInFlight = false;
  }
}

/// 处理小组件 / 深链打开播放器的请求。
/// 支持 `koyze://nowplaying` 等意图，统一路由到全屏播放器。
void routeWidgetLaunch(Uri? uri) {
  if (uri == null) return;
  final host = uri.host.toLowerCase();
  if (host == 'nowplaying' &&
      !_isCurrentRoute('/player') &&
      !_playerRoutePushInFlight) {
    _playerRoutePushInFlight = true;
    _playerRoutePushTimeout?.cancel();
    _playerRoutePushTimeout = Timer(const Duration(seconds: 2), () {
      _playerRoutePushInFlight = false;
    });
    appRouter.push('/player').whenComplete(() {
      _playerRoutePushTimeout?.cancel();
      _playerRoutePushTimeout = null;
      _playerRoutePushInFlight = false;
    });
  }
}

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/',
  observers: [appLogNavigationObserver],
  routes: [
    StatefulShellRoute(
      builder: (context, state, navigationShell) {
        return MainScaffold(
          navigationShell: navigationShell,
          onBranchTap: (index) {
            // 点击也走 [selectRootBranch]：页面沿最短方向滑到目标页（一次
            // 一屏的位移，方向由前后关系决定），tab 条与手势滑动共用同一
            // 套进度。直接 goBranch 是硬切，页面上没有连续的位移可看。
            AppLog.instance.record('navigation', 'select branch=$index');
            selectRootBranch(index);
          },
        );
      },
      navigatorContainerBuilder: (context, navigationShell, children) {
        return SwipeBranchContainer(
          key: _swipeBranchKey,
          currentIndex: navigationShell.currentIndex,
          onSelect: (index) {
            AppLog.instance.record('navigation', 'select branch=$index');
            navigationShell.goBranch(index);
          },
          children: children,
        );
      },
      branches: [
        // 四个分支全部 preload。
        //
        // go_router 默认只在「第一次切过去」时才建这条分支的 Navigator，
        // 在此之前 navigatorContainerBuilder 拿到的 children 里那一项是
        // SizedBox.shrink()。横滑是两页同时在屏上的：一边滑走、一边滑入，
        // 而滑入的那页此刻还是个空盒子——手指拖到哪都只看得到一片白，
        // 等松手 goBranch 之后页面才被创建、才去请求数据，于是"滑过去了
        // 还是没加载好"。
        //
        // preload 让四条分支在壳层第一次 build 时就全部建好：页面、列表、
        // 图片请求都在启动阶段（还有启动画面挡着）跑完。之后无论往哪边滑，
        // 邻页从第一像素起就是完整内容，落地即成品。
        StatefulShellBranch(
          preload: true,
          routes: [
            GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
          ],
        ),
        StatefulShellBranch(
          preload: true,
          routes: [
            GoRoute(
              path: '/leaderboard',
              builder: (context, state) => const LeaderboardScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          preload: true,
          routes: [
            GoRoute(
              path: '/playlist',
              builder: (context, state) => const PlaylistScreen(),
              routes: [
                GoRoute(
                  name: 'playlistDetail',
                  path: 'detail/:playlistId',
                  parentNavigatorKey: rootNavigatorKey,
                  pageBuilder: (context, state) => expandablePage(
                    state.pageKey,
                    PlaylistDetailScreen(
                      playlistId: state.pathParameters['playlistId']!,
                      focusSongId: state.uri.queryParameters['focusSongId'],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          preload: true,
          routes: [
            GoRoute(
              path: '/settings',
              builder: (context, state) => SettingsScreen(
                initialAction: state.uri.queryParameters['action'],
              ),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/search',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        SearchScreen(
          fromHomeSearchBar: state.uri.queryParameters['entry'] == 'home',
        ),
      ),
    ),
    GoRoute(
      path: '/artist',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        ArtistDetailScreen(
          artistName: state.uri.queryParameters['name'] ?? '',
          platform: state.uri.queryParameters['platform'] ?? '',
          source: state.uri.queryParameters['source'] ?? '',
        ),
        // 歌手页不做卡片 morph：从搜索结果卡片放大过来时，中间的
        // 头像/标题/歌曲列表会被整体拉伸，而且这一页既可能从搜索进、
        // 也可能从播放器进，只有前者有锚点，两种来源的动效不一致。
        // 统一走普通横向滑入。
        expandFromCard: false,
      ),
    ),
    GoRoute(
      path: '/album',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        AlbumDetailScreen(
          albumName: state.uri.queryParameters['album'] ?? '',
          artistName: state.uri.queryParameters['artist'] ?? '',
          albumId: state.uri.queryParameters['albumId'] ?? '',
          platform: state.uri.queryParameters['platform'] ?? '',
          source: state.uri.queryParameters['source'] ?? '',
          year: int.tryParse(state.uri.queryParameters['year'] ?? ''),
        ),
      ),
    ),
    GoRoute(
      path: '/songlist',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        SongListDetailScreen(
          songList: MusicItem(
            id: state.uri.queryParameters['id'] ?? '',
            name: state.uri.queryParameters['name'] ?? '',
            singer: state.uri.queryParameters['singer'] ?? '',
            source: state.uri.queryParameters['source'] ?? '',
            platform: state.uri.queryParameters['platform'] ?? '',
            isPlayable: false,
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/quick/leaderboard',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        const LeaderboardScreen(standalone: true),
      ),
    ),
    GoRoute(
      path: '/quick/playlist',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const PlaylistScreen(standalone: true)),
    ),
    GoRoute(
      path: '/quick/settings',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        SettingsScreen(
          initialAction: state.uri.queryParameters['action'],
          standalone: true,
        ),
      ),
    ),
    GoRoute(
      path: '/player',
      parentNavigatorKey: rootNavigatorKey,
      // 透明但不使用系统 route snapshot，避免打开/关闭时快照层闪成半透明浅色幕。
      pageBuilder: (context, state) => _PlayerTransitionPage(
        key: state.pageKey,
        child: EdgeSwipeDismiss(
          // 左缘右滑直接驱动播放器 morph 进度，全屏界面整体跟手收拢；
          // 播放器进度语义为 1=全屏，与拖动手势相反需取反。
          progress: playerRouteProgress,
          invertProgress: true,
          onDismissCommit: _lockPlayerRouteDismiss,
          child: PlayerScreen(
            openLyrics: state.uri.queryParameters['lyrics'] == '1',
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/local-music',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const LocalMusicScreen()),
    ),
    GoRoute(
      path: '/local-file-manager',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const LocalFileManagerScreen()),
    ),
    GoRoute(
      path: '/download',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const DownloadScreen()),
    ),
    GoRoute(
      // 由「本地音乐目录」页面里那一行下载目录进入：它列的是"这个库由哪些
      // 目录组成"，下载目录本来就是不可手动移除的那一条。
      path: '/download-folder',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const DownloadFolderScreen()),
    ),
    GoRoute(
      path: '/custom-source',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const CustomSourceScreen()),
    ),
    GoRoute(
      // 只读接口一览：内置平台的地址、参数与响应字段。
      path: '/platform-apis',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const PlatformApiScreen()),
    ),
    GoRoute(
      // 内置平台（酷狗）的接口编辑页。
      path: '/platform-apis/edit',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        PlatformApiEditScreen(
          platformId: state.uri.queryParameters['id'] ?? 'kg',
        ),
      ),
    ),
    GoRoute(
      path: '/ai-assistant',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        const AiAssistantScreen(),
        fullWidthSwipe: true,
      ),
    ),
    GoRoute(
      path: '/ai-schedules',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        const AiSchedulesScreen(),
        fullWidthSwipe: true,
      ),
    ),
    GoRoute(
      path: '/ai-settings',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        const AiSettingsScreen(),
        fullWidthSwipe: true,
      ),
    ),
    GoRoute(
      path: '/equalizer',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const EqualizerScreen()),
    ),
    GoRoute(
      path: '/subsonic-settings',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        SubsonicSettingsScreen(
          initialKind: state.extra is SelfHostedKind
              ? state.extra as SelfHostedKind
              : null,
        ),
        fullWidthSwipe: true,
      ),
    ),
    GoRoute(
      path: '/subsonic',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const SubsonicLibraryScreen()),
    ),
    GoRoute(
      path: '/subsonic/collection',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) {
        final collection = state.extra;
        return expandablePage(
          state.pageKey,
          NasCollectionScreen(
            collection: collection is NasCollection
                ? collection
                : const NasCollection(
                    key: '',
                    title: '',
                    subtitle: '',
                    songs: [],
                  ),
          ),
        );
      },
    ),
    GoRoute(
      path: '/subsonic/playlist/:id',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        SubsonicPlaylistDetailScreen(
          playlistId: Uri.decodeComponent(state.pathParameters['id'] ?? ''),
          playlistName: state.extra is String ? state.extra as String : null,
        ),
      ),
    ),
    ...[
      for (final kind in NasKind.values) ...[
        GoRoute(
          path: kind.settingsRoute,
          parentNavigatorKey: rootNavigatorKey,
          pageBuilder: (context, state) => expandablePage(
            state.pageKey,
            NasSettingsScreen(kind: kind),
            fullWidthSwipe: true,
          ),
        ),
        GoRoute(
          path: kind.routePrefix,
          parentNavigatorKey: rootNavigatorKey,
          pageBuilder: (context, state) =>
              expandablePage(state.pageKey, NasLibraryScreen(kind: kind)),
        ),
        GoRoute(
          path: '${kind.routePrefix}/playlist/:id',
          parentNavigatorKey: rootNavigatorKey,
          pageBuilder: (context, state) => expandablePage(
            state.pageKey,
            NasPlaylistDetailScreen(
              kind: kind,
              playlistId: Uri.decodeComponent(state.pathParameters['id'] ?? ''),
              playlistName: state.extra is String
                  ? state.extra as String
                  : null,
            ),
          ),
        ),
      ],
    ],
    GoRoute(
      path: '/leaderboard-settings',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        const LeaderboardSettingsScreen(),
        // 页面内容为纯纵向列表，支持整页任意位置右滑返回。
        fullWidthSwipe: true,
      ),
    ),
    GoRoute(
      path: '/leaderboard/detail',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => expandablePage(
        state.pageKey,
        LeaderboardDetailScreenById(
          id: state.uri.queryParameters['id'] ?? '',
          name: state.uri.queryParameters['name'] ?? '',
        ),
      ),
    ),
    GoRoute(
      path: '/sync',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const SyncScreen()),
    ),
    GoRoute(
      path: '/smart-playlists',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const SmartPlaylistsScreen()),
    ),
    GoRoute(
      path: '/stats',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const StatsScreen()),
    ),
    GoRoute(
      path: '/terms',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const TermsScreen()),
    ),
    GoRoute(
      path: '/lyric-display',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const LyricDisplayScreen()),
    ),
    GoRoute(
      path: '/duplicates',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const DuplicateScreen()),
    ),
    GoRoute(
      path: '/recommend',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          expandablePage(state.pageKey, const RecommendationScreen()),
    ),
  ],
);

/// 全屏播放器专用透明路由。Flutter 的默认 route snapshotting 在透明路由 +
/// 深/浅色主题快速切换首尾帧时可能短暂合成一层浅色快照，表现成全屏半透明白闪。
/// 播放器本身已有基于 [playerRouteProgress] 的元素 morph，所以这里强制实时绘制。
class _PlayerTransitionPage extends Page<void> {
  const _PlayerTransitionPage({required this.child, super.key});

  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) =>
      _PlayerTransitionRoute(page: this);
}

class _PlayerTransitionRoute extends PageRoute<void> {
  _PlayerTransitionRoute({required _PlayerTransitionPage page})
    : super(settings: page);

  _PlayerTransitionPage get _page => settings as _PlayerTransitionPage;

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  bool get fullscreenDialog => false;

  @override
  bool get allowSnapshotting => false;

  @override
  Duration get transitionDuration =>
      effectsDuration(const Duration(milliseconds: 220));

  @override
  Duration get reverseTransitionDuration =>
      effectsDuration(MotionDuration.playerReverse);

  /// 拖拽/左缘手势已把界面收拢到位后再 pop：反向动画清零，路由与屏障
  /// 立即移除，迷你栏无需等一段不可见的过渡时间才能点击。
  @override
  bool didPop(void result) {
    if (playerRouteDismissLocked) {
      controller?.reverseDuration = Duration.zero;
    }
    return super.didPop(result);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: _page.child,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return PlayerRouteProgressBridge(animation: curved, child: child);
  }
}
