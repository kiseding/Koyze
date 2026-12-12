import 'dart:async';
import 'dart:ui' as ui;
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../domain/lyric.dart';
import '../presentation/lyric_provider.dart';
import 'interlude_dots.dart';
import 'lyric_effects.dart';
import 'lyric_font_provider.dart';
import 'lyric_text_align.dart';
import 'word_motion.dart';
import '../../player/presentation/player_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../player/domain/music_item.dart';
import '../../../core/motion/motion_tokens.dart';
import '../../../core/widgets/loading_widget.dart';

String _formatLyricTime(Duration duration) {
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

class LyricView extends ConsumerStatefulWidget {
  final bool isFullScreen;

  const LyricView({super.key, this.isFullScreen = false});

  @override
  ConsumerState<LyricView> createState() => _LyricViewState();
}

class _LyricViewState extends ConsumerState<LyricView>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  int _lastScrolledIndex = -1;
  String _lyricsIdentity = '';
  bool _isUserScrolling = false;
  bool _programmaticScroll = false;

  /// 1.0 = 正常跟唱（景深虚化 + 远行渐隐）；0.0 = 用户手动滚词浏览（全行清晰）。
  late final AnimationController _focusBlurController = AnimationController(
    vsync: this,
    value: 1.0,
  );

  /// 是否已经完整显示过一次歌词。首屏那次不播入场动画（页面转场已经够了），
  /// 之后每次从加载态回到歌词都算换歌，值得播。
  bool _entrancePlayedOnce = false;

  Timer? _resumeFollowTimer;

  bool get _shortFullScreen {
    if (!widget.isFullScreen || !mounted) return false;
    return MediaQuery.sizeOf(context).height < 520;
  }

  double get _baseItemExtent =>
      widget.isFullScreen ? (_shortFullScreen ? 48.0 : 64.0) : 44.0;
  double get _verticalPadding =>
      widget.isFullScreen ? (_shortFullScreen ? 68.0 : 150.0) : 80.0;

  /// 行高随内容与字号变化。
  ///
  /// `ListView.builder` 用了 [itemExtent]，滚动定位才能靠 `index * extent` 直接
  /// 算出来（未构建的行拿不到 `RenderObject`）。代价是每行高度必须一致：多出
  /// 音译/翻译一行以及当前行两行折行时要把整个行高一起抬高，避免被裁掉。
  double _itemExtent(Lyrics lyrics, double scale) {
    final hasTranslation = lyrics.lines.any(
      (line) => line.translation != null && line.translation!.isNotEmpty,
    );
    return _baseItemExtent * scale + (hasTranslation ? 18.0 * scale : 0.0);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _scrollToCurrent(force: true),
    );
  }

  void _setUserScrolling(bool active) {
    if (_isUserScrolling == active) return;
    _isUserScrolling = active;
    final target = active ? 0.0 : 1.0;
    if (!mounted || reduceMotion(context)) {
      _focusBlurController.value = target;
      return;
    }
    _focusBlurController.animateTo(
      target,
      duration: active
          ? const Duration(milliseconds: 160)
          : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _enterManualScroll() {
    _resumeFollowTimer?.cancel();
    _setUserScrolling(true);
  }

  void _scheduleResumeFollow() {
    _resumeFollowTimer?.cancel();
    _resumeFollowTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      _setUserScrolling(false);
      _lastScrolledIndex = -1;
      _scrollToCurrent(force: true);
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification) {
      if (notification.direction != ScrollDirection.idle) {
        _programmaticScroll = false;
        _enterManualScroll();
      }
    } else if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null || !_programmaticScroll) {
        _programmaticScroll = false;
        _enterManualScroll();
      }
    } else if (notification is ScrollEndNotification) {
      if (_isUserScrolling && !_programmaticScroll) {
        _scheduleResumeFollow();
      }
    }
    return false;
  }

  @override
  void dispose() {
    _resumeFollowTimer?.cancel();
    _focusBlurController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrent({bool force = false}) {
    if (!mounted) return;
    final idx = ref.read(currentLineIndexProvider);
    final lyrics = ref.read(currentLyricProvider);
    if (lyrics.isEmpty || idx < 0) return;
    if (!force && (_isUserScrolling || idx == _lastScrolledIndex)) return;
    _lastScrolledIndex = idx;
    _scrollToLine(idx);
  }

  void _scrollToLine(int index, {double? extent, double? align}) {
    if (!_scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToLine(index, extent: extent, align: align);
      });
      return;
    }
    final position = _scrollController.position;
    final viewport = position.viewportDimension;
    final itemExtent =
        extent ??
        _itemExtent(
          ref.read(currentLyricProvider),
          ref.read(lyricScaleProvider),
        );
    final double anchor = align ?? ref.read<double>(lyricAlignProvider);
    // 固定行高估算：ListView.builder 未构建的行 ensureVisible 会失败
    final rawOffset = _verticalPadding + index * itemExtent - viewport * anchor;
    final target = rawOffset.clamp(0.0, position.maxScrollExtent);

    _programmaticScroll = true;
    if (reduceMotion(context)) {
      _scrollController.jumpTo(target);
      _programmaticScroll = false;
      return;
    }
    _scrollController
        .animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          _programmaticScroll = false;
        });
  }

  @override
  Widget build(BuildContext context) {
    final loadState = ref.watch(currentLyricLoadProvider);
    final lyrics = loadState.lyrics;
    final currentLineIndex = ref.watch(currentLineIndexProvider);
    // 高亮和间奏点按歌词时间戳推进，列表可以提前滚到下一句。
    final timedLineIndex = ref.watch(timedLineIndexProvider);
    final currentMusic = ref.watch(currentMusicProvider);

    final primary = AppColors.onScaffold(context);
    final secondary = AppColors.secondaryText(context);
    final muted = AppColors.mutedText(context);
    final accent = AppColors.accentOf(context);

    // 换歌/重载歌词时强制滚到当前行
    final identity = '${currentMusic?.id ?? ''}:${lyrics.raw.hashCode}';
    if (identity != _lyricsIdentity) {
      _lyricsIdentity = identity;
      _lastScrolledIndex = -1;
      _resumeFollowTimer?.cancel();
      _isUserScrolling = false;
      _focusBlurController.value = 1.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToCurrent(force: true);
      });
    } else if (currentLineIndex != _lastScrolledIndex &&
        currentLineIndex >= 0 &&
        !_isUserScrolling) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToCurrent();
      });
    }

    if (loadState.isLoading) {
      return _buildStatusState(
        icon: AppLoadingIndicator(strokeWidth: 2.5, color: accent),
        title: S.of(context).lyricsLoading,
        message: currentMusic == null
            ? S.of(context).fetchingLyrics
            : '${currentMusic.name} - ${currentMusic.singer}',
        primary: primary,
        muted: muted,
        secondary: secondary,
      );
    }

    if (loadState.error != null) {
      return _buildStatusState(
        icon: Icon(Icons.error_outline, size: 34, color: muted),
        title: S.of(context).lyricsFailed,
        message: S.of(context).checkNetwork,
        actionLabel: S.of(context).retry,
        onAction: () => _retryLyric(currentMusic),
        primary: primary,
        muted: muted,
        secondary: secondary,
      );
    }

    if (lyrics.isEmpty) {
      return _buildStatusState(
        icon: Icon(Icons.music_note, size: 34, color: muted),
        title: S.of(context).lyricsEmpty,
        message: currentMusic != null
            ? '${currentMusic.name} - ${currentMusic.singer}'
            : S.of(context).lyricsUnavailable,
        actionLabel: S.of(context).searchLyrics,
        onAction: () => _retryLyric(currentMusic),
        primary: primary,
        muted: muted,
        secondary: secondary,
      );
    }

    final scale = ref.watch(lyricScaleProvider);
    final textAlign = ref.watch(lyricTextAlignProvider);
    final showTranslation = ref.watch(lyricTranslationProvider);
    final blurAmount = ref.watch(lyricBlurProvider);
    // 进到这一段说明歌词已经拿到并要画出来了。置位放在 build 里而不是动画
    // 结束回调里：动画中途被打断（用户马上又切歌）也不该让下一首歌少播一次。
    final playEntranceOnMount = _entrancePlayedOnce;
    _entrancePlayedOnce = true;
    final entrance =
        LyricEntranceStyle.values[ref.watch(lyricEntranceProvider).clamp(0, 3)];
    // 自定义字体的字体族是异步注册的：没注册好之前 family 为 null，退回主题
    // 字体，注册完成后这个 provider 一变，整段歌词就换成新字体。
    final lyricFamily = ref.watch(lyricFontProvider).family;
    final itemExtent = _itemExtent(lyrics, scale);
    final upcomingColor = AppColors.isDark(context) ? AppColors.white : primary;
    final restInactiveColor = widget.isFullScreen
        ? primary.withValues(alpha: 0.35)
        : muted;
    final browseInactiveColor = primary.withValues(
      alpha: widget.isFullScreen ? 0.78 : 0.80,
    );
    final restTransColor = muted.withValues(alpha: 0.55);
    final browseTransColor = secondary.withValues(alpha: 0.78);

    final lyricList = NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: AnimatedBuilder(
        animation: _focusBlurController,
        builder: (context, _) {
          final focus = _focusBlurController.value.clamp(0.0, 1.0);
          final inactiveColor = Color.lerp(
            browseInactiveColor,
            restInactiveColor,
            focus,
          )!;
          final inactiveTransBase = Color.lerp(
            browseTransColor,
            restTransColor,
            focus,
          )!;
          final effectiveBlurAmount = blurAmount * focus;

          Color fadeByDistance(Color base, int index) {
            if (currentLineIndex < 0 || focus <= 0.001) return base;
            final distance = (index - currentLineIndex).abs();
            if (distance <= 1) return base;
            // 远处歌词自然淡出，省去包裹整屏列表的高开销 ShaderMask saveLayer；
            // 手动滚动浏览时平滑恢复清晰不透明度，避免远行歌词看不清。
            final restFactor = (1.0 - (distance - 1) * 0.22).clamp(0.12, 1.0);
            final factor = ui.lerpDouble(1.0, restFactor, focus)!;
            return base.withValues(alpha: base.a * factor);
          }

          return ListView.builder(
            controller: _scrollController,
            padding: EdgeInsets.symmetric(vertical: _verticalPadding),
            itemExtent: itemExtent,
            itemCount: lyrics.lines.length,
            itemBuilder: (context, index) {
              final line = lyrics.lines[index];
              final isCurrent = index == currentLineIndex;
              final isHighlighted = isCurrent && index == timedLineIndex;
              final lineColor = isCurrent
                  ? (isHighlighted ? accent : upcomingColor)
                  : fadeByDistance(inactiveColor, index);
              final transColor = fadeByDistance(
                isCurrent ? secondary : inactiveTransBase,
                index,
              );

              final baseFontSize = isCurrent
                  ? (widget.isFullScreen ? 20.0 : 16.0)
                  : (widget.isFullScreen ? 16.0 : 14.0);
              final fontSize = baseFontSize * scale;
              final weight = isCurrent ? FontWeight.bold : FontWeight.normal;

              // AnimatedDefaultTextStyle 的样式是整体替换而非合并：直接给一个裸
              // TextStyle 会把主题字体（以及中文回退）一起丢掉。
              final baseStyle = DefaultTextStyle.of(context).style;
              final blur = lyricBlurSigmaFor(
                distance: (index - currentLineIndex).abs(),
                amount: effectiveBlurAmount,
              );

              // 原文与译文合并进单个 RepaintBoundary + 单次 lyricBlurred，
              // 将每行离屏模糊层减半，并让非当前行免受逐字 KTV 刷新牵连。
              final lineContent = Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: RepaintBoundary(
                  child: lyricBlurred(
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      // 必须 stretch：Column 默认 center 会让子项按内容宽度收缩，
                      // TextAlign / WrapAlignment 在没有富余宽度时完全不起作用，
                      // 设置里切换靠左/居中/靠右在真机上就看不到任何变化。
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 整行套一层动画样式，而不是给 Text 单独套：当前行放大时，逐字
                        // 歌词也要跟着同一个插值变大。分开套的话，切到 KTV 的那一帧
                        // 字号会直接跳到终值，看起来就是"闪一下"。
                        AnimatedDefaultTextStyle(
                          duration: MotionDuration.normal,
                          curve: MotionCurve.easeOut,
                          style: baseStyle.copyWith(
                            color: lineColor,
                            fontFamily: lyricFamily,
                            fontSize: fontSize,
                            fontWeight: weight,
                            height: 1.15,
                          ),
                          child: isHighlighted && line.hasWordTiming
                              ? _PositionedKtvLyricLine(
                                  line: line,
                                  lineIndex: index,
                                  lyrics: lyrics,
                                  activeColor: accent,
                                  dimColor: primary,
                                  textAlign: textAlign,
                                )
                              : Text(
                                  line.text,
                                  // 回拖到开唱之前时，未开唱的行立即恢复非高亮色。
                                  style: index > timedLineIndex
                                      ? TextStyle(color: lineColor)
                                      : null,
                                  textAlign: lyricTextAlignOf(textAlign),
                                  maxLines:
                                      isCurrent && widget.isFullScreen ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                        if (showTranslation &&
                            line.translation != null &&
                            line.translation!.isNotEmpty)
                          AnimatedDefaultTextStyle(
                            duration: MotionDuration.normal,
                            curve: MotionCurve.easeOut,
                            style: baseStyle.copyWith(
                              color: transColor,
                              fontFamily: lyricFamily,
                              fontSize: (isCurrent ? 13.0 : 11.0) * scale,
                              height: 1.15,
                            ),
                            child: Text(
                              line.translation!,
                              textAlign: lyricTextAlignOf(textAlign),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                    blur,
                  ),
                ),
              );

              void seekToLine() {
                _resumeFollowTimer?.cancel();
                _setUserScrolling(false);
                ref.read(seekProvider)(line.time);
              }

              return GestureDetector(
                onTap: seekToLine,
                behavior: HitTestBehavior.opaque,
                child: Semantics(
                  button: true,
                  selected: isCurrent,
                  label: line.text,
                  value: _formatLyricTime(line.time),
                  onTap: seekToLine,
                  child: ExcludeSemantics(child: lineContent),
                ),
              );
            },
          );
        },
      ),
    );

    final currentText =
        currentLineIndex >= 0 && currentLineIndex < lyrics.lines.length
        ? lyrics.lines[currentLineIndex].text
        : '';
    final previousIndex = lyrics.isEmpty || currentLineIndex < 0
        ? -1
        : (currentLineIndex - 1).clamp(0, lyrics.lines.length - 1);
    final nextIndex = lyrics.isEmpty || currentLineIndex < 0
        ? -1
        : (currentLineIndex + 1).clamp(0, lyrics.lines.length - 1);

    final interlude = _resolveInterlude(lyrics, timedLineIndex);
    // 列表永远待在同一个 Stack 里，间奏点只是浮在上面的一层。
    //
    // 之前是「有间奏才包一层 Stack」：进到长间奏那一行时树结构从 ListView
    // 变成 Stack(ListView)，ListView 会被整个摘下来重建，滚动位置有一帧是
    // 0，看起来就是歌词闪一下再滚回去——而且刚好发生在换行的瞬间。
    final lyricStack = Stack(
      children: [
        Positioned.fill(child: lyricList),
        if (interlude != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _scrollController,
                builder: (context, _) {
                  if (!_scrollController.hasClients) {
                    return const SizedBox.shrink();
                  }
                  // 下一行的槽位（列表按固定行高排布，可以算术定位）。
                  final top =
                      _verticalPadding +
                      interlude.nextLineIndex * itemExtent -
                      _scrollController.offset;
                  return Stack(
                    children: [
                      Positioned(
                        top: top,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: InterludeDots(
                            start: interlude.start,
                            end: interlude.end,
                            position: () => ref.read(lyricPositionProvider),
                            playing:
                                ref.watch(isPlayingProvider).valueOrNull ??
                                false,
                            color: accent.withValues(alpha: 0.85),
                            dotSize: widget.isFullScreen ? 4.5 : 3.5,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
      ],
    );
    final body = LyricEntrance(
      style: entrance,
      // 换歌才重放：同一个播放位置的重建不该让整片歌词再进场一次。
      playKey: currentMusic?.id ?? '',
      // 换歌一定会先过「正在加载歌词」，那段时间本组件被摘出树，回来时是新
      // State，playKey 那条路径永远走不到。首屏有页面转场，不再叠一次动画；
      // 之后每次重新挂载都意味着换了歌，交给动画。
      playOnMount: playEntranceOnMount,
      // 使用零 saveLayer 的 ClipRect 裁剪边界，配合按行距渐隐，避免整屏
      // ShaderMask(BlendMode.dstIn) 在 KTV 逐字刷新时每帧离屏全屏合成。
      child: widget.isFullScreen ? ClipRect(child: lyricStack) : lyricStack,
    );

    return Semantics(
      label: S.of(context).lyrics,
      value: currentText,
      decreasedValue: previousIndex < 0
          ? null
          : lyrics.lines[previousIndex].text,
      increasedValue: nextIndex < 0 ? null : lyrics.lines[nextIndex].text,
      onDecrease: previousIndex < 0
          ? null
          : () => ref.read(seekProvider)(lyrics.lines[previousIndex].time),
      onIncrease: nextIndex < 0
          ? null
          : () => ref.read(seekProvider)(lyrics.lines[nextIndex].time),
      child: body,
    );
  }

  /// 判断当前行之后是否存在一段值得画呼吸点的间奏。
  ///
  /// 判定依据是「到下一行的间隔」而不是「这一行唱了多久」——普通 LRC 没有行
  /// 结束时间，间隔是唯一可靠信号。间隔超过 3.8s 才画，否则间奏点会和正常的
  /// 换行重叠，看起来像卡顿。
  ({int nextLineIndex, Duration start, Duration end})? _resolveInterlude(
    Lyrics lyrics,
    int timedLineIndex,
  ) {
    final nextLineIndex = timedLineIndex + 1;
    if (timedLineIndex < 0 || nextLineIndex >= lyrics.lines.length) return null;

    final current = lyrics.lines[timedLineIndex];
    final next = lyrics.lines[nextLineIndex];
    final gap = next.time - current.time;
    if (gap < const Duration(milliseconds: 3800)) return null;

    // 与提前切行共用行尾估算，让呼吸点和换行在同一时刻开始。
    final estimated = lyrics.estimatedLineEnd(timedLineIndex);
    if (estimated == null) return null;
    final lineEnd = estimated < current.time ? current.time : estimated;
    if (lineEnd >= next.time) return null;

    return (nextLineIndex: nextLineIndex, start: lineEnd, end: next.time);
  }

  Widget _buildStatusState({
    required Widget icon,
    required String title,
    required String message,
    required Color primary,
    required Color muted,
    required Color secondary,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final pad = _shortFullScreen ? 16.0 : 40.0;
    final badgeSize = _shortFullScreen ? 56.0 : 80.0;
    return Center(
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: EdgeInsets.all(pad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: badgeSize,
              height: badgeSize,
              decoration: BoxDecoration(
                color: AppColors.fill(context),
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.cardBorder(context)),
              ),
              child: Center(child: icon),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              style: TextStyle(fontSize: 12, color: muted),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.fill(context),
                  foregroundColor: secondary,
                  side: BorderSide(color: AppColors.cardBorder(context)),
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                ),
                child: Text(
                  actionLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: secondary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _retryLyric(MusicItem? music) async {
    if (music == null) return;
    await ref.read(currentLyricLoadProvider.notifier).retry();
  }
}

class _PositionedKtvLyricLine extends ConsumerStatefulWidget {
  final LyricLine line;
  final int lineIndex;
  final Lyrics lyrics;
  final Color activeColor;
  final Color dimColor;
  final int textAlign;

  const _PositionedKtvLyricLine({
    required this.line,
    required this.lineIndex,
    required this.lyrics,
    required this.activeColor,
    required this.dimColor,
    required this.textAlign,
  });

  @override
  ConsumerState<_PositionedKtvLyricLine> createState() =>
      _PositionedKtvLyricLineState();
}

class _PositionedKtvLyricLineState
    extends ConsumerState<_PositionedKtvLyricLine> {
  late Duration _anchorPosition;
  late DateTime _anchorTime;

  @override
  void initState() {
    super.initState();
    _anchorPosition = ref.read(lyricPositionProvider);
    _anchorTime = DateTime.now();
    // 仅在 seek / 跳转 / 暂停恢复等偏差 > 250ms 时才同步位置，不再每次进度流
    // 更新都整行重建（逐字动画本身由 _KtvLyricLine 本地 Ticker 推进）。
    ref.listenManual<Duration>(lyricPositionProvider, (prev, next) {
      final playing = ref.read(isPlayingProvider).valueOrNull ?? false;
      final estimated = playing
          ? _anchorPosition + DateTime.now().difference(_anchorTime)
          : _anchorPosition;
      if (!playing || (next - estimated).abs() > const Duration(milliseconds: 250)) {
        _anchorPosition = next;
        _anchorTime = DateTime.now();
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void didUpdateWidget(covariant _PositionedKtvLyricLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line != widget.line || oldWidget.lyrics != widget.lyrics) {
      _anchorPosition = ref.read(lyricPositionProvider);
      _anchorTime = DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(isPlayingProvider).valueOrNull ?? false;
    return RepaintBoundary(
      child: _KtvLyricLine(
        line: widget.line,
        lineIndex: widget.lineIndex,
        lyrics: widget.lyrics,
        position: _anchorPosition,
        activeColor: widget.activeColor,
        dimColor: widget.dimColor,
        playing: playing,
        textAlign: widget.textAlign,
      ),
    );
  }
}

/// KTV 流式：已唱完的字全亮，当前字按进度裁剪填充，未唱暗色。
///
/// 平滑策略：
/// - 已唱/未唱字的 Widget 实例按活跃下标缓存复用，同一实例让框架跳过
///   无谓的重建与重排；
/// - 当前字的填充用 [TweenAnimationBuilder] 在两次位置更新之间插值，
///   把 ~10Hz 的步进渲染成逐帧连续扫过。
class _KtvLyricLine extends StatefulWidget {
  final LyricLine line;
  final int lineIndex;
  final Lyrics lyrics;
  final Duration position;
  final Color activeColor;
  final Color dimColor;

  /// 正在播放时才逐帧推进动画；暂停时停表，避免歌词自己往前跑。
  final bool playing;

  /// 水平对齐：0 靠左 / 1 居中 / 2 靠右。
  final int textAlign;

  const _KtvLyricLine({
    required this.line,
    required this.lineIndex,
    required this.lyrics,
    required this.position,
    required this.activeColor,
    required this.dimColor,
    required this.playing,
    required this.textAlign,
  });

  @override
  State<_KtvLyricLine> createState() => _KtvLyricLineState();
}

class _KtvLyricLineState extends State<_KtvLyricLine>
    with SingleTickerProviderStateMixin {
  /// 本地推进的播放位置。
  ///
  /// 播放器每 100ms 才推一次位置，用这个值直接算动画会看到明显的台阶。这里
  /// 用 ticker 按帧推进，只在外部位置与本地推算偏差过大（拖动、跳转、暂停后
  /// 恢复）时才对齐一次。
  Duration _local = Duration.zero;
  Duration _lastElapsed = Duration.zero;
  Ticker? _ticker;
  bool _ticking = false;

  // 每行预计算的词时间表：相对行首的起止毫秒与强调标志。词表在一行内不变，
  // 算一次就够——以前 shouldEmphasize 的正则和词尾估算每帧每个词都重跑。
  List<int> _wordStartRel = const [];
  List<int> _wordEndRel = const [];
  List<bool> _wordEmphasis = const [];

  // 安定态词缓存：词的动画完全落定（浮动收尾或尚未起振）后外观就固定了，
  // 复用同一个 Widget 实例。框架 updateChild 遇到 child.widget == newWidget
  // 会跳过整棵子树的重建——贝塞尔、正则、TextStyle 构造、Text 重排全省掉。
  final Map<int, _SettledWord> _settledCache = {};
  double? _cachedFontSize;
  FontWeight? _cachedFontWeight;
  String? _cachedFontFamily;

  @override
  void initState() {
    super.initState();
    _local = widget.position;
    _recomputeWordTables();
  }

  @override
  void didUpdateWidget(covariant _KtvLyricLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line != widget.line ||
        oldWidget.lyrics != widget.lyrics ||
        oldWidget.activeColor != widget.activeColor ||
        oldWidget.dimColor != widget.dimColor) {
      _local = widget.position;
      _lastElapsed = Duration.zero;
      _recomputeWordTables();
      _settledCache.clear();
    } else {
      final drift = (widget.position - _local).abs();
      // 100ms 的正常步进不该被拉回，否则本地推进毫无意义；超过 250ms
      // 只可能是 seek / 切歌 / 暂停恢复，必须对齐。
      if (drift > const Duration(milliseconds: 250)) {
        _local = widget.position;
        // 位置跳变：安定态判定与缓存外观全部作废。
        _settledCache.clear();
      }
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  static const Duration _ktvFrameInterval = Duration(milliseconds: 32);
  Duration _pendingDelta = Duration.zero;

  void _onTick(Duration elapsed) {
    final delta = elapsed - _lastElapsed;
    _lastElapsed = elapsed;
    if (!mounted) return;
    _pendingDelta += delta;
    // 限频到 ~30fps：逐字高亮人眼依旧丝滑，120Hz 高刷屏上省去 75% 重建与重绘。
    if (_pendingDelta < _ktvFrameInterval) return;
    final step = _pendingDelta;
    _pendingDelta = Duration.zero;
    setState(() => _local += step);
  }

  void _ensureTicking(bool shouldTick) {
    if (shouldTick) {
      if (_ticking) return;
      _ticking = true;
      _lastElapsed = Duration.zero;
      _pendingDelta = Duration.zero;
      _ticker ??= createTicker(_onTick);
      _ticker!.start();
    } else if (_ticking) {
      _ticking = false;
      _pendingDelta = Duration.zero;
      _ticker?.stop();
    }
  }

  /// 词的结束时间：有 duration 就用它，没有就按下一个词的起点估算。
  int _wordEndMs(int index, List<LyricWord> words, int lineStartMs) {
    final word = words[index];
    final start = word.time.inMilliseconds;
    final explicit = word.duration?.inMilliseconds ?? 0;
    if (explicit > 0) return start + explicit;
    if (index + 1 < words.length) return words[index + 1].time.inMilliseconds;
    return start + 400;
  }

  /// 词表变化时重算三张表：相对行首的起止毫秒、是否强调。
  /// 强调判定里的正则只在这里跑一次，不再每帧每词重跑。
  void _recomputeWordTables() {
    final words = widget.line.words;
    if (words == null || words.isEmpty) {
      _wordStartRel = const [];
      _wordEndRel = const [];
      _wordEmphasis = const [];
      return;
    }
    final lineStartMs = widget.line.time.inMilliseconds;
    _wordStartRel = [
      for (final word in words) word.time.inMilliseconds - lineStartMs,
    ];
    _wordEndRel = [
      for (var i = 0; i < words.length; i++)
        _wordEndMs(i, words, lineStartMs) - lineStartMs,
    ];
    _wordEmphasis = [
      for (var i = 0; i < words.length; i++)
        shouldEmphasize(
          durationMs: _wordEndRel[i] - _wordStartRel[i],
          text: words[i].text,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.line.words!;
    final lineStartMs = widget.line.time.inMilliseconds;
    final positionMs = _local.inMilliseconds;
    final lineEndMs = _wordEndMs(words.length - 1, words, lineStartMs);
    final playing = widget.playing;

    // 只有这一行真的在唱的时候才逐帧推进：整页歌词里同时只有一行会是
    // active 行，成本可控；行外空转等于让引擎永远不休眠。
    _ensureTicking(
      playing &&
          positionMs >= lineStartMs - 250 &&
          positionMs <= lineEndMs + 250,
    );

    final active = widget.lyrics.getCurrentWordIndex(_local, widget.lineIndex);
    final relativeMs = (positionMs - lineStartMs).toDouble();

    // 字号和字重来自外层 AnimatedDefaultTextStyle：当前行变大的那 280ms 里，
    // 逐字歌词必须跟着同一条曲线一起插值，自己取终值就会在切换的那一帧跳一下。
    final inherited = DefaultTextStyle.of(context).style;
    final fontSize = inherited.fontSize ?? 16.0;
    final fontWeight = inherited.fontWeight ?? FontWeight.bold;
    final fontFamily = inherited.fontFamily;

    // 字体度量变了（切行时的缩放动画）：缓存里的外观全部过期，整批作废、
    // 当帧重建；动画结束缓存重新回暖，之后的帧又只剩 O(1) 的安定态判定。
    if (fontSize != _cachedFontSize ||
        fontWeight != _cachedFontWeight ||
        fontFamily != _cachedFontFamily) {
      _cachedFontSize = fontSize;
      _cachedFontWeight = fontWeight;
      _cachedFontFamily = fontFamily;
      _settledCache.clear();
    }

    final children = <Widget>[
      for (var i = 0; i < words.length; i++)
        _wordWidget(
          index: i,
          words: words,
          active: active,
          relativeMs: relativeMs,
          fontSize: fontSize,
          fontWeight: fontWeight,
          fontFamily: fontFamily,
        ),
    ];

    return Wrap(
      alignment: lyricWrapAlignmentOf(widget.textAlign),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }

  /// 组装单个词：动画已安定的走缓存快路径，没安定的才逐帧解算。
  ///
  /// 安定态判定是纯区间算术（几次比较），不碰贝塞尔和正则：
  /// - **尚未起振**（未来词）：上浮为 0、强调缓动为 0、正弦前振还没开始；
  /// - **完全唱完**（过去词）：上浮到顶、强调缓动归 0、正弦浮动收尾。
  /// 两者任一成立时这个字的外观就固定了，可以复用缓存实例，让框架跳过重建。
  /// 判定边界与 [solveWordMotion] 的落定值严格衔接，切换帧不会有可见跳变。
  Widget _wordWidget({
    required int index,
    required List<LyricWord> words,
    required int active,
    required double relativeMs,
    required double fontSize,
    required FontWeight fontWeight,
    required String? fontFamily,
  }) {
    final settle = wordSettleState(
      positionMs: relativeMs,
      wordStartMs: _wordStartRel[index].toDouble(),
      wordEndMs: _wordEndRel[index].toDouble(),
      isEmphasized: _wordEmphasis[index],
    );

    if (index != active && settle != WordSettle.live) {
      return _settledWord(
        index: index,
        text: words[index].text,
        fill: index < active ? 1.0 : 0.0,
        raised: settle == WordSettle.done,
        fontSize: fontSize,
        fontWeight: fontWeight,
        fontFamily: fontFamily,
      );
    }

    return _animatedWord(
      index: index,
      words: words,
      active: active,
      relativeMs: relativeMs,
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontFamily: fontFamily,
    );
  }

  /// 安定态词的缓存构建：参数不变时返回**同一个实例**，
  /// updateChild 据此跳过整棵子树。fill/raised 变化才产生新实例。
  Widget _settledWord({
    required int index,
    required String text,
    required double fill,
    required bool raised,
    required double fontSize,
    required FontWeight fontWeight,
    required String? fontFamily,
  }) {
    final entry = _settledCache[index];
    if (entry != null &&
        entry.fill == fill &&
        entry.raised == raised &&
        identical(entry.text, text)) {
      return entry.widget;
    }
    final style = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: 1.15,
    );
    final child = _PartialKtvWord(
      text: text,
      fill: fill,
      activeColor: widget.activeColor,
      dimColor: widget.dimColor,
      glowAlpha: 0,
      style: style,
    );
    // 唱完的词停在上浮终点（solveWordMotion 的 offsetEm 落定值 -0.05em）。
    final built = raised
        ? Transform.translate(
            offset: Offset(0, -0.05 * fontSize),
            child: child,
          )
        : child;
    _settledCache[index] = _SettledWord(built, text, fill, raised);
    return built;
  }

  /// 单个词的位移 / 缩放 / 辉光 / 填充比例（未安定的词走这里，逐帧解算）。
  Widget _animatedWord({
    required int index,
    required List<LyricWord> words,
    required int active,
    required double relativeMs,
    required double fontSize,
    required FontWeight fontWeight,
    required String? fontFamily,
  }) {
    final word = words[index];
    final motion = solveWordMotion(
      positionMs: relativeMs,
      wordStartMs: _wordStartRel[index].toDouble(),
      wordEndMs: _wordEndRel[index].toDouble(),
      isEmphasized: _wordEmphasis[index],
    );
    final fill = index < active
        ? 1.0
        : (index == active
              ? widget.lyrics
                    .getWordFillProgress(_local, widget.lineIndex, index)
                    .clamp(0.0, 1.0)
              : 0.0);

    final child = _PartialKtvWord(
      text: word.text,
      fill: fill,
      activeColor: widget.activeColor,
      dimColor: widget.dimColor,
      glowAlpha: motion.glowAlpha,
      style: TextStyle(
        fontFamily: fontFamily,
        fontSize: fontSize,
        fontWeight: fontWeight,
        height: 1.15,
      ),
    );

    if (motion == WordMotion.idle) return child;
    return Transform.translate(
      offset: Offset(0, motion.offsetEm * fontSize),
      child: motion.scale == 1
          ? child
          : Transform.scale(scale: motion.scale, child: child),
    );
  }
}

/// 安定态词的缓存记录：Widget 实例 + 构建它时的参数。
/// 参数（[fill] / [raised] / [text]）都没变时直接复用 [widget]，
/// 让框架的 updateChild 跳过重建。
class _SettledWord {
  const _SettledWord(this.widget, this.text, this.fill, this.raised);

  final Widget widget;
  final String text;
  final double fill;
  final bool raised;
}

/// 部分填充的当前字：底层暗色、上层主题色按比例横向裁剪。
class _PartialKtvWord extends StatelessWidget {
  final String text;
  final double fill;
  final Color activeColor;
  final Color dimColor;

  /// 长词强调的辉光强度 0~1。
  final double glowAlpha;
  final TextStyle style;

  const _PartialKtvWord({
    required this.text,
    required this.fill,
    required this.activeColor,
    required this.dimColor,
    required this.style,
    this.glowAlpha = 0,
  });

  TextStyle _glow(TextStyle base, Color color) {
    if (glowAlpha <= 0.01) return base;
    return base.copyWith(
      shadows: [
        Shadow(
          color: color.withValues(alpha: color.a * glowAlpha * 0.55),
          blurRadius: 12,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (fill <= 0) {
      return Text(text, style: style.copyWith(color: dimColor));
    }
    if (fill >= 1) {
      return Text(
        text,
        style: _glow(style, activeColor).copyWith(color: activeColor),
      );
    }
    return Stack(
      children: [
        Text(text, style: style.copyWith(color: dimColor)),
        ClipRect(
          clipper: _FractionClipper(fill),
          child: Text(
            text,
            style: _glow(style, activeColor).copyWith(color: activeColor),
          ),
        ),
      ],
    );
  }
}

class _FractionClipper extends CustomClipper<Rect> {
  final double fraction;
  _FractionClipper(this.fraction);

  @override
  Rect getClip(Size size) {
    final w = size.width * fraction.clamp(0.0, 1.0);
    return Rect.fromLTWH(0, 0, w, size.height);
  }

  @override
  bool shouldReclip(covariant _FractionClipper oldClipper) =>
      oldClipper.fraction != fraction;
}
