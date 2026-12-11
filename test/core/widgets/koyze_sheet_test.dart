import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/theme/app_tokens.dart';
import 'package:koyze/core/widgets/koyze_modal.dart';
import 'package:koyze/core/widgets/koyze_sheet.dart';

/// 弹层不应该贴边：贴边的面板看起来像一次页面跳转，而不是浮在当前页上。
/// 这里直接量面板的屏幕矩形，避免以后有人调 constraints 时又把它铺满。
Future<Rect> _openSheetAndMeasure(
  WidgetTester tester,
  Size size, {
  bool frosted = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () {
            showKoyzeSheet<void>(
              context: context,
              backgroundColor: frosted ? null : Colors.transparent,
              builder: (_) =>
                  const SizedBox(key: ValueKey('sheet-body'), height: 200),
            );
          },
          child: const Text('open-sheet'),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open-sheet'));
  await tester.pumpAndSettle();
  return tester.getRect(find.byKey(const ValueKey('sheet-body')));
}

void main() {
  testWidgets('sheet max height stays below the status bar', (tester) async {
    late double height;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(393, 852),
          padding: EdgeInsets.only(top: 59, bottom: 34),
          viewPadding: EdgeInsets.only(top: 59, bottom: 34),
        ),
        child: Builder(
          builder: (context) {
            height = koyzeSheetMaxHeight(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(height, 852 - 59 - 16);
  });

  testWidgets('sheet stays above the shell mini player', (tester) async {
    var sheetTaps = 0;
    var miniTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            Navigator(
              onGenerateRoute: (settings) {
                return MaterialPageRoute<void>(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () {
                        showKoyzeSheet<void>(
                          context: context,
                          builder: (_) => SizedBox(
                            height: 240,
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: TextButton(
                                onPressed: () => sheetTaps++,
                                child: const Text('sheet-bottom'),
                              ),
                            ),
                          ),
                        );
                      },
                      child: const Text('open-sheet'),
                    ),
                  ),
                );
              },
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                height: 66,
                width: double.infinity,
                child: TextButton(
                  onPressed: () => miniTaps++,
                  child: const Text('mini-player'),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('open-sheet'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('sheet-bottom'));
    expect(sheetTaps, 1);
    expect(miniTaps, 0);
  });

  testWidgets('landscape option sheet scrolls instead of overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(852, 393);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showKoyzeSheet<void>(
                context: context,
                builder: (_) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 8; i++)
                      SizedBox(
                        height: 56,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text('option-$i'),
                        ),
                      ),
                  ],
                ),
              );
            },
            child: const Text('open-sheet'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-sheet'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('option-0'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('option-7'),
      80,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('option-7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sheet keeps a gap on both sides and below', (tester) async {
    const size = Size(390, 844);
    final rect = await _openSheetAndMeasure(tester, size);

    expect(rect.left, 12);
    expect(size.width - rect.right, 12);
    // 底部也留一条：只缩左右会让面板像被三条边夹住，四角都看不见圆角。
    expect(size.height - rect.bottom, 10);
  });

  testWidgets('sheet stops growing on wide screens', (tester) async {
    const size = Size(1024, 768);
    final rect = await _openSheetAndMeasure(tester, size);

    expect(rect.width, 640);
    expect(rect.left, (size.width - 640) / 2);
  });

  testWidgets('self-drawn sheet panels share the floating gap', (tester) async {
    // 播放队列这类自己画面板的弹层走 frosted: false，
    // 它们也必须拿到同样的左右离屏，否则一个弹层家族里两种边距。
    const size = Size(390, 844);
    final rect = await _openSheetAndMeasure(tester, size, frosted: false);

    expect(rect.left, 12);
    expect(size.width - rect.right, 12);
  });

  testWidgets('dialog panel never spans the viewport', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showKoyzeDialog<void>(
                context: context,
                builder: (_) => KoyzeDialog(
                  title: const Text('删除播放列表？'),
                  content: const Text('这个操作无法撤销。'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                  ],
                ),
              );
            },
            child: const Text('open-dialog'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-dialog'));
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byType(GlassSurface).first);
    expect(rect.left, greaterThanOrEqualTo(28));
    expect(390 - rect.right, greaterThanOrEqualTo(28));
  });

  Future<void> openDragSheet(
    WidgetTester tester,
    Widget body, {
    bool isScrollControlled = false,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKoyzeSheet<void>(
              context: context,
              isScrollControlled: isScrollControlled,
              builder: (_) => body,
            ),
            child: const Text('open-sheet'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-sheet'));
    await tester.pumpAndSettle();
  }

  Future<void> dragDown(WidgetTester tester, Finder start) async {
    final gesture = await tester.startGesture(tester.getCenter(start));
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('title action hugs the title instead of the right edge', (
    tester,
  ) async {
    // 播放列表的「心动模式」跟着标题走：标题短的时候也不能被推到面板最右，
    // 最右边那颗位置永远留给关闭键。
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KoyzeSheetTitle(
            title: '播放列表 (3)',
            titleAction: const SizedBox(
              key: ValueKey('title-action'),
              width: 40,
              height: 24,
            ),
            onClose: () {},
          ),
        ),
      ),
    );

    final titleRect = tester.getRect(find.text('播放列表 (3)'));
    final actionRect = tester.getRect(
      find.byKey(const ValueKey('title-action')),
    );
    final closeRect = tester.getRect(find.byIcon(Icons.close_rounded));

    expect(actionRect.left - titleRect.right, lessThan(20));
    expect(closeRect.left, greaterThan(actionRect.right));
  });

  testWidgets('dragging a plain area pulls the sheet down and closes it', (
    tester,
  ) async {
    await openDragSheet(
      tester,
      const SizedBox(key: ValueKey('sheet-body'), height: 200),
    );

    await dragDown(tester, find.byKey(const ValueKey('sheet-body')));

    expect(find.byKey(const ValueKey('sheet-body')), findsNothing);
  });

  testWidgets('scrolling a list scrolls the list, not the sheet', (
    tester,
  ) async {
    await openDragSheet(
      tester,
      ListView(
        children: [
          for (var i = 0; i < 40; i++)
            SizedBox(height: 44, child: Center(child: Text('row-$i'))),
        ],
      ),
      isScrollControlled: true,
    );

    await tester.drag(find.text('row-6'), const Offset(0, -200));
    await tester.pumpAndSettle();

    expect(find.text('row-0'), findsNothing);
    expect(find.text('row-6'), findsOneWidget);
  });

  testWidgets('dragging a list at its top also closes the sheet', (
    tester,
  ) async {
    // 系统弹层自带的拖拽会被列表抢走，按在行上只能滚列表，面板不动。
    await openDragSheet(
      tester,
      ListView(
        children: [
          for (var i = 0; i < 40; i++)
            SizedBox(height: 44, child: Center(child: Text('row-$i'))),
        ],
      ),
      isScrollControlled: true,
    );

    await dragDown(tester, find.text('row-1'));

    expect(find.text('row-1'), findsNothing);
  });

  Widget tallList({int rows = 8}) => ListView(
    children: [
      for (var i = 0; i < rows; i++)
        SizedBox(height: 44, child: Center(child: Text('row-$i'))),
    ],
  );

  testWidgets('iOS drag moves the panel, not just the list contents', (
    tester,
  ) async {
    // iOS 的 BouncingScrollPhysics 会让列表自己先拉长一段，面板再跟着走：
    // 同一段手指位移被消费两次，松手时列表还要用弹簧缩回去，那就是"弹簧"。
    await openDragSheet(
      tester,
      tallList(),
      isScrollControlled: true,
      platform: TargetPlatform.iOS,
    );

    double panelTop() => tester.getTopLeft(find.byType(GlassSurface).first).dy;
    double rowTop() => tester.getTopLeft(find.text('row-1')).dy;

    final startPanel = panelTop();
    final startRow = rowTop();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('row-1')),
    );
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }

    final panelMoved = panelTop() - startPanel;
    final rowMoved = rowTop() - startRow;
    expect(panelMoved, greaterThan(50));
    // 内容相对面板不能再自己跑一段（留半像素给取整误差）。
    expect((rowMoved - panelMoved).abs(), lessThan(1.0));

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('releasing a short drag settles back without a spring', (
    tester,
  ) async {
    await openDragSheet(
      tester,
      tallList(),
      isScrollControlled: true,
      platform: TargetPlatform.iOS,
    );

    double panelTop() => tester.getTopLeft(find.byType(GlassSurface).first).dy;
    final home = panelTop();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('row-1')),
    );
    for (var i = 0; i < 4; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final released = panelTop();
    await gesture.up();

    // 松手后前两帧就得走出去：之前控制器没有监听者，面板会原地停满整个
    // 时长再一帧跳到终点，看着就是"卡在松手处"。
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(panelTop(), lessThan(released - 8));

    // 归位过程中不能越过原位（过冲之后再弹回来就是肉眼可见的弹簧）。
    var minTop = panelTop();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (panelTop() < minTop) minTop = panelTop();
    }
    expect(minTop, greaterThanOrEqualTo(home - 0.5));

    await tester.pumpAndSettle();
    expect(panelTop(), closeTo(home, 0.5));
  });

  testWidgets('dialog uses faster reverse transition duration than entrance', (
    tester,
  ) async {
    ModalRoute<dynamic>? pushedRoute;
    final observer = _CaptureRouteObserver((route) => pushedRoute = route);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKoyzeDialog<void>(
              context: context,
              builder: (_) => const KoyzeDialog(title: Text('Confirm')),
            ),
            child: const Text('open-dialog'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open-dialog'));
    await tester.pumpAndSettle();

    expect(pushedRoute, isA<TransitionRoute<dynamic>>());
    final route = pushedRoute! as TransitionRoute<dynamic>;
    expect(
      route.reverseTransitionDuration,
      lessThan(route.transitionDuration),
    );
    expect(route.reverseTransitionDuration, const Duration(milliseconds: 180));
  });
}

class _CaptureRouteObserver extends NavigatorObserver {
  _CaptureRouteObserver(this.onPush);

  final ValueChanged<ModalRoute<dynamic>> onPush;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is ModalRoute<dynamic>) onPush(route);
    super.didPush(route, previousRoute);
  }
}
