import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:koyze/core/theme/app_colors.dart';
import 'package:koyze/core/audio/equalizer_bridge.dart';
import 'package:koyze/core/theme/app_tokens.dart';
import 'package:koyze/core/widgets/fx_icon_button.dart';
import 'package:koyze/core/widgets/fx_switch.dart';
import 'package:koyze/core/widgets/app_notification.dart';
import 'package:koyze/core/widgets/gradient_bar_backgrounds.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/core/widgets/root_shell_layout.dart';
import 'package:koyze/features/equalizer/domain/equalizer_preset.dart';
import 'package:koyze/features/equalizer/presentation/equalizer_provider.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:koyze/features/settings/presentation/settings_section_card.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/origo_chrome.dart';

/// 均衡器。频段数由设备决定（Android 上常见 5 段，也有 10 段实现），
/// 所以这里一律按播放器上报的布局渲染。
class EqualizerScreen extends ConsumerStatefulWidget {
  const EqualizerScreen({super.key});

  @override
  ConsumerState<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends ConsumerState<EqualizerScreen> {
  @override
  void initState() {
    super.initState();
    // 播放器可能刚在后台激活，进入页面时补读一次真实频段布局。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(equalizerProvider.notifier).refreshLayout();
    });
  }

  /// 导入 AutoEQ 文件。支持 ParametricEQ.txt 与 GraphicEQ.txt 两种导出。
  Future<void> _importAutoEq() async {
    final s = S.of(context);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['txt', 'csv', 'eq'],
        withData: true,
      );
      final file = result?.files.single;
      if (file == null) return;
      String content;
      final bytes = file.bytes;
      if (bytes != null) {
        content = utf8.decode(bytes, allowMalformed: true);
      } else if (file.path != null) {
        content = await File(file.path!).readAsString();
      } else {
        return;
      }
      final ok = await ref
          .read(equalizerProvider.notifier)
          .importAutoEq(content, name: file.name);
      if (!mounted) return;
      showAppNotification(
        ok ? s.autoEqImported(file.name) : s.autoEqImportFailed,
        type: ok ? AppNotificationType.success : AppNotificationType.error,
      );
    } catch (error) {
      if (!mounted) return;
      showAppNotification(
        s.autoEqImportFailed,
        type: AppNotificationType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(equalizerProvider);

    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // 列表可滚动到栏内部（栏高度不变），顶栏磨砂才可见。
        extendBodyBehindAppBar: true,
        appBar: KoyzePageAppBar(
          title: S.of(context).equalizer,
          actions: [
            FxIconButton(
              tooltip: S.of(context).autoEqImport,
              onPressed: state.supported ? () => _importAutoEq() : null,
              icon: Icon(
                Icons.file_open_outlined,
                size: 20,
                color: AppColors.onScaffold(context).withValues(
                  alpha: state.supported ? 1.0 : 0.36,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: state.supported
                  ? () {
                      HapticFeedback.selectionClick();
                      ref.read(equalizerProvider.notifier).resetToFlat();
                    }
                  : null,
              icon: const Icon(Icons.restart_alt_rounded, size: 17),
              label: Text(S.of(context).reset),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accentTextOf(context),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        body: state.loading
            ? _buildLoadingSkeleton(context)
            : ShellContentFrame(
                child: ListView(
                  padding: koyzeAppBarContentPadding(
                    context,
                    extra: 8,
                    bottom: 32 + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    _buildSwitchCard(context, state),
                    if (!state.supported) ...[
                      const SizedBox(height: 16),
                      _buildUnsupportedNotice(context, state),
                    ] else ...[
                      const SizedBox(height: 18),
                      _buildPresetSection(context, state),
                      if (state.settings.usesParametricAutoEq) ...[
                        const SizedBox(height: 16),
                        _buildParametricCard(context, state),
                      ],
                      const SizedBox(height: 18),
                      _buildBandSection(context, state),
                      const SizedBox(height: 12),
                      _buildFootnote(context, state),
                    ],
                    // 以下两段与均衡器是否可用无关：它们各自判断自己的引擎
                    // 能力。均衡器在 iOS 上没有实现，但交叉馈送 / 响度 / 限幅
                    // 在 mpv 上照样能用——把整页当成一个开关会把能用的功能
                    // 一起藏掉。
                    if (ref.watch(audioEnhancementSupportedProvider)) ...[
                      const SizedBox(height: 22),
                      _buildEnhancementSection(context),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildLoadingSkeleton(BuildContext context) {
    final fill = AppColors.fill(context);
    return ShellContentFrame(
      child: KoyzeShimmer(
        child: ListView(
          padding: koyzeAppBarContentPadding(context, extra: 8, bottom: 32),
          children: [
            Container(
              height: 76,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < 6; i++)
                  Container(
                    width: i.isEven ? 74 : 92,
                    height: 36,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Container(
              height: 240,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchCard(BuildContext context, EqualizerState state) {
    final onToggle = state.supported
        ? (bool value) =>
              ref.read(equalizerProvider.notifier).setEnabled(value)
        : null;
    return _Card(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onToggle == null
              ? null
              : () => onToggle(!state.settings.enabled),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(
              children: [
                const SettingsRowIconBadge(icon: Icons.equalizer_rounded),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        S.of(context).equalizer,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onScaffold(context),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        state.supported
                            ? S.of(context).equalizerHint
                            : S.of(context).unavailableOnPlatform,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.secondaryText(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FxSwitch(value: state.settings.enabled, onChanged: onToggle),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUnsupportedNotice(BuildContext context, EqualizerState state) {
    // 两种「不可用」必须分开说。引擎回退是可诊断的问题（libmpv 没起来），
    // 说成「当前平台不支持」会让用户以为设备没有这个能力，从此不再尝试。
    final fallback = state.unavailable == EqualizerUnavailable.engineFallback;
    final s = S.of(context);
    return _Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              fallback
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline_rounded,
              size: 20,
              color: fallback
                  ? AppColors.warning
                  : AppColors.secondaryText(context),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fallback
                        ? s.equalizerEngineFallback
                        : s.equalizerUnavailable,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    fallback
                        ? s.equalizerEngineFallbackBody
                        : s.equalizerUnavailableBody,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: AppColors.secondaryText(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetSection(BuildContext context, EqualizerState state) {
    final notifier = ref.read(equalizerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KoyzeSectionHeader(
          title: S.of(context).presets,
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in equalizerPresets)
              KoyzeChoicePill(
                label: S.of(context).presetName(preset.id),
                selected: state.settings.presetId == preset.id,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  notifier.selectPreset(preset.id);
                },
                dense: true,
              ),
            // 「自定义」不是可点的预设，只在手动拖过频段后作为状态提示出现。
            if (state.settings.isCustom)
              KoyzeChoicePill(
                label: S.of(context).customPreset,
                selected: true,
                onPressed: null,
                dense: true,
              ),
          ],
        ),
      ],
    );
  }

  /// 参数化 AutoEQ 的信息卡。
  ///
  /// 每个滤波器按原样下发，滑块就失去了意义——那五个频段不再对应任何真实
  /// 的滤波器，拖动只会覆盖掉刚导入的曲线。所以这里换成一张说明卡加一个
  /// Preamp 调节，而不是继续画一排会骗人的滑块。
  Widget _buildParametricCard(BuildContext context, EqualizerState state) {
    final s = S.of(context);
    final settings = state.settings;
    return _Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: AppColors.accentOf(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.autoEqParametric(settings.autoEqBiquads.length),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              s.autoEqParametricHint,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: AppColors.secondaryText(context),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  s.preamp,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.onScaffold(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Slider(
                    value: settings.preampDb.clamp(-24.0, 12.0),
                    min: -24,
                    max: 12,
                    divisions: 72,
                    label: '${settings.preampDb.toStringAsFixed(1)} dB',
                    onChanged: state.interactive
                        ? (value) => ref
                              .read(equalizerProvider.notifier)
                              .setPreamp(value)
                        : null,
                  ),
                ),
                SizedBox(
                  width: 62,
                  child: Text(
                    '${settings.preampDb.toStringAsFixed(1)} dB',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onScaffold(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            Text(
              s.preampHint,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: AppColors.mutedText(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBandSection(BuildContext context, EqualizerState state) {
    final layout = state.effectiveLayout;
    final gains = state.gains;
    final interactive = state.interactive;
    final notifier = ref.read(equalizerProvider.notifier);
    final span = layout.maxDecibels - layout.minDecibels;
    final zeroRatio = span > 0
        ? (layout.maxDecibels / span).clamp(0.0, 1.0)
        : 0.5;
    // 顶部数值区高约 20px（字号 12 + 4px 间距），滑轨区高 168px。
    final zeroLineTop = 20.0 + 168.0 * zeroRatio;

    return _Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final needsScroll =
                    layout.bandCount > 0 &&
                    constraints.maxWidth / layout.bandCount < 48;
                Widget buildRack(double width) {
                  return SizedBox(
                    width: width,
                    child: Stack(
                      children: [
                        Positioned(
                          left: 4,
                          right: 4,
                          top: zeroLineTop,
                          child: IgnorePointer(
                            child: Container(
                              height: 1,
                              color: AppColors.hairline(context),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < layout.bandCount; i++)
                              Expanded(
                                child: _BandSlider(
                                  gain: gains[i],
                                  minDecibels: layout.minDecibels,
                                  maxDecibels: layout.maxDecibels,
                                  centerFrequency: layout.centerFrequencies[i],
                                  enabled: interactive,
                                  onChanged: (value) =>
                                      notifier.setBandGain(i, value),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                }

                if (!needsScroll) {
                  return buildRack(constraints.maxWidth);
                }
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: buildRack(layout.bandCount * 52.0),
                );
              },
            ),
            const SizedBox(height: 6),
            Text(
              interactive
                  ? S.of(context).gainDb
                  : S.of(context).enableEqualizerToAdjust,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.mutedText(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFootnote(BuildContext context, EqualizerState state) {
    final layout = state.effectiveLayout;
    final range =
        '${layout.minDecibels.toStringAsFixed(0)} ~ '
        '${layout.maxDecibels.toStringAsFixed(0)} dB';
    final text = state.layoutReady
        ? S.of(context).bandsReady(layout.bandCount, range)
        : S.of(context).bandsPending;
    return Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        height: 1.5,
        color: AppColors.mutedText(context),
      ),
    );
  }

  /// 音频增强：交叉馈送、响度均衡、削波保护。
  ///
  /// 这三项以前在「设置 > 播放」里，和淡入淡出、跳过静音、预缓存挤在一起。
  /// 它们和均衡器是同一类东西——都往引擎的滤镜链上挂一段处理，改的是声音
  /// 本身——所以搬到这里，一个页面就能把「音色怎么调」全部调完。
  Widget _buildEnhancementSection(BuildContext context) {
    final s = S.of(context);
    final settings = ref.watch(audioEnhancementProvider);
    final notifier = ref.read(audioEnhancementProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KoyzeSectionHeader(
          title: s.audioEnhancementSection,
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        ),
        _Card(
          child: _DividedColumn(
            children: [
              _SwitchRow(
                icon: Icons.spatial_audio_off_rounded,
                tone: const Color(0xFF3E8BFF),
                title: s.crossfeed,
                subtitle: s.crossfeedSubtitle,
                value: settings.crossfeedEnabled,
                onChanged: notifier.setCrossfeedEnabled,
              ),
              // 强度只在开着的时候才有意义，和设置页里的从属关系一致。
              if (settings.crossfeedEnabled)
                _SliderRow(
                  title: s.crossfeedStrength,
                  value: settings.crossfeedStrength,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  label: '${(settings.crossfeedStrength * 100).round()}%',
                  onChanged: notifier.setCrossfeedStrength,
                ),
              _SwitchRow(
                icon: Icons.graphic_eq_rounded,
                tone: const Color(0xFF34C759),
                title: s.loudnessLeveling,
                subtitle: s.loudnessLevelingSubtitle,
                value: settings.loudnessEnabled,
                onChanged: notifier.setLoudnessEnabled,
              ),
              _SwitchRow(
                icon: Icons.shield_outlined,
                tone: const Color(0xFFFF9F2E),
                title: s.limiterProtection,
                subtitle: s.limiterProtectionSubtitle,
                value: settings.limiterEnabled,
                onChanged: notifier.setLimiterEnabled,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          s.audioEnhancementSectionHint,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.5,
            color: AppColors.mutedText(context),
          ),
        ),
      ],
    );
  }
}

/// 卡片里的若干行，行与行之间插一条发丝线。
///
/// 卡片里可能夹着条件行（交叉馈送强度只在开着时出现），手写数组很容易把
/// 分隔线落在错的位置，或者最后一行多出一条尾巴。这里按「真正的子项」算，
/// 条件行加不加都不会错位。
class _DividedColumn extends StatelessWidget {
  const _DividedColumn({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          children[i],
          if (i < children.length - 1)
            Divider(
              height: 1,
              thickness: 0.6,
              indent: 58,
              endIndent: 16,
              color: AppColors.hairline(context),
            ),
        ],
      ],
    );
  }
}

/// 卡片里的一行开关：整行可点，左边图标徽章 + 标题 + 副标题，右边开关。
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    this.tone,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final Color? tone;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              SettingsRowIconBadge(icon: icon, tone: tone),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.onScaffold(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: AppColors.secondaryText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FxSwitch(value: value, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

/// 卡片里的一行滑块：拖动即时生效，右侧显示百分比。
///
/// 增强参数必须边听边调，所以这里不做「确定后才应用」——notifier 内部有
/// 120 ms 合并窗口，连续拖动不会把属性写入打爆。
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.label,
    required this.onChanged,
  });

  final String title;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.onScaffold(context),
                  ),
                ),
              ),
              SizedBox(
                width: 48,
                child: Text(
                  label,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onScaffold(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: label,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      style: AppGlassStyle.regular,
      solidBehind: true,
      borderRadius: BorderRadius.circular(18),
      border: Border.fromBorderSide(
        AppGlass.hairline(context, emphasized: false),
      ),
      child: child,
    );
  }
}

/// 单个频段的竖直滑块：上大下小，符合均衡器的直觉。
class _BandSlider extends StatelessWidget {
  const _BandSlider({
    required this.gain,
    required this.minDecibels,
    required this.maxDecibels,
    required this.centerFrequency,
    required this.enabled,
    required this.onChanged,
  });

  final double gain;
  final double minDecibels;
  final double maxDecibels;
  final double centerFrequency;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final value = gain.clamp(minDecibels, maxDecibels);
    final span = maxDecibels - minDecibels;
    // 0.5 dB 步进，便于精确复现预设之外的曲线。
    final divisions = span > 0 ? (span * 2).round() : null;
    final nonZero = enabled && value.abs() >= 0.05;
    final valueColor = nonZero
        ? AppColors.accentTextOf(context)
        : enabled
        ? AppColors.onScaffold(context)
        : AppColors.mutedText(context);

    return Column(
      children: [
        Text(
          _formatGain(value),
          maxLines: 1,
          style: TextStyle(
            fontSize: 12,
            fontWeight: nonZero ? FontWeight.w700 : FontWeight.w600,
            color: valueColor,
            fontFeatures: AppText.tabular,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 40,
          height: 168,
          child: RotatedBox(
            // 逆时针 90°：滑块右端（最大值）转到上方。
            quarterTurns: 3,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: accent,
                inactiveTrackColor: AppColors.fill2(context),
                thumbColor: accent,
                overlayColor: accent.withValues(alpha: 0.14),
                disabledActiveTrackColor: AppColors.mutedText(context),
                disabledInactiveTrackColor: AppColors.fill(context),
                disabledThumbColor: AppColors.mutedText(context),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
              ),
              child: Slider(
                min: minDecibels,
                max: maxDecibels,
                divisions: divisions,
                value: value,
                onChanged: enabled ? onChanged : null,
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _formatFrequency(centerFrequency),
            maxLines: 1,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.secondaryText(context),
              fontFeatures: AppText.tabular,
            ),
          ),
        ),
      ],
    );
  }
}

String _formatGain(double gain) {
  final rounded = gain.roundToDouble();
  final text = gain == rounded
      ? rounded.toStringAsFixed(0)
      : gain.toStringAsFixed(1);
  return gain > 0 ? '+$text' : text;
}

String _formatFrequency(double hz) {
  if (hz >= 1000) {
    final kilo = hz / 1000;
    final text = kilo == kilo.roundToDouble()
        ? kilo.toStringAsFixed(0)
        : kilo.toStringAsFixed(1);
    return '${text}kHz';
  }
  return '${hz.toStringAsFixed(0)}Hz';
}
