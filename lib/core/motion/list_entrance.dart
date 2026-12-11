import 'dart:math';

import 'package:flutter/material.dart';
import '../../core/motion/motion_tokens.dart';

/// 列表项首次挂载时的轻量入场：淡入 + 上移 10px。
///
/// 传入 [index] 时按行错峰（每行 +32ms，最多 6 行），一屏卡片会依次浮上来
/// 而不是整体一起出现；不传则所有项同时入场。
/// 复用 element 时不重播（ListView 回收安全），滚动时不会闪烁。
class ListEntrance extends StatelessWidget {
  const ListEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.maxDelaySteps = 6,
  });

  final Widget child;
  final int index;
  final int maxDelaySteps;

  static const Duration _base = MotionDuration.normal;
  static const double _staggerMs = 28;

  @override
  Widget build(BuildContext context) {
    final duration = motionDuration(
      context,
      Duration(
        milliseconds:
            (_base.inMilliseconds + min(index, maxDelaySteps) * _staggerMs)
                .round(),
      ),
    );
    final reduced = duration == Duration.zero;
    final delay = reduced ? 0.0 : min(index, maxDelaySteps) * _staggerMs;
    final start = reduced ? 0.0 : delay / duration.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduced ? 1.0 : 0.0, end: 1.0),
      duration: duration,
      curve: reduced
          ? Curves.linear
          : Interval(start, 1, curve: MotionCurve.easeOutQuart),
      builder: (context, t, child) {
        if (t >= 0.999) return child!;
        return FadeTransition(
          opacity: AlwaysStoppedAnimation<double>(t.clamp(0.0, 1.0)),
          child: Transform.translate(
            offset: Offset(0, MotionDistance.standard * (1 - t)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
