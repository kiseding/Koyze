import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/download/domain/download_task.dart';
import 'package:koyze/features/download/presentation/download_provider.dart';
import 'package:koyze/features/download/presentation/download_screen.dart';
import '../../../support/source_text.dart';

void main() {
  testWidgets('下载任务与汇总一起滚过标题栏背面', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 700);
    tester.view.padding = const FakeViewPadding(top: 59);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadTasksProvider.overrideWithValue([
            for (var index = 0; index < 24; index++)
              DownloadTask(
                id: '$index',
                musicId: '$index',
                name: 'Track $index',
                singer: 'Artist',
                createdAt: DateTime.utc(2026),
              ),
          ]),
        ],
        child: const MaterialApp(home: DownloadScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = find.byType(CustomScrollView);
    final task = find.text('Track 0');
    final barBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    expect(tester.getTopLeft(scroll).dy, 0);
    expect(tester.getTopLeft(task).dy, greaterThan(barBottom));

    final offsetForTask = tester.getTopLeft(task).dy - barBottom + 16;
    tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .jumpTo(offsetForTask);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(task).dy, closeTo(barBottom - 16, 0.1));
  });

  test('download screen offers clear-failed action', () {
    final source = File(
      'lib/features/download/presentation/download_screen.dart',
    ).readAsStringSync();

    expect(source, contains("value == 'clear_failed'"));
    expect(source, contains('clearFailedTasks'));
    expect(readSource('lib/l10n/app_zh.arb'), contains('清理失败任务'));
    expect(source, contains('DownloadStatus.failed'));
  });

  test('completed cleanup explicitly confirms audio file deletion', () {
    final source = File(
      'lib/features/download/presentation/download_screen.dart',
    ).readAsStringSync();

    expect(source, contains('deleteFinishedBody'));
    final strings = readSource('lib/l10n/app_zh.arb');
    expect(strings, contains('删除已完成下载'));
    expect(strings, contains('记录及其音频文件'));
    expect(strings, contains('此操作不可撤销'));
  });
}
