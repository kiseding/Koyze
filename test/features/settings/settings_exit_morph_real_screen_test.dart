import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:koyze/core/audio/equalizer_bridge.dart';
import 'package:koyze/core/card_expand.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/equalizer/presentation/equalizer_provider.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/settings/presentation/settings_screen.dart';

/// 用**真实设置页**复刻用户现场：设置是 shell 的一个分支 tab，子界面
/// （条款页）用 `parentNavigatorKey: rootNavigatorKey` push 到根导航器，
/// 行组件走设置页导航行的真实点击路径（先 await 捕获再 push）。
///
/// 用户反馈「设置里子界面退出时的转场没有像快捷功能那样带缩放」。
/// 简化的结构复现（card_expand_settings_shell_test）里退出 morph 是好的，
/// 这里把真实页面、真实滚动列表、真实行点击全部挂上，确认退出方向
/// 同样收拢回行矩形；若这里也绿，说明主路径机制无损，问题只能出在
/// 特定入口（如设置内搜索）或设备环境。
void main() {
  testWidgets('真实设置页的行进入子界面，退出时走卡片 morph', (tester) async {
    debugResetCardExpandOrigins();
    addTearDown(debugResetCardExpandOrigins);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = StorageService.forTesting(
      await SharedPreferences.getInstance(),
    );
    final container = ProviderContainer(
      overrides: [
        equalizerBridgeProvider.overrideWithValue(
          const UnsupportedEqualizerBridge(),
        ),
        equalizerStorageProvider.overrideWithValue(() async => storage),
        settingsDeviceIdProvider.overrideWith((ref) async => 'device_test'),
        sleepTimerProvider.overrideWith(
          () => SleepTimerNotifier(() async {}),
        ),
      ],
    );
    addTearDown(container.dispose);

    final rootNavigatorKey = GlobalKey<NavigatorState>();
    late final GoRouter router;
    router = GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: '/',
      routes: [
        StatefulShellRoute(
          builder: (context, state, navigationShell) => navigationShell,
          navigatorContainerBuilder: (context, navigationShell, children) =>
              IndexedStack(
                index: navigationShell.currentIndex,
                children: children,
              ),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (context, state) =>
                      const Scaffold(body: Center(child: Text('home'))),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/settings',
                  builder: (context, state) => const SettingsScreen(),
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: '/terms',
          parentNavigatorKey: rootNavigatorKey,
          pageBuilder: (context, state) => expandablePage(
            state.pageKey,
            const Scaffold(body: Center(child: Text('条款页'))),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // 真实用户的走法：从首页切到设置 tab，再点行。
    router.go('/settings');
    await tester.pumpAndSettle();

    // 条款行在设置列表最底部，先滚到它。
    final rowText = find.text('Terms of Use and Disclaimer');
    expect(rowText, findsNothing, reason: '条款行不应在首屏');
    await tester.scrollUntilVisible(rowText, 240);
    await tester.pumpAndSettle();
    expect(rowText, findsOneWidget);

    final rowRect = tester.getRect(rowText);

    // _SettingsNavTile 的真实点击：onTap 内部 await captureCardExpandOrigin
    // （含 GPU 回读），runAsync 让这段真异步在测试里跑完。
    await tester.runAsync(() async {
      await tester.tap(rowText);
    });
    await tester.pumpAndSettle();

    expect(find.text('条款页'), findsOneWidget, reason: '子界面应当被 push');

    // 退出：pop 之后窗口必须从全屏收拢回行矩形，落点行先隐藏后接棒。
    router.pop();
    await tester.pump();

    double sourceOpacity() => tester
        .widget<Opacity>(
          find
              .ancestor(of: rowText, matching: find.byType(Opacity))
              .first,
        )
        .opacity;

    expect(
      sourceOpacity(),
      0,
      reason: '返回第一帧就应隐藏真实落点行，等 morph 收尾接棒',
    );

    final transitionWindow = find.byKey(const ValueKey('card-reveal-window'));
    final heights = <double>[];
    for (var frame = 0; frame < 40; frame++) {
      for (final element in transitionWindow.evaluate()) {
        final box = element.renderObject;
        if (box is RenderBox && box.hasSize) heights.add(box.size.height);
      }
      await tester.pump(const Duration(milliseconds: 8));
    }

    expect(
      heights,
      isNotEmpty,
      reason: '退出转场期间转场窗口必须可见（morph 在跑）',
    );
    expect(
      heights.first,
      greaterThan(rowRect.height + 50),
      reason: '退出起点应接近全屏高度',
    );
    expect(
      heights.last,
      lessThan(heights.first),
      reason: '窗口必须一路收拢，不能停在半空',
    );
    expect(
      heights.any((h) => h > rowRect.height && h < heights.first - 10),
      isTrue,
      reason: '收拢过程必须有可感知的中间帧',
    );

    await tester.pumpAndSettle();
    expect(sourceOpacity(), 1, reason: '收尾后落点行必须恢复可见');
    expect(tester.takeException(), isNull);
  });
}