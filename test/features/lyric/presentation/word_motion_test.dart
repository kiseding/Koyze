import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/lyric/presentation/word_motion.dart';

void main() {
  group('solveWordMotion', () {
    test('词开始前不动', () {
      final motion = solveWordMotion(
        positionMs: 500,
        wordStartMs: 1000,
        wordEndMs: 2000,
        isEmphasized: false,
      );
      expect(motion.offsetEm, 0);
      expect(motion.scale, 1);
    });

    test('词开始后上浮 0.05em', () {
      final motion = solveWordMotion(
        positionMs: 2000,
        wordStartMs: 1000,
        wordEndMs: 2000,
        isEmphasized: false,
      );
      expect(motion.offsetEm, closeTo(-0.05, 1e-6));
    });

    test('强调词在时间窗中点放大且带辉光', () {
      final mid = solveWordMotion(
        positionMs: 1500,
        wordStartMs: 1000,
        wordEndMs: 3000,
        isEmphasized: true,
      );
      expect(mid.scale, greaterThan(1.0));
      expect(mid.glowAlpha, greaterThan(0));
    });

    test('强调结束后回到常态', () {
      final after = solveWordMotion(
        positionMs: 3000,
        wordStartMs: 1000,
        wordEndMs: 3000,
        isEmphasized: true,
      );
      expect(after.scale, closeTo(1.0, 1e-6));
      expect(after.glowAlpha, closeTo(0, 1e-6));
    });
  });

  group('wordSettleState', () {
    test('短词：起点前 future，时长内 live，时长后 done', () {
      // 词窗 400ms，但 solveWordMotion 按 max(1000, 时长) 计，判定必须一致。
      WordSettle at(double pos) => wordSettleState(
        positionMs: pos,
        wordStartMs: 0,
        wordEndMs: 400,
        isEmphasized: false,
      );
      expect(at(-1), WordSettle.future);
      expect(at(0), WordSettle.future);
      expect(at(1), WordSettle.live);
      expect(at(999), WordSettle.live);
      expect(at(1000), WordSettle.done);
    });

    test('强调词：前振 400ms 内 live，浮动尾巴 1.4 倍时长内 live', () {
      WordSettle at(double pos) => wordSettleState(
        positionMs: pos,
        wordStartMs: 0,
        wordEndMs: 2000,
        isEmphasized: true,
      );
      // done 边界 = 2000 * 1.4 - 400 = 2400。
      expect(at(-401), WordSettle.future);
      expect(at(-400), WordSettle.future);
      expect(at(-399), WordSettle.live);
      expect(at(2399), WordSettle.live);
      expect(at(2400), WordSettle.done);
    });

    test('扫描：凡判定安定的位置，运动都等于快路径要复用的落定值', () {
      for (final duration in [400.0, 1000.0, 1600.0, 2500.0]) {
        for (final emphasized in [false, true]) {
          for (var pos = -900.0; pos <= duration * 2 + 900; pos += 7) {
            final settle = wordSettleState(
              positionMs: pos,
              wordStartMs: 0,
              wordEndMs: duration,
              isEmphasized: emphasized,
            );
            final motion = solveWordMotion(
              positionMs: pos,
              wordStartMs: 0,
              wordEndMs: duration,
              isEmphasized: emphasized,
            );
            final reason =
                'duration=$duration emphasized=$emphasized pos=$pos';
            if (settle == WordSettle.done) {
              // 快路径复用 (−0.05em 上浮, 无缩放, 无辉光) 的缓存外观。
              expect(motion.offsetEm, closeTo(-0.05, 1e-9), reason: reason);
              expect(motion.scale, 1, reason: reason);
              expect(motion.glowAlpha, 0, reason: reason);
            } else if (settle == WordSettle.future) {
              // 快路径复用完全静止的外观。
              expect(motion, WordMotion.idle, reason: reason);
            }
          }
        }
      }
    });

    test('边界连续：落定前一帧与落定值之间没有可见跳变', () {
      for (final emphasized in [false, true]) {
        const duration = 2000.0;
        final boundary = emphasized ? duration * 1.4 - 400 : duration;
        final before = solveWordMotion(
          positionMs: boundary - 1,
          wordStartMs: 0,
          wordEndMs: duration,
          isEmphasized: emphasized,
        );
        final after = solveWordMotion(
          positionMs: boundary,
          wordStartMs: 0,
          wordEndMs: duration,
          isEmphasized: emphasized,
        );
        expect(
          (before.offsetEm - after.offsetEm).abs(),
          lessThan(1e-3),
          reason: 'emphasized=$emphasized',
        );
        expect(
          (before.scale - after.scale).abs(),
          lessThan(1e-3),
          reason: 'emphasized=$emphasized',
        );
        expect(
          (before.glowAlpha - after.glowAlpha).abs(),
          lessThan(1e-3),
          reason: 'emphasized=$emphasized',
        );
      }
    });
  });

  group('shouldEmphasize', () {
    test('短词不强调', () {
      expect(
        shouldEmphasize(durationMs: 400, text: 'la'),
        isFalse,
      );
    });

    test('中文长字强调', () {
      expect(shouldEmphasize(durationMs: 1200, text: '沉'), isTrue);
    });

    test('英文长单词超过七个字母不强调', () {
      expect(
        shouldEmphasize(durationMs: 1500, text: 'extraordinary'),
        isFalse,
      );
      expect(shouldEmphasize(durationMs: 1500, text: 'shizumu'), isTrue);
    });
  });

  group('CubicBezierEasing', () {
    test('两端固定', () {
      final easing = CubicBezierEasing(0.2, 0.4, 0.58, 1.0);
      expect(easing.transform(0), 0);
      expect(easing.transform(1), 1);
    });

    test('中段单调', () {
      final easing = CubicBezierEasing(0.3, 0.0, 0.58, 1.0);
      var last = -1.0;
      for (var x = 0.0; x <= 1.0; x += 0.1) {
        final y = easing.transform(x);
        expect(y, greaterThanOrEqualTo(last - 1e-9));
        last = y;
      }
    });
  });
}
