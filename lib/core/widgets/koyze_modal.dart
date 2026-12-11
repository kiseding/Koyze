import 'package:flutter/material.dart';

import '../motion/motion_tokens.dart';
import '../performance/low_memory.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';

/// Koyze 的模态语言：一层压暗 + 一块浮在上面的玻璃面板。
///
/// Material 默认对话框只有一个淡入的不透明纸片，放在这套玻璃界面里会像
/// 贴上去的贴纸。这里改成 Origo-x 的做法：
/// - 遮罩单纯压暗（不再糊背景：全 App 只有播放器保留模糊）；
/// - 面板从 92% 弹到 100%，用带轻微过冲的曲线，收起时直接走 easeIn；
/// - 面板用与 Dock / 弹窗同一套 [GlassSurface]，圆角、边线、投影全部走 token。
Future<T?> showKoyzeDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  String? barrierLabel,
}) {
  final isDark = AppColors.isDark(context);
  final reduce =
      (MediaQuery.maybeOf(context)?.disableAnimations ?? false) ||
      LowMemory.active;
  final scrim = (isDark ? Colors.black : const Color(0xFF11131A)).withValues(
    alpha: isDark ? 0.26 : 0.12,
  );
  final navigator = Navigator.of(context, rootNavigator: true);
  final capturedThemes = InheritedTheme.capture(
    from: context,
    to: navigator.context,
  );
  return navigator.push<T>(
    _KoyzeDialogRoute<T>(
      barrierDismissible: barrierDismissible,
      barrierLabel:
          barrierLabel ??
          MaterialLocalizations.of(context).modalBarrierDismissLabel,
      scrim: scrim,
      reduce: reduce,
      // 这里必须自己补一层 Material。`RawDialogRoute` 不会给页面包
      // Material，而 `MaterialApp` 装在根部的是 debug 用的 `_errorTextStyle`
      // ——红色等宽字，外加一条黄色双下划线。弹窗内容只要没自带 Material，
      // 这套兜底样式就会 merge 到每一行文字上。
      pageBuilder: (context, _, _) => capturedThemes.wrap(
        Material(type: MaterialType.transparency, child: builder(context)),
      ),
    ),
  );
}

/// 居中对话框专用路由：支持独立 280ms 轻弹入场与 180ms 干脆收起，
/// 并复用缓存曲线避免逐帧重建泄漏 `CurvedAnimation`。
class _KoyzeDialogRoute<T> extends RawDialogRoute<T> {
  _KoyzeDialogRoute({
    required super.pageBuilder,
    required super.barrierDismissible,
    required super.barrierLabel,
    required this.scrim,
    required this.reduce,
  }) : super(
         barrierColor: Colors.transparent,
         transitionDuration: reduce ? Duration.zero : MotionDuration.dialog,
       );

  final Color scrim;
  final bool reduce;

  Animation<double>? _cachedParent;
  CurvedAnimation? _pop;
  CurvedAnimation? _veil;

  @override
  Duration get reverseTransitionDuration =>
      reduce ? Duration.zero : MotionDuration.dialogReverse;

  void _ensureCurves(Animation<double> parent) {
    if (identical(_cachedParent, parent) && _pop != null && _veil != null) {
      return;
    }
    _pop?.dispose();
    _veil?.dispose();
    _cachedParent = parent;
    _pop = CurvedAnimation(
      parent: parent,
      curve: MotionCurve.dialogIn,
      reverseCurve: MotionCurve.easeOut,
    );
    _veil = CurvedAnimation(
      parent: parent,
      curve: const Interval(0, 0.55, curve: Curves.easeOut),
      reverseCurve: MotionCurve.easeOut,
    );
  }

  @override
  void dispose() {
    _pop?.dispose();
    _veil?.dispose();
    _pop = null;
    _veil = null;
    _cachedParent = null;
    super.dispose();
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reduce) {
      return Stack(
        fit: StackFit.expand,
        children: [scrimLayer(scrim), child],
      );
    }
    _ensureCurves(animation);
    final pop = _pop!;
    final veil = _veil!;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = pop.value;
        final f = veil.value.clamp(0.0, 1.0);
        final reversing = animation.status == AnimationStatus.reverse;
        final scale = reversing ? 0.94 + 0.06 * t : 0.92 + 0.08 * t;
        final dy = (reversing ? 10.0 : 16.0) * (1 - t);
        return Stack(
          fit: StackFit.expand,
          children: [
            // 只用透明度：遮罩已经负责压暗背景，再去糊一层只是每帧多一次
            // 全屏离屏采样。全 App 只有播放器保留背景模糊。
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: scrim.withValues(alpha: scrim.a * f),
                ),
              ),
            ),
            Opacity(
              opacity: f,
              child: Transform.translate(
                offset: Offset(0, dy),
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.center,
                  child: child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

Widget scrimLayer(Color scrim) => Positioned.fill(
  child: IgnorePointer(child: ColoredBox(color: scrim)),
);

/// 玻璃对话框面板。
///
/// 参数刻意与 `AlertDialog` 保持同名，调用点从系统弹窗迁过来不需要重排
/// 布局；[backgroundColor] 只用来微调玻璃基底，不再提供实色底，
/// [shape] 仅在需要非默认圆角时生效。
class KoyzeDialog extends StatelessWidget {
  const KoyzeDialog({
    super.key,
    this.icon,
    this.title,
    this.content,
    this.actions,
    this.insetPadding = const EdgeInsets.symmetric(
      horizontal: 28,
      vertical: 36,
    ),
    this.contentPadding,
    this.actionsPadding,
    this.actionsAlignment = MainAxisAlignment.end,
    this.scrollable = false,
    this.maxWidth = 400,
    this.backgroundColor,
    this.shape,
    this.clipBehavior,
  });

  final Widget? icon;
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final EdgeInsetsGeometry insetPadding;
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsetsGeometry? actionsPadding;
  final MainAxisAlignment actionsAlignment;
  final bool scrollable;
  final double maxWidth;

  /// Tint hint for the glass base. A solid fill would hide the blurred page
  /// behind the panel, which is the whole point of the material.
  final Color? backgroundColor;

  /// Optional corner override; defaults to the 26pt modal radius.
  final ShapeBorder? shape;
  final Clip? clipBehavior;

  @override
  Widget build(BuildContext context) {
    final radius = _radius(shape);
    final media = MediaQuery.sizeOf(context);
    // 键盘弹起时要把面板整体顶上去，否则带输入框的弹窗会被输入法盖住。
    final insets = insetPadding.resolve(Directionality.of(context));
    final padding = insets.add(
      EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    );
    final maxHeight = (media.height - padding.vertical).clamp(
      160.0,
      media.height,
    );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (icon != null) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: _IconBadge(icon: icon!),
          ),
          const SizedBox(height: 14),
        ],
        if (title != null)
          DefaultTextStyle.merge(
            style: TextStyle(
              color: AppColors.onScaffold(context),
              fontSize: 17,
              height: 1.25,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
            child: title!,
          ),
        if (title != null && content != null) const SizedBox(height: 8),
        if (content != null)
          DefaultTextStyle.merge(
            style: TextStyle(
              color: AppColors.mutedText(context),
              fontSize: 13.5,
              height: 1.45,
              fontWeight: FontWeight.w400,
            ),
            child: content!,
          ),
        if (actions != null && actions!.isNotEmpty) ...[
          const SizedBox(height: 20),
          KoyzeDialogActions(
            alignment: _wrapAlignment(actionsAlignment),
            padding: actionsPadding,
            children: actions!,
          ),
        ],
      ],
    );
    final padded = Padding(
      padding: contentPadding ?? const EdgeInsets.fromLTRB(22, 22, 22, 18),
      child: body,
    );

    return Padding(
      padding: padding,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: SizedBox(
            width: double.infinity,
            child: Semantics(
              scopesRoute: true,
              explicitChildNodes: true,
              namesRoute: title != null,
              // 对话框不在页面里，没有 Material 祖先时 Text 会退回
              // DefaultTextStyle.fallback（丢掉主题字体，中文直接变方块）。
              child: Material(
                type: MaterialType.transparency,
                child: GlassSurface(
                  // iOS modal material: the page remains visible through the
                  // blur; the edge, not a heavy drop shadow, defines the panel.
                  style: AppGlassStyle.sheet,
                  borderRadius: BorderRadius.circular(radius),
                  emphasized: true,
                  color: backgroundColor,
                  border: Border.all(
                    color: AppGlass.hairline(context, emphasized: true).color,
                    width: 0.7,
                  ),
                  boxShadow: const <BoxShadow>[],
                  child: scrollable
                      ? ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: maxHeight - 48,
                          ),
                          child: SingleChildScrollView(child: padded),
                        )
                      : ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: maxHeight - 48,
                          ),
                          child: SingleChildScrollView(
                            physics: const ClampingScrollPhysics(),
                            child: padded,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static double _radius(ShapeBorder? shape) {
    if (shape is RoundedRectangleBorder) {
      final borderRadius = shape.borderRadius;
      if (borderRadius is BorderRadius) return borderRadius.topLeft.x;
    }
    return 26;
  }
}

/// 弹窗统一动作区：主题化按钮 + 自动换行布局。
///
/// [KoyzeDialog] 的 [KoyzeDialog.actions] 内部就是它；自定义弹层主体若需要
/// 自己的动作行（歌词卡片、听歌报告海报等），也用它保证字号、圆角、间距与
/// KoyzeDialog 的动作区完全一致，而不是各自手搓一行按钮。
class KoyzeDialogActions extends StatelessWidget {
  const KoyzeDialogActions({
    super.key,
    required this.children,
    this.alignment = WrapAlignment.end,
    this.padding,
  });

  final List<Widget> children;
  final WrapAlignment alignment;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: dialogActionsTheme(context),
      child: Padding(
        padding: padding ?? EdgeInsets.zero,
        child: Wrap(
          alignment: alignment,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: children,
        ),
      ),
    );
  }
}

/// 把 [KoyzeDialog.actionsAlignment]（MainAxisAlignment 语义）映射到 Wrap
/// 对齐——此前该字段声明了却没接线，动作区永远硬编码靠右。
WrapAlignment _wrapAlignment(MainAxisAlignment alignment) {
  return switch (alignment) {
    MainAxisAlignment.start => WrapAlignment.start,
    MainAxisAlignment.center => WrapAlignment.center,
    MainAxisAlignment.end => WrapAlignment.end,
    MainAxisAlignment.spaceBetween => WrapAlignment.spaceBetween,
    MainAxisAlignment.spaceEvenly => WrapAlignment.spaceEvenly,
    MainAxisAlignment.spaceAround => WrapAlignment.spaceAround,
  };
}

/// Dialog actions sit on a smaller type scale than page buttons and use a
/// pill radius, so the same `TextButton`/`FilledButton` call sites read as
/// iOS-style actions without being rewritten one by one.
///
/// 动作语言：取消/次要 = 扁平 [TextButton]（secondary 色）；主操作 =
/// [FilledButton]（accent 实底 + 白字）；破坏性确认 = [FilledButton] 加
/// `styleFrom(backgroundColor: colorScheme.error)`（error 实底 + 白字）。
ThemeData dialogActionsTheme(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  const size = Size(64, 38);
  const padding = EdgeInsets.symmetric(horizontal: 16, vertical: 9);
  // 必须从主题的 label 样式派生：裸 TextStyle 没有 fontFamily，
  // 中文会掉进引擎兜底字体（渲染成方块）。
  final label = theme.textTheme.labelLarge ?? const TextStyle();
  return theme.copyWith(
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.secondaryText(context),
        minimumSize: size,
        padding: padding,
        textStyle: label.copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        minimumSize: size,
        padding: padding,
        elevation: 0,
        textStyle: label.copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.1,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.onScaffold(context),
        minimumSize: size,
        padding: padding,
        side: BorderSide(color: AppColors.hairline(context)),
        textStyle: label.copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
        ),
      ),
    ),
  );
}

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon});

  final Widget icon;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent.withValues(
          alpha: AppColors.isDark(context) ? 0.16 : 0.11,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: accent, size: 22),
        child: icon,
      ),
    );
  }
}
