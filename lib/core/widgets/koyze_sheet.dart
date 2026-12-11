import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import '../motion/motion_tokens.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'artwork_image.dart';
import 'sheet_scroll_behavior.dart';

/// 统一的底部弹窗：从底部进入 + 轻微淡入/上浮 + scrim 平滑出现。
/// 所有 showModalBottomSheet 调用点统一替换，保证 Modal Motion 一致。
///
/// 默认铺磨砂玻璃。调用方若自己包了 [GlassSurface]（或需要完全透明），
/// 传 [backgroundColor] = [Colors.transparent] 并设 [frosted] = false。
///
/// 高度上限避开状态栏 / 灵动岛：顶边至少留出 [padding.top] + [_topGap]。
/// [separateGlassBackdrop] 将面板玻璃画在内容后面的独立层，供内容里的玻璃预览
/// 从父渲染通道采样，避免拿到面板局部纹理后与屏幕坐标错位。
Future<T?> showKoyzeSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  bool isScrollControlled = false,
  bool enableDrag = true,
  bool frosted = true,
  bool useRootNavigator = true,
  bool separateGlassBackdrop = false,
}) {
  final useGlass = frosted && backgroundColor != Colors.transparent;
  // 必须用调用方 context：sheet 内部会 removeTop，padding.top 会变成 0。
  final maxHeight = koyzeSheetMaxHeight(context);
  // 调用方没自己控制高度时，横屏仍会被 Material 限制在屏幕的 9/16，
  // 选项列表会直接底部溢出。这时改成内容多高就多高，放不下再滚动。
  final compactMenu = !isScrollControlled;
  final isDark = AppColors.isDark(context);
  // 弹层不铺满左右：贴边的面板读起来像一次页面跳转，而不是浮在当前页
  // 之上。手机留 12pt，宽屏由下面 constraints 的 640 上限自动居中留白。
  final side = MediaQuery.sizeOf(context).width >= 700 ? 0.0 : _sideGap;
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final localizations = MaterialLocalizations.of(context);
  return navigator.push<T>(
    _KoyzeSheetRoute<T>(
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      barrierLabel: localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
      backgroundColor: Colors.transparent,
      // iOS 的 sheet 只压住背景，不把页面压成一整块黑/灰。
      modalBarrierColor: Colors.black.withValues(alpha: isDark ? 0.26 : 0.12),
      isScrollControlled: true,
      // 拖拽由面板里的 [KoyzeDragToDismiss] 接管：系统弹层的拖拽会被面板里的
      // 滚动组件抢走，按在列表或选项上只能滚内容，面板不动。
      enableDrag: false,
      requestFocus: false,
      useSafeArea: true,
      constraints: BoxConstraints(maxWidth: 640, maxHeight: maxHeight),
      // 圆角交给里面的 GlassSurface 画：面板左右也离屏了，四角必须都是圆的，
      // 只倒上面两个角会留下两条直边贴着页面。
      shape: const RoundedRectangleBorder(),
      sheetAnimationStyle: effectsAnimationStyle(
        duration: MotionDuration.sheet,
        reverseDuration: MotionDuration.sheetReverse,
        curve: MotionCurve.sheetIn,
        reverseCurve: MotionCurve.easeOut,
      ),
      builder: (context) {
        final built = builder(context);
        // 弹窗里的选项行统一一套排版：默认的 ListTile 是 16/56 的 Material
        // 尺寸，放在玻璃里偏松散；收紧到 15 号字、18pt 内边距后与设置页分组
        // 单元格一致。调用方显式写了样式的仍以自己为准。
        final baseTheme = Theme.of(context);
        final rowsTheme = baseTheme.copyWith(
          listTileTheme: ListTileThemeData(
            iconColor: AppColors.mutedText(context),
            textColor: AppColors.onScaffold(context),
            titleTextStyle: baseTheme.textTheme.titleSmall?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: AppColors.onScaffold(context),
            ),
            subtitleTextStyle: baseTheme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: AppColors.mutedText(context),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 18),
            minVerticalPadding: 10,
          ),
          dividerTheme: DividerThemeData(
            color: AppColors.cardBorder(context),
            thickness: 0.6,
            space: 1,
          ),
        );
        // 去掉整块内容二次透明淡入，面板从第一帧即完整承载标题与选项平滑升起，
        // 避免先看到一块空玻璃框再延迟浮字。
        final content = compactMenu ? _CompactSheet(child: built) : built;
        final themed = Theme(
          data: rowsTheme,
          // 弹层里的滚动区一律关掉 iOS 的橡皮筋。
          //
          // 面板本身已经跟着手指走了，如果列表再弹一下，内容相对面板还会多
          // 跑一段（实测 100px 的手指位移：面板 80、内容 118），松手时列表要
          // 用弹簧模拟慢慢缩回——两段运动叠在一起就是那股"弹簧味"。
          // 换成 Clamping 后内容不再拉伸，下滑的位移全部交给面板。
          child: ScrollConfiguration(
            behavior: const SheetScrollBehavior(),
            child: content,
          ),
        );
        Widget panel = themed;
        if (useGlass) {
          final radius = BorderRadius.circular(koyzeSheetRadius);
          final foreground = ClipRRect(borderRadius: radius, child: themed);
          final surface = GlassSurface(
            // Sheet uses a transparent iOS material: the backdrop is the
            // visual fill, while this layer only lifts contrast slightly.
            style: AppGlassStyle.sheet,
            borderRadius: radius,
            color: backgroundColor,
            emphasized: true,
            boxShadow: const <BoxShadow>[],
            child: separateGlassBackdrop ? const SizedBox.expand() : foreground,
          );
          panel = separateGlassBackdrop
              ? Stack(
                  children: [
                    Positioned.fill(child: surface),
                    foreground,
                  ],
                )
              : surface;
        }
        // 底部也留 10pt：只缩左右会让面板像被两条边夹住，底部贴边反而不像
        // 悬浮层。留出这一条后四角都是圆的，与搜索面板同一套「浮层」语言。
        return Padding(
          padding: EdgeInsets.fromLTRB(side, 0, side, _bottomGap),
          // 弹窗路由给的是松散约束（Align + ConstrainedBox），面板必须自己撑满
          // 可用宽度。否则内容本身不拉伸的弹层（只有一行文字的菜单）会缩成
          // 贴着屏幕中间的一条窄带。
          child: SizedBox(
            width: double.infinity,
            child: KoyzeDragToDismiss(
              enabled: enableDrag,
              bottomGap: _bottomGap,
              child: panel,
            ),
          ),
        );
      },
    ),
  );
}

/// 底部弹层专用路由：下滑手势把面板完整拖出屏幕后再 pop 时，把反向时长清零，
/// 避免不可见遮罩继续滞留并拦截底层点击。
class _KoyzeSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _KoyzeSheetRoute({
    required super.builder,
    super.capturedThemes,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.backgroundColor,
    super.shape,
    super.constraints,
    super.modalBarrierColor,
    super.enableDrag,
    required super.isScrollControlled,
    super.requestFocus,
    super.useSafeArea,
    super.sheetAnimationStyle,
  });

  bool dismissLocked = false;

  @override
  bool didPop(T? result) {
    if (dismissLocked) {
      controller?.reverseDuration = Duration.zero;
    }
    return super.didPop(result);
  }
}

/// 弹层圆角。与对话框（26）保持一致，切换弹窗类型时圆角不跳。
/// 调用方自己画面板（`frosted: false` + 自绘 [GlassSurface]）时也要用这个
/// 值，否则弹层家族里会混出两套圆角。
const double koyzeSheetRadius = 26;

/// 弹层里的动作行（播放 / 加入歌单 / 收藏 / 下载…）。
///
/// 不再直接用 ListTile：它的 56dp 行高和裸图标在玻璃面板上显得很"系统"。
/// 这里统一成 36dp 的圆角色块图标 + 15 号标签，行高收到 48，整组行读起来
/// 和设置里的选项面板是同一套语言。
class KoyzeSheetAction extends StatelessWidget {
  const KoyzeSheetAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.tone,
    this.danger = false,
    this.selected = false,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? subtitle;

  /// 图标色块的主色，默认取强调色。
  final Color? tone;
  final bool danger;

  /// 当前生效的选项：标签转强调色，字重加一档。
  final bool selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final accent = danger
        ? Theme.of(context).colorScheme.error
        : (tone ?? AppColors.accentOf(context));
    final primary = AppColors.onScaffold(context);
    final muted = AppColors.mutedText(context);
    const radius = BorderRadius.all(Radius.circular(14));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: accent.withValues(
                      alpha: AppColors.isDark(context) ? 0.18 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 18, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: danger || selected ? accent : primary,
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          letterSpacing: -0.1,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: muted,
                            fontSize: 12,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹层大标题行：一级标题 + 可选副标题 + 圆形关闭键。
///
/// 带封面的歌曲菜单用 [KoyzeSheetHeader]；选项面板（音质、搜索源、语言、
/// 睡眠定时）用这一套：标题走 headline 尺寸，副标题补一句当前状态，
/// 关掉面板的按钮是 36 的圆钮而不是一颗裸叉。
class KoyzeSheetTitle extends StatelessWidget {
  const KoyzeSheetTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.titleAction,
    this.action,
    this.onClose,
    this.closeTooltip,
  });

  final String title;
  final String? subtitle;

  /// 需要自己刷新的副标题（例如倒计时），优先于 [subtitle]。
  final Widget? subtitleWidget;

  /// 紧贴标题右侧的小控件（例如播放列表的"心动模式"）。
  ///
  /// 和 [action] 的区别是位置：这一颗跟标题走，标题短的时候也不会被推到
  /// 面板最右边；[action] 永远贴右，和关闭键排在一起。
  final Widget? titleAction;

  /// 标题右侧、关闭键左侧的附加动作（例如"新建歌单"）。
  final Widget? action;
  final VoidCallback? onClose;

  /// 关闭键的提示文案（无障碍朗读用）。
  final String? closeTooltip;

  @override
  Widget build(BuildContext context) {
    final muted = AppColors.mutedText(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 12, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.onScaffold(context),
                          fontSize: 21,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                    if (titleAction != null) ...[
                      const SizedBox(width: 10),
                      titleAction!,
                    ],
                  ],
                ),
                if (subtitleWidget != null) ...[
                  const SizedBox(height: 3),
                  subtitleWidget!,
                ] else if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: muted,
                      fontSize: 12.5,
                      height: 1.25,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
          if (onClose != null) ...[
            const SizedBox(width: 10),
            KoyzeSheetClose(onTap: onClose!, tooltip: closeTooltip),
          ],
        ],
      ),
    );
  }
}

/// 弹层右上角的圆形关闭键，与标题行、选项面板共用。
///
/// 关闭是这一层面板上唯一的「离开」动作，用 [AppColors.error] 的红。
/// 之前它和旁边的图标按钮都是同一颗次要色圆点，五个按钮排在一起时只能
/// 靠位置去认哪颗是关——而按错的代价是丢掉一层已经填了一半的内容。
/// 红不是「危险」，是「这是出口」：iOS 的 sheet 也把关闭和确认分成两种颜色。
class KoyzeSheetClose extends StatelessWidget {
  const KoyzeSheetClose({super.key, required this.onTap, this.tooltip});

  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final error = AppColors.error;
    final button = Material(
      type: MaterialType.transparency,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            // 淡红底 + 同色描边：和旁边那颗灰底按钮形状一样、颜色完全不同，
            // 一眼就能分出「这颗是关」。纯红图标压在灰底上会显得脏。
            color: error.withValues(alpha: 0.12),
            shape: BoxShape.circle,
            border: Border.all(
              color: error.withValues(alpha: 0.24),
              width: 0.8,
            ),
          ),
          child: Icon(Icons.close_rounded, size: 19, color: error),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// Sheet 顶部的透明拖拽命中区。
///
/// 保留这个组件名是为了让已有弹层的触摸区域和布局不跳变，但不再绘制
/// 粗横线：面板的层级由透明玻璃和细边缘表达，符合 iOS 的轻量材质。
class KoyzeSheetGrabber extends StatelessWidget {
  const KoyzeSheetGrabber({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 12,
      child: Padding(
        padding: margin ?? EdgeInsets.zero,
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// 弹层标题行：封面（或图标）+ 主副标题 + 关闭键。
class KoyzeSheetHeader extends StatelessWidget {
  const KoyzeSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.artwork,
    this.icon,
    this.onClose,
  });

  final String title;
  final String? subtitle;
  final String? artwork;
  final IconData? icon;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.onScaffold(context);
    final muted = AppColors.mutedText(context);
    final hasCover = artwork != null && artwork!.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 40,
                  height: 40,
                  color: AppColors.accentOf(context).withValues(alpha: 0.16),
                  child: hasCover
                      ? ArtworkImage(
                          artwork!,
                          width: 40,
                          height: 40,
                          cacheWidth: 120,
                          fit: BoxFit.cover,
                          deferDuringEntrance: false,
                          errorBuilder: (_, _, _) => Icon(
                            icon ?? Icons.music_note_rounded,
                            size: 19,
                            color: primary,
                          ),
                        )
                      : Icon(
                          icon ?? Icons.music_note_rounded,
                          size: 19,
                          color: primary,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: primary,
                        fontSize: 15,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onClose != null) KoyzeSheetClose(onTap: onClose!),
            ],
          ),
        ),
      ],
    );
  }
}

/// 弹层里分组之间的细分隔。
const SizedBox koyzeSheetActionGap = SizedBox(height: 6);

/// 左右留白：手机上面板不贴边，宽屏由 640 的宽度上限居中留出。
const double _sideGap = 12;

/// 底部留白：让四角都能看见圆角，而不是被屏幕下沿切平。
const double _bottomGap = 10;

/// 弹窗可用高度：屏幕高度减去状态栏（含灵动岛）再留一点空隙。
/// [context] 必须是弹窗弹出之前的页面；sheet 内部 padding.top 会被清掉。
double koyzeSheetMaxHeight(BuildContext context) {
  final media = MediaQuery.of(context);
  final topInset = max(media.padding.top, media.viewPadding.top);
  return max(media.size.height - topInset - _topGap, 200);
}

const double _topGap = 16;

/// 短菜单按内容收缩；超过可用高度时在弹窗内部滚动，而不是底部溢出。
class _CompactSheet extends StatelessWidget {
  const _CompactSheet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(child: child);
  }
}

/// 让弹层「按住任意位置下滑关闭」。
///
/// 系统弹层自带的拖拽只在没被滚动组件盖住的地方生效：面板里放了列表、
/// 或者 [_CompactSheet] 那层 SingleChildScrollView 之后，手指落在内容上
/// 只会滚动内容，面板纹丝不动，看起来就是「只有顶部把手能拖」。
///
/// 这里接管两种来源，合起来就是任意位置：
///   - 手指落在非滚动区域：GestureDetector 直接跟手；
///   - 手指落在滚动区域：滚到顶部后继续下拉（overscroll）才带着面板一起
///     走，和 iOS 的弹层手感一致，正常列表滚动不受影响。
///
/// 松手时超过面板高度三成、或带着明显速度，就继续滑出并关闭；否则回弹。
class KoyzeDragToDismiss extends StatefulWidget {
  const KoyzeDragToDismiss({
    super.key,
    required this.child,
    this.enabled = true,
    this.bottomGap = 0,
  });

  final Widget child;
  final bool enabled;

  /// 面板与屏幕下沿之间的缝隙，滑出时要多走这一段才算真的离开屏幕。
  final double bottomGap;

  @override
  State<KoyzeDragToDismiss> createState() => _KoyzeDragToDismissState();
}

class _KoyzeDragToDismissState extends State<KoyzeDragToDismiss>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  /// 手指松开后的位移；[_settle] 在跑时以插值结果为准。
  double _dy = 0;
  double _from = 0;
  double _to = 0;
  double _panelHeight = 0;
  bool _fromScroll = false;
  bool _dismissing = false;

  double get _display {
    if (!_settle.isAnimating) return _dy;
    // 和搜索面板同一套收尾：不带弹性的缓出，起步就带着手指的速度。
    // 之前的 [MotionCurve.iosSpring] 起点速度为 0，松手后要先顿一下才动。
    final t = MotionCurve.easeOutQuart.transform(_settle.value.clamp(0.0, 1.0));
    return _from + (_to - _from) * t;
  }

  /// 面板完全滑出屏幕所需的位移。高度没量到时按整屏算，宁可多滑一点，
  /// 也不要只挪一小段就交给路由，那样看起来像回到原位又突然消失。
  double get _travel =>
      (_panelHeight > 0 ? _panelHeight : MediaQuery.sizeOf(context).height) +
      widget.bottomGap;

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  void _beginDrag() {
    if (!widget.enabled || _dismissing) return;
    if (_settle.isAnimating) {
      _dy = _display;
      _settle.stop();
    }
    _measurePanel();
  }

  /// 量面板高度，用于换算「拖了百分之多少」和滑出屏幕所需的位移。
  ///
  /// 不能只在手势起点量：手指落在列表上时竖滑会被内部 Scrollable 抢走，
  /// `onVerticalDragStart` 根本不会触发，[_panelHeight] 会一直是 0。
  /// 那样 [_travel] 只剩底缝那 10pt，松手时面板先往上挪一小段、再被路由
  /// 抽走，看着就是「回弹一下才离开」。所以每次用到之前都补量一次。
  void _measurePanel() {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize && box.size.height > 0) {
      _panelHeight = box.size.height;
    }
  }

  void _dragBy(double delta) {
    if (!widget.enabled || _dismissing || delta == 0) return;
    if (_settle.isAnimating) {
      _dy = _display;
      _settle.stop();
    }
    if (_panelHeight <= 0) _measurePanel();
    final next = (_dy + delta).clamp(0.0, double.infinity);
    if (next == _dy) return;
    setState(() => _dy = next);
  }

  void _endDrag(double velocity) {
    if (!widget.enabled || _dismissing) return;
    _fromScroll = false;
    _measurePanel();
    final display = _display;
    // 量不到高度时按整屏算阈值，避免 0 让「拖一点就关」。
    final base = _panelHeight > 0
        ? _panelHeight
        : MediaQuery.sizeOf(context).height;
    // 只有向下拖才会产生位移，所以速度取绝对值就够判断「甩」。
    final flick = velocity.abs() > 700;
    if (display > 0 && (flick || display > base * 0.32)) {
      _dismissing = true;
      unawaited(_animateTo(_travel, velocity: velocity.abs()));
      return;
    }
    if (display > 0) {
      unawaited(_animateTo(0, pop: false, velocity: velocity.abs()));
    }
  }

  Future<void> _animateTo(
    double target, {
    bool pop = true,
    double velocity = 0,
  }) async {
    _from = _display;
    _to = target;
    // 收尾时长跟着拖拽幅度与甩动速度走：快甩时顺势迅速离开，轻拖回弹也更干脆。
    final span = (_to - _from).abs();
    final ratio = _travel <= 0 ? 1.0 : (span / _travel).clamp(0.0, 1.0);
    final speedFactor = velocity > 700
        ? (700 / velocity).clamp(0.5, 1.0)
        : 1.0;
    _settle.duration = motionDuration(
      context,
      Duration(milliseconds: ((110 + ratio * 130) * speedFactor).round()),
    );
    await _settle.forward(from: 0);
    if (!mounted) return;
    setState(() {
      _dy = target;
      _settle.reset();
    });
    if (pop) {
      final route = ModalRoute.of(context);
      if (route is _KoyzeSheetRoute) {
        route.dismissLocked = true;
      }
      Navigator.of(context).pop();
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (!widget.enabled || _dismissing) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is OverscrollNotification) {
      final dy = notification.dragDetails?.delta.dy;
      if (dy != null && dy > 0) {
        _fromScroll = true;
        _dragBy(dy);
        return true;
      }
    } else if (notification is ScrollUpdateNotification) {
      // iOS 的 Bouncing 物理不发 Overscroll，到顶后继续下拉走 ScrollUpdate。
      final dy = notification.dragDetails?.delta.dy;
      if (dy == null) return false;
      final metrics = notification.metrics;
      final atTop = metrics.pixels <= metrics.minScrollExtent + 0.5;
      if (atTop && (dy > 0 || _dy > 0)) {
        _fromScroll = true;
        _dragBy(dy);
        return true;
      }
    } else if (notification is ScrollEndNotification && _fromScroll) {
      // 滚动触发的拖拽从 ScrollEndNotification 里拿速度，方向和手指相反，
      // 所以 [_endDrag] 里只看绝对值。
      _fromScroll = false;
      _endDrag(notification.dragDetails?.primaryVelocity ?? 0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final child = !widget.enabled
        ? widget.child
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (_) => _beginDrag(),
            onVerticalDragUpdate: (details) => _dragBy(details.delta.dy),
            onVerticalDragEnd: (details) =>
                _endDrag(details.primaryVelocity ?? 0),
            onVerticalDragCancel: () => _endDrag(0),
            child: widget.child,
          );
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      // 必须由 [_settle] 驱动重建：位置是在 build 里读的，没有 listener 的话
      // 收尾动画整段都不会画出来，面板会原地停满时长再一帧跳到终点。
      child: AnimatedBuilder(
        animation: _settle,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, _display), child: child),
        child: child,
      ),
    );
  }
}
