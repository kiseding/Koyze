import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:koyze/core/motion/motion_tokens.dart';
import 'package:koyze/core/theme/app_colors.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:koyze/core/widgets/koyze_sheet.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import '../../domain/player_spectrum_settings.dart';
import 'player_spectrum_painter.dart';

/// 频谱样式在界面上的名字。
String spectrumStyleLabel(S s, SpectrumStyle style) => switch (style) {
  SpectrumStyle.bars => s.playerSpectrumStyleBars,
  SpectrumStyle.leds => s.playerSpectrumStyleLeds,
  SpectrumStyle.dots => s.playerSpectrumStyleDots,
  SpectrumStyle.ridges => s.playerSpectrumStyleRidges,
  SpectrumStyle.steps => s.playerSpectrumStyleSteps,
};

/// 频谱样式的选择面板。
Future<void> showSpectrumStyleSheet(BuildContext context, WidgetRef ref) {
  final s = S.of(context);
  final current = ref.read(playerSpectrumProvider).style;
  return showKoyzeSheet<void>(
    context: context,
    builder: (sheetContext) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KoyzeSheetTitle(
          title: s.playerSpectrumStyle,
          onClose: () => Navigator.of(sheetContext).pop(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 24),
          child: _SpectrumStyleList(
            current: current,
            onSelect: (style) {
              ref.read(playerSpectrumProvider.notifier).setStyle(style);
              Navigator.of(sheetContext).pop();
            },
          ),
        ),
      ],
    ),
  );
}

/// 五种预览样式共用同一枚限频动画控制器与同一帧合成波形，
/// 避免五个独立 120fps Ticker 每秒计算上万次 `math.exp`。
class _SpectrumStyleList extends StatefulWidget {
  const _SpectrumStyleList({required this.current, required this.onSelect});

  final SpectrumStyle current;
  final ValueChanged<SpectrumStyle> onSelect;

  @override
  State<_SpectrumStyleList> createState() => _SpectrumStyleListState();
}

class _SpectrumStyleListState extends State<_SpectrumStyleList>
    with SingleTickerProviderStateMixin {
  static const int _minFrameIntervalUs = 33000; // ~30fps

  AnimationController? _controller;
  final ValueNotifier<int> _tickRevision = ValueNotifier<int>(0);
  List<double> _bands = _computeSyntheticBands(0.6);
  int _lastTickUs = 0;

  static List<double> _computeSyntheticBands(double t, {int count = 32}) {
    final values = List<double>.filled(count, 0);
    final c1 = 0.04 + 0.03 * math.sin(t * 1.7);
    final c2 = 0.22 + 0.07 * math.sin(t * 1.1 + 1.3);
    final c3 = 0.46 + 0.09 * math.sin(t * 0.9 + 2.1);
    final c4 = 0.72 + 0.06 * math.sin(t * 1.4 + 0.5);
    final rem = 1 - (t * 2.4 % 1);
    final pulse = 0.55 + 0.45 * rem * rem;
    for (var i = 0; i < count; i++) {
      final x = i / (count - 1);
      var e = 0.0;
      e += 0.95 * _bump(x, c1, 0.10);
      e += 0.72 * _bump(x, c2, 0.14);
      e += 0.48 * _bump(x, c3, 0.16);
      e += 0.30 * _bump(x, c4, 0.15);
      values[i] = (e * pulse).clamp(0.0, 1.0);
    }
    return values;
  }

  static double _bump(double x, double center, double width) {
    final d = (x - center) / width;
    return math.exp(-d * d);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _controller?.stop();
    } else {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2600),
      )..addListener(_onTick);
      if (!_controller!.isAnimating) {
        _lastTickUs = 0;
        _controller!.repeat();
      }
    }
  }

  void _onTick() {
    final controller = _controller;
    if (controller == null) return;
    final nowUs = DateTime.now().microsecondsSinceEpoch;
    if (_lastTickUs != 0 && nowUs - _lastTickUs < _minFrameIntervalUs) return;
    _lastTickUs = nowUs;
    _bands = _computeSyntheticBands(controller.value * 2.6);
    _tickRevision.value++;
  }

  @override
  void dispose() {
    _controller?.dispose();
    _tickRevision.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final accent = AppColors.accentOf(context);
    final border = AppColors.cardBorder(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final style in SpectrumStyle.values)
          _SpectrumStyleTile(
            style: style,
            label: spectrumStyleLabel(s, style),
            selected: widget.current == style,
            accent: accent,
            border: border,
            tickRevision: _tickRevision,
            bands: () => _bands,
            onTap: () => widget.onSelect(style),
          ),
      ],
    );
  }
}

/// 样式选择面板里的一行：左边是实时预览，右边是样式名。
class _SpectrumStyleTile extends StatelessWidget {
  const _SpectrumStyleTile({
    required this.style,
    required this.label,
    required this.selected,
    required this.accent,
    required this.border,
    required this.tickRevision,
    required this.bands,
    required this.onTap,
  });

  final SpectrumStyle style;
  final String label;
  final bool selected;
  final Color accent;
  final Color border;
  final ValueNotifier<int> tickRevision;
  final List<double> Function() bands;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: AnimatedContainer(
            duration: MotionDuration.micro,
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
            decoration: BoxDecoration(
              color: selected
                  ? accent.withValues(alpha: 0.10)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? accent.withValues(alpha: 0.55)
                    : border.withValues(alpha: 0.55),
              ),
            ),
            child: Row(
              children: [
                RepaintBoundary(
                  child: SizedBox(
                    width: 118,
                    height: 34,
                    child: ValueListenableBuilder<int>(
                      valueListenable: tickRevision,
                      builder: (context, revision, _) {
                        final currentBands = bands();
                        return CustomPaint(
                          painter: SpectrumPainter(
                            display: currentBands,
                            peak: currentBands,
                            style: style,
                            accent: accent,
                            trackColor: border,
                            revision: revision,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                if (selected) Icon(Icons.check, size: 18, color: accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
