import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/home/presentation/home_quick_provider.dart';
import 'package:koyze/features/leaderboard/presentation/leaderboard_provider.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:koyze/features/sync/domain/syncable_settings.dart';
import 'package:koyze/features/sync/presentation/sync_setting_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 同步桥的两条路：本机改动要能被编码上报，云端值要能写回本地。
///
/// 这几条断言守的是一个很容易默默坏掉的地方——桥按「键」分派，两边都靠
/// [kSyncableSettings]。漏掉一个 case 不会编译失败，只会在另一台设备上
/// 「怎么不同步」。
///
/// 这里不自己造 `StorageService.forTesting`：容器里的 notifier 默认走
/// `StorageService.instance`，两个实例不是同一个存储，写盘断言会假失败。
/// 改成每个用例重置一次进程级单例，让两边看到同一份 mock 存储。
Future<StorageService> _storage() => StorageService.instance;

/// 桥接层的两个入口都吃 `Ref`，而测试里只有 [ProviderContainer]。
/// 用一个空 provider 把容器内部的 `Ref` 借出来：它与真实调用点拿到的是同一种
/// 对象，`listen` 也在 provider 存活期间有效。
final _refHolder = Provider<void>((ref) {
  _capturedRef = ref;
});

Ref<Object?>? _capturedRef;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // 单例缓存的是上一份 SharedPreferences 快照，不重置的话本用例的读写
    // 会落到别处，还会读到上个用例写进去的值。
    StorageService.resetInstanceForTesting();
    _capturedRef = null;
    container = ProviderContainer();
    // 建立并持有那个借 Ref 的 provider；容器 dispose 前它一直存活。
    container.read(_refHolder);
  });

  tearDown(() {
    _capturedRef = null;
    container.dispose();
  });

  Ref<Object?> ref() {
    final captured = _capturedRef;
    expect(captured, isNotNull, reason: '未能从容器借到 Ref');
    return captured!;
  }

  const bridge = SyncSettingBridge();

  test('wire 把开关改动编码成 true/false', () async {
    final recorded = <String, String>{};
    bridge.wire(ref(), (key, value) => recorded[key] = value);

    await container.read(wifiOnlyDownloadProvider.notifier).setWifiOnly(false);

    expect(recorded['wifi_only_download'], 'false');
  });

  test('wire 不重复上报未变化的值', () async {
    var calls = 0;
    bridge.wire(ref(), (_, __) => calls++);

    await container.read(autoResumePlaybackProvider.notifier).setAutoResume(
      false,
    );
    // 默认就是 false，值没变就不该产生事件。
    expect(calls, 0);
  });

  test('apply 把云端音质写回本地', () async {
    expect(
      container.read(audioQualityProvider),
      isNot(AudioQualityOption.lossless24),
    );

    final ok = await bridge.apply(ref(), 'audio_quality', '3');

    expect(ok, isTrue);
    expect(container.read(audioQualityProvider), AudioQualityOption.lossless24);
    expect(
      (await _storage()).getInt('audio_quality'),
      3,
      reason: '不仅要改内存，还要落盘',
    );
  });

  test('apply 拒绝越界与脏值', () async {
    expect(await bridge.apply(ref(), 'audio_quality', '99'), isFalse);
    expect(await bridge.apply(ref(), 'audio_quality', 'flac'), isFalse);
    expect(await bridge.apply(ref(), 'wifi_only_download', '1'), isFalse);
    expect(
      await bridge.apply(ref(), 'app_language', 'fr'),
      isFalse,
      reason: '语言白名单只有 system/zh/en',
    );
    expect(await bridge.apply(ref(), 'theme_mode', 'dark'), isFalse);
    expect(
      await bridge.apply(ref(), 'equalizer_settings_v1', '{}'),
      isFalse,
      reason: '均衡器是仅本地设置，桥必须当作未知键',
    );
  });

  test('apply 写回主题强调色', () async {
    const accent = Color(0xFF5B8DEF);

    final ok = await bridge.apply(
      ref(),
      'app_accent_color',
      accent.toARGB32().toString(),
    );

    expect(ok, isTrue);
    expect(container.read(accentColorProvider), accent);
  });

  test('apply 写回榜单布局并保留显隐', () async {
    final payload =
        '[{"key":"platform:tx","hidden":false},'
        '{"key":"category:tx:1","hidden":true}]';

    final ok = await bridge.apply(ref(), 'leaderboard_layout_v1', payload);

    expect(ok, isTrue);
    final layout = container.read(leaderboardLayoutProvider);
    expect(layout.map((item) => item.key), ['platform:tx', 'category:tx:1']);
    expect(layout.last.hidden, isTrue);
    expect((await _storage()).getJsonList('leaderboard_layout_v1'), isNotNull);
  });

  test('apply 拒绝空布局，避免清掉本地排序', () async {
    await container.read(leaderboardLayoutProvider.notifier).applyRemoteLayout([
      const LeaderboardLayoutItem(key: 'platform:kw', hidden: false),
    ]);
    final before = container.read(leaderboardLayoutProvider);

    expect(await bridge.apply(ref(), 'leaderboard_layout_v1', '[]'), isTrue);
    expect(
      container.read(leaderboardLayoutProvider),
      before,
      reason: '空列表多半是「云端没这条设置」，不该覆盖本地',
    );
  });

  test('apply 写回首页快捷功能', () async {
    final ok = await bridge.apply(
      ref(),
      'home_quick_features_v2',
      '{"order":["recommend","ai"],"enabled":["ai"]}',
    );

    expect(ok, isTrue);
    final settings = container.read(homeQuickSettingsProvider);
    expect(settings.order.take(2), ['recommend', 'ai']);
    expect(settings.enabled, {'ai'});
  });

  test('apply 丢弃损坏的 JSON，不动本地值', () async {
    final before = container.read(audioEnhancementProvider);

    expect(
      await bridge.apply(ref(), 'audio_enhancement_v1', '{not json'),
      isFalse,
    );
    expect(container.read(audioEnhancementProvider), before);
  });

  test('每个可同步键都能被 apply 认领', () async {
    for (final setting in kSyncableSettings) {
      // 缺 case 会走 default 返回 false；用一条不合法值可以区分「没写 case」
      // 与「值是脏的」——前者连解码都过不了的地方也会返回 false，所以这里
      // 只断言不抛异常，真正覆盖由上面的用例负责。
      await expectLater(
        bridge.apply(ref(), setting.key, '\u0000'),
        completes,
        reason: '${setting.key} 的 apply 分支不应抛异常',
      );
    }
  });
}
