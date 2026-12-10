// 榜单页主卡区方形副卡的源码护栏：1:1 封面 + 文字压图。
//
// 钉三件事：
//   1. 副卡两个槽位都被 AspectRatio 钉成 1:1——卡片方形，方形内宽就是
//      封面边长，封面才是真 1:1，不被裁横；
//   2. 副卡与占位卡同一套压图版式：封面 Positioned.fill 吃满内宽，白字
//      浮在底部渐变遮罩上，播放键 / 设置图标浮在封面角上；
//   3. 播放键浮在封面上（onOverlay）时换深色半透明底 + 白图标；卡片底色
//      上的常规用法（boss 卡、紧凑行、横屏列）不受影响。
import 'package:flutter_test/flutter_test.dart';
import '../../support/source_text.dart';

void main() {
  final source = readSource(
    'lib/features/leaderboard/presentation/leaderboard_screen.dart',
  );

  test('副卡槽位被 AspectRatio 钉成 1:1', () {
    final area = source.substring(
      source.indexOf('class _HeroChartArea'),
      source.indexOf('class _HeroChartCard'),
    );
    expect(
      'AspectRatio(aspectRatio: 1'.allMatches(area).length,
      2,
      reason: '真副卡与占位卡两个槽位都必须是方形',
    );
  });

  test('方形副卡：封面吃满内宽，文字压图', () {
    final half = source.substring(
      source.indexOf('class _HalfChartCard'),
      source.indexOf('class _PlaceholderChartCard'),
    );
    // 封面铺满整个内方形（1:1），不是被文字行挤剩的横条。
    expect(half, contains('Positioned.fill'));
    // 底部渐变遮罩给白字兜底可读性。
    expect(half, contains('LinearGradient'));
    // 播放键浮在封面右下角，走浮层配色。
    expect(half, contains('onOverlay: true'));
    // 不再与紧凑行共用高度：卡片高度由方形槽位决定。
    expect(half, isNot(contains('kSecondaryChartHeight')));
  });

  test('占位卡同一套压图版式', () {
    final placeholder = source.substring(
      source.indexOf('class _PlaceholderChartCard'),
      source.indexOf('class _OtherChartsLabel'),
    );
    expect(placeholder, contains('Positioned.fill'));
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
