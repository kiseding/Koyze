import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_log.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/fx_switch.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../l10n/app_strings.dart';
import '../../settings/presentation/settings_provider.dart';
import '../domain/lyric_font.dart';
import '../presentation/lyric_effects.dart';
import '../presentation/lyric_font_provider.dart';
import 'lyric_preview.dart';

/// 歌词显示设置页。
///
/// 从底部弹窗改成整页：这一页现在有模糊、字号、偏移、字体、附加行好几组，
/// 弹窗里挤下来只会一直滚，而且弹窗的关闭手势和滑杆拖动会互相抢。
///
/// 路由挂在 `/lyric-display`，和其它子页共用 `expandablePage`：入口那行的
/// 矩形会一起带过去，打开是从设置行长成整页、关闭是收拢回那一行，中途还能
/// 右滑跟手返回。这里曾经用 `MaterialPageRoute`，转场是系统默认的整页横推，
/// 和全应用其它子页不是一套。
class LyricDisplayScreen extends ConsumerStatefulWidget {
  const LyricDisplayScreen({super.key});

  @override
  ConsumerState<LyricDisplayScreen> createState() => _LyricDisplayScreenState();
}

class _LyricDisplayScreenState extends ConsumerState<LyricDisplayScreen> {
  bool _pickingFont = false;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final offset = ref.watch(lyricOffsetProvider);
    final scale = ref.watch(lyricScaleProvider);
    final align = ref.watch(lyricAlignProvider);
    final textAlign = ref.watch(lyricTextAlignProvider);
    final translation = ref.watch(lyricTranslationProvider);
    final blur = ref.watch(lyricBlurProvider);
    final entrance =
        LyricEntranceStyle.values[ref.watch(lyricEntranceProvider).clamp(0, 3)];
    final font = ref.watch(lyricFontProvider);

    return Scaffold(
      backgroundColor: AppColors.scaffold(context),
      extendBodyBehindAppBar: true,
      appBar: KoyzePageAppBar(title: s.lyricDisplay),
      body: ShellContentFrame(
        child: ListView(
          padding: koyzeAppBarContentPadding(
            context,
            extra: 8,
            bottom: 40 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            LyricPreview(
              scale: scale,
              blur: blur,
              showTranslation: translation,
              entrance: entrance,
              fontFamily: font.family,
              textAlign: textAlign,
            ),
            KoyzeSectionHeader(
              title: s.lyricDistortion,
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
            ),
            _LyricSectionCard(
              children: [
                _LyricSlider(
                  label: s.lyricBlur,
                  valueText: '${(blur * 100).round()}%',
                  value: blur,
                  min: LyricBlurNotifier.minBlur,
                  max: LyricBlurNotifier.maxBlur,
                  divisions: 20,
                  onChanged: (value) =>
                      ref.read(lyricBlurProvider.notifier).setBlur(value),
                  hint: s.lyricBlurHint,
                ),
                _LyricSlider(
                  label: s.lyricFontScale,
                  valueText: '${(scale * 100).round()}%',
                  value: scale,
                  min: LyricScaleNotifier.minScale,
                  max: LyricScaleNotifier.maxScale,
                  divisions: 10,
                  onChanged: (value) =>
                      ref.read(lyricScaleProvider.notifier).setScale(value),
                ),
                _LyricSlider(
                  label: s.lyricAlign,
                  valueText: '${(align * 100).round()}%',
                  value: align,
                  min: LyricAlignNotifier.minAlign,
                  max: LyricAlignNotifier.maxAlign,
                  divisions: 20,
                  onChanged: (value) =>
                      ref.read(lyricAlignProvider.notifier).setAlign(value),
                ),
                _LyricChoiceRow(
                  label: s.lyricTextAlign,
                  values: [
                    (0, s.lyricTextAlignLeft),
                    (1, s.lyricTextAlignCenter),
                    (2, s.lyricTextAlignRight),
                  ],
                  selected: textAlign,
                  onSelected: (value) =>
                      ref.read(lyricTextAlignProvider.notifier).setAlign(value),
                ),
              ],
            ),
            KoyzeSectionHeader(
              title: s.lyricTiming,
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
            ),
            _LyricSectionCard(
              children: [
                _LyricSlider(
                  label: s.lyricOffset,
                  valueText: _offsetLabel(offset),
                  value: offset.toDouble(),
                  min: LyricOffsetNotifier.minOffsetMs.toDouble(),
                  max: LyricOffsetNotifier.maxOffsetMs.toDouble(),
                  divisions: 40,
                  onChanged: (value) => ref
                      .read(lyricOffsetProvider.notifier)
                      .setOffset(value.round()),
                  hint: s.lyricOffsetHint,
                ),
              ],
            ),
            KoyzeSectionHeader(
              title: s.lyricFont,
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
            ),
            _FontTile(
              fontName: font.displayName,
              loading: font.loading || _pickingFont,
              onPick: _pickFont,
              onClear: font.isCustom
                  ? () => ref.read(lyricFontProvider.notifier).clear()
                  : null,
            ),
            KoyzeSectionHeader(
              title: s.lyricExtras,
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
            ),
            _LyricSectionCard(
              children: [
                _LyricSwitch(
                  label: s.lyricTranslation,
                  value: translation,
                  onChanged: (value) => ref
                      .read(lyricTranslationProvider.notifier)
                      .setEnabled(value),
                ),
                _LyricChoiceRow(
                  label: s.lyricEntrance,
                  values: [
                    (0, s.lyricEntranceSlide),
                    (1, s.lyricEntranceFade),
                    (2, s.lyricEntranceZoom),
                    (3, s.lyricEntranceBlur),
                  ],
                  selected: entrance.index,
                  onSelected: (value) => ref
                      .read(lyricEntranceProvider.notifier)
                      .setAnimation(value),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  ref
                      .read(lyricOffsetProvider.notifier)
                      .setOffset(LyricOffsetNotifier.defaultOffsetMs);
                  ref.read(lyricScaleProvider.notifier).setScale(1);
                  ref.read(lyricAlignProvider.notifier).setAlign(0.38);
                  ref
                      .read(lyricTextAlignProvider.notifier)
                      .setAlign(LyricTextAlignNotifier.left);
                  ref
                      .read(lyricBlurProvider.notifier)
                      .setBlur(LyricBlurNotifier.defaultBlur);
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 42),
                  backgroundColor: AppColors.fill(context),
                  foregroundColor: AppColors.secondaryText(context),
                  side: BorderSide(color: AppColors.hairline(context)),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: Text(
                  s.resetToDefault,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 选字体：立刻弹系统文件选择器，选完立即生效。
  ///
  /// 三种非正常路径都各有明确反馈：取消什么都不做（不弹提示，用户自己知道
  /// 取消了）；格式不支持 / 内容不是字体 / 太大，各给一条对应文案；读取异常
  /// 走兜底的通用失败提示，并把细节写进诊断日志。
  Future<void> _pickFont() async {
    final s = S.of(context);
    setState(() => _pickingFont = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: kLyricFontExtensions.toList(growable: false),
        withData: true,
      );
      if (!mounted) return;
      if (result == null || result.files.isEmpty) {
        AppLog.instance.record('lyric.font', 'font pick cancelled');
        return;
      }
      final picked = result.files.single;
      final bytes = picked.bytes;
      if (bytes == null) {
        showAppNotification(
          s.lyricFontReadFailed,
          type: AppNotificationType.error,
        );
        return;
      }
      await ref
          .read(lyricFontProvider.notifier)
          .adopt(fileName: picked.name, bytes: bytes);
      if (!mounted) return;
      showAppNotification(
        s.lyricFontApplied,
        type: AppNotificationType.success,
      );
    } on LyricFontException catch (error) {
      if (!mounted) return;
      AppLog.instance.record(
        'lyric.font',
        'font rejected: ${error.issue.name} ${error.detail ?? ''}',
        level: AppLogLevel.warning,
      );
      showAppNotification(
        _messageFor(s, error),
        type: AppNotificationType.error,
      );
    } on Object catch (error, stackTrace) {
      if (!mounted) return;
      AppLog.instance.record(
        'lyric.font',
        'font pick failed: $error',
        level: AppLogLevel.error,
        stackTrace: stackTrace,
      );
      showAppNotification(
        s.lyricFontReadFailed,
        type: AppNotificationType.error,
      );
    } finally {
      if (mounted) setState(() => _pickingFont = false);
    }
  }

  String _messageFor(S s, LyricFontException error) {
    return switch (error.issue) {
      LyricFontIssue.unsupportedFormat => s.lyricFontUnsupported,
      LyricFontIssue.tooLarge => s.lyricFontTooLarge,
      LyricFontIssue.emptyFile => s.lyricFontEmpty,
      LyricFontIssue.invalidData => s.lyricFontInvalid,
      LyricFontIssue.unavailablePath => s.lyricFontReadFailed,
      LyricFontIssue.loadFailed => s.lyricFontLoadFailed,
    };
  }

  static String _offsetLabel(int ms) {
    if (ms == 0) return '0 ms';
    final sign = ms > 0 ? '+' : '−';
    return '$sign${ms.abs()} ms';
  }
}

class _LyricSectionCard extends StatelessWidget {
  const _LyricSectionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      style: AppGlassStyle.regular,
      backdrop: false,
      solidBehind: true,
      borderRadius: BorderRadius.circular(AppSpace.cardRadius),
      border: Border.fromBorderSide(AppGlass.hairline(context)),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 0.6,
                color: AppColors.hairline(context),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: children[i],
            ),
          ],
        ],
      ),
    );
  }
}

class _LyricSlider extends StatelessWidget {
  const _LyricSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.hint,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? hint;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.onScaffold(context),
                ),
              ),
            ),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: AppText.tabular,
                color: AppColors.accentTextOf(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: accent,
            inactiveTrackColor: AppColors.fill2(context),
            thumbColor: accent,
            overlayColor: accent.withValues(alpha: 0.14),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          ),
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              hint!,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: AppColors.mutedText(context),
              ),
            ),
          ),
      ],
    );
  }
}

class _LyricSwitch extends StatelessWidget {
  const _LyricSwitch({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return FxSwitchTile(
      value: value,
      onChanged: onChanged,
      title: Text(
        label,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.onScaffold(context),
        ),
      ),
      contentPadding: EdgeInsets.zero,
      accent: AppColors.accentOf(context),
    );
  }
}

/// 一行横向可选项（入场动画）。
///
/// 用 [SegmentedButton] 而不是下拉：可选项只有 4 个，摊开比多一次点击好，
/// 而且当前值一眼可见。
class _LyricChoiceRow extends StatelessWidget {
  const _LyricChoiceRow({
    required this.label,
    required this.values,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final List<(int, String)> values;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.onScaffold(context),
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [
            for (final (value, text) in values)
              ButtonSegment<int>(value: value, label: Text(text)),
          ],
          selected: {selected},
          onSelectionChanged: (next) {
            if (next.isNotEmpty) {
              HapticFeedback.selectionClick();
              onSelected(next.first);
            }
          },
          style: SegmentedButton.styleFrom(
            minimumSize: const Size(0, 42),
            selectedBackgroundColor: AppColors.accentOf(
              context,
            ).withValues(alpha: 0.16),
            selectedForegroundColor: AppColors.accentTextOf(context),
            foregroundColor: AppColors.secondaryText(context),
            side: BorderSide(color: AppColors.hairline(context)),
            textStyle: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// 自定义字体这一行：一句当前状态 + 「选择」「恢复默认」。
class _FontTile extends StatelessWidget {
  const _FontTile({
    required this.fontName,
    required this.loading,
    required this.onPick,
    required this.onClear,
  });

  final String? fontName;
  final bool loading;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    return GlassSurface(
      style: AppGlassStyle.regular,
      // 这一行是列表里的普通一项，背后只有页面底色——没有别的内容会从它背后
      // 经过，模糊一层纯色和直接混色逐像素相同。用 solidBehind 声明这一点，
      // 虚化档开到 100% 也不会为它多付一次全宽采样。
      backdrop: false,
      solidBehind: true,
      borderRadius: BorderRadius.circular(AppSpace.cardRadius),
      border: Border.fromBorderSide(AppGlass.hairline(context)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: (fontName == null ? AppColors.mutedText(context) : accent)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: loading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: AppLoadingIndicator(
                          strokeWidth: 2,
                          color: accent,
                        ),
                      )
                    : Icon(
                        Icons.font_download_outlined,
                        size: 19,
                        color: fontName == null
                            ? AppColors.secondaryText(context)
                            : accentText,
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
                    fontName ?? s.lyricFontDefaultName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s.lyricFontFormats,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.mutedText(context),
                    ),
                  ),
                ],
              ),
            ),
            if (onClear != null)
              TextButton(
                key: const Key('lyric-font-reset'),
                onPressed: loading ? null : onClear,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.secondaryText(context),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 40),
                ),
                child: Text(
                  s.lyricFontReset,
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            const SizedBox(width: 6),
            FilledButton.tonal(
              onPressed: loading ? null : onPick,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 40),
                shape: const StadiumBorder(),
              ),
              child: Text(
                s.lyricFontPick,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
