import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../motion/motion_tokens.dart';
import '../theme/app_colors.dart';

/// 协调同一列表内多个 [KoyzeSwipeActionTile] 的展开状态：
/// 同一时刻最多只允许一行左滑露出操作按钮，并在滚动或切换页码时统一收起。
class KoyzeSwipeController extends ChangeNotifier {
  Object? _openKey;

  Object? get openKey => _openKey;

  bool isOpen(Object key) => _openKey == key;

  void open(Object key) {
    if (_openKey == key) return;
    _openKey = key;
    notifyListeners();
  }

  void close([Object? key]) {
    if (_openKey == null) return;
    if (key != null && _openKey != key) return;
    _openKey = null;
    notifyListeners();
  }
}

/// 歌单歌曲行的左滑露出操作容器：
/// * 左滑卡片平滑露出右侧圆角红色「移除」按钮，右滑、点卡片空白处、滚动或滑开另一行时自动收起；
/// * 仅接管水平手势，纵向滚动零冲突；多选/编辑态传 `enabled: false` 即完全透传；
/// * 同步注册无障碍自定义动作，屏幕阅读器用户也可直接触发移除。
class KoyzeSwipeActionTile extends StatefulWidget {
  const KoyzeSwipeActionTile({
    super.key,
    required this.itemKey,
    required this.child,
    required this.actionLabel,
    required this.onAction,
    this.actionIcon = Icons.delete_outline_rounded,
    this.actionColor,
    this.actionExtent = 84,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.margin,
    this.enabled = true,
    this.controller,
  });

  final Object itemKey;
  final Widget child;
  final String actionLabel;
  final VoidCallback onAction;
  final IconData actionIcon;
  final Color? actionColor;
  final double actionExtent;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? margin;
  final bool enabled;
  final KoyzeSwipeController? controller;

  @override
  State<KoyzeSwipeActionTile> createState() => _KoyzeSwipeActionTileState();
}

class _KoyzeSwipeActionTileState extends State<KoyzeSwipeActionTile>
    with SingleTickerProviderStateMixin {
  static const double _gapBetweenCardAndAction = 8;
  static const double _maxOverscroll = 14;
  static const double _openThreshold = 0.42;
  static const double _flingVelocity = 280;

  late final AnimationController _snapController;
  Animation<double>? _snapAnimation;
  double _offset = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _snapController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onSnapTick);
    widget.controller?.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant KoyzeSwipeActionTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onControllerChanged);
      widget.controller?.addListener(_onControllerChanged);
    }
    if (oldWidget.itemKey != widget.itemKey || !widget.enabled) {
      _resetImmediate();
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onControllerChanged);
    _snapController
      ..removeListener(_onSnapTick)
      ..dispose();
    super.dispose();
  }

  void _onSnapTick() {
    final anim = _snapAnimation;
    if (!mounted || anim == null) return;
    setState(() => _offset = anim.value);
  }

  void _onControllerChanged() {
    if (!mounted || _dragging) return;
    final shouldStayOpen = widget.controller?.isOpen(widget.itemKey) ?? false;
    if (!shouldStayOpen && _offset < -0.5) {
      _animateTo(0);
    }
  }

  void _resetImmediate() {
    _snapController.stop();
    _snapAnimation = null;
    _dragging = false;
    _offset = 0;
  }

  void _animateTo(double target, {bool immediate = false}) {
    _snapController.stop();
    if (!mounted) return;
    if (immediate || reduceMotion(context) || (_offset - target).abs() < 0.5) {
      _snapAnimation = null;
      setState(() => _offset = target);
      return;
    }
    _snapAnimation = Tween<double>(begin: _offset, end: target).animate(
      CurvedAnimation(parent: _snapController, curve: Curves.easeOutCubic),
    );
    _snapController.forward(from: 0);
  }

  void _open({bool haptic = false}) {
    if (haptic) HapticFeedback.selectionClick();
    widget.controller?.open(widget.itemKey);
    _animateTo(-widget.actionExtent);
  }

  void _close({bool immediate = false}) {
    widget.controller?.close(widget.itemKey);
    _animateTo(0, immediate: immediate);
  }

  void _handleDragStart(DragStartDetails _) {
    if (!widget.enabled) return;
    _snapController.stop();
    _snapAnimation = null;
    _dragging = true;
    // 准备滑开当前行时，先收起列表中已展开的其他行。
    if (widget.controller != null &&
        widget.controller!.openKey != null &&
        widget.controller!.openKey != widget.itemKey) {
      widget.controller!.close();
    }
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled || !_dragging || !mounted) return;
    final dx = details.delta.dx;
    if (dx == 0) return;
    double next;
    final raw = _offset + dx;
    if (raw >= 0) {
      next = 0;
    } else if (raw >= -widget.actionExtent) {
      next = raw;
    } else {
      final extra = (-raw - widget.actionExtent) * 0.22;
      next = -(widget.actionExtent + extra.clamp(0.0, _maxOverscroll));
    }
    if (next != _offset) {
      setState(() => _offset = next);
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!widget.enabled || !_dragging) return;
    _dragging = false;
    final vx = details.primaryVelocity ?? 0;
    final shouldOpen =
        vx < -_flingVelocity ||
        (vx <= _flingVelocity &&
            _offset <= -widget.actionExtent * _openThreshold);
    if (shouldOpen) {
      _open(haptic: true);
    } else {
      _close();
    }
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    if (_offset <= -widget.actionExtent * 0.5) {
      _open();
    } else {
      _close();
    }
  }

  void _handleActionTap() {
    HapticFeedback.mediumImpact();
    _close(immediate: true);
    widget.onAction();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.margin != null
          ? Padding(padding: widget.margin!, child: widget.child)
          : widget.child;
    }

    final openFraction = (-_offset / widget.actionExtent).clamp(0.0, 1.0);
    final isRevealed = openFraction > 0.25;
    final actionWidth = (widget.actionExtent - _gapBetweenCardAndAction).clamp(
      56.0,
      widget.actionExtent,
    );
    final actionBg = widget.actionColor ?? AppColors.error;

    final Widget foreground = isRevealed
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
            child: AbsorbPointer(child: widget.child),
          )
        : widget.child;

    Widget content = Stack(
      fit: StackFit.passthrough,
      children: [
        if (openFraction > 0.01)
          Positioned(
            top: 0,
            bottom: 0,
            right: 0,
            width: actionWidth,
            child: IgnorePointer(
              ignoring: openFraction < 0.35,
              child: Opacity(
                opacity: (openFraction * 1.35).clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 0.88 + 0.12 * openFraction,
                  alignment: Alignment.centerRight,
                  child: Semantics(
                    button: true,
                    label: widget.actionLabel,
                    child: Material(
                      key: const ValueKey('koyze-swipe-action-button'),
                      color: actionBg,
                      borderRadius: widget.borderRadius,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: _handleActionTap,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              widget.actionIcon,
                              color: Colors.white,
                              size: 20,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              widget.actionLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Transform.translate(offset: Offset(_offset, 0), child: foreground),
      ],
    );

    content = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _handleDragStart,
      onHorizontalDragUpdate: _handleDragUpdate,
      onHorizontalDragEnd: _handleDragEnd,
      onHorizontalDragCancel: _handleDragCancel,
      child: content,
    );

    content = Semantics(
      customSemanticsActions: {
        CustomSemanticsAction(label: widget.actionLabel): widget.onAction,
      },
      child: content,
    );

    if (widget.margin != null) {
      content = Padding(padding: widget.margin!, child: content);
    }
    return content;
  }
}
