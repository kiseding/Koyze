import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/music_platform.dart';
import 'package:koyze/features/leaderboard/presentation/leaderboard_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 导入确认弹窗里拖过的平台顺序，必须一路传到榜单页：布局里的平台块
/// 按分类（即 `PlatformManager`）的顺序换位，而不是永远停在第一次建布局
/// 时的顺序。否则用户重排了导入平台，榜单胶囊还是老样子。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  LeaderboardCategory category(String platform, String id) =>
      LeaderboardCategory(id: '$platform:$id', name: id, platform: platform);

  List<String> platformOrder(LeaderboardLayoutNotifier notifier) => [
    for (final item in notifier.value)
      if (item.isPlatform) item.platformId!,
  ];

  test('已有布局的平台块按分类顺序换位，块内榜单与显隐保持不变', () async {
    final notifier = LeaderboardLayoutNotifier();
    addTearDown(notifier.dispose);

    await notifier.applyRemoteLayout(const [
      LeaderboardLayoutItem(key: 'platform:tx', hidden: false),
      LeaderboardLayoutItem(key: 'category:tx:26', hidden: true),
      LeaderboardLayoutItem(key: 'platform:kw', hidden: false),
      LeaderboardLayoutItem(key: 'category:kw:test', hidden: false),
    ]);
    expect(platformOrder(notifier), ['tx', 'kw']);

    // 分类顺序变成 kw 在前（用户在导入弹窗里把酷我拖到了前面）。
    notifier.ensureDefaultLayout([category('kw', 'test'), category('tx', '26')]);

    expect(platformOrder(notifier), ['kw', 'tx']);
    // 块一起搬：每个榜单仍跟在自己的平台头后面，隐藏状态没丢。
    expect(notifier.value.map((item) => item.key).toList(), [
      'platform:kw',
      'category:kw:test',
      'platform:tx',
      'category:tx:26',
    ]);
    expect(
      notifier.value
          .firstWhere((item) => item.key == 'category:tx:26')
          .hidden,
      isTrue,
    );
  });

  test('顺序没变时不重复发布（避免每次刷新都重写存储）', () async {
    final notifier = LeaderboardLayoutNotifier();
    addTearDown(notifier.dispose);

    await notifier.applyRemoteLayout(const [
      LeaderboardLayoutItem(key: 'platform:kw', hidden: false),
      LeaderboardLayoutItem(key: 'category:kw:test', hidden: false),
      LeaderboardLayoutItem(key: 'platform:tx', hidden: false),
      LeaderboardLayoutItem(key: 'category:tx:26', hidden: false),
    ]);
    final before = notifier.value;

    notifier.ensureDefaultLayout([category('kw', 'test'), category('tx', '26')]);

    expect(identical(notifier.value, before), isTrue);
  });
}
