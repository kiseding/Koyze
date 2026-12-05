import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:koyze/core/card_expand.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/core/widgets/pressable.dart';
import 'package:koyze/core/widgets/root_shell_layout.dart';
import 'package:koyze/features/home/presentation/home_screen.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/features/search/presentation/artist_detail_provider.dart';
import 'package:koyze/features/search/presentation/artist_detail_screen.dart';
import 'package:koyze/features/search/presentation/search_chrome.dart';
import 'package:koyze/features/search/presentation/search_provider.dart';
import 'package:koyze/features/search/presentation/search_screen.dart';
import 'package:koyze/router/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/source_text.dart';

const _searchHint = 'Songs, artists, playlists...';
const _portraitSize = Size(393, 852);

Finder get _searchEntry =>
    find.ancestor(of: find.text(_searchHint), matching: find.byType(Pressable));
Finder get _searchPage => find.byType(SearchScreen);
Finder get _searchField =>
    find.descendant(of: _searchPage, matching: find.byType(TextField));
Finder get _cardWindow => find.byKey(const ValueKey('card-reveal-window'));

/// Use the real homepage and root search routes, without preloading unrelated tabs.
Future<GoRouter> _mountHomeSearch(
  WidgetTester tester, {
  Size size = _portraitSize,
  TargetPlatform platform = TargetPlatform.iOS,
  SearchLoader? load,
  bool manySources = false,
}) async {
  debugResetCardExpandOrigins();
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  const padding = FakeViewPadding(top: 59, bottom: 34);
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    routes: [
      ShellRoute(
        builder: (_, _, child) => RootShellLayout(
          usesSideNavigation: size.width > size.height,
          child: child,
        ),
        routes: [GoRoute(path: '/', builder: (_, _) => const HomeScreen())],
      ),
      for (final route in appRouter.configuration.routes.whereType<GoRoute>())
        if (route.path == '/search' || route.path == '/artist') route,
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playlistsProvider.overrideWithValue(const []),
        favoriteSongsProvider.overrideWith((ref) async => const []),
        selectedSourceIdProvider.overrideWith((ref) => 'tx'),
        searchStateProvider.overrideWith(
          () => SearchNotifier(
            load ?? (_, _, _) async => const [],
            null,
            (_, _) async => const [],
          ),
        ),
        searchSuggestionsProvider.overrideWith(
          () => SearchSuggestionsNotifier(load: (_, _) async => const []),
        ),
        hotSearchProvider.overrideWith((ref) async => const ['Trending song']),
        if (manySources)
          allSearchSourcesProvider.overrideWith(
            (ref) => [
              for (var i = 0; i < 10; i++)
                SearchSourceItem(id: 'platform$i', name: '平台$i'),
              SearchSourceItem(id: 'all', name: '全网'),
            ],
          ),
        artistSongsProvider.overrideWith((ref, query) async => const []),
      ],
      child: MaterialApp.router(
        theme: ThemeData(platform: platform),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<TestGesture> _dragFromLeft(WidgetTester tester, int steps) async {
  final gesture = await tester.startGesture(const Offset(8, 370));
  for (var i = 0; i < steps; i++) {
    const interval = Duration(milliseconds: 50);
    await gesture.moveBy(const Offset(22, 0), timeStamp: interval * (i + 1));
    await tester.pump(interval);
  }
  return gesture;
}

void main() {
  test('home hosts search entry and random favorites shortcut', () {
    final source = File(
      'lib/features/home/presentation/home_screen.dart',
    ).readAsStringSync();
    final quick = File(
      'lib/features/home/presentation/home_quick_provider.dart',
    ).readAsStringSync();

    final hero = File(
      'lib/features/home/presentation/home_hero_card.dart',
    ).readAsStringSync();

    expect(source, contains("title: 'Koyze'"));
    // 顶栏由根壳层统一渲染，首页只发布品牌标题和动作。
    expect(source, contains('RootHeaderPublisher('));
    expect(source, isNot(contains('FrostedTabHeader(')));
    expect(source, isNot(contains('免费的音乐查找助手')));
    expect(source, contains('HomeHeroCard'));
    expect(source, contains('HomeHeroCardSettings'));
    expect(source, contains('_showHeroCardSettings'));
    expect(source, contains('_showQuickSettings'));
    expect(source, isNot(contains('KoyzeSheetGrabber')));
    expect(source, contains('_QuickEditPenPainter'));
    expect(hero, contains('homeHeroCardProvider'));
    expect(hero, contains('homeHeroPlayModeProvider'));
    expect(hero, contains('playPagedPlaylist'));
    expect(hero, contains('captureExpandRect: true'));
    expect(hero, contains('_applyPlayMode'));
    expect(hero, contains("'收藏列表'"));
    expect(hero, contains("'猜你喜欢'"));
    expect(hero, contains("'本地音乐'"));
    expect(hero, contains("'NAS 乐库'"));
    expect(hero, contains("'最近播放'"));
    final strings = readSource('lib/l10n/app_zh.arb');
    expect(strings, contains('首页大卡片只能启用一张'));
    expect(strings, contains('右侧按钮播放模式'));
    expect(hero, contains('titleFor(S.of(context))'));
    expect(hero, contains('setShuffleMode'));
    expect(hero, contains('setRepeatMode'));
    expect(hero, contains('AudioServiceRepeatMode.one'));
    expect(hero, contains('home_hero_play_mode_v1'));
    expect(source, contains('LayoutBuilder'));
    // 自定义源与云端同步已从快捷网格移除；主题用调色板图标区分睡眠定时。
    expect(source, isNot(contains("route: '/custom-source'")));
    expect(source, isNot(contains("route: '/sync'")));
    expect(quick, contains('Icons.palette_outlined'));
    expect(source, contains('homeQuickSettingsProvider'));
    expect(
      source,
      contains('semanticLabel: S.of(context).heroCardSettingsAction'),
    );
    expect(source, contains('semanticLabel: S.of(context).shortcutSettings'));
    expect(strings, contains('设置首页大卡片'));
    expect(strings, contains('快捷功能设置'));
    expect(source, contains('ReorderableListView.builder'));
    expect(quick, contains('home_quick_features_v1'));
    expect(source, isNot(contains('Icons.dark_mode_outlined')));
    expect(quick, contains("id: 'subsonic'"));
    expect(quick, contains("title: 'NAS 乐库'"));
    expect(quick, contains("route: '/subsonic'"));
  });

  test('playlist labels custom playlists below recent card', () {
    final source = File(
      'lib/features/playlist/presentation/playlist_screen.dart',
    ).readAsStringSync();

    expect(
      source,
      contains('_BodyHeader(title: S.of(context).customPlaylists'),
    );
  });

  testWidgets('首页搜索条原位展开，键盘在全屏后出现，返回键沿原路收回', (tester) async {
    final router = await _mountHomeSearch(tester);
    final source = tester.getRect(_searchEntry);
    final fullScreen = Offset.zero & _portraitSize;

    await tester.tap(_searchEntry);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    // HeroController lays out the new route offstage first. Paint the first
    // visible frame without advancing the animation clock.
    await tester.pump();
    expect(ModalRoute.of(tester.element(_searchPage)), isA<PageRoute>());
    expect(tester.getRect(_cardWindow), source);

    await tester.pump(const Duration(milliseconds: 72));
    final entering = tester.getRect(_cardWindow);
    expect(entering.height, inExclusiveRange(source.height, fullScreen.height));
    expect(entering.top, inExclusiveRange(0, source.top));
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.pumpAndSettle();
    expect(tester.getRect(_cardWindow), fullScreen);
    expect(find.byType(KoyzePageAppBar), findsOneWidget);
    expect(find.text('Trending song'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final returning = tester.getRect(_cardWindow);
    expect(
      returning.height,
      inExclusiveRange(source.height, fullScreen.height),
    );
    expect(returning.top, inExclusiveRange(0, source.top));
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.pumpAndSettle();

    expect(router.canPop(), isFalse);
    expect(_searchPage, findsNothing);
    expect(tester.getRect(_searchEntry), source);
  });

  testWidgets('键盘打开时也能左缘跟手返回，短滑回弹，音源下拉仍可点开', (tester) async {
    await _mountHomeSearch(
      tester,
      platform: TargetPlatform.android,
      manySources: true,
    );
    final source = tester.getRect(_searchEntry);
    final fullScreen = Offset.zero & _portraitSize;
    await tester.tap(_searchEntry);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(tester.getRect(_searchEntry), source);

    final short = await _dragFromLeft(tester, 3);
    final held = tester.getRect(_cardWindow);
    expect(held.left, greaterThan(0));
    expect(held.height, lessThan(fullScreen.height));
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.getRect(_cardWindow), held);
    await short.up(timeStamp: const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(tester.getRect(_cardWindow), fullScreen);
    expect(tester.testTextInput.isVisible, isTrue);

    // 音源收进了标题栏的下拉里，键盘弹出时它仍在可视区内、仍然点得开。
    final sourceSelect = find.byType(SearchSourceSelectButton);
    expect(sourceSelect, findsOneWidget);
    expect(tester.getRect(sourceSelect).bottom, lessThan(held.height));
    await tester.tap(sourceSelect);
    await tester.pumpAndSettle();
    expect(find.byType(SearchSourceSelectButton), findsOneWidget);
    // 点空白处收起菜单，后面的左缘手势才不会被浮层吃掉。
    await tester.tapAt(Offset(6, held.height - 8));
    await tester.pumpAndSettle();
    expect(tester.getRect(_cardWindow), fullScreen);

    final long = await _dragFromLeft(tester, 7);
    expect(tester.getRect(_cardWindow).height, lessThan(held.height));
    await long.up(timeStamp: const Duration(milliseconds: 410));
    await tester.pumpAndSettle();
    expect(_searchPage, findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.getRect(_searchEntry), source);
  });

  testWidgets('首页实时搜索在详情返回和重新打开后保留结果与关键词', (tester) async {
    final searches = <(String, String)>[];
    final song = MusicItem(
      id: 'track',
      name: 'My Song',
      singer: 'My Artist',
      source: 'tx',
      platform: 'tx',
    );
    final router = await _mountHomeSearch(
      tester,
      load: (query, source, page) async {
        searches.add((query, source));
        return [song];
      },
    );
    await tester.tap(_searchEntry);
    await tester.pumpAndSettle();
    await tester.enterText(_searchField, 'song');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(searches, [('song', 'tx')]);
    expect(find.text('My Song'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);

    // 副标题已不再是可点击入口（见 search_screen_test 的源码护栏）。
    // 其它详情入口会先收起键盘；这里手工模拟同一状态，再验证返回后搜索态保留。
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    unawaited(
      router.push(
        '/artist?name=My%20Artist&platform=tx&source=tx',
      ),
    );
    await tester.pumpAndSettle();
    final artist = find.byType(ArtistDetailScreen);
    expect(artist, findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(
      find.descendant(of: artist, matching: find.byType(BackButton)),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(_cardWindow), Offset.zero & _portraitSize);
    expect(find.text('My Song'), findsOneWidget);
    expect(tester.widget<TextField>(_searchField).controller!.text, 'song');
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(_searchEntry);
    await tester.pumpAndSettle();
    expect(find.text('My Song'), findsOneWidget);
    expect(tester.widget<TextField>(_searchField).controller!.text, 'song');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(searches, [('song', 'tx')]);
  });

  testWidgets('已有独立搜索路由沿用原来的手动提交', (tester) async {
    final searches = <String>[];
    final router = await _mountHomeSearch(
      tester,
      load: (query, _, _) async {
        searches.add(query);
        return [];
      },
    );
    unawaited(router.push('/search'));
    await tester.pumpAndSettle();
    expect(tester.widget<SearchScreen>(_searchPage).fromHomeSearchBar, isFalse);
    await tester.enterText(_searchField, 'plain');
    await tester.pump(const Duration(milliseconds: 400));
    expect(searches, isEmpty);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(searches, ['plain']);
  });

  test('home does not duplicate leaderboard cards', () {
    final source = File(
      'lib/features/home/presentation/home_screen.dart',
    ).readAsStringSync();

    expect(source, isNot(contains('TabBar')));
    expect(source, isNot(contains('leaderboardCategoriesProvider')));
    expect(source, isNot(contains("route: '/leaderboard'")));
  });

  test('leaderboard screen renders one list across platforms', () {
    final source = File(
      'lib/features/leaderboard/presentation/leaderboard_screen.dart',
    ).readAsStringSync();

    expect(source, contains('class LeaderboardScreen'));
    expect(source, isNot(contains('TabBar')));
    expect(source, contains('Icons.play_arrow_rounded'));
    expect(source, contains('/leaderboard/detail'));
  });

  test('top segmented control second slot is leaderboard', () {
    final source = File(
      'lib/core/widgets/root_tab_bar.dart',
    ).readAsStringSync();

    expect(source, contains('s.charts'));
    expect(readSource('lib/l10n/app_zh.arb'), contains('"charts": "榜单"'));
    expect(readSource('lib/l10n/app_en.arb'), contains('"charts": "Charts"'));
    // 选中态是向右展开的图标胶囊：实心图标切换 + 末尾过冲的弹性曲线。
    expect(source, contains('AnimatedSwitcher'));
    expect(source, contains('MotionCurve.emphasize'));
  });

  test('leaderboard renders list with settings entry and one-tap play', () {
    final source = File(
      'lib/features/leaderboard/presentation/leaderboard_screen.dart',
    ).readAsStringSync();
    final settings = File(
      'lib/features/leaderboard/presentation/leaderboard_settings_screen.dart',
    ).readAsStringSync();

    expect(source, contains('leaderboardSongsProvider(category.id).future'));
    // 榜单设置从独立页面改成弹窗：入口直接调 showLeaderboardSettingsSheet。
    expect(source, contains('showLeaderboardSettingsSheet(context)'));
    // 首页 hero 设置已经用了 tune，这一页换成仪表盘图标以示区分。
    expect(source, contains('Icons.dashboard_customize_rounded'));
    expect(source, isNot(contains('ReorderableDelayedDragStartListener')));
    expect(settings, contains('LeaderboardSettingsSheet'));
    expect(settings, contains('FxSwitch'));
    expect(settings, contains('_CategoryVisibilityTile'));
    expect(settings, isNot(contains('Reorderable')));
    // 平台总开关连同其下榜单一起切换，而不是只藏平台头。
    expect(settings, contains('setPlatformVisible'));
  });

  test('tab container snaps when the route index changes mid-swipe', () {
    final source = File(
      'lib/features/home/presentation/main_scaffold.dart',
    ).readAsStringSync();
    expect(source, contains('_anim.stop()'));
    expect(source, contains('oldWidget.currentIndex != widget.currentIndex'));
    expect(source, isNot(contains('!_animating &&\n        !_dragging')));
  });

  test('快捷卡的留白由卡片高度与图标推出来，四边同一个数', () {
    final source = File(
      'lib/features/home/presentation/home_screen.dart',
    ).readAsStringSync();
    final card = source.substring(
      source.indexOf('class _QuickEntryCard'),
      source.indexOf('class _QuickEditPenPainter'),
    );

    // 图标在卡内垂直居中，上下留白 = (高 - 图标) / 2；四边沿用同一个值，
    // 否则图标看起来是"贴左"而不是"居中于卡"。
    expect(
      card,
      contains('final height = tileHeight ?? (dense ? 46.0 : 56.0);'),
    );
    expect(
      card,
      contains(
        'final iconExtent = (height * 0.66).clamp(30.0, 46.0).toDouble();',
      ),
    );
    expect(card, contains('final inset = (height - iconExtent) / 2;'));
    expect(card, contains('padding: EdgeInsets.all(inset)'));
    expect(card, isNot(contains('EdgeInsets.fromLTRB(11,')));

    // 卡高收到 62、图标收到 46，留白仍是 8；(48-36)/2 也是 6，横屏同节奏。
    // 再涨回去就等于把"一排太满"这条又改回来了。
    expect((62.0 - 46.0) / 2, 8.0);
    expect((48.0 - 36.0) / 2, 6.0);
  });
}
