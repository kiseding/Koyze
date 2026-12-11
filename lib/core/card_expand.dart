import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:go_router/go_router.dart';
import 'motion/motion_tokens.dart';
import 'motion/transition_snapshot.dart';
import '../core/logging/app_log.dart';

/// 卡片"长成"全屏页的展开转场。
///
/// 点击卡片时先调用 [captureCardExpandRect] 记录卡片的屏幕矩形，
/// 再 push 二级页；路由的 pageBuilder 通过 [consumeCardExpandRect]
/// 一次性消费该矩形，transitionsBuilder 据此做「窗口从卡片矩形 lerp
/// 到全屏，卡片界面元素跟着窗口一起移动；宽度跟着走，高度保持比例」的过渡。
/// 其他入口进入（未记录矩形）时退化为默认的上滑淡入。
Rect? _cardExpandRect;
ui.Image? _cardExpandSnapshot;
int _cardExpandCaptureGeneration = 0;

/// go_router 每次改栈都会重跑 pageBuilder，[consumeCardExpandRect] 又是
/// 一次性的。同一条路由（同一个 [Page.key]）必须记住第一次吃到的源矩形，
/// 否则从叠在上面的设置页返回后会变成不透明普通页：卡片 morph 没了，
/// 自绘右滑也没了（[_CardExpandRoute] 并没有 iOS 系统返回手势）。
final Map<LocalKey, Rect> _expandRectByPage = <LocalKey, Rect>{};
final Map<LocalKey, ui.Image> _expandSnapshotByPage = <LocalKey, ui.Image>{};
final Map<LocalKey, int> _expandGenerationByPage = <LocalKey, int>{};
final Map<LocalKey, GlobalKey> _expandSourceByPage = {};
GlobalKey? _pendingSourceKey;
int? _pendingCaptureGeneration;
LocalKey? _claimedCapturePage;

/// 已经建过一次的页面。改栈时整栈的 pageBuilder 都会重跑，祖先页重跑时
/// 不能把这次 push 新记录的原点抢走——否则真正被 push 的那一页永远拿不到
/// 源矩形，只能退化成上滑淡入。层级越深越明显：设置 → 本地音乐 → 文件管理
/// 的第三层就是这样。所以只有 [Page.key] 第一次出现才有资格消费。
final Set<LocalKey> _expandPageSeen = <LocalKey>{};

Rect? _adoptExpandRect(ValueKey<String> pageKey, Rect? explicit) {
  final rect = explicit ?? _cardExpandRect;
  if (rect == null) return _expandRectByPage[pageKey];
  _cardExpandRect = null;
  _claimedCapturePage = pageKey;
  final generation = _pendingCaptureGeneration;
  if (generation != null) {
    _expandGenerationByPage[pageKey] = generation;
    final sourceKey = _pendingSourceKey;
    if (sourceKey != null) _expandSourceByPage[pageKey] = sourceKey;
    _pendingSourceKey = null;
    _pendingCaptureGeneration = null;
  }
  _expandRectByPage[pageKey] = rect;
  return rect;
}

ui.Image? _adoptExpandSnapshot(ValueKey<String> pageKey, ui.Image? explicit) {
  final snapshot = explicit ?? _cardExpandSnapshot;
  _cardExpandSnapshot = null;
  if (snapshot == null) return _expandSnapshotByPage[pageKey];
  final previous = _expandSnapshotByPage[pageKey];
  if (previous != null && !identical(previous, snapshot)) {
    previous.dispose();
  }
  _expandSnapshotByPage[pageKey] = snapshot;
  return snapshot;
}

void _forgetExpandOrigin(LocalKey pageKey) {
  _expandPageSeen.remove(pageKey);
  _expandRectByPage.remove(pageKey);
  _expandSourceByPage.remove(pageKey);
  _expandSnapshotByPage.remove(pageKey)?.dispose();
  _expandGenerationByPage.remove(pageKey);
  if (_claimedCapturePage == pageKey) _claimedCapturePage = null;
}

/// 丢弃一次待消费的展开原点。
///
/// 点击卡片时 [captureCardExpandOrigin] 会先写全局矩形/快照，等目标页的
/// pageBuilder 消费。若这一页选择不做卡片 morph，必须在这里清掉，
/// 否则这份几何会跟到下一张真正要展开的页面上，从错误的位置长出来。
void _dropPendingExpandOrigin(LocalKey pageKey) {
  _cardExpandCaptureGeneration++;
  _pendingCaptureGeneration = null;
  _pendingSourceKey = null;
  _claimedCapturePage = null;
  _cardExpandRect = null;
  _cardExpandSnapshot?.dispose();
  _cardExpandSnapshot = null;
  _expandRectByPage.remove(pageKey);
  _expandSourceByPage.remove(pageKey);
  _expandSnapshotByPage.remove(pageKey)?.dispose();
}

/// 测试之间清掉按路由记住的展开原点，避免 key 撞车串数据。
@visibleForTesting
void debugResetCardExpandOrigins() {
  _expandPageSeen.clear();
  _expandGenerationByPage.clear();
  _claimedCapturePage = null;
  _pendingCaptureGeneration = null;
  _pendingSourceKey = null;
  _expandSourceByPage.clear();
  _expandRectByPage.clear();
  for (final image in _expandSnapshotByPage.values) {
    image.dispose();
  }
  _expandSnapshotByPage.clear();
  _activeTransparentExpandRoutes = 0;
}

/// 当前返回转场的真实落点，从收拢开始隐藏，到转场结束恢复。
final ValueNotifier<bool> cardExpandSourceHidden = ValueNotifier<bool>(false);
GlobalKey? cardExpandHiddenKey;

/// 按源卡片 [GlobalKey] 隔离的显隐通知器，避免一次路由返回触发四页全部卡片重建。
final Expando<ValueNotifier<bool>> _sourceHiddenByKey =
    Expando<ValueNotifier<bool>>('cardExpandSourceHiddenByKey');

ValueNotifier<bool> _sourceHiddenNotifierFor(GlobalKey key) {
  return _sourceHiddenByKey[key] ??= ValueNotifier<bool>(
    cardExpandSourceHidden.value && identical(cardExpandHiddenKey, key),
  );
}

void _setSourceKeyHidden(GlobalKey key, bool hidden) {
  if (hidden) {
    cardExpandHiddenKey = key;
    cardExpandSourceHidden.value = true;
    _sourceHiddenByKey[key]?.value = true;
    return;
  }
  _sourceHiddenByKey[key]?.value = false;
  if (identical(cardExpandHiddenKey, key)) {
    cardExpandHiddenKey = null;
    cardExpandSourceHidden.value = false;
  }
}

/// Hides the exact captured source row during the closing morph.
///
/// The opacity lives outside the repaint boundary so a late visibility update
/// cannot invalidate the pixels that were captured for the morph.
class CardExpandSourceVisibility extends StatelessWidget {
  const CardExpandSourceVisibility({
    super.key,
    required this.sourceKey,
    required this.child,
  });

  final GlobalKey sourceKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _sourceHiddenNotifierFor(sourceKey),
      builder: (context, hidden, child) {
        return Opacity(opacity: hidden ? 0 : 1, child: child);
      },
      child: child,
    );
  }
}

/// 记录当前卡片的屏幕矩形（供展开转场使用）。
///
/// 通过中心点 + 原始布局尺寸还原未缩放矩形：即使在 `Pressable` 按压缩放
/// （0.96x）瞬间触发，也能拿到 100% 原始尺寸与位置，避免返回落点跳变。
void captureCardExpandRect(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box != null && box.hasSize && box.attached) {
    final center = box.localToGlobal(box.size.center(Offset.zero));
    _cardExpandRect = Rect.fromCenter(
      center: center,
      width: box.size.width,
      height: box.size.height,
    );
  }
}

/// 同时记录卡片几何和像素快照。快照只在转场前短暂保留，用于让源卡片
/// 本体先随边界长大，再交给目标页面内容。
Future<void> captureCardExpandOrigin(BuildContext context) async {
  // 每次点击都开启独立代次。GPU 回读可能晚于路由建立；过期结果不能
  // 覆盖下一次点击的源卡片，否则会出现 A 的位图配 B 的矩形。
  final captureGeneration = ++_cardExpandCaptureGeneration;
  _pendingCaptureGeneration = captureGeneration;
  _claimedCapturePage = null;
  final key = context.widget.key;
  _pendingSourceKey =
      key is GlobalKey &&
          context
                  .findAncestorWidgetOfExactType<CardExpandSourceVisibility>()
                  ?.sourceKey ==
              key
      ? key
      : null;
  captureCardExpandRect(context);
  final boundary = context.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null || !boundary.attached || !boundary.hasSize) return;
  try {
    // 按设备像素密度截图（封顶 2x），否则收拢成卡片后快照被插值放大、
    // 文字发虚。
    final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    final snapshot = await boundary.toImage(pixelRatio: dpr.clamp(1.0, 2.0));
    if (captureGeneration != _cardExpandCaptureGeneration) {
      snapshot.dispose();
      return;
    }
    final owner = _claimedCapturePage;
    if (owner != null && _expandGenerationByPage[owner] == captureGeneration) {
      _expandSnapshotByPage[owner]?.dispose();
      _expandSnapshotByPage[owner] = snapshot;
    } else if (_pendingCaptureGeneration == captureGeneration) {
      _cardExpandSnapshot?.dispose();
      _cardExpandSnapshot = snapshot;
    } else {
      snapshot.dispose();
    }
  } catch (error) {
    AppLog.instance.record('card_expand', 'GPU snapshot failed: $error', level: AppLogLevel.warning);
    // GPU 快照偶发失败时仍使用几何转场，不能阻断导航。
  }
}

/// 消费并清空展开矩形；pageBuilder 中调用一次。
Rect? consumeCardExpandRect() {
  final rect = _cardExpandRect;
  _cardExpandRect = null;
  return rect;
}

ui.Image? consumeCardExpandSnapshot() {
  final snapshot = _cardExpandSnapshot;
  _cardExpandSnapshot = null;
  return snapshot;
}

/// 卡片拖拽关闭进度（0..1，1 = 完全收起成卡片）。
/// 仅作为 [EdgeSwipeDismiss] 未绑定会话时的回退（播放器、单测）。
/// 卡片展开页 / 整页右滑页必须用每条路由自己的 [_CardDismissSession]，
/// 否则下层透明页会跟着上层的关闭进度一起收拢，看起来像卡死。
final ValueNotifier<double> cardDismissProgress = ValueNotifier<double>(0);

/// 卡片拖动手势的水平位移（0..屏宽）。拖动中卡片左缘跟随该值，
/// 完全跟手；松手后由 _EdgeSwipeDismissState 的 settle 动画驱动归位。
final ValueNotifier<double> cardDismissOffset = ValueNotifier<double>(0);

/// 边缘拖动手势是否激活（拖动中或归位动画中）。
/// 全屏播放器等透明路由据此采用"卡片式"跟手 rect（随手指位移+收缩）。
bool edgeDragActive = false;

/// 拖拽/回弹动画接管期间，禁止路由动画继续参与过渡计算，
/// 否则 Navigator 反向动画会把已收拢的卡片先弹回全屏再关闭。
bool cardDismissLocked = false;

/// 活跃的透明路由计数（卡片展开 / 整页右滑）。大于 0 时抑制下层普通页的
/// 横向视差偏移，确保卡片展开与收拢的屏幕坐标与落点严丝合缝。
int _activeTransparentExpandRoutes = 0;

/// 单条可展开路由的关闭会话。叠在透明卡片页上的设置页必须各用各的，
/// 不能写进上面的全局 notifier。
class _CardDismissSession {
  final ValueNotifier<double> progress = ValueNotifier<double>(0);
  final ValueNotifier<double> offset = ValueNotifier<double>(0);
  bool locked = false;
  bool dragActive = false;

  Animation<double>? _curvedParent;
  bool? _curvedExpanding;
  CurvedAnimation? _curved;

  Animation<double>? _secondaryParent;
  CurvedAnimation? _secondaryCurved;

  CurvedAnimation curvedFor(
    Animation<double> parent, {
    required bool expanding,
  }) {
    if (identical(_curvedParent, parent) &&
        _curvedExpanding == expanding &&
        _curved != null) {
      return _curved!;
    }
    _curved?.dispose();
    _curvedParent = parent;
    _curvedExpanding = expanding;
    // 卡片展开沿用 easeOutCubic + 线性反向以保证均匀收拢；普通横滑页拆分为
    // iOS 惯性入场 + 柔和减速退场，告别生硬匀速撞出屏幕边缘。
    return _curved = CurvedAnimation(
      parent: parent,
      curve: expanding ? Curves.easeOutCubic : MotionCurve.iosSpring,
      reverseCurve: expanding ? Curves.linear : MotionCurve.easeOut,
    );
  }

  CurvedAnimation secondaryCurvedFor(Animation<double> parent) {
    if (identical(_secondaryParent, parent) && _secondaryCurved != null) {
      return _secondaryCurved!;
    }
    _secondaryCurved?.dispose();
    _secondaryParent = parent;
    return _secondaryCurved = CurvedAnimation(
      parent: parent,
      curve: MotionCurve.iosSpring,
      reverseCurve: MotionCurve.easeOut,
    );
  }

  void dispose() {
    _curved?.dispose();
    _curved = null;
    _curvedParent = null;
    _curvedExpanding = null;
    _secondaryCurved?.dispose();
    _secondaryCurved = null;
    _secondaryParent = null;
    progress.dispose();
    offset.dispose();
  }
}

class _CardDismissScope extends InheritedWidget {
  const _CardDismissScope({required this.session, required super.child});

  final _CardDismissSession session;

  static _CardDismissSession? maybeOf(BuildContext context) {
    // 手势回调 / AnimatedBuilder 都可能读会话，不能用 dependOnInheritedWidget。
    return context.getInheritedWidgetOfExactType<_CardDismissScope>()?.session;
  }

  @override
  bool updateShouldNotify(_CardDismissScope oldWidget) =>
      oldWidget.session != session;
}

/// 二级页统一转场：从卡片矩形展开（有矩形时），否则上滑 + 淡入。
/// 页面级动画只允许出现在 PlayerScreen 内部，由 player_expand_test
/// 文本守卫校验，因此这里不使用标准 Transition 封装组件。
CustomTransitionPage<Object?> expandablePage(
  ValueKey<String> pageKey,
  Widget child, {
  Rect? expandRect,
  ui.Image? expandSnapshot,
  bool fullWidthSwipe = false,
  bool expandFromCard = true,
}) {
  // 只有第一次出现的页面（这次真正被 push 的那一页）才消费原点；
  // 祖先页在改栈时也会重跑 pageBuilder，它们只认自己记住的那一份。
  final firstBuild = _expandPageSeen.add(pageKey);
  if (expandFromCard) {
    expandRect = firstBuild
        ? _adoptExpandRect(pageKey, expandRect)
        : _expandRectByPage[pageKey];
    expandSnapshot = firstBuild
        ? _adoptExpandSnapshot(pageKey, expandSnapshot)
        : _expandSnapshotByPage[pageKey];
  } else {
    // 该页明确不做卡片 morph。仍然要把点击时记下的原点丢掉，
    // 否则这张矩形会残留给下一个真正想从卡片展开的页面。
    if (firstBuild) _dropPendingExpandOrigin(pageKey);
    expandRect = null;
    expandSnapshot = null;
  }
  final sourceRect = expandRect;
  final sourceSnapshot = expandSnapshot;
  final expanding = sourceRect != null;
  return _CardExpandPage(
    key: pageKey,
    returnSourceKey: expanding ? _expandSourceByPage[pageKey] : null,
    // 普通页（无卡片展开）保持不透明：稳定状态下只画最上面一页，下层
    // 页面不参与绘制。左缘手势开始时 [EdgeSwipeDismiss] 会临时把这条
    // 路由的 overlay 条目改成非不透明，让页面往右滑时露出真正的下层
    // 页面而不是窗口底色，松手归位后再恢复。
    // 卡片展开页必须透明才能透视下层做矩形 morph。
    // 整页右滑页也必须透明，飞入/飞出时才能实时露出下层页面。
    opaque: !expanding && !fullWidthSwipe,
    barrierDismissible: expanding,
    barrierColor: Colors.transparent,
    // 卡片容器转场保持紧凑节奏；普通横滑页入场 300ms 柔和缓出、退场 260ms 利落收尾。
    transitionDuration: effectsDuration(
      Duration(
        milliseconds: expanding
            ? MotionDuration.container.inMilliseconds - 100
            : 300,
      ),
    ),
    reverseTransitionDuration: effectsDuration(
      Duration(
        milliseconds: expanding
            ? MotionDuration.normal.inMilliseconds - 100
            : 260,
      ),
    ),
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final session = _CardDismissScope.maybeOf(context);
      final dismissProgress = session?.progress ?? cardDismissProgress;
      final dismissOffset = session?.offset ?? cardDismissOffset;
      // 普通滑入页的动画起点推迟到页面首帧画完之后：首帧要构建、布局整页，
      // 页面重的时候那几十毫秒会直接算进动画，第一帧就跳过去一大截，观感
      // 就是「点下去卡一下才开始滑」。卡片 morph 有自己的矩形节奏，不动它。
      //
      // 卡片 morph 反向保持线性（配合按尺寸交棒）；普通横滑页走柔和减速退场。
      final parentAnimation = expanding
          ? animation
          : TransitionStart.of(animation);
      final curved =
          session?.curvedFor(parentAnimation, expanding: expanding) ??
          CurvedAnimation(
            parent: parentAnimation,
            curve: expanding ? Curves.easeOutCubic : MotionCurve.iosSpring,
            reverseCurve: expanding ? Curves.linear : MotionCurve.easeOut,
          );
      final secondaryCurved = session?.secondaryCurvedFor(secondaryAnimation);
      late final Widget transition;
      if (expanding) {
        // 有源卡片矩形时必须走矩形 morph。fullWidthSwipe 只影响返回手势
        // 范围，不能改成整页中心缩放——快捷卡半宽时那种缩放就是均匀放大。
        transition = _CardRevealTransition(
          animation: curved,
          sourceGlobalRect: sourceRect,
          sourceSnapshot: sourceSnapshot,
          pageKey: pageKey,
          returnSourceKey: _expandSourceByPage[pageKey],
          child: child,
        );
      } else if (fullWidthSwipe) {
        transition = AnimatedBuilder(
          animation: Listenable.merge([curved, dismissOffset, dismissProgress]),
          child: _pageSnapshot(animation, child),
          builder: (context, child) {
            final width = MediaQuery.sizeOf(context).width;
            final current = _CardDismissScope.maybeOf(context);
            final gestureDriven =
                (current?.dragActive ?? edgeDragActive) ||
                (current?.locked ?? cardDismissLocked) ||
                (current?.offset ?? dismissOffset).value > 0;
            final dx = gestureDriven
                ? (current?.offset ?? dismissOffset).value
                : width * (1 - curved.value);
            final t = gestureDriven
                ? (current?.progress ?? dismissProgress).value.clamp(0.0, 1.0)
                : (1 - curved.value).clamp(0.0, 1.0);
            // 静止全屏态直接输出子页，避免常驻整屏 blurRadius: 28 投影与圆角裁剪。
            if (!gestureDriven && t <= 0.0001 && dx.abs() <= 0.0001) {
              return child!;
            }
            final scale = 1 - 0.10 * t;
            final radius = 34.0 * t;
            return Transform.translate(
              offset: Offset(dx, 12 * t),
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.center,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.24 * (1 - t)),
                        blurRadius: 28,
                        spreadRadius: 2 * t,
                        offset: const Offset(-8, 2),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: child,
                  ),
                ),
              ),
            );
          },
        );
      } else {
        // 普通二级页：iOS 风格横向滑入/滑出，带左缘细边界层次与底层轻量视差，
        // 不叠全屏暗角遮罩，落稳全屏态零额外投影绘制。
        transition = AnimatedBuilder(
          animation: Listenable.merge([
            curved,
            dismissProgress,
            dismissOffset,
            if (secondaryCurved != null) secondaryCurved,
          ]),
          child: _pageSnapshot(animation, child),
          builder: (context, child) {
            final current = _CardDismissScope.maybeOf(context);
            final gestureDriven =
                (current?.dragActive ?? edgeDragActive) ||
                (current?.locked ?? cardDismissLocked) ||
                (current?.offset ?? dismissOffset).value > 0;
            if (gestureDriven) return child!;
            final t = curved.value.clamp(0.0, 1.0);
            final sec =
                _activeTransparentExpandRoutes == 0 && secondaryCurved != null
                ? secondaryCurved.value.clamp(0.0, 1.0)
                : 0.0;
            final inFlight = t > 0.0001 && t < 0.9999;
            final Widget content = inFlight
                ? _buildSlideEdgeChrome(
                    context,
                    edgeAlpha: (t * 2.2).clamp(0.0, 1.0) *
                        ((1 - t) * 4.0).clamp(0.0, 1.0),
                    child: child!,
                  )
                : child!;
            final dx = (1 - t) - 0.18 * sec;
            if (dx.abs() <= 0.0001) return content;
            return FractionalTranslation(
              translation: Offset(dx, 0),
              child: content,
            );
          },
        );
      }
      return EdgeSwipeDismiss(
        fullWidthSwipe: fullWidthSwipe,
        // 收拢成型后锁定本路由的反向动画，pop 后不会弹回全屏再收一遍。
        onDismissCommit: () {
          final current = _CardDismissScope.maybeOf(context);
          if (current != null) {
            current.locked = true;
          } else {
            cardDismissLocked = true;
          }
        },
        child: transition,
      );
    },
  );
}

/// 横向滑入/右滑返回时的左缘物理层次：极轻侧向投影，不改变子页面几何坐标。
Widget _buildSlideEdgeChrome(
  BuildContext context, {
  required double edgeAlpha,
  required Widget child,
}) {
  if (edgeAlpha <= 0.001) return child;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return DecoratedBox(
    decoration: BoxDecoration(
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(
            alpha: (isDark ? 0.28 : 0.12) * edgeAlpha,
          ),
          blurRadius: 18,
          offset: const Offset(-4, 0),
        ),
      ],
    ),
    child: child,
  );
}

/// 转场期间用位图代替实时页面。
///
/// 位移每帧都在变，实时页面就要跟着整页重画：列表文字、封面、顶栏磨砂
/// 全在里面。换成位图后每帧只剩一次贴图，页面多复杂都一样快。
Widget _pageSnapshot(Animation<double> animation, Widget child) =>
    TransitionSnapshot(
      animations: <Animation<double>>[animation],
      child: child,
    );

class _CardExpandPage extends CustomTransitionPage<Object?> {
  const _CardExpandPage({
    required super.key,
    required super.child,
    required super.transitionsBuilder,
    required super.opaque,
    required super.barrierDismissible,
    required this.returnSourceKey,
    super.barrierColor,
    super.transitionDuration,
    super.reverseTransitionDuration,
  });

  final GlobalKey? returnSourceKey;

  @override
  Route<Object?> createRoute(BuildContext context) =>
      _CardExpandRoute(page: this);
}

/// 卡片页路由：视觉收拢完成（cardDismissLocked）后再 pop 时，反向动画
/// 清零——路由与屏障立即移除，源卡片无需等一段不可见的过渡时间才能点击。
class _CardExpandRoute extends PageRoute<Object?> {
  _CardExpandRoute({required _CardExpandPage page}) : super(settings: page);

  _CardExpandPage get _page => settings as _CardExpandPage;

  final _CardDismissSession session = _CardDismissSession();
  GlobalKey? _hiddenSource;
  bool _visibilityUpdateQueued = false;

  bool _countedTransparent = false;

  @override
  void install() {
    super.install();
    if (!_page.opaque) {
      _countedTransparent = true;
      _activeTransparentExpandRoutes++;
    }
    animation!.addStatusListener(_handleAnimationStatus);
    session.progress.addListener(_syncSourceVisibility);
    session.offset.addListener(_syncSourceVisibility);
  }

  void _handleAnimationStatus(AnimationStatus _) => _syncSourceVisibility();

  void _syncSourceVisibility() {
    // Route events and gesture ticks normally run before build. Declarative
    // stack changes can also arrive during build; defer that notification.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_visibilityUpdateQueued) return;
      _visibilityUpdateQueued = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _visibilityUpdateQueued = false;
        if (navigator != null) _syncSourceVisibility();
      });
      return;
    }
    final status = animation?.status;
    final returning =
        status == AnimationStatus.reverse ||
        (status == AnimationStatus.completed &&
            (session.progress.value > 0 || session.offset.value > 0));
    // 快照可能在路由建立之后才完成 GPU 回读。没有快照时保留真实行，
    // 避免几何降级在收尾时留下空白落点。
    final source = returning && _expandSnapshotByPage[_page.key] != null
        ? _page.returnSourceKey
        : null;
    if (source == _hiddenSource) return;
    _restoreSource();
    if (source == null || source.currentContext == null) return;
    _hiddenSource = source;
    _setSourceKeyHidden(source, true);
  }

  void _restoreSource() {
    final source = _hiddenSource;
    _hiddenSource = null;
    if (source == null) return;
    void restore() {
      _setSourceKeyHidden(source, false);
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => restore());
    } else {
      restore();
    }
  }

  @override
  bool get opaque => _page.opaque;

  @override
  bool get barrierDismissible => _page.barrierDismissible;

  @override
  Color? get barrierColor => _page.barrierColor;

  @override
  String? get barrierLabel => _page.barrierLabel;

  @override
  bool get maintainState => _page.maintainState;

  /// 关掉路由级快照。
  ///
  /// Flutter 默认会把「已稳定」的页面缓存成一张图层贴图，过渡期间直接
  /// 复用。卡片页恰恰是**自绘 morph**：窗口矩形、内容缩放、快照交接
  /// 每帧都在变，路由快照与实时绘制交替出现时，收尾那几帧会产生
  /// "旧画面闪一下"的观感。全屏播放器路由早就关掉了它（见
  /// app_router.dart 里 _PlayerTransitionRoute 的注释），卡片页这里
  /// 一直漏着，属于同一个坑的第二个入口。
  @override
  bool get allowSnapshotting => false;

  @override
  Duration get transitionDuration => _page.transitionDuration;

  @override
  Duration get reverseTransitionDuration => _page.reverseTransitionDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: _page.child,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _CardDismissScope(
    session: session,
    child: Builder(
      builder: (context) => _page.transitionsBuilder(
        context,
        animation,
        secondaryAnimation,
        child,
      ),
    ),
  );

  @override
  bool didPop(Object? result) {
    if (session.locked) {
      controller?.reverseDuration = Duration.zero;
    }
    return super.didPop(result);
  }

  @override
  TickerFuture didPush() {
    // 新页面推入的这一帧要构建、布局整页；动画若从这一帧开始计时，
    // 下一帧直接跳过一大截，看起来就是「点下去先卡一下」。让它先在起点
    // 画完首帧，动画下一帧再从 0 平滑起步。
    TransitionStart.hold();
    return super.didPush();
  }

  @override
  void dispose() {
    final key = _page.key;
    if (_countedTransparent) {
      _countedTransparent = false;
      if (_activeTransparentExpandRoutes > 0) {
        _activeTransparentExpandRoutes--;
      }
    }
    animation?.removeStatusListener(_handleAnimationStatus);
    session.progress.removeListener(_syncSourceVisibility);
    session.offset.removeListener(_syncSourceVisibility);
    _restoreSource();
    super.dispose();
    session.dispose();
    if (key != null) _forgetExpandOrigin(key);
  }
}

/// 从屏幕左缘右滑关闭当前页面。只在边缘窄条接管手势，避免影响页面
/// 内的横向列表、播放器 PageView 和主 Tab 滑动。
///
/// 所有平台都走这一套自绘手势，不再区分“iOS 交给系统”。
///
/// 这里曾经按“不透明路由 = iOS 系统手势可用”跳过自绘手势，前提不成立：
/// 系统左缘返回是由 `CupertinoPageTransitionsBuilder`（`MaterialPageRoute`
/// 在 iOS 上默认用它）注入的 `_CupertinoBackGestureDetector`，而本文件的
/// `_CardExpandRoute` 是自定义 `PageRoute` 并且重写了 `buildTransitions`，
/// 根本没有任何组件给它装系统手势。于是“不透明 + iOS”的页面两头落空：
/// 系统手势不存在，自绘手势又被自己关掉——表现为设置里点进去的均衡器、
/// 同步、统计等页面完全没法右滑返回。
/// - 透明路由（卡片展开页/播放器）：只发布 [progress]（跟手驱动
///   内层 morph），不叠加外层 transform——否则内容缩放与外层矩形
///   裁剪两条曲线打架，出现"与卡片同缩程度不一致的浮动层"。
class EdgeSwipeDismiss extends StatefulWidget {
  const EdgeSwipeDismiss({
    super.key,
    required this.child,
    this.progress,
    this.onDismissCommit,
    this.invertProgress = false,
    this.fullWidthSwipe = false,
    this.bypassOnLandscape = false,
    this.landscapeLayout = false,
  });

  final Widget child;

  /// 拖动进度发布目标（1 = 完全收拢）。卡片页默认全局卡片进度，
  /// 播放器传入全屏播放器路由进度。
  final ValueNotifier<double>? progress;

  /// 收拢完成后、关闭路由前的回调（宿主在此锁定反向动画接管）。
  final VoidCallback? onDismissCommit;

  /// 目标进度语义是否反转：播放器路由进度是"1=全屏、0=收拢"，
  /// 与拖动进度（0=起点、1=拖满）相反，必须取反才能让封面
  /// 从全屏随手指逐渐变小，而不是按下瞬间跳到迷你形态。
  final bool invertProgress;

  /// 整页右滑返回（用于无横向滚动内容的页面，如榜单设置）。
  /// 默认只接管左缘窄条，避免与页面内横向列表/PageView 冲突。
  final bool fullWidthSwipe;

  /// 横屏播放器不需要透明 morph / 边缘包装，避免 Android 合成器把
  /// 路由背景留在内容之上。
  final bool bypassOnLandscape;
  final bool landscapeLayout;

  @override
  State<EdgeSwipeDismiss> createState() => _EdgeSwipeDismissState();
}

class _EdgeSwipeDismissState extends State<EdgeSwipeDismiss>
    with SingleTickerProviderStateMixin {
  double _drag = 0;
  // 形态进度（0..1，1 = 完全收拢成卡片）：与位移_独立，
  // 松手收拢时页面一边滑回原位一边持续收拢成卡片，绝不先放大再退出。
  double _morph = 0;
  _CardDismissSession? _session;
  ModalRoute<Object?>? _route;
  late ValueNotifier<double> _progress;
  late final AnimationController _settleController;
  CurvedAnimation? _settleCurved;
  AnimationStatusListener? _activeSettleListener;
  Animation<double>? _dragAnimation;
  Animation<double>? _morphAnimation;
  int _settleGeneration = 0;

  @override
  void initState() {
    super.initState();
    _progress = widget.progress ?? cardDismissProgress;
    _settleController = AnimationController(vsync: this)
      ..addListener(() {
        final drag = _dragAnimation;
        if (drag != null && mounted) {
          setState(() => _drag = drag.value);
        }
        final morph = _morphAnimation;
        if (morph != null) {
          _morph = morph.value;
        }
        _syncProgress();
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _session = _CardDismissScope.maybeOf(context);
    _route = ModalRoute.of(context);
    if (widget.progress == null) {
      _progress = _session?.progress ?? cardDismissProgress;
    }
  }

  /// 拖动期间让下层页面参与绘制。
  ///
  /// 不透明路由稳定后 `overlayEntries.first.opaque == true`，Overlay 会跳过
  /// 它下面所有条目——页面往右滑时腾出来的那块区域只能看到窗口底色（黑）。
  /// 开始拖动时临时置为 false，松手归位后恢复；只在手势进行中付这份
  /// 绘制开销，平时仍然只画最上面一页。
  ///
  /// [painted] 为 false 时不强行恢复：正在关闭的路由会被 Flutter 自己的
  /// 状态回调置成 false，抢回来反而会让它重新盖住下层。
  void _setUnderlyingPainted(bool painted) {
    final route = _route;
    if (route == null || !route.opaque) return;
    final entries = route.overlayEntries;
    if (entries.isEmpty) return;
    final entry = entries.first;
    if (painted) {
      if (entry.opaque) entry.opaque = false;
      return;
    }
    final animation = route.animation;
    if (animation != null && animation.status != AnimationStatus.completed) {
      return;
    }
    if (!entry.opaque) entry.opaque = true;
  }

  @override
  void dispose() {
    if (_activeSettleListener != null) {
      _settleController.removeStatusListener(_activeSettleListener!);
      _activeSettleListener = null;
    }
    _settleCurved?.dispose();
    _settleCurved = null;
    final progress = _progress;
    if (progress.value != 0) {
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (progress.value != 0) progress.value = 0;
        });
      } else {
        progress.value = 0;
      }
    }
    final session = _session;
    if (session != null) {
      session.offset.value = 0;
      session.dragActive = false;
      if (widget.fullWidthSwipe) session.locked = false;
    } else {
      cardDismissOffset.value = 0;
      edgeDragActive = false;
      // fullWidthSwipe 不经过 _CardRevealTransition.dispose；必须在这里清锁，
      // 否则一次手势退出后后续按钮/手势退出都会被当成已收拢而跳过动画。
      if (widget.fullWidthSwipe) cardDismissLocked = false;
    }
    _settleController.dispose();
    super.dispose();
  }

  // 把当前形态进度发布给过渡层（跟手驱动矩形 morph）。
  void _syncProgress() {
    _progress.value = widget.invertProgress ? 1 - _morph : _morph;
    final dragging = _drag > 0 || _morph > 0;
    final session = _session;
    if (session != null) {
      session.offset.value = _drag;
      session.dragActive = dragging;
    } else {
      cardDismissOffset.value = _drag;
      edgeDragActive = dragging;
    }
  }

  void _setLocked(bool value) {
    final session = _session;
    if (session != null) {
      session.locked = value;
    } else {
      cardDismissLocked = value;
    }
  }

  void _setDragActive(bool value) {
    final session = _session;
    if (session != null) {
      session.dragActive = value;
    } else {
      edgeDragActive = value;
    }
  }

  void _settleTo({
    required double targetDrag,
    required double targetMorph,
    required Duration duration,
    double velocityPx = 0,
    double totalSpan = 0,
    VoidCallback? onStart,
    required VoidCallback onComplete,
  }) {
    final settleGeneration = ++_settleGeneration;
    if (_activeSettleListener != null) {
      _settleController.removeStatusListener(_activeSettleListener!);
      _activeSettleListener = null;
    }
    _settleCurved?.dispose();
    var effectiveDuration = duration;
    if (totalSpan > 0 && duration > Duration.zero) {
      final remaining = (targetDrag - _drag).abs();
      final ratio = (remaining / totalSpan).clamp(0.25, 1.0);
      final speedBoost = velocityPx.abs() > 700
          ? (700 / velocityPx.abs()).clamp(0.55, 1.0)
          : 1.0;
      effectiveDuration = Duration(
        milliseconds: (duration.inMilliseconds * ratio * speedBoost).round(),
      );
    }
    _settleController
      ..stop()
      ..duration = motionDuration(context, effectiveDuration);
    final curved = _settleCurved = CurvedAnimation(
      parent: _settleController,
      // 归位/收拢带 spring 手感，与全屏播放器动效同一曲线族。
      curve: MotionCurve.iosSpring,
    );
    _dragAnimation = Tween<double>(
      begin: _drag,
      end: targetDrag,
    ).animate(curved);
    _morphAnimation = Tween<double>(
      begin: _morph,
      end: targetMorph,
    ).animate(curved);
    onStart?.call();
    void settleListener(AnimationStatus status) {
      if (status != AnimationStatus.completed ||
          settleGeneration != _settleGeneration) {
        if (status == AnimationStatus.completed) {
          _settleController.removeStatusListener(settleListener);
          if (identical(_activeSettleListener, settleListener)) {
            _activeSettleListener = null;
          }
        }
        return;
      }
      _settleController.removeStatusListener(settleListener);
      if (identical(_activeSettleListener, settleListener)) {
        _activeSettleListener = null;
      }
      // 0 时长动画会在 forward() 内同步完成；先清理全局手势状态，
      // 否则透明播放器会一直被当成“正在收起”，只显示半透明遮罩。
      _syncProgress();
      onComplete();
    }

    _activeSettleListener = settleListener;
    _settleController.addStatusListener(settleListener);
    _settleController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final landscape =
        widget.landscapeLayout ||
        MediaQuery.orientationOf(context) == Orientation.landscape ||
        width > MediaQuery.sizeOf(context).height ||
        View.of(context).physicalSize.width >
            View.of(context).physicalSize.height;
    if (widget.bypassOnLandscape && landscape) {
      return widget.child;
    }
    final route = ModalRoute.of(context);
    final opaqueRoute = route?.opaque ?? true;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    // 透明路由（卡片展开/播放器）必须只走内层矩形 morph 一套进度，
    // 避免外层 translate/scale 与内层裁剪互相打架。
    final cardMorph = !opaqueRoute;
    // 普通不透明页只做横向跟手位移，不再缩小加圆角。
    //
    // 以前这里在 iOS 上按收拢进度缩到 0.5、加 48 圆角并叠阴影，那是给
    // 「收进一张卡片」准备的形态。顶层的普通页并没有一个收敛目标，
    // 缩小只是把页面凭空捏小再消失，跟系统返回手势完全不像。
    final page = cardMorph
        ? widget.child
        : Transform.translate(
            offset: Offset(_drag, 0),
            child: _drag > 0.5
                ? _buildSlideEdgeChrome(
                    context,
                    edgeAlpha:
                        (1 - (_drag / (width > 0 ? width : 1))).clamp(0.0, 1.0),
                    child: widget.child,
                  )
                : widget.child,
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        page,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          // 左缘生效区与 iOS 系统手势区（约 20pt）相比略宽，提高触发
          // 成功率；页面无横向滚动内容时可整页右滑返回。
          right: widget.fullWidthSwipe ? 0 : null,
          width: widget.fullWidthSwipe ? null : (ios ? 40.0 : 32.0),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) {
              if (_route != null && !_route!.canPop) return;
              _settleController.stop();
              _setDragActive(true);
              _setUnderlyingPainted(true);
            },
            onHorizontalDragUpdate: (details) {
              if (_route != null && !_route!.canPop) return;
              if (details.delta.dx <= 0 && _drag <= 0) return;
              final max = MediaQuery.sizeOf(context).width;
              if (max <= 0) return;
              setState(() {
                _drag = (_drag + details.delta.dx).clamp(0.0, max);
                _morph = _drag / max;
              });
              _syncProgress();
            },
            onHorizontalDragEnd: (details) {
              if (_route != null && !_route!.canPop) return;
              final velocity = details.primaryVelocity ?? 0;
              if (_drag > width * 0.22 || velocity > 700) {
                // 从当前位置继续滑出屏幕右侧，成型后再 pop。宿主此时锁定
                // 反向动画，路由关闭不再回弹——普通页不能先回原位再播一遍
                // 滑出，那会看到页面"弹回去又飞走"。
                _settleTo(
                  targetDrag: width,
                  targetMorph: 1,
                  duration: MotionDuration.normal,
                  velocityPx: velocity,
                  totalSpan: width,
                  onComplete: () {
                    widget.onDismissCommit?.call();
                    unawaited(
                      Navigator.of(context).maybePop().then((popped) {
                        // 若目标页通过 PopScope 拦截了返回，解锁并柔和弹回原位，
                        // 避免页面永久卡在屏幕外不可见。
                        if (!popped && mounted) {
                          _setLocked(false);
                          _settleTo(
                            targetDrag: 0,
                            targetMorph: 0,
                            duration: MotionDuration.micro,
                            totalSpan: width,
                            onComplete: () => _setUnderlyingPainted(false),
                          );
                        }
                      }),
                    );
                  },
                );
              } else {
                _settleTo(
                  targetDrag: 0,
                  targetMorph: 0,
                  duration: MotionDuration.micro,
                  velocityPx: velocity,
                  totalSpan: width,
                  onComplete: () {
                    _setLocked(false);
                    _setUnderlyingPainted(false);
                  },
                );
              }
            },
            onHorizontalDragCancel: () {
              if (_drag <= 0 && _morph <= 0) {
                _setDragActive(false);
                _setUnderlyingPainted(false);
                return;
              }
              _settleTo(
                targetDrag: 0,
                targetMorph: 0,
                duration: MotionDuration.micro,
                totalSpan: width,
                onComplete: () {
                  _setLocked(false);
                  _setUnderlyingPainted(false);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CardRevealTransition extends StatefulWidget {
  const _CardRevealTransition({
    required this.animation,
    required this.sourceGlobalRect,
    this.sourceSnapshot,
    required this.pageKey,
    this.returnSourceKey,
    required this.child,
  });

  final Animation<double> animation;
  final Rect sourceGlobalRect;
  final ui.Image? sourceSnapshot;
  final LocalKey pageKey;
  final GlobalKey? returnSourceKey;
  final Widget child;

  @override
  State<_CardRevealTransition> createState() => _CardRevealTransitionState();
}

class _CardRevealTransitionState extends State<_CardRevealTransition> {
  _CardDismissSession? _session;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _session = _CardDismissScope.maybeOf(context);
  }

  @override
  void dispose() {
    final session = _session;
    if (session != null) {
      if (session.locked) {
        session.locked = false;
        session.progress.value = 0;
      }
    } else if (cardDismissLocked) {
      cardDismissLocked = false;
      cardDismissProgress.value = 0;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 源矩形在捕获时记录为全局坐标，但横屏侧栏会把 Navigator 放进
    // Row 的右侧 pane。必须转换到当前 morph Stack 的局部坐标，否则源卡片
    // 会在 pane 内额外偏移一次。
    final stackBox = context.findRenderObject() as RenderBox?;
    final sourceRect = stackBox == null
        ? widget.sourceGlobalRect
        : (stackBox.globalToLocal(widget.sourceGlobalRect.topLeft) &
              widget.sourceGlobalRect.size);
    final targetSize = stackBox?.size ?? MediaQuery.sizeOf(context);
    final targetRect = Offset.zero & targetSize;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final session = _CardDismissScope.maybeOf(context);
    final dismissProgress = session?.progress ?? cardDismissProgress;
    final dismissOffset = session?.offset ?? cardDismissOffset;

    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.animation,
        dismissProgress,
        dismissOffset,
      ]),
      child: RepaintBoundary(child: widget.child),
      builder: (context, child) {
        final current = _CardDismissScope.maybeOf(context);
        final progress = current?.progress ?? dismissProgress;
        final offset = current?.offset ?? dismissOffset;
        final locked = current?.locked ?? cardDismissLocked;
        final dragActive = current?.dragActive ?? edgeDragActive;
        // 跟手时用手指的 dismiss 进度，其余一切情形都听路由动画。
        //
        // 分工必须这么切，不能"取两者更大值"：
        //
        // · 拖动中（dragActive）：矩形左缘跟着手指，progress 即真相。
        // · 松手后（settle 阶段）：`_settleTo(targetMorph: 1)` 会把
        //   progress 一路推到 1，但这段用的是 iosSpring，末段缓出——
        //   若此时仍认 progress，窗口会在 settle 尾声就塌到源卡片大小，
        //   之后 `EdgeSwipeDismiss` 才 pop，路由那 240ms 反向动画全被
        //   吞掉，屏幕冻结一阵再硬切。现场录屏 f836~f842 冻结 7 帧、
        //   f843 突变就是这么来的。
        // · 所以松手瞬间就把主导权交回 `1 - animation.value`：settle 负责
        //   手指的位移归位，路由动画负责形态收拢，两条曲线互不抢权。
        //
        // locked（拖拽已完成、只等路由移除）同样不再参与几何。
        final t = locked
            ? progress.value.clamp(0.0, 1.0)
            : dragActive
            ? progress.value.clamp(0.0, 1.0)
            : (1 - widget.animation.value).clamp(0.0, 1.0);
        // 窗口从源卡片矩形 lerp 到全屏：四边各自长到屏幕边。
        // 卡片界面元素跟着窗口一起移动，宽度按当前窗宽缩放；
        // 高度用同一比例，避免半宽矮卡被窗高单独压扁。
        var currentRect = Rect.lerp(sourceRect, targetRect, 1 - t)!;
        // 跟手：拖动中卡片左缘 = 手指水平位移，手停卡停；
        // 松手动画（已锁）线性归位到源卡片位置；
        // 无拖动的正常关闭（返回按钮/系统手势）直接归位到源位置，
        // 不能再往左缘飞。
        final fingerX = offset.value;
        // 只有手指还按在屏幕上才叫"拖动"。松手后（settle / locked）
        // 矩形左缘由 settle 负责归位，这里的水平覆盖必须停手，
        // 否则会把已经收窄的窗口又拽回手指位置。
        final dragging = dragActive && !locked;
        final dismissing =
            dragging ||
            locked ||
            progress.value > 0 ||
            widget.animation.status == AnimationStatus.reverse;
        if (dragging) {
          currentRect = Rect.fromLTWH(
            fingerX * (1 - t) + sourceRect.left * t,
            currentRect.top,
            currentRect.width,
            currentRect.height,
          );
        }
        // 有快照时保留到路由结束，和真实落点同帧交接。不按几何容差
        // 提前撤掉快照，否则落点仍隐藏时会空一帧。
        final sourceSnapshot = dismissing
            ? _expandSnapshotByPage[widget.pageKey]
            : widget.sourceSnapshot;
        final returningWithSnapshot =
            dismissing &&
            sourceSnapshot != null &&
            widget.returnSourceKey != null &&
            identical(cardExpandHiddenKey, widget.returnSourceKey) &&
            cardExpandSourceHidden.value;
        const landingTolerance = 0.5;
        final handoffReady =
            (currentRect.left - sourceRect.left).abs() <= landingTolerance &&
            (currentRect.top - sourceRect.top).abs() <= landingTolerance &&
            (currentRect.right - sourceRect.right).abs() <= landingTolerance &&
            (currentRect.bottom - sourceRect.bottom).abs() <= landingTolerance;
        if (dismissing && handoffReady && !returningWithSnapshot) {
          return const SizedBox.shrink();
        }

        final reveal = returningWithSnapshot
            ? ((0.70 - t) / 0.12).clamp(0.0, 1.0)
            : dismissing
            ? ((1 - t) / 0.35).clamp(0.0, 1.0)
            : widget.sourceSnapshot == null
            ? 1.0
            : ((1 - t) / 0.18).clamp(0.0, 1.0);
        final snapshotOpacity = returningWithSnapshot
            ? ((t - 0.58) / 0.12).clamp(0.0, 1.0)
            : !dismissing && widget.sourceSnapshot != null
            ? ((t - 0.8) / 0.2).clamp(0.0, 1.0)
            : 0.0;
        // 全屏时与根 Tab 一样铺到屏幕四角；只有缩回卡片的途中需要圆角。
        final radius = 18.0 * t;
        // 收拢页先在自己的画布上完成玻璃采样，再把整个画面淡出。
        // 否则子页面的 BackdropFilter 可能读到下层已绘制的 Tab 栏底缘。
        // 真正落点的快照单独绘制，不进入这张供玻璃采样的画布。
        final isolateClosingPage = dismissing && t > 0;

        // 仅在卡片过渡态（非全屏静止且未贴死起点）绘制轻轮廓与微浮阴影，
        // 避免同底色页面之间卡片边缘融成一片；全屏静止态零额外装饰与开销。
        final inMorph = t > 0.001;
        final edgeFactor = inMorph
            ? ((t * 5.0).clamp(0.0, 1.0) * ((1 - t) * 5.0).clamp(0.0, 1.0))
            : 0.0;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final Widget windowClip = ClipRRect(
          key: const ValueKey('card-reveal-window'),
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: radius == 0 ? Clip.none : Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!isolateClosingPage)
                ColoredBox(
                  key: const ValueKey('card-reveal-background'),
                  color: backgroundColor.withValues(alpha: reveal),
                ),
              if (snapshotOpacity > 0)
                SizedBox.expand(
                  child: RawImage(
                    image: sourceSnapshot,
                    opacity: AlwaysStoppedAnimation<double>(snapshotOpacity),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                  ),
                ),
              // 目的页按窗宽等比缩放。
              //
              // 对齐必须是 topCenter：收起时窗口从底部往上缩，只有
              // 顶部（标题栏、返回键）始终留在窗口里。旧实现用 center，
              // 窗口一矮就把顶栏裁掉——那段画面里详情页已经看不见标题，
              // 只剩几行歌曲在窗口里漂着，观感是"页面散架了"。
              // 展开方向 topCenter 也让标题栏贴着窗口上缘长出来，
              // 而不是从屏幕正中往上下两边撑。
              Opacity(
                opacity: reveal,
                key: const ValueKey('card-reveal-page'),
                child: ClipRect(
                  clipBehavior: isolateClosingPage
                      ? Clip.antiAliasWithSaveLayer
                      : Clip.none,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (isolateClosingPage)
                        Positioned.fill(
                          child: ColoredBox(color: backgroundColor),
                        ),
                      OverflowBox(
                        alignment: Alignment.topCenter,
                        minWidth: targetRect.width,
                        maxWidth: targetRect.width,
                        minHeight: targetRect.height,
                        maxHeight: targetRect.height,
                        child: Transform.scale(
                          alignment: Alignment.topCenter,
                          scale: currentRect.width / targetRect.width,
                          child: SizedBox(
                            width: targetRect.width,
                            height: targetRect.height,
                            child: child,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (edgeFactor > 0.01)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(
                                alpha: (isDark ? 0.14 : 0.09) * edgeFactor,
                              ),
                          width: 0.8,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            // 展开过程中的"兜底底色"：卡片窗口还小的时候，窗口之外必须
            // 有一层东西挡住下层页面。
            //
            // 这个透明路由（opaque=false）不会裁剪下层，所以窗口矩形以外
            // 的区域直接露出首页。旧实现只有窗口内部那一层 ColoredBox，
            // 于是整段展开里首页的搜索框、功能卡片、迷你条始终可见——
            // 用户看到的就是"详情页铺开了，但首页还盖在上面"。
            //
            // 底色跟着 reveal 一起淡入（与窗口内背景同一条曲线），
            // 窗口还小的时候它是半透明的，看起来像卡片在把整屏染成底色；
            // 窗口长满时它已经是纯底色，无感。
            if (!dismissing)
              ColoredBox(
                color: backgroundColor.withValues(
                  alpha: ((1 - t) / 0.30).clamp(0.0, 1.0),
                ),
              ),
            Positioned.fromRect(
              rect: currentRect,
              child: edgeFactor > 0.01
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: (isDark ? 0.28 : 0.12) * edgeFactor,
                            ),
                            blurRadius: 20 * edgeFactor,
                            offset: Offset(0, 5 * edgeFactor),
                          ),
                        ],
                      ),
                      child: windowClip,
                    )
                  : windowClip,
            ),
          ],
        );
      },
    );
  }
}
