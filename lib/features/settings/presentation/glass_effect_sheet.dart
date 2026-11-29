import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/glass_config.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../../core/widgets/fx_switch.dart';
import '../../../core/widgets/koyze_sheet.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../../../core/widgets/liquid_glass_filter.dart';
import '../../../l10n/app_strings.dart';
import '../../player/presentation/player_provider.dart';
import 'settings_provider.dart';

/// 「界面质感」面板：不透明度 + 虚化两根滑杆。
///
/// 以前这两项直接摆在设置列表里，拖的时候只能看周围的分区卡片。可设置页的
/// 卡片是 `solidBehind` 的（背后只有页面底色），虚化那一根在那里拖到底也
/// 看不出任何变化——等于盲调。现在合成一行、点开一个面板，面板顶部放一块
/// 用当前封面渲染的玻璃条：拖动时它同步变透、变糊，两档各自在改什么一眼
/// 就能看见。交互和全屏播放器那张背景面板保持一致。
Future<void> showGlassEffectSheet(BuildContext context) {
  return showKoyzeSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const GlassEffectSheet(),
  );
}

class GlassEffectSheet extends ConsumerWidget {
  const GlassEffectSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final opacity = ref.watch(glassOpacityProvider);
    final blur = ref.watch(glassBlurProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KoyzeSheetTitle(
          title: s.glassEffect,
          subtitle: s.glassEffectHint,
          onClose: () => Navigator.pop(context),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            children: [
              const _GlassPreview(),
              const SizedBox(height: 16),
              const _LiquidGlassToggle(),
              const SizedBox(height: 14),
              _GlassEffectSlider(
                label: s.glassOpacity,
                value: opacity,
                min: GlassEffectConfig.minSurfaceOpacity,
                divisions: 20,
                onChanged: (next) {
                  // 立刻写进静态配置，预览和整页的玻璃面同一帧跟着变。
                  GlassEffectConfig.setSurfaceOpacity(next);
                  ref.read(glassOpacityProvider.notifier).setOpacity(next);
                },
                onChangeEnd: () =>
                    ref.read(glassOpacityProvider.notifier).flush(),
              ),
              const SizedBox(height: 10),
              _GlassEffectSlider(
                label: s.glassBlur,
                value: blur,
                min: GlassEffectConfig.minSurfaceBlur,
                divisions: 20,
                onChanged: (next) {
                  GlassEffectConfig.setSurfaceBlur(next);
                  ref.read(glassBlurProvider.notifier).setBlur(next);
                },
                onChangeEnd: () => ref.read(glassBlurProvider.notifier).flush(),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    const opacityDefault =
                        GlassEffectConfig.defaultSurfaceOpacity;
                    const blurDefault = GlassEffectConfig.defaultSurfaceBlur;
                    const liquidDefault = GlassEffectConfig.defaultLiquidGlass;
                    GlassEffectConfig.setSurfaceOpacity(opacityDefault);
                    GlassEffectConfig.setSurfaceBlur(blurDefault);
                    GlassEffectConfig.setLiquidGlass(liquidDefault);
                    ref
                        .read(liquidGlassProvider.notifier)
                        .setEnabled(liquidDefault);
                    ref
                        .read(glassOpacityProvider.notifier)
                        .setOpacity(opacityDefault);
                    ref.read(glassOpacityProvider.notifier).flush();
                    ref.read(glassBlurProvider.notifier).setBlur(blurDefault);
                    ref.read(glassBlurProvider.notifier).flush();
                  },
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: AppColors.mutedText(context),
                  ),
                  child: Text(
                    s.resetToDefault,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 预览：当前封面 + 一条真正的玻璃迷你播放条。
///
/// 玻璃条走的是页面里同一个 [LiquidGlassSurface]，所以不透明度和虚化没有
/// 另算一套近似值——面板里看到的就是顶栏、迷你栏上会发生的事。
class _GlassPreview extends ConsumerWidget {
  const _GlassPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final music = ref.watch(currentMusicProvider);
    final cover = music?.artwork;
    final accent = AppColors.accentOf(context);
    final foreground = AppColors.onScaffold(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 150,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (cover != null && cover.isNotEmpty)
              ArtworkImage(cover, fit: BoxFit.cover, cacheWidth: 720)
            else
              const _PreviewBackdrop(),
            // 固定叠一层硬边测试图案。当前封面可能整片都很柔，单靠它看不
            // 出虚化档位差，也看不清折射把边缘弯成什么样；色块与斜带要在
            // 任何封面下都存在，玻璃条正好压在它们上面。
            CustomPaint(painter: _BlobPainter(accent)),
            // 压一层很浅的暗角，浅色封面上的白字才立得住。
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x22000000), Color(0x55000000)],
                ),
              ),
            ),
            Center(
              child: LiquidGlassSurface(
                // 预览故意用比普通卡片更高的基线：滑杆从 0 拖到 100 时，
                // sigma 从 0 变到这一档的两倍，隔着硬边图案能直接看出来。
                // 真正复制到顶栏/迷你栏的仍是它们各自的基线，只是共用同一
                // 个档位换算，不是另算一套近似值。
                blur: AppGlass.blurSheet,
                saturation: AppGlass.saturate,
                backdrop: true,
                keepBlurWhileScrolling: true,
                borderRadius: BorderRadius.circular(14),
                borderColor: AppGlass.hairline(context).color,
                child: SizedBox(
                  width: 236,
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: cover != null && cover.isNotEmpty
                                ? ArtworkImage(cover, fit: BoxFit.cover)
                                : const _PreviewBackdrop(),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                music?.name ?? s.playerBackdropPreviewEmpty,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: foreground,
                                ),
                              ),
                              if (music != null && music.singer.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  music.singer,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.secondaryText(context),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            size: 16,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // 一圈发丝边：浅色封面糊到浅色面板上时，预览的边界还在。
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.cardBorder(context),
                    width: 0.8,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 没有封面时的底图。
///
/// 渐变只负责压住大面积留白。真正让虚化和折射显形的是 [_BlobPainter]，
/// 它现在无论有没有封面都会叠在背景上。
class _PreviewBackdrop extends StatelessWidget {
  const _PreviewBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B2340), Color(0xFF2A1730)],
        ),
      ),
    );
  }
}

/// 预览里的硬边测试图案。
///
/// 封面本身经常是一整片柔和色块，折射前后几乎一样。色块和斜带必须在任何
/// 封面下都存在，玻璃条压在它们上面，档位变化才看得见。
class _BlobPainter extends CustomPainter {
  const _BlobPainter(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = true;
    canvas.drawCircle(
      Offset(size.width * 0.18, size.height * 0.22),
      size.height * 0.46,
      paint..color = const Color(0xFF3E6BE0).withValues(alpha: 0.42),
    );
    canvas.drawCircle(
      Offset(size.width * 0.78, size.height * 0.78),
      size.height * 0.52,
      paint..color = const Color(0xFFC2457B).withValues(alpha: 0.38),
    );
    canvas.drawCircle(
      Offset(size.width * 0.62, size.height * 0.16),
      size.height * 0.22,
      paint..color = accent.withValues(alpha: 0.42),
    );
    // 一条斜带：虚化拉高时它会先糊开，比圆圈更容易看出档位。
    final band = Path()
      ..moveTo(size.width * 0.05, size.height)
      ..lineTo(size.width * 0.42, 0)
      ..lineTo(size.width * 0.52, 0)
      ..lineTo(size.width * 0.15, size.height)
      ..close();
    canvas.drawPath(band, paint..color = Colors.white.withValues(alpha: 0.16));
  }

  @override
  bool shouldRepaint(covariant _BlobPainter oldDelegate) =>
      oldDelegate.accent != accent;
}

/// 液态玻璃开关。
///
/// 它换的是「玻璃怎么成形」，不是「玻璃有多浓」：打开后边缘会按斯涅尔定律
/// 弯折背后的内容、分通道错位出色散，再按法线打高光，染色被压到几乎为零。
/// 下面两根滑杆照常生效，只是虚化会被折算成更轻的档位——隔着折射看，糊满档
/// 反而会把折射糊没，玻璃又变成一块毛玻璃。
///
/// 着色器只在启动时编译一次。编译不出来（软件渲染、老设备）时置灰并写明
/// 原因，不要让人以为打开了却没效果。
class _LiquidGlassToggle extends ConsumerWidget {
  const _LiquidGlassToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final enabled = ref.watch(liquidGlassProvider);
    final available = LiquidGlassShader.available;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.liquidGlass,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.onScaffold(context),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                available ? s.liquidGlassSubtitle : s.liquidGlassUnavailable,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color: AppColors.secondaryText(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Opacity(
          opacity: available ? 1 : 0.4,
          child: IgnorePointer(
            ignoring: !available,
            child: FxSwitch(
              // 不可用时一律显示为关：此刻确实没在用这套材质。
              value: enabled && available,
              onChanged: (next) {
                // 先写静态配置：预览和整页的玻璃面同一帧换材质，不等外层重建。
                GlassEffectConfig.setLiquidGlass(next);
                ref.read(liquidGlassProvider.notifier).setEnabled(next);
              },
              height: 40,
            ),
          ),
        ),
      ],
    );
  }
}

class _GlassEffectSlider extends StatelessWidget {
  const _GlassEffectSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final int divisions;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(min, 1.0).toDouble();
    final percent = '${(clamped * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.onScaffold(context),
                ),
              ),
            ),
            Text(
              percent,
              style: TextStyle(
                fontSize: 12.5,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: AppColors.secondaryText(context),
              ),
            ),
          ],
        ),
        Slider(
          value: clamped,
          min: min,
          max: 1,
          divisions: divisions,
          label: percent,
          activeColor: AppColors.accentOf(context),
          inactiveColor: AppColors.cardBorder(context),
          onChanged: onChanged,
          onChangeEnd: (_) => onChangeEnd(),
        ),
      ],
    );
  }
}
