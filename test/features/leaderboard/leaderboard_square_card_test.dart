// 榜单页主卡区并排长方形副卡的源码护栏：与主卡等高 + 封面上下居中裁剪 + 文字压图。
//
// 钉三件事：
//   1. 副卡两个槽位与主卡统一使用 kHeroChartCardHeight 高度（不再是高耸的 1:1 方形），
//      避免喧宾夺主；
//   2. 副卡与占位卡同一套压图版式：封面 Positioned.fill + Alignment.center 上下居中裁剪
//      铺满长方形卡内，白字浮在底部遮罩上，播放键 / 设置图标浮在封面角上；
//   3. 播放键浮在封面上（onOverlay）时换深色半透明底 + 白图标；常规用法不受影响。
import 'package:flutter_test/flutter_test.dart';
import '../../support/source_text.dart';

void main() {
  final source = readSource(
    'lib/features/leaderboard/presentation/leaderboard_screen.dart',
  );

  test('副卡槽位与主卡等高，呈长方形不再是 1:1 正方形', () {
    final area = source.substring(
      source.indexOf('class _HeroChartArea'),
      source.indexOf('class _HeroChartCard'),
    );
    expect(
      'height: kHeroChartCardHeight'.allMatches(area).length,
      2,
      reason: '真副卡与占位卡两个槽位都必须与主卡等高',
    );
    expect(area, isNot(contains('AspectRatio(aspectRatio: 1')));
  });

  test('长方形副卡：封面上下居中裁剪铺满，文字压图', () {
    final half = source.substring(
      source.indexOf('class _HalfChartCard'),
      source.indexOf('class _PlaceholderChartCard'),
    );
    expect(half, contains('Positioned.fill'));
    expect(half, contains('alignment: Alignment.center'));
    expect(half, contains('LinearGradient'));
    expect(half, contains('onOverlay: true'));
    expect(half, isNot(contains('kSecondaryChartHeight')));
  });

  test('占位卡同一套长方形压图版式', () {
    final placeholder = source.substring(
      source.indexOf('class _PlaceholderChartCard'),
      source.indexOf('class _OtherChartsLabel'),
    );
    expect(placeholder, contains('Positioned.fill'));
    expect(placeholder, contains('alignment: Alignment.center'));
    expect(placeholder, contains('LinearGradient'));
    expect(placeholder, contains('Icons.tune_rounded'));
    expect(placeholder, isNot(contains('kSecondaryChartHeight')));
  });

  test('播放键浮在封面上换深底白标，常规用法不变', () {
    final button = source.substring(
      source.indexOf('class _TilePlayButton'),
      source.indexOf('class _PlatformTab'),
    );
    expect(button, contains('onOverlay'));
    expect(button, contains('Colors.black.withValues(alpha: 0.35)'));
  });
}
