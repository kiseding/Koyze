import 'dart:math';

import 'package:flutter/widgets.dart';

bool shouldUseSideNavigation({
  required Size size,
  required Orientation orientation,
  required TargetPlatform platform,
  required bool isWeb,
  bool forceLandscape = false,
}) {
  if (forceLandscape) return true;
  final isDesktop =
      !isWeb &&
      {
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }.contains(platform);
  return isDesktop || orientation == Orientation.landscape;
}

/// Side-rail content width for the current window.
///
/// It grows with the screen instead of staying on one constant, and it keeps
/// enough room for the label and the trailing action button to stay apart.
double sideRailContentWidth(double screenWidth) {
  return (screenWidth * 0.22).clamp(180.0, 320.0);
}

/// Home-tab content width. Wide windows keep an 18% margin and cap at 900.
/// Other root tabs and the mini player use the same measure.
double shellContentWidth(double availableWidth) {
  if (availableWidth >= 720) {
    return min(availableWidth * 0.82, 900.0);
  }
  return availableWidth;
}

/// 识别超宽带鱼屏 / 车载宽屏（如威朗 Pro 10.25 寸 1920×720，8:3 = 2.67:1）。
///
/// 即使左侧独立导航栏占去约 22% 宽度，右侧主视口在各车机 DPI（1.0 / 1.25 /
/// 1.5 / 1.75）下仍保持 `>= 2.0:1` 的超宽纵横比；手机横屏（如 844×390）与
/// 常规 4:3 / 16:10 桌面窗口不命中此分支。
bool isUltraWideViewport(Size size) {
  if (size.height <= 0) return false;
  final ratio = size.width / size.height;
  return size.width >= 860 && size.height >= 300 && ratio >= 2.0;
}

/// 由 [IndependentSideRail] 根据**完整物理窗口**长宽比（>= 2.35）向下注入，
/// 让高 DPI 车机（如 1920×720 @ 2.0x = 960×360，右侧仅 749×360）内的所有页面
/// 也能准确感知 8:3 超宽座舱形态，并共享无顶栏横屏顶部呼吸留白状态。
class UltraWideCockpitScope extends InheritedWidget {
  const UltraWideCockpitScope({
    super.key,
    required this.isUltraWide,
    this.hasInjectedTopInset = false,
    required super.child,
  });

  final bool isUltraWide;
  final bool hasInjectedTopInset;

  static bool of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<UltraWideCockpitScope>()
            ?.isUltraWide ??
        false;
  }

  static bool hasInjectedTopInsetOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<UltraWideCockpitScope>()
            ?.hasInjectedTopInset ??
        false;
  }

  @override
  bool updateShouldNotify(UltraWideCockpitScope oldWidget) =>
      isUltraWide != oldWidget.isUltraWide ||
      hasInjectedTopInset != oldWidget.hasInjectedTopInset;
}

/// 当前页面是否处于 8:3 超宽座舱视口。
bool isUltraWideCockpitOf(BuildContext context) {
  return UltraWideCockpitScope.of(context) ||
      isUltraWideViewport(MediaQuery.sizeOf(context));
}

/// 横屏无顶栏（系统顶部安全区 <= 4）时的统一顶部呼吸留白基准。
///
/// - 1.0× 原生大屏/座舱（高度 >= 540）：`34dp`，左侧栏与右侧内容区顶缘严格齐平；
/// - 1.5× 中等横屏（高度 >= 430）：`22dp`；
/// - 2.0× / 矮横屏（高度 < 430）：`14dp`；
/// - 若存在真实系统状态栏/车机顶栏（`systemTopInset > 4`）：只补轻微呼吸间距。
double landscapeTopBreathingGap({
  required double viewportHeight,
  required double systemTopInset,
}) {
  if (systemTopInset > 4) {
    return systemTopInset + (viewportHeight >= 540 ? 14.0 : 10.0);
  }
  if (viewportHeight >= 540) return 34.0;
  if (viewportHeight >= 430) return 22.0;
  return 14.0;
}

/// 当前横屏页面顶部距窗口上缘的统一呼吸留白（避免与 [IndependentSideRail] 或
/// [MainScaffold] 壳层已消化的顶距重复叠加）。
double landscapeFramelessTopInset(BuildContext context) {
  if (RootShellLayout.topInsetConsumedOf(context)) return 0.0;
  final media = MediaQuery.of(context);
  final systemTop = max(media.padding.top, media.viewPadding.top);
  if (UltraWideCockpitScope.hasInjectedTopInsetOf(context)) {
    return systemTop;
  }
  return landscapeTopBreathingGap(
    viewportHeight: media.size.height,
    systemTopInset: systemTop,
  );
}

/// 横屏底缘呼吸留白（1.0× 大座舱 20dp，较矮横屏 10dp）。
double landscapeFramelessBottomGap(BuildContext context) {
  return MediaQuery.sizeOf(context).height >= 540 ? 20.0 : 10.0;
}

/// Horizontal inset that lines the mini player up with [shellContentWidth].
/// Narrow windows keep the existing floating margin.
double miniPlayerSideInset({
  required double pageWidth,
  required bool usesSideNavigation,
  bool ultraWide = false,
}) {
  if (ultraWide && usesSideNavigation) {
    final target = min(pageWidth - 28.0, 1360.0);
    if (target > 0) {
      return max(14.0, (pageWidth - target) / 2);
    }
  }
  final centered = (pageWidth - shellContentWidth(pageWidth)) / 2;
  if (centered > 0.5) return centered;
  return usesSideNavigation ? 16 : 3;
}

/// Centers [child] in the shared content width.
///
/// 默认沿用 [shellContentWidth]（与悬浮迷你播放条对齐）；双栏分屏详情页、
/// 搜索页与数据看板可显式传 [maxWidth]（例如 `1180`），充分利用平板与桌面
/// 横屏宽度而不被收窄到 802–900pt。在 8:3 超宽车机屏上自动舒展至最高 `1520pt`。
class ShellContentFrame extends StatelessWidget {
  const ShellContentFrame({
    super.key,
    required this.child,
    this.maxWidth,
  });

  final Widget child;

  /// 宽屏自定义最大宽度。为 null 时使用默认 [shellContentWidth]。
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final ultraWide = isUltraWideCockpitOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final limit = maxWidth;
        final effectiveLimit = limit == null
            ? null
            : (ultraWide ? max(limit, 1520.0) : limit);
        final width = effectiveLimit == null
            ? shellContentWidth(constraints.maxWidth)
            : (ultraWide
                  ? min(constraints.maxWidth * 0.97, effectiveLimit)
                  : (constraints.maxWidth >= 960
                        ? min(constraints.maxWidth * 0.94, effectiveLimit)
                        : min(constraints.maxWidth, effectiveLimit)));
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : null;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(width: width, height: height, child: child),
        );
      },
    );
  }
}

/// Layout mode supplied by the root navigation shell.
///
/// Root pages use this only to remove their duplicated compact title bar when
/// the shell already provides persistent navigation chrome on the left.
class RootShellLayout extends InheritedWidget {
  const RootShellLayout({
    super.key,
    required this.usesSideNavigation,
    this.obscuredBottom = 0,
    this.topInsetConsumed = false,
    required super.child,
  });

  final bool usesSideNavigation;

  /// Space covered by the floating mini player. Scrollables add this so the
  /// last item can clear the bar, while the page background continues behind it.
  final double obscuredBottom;

  /// Whether the outer shell ([MainScaffold]) has already applied the landscape
  /// top breathing margin above the root tab content.
  final bool topInsetConsumed;

  static bool usesSideNavigationOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<RootShellLayout>()
            ?.usesSideNavigation ??
        false;
  }

  static double obscuredBottomOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<RootShellLayout>()
            ?.obscuredBottom ??
        0;
  }

  static bool topInsetConsumedOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<RootShellLayout>()
            ?.topInsetConsumed ??
        false;
  }

  @override
  bool updateShouldNotify(RootShellLayout oldWidget) {
    return usesSideNavigation != oldWidget.usesSideNavigation ||
        obscuredBottom != oldWidget.obscuredBottom ||
        topInsetConsumed != oldWidget.topInsetConsumed;
  }
}

class RootHeader {
  const RootHeader({
    required this.title,
    this.titleKey,
    this.actions = const [],
  });

  final String title;
  final Key? titleKey;
  final List<Widget> actions;
}

/// Page titles and portrait header actions, shown in the side rail.
class RootHeaderController extends ChangeNotifier {
  final _headers = List<RootHeader?>.filled(4, null);
  bool _disposed = false;

  RootHeader? headerFor(int index) {
    if (index < 0 || index >= _headers.length) return null;
    return _headers[index];
  }

  void publish(int index, RootHeader header) {
    if (_disposed || index < 0 || index >= _headers.length) return;
    _headers[index] = header;
    notifyListeners();
  }

  void clear(int index) {
    if (_disposed ||
        index < 0 ||
        index >= _headers.length ||
        _headers[index] == null) {
      return;
    }
    _headers[index] = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class RootHeaderScope extends InheritedWidget {
  const RootHeaderScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final RootHeaderController controller;

  static RootHeaderController? maybeOf(BuildContext context) {
    return context.getInheritedWidgetOfExactType<RootHeaderScope>()?.controller;
  }

  @override
  bool updateShouldNotify(RootHeaderScope oldWidget) {
    return controller != oldWidget.controller;
  }
}

/// Publishes the portrait title-bar title and actions into the side rail.
class RootHeaderPublisher extends StatefulWidget {
  const RootHeaderPublisher({
    super.key,
    required this.index,
    required this.title,
    this.titleKey,
    this.actions = const [],
  });

  final int index;
  final String title;
  final Key? titleKey;
  final List<Widget> actions;

  @override
  State<RootHeaderPublisher> createState() => _RootHeaderPublisherState();
}

class _RootHeaderPublisherState extends State<RootHeaderPublisher> {
  RootHeaderController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedulePublish();
  }

  @override
  void didUpdateWidget(covariant RootHeaderPublisher oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedulePublish();
  }

  @override
  void dispose() {
    final controller = _controller;
    final index = widget.index;
    if (controller != null) {
      // 卸载经常发生在整块子树一起重建的时候（横竖屏切换、路由替换），
      // 此刻树是锁着的，直接 clear 会让还在树上的侧栏标脏并触发断言。
      // 延到帧末再清：侧栏这一帧仍显示旧标题，下一帧就被新页面覆盖。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        controller.clear(index);
      });
    }
    super.dispose();
  }

  void _schedulePublish() {
    final controller = RootHeaderScope.maybeOf(context);
    _controller = controller;
    if (controller == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _controller != controller) return;
      controller.publish(
        widget.index,
        RootHeader(
          title: widget.title,
          titleKey: widget.titleKey,
          actions: widget.actions,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
