import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:koyze/core/storage/storage_service.dart';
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
}
