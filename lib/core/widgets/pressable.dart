import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../card_expand.dart';
import '../motion/motion_tokens.dart';

/// 按下缩放动效包装器，用于主要可点击控件。
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final Duration duration;
  final BorderRadius? borderRadius;
  final String? semanticLabel;
  final bool? selected;
  final String? tooltip;
  final bool captureExpandRect;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.scale = MotionScale.press,
    this.duration = MotionDuration.micro,
    this.borderRadius,
    this.semanticLabel,
    this.selected,
    this.tooltip,
    this.captureExpandRect = false,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _pressed = false;
  bool _releasing = false;
  final FocusNode _focusNode = FocusNode();
  final GlobalKey _expandAnchorKey = GlobalKey();

  void _setPressed(bool value) {
    if (_pressed == value && (!value || !_releasing)) return;
    setState(() {
      _pressed = value;
      if (value || _releasing) _releasing = false;
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onActivate = widget.onTap;
    final interactiveChild = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: onActivate == null
          ? null
          : (_) {
              _focusNode.requestFocus();
              _setPressed(true);
            },
      onTapUp: onActivate == null
          ? null
          : (_) {
              setState(() {
                _pressed = false;
                _releasing = true;
              });
              if (!widget.captureExpandRect) {
                onActivate.call();
                return;
              }
              final anchor = _expandAnchorKey.currentContext;
              final pending = anchor == null
                  ? Future<void>.value()
                  : captureCardExpandOrigin(anchor);
              onActivate.call();
              // 需要挂一个兜底，否则 GPU 回读失败时未处理的异步异常
              // 会冒到 zone 外。它必须在 call 之后——放在前面就是死等。
              pending.catchError((Object _) {});
            },
      onTapCancel: onActivate == null ? null : () => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: motionDuration(
          context,
          _releasing ? const Duration(milliseconds: 220) : widget.duration,
        ),
        curve: _releasing ? MotionCurve.emphasize : MotionCurve.easeOutQuart,
        onEnd: () {
          if (_releasing && mounted) {
            setState(() => _releasing = false);
          }
        },
        child: AnimatedOpacity(
          opacity: _pressed ? 0.92 : 1,
          duration: motionDuration(context, widget.duration),
          child: widget.captureExpandRect
              ? RepaintBoundary(
                  key: _expandAnchorKey,
                  child: widget.borderRadius == null
                      ? widget.child
                      : ClipRRect(
                          borderRadius: widget.borderRadius!,
                          child: widget.child,
                        ),
                )
              : (widget.borderRadius == null
                    ? widget.child
                    : ClipRRect(
                        borderRadius: widget.borderRadius!,
                        child: widget.child,
                      )),
        ),
      ),
    );

    final visibleChild = widget.captureExpandRect
        ? CardExpandSourceVisibility(
            sourceKey: _expandAnchorKey,
            child: interactiveChild,
          )
        : interactiveChild;

    return Semantics(
      label: widget.semanticLabel,
      button: true,
      enabled: onActivate != null,
      selected: widget.selected,
      tooltip: widget.tooltip,
      onTap: onActivate,
      child: FocusableActionDetector(
        focusNode: _focusNode,
        enabled: onActivate != null,
        mouseCursor: onActivate == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onActivate?.call();
              return null;
            },
          ),
        },
        child: ExcludeSemantics(child: visibleChild),
      ),
    );
  }
}
