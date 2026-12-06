// 文件说明：液态玻璃材质。
// 技术要点：BackdropFilter 采样背后的真实内容 → 低 alpha 染色 → 斜向薄膜高光
// → 0.8px 亮边。只有"一块胶囊/一条栏"用这层材质，整屏不再铺毛玻璃。

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/effect_policy.dart';
import '../theme/glass_config.dart';
import 'glass_backdrop.dart';

/// 液态玻璃：真正透出背后内容的玻璃面。
///
/// 和之前的磨砂面板有三点区别，也正好是"看起来像塑料"的三个原因：
/// 1. 染色很淡（深色 0.22 / 浅色 0.46），背后的封面、文字要能透出来；
/// 2. 只留一道**薄膜高光**（左上白 → 右下透明），不是整块渐变底色；
/// 3. 边缘是一条 0.8px 的亮线，靠它收口，而不是靠实色底和投影。
///
/// 所以这个组件只应该用在"浮在内容上的一小块"——tab 胶囊、迷你播放条。
///
/// 注意：App 内只有全屏播放器允许背景模糊，这里默认走 [GlassQuality.minimal]
/// （不采样背后，只做透明混合 + 高光 + 细边）。因此染色浓度比"配模糊"的
/// 0.22 / 0.46 高——没有模糊垫底时，太淡会让胶囊上的字被背景吃掉。
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    required this.borderRadius,
    this.blur = 24,
    this.saturation = 1.55,
    this.opacity = 1,
    this.tint,
    this.boxShadow,
    this.sheen = true,
    this.borderColor,
    this.quality = GlassQuality.premium,
    this.backdrop = true,
    this.blurBehind = false,
    this.keepBlurWhileScrolling = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blur;
  final double saturation;

  /// 材质质量。调用方只描述场景，具体渲染后端由组件统一决定。
  final GlassQuality quality;

  /// 兼容旧调用点的显式开关；为 false 时等价于 [GlassQuality.minimal]。
  final bool backdrop;

  /// 是否允许实时采样背后做模糊。默认 false，只有全屏播放器才该打开。
  final bool blurBehind;

  /// Keep the same blur strength while content scrolls behind fixed chrome.
  final bool keepBlurWhileScrolling;

  /// 0–1 倍率：淡出、收起时整体减淡。
  final double opacity;

  /// 覆盖染色基色；默认取中性 surface。
  final Color? tint;
  final List<BoxShadow>? boxShadow;

  /// 薄膜高光。极小的控件可以关掉，避免高光盖住图标。
  final bool sheen;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    // 迷你播放条、tab 胶囊都挂在这块材质上：设置里拖「界面不透明度」或
    // 「虚化」时，它们得当场跟着变，而不是等下一次路由重建。
    return ListenableBuilder(
      listenable: Listenable.merge([
        GlassEffectConfig.surfaceOpacityListenable,
        GlassEffectConfig.surfaceBlurListenable,
        if (!keepBlurWhileScrolling) GlassScrollActivity.listenable,
      ]),
      builder: (context, _) => _buildSurface(context),
    );
  }

  Widget _buildSurface(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final base = tint ?? AppGlass.tintBase(context);
    // 设置里的档位就是最终 alpha，这里只乘调用方给的整体倍率（淡出、收起）。
    final alpha = (GlassEffectConfig.surfaceAlpha * opacity).clamp(0.0, 1.0);
    final edge =
        borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.20 * opacity)
            : const Color(0xFF3C3C43).withValues(alpha: 0.14 * opacity));
    // 播放器（blurBehind）本来就要模糊；其余界面由设置里的「虚化」决定——
    // 档位为 0 时仍是纯透明混合，与这一档上线前完全一致。
    //
    // 液态玻璃是**独立于虚化**的采样理由：它的折射本身就是一次背景采样，
    // 虚化拖到 0 只该让玻璃更清透，不该把材质整个关掉——那会让「开了液态
    // 玻璃但看不到折射」变成一个没头没尾的行为。
    final allowBlur =
        blurBehind ||
        GlassEffectConfig.userBlurEnabled ||
        GlassEffectConfig.liquidGlass;
    // 滚动中只把卷积核乘个折扣，不关采样：滚起来玻璃还在，只是糊得轻一点。
    // 见 [GlassScrollActivity]。
    final scrollFactor =
        GlassScrollActivity.isScrolling &&
            !blurBehind &&
            !keepBlurWhileScrolling
        ? GlassScrollActivity.scrollBlurDiscount
        : 1.0;
    final sigma =
        (blurBehind ? blur : GlassEffectConfig.scaleSurfaceBlur(blur)) *
        scrollFactor;
    final requested = (backdrop && allowBlur) ? quality : GlassQuality.minimal;
    final resolved = resolveGlassQuality(context, requested: requested);
    final shaderActive =
        (resolved == GlassQuality.standard ||
            resolved == GlassQuality.premium) &&
        GlassEffectConfig.liquidGlass &&
        uniformGlassRadius(borderRadius) != null;

    return switch (resolved) {
      GlassQuality.off => _fallback(context, base: base, edge: edge),
      GlassQuality.minimal => _minimal(
        base: base,
        edge: edge,
        alpha: alpha,
        isDark: isDark,
      ),
      GlassQuality.standard => _backdrop(
        base: base,
        edge: edge,
        alpha: alpha,
        isDark: isDark,
        blur: sigma.clamp(0, 12).toDouble(),
        saturation: 1.0,
        allowBlur: allowBlur,
        shaderActive: shaderActive,
      ),
      GlassQuality.premium => _backdrop(
        base: base,
        edge: edge,
        alpha: alpha,
        isDark: isDark,
        blur: sigma,
        saturation: saturation,
        allowBlur: allowBlur,
        shaderActive: shaderActive,
      ),
    };
  }

  Widget _backdrop({
    required Color base,
    required Color edge,
    required double alpha,
    required bool isDark,
    required double blur,
    required double saturation,
    required bool allowBlur,
    required bool shaderActive,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: GlassBackdrop(
          sigma: blur,
          saturation: saturation,
          allowBlur: allowBlur,
          radius: uniformGlassRadius(borderRadius),
          legible: true,
          opacity: opacity,
          child: _layers(
            base: base,
            edge: edge,
            alpha: alpha,
            isDark: isDark,
            // 真液态玻璃着色器自身已绘制菲涅尔与 LCH 高光边；抑制 Dart 层
            // 冗余的斜向渐变与描边，避免三层高光叠加显得浑浊发厚。
            drawSheen: !shaderActive,
            drawBorder: !shaderActive,
          ),
        ),
      ),
    );
  }

  /// 滚动期使用的 Minimal 档：不读取背后纹理，只做一次普通透明混合，
  /// 再保留高光和边缘。因此视觉上仍是玻璃，但不会触发 BackdropFilter 的重采样。
  Widget _minimal({
    required Color base,
    required Color edge,
    required double alpha,
    required bool isDark,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: base.withValues(alpha: alpha),
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: _layers(
          base: Colors.transparent,
          edge: edge,
          alpha: 0,
          isDark: isDark,
        ),
      ),
    );
  }

  Widget _layers({
    required Color base,
    required Color edge,
    required double alpha,
    required bool isDark,
    bool drawSheen = true,
    bool drawBorder = true,
  }) {
    return Stack(
      children: [
        if (alpha > 0)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(color: base.withValues(alpha: alpha)),
            ),
          ),
        if (sheen && drawSheen)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    stops: const [0, 0.42, 1],
                    colors: [
                      Colors.white.withValues(
                        alpha: (isDark ? 0.14 : 0.42) * opacity,
                      ),
                      Colors.white.withValues(
                        alpha: (isDark ? 0.03 : 0.08) * opacity,
                      ),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        child,
        if (drawBorder)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  border: Border.all(color: edge, width: 0.8),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 简化特效 / 增强对比度 / 系统关掉动画：不做 backdrop 采样，退回一层接近
  /// 不透明的底色。判定见 [prefersFlatSurfaces]。
  Widget _fallback(
    BuildContext context, {
    required Color base,
    required Color edge,
  }) {
    final opaque = Color.alphaBlend(
      base.withValues(alpha: AppColors.isDark(context) ? 0.90 : 0.86),
      AppColors.scaffold(context),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: opaque,
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: _layers(
          base: Colors.transparent,
          edge: edge,
          alpha: 0,
          isDark: AppColors.isDark(context),
        ),
      ),
    );
  }
}
