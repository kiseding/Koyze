import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';

/// 播放器进度是全局最高频的状态源（每秒多次），
/// `PositionNotifier` 必须只在**位置真的变化**时才通知监听者。
/// 如果它对每个 tick 都发通知，整棵播放器子树会以 60fps 重建。
void main() {
  test('相同的播放位置不会重复通知', () {
    final notifier = PositionNotifier(null);
    addTearDown(notifier.dispose);
    var notifications = 0;
    notifier.addListener((_) => notifications++, fireImmediately: false);

    notifier.update(Duration.zero);
    notifier.update(const Duration(seconds: 1));
    notifier.update(const Duration(seconds: 1));

    expect(notifier.value, const Duration(seconds: 1));
    expect(notifications, 1);
  });

  test('位置每次变化都会通知', () {
    final notifier = PositionNotifier(null);
    addTearDown(notifier.dispose);
    final seen = <Duration>[];
    notifier.addListener((value) => seen.add(value), fireImmediately: false);

    notifier.update(const Duration(milliseconds: 100));
    notifier.update(const Duration(milliseconds: 200));
    notifier.update(const Duration(milliseconds: 300));

    expect(seen, const [
      Duration(milliseconds: 100),
      Duration(milliseconds: 200),
      Duration(milliseconds: 300),
    ]);
  });

  test('位置回退（seek 到前面）也会通知', () {
    final notifier = PositionNotifier(null);
    addTearDown(notifier.dispose);
    final seen = <Duration>[];
    notifier.addListener((value) => seen.add(value), fireImmediately: false);

    notifier.update(const Duration(seconds: 30));
    notifier.update(const Duration(seconds: 5));

    expect(notifier.value, const Duration(seconds: 5));
    expect(seen, const [Duration(seconds: 30), Duration(seconds: 5)]);
  });

  test('dispose 之后不再通知，也不抛异常', () {
    final notifier = PositionNotifier(null);
    var notifications = 0;
    notifier.addListener((_) => notifications++, fireImmediately: false);
    notifier.update(const Duration(seconds: 1));
    expect(notifications, 1);

    notifier.dispose();

    // dispose 后更新不应导致 "used after dispose" 之类的崩溃。
    expect(() => notifier.update(const Duration(seconds: 2)), returnsNormally);
    expect(notifications, 1);
  });

  group('TrackStartGate（切歌立刻归零）', () {
    test('没切歌时全部放行', () {
      final gate = TrackStartGate();
      expect(
        gate.accepts(const Duration(minutes: 3), sourceInstalled: true),
        isTrue,
      );
    });

    test('装源前的归零和旧位置均不能打开闸门', () {
      final gate = TrackStartGate()..arm();
      expect(gate.accepts(Duration.zero, sourceInstalled: false), isFalse);
      expect(
        gate.accepts(const Duration(minutes: 2), sourceInstalled: false),
        isFalse,
      );
      expect(gate.awaiting, isTrue);
    });

    test('新源装好后仍要等到引擎位置回到新曲开头', () {
      final gate = TrackStartGate()..arm();
      expect(
        gate.accepts(const Duration(minutes: 2), sourceInstalled: true),
        isFalse,
      );
      expect(gate.accepts(Duration.zero, sourceInstalled: true), isTrue);
      expect(gate.awaiting, isFalse);
      expect(
        gate.accepts(const Duration(minutes: 2), sourceInstalled: true),
        isTrue,
      );
    });

    test('装源后超过窗口仍未回到开头就放行，避免时间轴锁死', () {
      // 真机上报的第一帧位置可能已经是 3 秒（切歌卡顿、导入音源后首次
      // 解析很慢）。如果一直等「小位置」，进度条会永远停在 0，表现就是
      // 「有声音但进度条不动」。
      var now = DateTime(2026, 1, 1, 12);
      final gate = TrackStartGate(clock: () => now)..arm();
      const late = Duration(seconds: 3);
      expect(gate.accepts(late, sourceInstalled: true), isFalse);
      expect(gate.awaiting, isTrue);

      now = now.add(const Duration(seconds: 2));
      expect(gate.accepts(late, sourceInstalled: true), isTrue);
      expect(gate.awaiting, isFalse);
      expect(
        gate.accepts(const Duration(seconds: 4), sourceInstalled: true),
        isTrue,
      );
    });

    test('重新 arm 会重置超时计时', () {
      var now = DateTime(2026, 1, 1, 12);
      final gate = TrackStartGate(clock: () => now)..arm();
      expect(
        gate.accepts(const Duration(seconds: 5), sourceInstalled: true),
        isFalse,
      );
      now = now.add(const Duration(seconds: 5));
      expect(
        gate.accepts(const Duration(seconds: 5), sourceInstalled: true),
        isTrue,
      );

      gate.arm();
      expect(gate.awaiting, isTrue);
      expect(
        gate.accepts(const Duration(seconds: 5), sourceInstalled: true),
        isFalse,
        reason: '重新切歌后要从新的装源时刻重新计时',
      );
    });

    test('源始终没标成 authoritative，但引擎已出声，过窗口也放行', () {
      // 导入音源 / 换源后重播旧队列项时，sourceInstalled 可能一直是 false，
      // 而引擎其实已经在出声。若一直挡着，就是「有声音但进度条不动」。
      var now = DateTime(2026, 1, 1, 12);
      final gate = TrackStartGate(clock: () => now)..arm();
      expect(
        gate.accepts(
          const Duration(seconds: 3),
          sourceInstalled: false,
          playing: true,
        ),
        isFalse,
      );
      now = now.add(const Duration(seconds: 1));
      expect(
        gate.accepts(
          const Duration(seconds: 3),
          sourceInstalled: false,
          playing: true,
        ),
        isFalse,
        reason: '没到窗口还是要先挡，避免采信上一首的残留位置',
      );
      now = now.add(const Duration(seconds: 1));
      expect(
        gate.accepts(
          const Duration(seconds: 3),
          sourceInstalled: false,
          playing: true,
        ),
        isTrue,
      );
      expect(gate.awaiting, isFalse);
    });

    test('没出声也没装源时，过窗口也不放行', () {
      var now = DateTime(2026, 1, 1, 12);
      final gate = TrackStartGate(clock: () => now)..arm();
      expect(
        gate.accepts(const Duration(seconds: 3), sourceInstalled: false),
        isFalse,
      );
      now = now.add(const Duration(seconds: 5));
      expect(
        gate.accepts(
          const Duration(seconds: 3),
          sourceInstalled: false,
          playing: false,
        ),
        isFalse,
      );
      expect(gate.awaiting, isTrue);
    });
  });
}
