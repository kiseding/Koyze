import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'effect_policy.dart';
import 'glass_config.dart';
import '../widgets/glass_backdrop.dart';

/// 全局空间与栅格常量。
///
/// 各页面统一从这里取值，避免各自手写 16 / 18 / 20 导致切换时版心锚点跳动。
abstract final class AppSpace {
  static const double pageHorizontal = 16.0;
  static const double cardGap = 12.0;
  static const double sectionTop = 24.0;
  static const double cardRadius = 18.0;
}

/// 歌曲行的统一度量。
///
/// 全 App 一共有 4 种歌曲行（歌单详情、搜索结果、歌手详情、榜单卡），
/// 封面从 40 到 48、行高从 64 到 80 各写各的，来回切页面时扫描节奏会变。
/// 平铺行统一到「72 行高 + 44 封面 + 10 圆角」，卡片类（榜单）只在外面
/// 再套一层卡壳，内部仍是这套度量。
abstract final class AppSong {
  /// 平铺列表的行高（分页列表的 `itemExtent`：68px 玻璃卡片 + 上下各 4px 间距）。
  static const double rowExtent = 76;

  /// 行内封面边长。
  static const double coverExtent = 44;

  /// 行内封面圆角。
  static const double coverRadius = 10;

  /// 分割线的左边缩进：页面 gutter + 封面 + 间距。
  static const double dividerIndent = AppSpace.pageHorizontal + coverExtent + 12;
}

/// 统一文字阶梯（Type Scale）。
///
/// 收拢散落全项目相差 0.5pt 的手写字号，确保标题、分区、卡片、正文与说明
/// 保持稳定的对比度和行高节奏（中英文混排至少 1.25 行高）。
abstract final class AppText {
  static TextStyle pageTitle(Color color) => TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: -0.4,
    color: color,
  );

  static TextStyle sectionTitle(Color color) => TextStyle(
    fontSize: 13.5,
    fontWeight: FontWeight.w700,
    height: 1.2,
    letterSpacing: 0.2,
    color: color,
  );

  static TextStyle cardTitle(Color color) => TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.25,
    letterSpacing: -0.1,
    color: color,
  );

  static TextStyle body(Color color) =>
      TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.35, color: color);

  static TextStyle caption(Color color) =>
      TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.3, color: color);

  static TextStyle micro(Color color) =>
      TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.2, color: color);

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];
}

/// 玻璃材质，照搬 origo-x 的 `GlassControlSurface`。
///
/// 关键差别只有一条：**整块渐变被去掉了**。origo-x 的玻璃是一层单色低 alpha
/// 染色 + 高斯模糊 + 一条细边缘高光；斜向的白色渐变（左上亮到右下暗）正是
/// "复古玻璃"的来源——它把面板画成一片有高光的塑料。去掉渐变后，面板的明暗
/// 完全来自背后内容被模糊后的颜色，这就是 iOS 那种透明玻璃。
enum AppGlassStyle {
  /// 导航栏 / 底部 dock / 迷你播放条：最宽的悬浮面。
  bar,

  /// 弹窗与面板：低透明度、无投影。
  sheet,

  /// 卡片、提示条等常规玻璃面。
  regular,

  /// 压在封面或其它玻璃上的小控件。
  chrome,
}

abstract final class AppGlass {
  /// 模糊半径统一取自 [GlassEffectConfig]，性能模式下会整体缩放。
  static double get blurBar => GlassEffectConfig.navigationBarBlur;
  static double get blurSheet => GlassEffectConfig.modalBlur;
  static double get blurRegular => GlassEffectConfig.lightCardBlur;
  static double get blurChrome => GlassEffectConfig.appBarBlur;

  /// 饱和度只轻微提一点：完全不加会糊成灰，加多了又变彩色塑料。
  static const double saturate = 1.15;

  static double blurFor(AppGlassStyle style) => switch (style) {
    AppGlassStyle.bar => blurBar,
    AppGlassStyle.sheet => blurSheet,
    AppGlassStyle.regular => blurRegular,
    AppGlassStyle.chrome => blurChrome,
  };

  /// 玻璃的基色（不含 alpha）。
  ///
  /// 固定中性色，不再往 primary 上染：换主题色时玻璃、卡片、弹窗都保持同一
  /// 张灰阶，只有关键元素（选中项、播放键、主按钮）才跟强调色走。
  static Color tintBase(
    BuildContext context, {
    AppGlassStyle style = AppGlassStyle.regular,
  }) {
    final isDark = AppColors.isDark(context);
    return switch (style) {
      AppGlassStyle.chrome =>
        isDark ? const Color(0xFF1C1F25) : const Color(0xFFF7F7FB),
      _ => isDark ? const Color(0xFF14161B) : Colors.white,
    };
  }

  /// 染色透明度。
  ///
  /// 只有一档：设置里选的那个百分比（见 `GlassEffectConfig.surfaceAlpha`）。
  /// 不再按「背后糊没糊」分基础浓度——同一个档位在不同材质上显示成四种深浅，
  /// 正是滑杆数字和实际效果对不上的根源。
  ///
  /// 返回一对是为了兼容早先「顶边 / 底边」两段渐变的调用方式，现在两值相同。
  static (double, double) overlayAlphas() {
    final alpha = GlassEffectConfig.surfaceAlpha;
    return (alpha, alpha);
  }

  /// 玻璃面最终颜色：单色，不是渐变。
  static Color fillColor(
    BuildContext context, {
    AppGlassStyle style = AppGlassStyle.regular,
    bool emphasized = false,
    double alphaScale = 1,
  }) {
    final base = tintBase(context, style: style);
    final isDark = AppColors.isDark(context);
    final lifted = emphasized
        ? Color.lerp(base, Colors.white, isDark ? 0.05 : 0.14)!
        : base;
    final (alpha, _) = overlayAlphas();
    return lifted.withValues(alpha: (alpha * alphaScale).clamp(0.0, 1.0));
  }

  /// 实色代替（提示条、无模糊回退）。
  static Color fill(
    BuildContext context, {
    AppGlassStyle style = AppGlassStyle.regular,
  }) => fillColor(context, style: style);

  /// 细边缘：深色是反光，浅色是分组边框。始终中性，不跟着强调色走。
  static BorderSide hairline(BuildContext context, {bool emphasized = false}) {
    final isDark = AppColors.isDark(context);
    if (isDark) {
      return BorderSide(
        color: Colors.white.withValues(alpha: emphasized ? 0.16 : 0.10),
        width: 0.8,
      );
    }
    return BorderSide(
      color: const Color(0xFF191C20).withValues(alpha: emphasized ? 0.14 : 0.09),
      width: 0.8,
    );
  }

  /// 悬浮投影。中性黑，浅色下也不用强调色——彩色投影会让玻璃看起来是
  /// 一块染了色的小卡，而不是透明的介质。
  static List<BoxShadow> shadowFor(
    BuildContext context, {
    AppGlassStyle style = AppGlassStyle.regular,
    bool emphasized = false,
    Color? accent,
  }) {
    final isDark = AppColors.isDark(context);
    final color = isDark
        ? Colors.black.withValues(alpha: emphasized ? 0.22 : 0.14)
        : Colors.black.withValues(alpha: emphasized ? 0.10 : 0.06);
    return [
      BoxShadow(
        color: color,
        blurRadius: emphasized ? 22 : 16,
        offset: Offset(0, emphasized ? 8 : 5),
      ),
    ];
  }

  static ImageFilter filterFor(AppGlassStyle style) {
    final sigma = blurFor(style);
    return ImageFilter.compose(
      outer: ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.mirror,
      ),
      inner: ColorFilter.matrix(_saturationMatrix(saturate)),
    );
  }

  /// dock 专用：模糊更宽、饱和度更高，底下的内容才不会糊成灰浆。
  static ImageFilter liquidFilter({double blur = 26, double saturation = 1.45}) {
    return ImageFilter.compose(
      outer: ImageFilter.blur(
        sigmaX: blur,
        sigmaY: blur,
        tileMode: TileMode.mirror,
      ),
      inner: ColorFilter.matrix(_saturationMatrix(saturation)),
    );
  }

  /// 5x4 颜色矩阵，围绕 Rec.709 亮度缩放饱和度。
  static List<double> _saturationMatrix(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final ir = 1 - s;
    return <double>[
      ir * r + s,
      ir * g,
      ir * b,
      0,
      0,
      ir * r,
      ir * g + s,
      ir * b,
      0,
      0,
      ir * r,
      ir * g,
      ir * b + s,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
  }
}

/// iOS 式渐隐：顶栏向下淡出、底栏向上淡出，滚动内容不会撞上一条硬边。
enum AppGlassFade { none, down, up }

class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius,
    this.padding,
    this.color,
    this.border,
    this.style = AppGlassStyle.regular,
    this.blur,
    this.boxShadow,
    this.fade = AppGlassFade.none,
    this.vivid = true,
    this.emphasized = false,
    this.alphaScale = 1,
    this.backdrop = true,
    this.blurBehind = false,
    this.clipContent = true,
    this.solidBehind = false,
    this.shareBackdrop = true,
  });

  final Widget child;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;

  /// 可选的基色提示。只用来给某一块面一点色相，透明度仍由 [AppGlassStyle]
  /// 决定，避免一块面比旁边的更实。
  final Color? color;
  final Border? border;
  final AppGlassStyle style;
  final double? blur;
  final List<BoxShadow>? boxShadow;
  final AppGlassFade fade;

  /// 为 false 时不叠饱和度矩阵，滚动时每帧少一次全栏滤镜。
  final bool vivid;

  /// 更亮的边和更深的投影，用于悬浮 chrome。
  final bool emphasized;

  /// 整体透明度倍率（0–1）。
  final double alphaScale;

  /// 是否采样背后的内容做模糊。
  ///
  /// 全 App 只有全屏播放器保留背景模糊，所以默认 false：玻璃面统一是
  /// 「半透明染色 + 高光 + 细边」。为 false 时不建 [BackdropFilter]；染色
  /// 浓度不受这里影响，始终等于设置里选的那一档。
  ///
  /// 另一个用途是「背后是纯色」的大块面（设置页分区卡片）：把底色混上去和
  /// 「模糊一层纯色再混」结果一样，却省掉一整条全宽采样。
  final bool backdrop;

  /// 是否允许真的采样背后做模糊；只有全屏播放器该打开。
  final bool blurBehind;

  /// 是否把内容裁到圆角里。
  ///
  /// 圆角裁剪不是免费的：`ClipRRect` 走抗锯齿裁剪时，渲染器要为**整块面积**
  /// 生成一张覆盖率遮罩，而且这层工作落在「每帧重画」的那一边——滚动时它不会
  /// 被缓存复用。设置页那种「一屏三四张 700pt 高的大卡片」因此会一直按整卡
  /// 面积重做遮罩，中端机上就是持续掉帧。
  ///
  /// 卡片里的内容（文字、图标、开关）本来就不会画到圆角外面，唯一需要裁的是
  /// 水波纹——那一条交给 `InkWell.customBorder` 自己收边即可，不必为了一闪
  /// 而过的涟漪每帧裁整张卡。
  final bool clipContent;

  /// 这块面的背后是**已知的纯色**（页面底色），没有会被透出来的内容。
  ///
  /// 与 [backdrop] 的区别很重要，两者以前被混成同一个开关：
  ///
  /// * [backdrop] 说的是「我背后可能有内容（列表、封面、图片），所以要不要
  ///   采样由虚化档决定」。虚化档 > 0 时采样，用户滑到 100% 能看见透出来的
  ///   东西变糊——这是用户想要的。
  /// * [solidBehind] 说的是「我背后**确定**只有页面底色」。这时「模糊一层纯色
  ///   再混上去」和「直接把这个颜色混上去」在数学上是同一个结果，采样纯属
  ///   白花：每帧一次全宽离屏捕获 + 高斯卷积，换来的像素完全一样。
  ///
  /// 设置页分区卡片是最典型的例子：一屏四五张 700pt 高的整宽卡，背后全是
  /// 纯色页面底。给它们开 [solidBehind] 之后，虚化滑杆拖到 100% 这一页也不
  /// 会多出五六层全宽采样。首页搜索框、榜单行、歌单行同理。
  ///
  /// 判断标准只有一条：**这块面背后会不会有滚动内容经过**。会，就别开。
  final bool solidBehind;

  /// 是否复用外层 [BackdropGroup] 的采样键。
  ///
  /// 叠在滚动内容上方的 chrome 需要独立采样已绘制的卡片，否则同一采样键下
  /// 重叠区域只会呈现一次滤镜结果。默认为 true，保持原有共享采样的性能。
  final bool shareBackdrop;

  @override
  Widget build(BuildContext context) {
    // 「界面不透明度」「虚化」和「正在滚动」都是全局信号，改它们不会让外层
    // 重建；这里直接监听，拖动滑杆/起手滑动时这一块当帧重画。
    final listenables = <Listenable>[
      GlassEffectConfig.surfaceOpacityListenable,
      GlassEffectConfig.surfaceBlurListenable,
      if (!solidBehind && backdrop) GlassScrollActivity.listenable,
    ];
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) => _buildSurface(context),
    );
  }

  Widget _buildSurface(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(16);
    final baseSigma = blur ?? AppGlass.blurFor(style);
    // 设置里的「虚化」只缩放真正下发给引擎的半径，不参与「这块面要不要退化成
    // 实色」的判断——档位为 0 时玻璃面仍然是半透明染色，只是不采样背后，
    // 与这一档上线前的观感完全一致。播放器自带模糊，不叠这一档。
    //
    // 滚动中再乘一个折扣（见 [GlassScrollActivity]）：仍然真实采样，只是
    // 卷积核小一半。**不是**关掉采样——那会让玻璃在滚动的瞬间变成纯透明
    // 混合，用户看得见「玻璃没了」。
    final scrolling = GlassScrollActivity.isScrolling && !blurBehind;
    final scaled = blurBehind
        ? baseSigma
        : GlassEffectConfig.scaleSurfaceBlur(baseSigma);
    final sigma =
        scaled * (scrolling ? GlassScrollActivity.scrollBlurDiscount : 1.0);
    final allowBlur = blurBehind || GlassEffectConfig.userBlurEnabled;
    final base = _baseColor(context);
    final side =
        border ??
        Border.fromBorderSide(
          AppGlass.hairline(context, emphasized: emphasized),
        );
    final content = padding == null
        ? child
        : Padding(padding: padding!, child: child);
    // 玻璃是有底色的 DecoratedBox，ListTile 的水波纹要画在最近的 Material 上。
    // 不给它一层透明 Material，Flutter 会直接断言"ink 可能不可见"，而且点击
    // 反馈会被这层底色盖住。
    final material = Material(type: MaterialType.transparency, child: content);
    // 圆角裁剪只在需要时加，见 [clipContent]。
    Widget clipped(Widget inner) => clipContent
        ? ClipRRect(
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: inner,
          )
        : inner;
    // 简化特效、增强对比度、系统关掉动画：这三种情况都不该再为「看见背后」
    // 付出每帧一次全宽采样，直接按底色混出一块实色。
    if (prefersFlatSurfaces(context) || baseSigma <= 0) {
      final opaque = Color.alphaBlend(
        base.withValues(alpha: 0.94),
        AppColors.scaffold(context),
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          color: opaque,
          borderRadius: radius,
          border: side,
          boxShadow: boxShadow ?? const <BoxShadow>[],
        ),
        child: clipped(material),
      );
    }
    if (solidBehind ||
        (!backdrop &&
            !GlassEffectConfig.userBlurEnabled &&
            !GlassEffectConfig.liquidGlass)) {
      // 背后是纯色页面底：把底色混上去和「模糊一层纯色再混」是同一个结果，
      // 但不用每帧做一次全宽 BackdropFilter + 饱和度矩阵。
      //
      // 两条进入条件语义不同，不能合并成一个开关（见 [solidBehind] 的注释）：
      //
      // * [solidBehind]：调用方**确定**背后是纯色。无论虚化档开到多少都不采样
      //   ——采样纯色再模糊，结果和直接混色逐像素相同，纯属白花。
      // * `!backdrop`：调用方只是「没声明」。这时虚化档 > 0 就当它背后可能有
      //   东西，照常采样——否则用户滑到 100% 这些面对滑杆毫无反应，那正是
      //   「虚化只对迷你播放条生效」的成因。
      // * 液态玻璃：折射本身就要采样背景，与虚化档无关。开着它时即使虚化
      //   拖到 0 也照常走玻璃，否则「开了液态玻璃却看不到折射」会变成一条
      //   没有出处的规则。
      //
      // 静态 `solidBehind` 卡片使用 `AppColors.cardSurface` 作为基底，即便
      // 玻璃不透明度设为 0%，卡片依然保留柔和的纸面抬升层次，不致退化成线框。
      final backing = solidBehind
          ? AppColors.cardSurface(context)
          : AppColors.scaffold(context);
      final flat = Color.alphaBlend(base, backing);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: flat,
          borderRadius: radius,
          border: side,
          boxShadow: boxShadow ?? const <BoxShadow>[],
        ),
        child: clipped(material),
      );
    }
    final glass = ClipRRect(
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: fade == AppGlassFade.none
          ? GlassBackdrop(
              sigma: sigma,
              saturation: vivid ? AppGlass.saturate : null,
              allowBlur: allowBlur,
              shareBackdrop: shareBackdrop,
              radius: uniformGlassRadius(radius),
              legible: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: base,
                  borderRadius: radius,
                  border: side,
                ),
                child: material,
              ),
            )
          : _FadingFrost(
              sigma: sigma,
              fade: fade,
              base: base,
              radius: radius,
              border: side,
              vivid: vivid,
              allowBlur: allowBlur,
              shareBackdrop: shareBackdrop,
              child: material,
            ),
    );
    final shadows =
        boxShadow ??
        (style == AppGlassStyle.bar ||
                (emphasized && style != AppGlassStyle.sheet)
            ? AppGlass.shadowFor(
                context,
                style: style,
                emphasized: emphasized,
                accent: color,
              )
            : const <BoxShadow>[]);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: shadows),
      child: glass,
    );
  }

  /// 玻璃面颜色：[color] 只做轻微色相偏移，不接管透明度。
  Color _baseColor(BuildContext context) {
    final themed = AppGlass.fillColor(
      context,
      style: style,
      emphasized: emphasized,
      alphaScale: alphaScale,
    );
    if (color == null) return themed;
    final nudge = AppColors.isDark(context) ? 0.05 : 0.04;
    return Color.lerp(themed, color!.withValues(alpha: themed.a), nudge)!;
  }
}

class _FadingFrost extends StatelessWidget {
  const _FadingFrost({
    required this.sigma,
    required this.fade,
    required this.base,
    required this.radius,
    required this.border,
    required this.vivid,
    required this.child,
    required this.allowBlur,
    required this.shareBackdrop,
  });

  final double sigma;
  final AppGlassFade fade;
  final Color base;
  final BorderRadius radius;
  final Border border;
  final bool vivid;
  final bool allowBlur;
  final bool shareBackdrop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final down = fade == AppGlassFade.down;
    // 靠近 chrome 的一端保持实，朝滚动边淡出，内容不会以一条线结尾。
    final solid = base;
    final clear = base.withValues(alpha: 0);
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: GlassBackdrop(
                sigma: sigma,
                saturation: vivid ? AppGlass.saturate : null,
                allowBlur: allowBlur,
                shareBackdrop: shareBackdrop,
                // 外层的 ClipRRect 就是这个圆角，着色器照着画才会和外框对齐。
                radius: uniformGlassRadius(radius),
                legible: true,
                child: const ColoredBox(color: Color(0x00000000)),
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              tileMode: TileMode.clamp,
              colors: down ? [solid, clear] : [clear, solid],
            ),
            borderRadius: radius,
            border: border,
          ),
          child: child,
        ),
      ],
    );
  }
}

/// 统一的分组标题行（左侧主标题 + 可选数字胶囊 + 右侧动作区）。
///
/// 全 App 各页面分区标题统一走这一排版，消除不同页面字号/字重/间距各自为政。
class KoyzeSectionHeader extends StatelessWidget {
  const KoyzeSectionHeader({
    super.key,
    required this.title,
    this.count,
    this.trailing,
    this.padding = const EdgeInsets.only(bottom: 10),
  });

  final String title;
  final int? count;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.mutedText(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.sectionTitle(
                      AppColors.secondaryText(context),
                    ),
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.fill(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: AppText.micro(muted).copyWith(
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

