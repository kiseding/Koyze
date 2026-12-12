import 'dart:async';
import 'package:koyze/l10n/app_strings.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/animations/micro_animations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/landscape_split_pane.dart';
import '../../../core/widgets/origo_chrome.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../data/play_history_store.dart';
import 'listening_report_poster.dart';
import 'play_history_provider.dart';

class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  StatsRange _range = StatsRange.week;
  int _tab = 0;
  StreamSubscription<int>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = ref.read(playHistoryStoreProvider).stream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.read(playHistoryStoreProvider);
    final media = MediaQuery.of(context);
    final topInset = media.padding.top > media.viewPadding.top
        ? media.padding.top
        : media.viewPadding.top;
    // 底部不裁：正文一直画到屏幕下缘，最后一格下方由滚动视图自己补这段
    // inset。用 SafeArea 截断会在 home indicator 位置留下一条空白带，滑到底
    // 就很明显；空态是 Center，从整个屏幕算中心正好居中，不用补偿。
    final bottomInset = media.padding.bottom;
    final summary = store.summary(_range);
    final heatmap = store.dailyPlayCounts(_range);
    final topSongs = store.topSongs(_range);
    final topArtists = store.topArtists(_range);
    final topAlbums = store.topAlbums(_range);
    final hourlySeconds = store.hourlySeconds(_range);
    final favoriteHour = store.favoriteHour(_range);

    return Scaffold(
      backgroundColor: AppColors.scaffold(context),
      appBar: KoyzePageAppBar(
        title: S.of(context).listeningStats,
        showGlassBackground: false,
        actions: [
          if (store.entries.isNotEmpty)
            FxIconButton(
              tooltip: S.of(context).statsPosterGenerate,
              icon: Icon(
                Icons.image_outlined,
                color: AppColors.secondaryText(context),
              ),
              onPressed: () => showListeningReportSheet(
                context,
                buildListeningReportData(store, _range),
              ),
            ),
        ],
      ),
      extendBodyBehindAppBar: true,
      body: Stack(
        children: [
          SafeArea(
            top: false,
            bottom: false,
            child: store.entries.isEmpty
                ? _buildEmpty(context)
                : ShellContentFrame(
                    maxWidth: 1180,
                    child: LandscapeSplitPane(
                      breakpoint: 640,
                      leadingFraction: 0.50,
                      minLeadingWidth: 300,
                      maxLeadingWidth: 760,
                      gap: 18,
                      scrollableLeading: false,
                      leading: ListView(
                        padding: EdgeInsets.fromLTRB(
                          AppSpace.pageHorizontal,
                          koyzeAppBarExtent(context) + 12,
                          0,
                          24 + bottomInset,
                        ),
                        children: [
                          _buildRangeSelector(),
                          const SizedBox(height: 12),
                          _buildSummaryCards(summary),
                          const SizedBox(height: 12),
                          _buildHeatmap(heatmap),
                          const SizedBox(height: 12),
                          _buildHourChart(hourlySeconds, favoriteHour),
                        ],
                      ),
                      trailing: ListView(
                        padding: EdgeInsets.fromLTRB(
                          0,
                          koyzeAppBarExtent(context) + 12,
                          AppSpace.pageHorizontal,
                          24 + bottomInset,
                        ),
                        children: [
                          _buildTopSection(
                            context,
                            topSongs,
                            topArtists,
                            topAlbums,
                          ),
                        ],
                      ),
                      compact: ListView(
                        padding: koyzeAppBarContentPadding(
                          context,
                          extra: 16,
                          bottom: 24 + bottomInset,
                        ),
                        children: [
                          _buildRangeSelector(),
                          const SizedBox(height: 12),
                          _buildSummaryCards(summary),
                          const SizedBox(height: 12),
                          _buildHeatmap(heatmap),
                          const SizedBox(height: 12),
                          _buildHourChart(hourlySeconds, favoriteHour),
                          const SizedBox(height: 12),
                          _buildTopSection(
                            context,
                            topSongs,
                            topArtists,
                            topAlbums,
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset + koyzeToolbarHeight,
            child: IgnorePointer(
              child: GradientAppBarBackground(
                background: koyzeAppBarBackground(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return EmptyWidget(
      icon: Icons.bar_chart,
      message: S.of(context).listeningStatsEmpty,
      subtitle: S.of(context).listeningStatsEmptyHint,
    );
  }

  Widget _buildRangeSelector() {
    return Row(
      children: [
        for (final range in StatsRange.values) ...[
          if (range != StatsRange.values.first) const SizedBox(width: 8),
          Expanded(
            child: KoyzeChoicePill(
              label: range.label,
              selected: _range == range,
              onPressed: () {
                if (_range == range) return;
                HapticFeedback.selectionClick();
                setState(() => _range = range);
              },
              dense: true,
              centerLabel: true,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryCards(
    ({int totalPlays, double totalSec, int activeDays, int uniqueSongs})
    summary,
  ) {
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    return Column(
      children: [
        GlassSurface(
          style: AppGlassStyle.regular,
          solidBehind: true,
          borderRadius: BorderRadius.circular(AppSpace.cardRadius),
          border: Border.fromBorderSide(
            AppGlass.hairline(context, emphasized: false),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  Icons.headphones_rounded,
                  color: accentText,
                  size: 21,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      S.of(context).listenTime,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.secondaryText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _fmtDuration(summary.totalSec),
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        height: 1.1,
                        color: AppColors.onScaffold(context),
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _summaryCard(
              S.of(context).playCount,
              '${summary.totalPlays}',
              summary.totalPlays,
            ),
            const SizedBox(width: 10),
            _summaryCard(
              S.of(context).activeDays,
              '${summary.activeDays}',
              summary.activeDays,
            ),
            const SizedBox(width: 10),
            _summaryCard(
              S.of(context).trackCount,
              '${summary.uniqueSongs}',
              summary.uniqueSongs,
            ),
          ],
        ),
      ],
    );
  }

  Widget _summaryCard(String label, String value, [int? countValue]) {
    final valueStyle = TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w800,
      color: AppColors.onScaffold(context),
      height: 1.15,
      fontFeatures: AppText.tabular,
    );
    return Expanded(
      child: GlassSurface(
        style: AppGlassStyle.regular,
        solidBehind: true,
        borderRadius: BorderRadius.circular(16),
        border: Border.fromBorderSide(
          AppGlass.hairline(context, emphasized: false),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        child: Column(
          children: [
            countValue != null
                ? AnimatedCount(value: countValue, style: valueStyle)
                : Text(
                    value,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: valueStyle,
                  ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.secondaryText(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heatmapCell(int count, int maxCount) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: Container(
        decoration: BoxDecoration(
          color: count == 0
              ? AppColors.fill(context)
              : AppColors.accentOf(context).withValues(
                  alpha: 0.35 + 0.65 * (count / maxCount),
                ),
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(3),
          ),
        ),
        height: count == 0 ? 4 : 8 + 44 * (count / maxCount),
      ),
    );
  }

  Widget _buildHeatmap(List<(DateTime, int)> days) {
    if (days.isEmpty) return const SizedBox.shrink();
    final maxCount = days
        .map((d) => d.$2)
        .reduce((a, b) => a > b ? a : b)
        .clamp(1, 1 << 30);
    return GlassSurface(
      style: AppGlassStyle.regular,
      solidBehind: true,
      borderRadius: BorderRadius.circular(18),
      border: Border.fromBorderSide(
        AppGlass.hairline(context, emphasized: false),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  S.of(context).dailyPlays,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onScaffold(context),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  S.of(context).dailyPeak(days.length, maxCount),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.mutedText(context),
                    fontFeatures: AppText.tabular,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 50,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 全范围（all）的热力图最长 740 天；一排 Expanded 每格
                // 被压到 3px 以下必然 RenderFlex 溢出。格子太挤时改成
                // 横向滚动：每格固定 7px，内容不变。
                final perDay = days.isEmpty
                    ? double.infinity
                    : constraints.maxWidth / days.length;
                final cells = [
                  for (final (_, count) in days)
                    Expanded(child: _heatmapCell(count, maxCount)),
                ];
                if (perDay >= 7) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: cells,
                  );
                }
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: days.length * 7.0,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: cells,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _fmtAxisDate(days.first.$1, longRange: days.length > 180),
                style: TextStyle(
                  fontSize: 10.5,
                  color: AppColors.mutedText(context),
                  fontFeatures: AppText.tabular,
                ),
              ),
              Text(
                _fmtAxisDate(days.last.$1, longRange: days.length > 180),
                style: TextStyle(
                  fontSize: 10.5,
                  color: AppColors.mutedText(context),
                  fontFeatures: AppText.tabular,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHourChart(List<double> hours, int? favorite) {
    if (hours.every((value) => value <= 0)) return const SizedBox.shrink();
    final peak = hours.fold<double>(0, (a, b) => a > b ? a : b);
    final axisStyle = TextStyle(
      fontSize: 10.5,
      color: AppColors.mutedText(context),
      fontFeatures: AppText.tabular,
    );
    return GlassSurface(
      style: AppGlassStyle.regular,
      solidBehind: true,
      borderRadius: BorderRadius.circular(18),
      border: Border.fromBorderSide(
        AppGlass.hairline(context, emphasized: false),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  S.of(context).statsPosterHourChart,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onScaffold(context),
                  ),
                ),
              ),
              if (favorite != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    S.of(context).statsPosterFavoriteHour(favorite),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.mutedText(context),
                      fontFeatures: AppText.tabular,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < hours.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1),
                      child: Container(
                        height: hours[i] <= 0 ? 3 : 8 + 36 * (hours[i] / peak),
                        decoration: BoxDecoration(
                          color: hours[i] <= 0
                              ? AppColors.fill(context)
                              : AppColors.accentOf(context).withValues(
                                  alpha: i == favorite
                                      ? 1.0
                                      : 0.40 + 0.50 * (hours[i] / peak),
                                ),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(2.5),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('00', style: axisStyle),
              Text('06', style: axisStyle),
              Text('12', style: axisStyle),
              Text('18', style: axisStyle),
              Text('24', style: axisStyle),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopSection(
    BuildContext context,
    List<RankedItem> songs,
    List<RankedItem> artists,
    List<RankedItem> albums,
  ) {
    final items = switch (_tab) {
      0 => songs,
      1 => artists,
      _ => albums,
    };
    final topTitle = switch (_tab) {
      0 => S.of(context).statsPosterTopSongs,
      1 => S.of(context).statsPosterTopArtist,
      _ => S.of(context).albums,
    };
    final maxPlays = items.isEmpty
        ? 1
        : items.first.playCount.clamp(1, 1 << 30);
    final isDark = AppColors.isDark(context);
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);

    return GlassSurface(
      style: AppGlassStyle.regular,
      solidBehind: true,
      borderRadius: BorderRadius.circular(18),
      border: Border.fromBorderSide(
        AppGlass.hairline(context, emphasized: false),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final tabs = [
                  (0, S.of(context).songs),
                  (1, S.of(context).artists),
                  (2, S.of(context).albums),
                ];
                final titleWidget = Text(
                  topTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onScaffold(context),
                  ),
                );
                if (constraints.maxWidth < 380) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      titleWidget,
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (final (index, label) in tabs) ...[
                            if (index != 0) const SizedBox(width: 8),
                            Expanded(
                              child: KoyzeChoicePill(
                                label: label,
                                selected: _tab == index,
                                onPressed: () {
                                  if (_tab == index) return;
                                  HapticFeedback.selectionClick();
                                  setState(() => _tab = index);
                                },
                                dense: true,
                                centerLabel: true,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 7,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: titleWidget),
                    const SizedBox(width: 10),
                    for (final (index, label) in tabs) ...[
                      if (index != 0) const SizedBox(width: 6),
                      KoyzeChoicePill(
                        label: label,
                        selected: _tab == index,
                        onPressed: () {
                          if (_tab == index) return;
                          HapticFeedback.selectionClick();
                          setState(() => _tab = index);
                        },
                        dense: true,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Text(
                S.of(context).noData,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.mutedText(context),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                children: [
                  for (final (index, item) in items.indexed) ...[
                    if (index > 0)
                      Divider(
                        height: 1,
                        thickness: 0.6,
                        indent: 48,
                        endIndent: 14,
                        color: AppColors.hairline(context),
                      ),
                    Stack(
                      children: [
                        Positioned.fill(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: (item.playCount / maxPlays)
                                  .clamp(0.06, 1.0),
                              heightFactor: 1.0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: accent.withValues(
                                    alpha: index < 3
                                        ? (isDark ? 0.09 : 0.07)
                                        : (isDark ? 0.045 : 0.035),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                          ),
                          dense: true,
                          leading: SizedBox(
                            width: 26,
                            child: Text(
                              '${index + 1}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: index < 3
                                    ? accentText
                                    : AppColors.mutedText(context),
                                fontFeatures: AppText.tabular,
                              ),
                            ),
                          ),
                          title: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.onScaffold(context),
                            ),
                          ),
                          subtitle: Text(
                            _tab == 0
                                ? item.subtitle
                                : S
                                      .of(context)
                                      .statSubtitle(
                                        item.subtitle,
                                        item.playCount,
                                      ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.mutedText(context),
                              fontFeatures: AppText.tabular,
                            ),
                          ),
                          trailing: _tab == 0
                              ? Text(
                                  S.of(context).statPlayCount(item.playCount),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.secondaryText(context),
                                    fontFeatures: AppText.tabular,
                                  ),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _fmtAxisDate(DateTime date, {required bool longRange}) {
    final mm = date.month.toString().padLeft(2, '0');
    if (longRange) return '${date.year}-$mm';
    final dd = date.day.toString().padLeft(2, '0');
    return '$mm-$dd';
  }

  String _fmtDuration(double seconds) {
    final totalMinutes = (seconds / 60).round();
    if (totalMinutes < 60) return '${totalMinutes}m';
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (minutes == 0) return '${hours}h';
    return '${hours}h ${minutes}m';
  }
}
