// 音源卡片「开始检测」的细进度、取消跟手与取样超时。
//
// - 进度：取样阶段显示「正在准备样本曲：平台」，测试阶段显示
//   「正在测试：平台 · 音质（done/total）」，外加一条细进度条。
// - 取消：在途的取链/取样请求立即中止，不再陪它们等满超时。
// - 取样超时：搜索挂住时 8 秒放弃该平台，报告照常落盘。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/network/music_source_service.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/custom_source/domain/custom_source.dart';
import 'package:koyze/features/custom_source/domain/custom_source_service.dart';
import 'package:koyze/features/custom_source/domain/lx_source_capabilities.dart';
import 'package:koyze/features/custom_source/presentation/custom_source_provider.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/search/presentation/search_provider.dart';
import 'package:koyze/features/source_check/domain/media_probe.dart';
import 'package:koyze/features/source_check/domain/source_check_runner.dart';
import 'package:koyze/features/source_check/domain/source_check_samples.dart';
import 'package:koyze/features/source_check/presentation/source_check_provider.dart';
import 'package:koyze/features/source_check/presentation/source_check_strip.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

CustomSource buildSource(String id) => CustomSource(
  id: id,
  name: '测试音源',
  description: '',
  version: '1.0.0',
  author: 'tester',
  script: '',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

const SourceCheckSample _sample = SourceCheckSample(
  platform: 'tx',
  name: '晴天',
  singer: '周杰伦',
  songmid: 'tx-1',
  duration: Duration(minutes: 4, seconds: 29),
);

/// 声明 tx 平台可测 musicUrl 的最小 capabilities。
class _CapsService extends CustomSourceService {
  @override
  Future<LxSourceCapabilities?> capabilitiesOf(String sourceId) async =>
      LxSourceCapabilities.fromInitData({
        'sources': {
          'tx': {'musicUrl': true},
        },
      });
}

/// 取链永不返回：模拟挂住的脚本执行。
class _HangingFetchService extends CustomSourceService {
  @override
  Future<LxSourceCapabilities?> capabilitiesOf(String sourceId) async =>
      LxSourceCapabilities.fromInitData({
        'sources': {
          'tx': {'musicUrl': true},
        },
      });

  @override
  Future<({String url, String? type})?> getMusicUrlDetailed(
    String sourceId,
    MusicItem music, {
    String quality = '320k',
    bool requireEnabled = true,
  }) => Completer<({String url, String? type})?>().future;
}

/// 搜索永不返回：模拟挂住的取样搜索。
class _HangingSearchService extends MusicSourceService {
  _HangingSearchService() : super(_CapsService());

  @override
  Future<List<MusicItem>> search(
    String keyword, {
    String? customSourceId,
    int page = 1,
    int limit = 20,
    String type = 'music',
  }) => Completer<List<MusicItem>>().future;
}

class _OkProbe implements MediaProbe {
  @override
  Future<MediaProbeResult> probe(
    String url, {
    required String platform,
    Duration timeout = const Duration(seconds: 6),
  }) async => const MediaProbeResult(
    ok: true,
    message: '',
    sizeBytes: 5 * 1024 * 1024,
    extension: '.mp3',
  );
}

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('zh'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Center(child: SizedBox(width: 400, child: child)),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // StorageService 是进程级单例：不重置的话，上一个用例落盘的报告会
    // 串进下一个用例的初始状态。
    StorageService.resetInstanceForTesting();
    ImportedPlatformRegistry.hydrate([
      ImportedPlatform(
        api: const PlatformApi(
          platformId: 'tx',
          name: '音乐甲',
          shortName: '音乐甲',
          baseUrl: 'https://example.invalid',
          userAgent: 'test',
          referer: 'https://example.invalid',
          calls: [],
        ),
        importedAt: DateTime(2026),
      ),
    ]);
  });

  testWidgets('测试阶段显示细进度，取消立即生效', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final source = buildSource('src-1');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceCheckRunnerProvider.overrideWithValue(
            SourceCheckRunner(
              service: _HangingFetchService(),
              probe: _OkProbe(),
              samples: {'tx': _sample},
            ),
          ),
        ],
        child: _host(SourceCheckStrip(source: source)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始检测'));
    await tester.pump();
    // 进度回调走异步微任务，推一下时钟让状态落地。
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('正在测试：音乐甲 · 默认音质（0/1）'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    // 没有取消中止的话，这里要陪在途取链等满 8s+25s；中止后立刻收工。
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(find.text('未检测'), findsOneWidget);
    expect(find.text('开始检测'), findsOneWidget);
  });

  testWidgets('取样阶段显示正在准备的平台', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final source = buildSource('src-1');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceCheckRunnerProvider.overrideWithValue(
            SourceCheckRunner(
              service: _CapsService(),
              probe: _OkProbe(),
              findSample: (platform) async {
                await Future<void>.delayed(const Duration(milliseconds: 300));
                return _sample;
              },
            ),
          ),
        ],
        child: _host(SourceCheckStrip(source: source)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始检测'));
    await tester.pump();
    // 停在取样的 300ms 延迟窗口里。
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('正在准备样本曲：音乐甲'), findsOneWidget);

    // 放行取样，让整次检测跑完。
    await tester.pumpAndSettle();

    expect(find.textContaining('个平台可用'), findsOneWidget);
    expect(find.text('重新检测'), findsOneWidget);
  });

  testWidgets('取样搜索挂住时超时放弃，平台记为未测', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final source = buildSource('src-1');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 用真实 runner：取样超时逻辑在 provider 的 findSample 里。
          musicSourceServiceProvider.overrideWithValue(_HangingSearchService()),
          customSourceServiceProvider.overrideWithValue(_CapsService()),
        ],
        child: _host(SourceCheckStrip(source: source)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始检测'));
    await tester.pump();
    // 推过 8 秒的取样超时。
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();

    expect(find.textContaining('没有样本曲，未测'), findsOneWidget);
  });
}
