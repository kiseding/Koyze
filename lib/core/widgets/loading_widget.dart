import 'package:flutter/material.dart';

import '../motion/motion_tokens.dart';
import '../performance/low_memory.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

/// Loading spinner that keeps animating on low-memory devices.
class AppLoadingIndicator extends StatelessWidget {
  const AppLoadingIndicator({
    super.key,
    this.value,
    this.strokeWidth,
    this.color,
    this.valueColor,
    this.backgroundColor,
  });

  final double? value;
  final double? strokeWidth;
  final Color? color;
  final Animation<Color?>? valueColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final indicator = CircularProgressIndicator(
      value: value,
      strokeWidth: strokeWidth ?? 4,
      color: color,
      valueColor: valueColor,
      backgroundColor: backgroundColor,
    );
    if (!LowMemory.active) return indicator;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: false),
      child: indicator,
    );
  }
}

class LoadingWidget extends StatelessWidget {
  final String? hint;

  const LoadingWidget({super.key, this.hint});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: AppLoadingIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(
                AppColors.accentOf(context),
              ),
            ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 12),
            Text(
              hint!,
              style: AppText.caption(AppColors.mutedText(context)),
            ),
          ],
        ],
      ),
    );
  }
}

/// 共享流光骨架屏容器：单控制器 + RepaintBoundary + 限频低开销，
/// 在减少动效或低内存模式下自动退回静置柔和占位块。
class KoyzeShimmer extends StatefulWidget {
  const KoyzeShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<KoyzeShimmer> createState() => _KoyzeShimmerState();
}

class _KoyzeShimmerState extends State<KoyzeShimmer>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = reduceMotion(context);
    if (_reduced) {
      _controller?.stop();
    } else {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      );
      if (!_controller!.isAnimating) _controller!.repeat();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduced || _controller == null) return widget.child;
    final isDark = AppColors.isDark(context);
    final highlight = isDark
        ? Colors.white.withValues(alpha: 0.11)
        : Colors.white.withValues(alpha: 0.55);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller!,
        child: widget.child,
        builder: (context, child) {
          final slide = -1.0 + _controller!.value * 3.0;
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(slide - 0.6, -0.2),
              end: Alignment(slide + 0.6, 0.2),
              colors: [
                Colors.transparent,
                highlight,
                Colors.transparent,
              ],
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}

/// 统一歌曲列表骨架屏（严格对齐 `AppSong` 44px 封面与 72px 行高）。
class KoyzeSongListSkeleton extends StatelessWidget {
  const KoyzeSongListSkeleton({
    super.key,
    this.itemCount = 7,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpace.pageHorizontal,
      vertical: 8,
    ),
    this.showIndex = false,
  });

  final int itemCount;
  final EdgeInsetsGeometry padding;
  final bool showIndex;

  @override
  Widget build(BuildContext context) {
    final fill = AppColors.fill(context);
    final subtle = fill.withValues(alpha: fill.a * 0.72);
    return KoyzeShimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < itemCount; i++)
              SizedBox(
                height: AppSong.rowExtent,
                child: Row(
                  children: [
                    if (showIndex) ...[
                      Container(
                        width: 18,
                        height: 12,
                        decoration: BoxDecoration(
                          color: subtle,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Container(
                      width: AppSong.coverExtent,
                      height: AppSong.coverExtent,
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(
                          AppSong.coverRadius,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AppSong.coverExtent,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.start,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 2),
                            FractionallySizedBox(
                              widthFactor: i.isEven ? 0.62 : 0.48,
                              child: Container(
                                height: 13,
                                decoration: BoxDecoration(
                                  color: fill,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            FractionallySizedBox(
                              widthFactor: i.isEven ? 0.36 : 0.44,
                              child: Container(
                                height: 10,
                                decoration: BoxDecoration(
                                  color: subtle,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 榜单页卡片骨架屏（1 张大卡 + 2 张半宽卡 + 3 条紧凑卡）。
class KoyzeChartSkeleton extends StatelessWidget {
  const KoyzeChartSkeleton({
    super.key,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppSpace.pageHorizontal,
      vertical: 12,
    ),
  });

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final fill = AppColors.fill(context);
    return KoyzeShimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 156,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Container(
                    height: 152,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    height: 152,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              Container(
                height: 68,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
