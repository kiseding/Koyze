// Copyright 2024 Koyze Contributors
// Licensed under the Apache License, Version 2.0

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_log.dart';
import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../../core/music_source/platform/platform_api_config.dart';
import '../../../core/state/buildless_notifier.dart';
import '../../player/domain/music_item.dart';
import '../../search/presentation/search_provider.dart';
import '../../custom_source/domain/custom_source.dart';
import '../../custom_source/presentation/custom_source_provider.dart';
import '../data/source_check_store.dart';
import '../domain/source_check_policy.dart';
import '../domain/source_check_report.dart';
import '../domain/source_check_runner.dart';
import '../domain/source_check_samples.dart';

final sourceCheckStoreProvider = Provider<SourceCheckStore>(
  (ref) => SourceCheckStore(),
);

/// 选源策略单例：检测跑完写进来，播放时读出去。
///
/// 挂在 provider 上而不是页面里，是因为播放链路在用户还没打开检测页时就要用到它，
/// 所以这里主动把上次的结果读回来一次。
final sourceCheckPolicyProvider = Provider<SourceCheckPolicy>((ref) {
  final policy = SourceCheckPolicy();
  final store = ref.watch(sourceCheckStoreProvider);
  unawaited(
    store.load().then((book) {
      if (book.isNotEmpty) policy.update(book);
    }),
  );
  return policy;
});

/// 平台没有声明 `checkQuery` 时依次尝试的取样关键词。
///
/// 这是「检测用的样本曲」，不是平台适配：任何一家全曲库平台都能搜到这几首，
/// 所以检测不再要求每份平台配置手写一个关键词——之前的实现里 `checkQuery`
/// 为空就直接返回 null，五个平台全被跳过，检测跑完等于什么都没测。
const List<String> sourceCheckFallbackQueries = ['晴天', 'Hello'];

/// 取样时要试的关键词：平台写明的排在前面，没写就只跑兜底列表。
List<String> sourceCheckQueriesFor(PlatformApi api) => <String>[
  if (api.checkQuery.isNotEmpty) api.checkQuery,
  ...sourceCheckFallbackQueries,
];

/// 检测取样的单次搜索超时。
///
/// 检测是后台诊断，坏平台不值得陪它等满 dio 的几十秒：8 秒搜不到就放弃
/// 该平台（记日志），把时间留给后面的平台。普通搜索页不共享这个值——
/// 那里超时/失败要如实展示给用户，不能被检测悄悄吞掉。
const Duration sourceCheckSampleSearchTimeout = Duration(seconds: 8);

final sourceCheckRunnerProvider = Provider<SourceCheckRunner>((ref) {
  return SourceCheckRunner(
    service: ref.watch(customSourceServiceProvider),
    findSample: (platform) async {
      final entry = ImportedPlatformRegistry.get(platform);
      // 这个平台没导入配置，就没有元数据源，取不到样本曲。
      if (entry == null) return null;
      final queries = sourceCheckQueriesFor(entry.api);
      final sources = ref.read(musicSourceServiceProvider);
      for (final query in queries) {
        final List<MusicItem> songs;
        try {
          songs = await sources
              .search(query, customSourceId: platform, limit: 5)
              .timeout(sourceCheckSampleSearchTimeout);
        } on TimeoutException {
          // 同一平台的后续关键词打的是同一个搜索后端，大概率同样慢：
          // 直接放弃该平台，别让检测陪它把关键词逐个耗满超时。
          AppLog.instance.record(
            'source_check',
            'sample search timed out after ${sourceCheckSampleSearchTimeout.inSeconds}s, platform skipped: platform=$platform query=$query',
            level: AppLogLevel.warning,
          );
          break;
        } catch (error) {
          AppLog.instance.record(
            'source_check',
            'sample search failed, platform skipped: platform=$platform query=$query error=$error',
            level: AppLogLevel.warning,
          );
          break;
        }
        // 等结果的这段时间里配置可能换过，样本随之作废。
        if (!identical(ImportedPlatformRegistry.get(platform), entry)) {
          return null;
        }
        for (final song in songs) {
          if (song.isPlayable && song.platform == platform) {
            return SourceCheckSample.fromMusicItem(song);
          }
        }
      }
      return null;
    },
  );
});

@immutable
class SourceCheckState {
  const SourceCheckState({
    this.book = SourceCheckBook.empty,
    this.loaded = false,
    this.running = false,
    this.done = 0,
    this.total = 0,
    this.current = '',
    this.stage = SourceCheckStage.testing,
    this.activeSourceId = '',
    this.cancelled = false,
  });

  final SourceCheckBook book;
  final bool loaded;
  final bool running;
  final int done;
  final int total;
  final String current;
  final SourceCheckStage stage;
  final String activeSourceId;
  final bool cancelled;

  double get fraction => total <= 0 ? 0 : done / total;

  SourceCheckState copyWith({
    SourceCheckBook? book,
    bool? loaded,
    bool? running,
    int? done,
    int? total,
    String? current,
    SourceCheckStage? stage,
    String? activeSourceId,
    bool? cancelled,
  }) {
    return SourceCheckState(
      book: book ?? this.book,
      loaded: loaded ?? this.loaded,
      running: running ?? this.running,
      done: done ?? this.done,
      total: total ?? this.total,
      current: current ?? this.current,
      stage: stage ?? this.stage,
      activeSourceId: activeSourceId ?? this.activeSourceId,
      cancelled: cancelled ?? this.cancelled,
    );
  }
}

final sourceCheckControllerProvider =
    NotifierProvider<SourceCheckController, SourceCheckState>(
      SourceCheckController.new,
    );

/// 跑检测并把结论落盘、喂给 [SourceCheckPolicy]。
class SourceCheckController extends BuildlessNotifier<SourceCheckState> {
  SourceCheckController() : super(const SourceCheckState());

  bool _cancelRequested = false;

  /// 当前这次运行的取消信号。置标志之外还要叫醒正在等信号的在途操作
  /// （取链/探测/取样），否则点「取消」后检测还要陪在途请求等满超时。
  Completer<void>? _cancelSignalCompleter;

  @override
  SourceCheckState build() {
    unawaited(_hydrate());
    return super.build();
  }

  Future<void> _hydrate() async {
    final store = ref.read(sourceCheckStoreProvider);
    final book = await store.load();
    if (!mounted) return;
    ref.read(sourceCheckPolicyProvider).update(book);
    publish(value.copyWith(book: book, loaded: true));
  }

  void cancel() {
    _cancelRequested = true;
    final signal = _cancelSignalCompleter;
    if (signal != null && !signal.isCompleted) signal.complete();
  }

  Future<void> runAll(List<CustomSource> sources) async {
    if (value.running || sources.isEmpty) return;
    _cancelRequested = false;
    final cancelSignal = Completer<void>();
    _cancelSignalCompleter = cancelSignal;
    publish(
      value.copyWith(
        running: true,
        done: 0,
        total: 0,
        current: '',
        activeSourceId: '',
        cancelled: false,
      ),
    );

    final runner = ref.read(sourceCheckRunnerProvider);
    final List<SourceCheckReport> reports;
    try {
      reports = await runner.runAll(
        sources,
        isCancelled: () => _cancelRequested,
        cancelSignal: cancelSignal.future,
        onProgress: _onProgress,
      );
    } finally {
      _cancelSignalCompleter = null;
    }
    if (!mounted) return;

    var next = value.book;
    for (final report in reports) {
      next = next.withReport(report);
    }
    next = next.retainOnly(sources.map((source) => source.id));
    final store = ref.read(sourceCheckStoreProvider);
    await store.save(next);
    if (!mounted) return;
    ref.read(sourceCheckPolicyProvider).update(next);
    publish(
      value.copyWith(
        book: next,
        running: false,
        cancelled: _cancelRequested,
        current: '',
        activeSourceId: '',
      ),
    );
  }

  /// 只测一个脚本：音源卡片上那一栏「音源检测」用的就是这条路。
  ///
  /// 和 [runAll] 共用同一份状态，所以两个入口不会同时跑——已经在测别的脚本时
  /// 直接忽略这次请求，免得两个检测抢同一个引擎。
  Future<void> runSource(CustomSource source) async {
    if (value.running) return;
    _cancelRequested = false;
    final cancelSignal = Completer<void>();
    _cancelSignalCompleter = cancelSignal;
    publish(
      value.copyWith(
        running: true,
        done: 0,
        total: 0,
        current: '',
        activeSourceId: source.id,
        cancelled: false,
      ),
    );

    final runner = ref.read(sourceCheckRunnerProvider);
    SourceCheckReport? report;
    try {
      report = await runner.runScript(
        source,
        isCancelled: () => _cancelRequested,
        cancelSignal: cancelSignal.future,
        onProgress: _onProgress,
      );
    } catch (error, stackTrace) {
      // 单个脚本跑挂不该把整页状态留在「检测中」，但也不能无声无息：记一条
      // 审计日志，否则报告不落盘、界面停在原状态，看起来就是「点了没反应」。
      AppLog.instance.record(
        'source_check',
        'runSource failed: sourceId=${source.id} error=$error',
        level: AppLogLevel.error,
        stackTrace: stackTrace,
      );
      report = null;
    } finally {
      _cancelSignalCompleter = null;
    }
    if (!mounted) return;

    var book = value.book;
    if (report != null) {
      book = book.withReport(report);
      await ref.read(sourceCheckStoreProvider).save(book);
      if (!mounted) return;
      ref.read(sourceCheckPolicyProvider).update(book);
    }
    publish(
      value.copyWith(
        book: book,
        running: false,
        cancelled: _cancelRequested,
        current: '',
        activeSourceId: '',
      ),
    );
  }

  void _onProgress(SourceCheckProgress progress) {
    if (!mounted) return;
    var book = value.book;
    for (final report in progress.reports.values) {
      book = book.withReport(report);
    }
    publish(
      value.copyWith(
        book: book,
        done: progress.done,
        total: progress.total,
        current: progress.current,
        stage: progress.stage,
        activeSourceId: progress.currentSourceId,
      ),
    );
  }
}
