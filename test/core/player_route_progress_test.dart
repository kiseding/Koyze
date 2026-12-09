import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/player_route_progress.dart';

/// 打开全屏播放器时，进度桥不允许被"提前宣布已经全屏"。
///
/// HeroController 每次 push 都会把目标路由临时 offstage 一帧去量 Hero 位置，
/// 这期间 `ModalRoute` 的动画代理被换成 `kAlwaysCompleteAnimation`
/// （value 恒为 1.0）。如果进度桥把这一帧的 1.0 当真写进
/// [playerRouteProgress]，播放器正文的 morph 会瞬间跳到全屏态再被拉回，
/// 展开途中闪一下。进度必须等路由真实动画代理回来再同步。
void main() {
  tearDown(() {
    playerRouteProgress.value = 0;
    playerRouteDismissLocked = false;
  });

  const shell = Color(0xFFB8D4FF);

  testWidgets(
    'route progress bridge synchronizes after an offstage first frame',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: const Scaffold(body: ColoredBox(color: shell)),
        ),
      );
      await tester.pump();

      unawaited(navigatorKey.currentState!.push(_PlayerLikeRoute()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      expect(playerRouteProgress.value, 1.0);
      expect(tester.takeException(), isNull);
    },
  );

  test('根壳层不跟随播放器进度移动或淡出 Tab 栏', () {
    // Tab 栏曾在进度最后 8% 里被上移并淡出：220ms 的转场只留约两帧给这段，
    // 看起来就是顶部 Tab 栏「唰」地闪一下消失。主壳不能用播放器进度驱动
    // 顶栏的位移或透明度，展开/收拢交给播放器路由自己。
    final source = File(
      'lib/features/home/presentation/main_scaffold.dart',
    ).readAsStringSync();
    expect(
      source,
      isNot(contains('playerRouteProgress')),
      reason: '主壳仍在监听播放器进度',
    );
    expect(
      source,
      isNot(contains('chromeOpacity')),
      reason: '主壳仍在按进度淡出 chrome',
    );
    expect(source, isNot(contains('tabPush')), reason: '主壳仍在按进度上移 Tab 栏');
  });
}

/// 复刻 app_router 里的播放器路由：透明、不 snapshot、220ms。
/// 正文换成纯色块——这一帧的问题出在进度回写，与播放器内容无关。
class _PlayerLikeRoute extends PageRoute<void> {
  _PlayerLikeRoute() : super(settings: const RouteSettings(name: '/player'));

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  bool get allowSnapshotting => false;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return const ColoredBox(color: Color(0xFF20242A));
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return PlayerRouteProgressBridge(animation: curved, child: child);
  }
}
