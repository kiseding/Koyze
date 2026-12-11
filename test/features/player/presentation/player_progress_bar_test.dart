import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/player/presentation/widgets/player_progress_bar.dart';

const Color _accent = Color(0xFF1DB954);
const Color _track = Color(0xFF43474E);

Widget _app({required double ratio, Color accent = _accent}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 300,
          child: PlayerProgressBar(
            ratio: ratio,
            accentColor: accent,
            trackColor: _track,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('PlayerProgressGeometry', () {
    test('起点不绘制已播放部分，滑块贴住轨道左端', () {
      final geometry = PlayerProgressGeometry.resolve(
        trackWidth: 300,
        ratio: 0,
      );

      expect(geometry.thumbLeft, 0);
      expect(geometry.fillWidth, 0);
    });

    test('滑块压住起点时填充仍然延伸到圆心', () {
      // center = 13，滑块圆心位于 13px；填充延伸到圆心不归零。
      final geometry = PlayerProgressGeometry.resolve(
        trackWidth: 300,
        ratio: 13 / 300,
      );

      expect(geometry.thumbLeft, 13 - PlayerProgressGeometry.thumbRadius);
      expect(geometry.fillWidth, 13);
    });

    test('开头几秒的填充宽度随进度连续增长，没有死区', () {
      // 226px 是常见手机上的实际轨道宽度；这段区间以前全部返回 0。
      const trackWidth = 226.0;
      var previous = 0.0;
      for (var ms = 0; ms <= 12000; ms += 500) {
        final ratio = ms / 240000; // 4 分钟歌曲
        final geometry = PlayerProgressGeometry.resolve(
          trackWidth: trackWidth,
          ratio: ratio,
        );
        expect(
          geometry.fillWidth,
          greaterThanOrEqualTo(previous),
          reason: '第 $ms ms 的填充宽度回退了',
        );
        if (ms > 0) {
          expect(
            geometry.fillWidth,
            greaterThan(0),
            reason: '第 $ms ms 的已播放部分不应为空',
          );
        }
        previous = geometry.fillWidth;
      }
    });

    test('填充延伸到滑块圆心并由滑块覆盖交界', () {
      final geometry = PlayerProgressGeometry.resolve(
        trackWidth: 300,
        ratio: 0.5,
      );

      expect(geometry.thumbLeft, 150 - PlayerProgressGeometry.thumbRadius);
      expect(geometry.fillWidth, 150);
      expect(
        geometry.fillWidth,
        geometry.thumbLeft + PlayerProgressGeometry.thumbRadius,
      );
    });

    test('低进度时填充延伸到圆心并保持直角端点', () {
      final geometry = PlayerProgressGeometry.resolve(
        trackWidth: 300,
        ratio: 20 / 300,
      );

      expect(geometry.thumbLeft, 20 - PlayerProgressGeometry.thumbRadius);
      expect(geometry.fillWidth, 20);
    });

    test('末端滑块不越出轨道', () {
      final geometry = PlayerProgressGeometry.resolve(
        trackWidth: 300,
        ratio: 1,
      );

      expect(geometry.thumbLeft, 300 - PlayerProgressGeometry.thumbSize);
      expect(geometry.fillWidth, 300);
    });

    test('脏数据不会产生 NaN 或负宽度', () {
      final invalid = PlayerProgressGeometry.resolve(
        trackWidth: double.nan,
        ratio: double.nan,
      );
      expect(invalid.thumbLeft, 0);
      expect(invalid.fillWidth, 0);

      // 轨道比滑块还窄时滑块贴左，填充仍不超过轨道宽度。
      final narrow = PlayerProgressGeometry.resolve(trackWidth: 8, ratio: 0.5);
      expect(narrow.thumbLeft, 0);
      expect(narrow.fillWidth, 4);
      expect(narrow.fillWidth, lessThanOrEqualTo(8));

      final over = PlayerProgressGeometry.resolve(trackWidth: 300, ratio: 2);
      expect(over.thumbLeft, 300 - PlayerProgressGeometry.thumbSize);
      expect(over.fillWidth, 300);
    });
  });

  group('PlayerProgressBar', () {
    testWidgets('起点只显示滑块，不显示填充', (tester) async {
      await tester.pumpWidget(_app(ratio: 0));
      await tester.pumpAndSettle();

      final bar = tester.getRect(find.byType(PlayerProgressBar));
      final thumb = tester.getRect(find.byKey(PlayerProgressBar.thumbKey));

      expect(find.byKey(PlayerProgressBar.fillKey), findsNothing);
      expect(thumb.left, bar.left);
    });

    testWidgets('低进度下填充延伸到滑块下方', (tester) async {
      // center = 15，填充延伸到圆心并被滑块盖住；滑块左侧露出 5px 已播放色。
      await tester.pumpWidget(_app(ratio: 0.05));
      await tester.pumpAndSettle();

      final bar = tester.getRect(find.byType(PlayerProgressBar));
      final fill = tester.getRect(find.byKey(PlayerProgressBar.fillKey));

      expect(fill.left, bar.left);
      expect(fill.width, 15);
    });

    testWidgets('中途滑块位置对应进度且不越界', (tester) async {
      await tester.pumpWidget(_app(ratio: 0.5));
      await tester.pumpAndSettle();

      final bar = tester.getRect(find.byType(PlayerProgressBar));
      final thumb = tester.getRect(find.byKey(PlayerProgressBar.thumbKey));

      expect(thumb.left - bar.left, 150 - PlayerProgressGeometry.thumbRadius);
      expect(thumb.width, PlayerProgressGeometry.thumbSize);
      expect(thumb.right, lessThanOrEqualTo(bar.right));
    });

    testWidgets('滑块保持高对比纯白圆点配细边，填充仍用强调色', (tester) async {
      await tester.pumpWidget(_app(ratio: 0.5));
      await tester.pumpAndSettle();

      final thumb = tester.widget<Container>(
        find.byKey(PlayerProgressBar.thumbKey),
      );
      final thumbDecoration = thumb.decoration! as BoxDecoration;
      final thumbColor = thumbDecoration.color!;
      final fill = tester.widget<ColoredBox>(
        find.byKey(PlayerProgressBar.fillKey),
      );

      expect(thumbColor, Colors.white);
      expect(thumbDecoration.border, isNotNull);
      expect(fill.color, _accent);
      expect(thumbDecoration.boxShadow, isNull);
    });
  });
}
