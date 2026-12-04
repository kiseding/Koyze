// 分类与布局都用固定数据覆写，不依赖网络与磁盘。
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/music_platform.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/widgets/fx_switch.dart';
import 'package:koyze/core/widgets/gradient_bar_backgrounds.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/features/leaderboard/presentation/leaderboard_provider.dart';
import 'package:koyze/features/leaderboard/presentation/leaderboard_settings_screen.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StaticCategories extends LeaderboardCategoriesNotifier {
  _StaticCategories(this.categories);

  final List<LeaderboardCategory> categories;

  @override
  AsyncValue<List<LeaderboardCategory>> build() => AsyncValue.data(categories);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const categories = <LeaderboardCategory>[
    LeaderboardCategory(id: 'tx:1', name: '热歌榜', platform: 'tx'),
    LeaderboardCategory(id: 'tx:2', name: '新歌榜', platform: 'tx'),
    LeaderboardCategory(id: 'kw:1', name: '酷我飙升榜', platform: 'kw'),
  ];

  Future<ProviderContainer> pumpSettings(
    WidgetTester tester, {
    Widget home = const Scaffold(
      body: SizedBox(height: 540, child: LeaderboardSettingsSheet()),
    ),
    List<LeaderboardCategory> extraCategories = const [],
    Key? frameKey,
  }) async {
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [
        leaderboardCategoriesProvider.overrideWith(
          () => _StaticCategories([...categories, ...extraCategories]),
        ),
        leaderboardLayoutProvider.overrideWith(
          () => LeaderboardLayoutNotifier(storage: () async => storage),
        ),
        // 平台名只来自平台配置：这里模拟用户导入的两家，名字随配置走。
        platformDisplayNamesProvider.overrideWithValue(const {
          'tx': '音乐甲',
          'kw': '音乐乙',
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (_, child) => RepaintBoundary(key: frameKey, child: child),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('手机宽度下标题行与平台卡不溢出', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpSettings(tester);

    // RenderFlex overflow 会被测试框架记成异常；这里显式收一次。
    expect(tester.takeException(), isNull);
  });

  testWidgets('进弹窗只显示第一个平台的榜单', (tester) async {
    await pumpSettings(tester);

    // 平台名在标签和平台卡上各出现一次。
    expect(find.text('音乐甲'), findsNWidgets(2));
    expect(find.text('音乐乙'), findsOneWidget);
    expect(find.text('热歌榜'), findsOneWidget);
    expect(find.text('新歌榜'), findsOneWidget);
    expect(find.text('酷我飙升榜'), findsNothing);
  });

  testWidgets('点平台标签切换该平台的榜单', (tester) async {
    await pumpSettings(tester);

    await tester.tap(find.text('音乐乙'));
    await tester.pumpAndSettle();

    expect(find.text('酷我飙升榜'), findsOneWidget);
    expect(find.text('热歌榜'), findsNothing);
    expect(find.text('音乐乙'), findsNWidgets(2));
  });

  testWidgets('平台标签直接显示名称，不带品牌色圆点', (tester) async {
    await pumpSettings(tester);

    final tab = find.byKey(const ValueKey('settings-platform-tab-tx'));
    expect(tab, findsOneWidget);
    final row = tester.widget<Row>(
      find.descendant(of: tab, matching: find.byType(Row)),
    );
    expect(row.children.first, isA<Text>());
    expect(
      find.descendant(of: tab, matching: find.text('音乐甲')),
      findsOneWidget,
    );
  });

  testWidgets('点榜单行把 hidden 写回布局', (tester) async {
    final container = await pumpSettings(tester);

    await tester.tap(find.text('新歌榜'));
    await tester.pumpAndSettle();

    final layout = container.read(leaderboardLayoutProvider);
    final item = layout.firstWhere((entry) => entry.key == 'category:tx:2');
    expect(item.hidden, isTrue);
    // 另一个榜不受影响。
    expect(
      layout.firstWhere((entry) => entry.key == 'category:tx:1').hidden,
      isFalse,
    );
  });

  testWidgets('关掉平台会连同其下所有榜单一起隐藏', (tester) async {
    final container = await pumpSettings(tester);

    await tester.tap(find.byType(FxSwitch));
    await tester.pumpAndSettle();

    final layout = container.read(leaderboardLayoutProvider);
    final hidden = {
      for (final item in layout)
        if (item.hidden) item.key,
    };
    expect(hidden, contains('platform:tx'));
    expect(hidden, contains('category:tx:1'));
    expect(hidden, contains('category:tx:2'));
    // 其他平台不受影响。
    expect(hidden, isNot(contains('platform:kw')));
  });

  testWidgets('独立页内容滚过共享标题栏，平台标签仍固定可点', (tester) async {
    const topInset = 59.0;
    const frameKey = ValueKey('leaderboard-settings-frame');
    tester.view.physicalSize = const Size(390, 500);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(top: topInset);
    tester.view.viewPadding = const FakeViewPadding(top: topInset);
    addTearDown(tester.view.reset);

    final oldOpacity = GlassEffectConfig.surfaceOpacity;
    final oldBlur = GlassEffectConfig.surfaceBlur;
    final oldLiquidGlass = GlassEffectConfig.liquidGlassPreferred;
    GlassEffectConfig.setSurfaceOpacity(0);
    GlassEffectConfig.setSurfaceBlur(0);
    GlassEffectConfig.setLiquidGlass(false);
    addTearDown(() {
      GlassEffectConfig.setSurfaceOpacity(oldOpacity);
      GlassEffectConfig.setSurfaceBlur(oldBlur);
      GlassEffectConfig.setLiquidGlass(oldLiquidGlass);
    });

    final container = await pumpSettings(
      tester,
      home: const LeaderboardSettingsScreen(),
      frameKey: frameKey,
      extraCategories: List.generate(
        16,
        (index) => LeaderboardCategory(
          id: 'tx:extra-$index',
          name: '其他榜单 $index',
          platform: 'tx',
        ),
      ),
    );

    final appBar = find.byType(KoyzePageAppBar);
    final barBottom = tester.getBottomLeft(appBar).dy;
    final tab = find.byKey(const ValueKey('settings-platform-tab-kw'));
    final card = find
        .ancestor(of: find.byType(FxSwitch), matching: find.byType(Container))
        .first;
    expect(barBottom, topInset + koyzeToolbarHeight);
    expect(tester.getTopLeft(find.byType(CustomScrollView)).dy, 0);
    expect(tester.getTopLeft(tab).dy, barBottom + 6);
    expect(tester.getTopLeft(card).dy, barBottom + 54);

    final frame = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(frameKey),
    );
    final regions = [
      const Rect.fromLTWH(32, 25, 38, 31),
      const Rect.fromLTWH(32, 65, 38, 31),
      Rect.fromLTWH(16, barBottom + 1, 358, 52),
    ];
    Future<List<List<int>>> samplePixels() async {
      return (await tester.runAsync(() async {
        final image = await frame.toImage();
        try {
          final pixels = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          return [
            for (final region in regions)
              [
                for (var y = region.top.toInt(); y < region.bottom; y++)
                  for (var x = region.left.toInt(); x < region.right; x++)
                    pixels.getUint32((y * image.width + x) * 4),
              ],
          ];
        } finally {
          image.dispose();
        }
      }))!;
    }

    final before = await samplePixels();
    final position = Scrollable.of(tester.element(card)).position;
    position.jumpTo(145);
    await tester.pumpAndSettle();

    expect(tester.getBottomLeft(appBar).dy, barBottom);
    expect(tester.getTopLeft(tab).dy, barBottom + 6);
    expect(tester.getTopLeft(card).dy, lessThan(topInset));
    final after = await samplePixels();
    for (final (region, name) in ['状态栏', '工具栏'].indexed) {
      final changed = Iterable<int>.generate(
        after[region].length,
      ).where((index) => after[region][index] != before[region][index]).length;
      expect(changed, greaterThan(20), reason: '$name 应显示滚入后方的内容');
    }
    expect(after[2], before[2], reason: '平台条应完整遮住后方滚过的内容');

    final chart = find.text('热歌榜');
    final coveredY = tester.getCenter(chart).dy;
    expect(coveredY, inExclusiveRange(barBottom, barBottom + 54));
    final layout = container.read(leaderboardLayoutProvider);
    await tester.tapAt(Offset(300, coveredY));
    await tester.pumpAndSettle();
    expect(container.read(leaderboardLayoutProvider), same(layout));

    // 直接命中视口，单独验证透明占位不会截下滑过标题栏的榜单行。
    final toolbarY = topInset + 25;
    position.jumpTo(position.pixels + coveredY - toolbarY);
    await tester.pumpAndSettle();
    final viewport = tester.renderObject<RenderViewport>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Viewport && widget.axisDirection == AxisDirection.down,
      ),
    );
    final result = BoxHitTestResult();
    final chartCenter = tester.getCenter(chart);
    expect(chartCenter.dy, closeTo(toolbarY, 0.01));
    expect(
      viewport.hitTest(result, position: viewport.globalToLocal(chartCenter)),
      isTrue,
    );
    expect(
      result.path.map((entry) => entry.target),
      contains(tester.renderObject(chart)),
    );

    await tester.tap(tab);
    await tester.pumpAndSettle();
    expect(find.text('酷我飙升榜'), findsOneWidget);
    expect(tester.getTopLeft(card).dy, barBottom + 54);
  });
}
