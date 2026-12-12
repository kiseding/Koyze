import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:koyze/l10n/app_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/animations/micro_animations.dart';
import '../../../core/audio/playback_cache_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_widget.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/landscape_split_pane.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../player/presentation/player_provider.dart';
import '../domain/download_task.dart';
import 'download_provider.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/koyze_menu.dart';
import '../../../core/widgets/koyze_song_tile.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/route_entrance_gate.dart';
import 'package:koyze/core/widgets/koyze_modal.dart';

class DownloadScreen extends ConsumerStatefulWidget {
  const DownloadScreen({super.key});

  @override
  ConsumerState<DownloadScreen> createState() => _DownloadScreenState();
}

class _DownloadScreenState extends ConsumerState<DownloadScreen> {
  int _tabIndex = 0; // 0: 进行中, 1: 已完成, 2: 全部

  List<DownloadTask> _filterTasks(List<DownloadTask> tasks) {
    switch (_tabIndex) {
      case 0:
        return tasks
            .where((t) => t.status != DownloadStatus.completed)
            .toList();
      case 1:
        return tasks
            .where((t) => t.status == DownloadStatus.completed)
            .toList();
      default:
        return tasks;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(downloadTasksProvider);
    final filtered = _filterTasks(tasks);

    final completedCount = tasks
        .where((t) => t.status == DownloadStatus.completed)
        .length;
    final totalCount = tasks.length;
    final activeTasks = tasks.where(
      (t) => t.status == DownloadStatus.downloading,
    );
    final totalSpeed = activeTasks.fold<int>(0, (sum, t) => sum + t.speed);
    final totalDownloaded = tasks
        .where((t) => t.status == DownloadStatus.completed)
        .fold<int>(0, (sum, t) => sum + t.fileSize);
    final overallProgress = totalCount > 0 ? completedCount / totalCount : 0.0;

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: KoyzePageAppBar(
          title: S.of(context).downloadsTitle,
          actions: [
            KoyzePopupMenuButton<String>(
              tooltip: S.of(context).more,
              icon: Icon(
                Icons.more_vert_rounded,
                color: AppColors.secondaryText(context),
              ),
              color: AppColors.card(context),
              onSelected: (value) {
                if (value == 'pause_all') _pauseAll(ref);
                if (value == 'clear_completed') _clearCompleted(context, ref);
                if (value == 'clear_failed') _clearFailed(context, ref);
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'pause_all',
                  child: Text(
                    S.of(context).pauseAll,
                    style: TextStyle(color: AppColors.onScaffold(context)),
                  ),
                ),
                PopupMenuItem(
                  value: 'clear_completed',
                  child: Text(
                    S.of(context).deleteFinishedDownloads,
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
                PopupMenuItem(
                  value: 'clear_failed',
                  child: Text(
                    S.of(context).clearFailedTasks,
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
              ],
            ),
          ],
        ),
        extendBodyBehindAppBar: true,
        body: tasks.isEmpty
            ? KoyzeAppBarBody(
                child: EmptyWidget(
                  icon: Icons.download_done_rounded,
                  message: S.of(context).noDownloadTasks,
                ),
              )
            : RouteEntranceGate(
                builder: (context, settled) {
                  final topInset = koyzeAppBarExtent(context);
                  final bottomInset = MediaQuery.paddingOf(context).bottom;
                  final compactView = CustomScrollView(
                    scrollCacheExtent: settled
                        ? null
                        : const ScrollCacheExtent.pixels(0),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          children: [
                            SizedBox(height: topInset + 8),
                            _buildProgressCard(
                              completedCount,
                              totalCount,
                              overallProgress,
                              totalSpeed,
                              totalDownloaded,
                            ),
                            const SizedBox(height: 12),
                            _buildTabs(completedCount, totalCount),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                      if (filtered.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: EmptyWidget(
                            icon: Icons.inbox_outlined,
                            message: S.of(context).noTasks,
                          ),
                        )
                      else
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            AppSpace.pageHorizontal,
                            4,
                            AppSpace.pageHorizontal,
                            24 + bottomInset,
                          ),
                          sliver: _buildTaskSliver(context, filtered),
                        ),
                    ],
                  );
                  return ShellContentFrame(
                    maxWidth: 1180,
                    child: LandscapeSplitPane(
                      breakpoint: 600,
                      leadingFraction: 0.36,
                      minLeadingWidth: 256,
                      maxLeadingWidth: 332,
                      gap: 18,
                      leadingPadding: EdgeInsets.fromLTRB(
                        AppSpace.pageHorizontal,
                        topInset + 8,
                        0,
                        20 + bottomInset,
                      ),
                      leading: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildProgressCard(
                            completedCount,
                            totalCount,
                            overallProgress,
                            totalSpeed,
                            totalDownloaded,
                            horizontalPadding: 0,
                          ),
                          const SizedBox(height: 12),
                          _buildTabs(
                            completedCount,
                            totalCount,
                            horizontalPadding: 0,
                            showBottomBorder: false,
                          ),
                        ],
                      ),
                      trailing: CustomScrollView(
                        scrollCacheExtent: settled
                            ? null
                            : const ScrollCacheExtent.pixels(0),
                        slivers: [
                          SliverToBoxAdapter(
                            child: SizedBox(height: topInset + 8),
                          ),
                          if (filtered.isEmpty)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: EmptyWidget(
                                icon: Icons.inbox_outlined,
                                message: S.of(context).noTasks,
                              ),
                            )
                          else
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                0,
                                0,
                                AppSpace.pageHorizontal,
                                24 + bottomInset,
                              ),
                              sliver: _buildTaskSliver(context, filtered),
                            ),
                        ],
                      ),
                      compact: compactView,
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildTaskSliver(BuildContext context, List<DownloadTask> tasks) {
    Widget buildItem(BuildContext context, int index) =>
        _buildTaskItem(context, ref, tasks[index]);

    return SliverLayoutBuilder(
      builder: (context, constraints) {
        if (constraints.crossAxisExtent < 560) {
          return SliverList.builder(
            itemCount: tasks.length,
            itemBuilder: buildItem,
          );
        }
        return SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisExtent: 96,
            crossAxisSpacing: 10,
            mainAxisSpacing: 8,
          ),
          itemCount: tasks.length,
          itemBuilder: buildItem,
        );
      },
    );
  }

  Widget _buildProgressCard(
    int completed,
    int total,
    double progress,
    int speed,
    int downloaded, {
    double horizontalPadding = AppSpace.pageHorizontal,
  }) {
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    final isDark = AppColors.isDark(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: GlassSurface(
        style: AppGlassStyle.regular,
        solidBehind: true,
        borderRadius: BorderRadius.circular(AppSpace.cardRadius),
        border: Border.fromBorderSide(
          AppGlass.hairline(context, emphasized: false),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 标题行
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onScaffold(context),
                        fontFeatures: AppText.tabular,
                      ),
                      children: [
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: AnimatedCount(
                            value: completed,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.onScaffold(context),
                              fontFeatures: AppText.tabular,
                            ),
                          ),
                        ),
                        const TextSpan(text: ' / '),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: AnimatedCount(
                            value: total,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.onScaffold(context),
                              fontFeatures: AppText.tabular,
                            ),
                          ),
                        ),
                        TextSpan(text: ' ${S.of(context).done}'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.16 : 0.11),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedCount(
                        value: (progress * 100).round(),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: accentText,
                          fontFeatures: AppText.tabular,
                        ),
                      ),
                      Text(
                        '%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: accentText,
                          fontFeatures: AppText.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // 速度/大小/完成数：三列等宽对齐
            Row(
              children: [
                Expanded(
                  child: _buildStatItem(
                    Text(
                      _formatSpeed(speed),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onScaffold(context),
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                    S.of(context).downloadSpeed,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildStatItem(
                    Text(
                      _formatSize(downloaded),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onScaffold(context),
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                    S.of(context).downloaded,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildStatItem(
                    AnimatedCount(
                      value: completed,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onScaffold(context),
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                    S.of(context).done,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // 进度条
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: AppColors.fill2(context),
                valueColor: AlwaysStoppedAnimation<Color>(accent),
                minHeight: 6,
              ),
            ),
            const SizedBox(height: 14),
            // 操作按钮
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 42,
                    child: TextButton.icon(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _pauseAll(ref);
                      },
                      style: TextButton.styleFrom(
                        backgroundColor: AppColors.fill(context),
                        foregroundColor: AppColors.onScaffold(context),
                        side: BorderSide(color: AppColors.hairline(context)),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: Icon(
                        Icons.pause_rounded,
                        size: 16,
                        color: AppColors.secondaryText(context),
                      ),
                      label: Text(
                        S.of(context).pauseAll,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.onScaffold(context),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 42,
                    child: TextButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _clearCompleted(context, ref);
                      },
                      style: TextButton.styleFrom(
                        backgroundColor: AppColors.error.withValues(
                          alpha: isDark ? 0.14 : 0.08,
                        ),
                        foregroundColor: AppColors.error,
                        side: BorderSide(
                          color: AppColors.error.withValues(alpha: 0.28),
                        ),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: Text(
                        S.of(context).deleteFinishedDownloads,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.error,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(Widget value, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        value,
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            color: AppColors.mutedText(context),
            letterSpacing: 0.06,
          ),
        ),
      ],
    );
  }

  Widget _buildTabs(
    int completedCount,
    int totalCount, {
    double horizontalPadding = AppSpace.pageHorizontal,
    bool showBottomBorder = true,
  }) {
    final activeCount = totalCount - completedCount;
    final tabs = [
      S.of(context).activeHeader(activeCount),
      S.of(context).finishedHeader(completedCount),
      S.of(context).all,
    ];
    final accent = AppColors.accentOf(context);
    final accentText = AppColors.accentTextOf(context);
    return Container(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        0,
        horizontalPadding,
        showBottomBorder ? 10 : 0,
      ),
      decoration: showBottomBorder
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: AppColors.hairline(context),
                  width: 0.6,
                ),
              ),
            )
          : null,
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Semantics(
                button: true,
                selected: _tabIndex == i,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: () {
                      if (_tabIndex == i) return;
                      HapticFeedback.selectionClick();
                      setState(() => _tabIndex = i);
                    },
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: _tabIndex == i
                            ? accent.withValues(alpha: 0.14)
                            : AppColors.fill(context),
                        border: Border.fromBorderSide(
                          AppGlass.hairline(
                            context,
                            emphasized: _tabIndex == i,
                          ),
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        tabs[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: _tabIndex == i
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: _tabIndex == i
                              ? accentText
                              : AppColors.secondaryText(context),
                          fontFeatures: AppText.tabular,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTaskItem(
    BuildContext context,
    WidgetRef ref,
    DownloadTask task,
  ) {
    final isDownloading = task.status == DownloadStatus.downloading;
    final isFailed = task.status == DownloadStatus.failed;
    final accent = AppColors.accentOf(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassSurface(
        style: AppGlassStyle.regular,
        backdrop: false,
        solidBehind: true,
        borderRadius: BorderRadius.circular(14),
        border: Border.fromBorderSide(
          AppGlass.hairline(context, emphasized: isDownloading),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: task.status == DownloadStatus.completed
                ? () => _playDownloaded(ref, task)
                : null,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  // 缩略图
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _getThumbColor(task),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.hairline(context),
                        width: 0.6,
                      ),
                    ),
                    child: Icon(
                      Icons.music_note_rounded,
                      color: Colors.white.withValues(alpha: 0.85),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  // 信息
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            task.name,
                            textHeightBehavior: koyzeFlushTextHeightBehavior,
                            style: AppText.body(
                              isFailed
                                  ? AppColors.error
                                  : AppColors.onScaffold(context),
                            ).copyWith(fontWeight: FontWeight.w600, height: 1.18),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _buildMetaText(task),
                            textHeightBehavior: koyzeFlushTextHeightBehavior,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.2,
                              color: isFailed
                                  ? AppColors.error
                                  : AppColors.mutedText(context),
                              fontFeatures: AppText.tabular,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          // 下载进度条
                          if (isDownloading ||
                              task.status == DownloadStatus.paused) ...[
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: task.progress,
                                backgroundColor: AppColors.fill2(context),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  accent,
                                ),
                                minHeight: 3,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 右侧状态
                  _buildStatusWidget(context, ref, task),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _buildMetaText(DownloadTask task) {
    final quality = task.quality?.toUpperCase() ?? '';
    switch (task.status) {
      case DownloadStatus.completed:
        final parts = [task.singer];
        if (quality.isNotEmpty) parts.add(quality);
        if (task.fileSize > 0) parts.add(_formatSize(task.fileSize));
        return parts.join(' · ');
      case DownloadStatus.downloading:
        final parts = [task.singer];
        if (quality.isNotEmpty) parts.add(quality);
        parts.add(
          S
              .of(context)
              .downloadingPercent((task.progress * 100).toStringAsFixed(0)),
        );
        return parts.join(' · ');
      case DownloadStatus.paused:
        return S
            .of(context)
            .pausedPercent(
              task.singer,
              (task.progress * 100).toStringAsFixed(0),
            );
      case DownloadStatus.pending:
        final parts = [task.singer];
        if (quality.isNotEmpty) parts.add(quality);
        parts.add(S.of(context).waiting);
        return parts.join(' · ');
      case DownloadStatus.failed:
        return task.errorMsg ?? S.of(context).linkExpired;
    }
  }

  Widget _buildStatusWidget(
    BuildContext context,
    WidgetRef ref,
    DownloadTask task,
  ) {
    final action = ref.read(downloadActionProvider);
    switch (task.status) {
      case DownloadStatus.completed:
        return const Icon(Icons.check_circle, color: AppColors.success, size: 18);
      case DownloadStatus.downloading:
        return SizedBox(
          width: 18,
          height: 18,
          child: AppLoadingIndicator(
            value: task.progress,
            strokeWidth: 2,
            color: AppColors.accentOf(context),
          ),
        );
      case DownloadStatus.paused:
        return FxIconButton(
          tooltip: S.of(context).play,
          icon: const Icon(
            Icons.play_circle_filled_rounded,
            color: AppColors.success,
            size: 24,
          ),
          onPressed: () => action('resume', task.id),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        );
      case DownloadStatus.pending:
        return Icon(
          Icons.circle_outlined,
          color: AppColors.mutedText(context),
          size: 18,
        );
      case DownloadStatus.failed:
        final accentText = AppColors.accentTextOf(context);
        return TextButton(
          onPressed: () => action('retry', task.id),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: AppColors.accentOf(context).withValues(alpha: 0.12),
            side: BorderSide(
              color: AppColors.accentOf(context).withValues(alpha: 0.30),
            ),
            shape: const StadiumBorder(),
            foregroundColor: accentText,
          ),
          child: Text(
            S.of(context).retry,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: accentText,
            ),
          ),
        );
    }
  }

  Color _getThumbColor(DownloadTask task) {
    // 根据任务名 hash 生成不同颜色
    final hash = task.name.hashCode.abs();
    final colors = [
      const Color(0xFF6B3FA0),
      const Color(0xFF1A8A8A),
      const Color(0xFF9B3060),
      const Color(0xFF2355C0),
      const Color(0xFFB06030),
      const Color(0xFF1A7A4A),
      const Color(0xFF3B2F8A),
      const Color(0xFFA03070),
    ];
    return colors[hash % colors.length];
  }

  void _playDownloaded(WidgetRef ref, DownloadTask task) {
    if (task.savePath == null) return;
    final tasks = ref.read(downloadTasksProvider);
    final completedTasks = tasks
        .where(
          (t) => t.status == DownloadStatus.completed && t.savePath != null,
        )
        .toList();
    final items = completedTasks.map((t) {
      final uri = PlaybackCacheService.toPlayableUri(t.savePath!);
      return t.toMusicItem().copyWith(url: uri);
    }).toList();

    final currentIndex = completedTasks.indexWhere((t) => t.id == task.id);
    ref
        .read(playerServiceProvider)
        .setQueue(
          items,
          startIndex: currentIndex >= 0 ? currentIndex : 0,
          manualPlayName: currentIndex >= 0 ? items[currentIndex].name : null,
        );
  }

  void _pauseAll(WidgetRef ref) {
    final action = ref.read(downloadActionProvider);
    final tasks = ref.read(downloadTasksProvider);
    for (final task in tasks) {
      if (task.status == DownloadStatus.downloading ||
          task.status == DownloadStatus.pending) {
        action('pause', task.id);
      }
    }
  }

  void _clearCompleted(BuildContext context, WidgetRef ref) {
    final tasks = ref.read(downloadTasksProvider);
    final completed = tasks
        .where((t) => t.status == DownloadStatus.completed)
        .toList();
    if (completed.isEmpty) return;

    showKoyzeDialog(
      context: context,
      builder: (ctx) => KoyzeDialog(
        backgroundColor: AppColors.dialogBg(context),
        title: Text(
          S.of(context).deleteFinishedDownloads,
          style: TextStyle(color: AppColors.onScaffold(context)),
        ),
        content: Text(
          S.of(context).deleteFinishedBody(completed.length),
          style: TextStyle(color: AppColors.mutedText(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              S.of(context).cancel,
              style: TextStyle(color: AppColors.mutedText(context)),
            ),
          ),
          FilledButton(
            onPressed: () {
              final action = ref.read(downloadActionProvider);
              for (final task in completed) {
                action('delete', task.id);
              }
              Navigator.pop(ctx);
            },
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(S.of(context).deleteFiles),
          ),
        ],
      ),
    );
  }

  void _clearFailed(BuildContext context, WidgetRef ref) {
    final tasks = ref.read(downloadTasksProvider);
    final failed = tasks
        .where((t) => t.status == DownloadStatus.failed)
        .toList();
    if (failed.isEmpty) return;

    showKoyzeDialog(
      context: context,
      builder: (ctx) => KoyzeDialog(
        backgroundColor: AppColors.dialogBg(context),
        title: Text(
          S.of(context).clearFailedTasks,
          style: TextStyle(color: AppColors.onScaffold(context)),
        ),
        content: Text(
          S.of(context).clearFailedBody(failed.length),
          style: TextStyle(color: AppColors.mutedText(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              S.of(context).cancel,
              style: TextStyle(color: AppColors.mutedText(context)),
            ),
          ),
          FilledButton(
            onPressed: () {
              final action = ref.read(downloadActionProvider);
              for (final task in failed) {
                action('delete', task.id);
              }
              Navigator.pop(ctx);
            },
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(S.of(context).clearFailedAction),
          ),
        ],
      ),
    );
  }

  String _formatSpeed(int bytesPerSecond) {
    if (bytesPerSecond <= 0) return '0 B/s';
    if (bytesPerSecond < 1024) return '$bytesPerSecond B/s';
    if (bytesPerSecond < 1024 * 1024) {
      return '${(bytesPerSecond / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSecond / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
