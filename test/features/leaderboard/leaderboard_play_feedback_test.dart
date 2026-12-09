import 'package:flutter_test/flutter_test.dart';
import '../../support/source_text.dart';

void main() {
  final source = readSource('lib/features/leaderboard/presentation/leaderboard_screen.dart');

  test('列表行用轻量播放键', () {
    final button = source.substring(
      source.indexOf('class _TilePlayButton'),
      source.indexOf('class _PlatformTab'),
    );
    expect(button, contains('CardPlayButton('));
    expect(button, contains('size: diameter'));
    expect(button, contains('onPressed: onPressed'));
    expect(button, contains('nowPlayingLeaderboardId == category.id'));
    // 行内播放键不能再挂 BackdropFilter：卡片形态只有三张时无所谓，
    // 铺成四十几行就是四十几层实时模糊。
    expect(button, isNot(contains('BackdropFilter')));
  });

  test('各档播放键直径从外面传入', () {
    // 竖屏三档：主卡 44、半宽卡 32、紧凑行 30；横屏列 26。尺寸都得从
    // 外面传进去，不能写死在组件里。
    expect(source, contains('diameter: 44'));
    expect(source, contains('diameter: 32'));
    expect(source, contains('diameter: 30'));
    expect(source, contains('diameter: 26'));
  });

  test('播放走完整榜单队列，不是单曲', () {
    expect(source, contains('leaderboardId: category.id'));
    expect(
      source,
      isNot(contains('service.nowPlayingLeaderboardId = category.id')),
    );
  });
}
