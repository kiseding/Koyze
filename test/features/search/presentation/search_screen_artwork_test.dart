// 搜索结果行：没有封面的歌要走 SongArtwork 的补图链路。
//
// 曾经的缺陷：结果行只读 `item.artwork` 静态字段，而网易云这类平台的搜索
// 接口根本不给封面（要按单曲调 songDetail 补），于是列表永远只有占位图标，
// 同一首歌进了播放页才有封面——「大图有、小图没有」。现在行内用 SongArtwork，
// 缺封面时自动问平台要。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/artwork_image.dart';
import 'package:koyze/core/widgets/song_artwork.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/search/presentation/search_provider.dart';
import 'package:koyze/features/search/presentation/search_screen.dart';

void main() {
  testWidgets('搜索结果里没有封面的歌会发起补图', (tester) async {
    final asked = <MusicItem>[];
    const filled = 'https://p2.music.126.net/abc/109.jpg?param=1000y1000';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchStateProvider.overrideWith(
            () => SearchNotifier((query, sourceId, page) async => [
              MusicItem(
                id: '186016',
                name: '晴天',
                singer: '周杰伦',
                source: 'wy',
                platform: 'wy',
                songmid: '186016',
              ),
            ], () => 'wy'),
          ),
          hotSearchProvider.overrideWith((ref) async => const []),
          searchHistoryProvider.overrideWith(SearchHistoryNotifier.new),
          allSearchSourcesProvider.overrideWith(
            (ref) => [SearchSourceItem(id: 'wy', name: '网易云')],
          ),
          selectedSourceIdProvider.overrideWith((ref) => 'wy'),
          artworkFillProvider.overrideWithValue(
            ArtworkFill((song) async {
              asked.add(song);
              return filled;
            }),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: SearchScreen())),
      ),
    );

    await tester.enterText(find.byType(TextField), '晴天');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    // 结果行渲染、补图请求发出、结果落地——都走微任务，推两帧即可。
    await tester.pump();
    await tester.pump();

    expect(find.byType(SongArtwork), findsWidgets);
    expect(asked.map((song) => song.id), contains('186016'));
    // 补到的地址真的用上了（与 song_artwork_test 一样：出现 ArtworkImage 后
    // 不再 settle，避免测试环境里真实的图片网络加载挂住）。
    final image = tester.widget<ArtworkImage>(find.byType(ArtworkImage));
    expect(image.url, filled);
  });
}