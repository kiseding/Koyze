import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/koyze_swipe_action_tile.dart';

void main() {
  testWidgets('swiping left reveals remove button and tapping triggers action', (
    tester,
  ) async {
    var removed = 0;
    var tapped = 0;
    final controller = KoyzeSwipeController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 76,
            child: KoyzeSwipeActionTile(
              itemKey: 'row-1',
              controller: controller,
              actionLabel: 'Remove',
              onAction: () => removed++,
              child: ListTile(
                title: const Text('Midnight Rain'),
                onTap: () => tapped++,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Remove'), findsNothing);

    await tester.drag(find.text('Midnight Rain'), const Offset(-120, 0));
    await tester.pumpAndSettle();

    expect(find.text('Remove'), findsOneWidget);
    expect(controller.openKey, 'row-1');

    // Tapping the revealed card closes it instead of invoking the underlying onTap.
    await tester.tap(find.text('Midnight Rain'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(tapped, 0);
    expect(find.text('Remove'), findsNothing);

    // Swipe open again and tap Remove.
    await tester.drag(find.text('Midnight Rain'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(removed, 1);
    expect(find.text('Remove'), findsNothing);
  });

  testWidgets('opening a second row closes the first via shared controller', (
    tester,
  ) async {
    final controller = KoyzeSwipeController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                height: 76,
                child: KoyzeSwipeActionTile(
                  itemKey: 'row-1',
                  controller: controller,
                  actionLabel: 'Remove 1',
                  onAction: () {},
                  child: const ListTile(title: Text('Song 1')),
                ),
              ),
              SizedBox(
                height: 76,
                child: KoyzeSwipeActionTile(
                  itemKey: 'row-2',
                  controller: controller,
                  actionLabel: 'Remove 2',
                  onAction: () {},
                  child: const ListTile(title: Text('Song 2')),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.drag(find.text('Song 1'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.text('Remove 1'), findsOneWidget);

    await tester.drag(find.text('Song 2'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.text('Remove 1'), findsNothing);
    expect(find.text('Remove 2'), findsOneWidget);
    expect(controller.openKey, 'row-2');
  });

  testWidgets('disabled swipe tile does not reveal action on horizontal drag', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 76,
            child: KoyzeSwipeActionTile(
              itemKey: 'row-disabled',
              enabled: false,
              actionLabel: 'Remove',
              onAction: () {},
              child: const ListTile(title: Text('Locked Song')),
            ),
          ),
        ),
      ),
    );

    await tester.drag(find.text('Locked Song'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.text('Remove'), findsNothing);
  });
}
