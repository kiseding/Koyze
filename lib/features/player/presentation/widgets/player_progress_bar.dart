// Copyright 2024 Koyze Contributors
// Licensed under the Apache License, Version 2.0

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/motion/motion_tokens.dart';

/// 全屏播放器进度条的几何计算。
///
/// 单独抽出来是为了能被测试直接钉住：进度条开头的「小尖角」问题一旦回归，
/// 单元测试比截图更容易发现。
@immutable
class PlayerProgressGeometry {
  const PlayerProgressGeometry({
    required this.thumbLeft,
    required this.fillWidth,
  });

  /// 圆形滑块的左边缘（相对轨道左端）。
  final double thumbLeft;

  /// 已播放部分的宽度，从轨道左端算起。
  final double fillWidth;

  static const double trackHeight = 16;
  static const double seekingTrackHeight = 20;
  static const double thumbSize = 22;
  static const double thumbRadius = thumbSize / 2;

  factory PlayerProgressGeometry.resolve({
    required double trackWidth,
    required double ratio,
  }) {
    final width = trackWidth.isFinite && trackWidth > 0 ? trackWidth : 0.0;
    final progress = ratio.isFinite ? ratio.clamp(0.0, 1.0) : 0.0;
    final maxLeft = math.max(0.0, width - thumbSize);
    final center = width * progress;
    final thumbLeft = (center - thumbRadius).clamp(0.0, maxLeft);

    // 填充始终延伸到滑块圆心，滑块覆盖交界和上下边缘，避免圆形端头、
    // 断层或轨道色细缝。
    //
    // 这里刻意不设「最小可见宽度」：填充改成直角、又被外层 ClipRRect 裁成
    // 轨道圆角之后，细尖角问题已经不存在，而任何死区都会让开头几秒的
    // 已播放段整段消失，等滑块左缘越过阈值再一次性跳出来。起点处这段填充
    // 本来就藏在滑块下面，滑块一动就会从它右侧均匀露出，不需要额外门槛。
    final fillWidth = center;

    return PlayerProgressGeometry(thumbLeft: thumbLeft, fillWidth: fillWidth);
  }
}

/// 全屏播放器的进度条本体（轨道 + 已播放填充 + 圆形滑块）。
///
/// 交互由外层 `_PlayerProgress` 的 [GestureDetector] 负责，这里只负责画。
class PlayerProgressBar extends StatelessWidget {
  const PlayerProgressBar({
    super.key,
    required this.ratio,
    required this.accentColor,
    required this.trackColor,
    this.seeking = false,
    this.animationDuration = const Duration(milliseconds: 150),
  });

  /// 播放进度，0..1。
  final double ratio;

  /// 已播放部分的颜色。
  final Color accentColor;

  /// 未播放轨道的颜色。
  final Color trackColor;

  /// 手指按住拖动时为 true，滑块会放大。
  final bool seeking;

  final Duration animationDuration;

  static const ValueKey<String> fillKey = ValueKey('player-progress-fill');
  static const ValueKey<String> thumbKey = ValueKey('player-progress-thumb');

  /// 滑块改用高对比纯白圆点配极细外框，避免深色叠在强调色上显得发闷发脏。
  static Color thumbColorOf(Color accent) => Colors.white;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final geometry = PlayerProgressGeometry.resolve(
          trackWidth: width,
          ratio: ratio,
        );
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final thumbColor = thumbColorOf(accentColor);
        final activeHeight = seeking
            ? PlayerProgressGeometry.seekingTrackHeight
            : PlayerProgressGeometry.trackHeight;

        return SizedBox(
          width: width,
          height: PlayerProgressGeometry.thumbSize,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              // 粗胶囊轨道与填充一起裁成圆角：静止态 16px 易触控，拖动时舒展至 20px。
              AnimatedContainer(
                duration: animationDuration,
                curve: MotionCurve.iosSpring,
                width: width,
                height: activeHeight,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: trackColor,
                  borderRadius: BorderRadius.circular(activeHeight / 2),
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(activeHeight / 2),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06),
                    width: 0.8,
                  ),
                ),
                child: Stack(
                  children: [
                    if (geometry.fillWidth > 0)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: geometry.fillWidth,
                        // Keep the fill edge square; the thumb covers the join.
                        child: ColoredBox(key: fillKey, color: accentColor),
                      ),
                  ],
                ),
              ),
              Positioned(
                left: geometry.thumbLeft,
                top: 0,
                child: AnimatedScale(
                  scale: seeking ? 1.18 : 1.0,
                  duration: animationDuration,
                  curve: MotionCurve.iosSpring,
                  child: Container(
                    key: thumbKey,
                    width: PlayerProgressGeometry.thumbSize,
                    height: PlayerProgressGeometry.thumbSize,
                    decoration: BoxDecoration(
                      color: thumbColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.16),
                        width: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
