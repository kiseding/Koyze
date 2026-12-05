import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/stats/data/play_history_store.dart';
import 'package:koyze/features/stats/presentation/play_history_provider.dart';
import 'package:koyze/features/stats/presentation/stats_screen.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('歌曲排行把播放次数放在歌曲行右侧', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = PlayHistoryStore(() async => throw StateError('unused'))
      ..record(
        songId: 'song-1',
        songTitle: '测试歌曲',
        artistName: '测试歌手',
        albumTitle: '测试专辑',
        source: 'tx',
        startedAt: DateTime.now(),
        listenedSec: 45,
      );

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

    final title = find.text('测试歌曲');
    final artist = find.text('测试歌手');
    final count = find.text('1次');
    expect(title, findsOneWidget);
    expect(artist, findsOneWidget);
    expect(count, findsOneWidget);
    expect(
      tester.getTopLeft(count).dx,
      greaterThan(tester.getTopLeft(title).dx),
    );
    expect(find.text('测试歌手 · 1次'), findsNothing);

    store.dispose();
  });

  testWidgets('有数据时显示生成听歌海报入口', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = PlayHistoryStore(() async => throw StateError('unused'))
      ..record(
        songId: 'song-1',
        songTitle: '测试歌曲',
        artistName: '测试歌手',
        albumTitle: '测试专辑',
        source: 'tx',
        startedAt: DateTime.now(),
        listenedSec: 45,
      );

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

    expect(find.byTooltip('生成听歌海报'), findsOneWidget);
    // 时段分布卡片：有播放数据时应渲染出来。
    expect(find.text('一天中的收听分布'), findsOneWidget);

    store.dispose();
  });

  testWidgets('底部安全区不再留下空白带，内容画到屏幕下缘', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = PlayHistoryStore(() async => throw StateError('unused'))
      ..record(
        songId: 'song-1',
        songTitle: '测试歌曲',
        artistName: '测试歌手',
        albumTitle: '测试专辑',
        source: 'tx',
        startedAt: DateTime.now(),
        listenedSec: 45,
      );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playHistoryStoreProvider.overrideWithValue(store)],
        child: const MediaQuery(
          // 模拟有 home indicator 的 iPhone：底部 34pt 安全区。
          data: MediaQueryData(
            size: Size(420, 900),
            padding: EdgeInsets.only(top: 44, bottom: 34),
          ),
          child: MaterialApp(
            locale: Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StatsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final list = find.byType(ListView);
    final box = tester.renderObject<RenderBox>(list);
    expect(
      box.localToGlobal(Offset.zero).dy + box.size.height,
      900,
      reason: '列表应覆盖到屏幕下缘，SafeArea 不裁底部',
    );
    final padding = tester.widget<ListView>(list).padding! as EdgeInsets;
    expect(
      padding.bottom,
      58,
      reason: '尾部留白 = 24 + 34pt 安全区，最后一格不被 home indicator 压住',
    );
    final safeArea = find.ancestor(
      of: list,
      matching: find.byType(SafeArea),
    );
    expect(tester.widget<SafeArea>(safeArea.first).bottom, isFalse);

    store.dispose();
  });

  testWidgets('空态图标在有底部安全区时仍居中', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = PlayHistoryStore(() async => throw StateError('unused'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [playHistoryStoreProvider.overrideWithValue(store)],
        child: const MediaQuery(
          data: MediaQueryData(
            size: Size(420, 900),
            padding: EdgeInsets.only(top: 44, bottom: 34),
          ),
          child: MaterialApp(
            locale: Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StatsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 空态整个 Column 中心应为屏幕中心（450），而不是 SafeArea 裁出的
    // 866 的中心（433）。
    final column = find.ancestor(
      of: find.byIcon(Icons.bar_chart),
      matching: find.byType(Column),
    );
    final box = tester.renderObject<RenderBox>(column.first);
    final center = box.localToGlobal(Offset.zero).dy + box.size.height / 2;
    expect(center, closeTo(450, 2));

    store.dispose();
  });

  testWidgets('无播放数据时不显示海报入口', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = PlayHistoryStore(() async => throw StateError('unused'));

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

    expect(find.byTooltip('生成听歌海报'), findsNothing);
    store.dispose();
  });
}
