import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// AI 三个页面（助手 / 设置 / 定时任务）都有输入框和长列表。
///
/// 它们以前配了 `fullWidthSwipe: true`——整页任意位置都能起手右滑返回。
/// 于是「按住输入框选字」「列表里按住准备拖动」这类操作都会被判成返回手势，
/// 页面莫名其妙就关了。这里钉住配置：只用和其它二级页一致的左缘手势。
void main() {
  test('AI 页面不用整页右滑返回', () {
    final source = File('lib/router/app_router.dart').readAsStringSync();

    for (final route in ['/ai-assistant', '/ai-schedules', '/ai-settings']) {
      final start = source.indexOf("path: '$route'");
      expect(start, greaterThan(0), reason: '$route 必须仍然注册');
      final end = source.indexOf('GoRoute(', start + 10);
      final block = source.substring(start, end < 0 ? source.length : end);
      expect(
        block,
        isNot(contains('fullWidthSwipe: true')),
        reason: '$route 不应整页右滑返回：输入框选字会被当成关闭手势',
      );
    }
  });
}