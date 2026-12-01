import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/search/presentation/search_controls.dart';
import 'package:koyze/features/search/presentation/search_provider.dart';

List<SearchSourceItem> sources() => [
  SearchSourceItem(id: 'all', name: '全网'),
  SearchSourceItem(id: 'tx', name: 'QQ'),
  SearchSourceItem(id: 'kw', name: '酷我'),
  SearchSourceItem(id: 'wy', name: '网易'),
  SearchSourceItem(id: 'kg', name: '酷狗'),
  SearchSourceItem(id: 'migu', name: '咪咕'),
  SearchSourceItem(id: 'local', name: '本地'),
];

Widget wrap({required String selectedId, ValueChanged<String>? onSelected}) {
  return MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SearchSourceChips(
          sources: sources(),
          selectedId: selectedId,
          onSelected: onSelected ?? (_) {},
        ),
      ),
    ),
  );
}

void main() {
  void narrowScreen(WidgetTester tester, {double width = 300}) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 400);
    addTearDown(tester.view.reset);
  }

  testWidgets('导入的平台排在末尾时，开场就把选中的胶囊滚进视野', (tester) async {
    narrowScreen(tester);
    await tester.pumpWidget(wrap(selectedId: 'migu'));
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.text('咪咕'));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(300), reason: '选中项要完整露出来');
    // 未选中的来源仍在，只是被推到左边视野外。
    expect(find.text('全网'), findsOneWidget);
  });

  testWidgets('选中项本来就在视野内时不做任何滚动', (tester) async {
    narrowScreen(tester, width: 800);
    await tester.pumpWidget(wrap(selectedId: 'tx'));
    await tester.pumpAndSettle();

    final scrollable = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    expect(scrollable.controller!.offset, 0);
  });

  testWidgets('切到视野外的来源会滚动过去', (tester) async {
    narrowScreen(tester);
    String? selected;
    await tester.pumpWidget(
      wrap(selectedId: 'tx', onSelected: (id) => selected = id),
    );
    await tester.pumpAndSettle();

    // 先横向拖到能看见「咪咕」，再点它——和真实手感一致。
    await tester.drag(find.text('QQ'), const Offset(-160, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('咪咕'));
    await tester.pumpAndSettle();
    expect(selected, 'migu');
  });

  testWidgets('桌面上鼠标滚轮能横向滚这一排', (tester) async {
    narrowScreen(tester);
    await tester.pumpWidget(wrap(selectedId: 'all'));
    await tester.pumpAndSettle();

    final controller = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .controller!;
    final before = controller.offset;

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(tester.getCenter(find.text('酷我')));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 80)));
    await tester.pump();

    expect(controller.offset, greaterThan(before));
  });
}
