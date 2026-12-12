import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/motion/motion_tokens.dart';
import '../../../../core/player_route_progress.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/theme/effect_policy.dart';
import '../../../../core/theme/glass_config.dart';
import '../../../../core/widgets/artwork_image.dart';
import '../../../../core/widgets/liquid_glass.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/root_shell_layout.dart';
import '../../../../core/widgets/song_artwork.dart';
import '../../../../router/app_router.dart';
import '../../../../core/widgets/play_pulse_button.dart';
import '../player_provider.dart';
import '../../../lyric/presentation/lyric_provider.dart';
import '../../../home/presentation/widgets/mini_bar.dart';

class _MiniLyricText extends ConsumerWidget {
  final bool hasSong;
  final String fallback;
  final Color color;

  const _MiniLyricText({
    required this.hasSong,
    required this.fallback,
    required this.color,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(currentLyricProvider);
    final currentLineIndex = ref.watch(currentLineIndexProvider);

    var subtitle = fallback;
    if (hasSong &&
        lyrics.isNotEmpty &&
        currentLineIndex >= 0 &&
        currentLineIndex < lyrics.lines.length) {
      subtitle = lyrics.lines[currentLineIndex].text;
    }

    return Text(
      subtitle,
      style: TextStyle(fontSize: 13, color: color),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _MiniTimeBadge extends ConsumerWidget {
  const _MiniTimeBadge({required this.hasSong, required this.fallback});

  final bool hasSong;
  final Duration fallback;

  String _fmt(Duration d) {
    final secs = d.inSeconds < 0 ? 0 : d.inSeconds;
    final m = secs ~/ 60;
    final s = secs % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!hasSong) return const SizedBox.shrink();
    final position = ref.watch(playerPositionProvider);
    final total = ref.watch(durationProvider).value ?? fallback;
    if (total <= Duration.zero) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Text(
        '${_fmt(position)} / ${_fmt(total)}',
        maxLines: 1,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: AppColors.mutedText(context),
          fontFeatures: AppText.tabular,
        ),
      ),
    );
  }
}

class _MiniProgressHairline extends ConsumerWidget {
  const _MiniProgressHairline({
    required this.hasSong,
    required this.fallback,
    this.height = 2,
  });

  final bool hasSong;
  final Duration fallback;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!hasSong) return const SizedBox.shrink();
    final position = ref.watch(playerPositionProvider);
    final total = ref.watch(durationProvider).value ?? fallback;
    final totalMs = total.inMilliseconds;
    final ratio = totalMs > 0
        ? (position.inMilliseconds / totalMs).clamp(0.0, 1.0)
        : 0.0;
    final accent = AppColors.accentOf(context);
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: accent.withValues(alpha: 0.14)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: ratio,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(2),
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

/// 迷你播放条（v3.0.7 的排布）：一条玻璃栏，左侧封面 + 曲名/歌词，
/// 右侧作词、播放、下一首三个控件。
///
/// 材质换成和顶部 tab 胶囊同一块液态玻璃，两处 chrome 才像同一套系统。
class MiniPlayer extends ConsumerStatefulWidget {
  final bool floating;
  final bool alwaysShow;
  final GlassQuality glassQuality;

  const MiniPlayer({
    super.key,
    this.floating = false,
    this.alwaysShow = false,
    this.glassQuality = GlassQuality.premium,
  });

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  /// 已按播放器档位预热过封面的地址。
  String? _prewarmedArtwork;

  /// 迷你栏是打开全屏播放器的主入口，播放器里的飞行封面按 1080 解码。
  /// 在这一档提前预热，点开时封面已经解码好，不会先空一两帧再弹出来。
  void _prewarmPlayerArtwork(String? artwork) {
    if (artwork == null || artwork.isEmpty || artwork == _prewarmedArtwork) {
      return;
    }
    _prewarmedArtwork = artwork;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _prewarmedArtwork != artwork) return;
      precacheImage(
        ResizeImage.resizeIfNeeded(
          kPlayerArtworkDecodeWidth,
          null,
          ArtworkNetworkImage(artwork),
        ),
        context,
      ).catchError((Object _) {
        // 预热失败不影响迷你栏；打开播放器时会走正常的按需加载。
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentMusic = ref.watch(currentMusicProvider);
    final isPlaying = ref.watch(isPlayingProvider);
    final playerService = ref.watch(playerServiceProvider);
    _prewarmPlayerArtwork(currentMusic?.artwork);

    if (currentMusic == null && !widget.alwaysShow) {
      return const SizedBox.shrink();
    }

    final isPlayingValue = isPlaying.value ?? false;
    // 无歌曲时也必须保留虚化。
    //
    // 这里曾经按「没有内容就不必付采样成本」降成 [GlassQuality.minimal]，
    // 但 minimal 的定义就是**不读取背景**——于是空态迷你条退化成一层半透明
    // 实色，和旁边的搜索框、底部标签栏这些真玻璃并排放在一起，一眼就能看出
    // 不是同一套材质。空态是用户每天打开 App 都会看到的默认画面，为省一点
    // 静态采样的开销牺牲它的观感不划算：这块区域面积小，而且只覆盖在页面
    // 底部一条，代价远低于整屏列表。
    final quality = widget.glassQuality;

    final titleColor = AppColors.onScaffold(context);
    final subColor = AppColors.secondaryText(context);
    final surface = AppColors.fill2(context);

    final title = currentMusic?.name ?? S.of(context).notPlaying;
    final fallbackSubtitle = currentMusic?.singer ?? S.of(context).noLyrics;

    return Material(
      color: Colors.transparent,
      child: SizedBox(
        height: widget.floating ? kMiniBarFloatingHeight : kMiniBarHeight,
        child: LiquidGlassSurface(
          borderRadius: BorderRadius.circular(widget.floating ? 24 : 20),
          blur: GlassEffectConfig.controlBarBlur,
          saturation: GlassEffectConfig.controlBarSaturation,
          tint: AppGlass.tintBase(context, style: AppGlassStyle.bar),
          keepBlurWhileScrolling: true,
          quality: quality,
          boxShadow: AppGlass.shadowFor(
            context,
            style: AppGlassStyle.bar,
            emphasized: widget.floating,
          ),
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.floating ? kMiniBarFloatingPaddingLeft : kMiniBarPaddingLeft,
                  7,
                  kMiniBarPaddingRight,
                  7,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final spaciousBar =
                        widget.floating && constraints.maxWidth >= 960;
                    final showExtraTransport =
                        widget.floating && constraints.maxWidth >= 500;
                    final showTimeBadge =
                        widget.floating && constraints.maxWidth >= 620;
                    final controlsWidth = widget.floating
                      ? kMiniBarFloatingControlsWidth
                      : kMiniBarControlsWidth;
                    return Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            label: S.of(context).openNowPlaying,
                            button: true,
                            enabled: currentMusic != null,
                            child: InkWell(
                              onTap: currentMusic != null
                                  ? () =>
                                        pushPlayerRoute(context, hasSong: true)
                                  : null,
                              borderRadius: BorderRadius.circular(16),
                              child: Row(
                                children: [
                                  Container(
                                    width: widget.floating
                                        ? kMiniBarFloatingArtworkSize
                                        : kMiniBarArtworkSize,
                                    height: widget.floating
                                        ? kMiniBarFloatingArtworkSize
                                        : kMiniBarArtworkSize,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        widget.floating ? 17 : 13,
                                      ),
                                      color: surface,
                                      border: Border.all(
                                        color: AppColors.hairline(context),
                                        width: 0.6,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: ValueListenableBuilder<double>(
                                      valueListenable: playerRouteProgress,
                                      builder: (context, progress, child) {
                                        final hideCover =
                                            progress > 0 && progress < 1;
                                        return Opacity(
                                          opacity: hideCover ? 0 : 1,
                                          child: child,
                                        );
                                      },
                                      child: AnimatedSwitcher(
                                        duration: motionDuration(
                                          context,
                                          MotionDuration.normal,
                                        ),
                                        switchInCurve: MotionCurve.easeOut,
                                        switchOutCurve: MotionCurve.easeIn,
                                        transitionBuilder: (child, animation) {
                                          return FadeTransition(
                                            opacity: animation,
                                            child: ScaleTransition(
                                              scale: Tween<double>(
                                                begin: 0.90,
                                                end: 1,
                                              ).animate(animation),
                                              child: child,
                                            ),
                                          );
                                        },
                                        child: KeyedSubtree(
                                          key: ValueKey(currentMusic?.id),
                                          child: currentMusic == null
                                              ? Icon(
                                                  Icons.music_note_rounded,
                                                  color: subColor,
                                                  size: 25,
                                                )
                                              : SongArtwork(
                                                  currentMusic,
                                                  fit: BoxFit.cover,
                                                  placeholder: Icon(
                                                    Icons.music_note_rounded,
                                                    color: subColor,
                                                    size: 25,
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          title,
                                          style: AppText.cardTitle(titleColor)
                                              .copyWith(
                                                fontSize: spaciousBar
                                                    ? 15.5
                                                    : null,
                                                height: 1.2,
                                              ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 2.5),
                                        RepaintBoundary(
                                          child: _MiniLyricText(
                                            hasSong: currentMusic != null,
                                            fallback: fallbackSubtitle,
                                            color: subColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (showTimeBadge)
                          RepaintBoundary(
                            child: _MiniTimeBadge(
                              hasSong: currentMusic != null,
                              fallback: currentMusic?.duration ?? Duration.zero,
                            ),
                          ),
                        if (showExtraTransport)
                          Pressable(
                            semanticLabel: S.of(context).previous,
                            onTap: currentMusic == null
                                ? null
                                : () {
                                    HapticFeedback.selectionClick();
                                    playerService.previous();
                                  },
                            child: SizedBox(
                              width: spaciousBar ? 48 : 40,
                              height: spaciousBar ? 48 : 40,
                              child: Center(
                                child: Icon(
                                  Icons.skip_previous_rounded,
                                  size: spaciousBar ? 26 : 24,
                                  color: currentMusic == null
                                      ? subColor
                                      : titleColor,
                                ),
                              ),
                            ),
                          ),
                        SizedBox(
                          width: spaciousBar
                              ? controlsWidth + 24
                              : controlsWidth,
                          child: RepaintBoundary(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                Pressable(
                                  semanticLabel: S.of(context).openLyrics,
                                  onTap: currentMusic == null
                                      ? null
                                      : () {
                                          HapticFeedback.selectionClick();
                                          pushPlayerRoute(
                                            context,
                                            hasSong: true,
                                            openLyrics: true,
                                          );
                                        },
                                  child: SizedBox(
                                    width: spaciousBar ? 48 : 40,
                                    height: spaciousBar ? 48 : 40,
                                    child: Center(
                                      child: Icon(
                                        Icons.subject_rounded,
                                        size: spaciousBar ? 24 : 22,
                                        color: currentMusic == null
                                            ? subColor
                                            : titleColor,
                                      ),
                                    ),
                                  ),
                                ),
                                PlayPulseButton(
                                  isPlaying: isPlayingValue,
                                  onPressed: currentMusic == null
                                      ? null
                                      : () => playerService.togglePlay(),
                                  enabled: currentMusic != null,
                                  size: spaciousBar
                                      ? 48
                                      : (widget.floating
                                            ? kMiniBarFloatingPlaySize
                                            : 38),
                                  iconSize: spaciousBar
                                      ? 27
                                      : (widget.floating ? 25 : 23),
                                  mini: true,
                                ),
                                Pressable(
                                  semanticLabel: S.of(context).next,
                                  onTap: currentMusic == null
                                      ? null
                                      : () {
                                          HapticFeedback.selectionClick();
                                          playerService.next();
                                        },
                                  child: SizedBox(
                                    width: spaciousBar ? 48 : 40,
                                    height: spaciousBar ? 48 : 40,
                                    child: Center(
                                      child: Icon(
                                        Icons.skip_next_rounded,
                                        size: spaciousBar ? 28 : 26,
                                        color: currentMusic == null
                                            ? subColor
                                            : titleColor,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: IgnorePointer(
                  child: _MiniProgressHairline(
                    hasSong: currentMusic != null,
                    fallback: currentMusic?.duration ?? Duration.zero,
                    height:
                        widget.floating && isUltraWideCockpitOf(context)
                        ? 3.0
                        : 2.0,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
