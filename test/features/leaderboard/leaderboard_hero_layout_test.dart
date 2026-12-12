// 榜单页竖屏「主卡升级」分级布局的端到端验证。
//
// 钉四件事：
//   1. 每个平台的第一个榜是全宽 boss 卡，第二、三个是并排的方形副卡
//      （边长=半宽、高度跟宽度走），其余榜进紧凑行（保持自己的高度），
//      「其他榜单」分节标签夹在两者之间；
//   2. 榜单不足三个的平台用「更多榜单」占位卡补满两个副卡位；
//   3. 主卡的「N 首」计数与榜首行随 songs provider 落地，封面拼贴
//      按榜首三首各出一格；
//   4. 半宽卡与紧凑行的播放键仍然打完整的榜单队列（源码护栏在
//      leaderboard_play_feedback_test，这里只验几何与文案）。
//
// 静态榜单通过测试平台提供，不发网络请求；补图链路用桩掉掉。
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/built_in_source_manager.dart';
import 'package:koyze/core/music_source/platform/music_platform.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/widgets/pressable.dart';
import 'package:koyze/core/widgets/root_shell_layout.dart';
import 'package:koyze/core/widgets/song_artwork.dart';
import 'package:koyze/features/leaderboard/presentation/leaderboard_provider.dart';
import 'package:koyze/features/leaderboard/presentation/leaderboard_screen.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/domain/player_service.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StaticLeaderboardPlatform extends MusicPlatform {
  _StaticLeaderboardPlatform(this.id, this.displayName, this.categories);

  @override
  final String id;

  final String displayName;

  @override
  String get name => displayName;

  final List<LeaderboardCategory> categories;

  @override
  Future<List<LeaderboardCategory>> getLeaderboardCategories() async =>
      categories;

  @override
  Future<List<MusicItem>> search(
    String keyword, {
    int page = 1,
    int limit = 20,
  }) async => const [];

  @override
  Future<String?> getLyric(MusicItem music) async => null;

  @override
  MusicItem parseItem(Map<String, dynamic> raw, String source) =>
      throw UnimplementedError();
}

MusicItem _song(String id, String name) => MusicItem(
  id: id,
  name: name,
  singer: '歌手',
  source: 'tx',
  platform: 'tx',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // 布局与分类缓存都从空开始，让页面走 ensureDefaultLayout 的默认路径。
    SharedPreferences.setMockInitialValues({});
    StorageService.resetInstanceForTesting();
  });

  Future<void> pumpLeaderboard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformManagerProvider.overrideWith(
            (ref) => BuiltInSourceManager(
              platforms: [
                _StaticLeaderboardPlatform('tx', '音乐甲', const [
                  LeaderboardCategory(id: 'tx:hero', name: '热歌榜', platform: 'tx'),
                  LeaderboardCategory(id: 'tx:new', name: '新歌榜', platform: 'tx'),
                  LeaderboardCategory(id: 'tx:rise', name: '飙升榜', platform: 'tx'),
                  LeaderboardCategory(id: 'tx:west', name: '欧美榜', platform: 'tx'),
                  LeaderboardCategory(
                    id: 'tx:douyin',
                    name: '抖音热歌榜',
                    platform: 'tx',
                  ),
                ]),
                _StaticLeaderboardPlatform('kw', '音乐乙', const [
                  LeaderboardCategory(
                    id: 'kw:test',
                    name: '酷我测试榜',
                    platform: 'kw',
                  ),
                ]),
              ],
            ),
          ),
          // 只有热歌榜喂歌：主卡的计数、榜首行与拼贴都靠它；其余榜给空，
          // 半宽卡与紧凑行退化成「榜名 + 占位封面」。
          leaderboardSongsProvider.overrideWith((ref, id) async {
            if (id == 'tx:hero') {
              return [
                _song('1', '歌A'),
                _song('2', '歌B'),
                _song('3', '歌C'),
                _song('4', '歌D'),
                _song('5', '歌E'),
              ];
            }
            return const <MusicItem>[];
          }),
          // 拼贴里的 SongArtwork 会走补图链路；测试里不发请求，桩成补不到。
          artworkFillProvider.overrideWithValue(
            ArtworkFill((song) async => null),
          ),
          playerServiceProvider.overrideWithValue(PlayerService()),
          currentMediaItemProvider.overrideWith(
            (ref) => Stream<MediaItem?>.value(null),
          ),
        ],
        child: const RootShellLayout(
          usesSideNavigation: false,
          child: MaterialApp(
            // 语言配置照抄 lib/app.dart：断言用中文文案。
            locale: Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: LeaderboardScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('主卡大、等高长方形副卡并排、紧凑行在后，标签夹在中间', (tester) async {
    await pumpLeaderboard(tester);

    Rect cardOf(String name) {
      final card = find.ancestor(
        of: find.text(name),
        matching: find.byType(Pressable),
      );
      expect(card, findsOneWidget, reason: '$name 应该正好在一行卡片里');
      return tester.getRect(card);
    }

    final hero = cardOf('热歌榜');
    final half1 = cardOf('新歌榜');
    final half2 = cardOf('飙升榜');
    final compact1 = cardOf('欧美榜');
    final compact2 = cardOf('抖音热歌榜');

    // 主卡在最上且比副卡宽；两张副卡同一水平线、左右并排，且高度与主卡一致、
    // 呈宽大于高的长方形，不再喧宾夺主。
    expect(hero.top, lessThan(half1.top));
    expect(hero.width, greaterThan(half1.width));
    expect(half1.top, half2.top);
    expect(half2.left, greaterThan(half1.left));
    expect(half2.left - half1.right, closeTo(10, 0.5));
    expect(half1.height, closeTo(hero.height, 0.5));
    expect(half2.height, closeTo(hero.height, 0.5));
    expect(half1.height, closeTo(kHeroChartCardHeight, 0.5));
    expect(half1.width, greaterThan(half1.height));
    expect(half2.width, greaterThan(half2.height));
    // 紧凑行在半宽卡之后，保持自己那一档的高度。
    expect(compact1.top, greaterThan(half2.bottom));
    expect(compact1.height, closeTo(kSecondaryChartHeight, 0.5));
    expect(compact2.top, greaterThan(compact1.top));

    // 「其他榜单」标签夹在半宽卡与紧凑行之间。
    final label = tester.getRect(find.text('其他榜单'));
    expect(label.top, greaterThan(half2.bottom));
    expect(label.bottom, lessThan(compact1.top));
  });

  testWidgets('榜单很少的平台：第一个当 boss，副卡位用占位补齐', (tester) async {
    await pumpLeaderboard(tester);

    await tester.tap(find.text('音乐乙'));
    await tester.pumpAndSettle();

    // 唯一的榜接过 boss 大卡，而不是掉进紧凑行。
    expect(find.text('酷我测试榜'), findsOneWidget);
    // 两张「更多榜单」占位副卡并排补满主卡区；没有其它榜就不出现分节标签。
    expect(find.text('更多榜单'), findsNWidgets(2));
    expect(find.text('其他榜单'), findsNothing);
    expect(find.text('热歌榜'), findsNothing);

    final boss = tester.getRect(
      find
          .ancestor(
            of: find.text('酷我测试榜'),
            matching: find.byType(Pressable),
          )
          .first,
    );
    final fillers = find.text('更多榜单');
    final left = tester.getRect(
      find
          .ancestor(of: fillers.first, matching: find.byType(Pressable))
          .first,
    );
    final right = tester.getRect(
      find
          .ancestor(of: fillers.last, matching: find.byType(Pressable))
          .first,
    );
    expect(left.top, right.top);
    expect(right.left, greaterThan(left.left));
    // 占位卡与真副卡同版式：同样是与主卡等高的长方形。
    expect(left.height, closeTo(boss.height, 0.5));
    expect(left.height, closeTo(kHeroChartCardHeight, 0.5));
    expect(left.width, greaterThan(left.height));
    expect(boss.width, greaterThan(left.width));
  });

  testWidgets('主卡的计数与榜首行随歌曲落地，拼贴三格', (tester) async {
    await pumpLeaderboard(tester);

    expect(find.text('5 首'), findsOneWidget);
    expect(find.text('1 歌A   2 歌B   3 歌C'), findsOneWidget);

    final hero = find
        .ancestor(
          of: find.text('热歌榜'),
          matching: find.byType(Pressable),
        )
        .first;
    expect(
      find.descendant(of: hero, matching: find.byType(SongArtwork)),
      findsNWidgets(3),
      reason: '榜首三首各出一格拼贴',
    );
    // 紧凑行只列前两首。
    expect(find.text('1 歌A'), findsNothing);
  });
}
