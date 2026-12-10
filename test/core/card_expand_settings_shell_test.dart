import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:koyze/core/card_expand.dart';

/// 复刻真实设置页的导航结构：设置是 StatefulShellRoute 的一个 tab 分支，
/// 子界面用 `parentNavigatorKey: rootNavigatorKey` push 到根导航器上，行
/// 组件先 `await captureCardExpandOrigin` 再 push（_SettingsNavTile 同款）。
///
/// 用户反馈「从设置里的子界面退出时的转场没有像快捷功能那样带缩放」——
/// 这里钉住退出方向同样走矩形 morph：窗口从全屏收拢回行矩形、落点行先
/// 隐藏后接棒，而不是普通横向滑出。
void main() {
  testWidgets('设置 tab 行进入的子界面，退出时仍走卡片 morph', (tester) async {
    debugResetCardExpandOrigins();
    addTearDown(debugResetCardExpandOrigins);

    final rootNavigatorKey = GlobalKey<NavigatorState>();
    final rowAnchor = GlobalKey();
    late final GoRouter router;

    router = GoRouter(
      navigatorKey: rootNavigatorKey,
      initialLocation: '/settings',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) => navigationShell,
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
                  builder: (context, state) => Scaffold(
                    body: ListView(
                      children: [
                        // _SettingsNavTile 的同款结构：外层
                        // CardExpandSourceVisibility + 内层 RepaintBoundary。
                        CardExpandSourceVisibility(
                          sourceKey: rowAnchor,
                          child: RepaintBoundary(
                            key: rowAnchor,
                            child: ListTile(
                              key: const ValueKey('terms-row'),
                              title: const Text('条款行'),
                              onTap: () {},
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: '/terms',
          parentNavigatorKey: rootNavigatorKey,
          pageBuilder: (context, state) =>
              expandablePage(state.pageKey, const Scaffold(body: Text('条款页'))),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    // _SettingsNavTile 的点击序列：先等捕获（含 GPU 快照）完成，再 push。
    final rowRect = tester.getRect(find.byKey(rowAnchor));
    await tester.runAsync(
      () => captureCardExpandOrigin(rowAnchor.currentContext!),
    );
    unawaited(router.push('/terms'));
    await tester.pump();
    await tester.pump();

    final transitionWindow = find.byKey(const ValueKey('card-reveal-window'));
    expect(
      transitionWindow,
      findsOneWidget,
      reason: '设置行进入的子界面应当做矩形 morph，而不是普通滑入',
    );
    await tester.pumpAndSettle();

    // 退出：pop 之后窗口必须从全屏收拢回行矩形。
    router.pop();
    await tester.pump();

    final source = find.byKey(rowAnchor);
    double sourceOpacity() => tester
        .widget<Opacity>(
          find.ancestor(of: source, matching: find.byType(Opacity)).first,
        )
        .opacity;

    expect(
      sourceOpacity(),
      0,
      reason: '返回第一帧就应隐藏真实落点行，等 morph 收尾接棒',
    );

    // 逐帧记录窗口高度：必须从全屏一路收拢向行矩形，中途有可感知中间态。
    final heights = <double>[];
    for (var frame = 0; frame < 40; frame++) {
      for (final element in transitionWindow.evaluate()) {
        final box = element.renderObject;
        if (box is RenderBox && box.hasSize) {
          heights.add(box.size.height);
        }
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
    // 中间态：不能第一帧就直接塌到行高（那就成了硬切）。
    expect(
      heights.any((h) => h > rowRect.height && h < heights.first - 10),
      isTrue,
      reason: '收拢过程必须有可感知的中间帧',
    );

    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
