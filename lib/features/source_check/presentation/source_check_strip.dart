// Copyright 2024 Koyze Contributors
// Licensed under the Apache License, Version 2.0

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../l10n/app_strings.dart';
import '../../custom_source/domain/custom_source.dart';
import '../domain/source_check_runner.dart';
import 'source_check_details.dart';
import 'source_check_provider.dart';

/// 音源卡片里的那一栏「音源检测」。
///
/// 检测结论放在脚本自己的卡片上，用户不用跳去检测页才知道这个源通不通；
/// 没测过的显示「未检测」，测过的带上日期，并且可以只测这一个脚本。
class SourceCheckStrip extends ConsumerWidget {
  const SourceCheckStrip({super.key, required this.source});

  final CustomSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final state = ref.watch(sourceCheckControllerProvider);
    final report = state.book.forSource(source.id);
    final running = state.running && state.activeSourceId == source.id;
    // 别的脚本正在测时不让这里开第二条检测：同一个脚本引擎扛不住并发取链。
    final blocked = state.running && !running;

    // 跑过和测到不是一回事：脚本声明的平台可能一个都没取到样本曲（平台
    // 没导入、搜索不可用）。此时不能退回「未检测」——用户点了按钮、等了一
    // 圈，界面却像什么都没发生，只能得出「这个功能没用」。
    final ran = report != null;
    final tested = ran && report.perPlatform.isNotEmpty;
    final skipped = report?.skippedPlatforms ?? const <String>[];
    final total = report?.perPlatform.length ?? 0;
    final ok = report?.okPlatformCount ?? 0;
    final (Color tone, IconData icon) = running
        ? (AppColors.accentOf(context), Icons.hourglass_top)
        : !ran
        ? (AppColors.mutedText(context), Icons.help_outline)
        : !tested
        ? (AppColors.warning, Icons.warning_amber)
        : ok == total
        ? (AppColors.success, Icons.verified)
        : ok == 0
        ? (AppColors.error, Icons.error_outline)
        : (AppColors.warning, Icons.warning_amber);

    String platformNames(Iterable<String> ids) => ids
        .map((id) => ImportedPlatformRegistry.displayName(id) ?? id)
        .join(s.en ? ', ' : '、');

    final String status = running
        ? _runningStatus(s, state)
        : !ran
        ? s.sourceCheckNeverRun
        : tested
        ? s.sourceCheckSummary(
            ok,
            total,
            formatSourceCheckTime(report.testedAt),
          )
        : skipped.isNotEmpty
        ? s.sourceCheckSkipped(platformNames(skipped))
        : report.scriptFailed
        ? s.sourceCheckScriptFailed
        : s.sourceCheckNoDeclared;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.fill2(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline(context), width: 0.8),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: running
                ? AppLoadingIndicator(strokeWidth: 2, color: tone)
                : Icon(icon, size: 18, color: tone),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.sourceCheckTitle,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onScaffold(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: ran || running ? tone : AppColors.mutedText(context),
                    fontFeatures: AppText.tabular,
                  ),
                ),
                // 检测进行中给一条细进度：取样/测试各报各的 done/total，
                // 用户能看到检测在推进，而不是一直转圈。
                if (running) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: state.total > 0 ? state.fraction : null,
                      minHeight: 3,
                      color: tone,
                      backgroundColor: AppColors.fill(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (running)
            TextButton(
              onPressed: ref
                  .read(sourceCheckControllerProvider.notifier)
                  .cancel,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.secondaryText(context),
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(s.cancel),
            )
          else ...[
            TextButton(
              onPressed: blocked
                  ? null
                  : () => ref
                        .read(sourceCheckControllerProvider.notifier)
                        .runSource(source),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accentTextOf(context),
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(tested ? s.sourceCheckRerun : s.sourceCheckStart),
            ),
            // 检测完成后才出现：点开看每个平台、每一档音质的明细。
            if (report != null)
              _DetailsBadge(
                onTap: () => showSourceCheckDetails(
                  context,
                  sourceName: source.name,
                  report: report,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// 检测进行中的文案：区分「准备样本曲」和「逐平台测试」，带上进度。
///
/// 曾经这里只有一句「检测中…」：取样搜索可能卡几十秒，用户分不清是在推进
/// 还是卡死，「没反应」的体感就是这么来的。
String _runningStatus(S s, SourceCheckState state) {
  if (state.current.isEmpty) return s.sourceCheckTesting;
  if (state.stage == SourceCheckStage.sampling) {
    final platform =
        ImportedPlatformRegistry.displayName(state.current) ??
        state.current;
    return s.sourceCheckSamplingFor(platform);
  }
  return s.sourceCheckTestingProgress(
    _prettyTarget(s, state.current),
    state.done,
    state.total,
  );
}

/// `tx · flac` → `音乐甲 · flac`：平台 id 换成显示名，音质原样；
/// `default` 是 runner 对「未声明音质」的占位，显示成本地化的「默认音质」。
String _prettyTarget(S s, String current) {
  final separator = ' · ';
  final index = current.indexOf(separator);
  if (index < 0) return current;
  final platform = current.substring(0, index);
  final quality = current.substring(index + separator.length);
  final name = ImportedPlatformRegistry.displayName(platform) ?? platform;
  final qualityName = quality == 'default'
      ? s.sourceCheckDefaultQuality
      : quality;
  return '$name · $qualityName';
}

/// 检测明细的入口：卡片右侧的一枚「?」。
///
/// 只有跑过检测才出现——没测过时右侧仍然是「开始检测」，不给一个点开空的入口。
class _DetailsBadge extends StatelessWidget {
  const _DetailsBadge({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Tooltip(
      message: s.sourceCheckDetailsOpen,
      child: Semantics(
        button: true,
        label: s.sourceCheckDetailsOpen,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    // 用卡片底色而不是 fill2：这枚按钮本身就在 fill2 的条上，
                    // 同色会让它看起来只是块描边，像「挖」出来的按钮更清楚。
                    color: AppColors.card(context),
                    border: Border.all(
                      color: AppColors.hairline(context),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    '?',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      color: AppColors.secondaryText(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
