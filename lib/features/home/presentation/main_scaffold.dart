import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';

import '../../../core/animations/micro_animations.dart';
import '../../../core/motion/motion_tokens.dart';
import '../../../core/player_route_progress.dart' show PlayerCoverageGate;
import '../../../l10n/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/effect_policy.dart';
import '../../car_mode/presentation/car_mode_provider.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/frosted_tab_header.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../core/widgets/root_tab_bar.dart';
import '../../cloud/presentation/cloud_provider.dart';
import '../../player/presentation/widgets/mini_player.dart';
import 'widgets/mini_bar.dart';

class MainScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;
  final ValueChanged<int>? onBranchTap;

  const MainScaffold({
    super.key,
    required this.navigationShell,
    this.onBranchTap,
  });

  @override
  ConsumerState<MainScaffold> createState() => _MainScaffoldState();
}

/// Titles and actions published by the four tabs, read by the side rail.
final rootHeaderController = RootHeaderController();

/// Active shell tab. Updated by [MainScaffold], including while a page
/// covers the right pane.
final rootBranchIndex = ValueNotifier<int>(0);

/// 顶栏此刻该显示哪一页的标题与动作按钮。
///
/// 它**不是**路由的 currentIndex。点击 tab / 横滑时，目标页在补间一开始就
/// 跟着手指进来了，而路由要等补间跑完才 `goBranch`——中间这 300~400ms 里
/// 顶栏还挂着上一页的动作：看着榜单卡片已经铺满屏幕，右上角那颗「榜单设置」
/// 却要再等一下才冒出来，在那之前根本点不到。
///
/// [SwipeBranchContainer] 在「决定去目标页」的那一刻（手指抬起判定通过、
/// 或点击动画起跑）就把它切过去；被重新按住 / 取消时退回当前页。
final rootHeaderBranchIndex = ValueNotifier<int>(0);

class _MainScaffoldState extends ConsumerState<MainScaffold> {
  /// 页面玻璃共用的背景捕获 key，必须跨帧稳定。
  final BackdropKey _pageBackdropKey = BackdropKey();

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final media = MediaQuery.of(context);
    final usesSideNavigation = shouldUseSideNavigation(
      size: media.size,
      orientation: media.orientation,
      platform: defaultTargetPlatform,
      isWeb: kIsWeb,
      forceLandscape: ref.watch(landscapeShellProvider),
    );
    // `padding` can exclude an overlaid system bar on edge-to-edge platforms.
    // Keep the existing iOS layout, while using the larger stable inset when
    // Flutter reports one through `viewPadding`.
    final bottomInset = media.padding.bottom > media.viewPadding.bottom
        ? media.padding.bottom
        : media.viewPadding.bottom;
    // 竖屏底部只有一条迷你播放条，几何与播放页 morph 共用同一份数字。
    final miniBar = KoyzeMiniBarMetrics(
      screen: media.size,
      bottomInset: bottomInset,
    );
    final trailingInset = media.padding.right > media.viewPadding.right
        ? media.padding.right
        : media.viewPadding.right;
    // Landscape content must clear the rounded screen corner, not only the
    // reported inset. Pages add their own small padding inside this gutter.
    final contentRightInset = usesSideNavigation
        ? (trailingInset > 20 ? trailingInset : 20.0)
        : 0.0;
    // 竖屏顶部有一根毛玻璃标题栏，它自己吃掉状态栏高度；横屏/桌面走侧栏时
    // 那根栏不画，页面只按「没有标题栏」留十来点间距——于是右上角的搜索框
    // 直接顶到状态栏下沿，读起来像内容压在了系统栏上。这里把状态栏安全区
    // 补到壳层上，页面的间距就变成「状态栏下面再留一段」。
    // 迷你播放条是另一个 Positioned 层，位置不受这段内边距影响。
    final topInset = media.padding.top > media.viewPadding.top
        ? media.padding.top
        : media.viewPadding.top;
    final contentTopInset = usesSideNavigation
        ? landscapeTopBreathingGap(
            viewportHeight: media.size.height,
            systemTopInset: topInset,
          )
        : 0.0;
    // The side rail is outside this navigator, and the media size already
    // excludes it. Do not reserve the rail width a second time.
    const sideRailWidth = 0.0;
    // 横屏/桌面没有底部导航：迷你播放条仍是一张完整卡片；竖屏是横跨
    // 内容区的一条玻璃栏。
    final miniHeight = usesSideNavigation
        ? kMiniBarFloatingHeight
        : kMiniBarHeight;
    final miniBottom = usesSideNavigation
        ? bottomInset + kMiniBarBottomGap
        : miniBar.bottom;
    final selectedIndex = navigationShell.currentIndex;
    if (rootBranchIndex.value != selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (rootBranchIndex.value != selectedIndex) {
          rootBranchIndex.value = selectedIndex;
        }
      });
    }
    final chromeBottom = usesSideNavigation
        ? miniBottom + miniHeight + 8.0
        : miniBar.contentObstruction;
    final pageWidth = media.size.width - sideRailWidth - contentRightInset;
    final ultraWide = isUltraWideCockpitOf(context);
    final miniInset = miniPlayerSideInset(
      pageWidth: pageWidth,
      usesSideNavigation: usesSideNavigation,
      ultraWide: ultraWide,
    );

    void onBranchTap(int index) {
      if (widget.onBranchTap != null) {
        widget.onBranchTap!(index);
      } else {
        widget.navigationShell.goBranch(index);
      }
    }

    final shell = GlassScrollObserver(
      child: RootShellLayout(
        usesSideNavigation: usesSideNavigation,
        // 底部 chrome 不再"占位"：页面一直画到屏幕底边，dock 是浮在上面
        // 的一层液态玻璃，滚动内容从它后面经过并透出来。各根页面用这个
        // 高度给自己的滚动列表留出底部安全距离。
        obscuredBottom: chromeBottom,
        topInsetConsumed: contentTopInset > 0,
        child: navigationShell,
      ),
    );

    // 顶部栏固定在壳层里，不跟着页面走。四个根页面只把标题和动作
    // 发布到 rootHeaderController，栏本身在这里渲染一次——切 tab 时
    // 页面在下面横移，栏原地不动，只有文字和药丸换位置。
    // 页面内所有玻璃共用一次背景捕获（见 GlassBackdrop 的类注释）。
    // key 必须跨帧稳定：每次 build 新建 BackdropKey 等于每帧换一组，
    // 引擎就又要重新分组，反而更贵。
    //
    // 迷你条刻意留在这个 group 之外——它浮在页面之上，会压到页面玻璃，
    // 重叠的玻璃共用同一个捕获会丢掉一层模糊。
    final chrome = BackdropGroup(
      backdropKey: _pageBackdropKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          shell,
          if (!usesSideNavigation)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<int>(
                // 顶栏跟的是「视觉上的当前页」，不是路由索引：过渡一旦
                // 决定去目标页就换过来，右上角的动作按钮和页面同一帧
                // 到位，落地的瞬间就能点。
                valueListenable: rootHeaderBranchIndex,
                builder: (context, chromeIndex, _) {
                  return ListenableBuilder(
                    listenable: rootHeaderController,
                    builder: (context, _) {
                      final header = rootHeaderController.headerFor(
                        chromeIndex,
                      );
                      return FrostedTabHeader(
                        // 竖屏里标题不再渲染：选中的那个 tab 展开后就是
                        // 这一页的名字，再写一遍大标题只是重复。title 仍
                        // 传过去，回退标题栏（推送页）才用得到。
                        title: header?.title ?? '',
                        titleKey: header?.titleKey,
                        actions: header?.actions ?? const [],
                      );
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );

    // 全屏播放器打开/关闭时这里整块不动：顶栏与迷你条留在原位，展开与
    // 收拢的 morph 由播放器路由自己负责。早先按播放器进度在最后 8% 把
    // chrome 上移并淡出，只有两帧就走完，肉眼就是 Tab 栏「唰」地闪一下
    // 消失在顶上——用户不要这个隐藏动作。
    final content = Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.only(
              right: contentRightInset,
              top: contentTopInset,
            ),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: contentTopInset > 0,
              removeRight: contentRightInset > 0,
              child: chrome,
            ),
          ),
        ),
        Positioned(
          left: usesSideNavigation ? miniInset : kMiniBarSideMargin,
          right: usesSideNavigation
              ? contentRightInset + miniInset
              : kMiniBarSideMargin,
          bottom: miniBottom,
          child: MiniPlayer(floating: usesSideNavigation, alwaysShow: true),
        ),
      ],
    );

    // 播放器完全展开覆盖屏幕时休眠底层壳层，跳过被遮挡页面的绘制与后台 Ticker。
    final gatedContent = PlayerCoverageGate(child: content);

    return PopScope(
      canPop: selectedIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selectedIndex != 0) {
          onBranchTap(0);
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: RootTabScope(
          selectedIndex: selectedIndex,
          onTap: onBranchTap,
          child: RootHeaderScope(
            controller: rootHeaderController,
            child: gatedContent,
          ),
        ),
      ),
    );
  }
}

/// 双页跟手滑动：目标页从侧边跟入，松手后顺势切完，不再弹回/闪跳。
class SwipeBranchContainer extends StatefulWidget {
  final int currentIndex;
  final List<Widget> children;
  final void Function(int index) onSelect;

  const SwipeBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
    required this.onSelect,
  });

  @override
  State<SwipeBranchContainer> createState() => SwipeBranchContainerState();
}

/// 松手补间的弹簧：略过阻尼（ζ≈1.08），不回弹但保留手指速度。
const _kSettleSpring = SpringDescription(mass: 1, stiffness: 340, damping: 40);

/// 松手速度超过这个值就翻页（px/s）。比原来的 400 低——有了弹簧，
/// 轻挑一下就能顺着惯性过去，不必甩得那么用力。
const double _kFlickVelocity = 320;

/// 松手速度上限（页/秒）：极端甩动时不让页面一次甩出好几屏。
const double _kMaxPagesPerSecond = 9;

class SwipeBranchContainerState extends State<SwipeBranchContainer>
    with SingleTickerProviderStateMixin {
  /// 视口左缘落在第几页——整个容器**唯一**的位移状态。
  ///
  /// 放入 [ValueNotifier] 后，每一帧拖动/弹簧补间只更新图层偏移，不再触发
  /// 整棵容器子树（MediaQuery / RawGestureDetector / Stack）60~120Hz 重建；
  /// 仅当可见的相邻页对 `(base, moving)` 变化时才调用 `setState`。
  final ValueNotifier<double> _positionNotifier = ValueNotifier<double>(0);
  static final ValueNotifier<double> _idlePosition = ValueNotifier<double>(0);
  double get _position => _positionNotifier.value;
  set _position(double value) => _positionNotifier.value = value;

  int _renderedBase = 0;

  /// 起手时的坐标：用来判断这一下拖了多远、往哪边拖。
  double _dragOrigin = 0;

  bool _dragging = false;
  bool _animating = false;
  bool _usesSideNavigation = false;

  /// 每次新手势 / 新补间递增。旧的补间回来时用它判断自己是否已过期，
  /// 过期就不再提交结果（否则会把手势中途接管的页又切走）。
  int _epoch = 0;

  /// 无界控制器：坐标由 [SpringSimulation] 直接驱动。
  ///
  /// 之前是固定 280ms + easeOutCubic：松手瞬间曲线从零速度起步，页面会先
  /// 顿一下再加速，而且不管还剩多少距离都走满 280ms。改成弹簧后松手速度
  /// 被继承下来，剩得少就收得快，才是 iOS 那种「接着滑」的手感。
  late final AnimationController _anim;

  int get _count => widget.children.length;

  /// 离得最近、也是这次手势会落回去的那一页。
  int get _restingIndex => _count == 0 ? 0 : _position.round() % _count;

  void _writeSharedValue<T>(ValueNotifier<T> notifier, T value) {
    if (notifier.value == value) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && notifier.value != value) notifier.value = value;
      });
    } else {
      notifier.value = value;
    }
  }

  @override
  void initState() {
    super.initState();
    _position = widget.currentIndex.toDouble();
    _renderedBase = _position.floor();
    _anim = AnimationController.unbounded(vsync: this)..addListener(_tick);
    // 壳层可能是被深链直接建在某一页上的：先把顶栏对齐到当前页，
    // 免得第一帧显示上一页残留的动作按钮。
    _writeSharedValue(rootHeaderBranchIndex, widget.currentIndex);
  }

  @override
  void dispose() {
    _anim.removeListener(_tick);
    _anim.dispose();
    _positionNotifier.dispose();
    super.dispose();
  }

  void _updatePosition(double next) {
    if (_position == next) return;
    _position = next;
    final nextBase = next.floor();
    if (nextBase != _renderedBase) {
      setState(() => _renderedBase = nextBase);
    }
    _syncDragProgress();
  }

  void _tick() {
    if (!mounted) return;
    _updatePosition(_anim.value);
  }

  @override
  void didUpdateWidget(covariant SwipeBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      // 路由换页了（我们自己的 onSelect，或深链 / 返回）。补间若还在跑，
      // 说明是外部改的地址：必须硬切，否则 URI 已经到了 /settings，屏幕上
      // 还停着首页。
      _epoch++;
      _anim.stop();
      _animating = false;
      _dragging = false;
      _position = widget.currentIndex.toDouble();
      _renderedBase = _position.floor();
      _writeSharedValue<double?>(rootBranchDragPosition, null);
      _writeSharedValue<int>(rootHeaderBranchIndex, widget.currentIndex);
    }
  }

  /// 把页面坐标原样交给 tab 条。
  ///
  /// 不再折算成「朝相邻页的进度」（那样要钳在 ±1）：连续快甩时手指会在上一次
  /// 补间没跑完时又起手，`_position` 可能已经越过整页（比如 1.2），而路由还停在
  /// 0——钳位会让胶囊冻在「下一页已张开」那一帧，直到落定才跳过去，看着就是
  /// 切换动效被省略。绝对坐标交给 tab 条自己按 floor/frac 取相邻两颗，滑几页
  /// 就跟几页。
  void _syncDragProgress() {
    if (_count == 0 || rootBranchDragPosition.value == _position) return;
    rootBranchDragPosition.value = _position;
  }

  /// 用弹簧把坐标收向 [end]，[velocity] 是换算成「页/秒」的松手速度。
  ///
  /// 返回 false 表示这段补间被新手势打断了，调用方不要再提交切页结果。
  Future<bool> _settleTo(double end, double velocity) async {
    final epoch = ++_epoch;
    if (reduceMotion(context)) {
      _anim.value = end;
      setState(() {
        _dragging = false;
        _animating = true;
        _position = end;
      });
      return epoch == _epoch;
    }
    setState(() {
      _dragging = false;
      _animating = true;
    });
    final simulation = SpringSimulation(
      _kSettleSpring,
      _position,
      end,
      velocity.clamp(-_kMaxPagesPerSecond, _kMaxPagesPerSecond).toDouble(),
    );
    await _anim.animateWith(simulation);
    if (!mounted || epoch != _epoch) return false;
    _anim.value = end;
    return true;
  }

  Future<void> _finish(double width, double velocityPx) async {
    if (_animating || _count == 0) return;
    // 手指速度换算成「页/秒」：正数 = 朝下一页。
    final velocity = width > 0 ? -velocityPx / width : 0.0;
    final delta = _position - _dragOrigin;
    final flick = width > 0 ? _kFlickVelocity / width : 1.0;

    // 拖过 20%，或者甩得够快就翻页。落点取离得最近的整页——判定做成一个
    // 常数偏置：往行进方向多挪 30% 再四舍五入，等于「过了 20% 就认」。
    double bias = 0;
    if (velocity.abs() > flick) {
      bias = 0.5 * velocity.sign;
    } else if (delta.abs() > 0.2) {
      bias = 0.3 * delta.sign;
    }
    final target = (_position + bias).roundToDouble();
    final index = target.round() % _count;

    if (index == widget.currentIndex) {
      // 弹回原页（或被接管的那段补间本来就朝这一页）：坐标归位即可。
      // 路由没变，顶栏也就停在原页。
      rootHeaderBranchIndex.value = index;
      if (!await _settleTo(target, velocity)) return;
      if (!mounted) return;
      setState(() {
        _animating = false;
        _dragging = false;
        _position = index.toDouble();
      });
      rootBranchDragPosition.value = null;
      return;
    }

    // 手指抬起的这一帧就把顶栏换成目标页的：此时页面正顺着惯性滑进来，
    // 右上角的动作按钮和它同时到位，落地的瞬间就能点。
    rootHeaderBranchIndex.value = index;
    if (!await _settleTo(target, velocity)) return;
    if (!mounted) return;
    setState(() {
      _animating = false;
      _dragging = false;
      // 归一化：坐标停在 0..count-1，循环切换才不会一路滚下去。
      _position = index.toDouble();
    });
    // 先把 tab 条钉到目标，再撤掉坐标：两步在同一帧里完成，胶囊不会先弹
    // 回旧 tab、再从 0 重播一遍展开动画（那正是"切完又跳一下"的来源）。
    rootBranchSettle.value = index;
    rootBranchDragPosition.value = null;
    widget.onSelect(index);
  }

  Future<void> select(int target) async {
    if (target < 0 || target >= _count) return;
    // 补间还没跑完就点了别的 tab：接管，不要吞掉这一下。
    if (_animating) {
      _epoch++;
      _anim.stop();
      _animating = false;
    }
    final origin = _position.roundToDouble();
    final current = origin.round() % _count;
    // 最短方向：循环时末页到首页只隔一页，不该横穿整条栏。
    var delta = (target - current) % _count;
    if (delta > _count ~/ 2) delta -= _count;

    if (delta == 0) {
      // 点的就是当前页（或手指刚滑到一半又想点回来）：收回原位。
      if (!await _settleTo(origin, 0)) return;
      if (!mounted) return;
      setState(() {
        _animating = false;
        _dragging = false;
        _position = current.toDouble();
      });
      rootBranchDragPosition.value = null;
      widget.onSelect(current);
      return;
    }

    // 点击也是「页面开始滑 = 顶栏开始换」：动作按钮随页面一起进场，
    // 而不是等补间跑完、路由切过去之后才补上。
    rootHeaderBranchIndex.value = target;
    if (!await _settleTo(origin + delta, 0)) return;
    if (!mounted) return;
    setState(() {
      _animating = false;
      _dragging = false;
      _position = target.toDouble();
    });
    // 先把 tab 条钉到目标，再撤掉坐标：两步在同一帧里完成，胶囊不会先弹
    // 回旧 tab、再从 0 重播一遍展开动画（那正是"切完又跳一下"的来源）。
    rootBranchSettle.value = target;
    rootBranchDragPosition.value = null;
    widget.onSelect(target);
  }

  /// 输入框已聚焦：整页卸横滑，避免误滑关盘。
  /// 不读 viewInsets：键盘动画中 MediaQuery 变化会 rebuild 手势树，
  /// 在 iOS 首焦过程中足以把输入法打掉。
  bool get _imeActive {
    return FocusManager.instance.primaryFocus?.context
            ?.findAncestorStateOfType<EditableTextState>() !=
        null;
  }

  /// 根因：父级 HorizontalDrag 只要 addAllowedPointer，就会进 gesture arena，
  /// 与 TextField 首击抢手势 → iOS 输入法秒关。落在可编辑区域时直接不参赛。
  bool _shouldParticipateInSwipe(Offset globalPosition) {
    // 侧边栏（横屏/桌面）模式走纵向导航，停用横滑切页，避免触控板/横向滚动误切 tab。
    if (_usesSideNavigation) return false;
    // 补间进行中也参赛：按住就能打断、接着拖，这是 iOS 的手感。
    // 中断判定在 onStart 里做（那时才赢下 arena，不会误打断一次点击）。
    if (_imeActive) return false;
    if (_hitTestEditable(globalPosition)) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    _usesSideNavigation = RootShellLayout.usesSideNavigationOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final count = widget.children.length;
    if (count == 0) return const SizedBox.shrink();
    final moving = _dragging || _animating;

    // 渲染用的两页：floor 那页贴着左缘，next 那页从右边补进来。坐标是
    // 连续的，可以是负数（往右滑）或超过页数（循环），取模之后仍然是
    // 正确的一对，所以「滑到一半再滑」不需要任何重定基准的动作。
    final base = _position.floor();
    _renderedBase = base;
    final current = base % count;
    final neighbor = (base + 1) % count;

    // 页内纵向列表的 touchSlop 单独抬到 30（Android 上报 8、iOS/鸿蒙回退 18）。
    //
    // 为什么必须抬：Flutter 的 arena 是「谁先越过自己的 slop 谁赢」，同一个
    // 事件里两边都越界时按命中顺序派发——内层列表先拿到，于是判给列表。安卓
    // 上列表只要 8px 就赢，横滑却要 16；鸿蒙采样粗，一次事件就跳 20~40px，
    // 横纵必然同帧双双越界，横滑直接变成「谁都没动」（列表只认纵向位移）。
    // 抬到 30 等于给两边留出余量：常见的 10~26px 单帧位移下，列表还没到线，
    // 我们先认领。
    //
    // 代价是列表自己要 30px 才起滚——但纵向手势会被识别器在 12px 时主动
    // 认输（见 _AxisLockedSwipeGestureRecognizer），列表随即直接赢下 arena，
    // 所以这 30 实际只在「识别器没参赛」的场景（输入框聚焦、气泡页）生效。
    final stack = MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 30)),
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 每页在树上占一个**固定位置**，起手/落手只改 offstage 和位移。
            // 之前是「静止时挂 N 个 Offstage，滑动时换成另外两个 Transform」，
            // 子树结构一变，全部页面的 element 就被销毁重建一次——一次滑动
            // 起手和落手各卡一帧，这才是"慢半拍"的主因。
            for (var i = 0; i < count; i++)
              _buildLayer(
                i,
                base: base,
                current: current,
                neighbor: neighbor,
                width: width,
                moving: moving,
              ),
          ],
        ),
      ),
    );

    // 始终挂载识别器，但 addAllowedPointer 在 TextField/已聚焦时直接 return，
    // 不进 arena。禁止在聚焦时拆掉 GestureDetector（子树结构突变也会关盘）。
    return RawGestureDetector(
      gestures: <Type, GestureRecognizerFactory>{
        _AxisLockedSwipeGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<
              _AxisLockedSwipeGestureRecognizer
            >(
              () => _AxisLockedSwipeGestureRecognizer(
                debugOwner: this,
                shouldParticipate: _shouldParticipateInSwipe,
                supportedDevices: {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.trackpad,
                },
              ),
              (_AxisLockedSwipeGestureRecognizer instance) {
                // ignore: invalid_use_of_protected_member
                instance.gestureSettings = const DeviceGestureSettings(
                  // 只用来算甩动的最小距离（considerFling）。方向判定在
                  // 识别器内部按累积位移做，见 _AxisLockedSwipeGestureRecognizer。
                  touchSlop: 16,
                );
                instance
                  // 从按下点算起：否则识别成功时页面比手指永久落后一个
                  // slop（16px），整段拖动都是"差半拍"。
                  ..dragStartBehavior = DragStartBehavior.down
                  ..onStart = (details) {
                    // 补间还没跑完就重新按住：立刻接管，坐标停在原地继续拖。
                    // 这里**不重定基准**——位置就是位置，下一次松手从它算。
                    if (_animating) {
                      _epoch++;
                      _anim.stop();
                      _animating = false;
                      // 顶栏退回屏幕上这一页：刚才决定要走了，现在又被
                      // 按住，最后可能滑回原页，动作按钮不能先跳过去。
                      rootHeaderBranchIndex.value = _restingIndex;
                    }
                    _dragOrigin = _position;
                    setState(() => _dragging = true);
                  }
                  ..onUpdate = (details) {
                    if (!_dragging || width <= 0) return;
                    _updatePosition(_position - details.delta.dx / width);
                  }
                  ..onEnd = (details) {
                    if (_animating) return;
                    _finish(width, details.primaryVelocity ?? 0);
                  }
                  // 只有真正拖动过的指针才需要收尾：点击时横向识别器会被
                  // 判负并回调 onCancel，若在这里也跑一次归位动画，就会在
                  // 同一帧把 _animating 置为 true，把随后的 tab 点击吞掉。
                  ..onCancel = () {
                    if (_animating || !_dragging) return;
                    _finish(width, 0);
                  };
              },
            ),
      },
      behavior: HitTestBehavior.translucent,
      child: stack,
    );
  }

  /// 单页图层。位置固定，只有 offstage 与位移随手势变化。
  Widget _buildLayer(
    int i, {
    required int base,
    required int current,
    required int neighbor,
    required double width,
    required bool moving,
  }) {
    final isCurrent = i == current;
    final isNeighbor = moving && i == neighbor && neighbor != current;
    final hidden = !isCurrent && !isNeighbor;
    // 这一层是横滑不掉帧的关键：包一层 RepaintBoundary 后页面缓存为独立图层；
    // 隐藏页监听静止常量 notifier，活跃页监听 _positionNotifier，保持树结构
    // 恒定（不重建子页 Element），拖动/补间期间仅更新活跃页 Transform 偏移。
    return Offstage(
      offstage: hidden,
      child: TickerMode(
        // 滑入中的邻居页保持 ticker 运行（和原先一致），隐藏页停表。
        enabled: !hidden,
        child: ValueListenableBuilder<double>(
          valueListenable: hidden ? _idlePosition : _positionNotifier,
          child: RepaintBoundary(child: widget.children[i]),
          builder: (context, pos, child) {
            if (hidden) {
              return Transform.translate(offset: Offset.zero, child: child);
            }
            final fraction = (pos - base).clamp(0.0, 1.0);
            final offset = isCurrent
                ? -fraction * width
                : (1 - fraction) * width;
            return Transform.translate(offset: Offset(offset, 0), child: child);
          },
        ),
      ),
    );
  }

  bool _hitTestEditable(Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return false;
    final local = box.globalToLocal(globalPosition);
    final result = BoxHitTestResult();
    if (!box.hitTest(result, position: local)) return false;
    for (final entry in result.path) {
      final t = entry.target;
      if (t is RenderEditable) return true;
    }
    return false;
  }
}

/// 只在「方向确实是横的」时才认领手势的横滑识别器。
///
/// 旧实现直接继承 `HorizontalDragGestureRecognizer`，胜负交给「谁先越过自己的
/// slop」：横滑写死 16，内层列表取 `MediaQuery.gestureSettings.touchSlop`——
/// **Android 会上报 8dp**（`FlutterView` 里 `physicalTouchSlop =
/// ViewConfiguration.getScaledTouchSlop()`），iOS / 鸿蒙不上报，回退 18。
/// 也就是说安卓上列表动 8px 就赢、横滑要 16，纯横滑也可能输给列表。
///
/// 另一边是「同帧双越界」：两边都在一次事件里过关时，arena 按命中顺序派发，
/// 内层列表先拿到就判纵向。iOS 采样细（ProMotion 8ms 一个点），横滑能在
/// 纵向前过关；鸿蒙一次回调可能就是一个 20~40px 的大跳，两边同时过关的概率
/// 高得多，结果就是「页面不动、列表也不动」（列表只认纵向位移），观感像点了
/// 没反应。
///
/// 现在改成方向先判：拿**累积位移**算「水平分量是否超过垂直分量的两倍」
/// （以上下各 26.6° 的锥形为界），是才认领；一旦看出是纵向就立刻
/// `resolve(rejected)` 退出竞技场，让列表马上接管。这个 2:1 的偏置抄的是
/// AndroidX 官方给 ViewPager2 写的 `NestedScrollableHost`：它对水平 pager
/// 取 `scaledDx = |dx| * 0.5`、`scaledDy = |dy|`，再比大小决定谁接管；
/// Flutter 没有 `requestDisallowInterceptTouchEvent`，等价物就是主动 reject。
class _AxisLockedSwipeGestureRecognizer
    extends HorizontalDragGestureRecognizer {
  _AxisLockedSwipeGestureRecognizer({
    required this.shouldParticipate,
    super.debugOwner,
    super.supportedDevices,
  });

  final bool Function(Offset globalPosition) shouldParticipate;

  /// 判方向所需的最小位移（任一轴到 12 就下结论）。
  ///
  /// 比页内列表的 30 小得多（见 [SwipeBranchContainerState.build] 里抬
  /// touchSlop 的原因）：真横滑更早跟手；判成纵向时我们主动认输，列表
  /// 反而比原来（等满 18/30）更早开始滚。
  static const double _decideDistance = 12;

  /// 纵向加权。2.0 = 水平分量必须超过垂直分量的两倍，等价于「偏离水平线
  /// 不超过 26.6° 才算横滑」。
  static const double _verticalBias = 2;

  int? _primaryPointer;
  double _dx = 0;
  double _dy = 0;

  /// 0 = 还没判出方向，1 = 横滑，2 = 纵向。
  int _axis = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!shouldParticipate(event.position)) {
      return;
    }
    _primaryPointer ??= event.pointer;
    if (event.pointer == _primaryPointer) {
      _dx = 0;
      _dy = 0;
      _axis = 0;
    }
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent &&
        event.pointer == _primaryPointer &&
        _axis == 0) {
      _dx += event.delta.dx;
      _dy += event.delta.dy;
      if (_dx.abs() >= _decideDistance || _dy.abs() >= _decideDistance) {
        // 只看累积位移的**方向**，不看「走了多远」。基类原来比的是路程
        // 长度，一次事件跳 30px 时横纵两个识别器会在同一帧双双越界，
        // arena 按命中顺序判给内层列表——采样越粗越容易翻车。
        _axis = _dx.abs() > _dy.abs() * _verticalBias ? 1 : 2;
        if (_axis == 2) {
          // 主动认输：列表立刻赢下 arena，不必等它自己越过 slop。
          resolve(GestureDisposition.rejected);
          return;
        }
      }
    }
    super.handleEvent(event);
  }

  /// 基类靠这个方法决定是否 `resolve(accepted)`。这里只认方向判定结果，
  /// 不再用「累计路程超过 slop」——那正是把斜滑判成横滑的根源。
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    return _axis == 1;
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _primaryPointer = null;
    _axis = 0;
    _dx = 0;
    _dy = 0;
    super.didStopTrackingLastPointer(pointer);
  }
}

const _sideNavItemOuterPadding = 8.0;
const _sideNavItemInnerPadding = 10.0;

/// 标题栏占位：上 18 + 字高 52 + 下 10。矮屏放不下整栏时整段隐藏。
const _sideNavTitleExtent = 80.0;
const _sideNavRuleExtent = 1.0;
const _sideNavTabExtent = 54.0;
const _sideNavTabGap = 8.0;
const _sideNavShortcutExtent = 36.0;
const _sideNavFooterPadding = 16.0;

/// 手机横屏（393pt 高）放不下常规档：标题整段会被判掉，栏顶直接从第一个
/// tab 开始，看上去像少了一块。矮屏换成紧凑档——标题留着但压扁，行高和
/// 间距各收一档，五个入口仍然一次排开。
const _sideNavTitleCompactExtent = 58.0;
const _sideNavTabCompactExtent = 46.0;
const _sideNavTabCompactGap = 6.0;

/// 低于这个高度就换紧凑档（手机横屏 393、1.5x 车机 444–460 均走紧凑主 tab，
/// 为下方快捷曲库腾出空间；桌面 / 1.0x 车机 720 回到常规档）。
const double _sideNavCompactBelow = 470;
const double _sideNavQuickItemExtent = 36.0;
const double _sideNavQuickLargeExtent = 40.0;
const double _sideNavQuickCompactExtent = 32.0;

/// Selected rail item: an accent wash, not an opaque card. A solid white pill
/// on top of glass reads as a different material.
Color _sideNavSelectedFill(BuildContext context) {
  final accent = Theme.of(context).colorScheme.primary;
  return accent.withValues(alpha: AppColors.isDark(context) ? 0.18 : 0.11);
}

class RootSideNav extends ConsumerWidget {
  final int selectedIndex;
  final RootHeaderController headers;
  final ValueChanged<int> onTap;
  final String currentPath;
  final VoidCallback onOpenSync;
  final ValueChanged<String>? onPushLocation;

  const RootSideNav({
    super.key,
    required this.selectedIndex,
    required this.headers,
    required this.onTap,
    required this.currentPath,
    required this.onOpenSync,
    this.onPushLocation,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final session = ref.watch(cloudSessionProvider);
    return ListenableBuilder(
      listenable: headers,
      builder: (context, _) {
        final path = currentPath;
        final loggedIn = session.loggedIn;
        final username = session.username?.trim() ?? '';
        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < _sideNavCompactBelow;
            final tabExtent = compact
                ? _sideNavTabCompactExtent
                : _sideNavTabExtent;
            final tabGap = compact ? _sideNavTabCompactGap : _sideNavTabGap;
            final titleExtent = compact
                ? _sideNavTitleCompactExtent
                : _sideNavTitleExtent;
            final bodyExtent =
                tabGap +
                tabExtent * 3 +
                tabGap * 2 +
                _sideNavRuleExtent +
                _sideNavFooterPadding +
                tabExtent +
                (compact ? 32.0 : _sideNavShortcutExtent);
            final showTitle =
                constraints.maxHeight >=
                titleExtent + _sideNavRuleExtent + bodyExtent;
            final baseUsed =
                (showTitle ? titleExtent + _sideNavRuleExtent : 8.0) +
                bodyExtent;
            final extraHeight = constraints.maxHeight - baseUsed;
            final largeRail = !compact && constraints.maxHeight >= 560;
            final quickExtent = compact
                ? _sideNavQuickCompactExtent
                : (largeRail
                      ? _sideNavQuickLargeExtent
                      : _sideNavQuickItemExtent);
            const quickGap = 4.0;
            final quickEntries =
                <({IconData icon, Color color, String label, String route})>[
                  (
                    icon: Icons.search_rounded,
                    color: AppColors.accentOf(context),
                    label: s.searchAction,
                    route: '/search',
                  ),
                  (
                    icon: Icons.favorite_rounded,
                    color: const Color(0xFFFF453A),
                    label: s.favorites,
                    route: '/playlist/favorites',
                  ),
                  (
                    icon: Icons.history_rounded,
                    color: const Color(0xFF3E8BFF),
                    label: s.recentPlays,
                    route: '/playlist/recent',
                  ),
                  (
                    icon: Icons.folder_rounded,
                    color: const Color(0xFFAF6BFF),
                    label: s.localMusic,
                    route: '/playlist/local',
                  ),
                  (
                    icon: Icons.download_rounded,
                    color: const Color(0xFF10B981),
                    label: s.downloadsTitle,
                    route: '/downloads',
                  ),
                  (
                    icon: Icons.bar_chart_rounded,
                    color: const Color(0xFFF59E0B),
                    label: s.listeningStats,
                    route: '/stats',
                  ),
                ];
            // 精确计算 2×3 快捷宫格真实所需高度（间隔 10 + 分隔线 1 + 标题 28*textScale +
            // 上内边距 4 + N 行×60 + (N-1)×8 + 12 冗余），杜绝 220–240dp 边界溢出。
            const quickGridTileHeight = 60.0;
            const quickGridRowGap = 8.0;
            final quickGridRows = (quickEntries.length / 2).ceil();
            final textScale = MediaQuery.textScalerOf(
              context,
            ).scale(1).clamp(1.0, 1.5);
            final requiredQuickGridHeight =
                10.0 +
                _sideNavRuleExtent +
                (12.0 + 18.0 * textScale) +
                4.0 +
                quickGridRows * quickGridTileHeight +
                (quickGridRows - 1) * quickGridRowGap +
                12.0;
            final useQuickGrid =
                largeRail &&
                constraints.maxWidth >= 230 &&
                extraHeight >= requiredQuickGridHeight;
            final showQuickLabel =
                useQuickGrid || extraHeight >= quickExtent * 2 + 46;
            final quickChrome = showQuickLabel ? 38.0 : 20.0;
            final visibleQuickCount = useQuickGrid
                ? quickEntries.length
                : (extraHeight >= quickExtent + 24
                      ? ((extraHeight - quickChrome) / (quickExtent + quickGap))
                            .floor()
                            .clamp(0, quickEntries.length)
                      : 0);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showTitle) ...[
                  _title(
                    context,
                    compact: compact,
                    showHiResBadge: useQuickGrid,
                  ),
                  _rule(context),
                ] else
                  const SizedBox(height: 8),
                // 选中态的绿色药丸是 14 圆角，紧贴分隔线时上缘会把线压住，
                // 看着像"高亮溢出到线上"。空出与 tab 之间相同的间距，节奏也一致。
                SizedBox(height: tabGap),
                _item(
                  context,
                  0,
                  Icons.home_outlined,
                  Icons.home,
                  s.home,
                  extent: tabExtent,
                ),
                SizedBox(height: tabGap),
                _item(
                  context,
                  1,
                  Icons.leaderboard_outlined,
                  Icons.leaderboard,
                  s.charts,
                  extent: tabExtent,
                ),
                SizedBox(height: tabGap),
                _item(
                  context,
                  2,
                  Icons.library_music_outlined,
                  Icons.library_music,
                  s.playlists,
                  extent: tabExtent,
                ),
                if (visibleQuickCount > 0) ...[
                  const SizedBox(height: 10),
                  _rule(context),
                  if (showQuickLabel)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 12, 4),
                      child: Text(
                        s.shortcuts,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: AppColors.mutedText(context),
                        ),
                      ),
                    )
                  else
                    const SizedBox(height: 6),
                  if (useQuickGrid)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                      child: Column(
                        children: [
                          for (
                            var row = 0;
                            row < quickEntries.length;
                            row += 2
                          ) ...[
                            if (row > 0) const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: _quickGridTile(
                                    context,
                                    icon: quickEntries[row].icon,
                                    color: quickEntries[row].color,
                                    label: quickEntries[row].label,
                                    selected: _isPath(
                                      path,
                                      quickEntries[row].route,
                                    ),
                                    onTap: () {
                                      final handler = onPushLocation;
                                      if (handler != null) {
                                        handler(quickEntries[row].route);
                                      } else {
                                        context.push(quickEntries[row].route);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: row + 1 < quickEntries.length
                                      ? _quickGridTile(
                                          context,
                                          icon: quickEntries[row + 1].icon,
                                          color: quickEntries[row + 1].color,
                                          label: quickEntries[row + 1].label,
                                          selected: _isPath(
                                            path,
                                            quickEntries[row + 1].route,
                                          ),
                                          onTap: () {
                                            final handler = onPushLocation;
                                            if (handler != null) {
                                              handler(
                                                quickEntries[row + 1].route,
                                              );
                                            } else {
                                              context.push(
                                                quickEntries[row + 1].route,
                                              );
                                            }
                                          },
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    )
                  else
                    for (var i = 0; i < visibleQuickCount; i++) ...[
                      if (i > 0) const SizedBox(height: quickGap),
                      _shortcut(
                        context,
                        icon: quickEntries[i].icon,
                        color: quickEntries[i].color,
                        label: quickEntries[i].label,
                        selected: _isPath(path, quickEntries[i].route),
                        compact: compact,
                        large: largeRail,
                        onTap: () {
                          final handler = onPushLocation;
                          if (handler != null) {
                            handler(quickEntries[i].route);
                          } else {
                            context.push(quickEntries[i].route);
                          }
                        },
                      ),
                    ],
                ],
                const Spacer(),
                _rule(context),
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Column(
                    children: [
                      _item(
                        context,
                        3,
                        Icons.settings_outlined,
                        Icons.settings,
                        s.settings,
                        extent: tabExtent,
                      ),
                      _shortcut(
                        context,
                        icon: loggedIn && username.isNotEmpty
                            ? Icons.person_rounded
                            : Icons.login_rounded,
                        color: AppColors.accentOf(context),
                        label: loggedIn && username.isNotEmpty
                            ? username
                            : s.login,
                        semanticLabel: loggedIn && username.isNotEmpty
                            ? s.loggedInAs(username)
                            : s.login,
                        selected: _isPath(path, '/sync'),
                        onTap: onOpenSync,
                        compact: compact,
                        trailing: loggedIn
                            ? _logoutButton(context, ref, s, compact: compact)
                            : null,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _title(
    BuildContext context, {
    required bool compact,
    bool showHiResBadge = false,
  }) {
    final accent = AppColors.accentOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _sideNavItemOuterPadding + _sideNavItemInnerPadding,
        compact ? 12 : 18,
        14,
        compact ? 6 : 10,
      ),
      child: SizedBox(
        height: compact ? 40 : 52,
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Koyze',
                key: headers.headerFor(0)?.titleKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 21 : 26,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: accent,
                ),
              ),
            ),
            if (showHiResBadge)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.30),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  'HI-RES',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: accent,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _quickGridTile(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final isDark = AppColors.isDark(context);
    final accent = AppColors.accentOf(context);
    return SizedBox(
      height: 60,
      child: Pressable(
        semanticLabel: label,
        onTap: onTap,
        scale: 0.97,
        borderRadius: BorderRadius.circular(14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? _sideNavSelectedFill(context)
                : (isDark
                      ? Colors.white.withValues(alpha: 0.045)
                      : Colors.black.withValues(alpha: 0.035)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.35)
                  : AppColors.hairline(context),
              width: 0.8,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(icon, size: 14, color: color),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? accent : AppColors.onScaffold(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rule(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.cardBorder(context),
          borderRadius: BorderRadius.circular(1),
        ),
        child: const SizedBox(height: 1),
      ),
    );
  }

  Widget _shortcut(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    String? semanticLabel,
    Widget? trailing,
    bool compact = false,
    bool large = false,
  }) {
    final accent = Theme.of(context).colorScheme.primary;
    final isDark = AppColors.isDark(context);
    final muted = isDark ? const Color(0xC7FFFFFF) : const Color(0xC7000000);
    return Padding(
      padding: EdgeInsets.fromLTRB(compact ? 0 : 2, 0, 8, 0),
      child: SizedBox(
        height: compact
            ? 32
            : (large ? _sideNavQuickLargeExtent : _sideNavShortcutExtent),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? _sideNavSelectedFill(context)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: EdgeInsets.only(left: compact ? 18 : 8, right: 2),
            child: Row(
              children: [
                Expanded(
                  child: Pressable(
                    semanticLabel: semanticLabel ?? label,
                    onTap: onTap,
                    scale: 0.98,
                    borderRadius: BorderRadius.circular(10),
                    child: Row(
                      children: [
                        if (large)
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(icon, size: 15, color: color),
                          )
                        else
                          Icon(icon, size: compact ? 14 : 16, color: color),
                        SizedBox(width: compact ? 6 : (large ? 10 : 8)),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: selected ? accent : muted,
                              fontSize: compact ? 13 : (large ? 14.5 : 14),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _logoutButton(
    BuildContext context,
    WidgetRef ref,
    S s, {
    bool compact = false,
  }) {
    return Pressable(
      semanticLabel: s.logOut,
      tooltip: s.logOut,
      onTap: () async {
        await ref.read(cloudSessionProvider.notifier).logout();
        if (!context.mounted) return;
        final next = ref.read(cloudSessionProvider);
        showAppNotification(
          next.loggedIn ? (next.error ?? s.logOut) : s.loggedOut,
          type: next.loggedIn
              ? AppNotificationType.error
              : AppNotificationType.success,
        );
      },
      borderRadius: BorderRadius.circular(8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
        ),
        child: SizedBox(
          width: compact ? 24 : 28,
          height: compact ? 24 : 28,
          child: Icon(
            Icons.logout_rounded,
            size: compact ? 14 : 16,
            color: AppColors.error,
          ),
        ),
      ),
    );
  }

  bool _isPath(String path, String location) {
    return path == location || path.startsWith('$location/');
  }

  Widget _item(
    BuildContext context,
    int index,
    IconData icon,
    IconData activeIcon,
    String label, {
    required double extent,
  }) {
    final isSelected = index == selectedIndex;
    final accent = Theme.of(context).colorScheme.primary;
    final isDark = AppColors.isDark(context);
    final muted = isDark ? const Color(0xCCFFFFFF) : const Color(0xCC000000);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _sideNavItemOuterPadding),
      child: SizedBox(
        height: extent,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isSelected
                ? _sideNavSelectedFill(context)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: isSelected
                ? Border.all(
                    color: accent.withValues(alpha: isDark ? 0.30 : 0.20),
                    width: 0.8,
                  )
                : null,
          ),
          // 热区要整块，不能只落在图标和文字那条线上。
          //
          // 原来 Pressable 直接包 Row，它的盒子只有内容高（约 23），而行高
          // 是 46（紧凑档）或 54——上下各有一半是"看着在这一行里、点下去
          // 没反应"。横屏侧栏本来就窄，这一个来回就是"tab 很难点"。
          // 现在给 Pressable 一个等于行高的 SizedBox，并把内边距收进热区，
          // 视觉位置一点没动，可点的却是整个高亮块。
          child: Stack(
            children: [
              if (isSelected)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        width: 3,
                        height: extent >= _sideNavTabExtent ? 22 : 18,
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: extent,
                      child: Pressable(
                        semanticLabel: label,
                        selected: isSelected,
                        onTap: () => onTap(index),
                        scale: 0.97,
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          // 左右同宽：侧栏只负责纯导航，行内只有图标 + 文字。
                          padding: const EdgeInsets.symmetric(
                            horizontal: _sideNavItemInnerPadding,
                          ),
                          child: Row(
                            children: [
                              AnimatedIconSwitch(
                                icon: isSelected ? activeIcon : icon,
                                keyValue: isSelected ? activeIcon : icon,
                                size: 23,
                                color: isSelected ? accent : muted,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isSelected ? accent : muted,
                                    fontSize: 14.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
