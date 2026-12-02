import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/core/music_source/platform/search_suggestion.dart';
import 'package:koyze/features/search/presentation/search_controls.dart';
import 'package:koyze/features/search/presentation/search_provider.dart';
import 'package:koyze/features/search/presentation/search_screen.dart';

void main() {
  test('pagination keeps a stable result list key', () {
    final source = File(
      'lib/features/search/presentation/search_screen.dart',
    ).readAsStringSync();

    expect(source, contains("ValueKey('results-\${searchState.generation}')"));
    expect(source, isNot(contains('searchState.isLoading}')));
  });

  test('search results use clamping scroll physics', () {
    final source = File(
      'lib/features/search/presentation/search_screen.dart',
    ).readAsStringSync();

    expect(source, contains('physics: const ClampingScrollPhysics()'));
  });

  testWidgets(
    'live QQ search shows actual suggestions and submits a selection',
    (tester) async {
      final suggestions = <String>[];
      final searches = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchStateProvider.overrideWith(
              () => SearchNotifier((query, sourceId, page) async {
                searches.add(query);
                return const [];
              }, () => 'tx'),
            ),
            searchSuggestionsProvider.overrideWith(
              () => SearchSuggestionsNotifier(
                load: (query, sourceId) async {
                  suggestions.add(query);
                  return const [SearchSuggestion(text: '晴天', type: 'song')];
                },
                readSelectedSource: () => 'tx',
              ),
            ),
            hotSearchProvider.overrideWith((ref) async => const []),
            searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
            allSearchSourcesProvider.overrideWith(
              (ref) => [SearchSourceItem(id: 'tx', name: 'QQ')],
            ),
            // 搜索建议只对已导入的平台展示；这里模拟用户导入了 tx 并选中它。
            importedSourceIdsProvider.overrideWith((ref) => {'tx'}),
            selectedSourceIdProvider.overrideWith((ref) => 'tx'),
          ],
          child: const MaterialApp(home: SearchScreen(fromHomeSearchBar: true)),
        ),
      );

      await tester.enterText(find.byType(TextField), '晴');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(suggestions, ['晴']);
      expect(find.text('Suggestions'), findsOneWidget);
      expect(find.text('晴天'), findsOneWidget);
      expect(searches, ['晴']);

      await tester.tap(find.text('晴天'));
      await tester.pumpAndSettle();
      expect(searches, ['晴', '晴天']);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '晴天',
      );
    },
  );

  testWidgets('search screen renders history and hot list', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchStateProvider.overrideWith(
            () => SearchNotifier(
              (query, sourceId, page) async => const [],
              () => 'tx',
            ),
          ),
          hotSearchProvider.overrideWith((ref) async => const ['热歌1']),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
          allSearchSourcesProvider.overrideWith(
            (ref) => [
              SearchSourceItem(id: 'all', name: '全网'),
              SearchSourceItem(id: 'tx', name: 'QQ'),
            ],
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Trending'), findsOneWidget);
    expect(find.text('热歌1'), findsOneWidget);
    // 输入行改成胶囊搜索框，提交按钮只在有输入时出现。
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('全网'), findsOneWidget);
  });

  testWidgets('search field sits in the title bar next to the back button', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchStateProvider.overrideWith(
            () => SearchNotifier(
              (query, sourceId, page) async => const [],
              () => 'tx',
            ),
          ),
          hotSearchProvider.overrideWith((ref) async => const []),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
          allSearchSourcesProvider.overrideWith(
            (ref) => [SearchSourceItem(id: 'tx', name: 'QQ')],
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const SearchScreen())),
                child: const Text('open search'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open search'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(
      find.ancestor(of: find.byType(TextField), matching: find.byType(AppBar)),
      findsOneWidget,
    );
    final backButton = find.byType(BackButton);
    expect(backButton, findsOneWidget);
    final fieldBounds = tester.getRect(find.byType(SearchFieldBar));
    final appBarBounds = tester.getRect(find.byType(AppBar));
    expect(fieldBounds.left - tester.getRect(backButton).right, 4);
    expect(appBarBounds.right - fieldBounds.right, 20);
  });

  testWidgets('search error exposes retry action', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchStateProvider.overrideWith(
            () => SearchNotifier((query, sourceId, page) async {
              attempts++;
              throw StateError('offline');
            }, () => 'tx'),
          ),
          hotSearchProvider.overrideWith((ref) async => const []),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
          allSearchSourcesProvider.overrideWith(
            (ref) => [SearchSourceItem(id: 'tx', name: 'QQ')],
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );
    await tester.enterText(find.byType(TextField), 'test');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
  });

  testWidgets('song results show a favorite button that toggles favorite', (
    tester,
  ) async {
    final song = MusicItem(
      id: 's1',
      name: '稻香',
      singer: '周杰伦',
      album: '魔杰座',
      duration: const Duration(seconds: 240),
      source: 'tx',
      platform: 'tx',
    );
    var toggled = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchStateProvider.overrideWith(
            () => SearchNotifier(
              (query, sourceId, page) async => [song],
              () => 'tx',
            ),
          ),
          hotSearchProvider.overrideWith((ref) async => const []),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
          allSearchSourcesProvider.overrideWith(
            (ref) => [SearchSourceItem(id: 'tx', name: 'QQ')],
          ),
          isSongFavoriteProvider.overrideWith((ref, id) async => false),
          toggleFavoriteProvider.overrideWith(
            (ref) =>
                (MusicItem item) async => toggled++,
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );
    await tester.enterText(find.byType(TextField), '稻香');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('稻香'), findsNWidgets(2));
    expect(find.byTooltip('Favorite'), findsOneWidget);
    expect(find.byTooltip('More'), findsOneWidget);

    await tester.tap(find.byTooltip('Favorite'));
    await tester.pumpAndSettle();
    expect(toggled, 1);
  });

  testWidgets('独立搜索页在入场动效期间照常构建结果区', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchStateProvider.overrideWith(
            () => SearchNotifier(
              (query, sourceId, page) async => const [],
              () => 'tx',
            ),
          ),
          hotSearchProvider.overrideWith((ref) async => const ['热歌1']),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
          allSearchSourcesProvider.overrideWith(
            (ref) => [SearchSourceItem(id: 'tx', name: 'QQ')],
          ),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const Scaffold(body: SearchScreen()),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.text('Trending'), findsOneWidget, reason: '只押后封面，结果区本身不等动效');

    await tester.pumpAndSettle();
    expect(find.text('Trending'), findsOneWidget);
    expect(find.text('热歌1'), findsOneWidget);
  });

  // 独立搜索页和其他子页共用同一块玻璃标题栏：视口必须从屏幕最顶开始，
  // 只把内容起点下移一个栏高。以前它是 `SafeArea` + 固定头部，列表从栏下
  // 才开始画，上滚时没有任何内容经过栏后，虚化和折射都无从采样。
  testWidgets('独立搜索页让出标题栏，热搜可以滚到栏后', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.padding = const FakeViewPadding(top: 59);
    tester.view.viewPadding = const FakeViewPadding(top: 59);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchStateProvider.overrideWith(
            () => SearchNotifier(
              (query, sourceId, page) async => const [],
              () => 'tx',
            ),
          ),
          hotSearchProvider.overrideWith(
            (ref) async => [for (var i = 1; i <= 20; i++) '热歌$i'],
          ),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
          allSearchSourcesProvider.overrideWith(
            (ref) => [SearchSourceItem(id: 'tx', name: 'QQ')],
          ),
        ],
        child: const MaterialApp(home: SearchScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // 统一 chrome：标题栏在，搜索框占标题位。
    final appBar = tester.getRect(find.byType(AppBar));
    expect(appBar.top, 0, reason: '背板要盖住状态栏');
    expect(
      find.ancestor(of: find.byType(TextField), matching: find.byType(AppBar)),
      findsOneWidget,
    );

    // 首屏：第一个分组标题落在栏下，不被栏压住。
    final trending = tester.getRect(find.text('Trending'));
    expect(trending.top, greaterThanOrEqualTo(appBar.bottom));
    expect(
      trending.top - appBar.bottom,
      lessThan(12),
      reason: '让位只留栏高，不要额外空出一大块',
    );

    // 上滚后同一行必须能跑到栏后——视口起点是屏幕顶，不是栏底。
    await tester.dragFrom(
      tester.getCenter(find.text('热歌2')),
      const Offset(0, -260),
    );
    await tester.pumpAndSettle();
    final scrolled = tester.getRect(find.text('Trending'));
    expect(
      scrolled.top,
      lessThan(appBar.bottom),
      reason: '滚动内容要穿过标题栏，玻璃才有东西可采',
    );
  });

  // 空态不该只留一句「无结果」：当前平台搜不到时，换到全网是唯一有效的出路。
  testWidgets('无结果时提供换到全网音源的动作', (tester) async {
    final searchedSources = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 不传 readSelectedSource：让 notifier 自己读 provider，
          // 这样切源后的第二次搜索才真的会换到 all。
          searchStateProvider.overrideWith(
            () => SearchNotifier((query, sourceId, page) async {
              searchedSources.add(sourceId);
              return const [];
            }),
          ),
          hotSearchProvider.overrideWith((ref) async => const []),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
          allSearchSourcesProvider.overrideWith(
            (ref) => [
              SearchSourceItem(id: 'all', name: '全网'),
              SearchSourceItem(id: 'tx', name: 'QQ'),
            ],
          ),
          selectedSourceIdProvider.overrideWith((ref) => 'tx'),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );

    await tester.enterText(find.byType(TextField), '不存在的歌');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(searchedSources, ['tx']);
    expect(find.text('Search all sources'), findsOneWidget);

    await tester.tap(find.text('Search all sources'));
    await tester.pumpAndSettle();

    expect(searchedSources, ['tx', 'all']);
  });

  // 「新增的平台」指的是从文件或链接导入的平台：它们只有运行期配置，没有
  // 编译期名单，所以搜索页的来源胶囊必须跟注册表走，能选中也能按它搜索。
  testWidgets('导入的平台在搜索页有胶囊，选中后按该平台搜索', (tester) async {
    ImportedPlatformRegistry.clearForTesting();
    addTearDown(ImportedPlatformRegistry.clearForTesting);
    ImportedPlatformRegistry.upsert(
      ImportedPlatform(
        api: parsePlatformApiMap({
          'platform': 'migu',
          'name': '咪咕音乐',
          'shortName': '咪咕',
          'baseUrl': 'https://api.example.com',
          'calls': [
            {
              'id': 'search',
              'label': '搜索',
              'method': 'GET',
              'url': 'https://api.example.com/search',
              'query': {'q': '{keyword}'},
              'response': {
                'listPath': 'data.songs',
                'fields': {'id': 'id', 'name': 'name'},
              },
            },
          ],
        }),
        importedAt: DateTime(2026, 1, 1),
      ),
    );

    final searchedSources = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchStateProvider.overrideWith(
            () => SearchNotifier((query, sourceId, page) async {
              searchedSources.add(sourceId);
              return const [];
            }),
          ),
          hotSearchProvider.overrideWith((ref) async => const []),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('咪咕'), findsOneWidget);

    await tester.tap(find.text('咪咕'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '周杰伦');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(searchedSources, ['migu']);
  });
}
