import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/features/playlist/data/playlist_repository.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/core/widgets/favorite_button.dart';

void main() {
  test('favorite button animates with scale on tap', () {
    final source = File(
      'lib/core/widgets/favorite_button.dart',
    ).readAsStringSync();

    expect(source, contains('ScaleTransition'));
    expect(source, contains('TweenSequence'));
    expect(source, contains('elasticOut'));
    expect(source, contains('favorite_border'));
    expect(source, contains('toggleFavoriteProvider'));
    expect(source, contains('isSongFavoriteProvider'));
    // 长列表可从外部传入收藏状态，避免每个可见行创建异步查询。
    expect(source, contains('this.isFavorite'));
    expect(source, contains('bool _pending = false'));
    expect(source, contains('if (_pending) return'));
    expect(source, contains('onPressed: _pending ? null : _toggle'));
  });

  test('shared bottom sheet does not request focus by default', () {
    final source = File('lib/core/widgets/koyze_sheet.dart').readAsStringSync();

    expect(source, contains('requestFocus: false'));
    expect(source, contains('useSafeArea: true'));
    expect(source, contains('koyzeSheetMaxHeight'));
    expect(source, contains('viewPadding.top'));
  });

  test('playlist detail rows pass the shared favorite id set', () {
    final source = File(
      'lib/features/playlist/presentation/playlist_detail_screen.dart',
    ).readAsStringSync();

    expect(source, contains('favoriteSongsProvider'));
    expect(source, contains('isFavorite:'));
    expect(source, contains('isFavorites'));
    expect(source, contains('isFavoriteMusic(song, favoriteSongs)'));
  });

  test(
    'playlist detail uses the shared frosted top bar and floating pagination',
    () {
      final source = File(
        'lib/features/playlist/presentation/playlist_detail_screen.dart',
      ).readAsStringSync();

      // 所有歌单（含收藏 / 最近播放 / 本地音乐）都滚进磨砂顶栏。这三个系统
      // 列表曾被单独排除，代价是它们成为唯一不吃「虚化」档的标题栏。
      expect(source, contains('extendBodyBehindAppBar: true'));
      expect(source, isNot(contains('flatTitleBar')));
      // 标题栏材质由共享组件统一渲染，页码栏悬浮于列表上方。
      expect(source, contains('KoyzePageAppBar('));
      expect(source, contains('PageNavigationBar('));
      expect(source, isNot(contains('ShaderMask')));
    },
  );

  test('title bars share configurable frosted glass without a bottom fade', () {
    final gradientSource = File(
      'lib/core/widgets/gradient_bar_backgrounds.dart',
    ).readAsStringSync();
    expect(gradientSource, contains('class GradientAppBarBackground'));
    expect(gradientSource, contains('class GradientBottomBarBackground'));
    // 底栏仍可渐变到透明；顶栏不再用底部渐变。
    expect(gradientSource, contains('this.minAlpha = 0.0'));

    final appBarClass = gradientSource.substring(
      gradientSource.indexOf('class GradientAppBarBackground'),
      gradientSource.indexOf('class GradientBottomBarBackground'),
    );
    // 顶栏走统一玻璃层，用户虚化档位直接缩放采样半径。
    expect(appBarClass, contains('GradientFrost('));
    expect(appBarClass, contains('sigma:'));
    expect(appBarClass, isNot(contains('fadeStart')));
    expect(appBarClass, isNot(contains('AppGlassFade.down')));

    final bottomBarClass = gradientSource.substring(
      gradientSource.indexOf('class GradientBottomBarBackground'),
    );
    expect(bottomBarClass, contains('AppGlassFade.up'));

    for (final path in [
      'lib/features/playlist/presentation/playlist_detail_screen.dart',
      'lib/features/playlist/presentation/duplicate_screen.dart',
      'lib/features/search/presentation/song_list_detail_screen.dart',
      'lib/features/leaderboard/presentation/leaderboard_screen.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, contains('KoyzePageAppBar('), reason: path);
      // 列表可滚动到栏内部（extendBodyBehindAppBar），磨砂才可见。
      // 歌单详情现在也统一成字面量 true（三个系统列表不再例外）。
      expect(source, contains('extendBodyBehindAppBar: true'), reason: path);
      expect(source, isNot(contains('fadeStart:')), reason: path);
    }
  });

  test('leaderboard tab publishes its title to the shell chrome', () {
    final source = File(
      'lib/features/leaderboard/presentation/leaderboard_screen.dart',
    ).readAsStringSync();
    // 顶栏固定在根壳层里，页面只发布标题和动作——切 tab 时栏不跟着页面走。
    expect(source, contains('RootHeaderPublisher('));
    expect(source, contains('index: 1'));
    expect(source, contains('title: s.charts'));
    expect(source, isNot(contains('FrostedTabHeader(')));
    expect(source, contains('FrostedTabHeader.extent(context)'));
    expect(source, contains('Positioned.fill('));
    expect(source, isNot(contains('fadeStart:')));
    expect(source, isNot(contains('body: SafeArea(')));
  });

  test('playlist detail rows hide row overflow button and use left-swipe remove', () {
    final source = File(
      'lib/features/playlist/presentation/playlist_detail_screen.dart',
    ).readAsStringSync();

    // 所有歌单的歌曲行都去掉行尾三点菜单，改用左滑露出移除操作，行尾仅保留心形收藏按钮。
    final normalList = source.substring(
      source.indexOf('Widget _buildNormalList('),
      source.indexOf('Widget _buildPageLoading('),
    );
    expect(normalList, contains('KoyzeSwipeActionTile('));
    expect(normalList, contains('FavoriteButton('));
    expect(normalList, contains('song: song'));
    expect(normalList, isNot(contains('Icons.more_vert')));
    expect(source, contains('removeSongOccurrence('));
  });

  test('local playlist menu offers favorite-all and hides delete', () {
    final source = File(
      'lib/features/playlist/presentation/playlist_detail_screen.dart',
    ).readAsStringSync();

    expect(source, contains("playlist.id == 'local'"));
    expect(source, contains('S.of(context).favoriteAll'));
    expect(source, contains("playlist.id != 'local'"));
    expect(source, contains('addAllSongsToFavorites'));
  });

  test(
    'favorite button drops leftover optimistic unfavorite on song change',
    () {
      final source = File(
        'lib/core/widgets/favorite_button.dart',
      ).readAsStringSync();
      expect(source, contains('didUpdateWidget'));
      expect(source, contains('isSameCatalogTrack(oldWidget.song)'));
      expect(source, contains('_optimisticFavorite = null'));
      expect(source, contains('_resolvedFavorite'));

      final player = File(
        'lib/features/player/presentation/player_screen.dart',
      ).readAsStringSync();
      expect(
        player,
        contains("ValueKey<String>('player-fav-\${music.identityKey}')"),
      );
    },
  );

  testWidgets('unfavorite then skip does not keep later songs hollow', (
    tester,
  ) async {
    final first = MusicItem(
      id: 'song-a',
      name: 'Song A',
      singer: 'Artist',
      source: 'kw',
      platform: 'kw',
    );
    final second = MusicItem(
      id: 'song-b',
      name: 'Song B',
      singer: 'Artist',
      source: 'kw',
      platform: 'kw',
    );
    var song = first;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          toggleFavoriteProvider.overrideWithValue((_) async {}),
          playlistSongsPageProvider.overrideWith((ref, request) async {
            return PlaylistSongPage(total: 0, offset: 0, songs: const []);
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  children: [
                    FavoriteButton(song: song, isFavorite: true),
                    TextButton(
                      onPressed: () => setState(() => song = second),
                      child: const Text('skip'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await tester.tap(find.byType(FavoriteButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);

    await tester.tap(find.text('skip'));
    await tester.pump();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsNothing);
  });
}
