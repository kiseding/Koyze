// 音源卡片「开始检测」在取样搜索抛异常时仍要给出结果。
//
// 曾经的缺陷：单平台搜索没有兜底超时/捕获，脚本或网络一异常 `findSample` 就
// throw；`runScript` 的取样循环不接异常，整次检测被击穿；`runSource` 又把异常
// 静默吞掉、报告不落盘。于是界面停在「未检测」，用户点按钮看起来就是没反应。
// 现在取样失败只把该平台记成「没取到样本」，报告照常落盘、界面照常显示。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/custom_source/domain/custom_source.dart';
import 'package:koyze/features/custom_source/domain/custom_source_service.dart';
import 'package:koyze/features/custom_source/domain/lx_source_capabilities.dart';
import 'package:koyze/features/source_check/domain/source_check_runner.dart';
import 'package:koyze/features/source_check/presentation/source_check_provider.dart';
import 'package:koyze/features/source_check/presentation/source_check_strip.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CapsService extends CustomSourceService {
  @override
  Future<LxSourceCapabilities?> capabilitiesOf(String sourceId) async =>
      LxSourceCapabilities.fromInitData({
        'sources': {
          'tx': {'musicUrl': true},
        },
      });
}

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

SourceCheckRunner throwingRunner() => SourceCheckRunner(
  service: _CapsService(),
  findSample: (platform) async => throw Exception('search boom'),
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

  test('取样搜索抛异常时 runScript 不再被击穿，平台记为未测', () async {
    final report = await throwingRunner().runScript(buildSource('src-1'));
    expect(report, isNotNull, reason: '取样失败也必须落一份报告');
    expect(report!.perPlatform, isEmpty);
    expect(report.skippedPlatforms, contains('tx'));
  });

  testWidgets('取样搜索抛异常时界面显示结果而不是停在未检测', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final source = buildSource('src-1');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceCheckRunnerProvider.overrideWithValue(throwingRunner()),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: SourceCheckStrip(source: source),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('未检测'), findsOneWidget);

    await tester.tap(find.text('开始检测'));
    await tester.pumpAndSettle();

    // 报告落盘后状态变成「没有样本曲，未测」，而不是原地不动。
    expect(find.text('未检测'), findsNothing);
    expect(find.textContaining('没有样本曲，未测'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
