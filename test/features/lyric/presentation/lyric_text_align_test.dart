import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/lyric/presentation/lyric_preview.dart';
import 'package:koyze/features/lyric/presentation/lyric_text_align.dart';
import 'package:koyze/features/settings/presentation/settings_notifiers.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';

Future<StorageService> _freshStorage() async {
  final prefs = await SharedPreferences.getInstance();
  return StorageService.forTesting(prefs);
}

void main() {
  group('水平对齐映射', () {
    test('索引映射到 TextAlign，越界退回靠左', () {
      expect(lyricTextAlignOf(LyricTextAlignNotifier.left), TextAlign.left);
      expect(lyricTextAlignOf(LyricTextAlignNotifier.center), TextAlign.center);
      expect(lyricTextAlignOf(LyricTextAlignNotifier.right), TextAlign.right);
      expect(lyricTextAlignOf(-1), TextAlign.left);
      expect(lyricTextAlignOf(99), TextAlign.left);
    });

    test('逐字歌词 Wrap 用等价的 start/center/end', () {
      expect(lyricWrapAlignmentOf(0), WrapAlignment.start);
      expect(lyricWrapAlignmentOf(1), WrapAlignment.center);
      expect(lyricWrapAlignmentOf(2), WrapAlignment.end);
      expect(lyricWrapAlignmentOf(99), WrapAlignment.start);
    });

    test('默认靠左，不是居中', () {
      final notifier = LyricTextAlignNotifier(storage: _freshStorage);
      expect(notifier.value, LyricTextAlignNotifier.left);
      expect(lyricTextAlignOf(notifier.value), TextAlign.left);
    });
  });

  group('持久化', () {
    test('缺键时保持默认靠左', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = LyricTextAlignNotifier(storage: _freshStorage);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifier.value, 0);
    });

    test('读取已存的值', () async {
      SharedPreferences.setMockInitialValues({
        LyricTextAlignNotifier.storageKey: 2,
      });
      final notifier = LyricTextAlignNotifier(storage: _freshStorage);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifier.value, 2);
    });

    test('存储里的越界值收敛到合法范围', () async {
      SharedPreferences.setMockInitialValues({
        LyricTextAlignNotifier.storageKey: 99,
      });
      final notifier = LyricTextAlignNotifier(storage: _freshStorage);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifier.value, 2);
    });

    test('setAlign 写回存储并拒绝越界', () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = LyricTextAlignNotifier(storage: _freshStorage);
      notifier.setAlign(1);
      expect(notifier.value, 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(LyricTextAlignNotifier.storageKey), 1);

      notifier.setAlign(99);
      expect(notifier.value, 2);
      notifier.setAlign(-5);
      expect(notifier.value, 0);
    });
  });

  testWidgets('Provider 默认值靠左，可被改写', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(lyricTextAlignProvider), 0);
    container.read(lyricTextAlignProvider.notifier).setAlign(2);
    expect(container.read(lyricTextAlignProvider), 2);
  });

  // 这一条抓的是真机上「切换了没效果」的根因：Column 默认 center 给子项
  // loose 约束，Text 按内容收缩，textAlign 没有任何富余宽度可用。只断言
  // textAlign 属性值会漏掉它，必须量实际拿到的宽度。
  testWidgets('预览的 Text 拿到满宽约束，对齐切换才真的看得见', (tester) async {
    Future<double> lineWidthAt(int align) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 320,
            child: LyricPreview(
              scale: 1,
              blur: 0,
              showTranslation: false,
              textAlign: align,
            ),
          ),
        ),
      );
      await tester.pump();
      final para = tester.renderObject<RenderParagraph>(find.text('夜に駆ける'));
      expect(para.textAlign, lyricTextAlignOf(align));
      return para.size.width;
    }

    final widths = <double>[
      await lineWidthAt(0),
      await lineWidthAt(1),
      await lineWidthAt(2),
    ];
    // 320 宽减去预览两侧各 24 的 gutter，Text 应该拿到约 272 的 tight 宽度。
    // 如果 Column 退回 center，Text 会按「夜に駆ける」的自然宽度收缩到
    // 100 出头，三种对齐看起来一模一样。
    for (final width in widths) {
      expect(
        width,
        greaterThan(240),
        reason: 'Text 被压成内容宽度（$width），textAlign 不会有任何可见效果',
      );
    }
  });

  test('播放页歌词行的 Column 也必须 stretch', () {
    // lyric_view 需要一整套播放状态，widget 测试搭不起来的成本太高；
    // 这里用源码断言兜底，确保主视图不会退回「Text 按内容收缩」的布局。
    final source = File(
      'lib/features/lyric/presentation/lyric_view.dart',
    ).readAsStringSync();
    final start = source.indexOf('final lineContent = Padding(');
    expect(start, greaterThan(0));
    final end = source.indexOf('return GestureDetector(', start);
    expect(end, greaterThan(start));
    final block = source.substring(start, end);
    expect(
      block,
      contains('crossAxisAlignment: CrossAxisAlignment.stretch'),
      reason: '播放页歌词行按内容收缩，设置里的对齐切换在真机上不会生效',
    );
  });
}
