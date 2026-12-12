import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/player_route_progress.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../core/widgets/origo_chrome.dart';
import '../../../core/theme/app_tokens.dart';
import '../../car_mode/presentation/car_mode_provider.dart';
import '../../../router/app_router.dart';
import '../../settings/presentation/settings_provider.dart';
import 'main_scaffold.dart';

/// Below this long-side / short-side ratio, the landscape player takes the
/// whole window and the side rail steps aside.
const double fullscreenPlayerSideRailAspectRatio = 2.5;

/// 侧栏卡片相对这一列的左右留白。
///
/// 左边 14 / 右边 20：卡片的投影 blur 22、往下偏 8，两侧都要有地方让它
/// 衰减完。左边原来是 8，卡片贴着窗口左缘，横屏看过去整排 tab 像被挤在
/// 边上；右边 20 是上一次为了不让投影被右侧面板切断才调宽的。
const double _railLeadingInset = 14;
const double _railTrailingInset = 20;

const double _railBottomGap = 8;

/// Longer side divided by the shorter side. Orientation does not matter.
double screenAspectRatio(Size size) {
  final width = size.width.abs();
  final height = size.height.abs();
  final shortSide = width < height ? width : height;
  if (shortSide == 0) return 1;
  final longSide = width > height ? width : height;
  return longSide / shortSide;
}

/// The fullscreen player covers the rail only on screens narrower than
/// [fullscreenPlayerSideRailAspectRatio]. Wider landscape windows keep it.
bool showIndependentSideRail({
  required bool side,
  required bool playerOpen,
  required double aspectRatio,
}) {
  return sideRailShownFraction(
        side: side,
        aspectRatio: aspectRatio,
        playerProgress: playerOpen &&
                aspectRatio < fullscreenPlayerSideRailAspectRatio
            ? 1
            : 0,
      ) >
      0;
}

/// How much of the side rail stays visible while the fullscreen player moves.
///
/// Narrow landscape follows [playerProgress] (1 = rail gone) so the rail
/// steps aside with the transition instead of popping. Wide windows keep it.
double sideRailShownFraction({
  required bool side,
  required double aspectRatio,
  required double playerProgress,
}) {
  if (!side) return 0;
  if (aspectRatio >= fullscreenPlayerSideRailAspectRatio) return 1;
  final progress = playerProgress.isFinite
      ? playerProgress.clamp(0.0, 1.0)
      : 0.0;
  return 1 - progress;
}

/// Keeps the side rail outside the app navigator.
///
/// Subpages, sheets, dialogs, and their transitions are all painted by that
/// navigator, so they stay in the right pane and cannot cover the rail.
class IndependentSideRail extends ConsumerStatefulWidget {
  const IndependentSideRail({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<IndependentSideRail> createState() =>
      _IndependentSideRailState();
}

class _IndependentSideRailState extends ConsumerState<IndependentSideRail> {
  String _path = '/';
  bool _playerOpen = false;
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    appRouter.routerDelegate.addListener(_onRoute);
    _listening = true;
    _path = _currentPath();
    _playerOpen = routerHasFullscreenPlayer();
  }

  @override
  void dispose() {
    if (_listening) appRouter.routerDelegate.removeListener(_onRoute);
    super.dispose();
  }

  String _currentPath() {
    return currentRouterUri().path;
  }

  /// The router notifies while it is still building. Refreshing the rail in
  /// that moment marks an ancestor dirty and takes down the page.
  void _onRoute() {
    final path = _currentPath();
    final playerOpen = routerHasFullscreenPlayer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (_path == path && _playerOpen == playerOpen)) return;
      setState(() {
        _path = path;
        _playerOpen = playerOpen;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final brightness = Theme.of(context).brightness;
    ref.watch(themeModeProvider);
    final side = shouldUseSideNavigation(
      size: media.size,
      orientation: media.orientation,
      platform: defaultTargetPlatform,
      isWeb: kIsWeb,
      forceLandscape: ref.watch(landscapeShellProvider),
    );
    final leadingInset = media.padding.left > media.viewPadding.left
        ? media.padding.left
        : media.viewPadding.left;
    final topInset = media.padding.top > media.viewPadding.top
        ? media.padding.top
        : media.viewPadding.top;
    final bottomInset = media.padding.bottom > media.viewPadding.bottom
        ? media.padding.bottom
        : media.viewPadding.bottom;
    final aspect = screenAspectRatio(media.size);
    final isUltraWideCockpit =
        side &&
        media.size.width > media.size.height &&
        aspect >= 2.35 &&
        media.size.height >= 300;
    final followsPlayer =
        side && aspect < fullscreenPlayerSideRailAspectRatio;
    if (!followsPlayer) {
      return _buildFrame(
        context,
        media: media,
        side: side,
        isUltraWideCockpit: isUltraWideCockpit,
        fraction: side ? 1 : 0,
        leadingInset: leadingInset,
        topInset: topInset,
        bottomInset: bottomInset,
        brightness: brightness,
      );
    }
    return ListenableBuilder(
      listenable: playerRouteProgress,
      builder: (context, _) {
        return _buildFrame(
          context,
          media: media,
          side: side,
          isUltraWideCockpit: isUltraWideCockpit,
          fraction: sideRailShownFraction(
            side: true,
            aspectRatio: aspect,
            playerProgress: playerRouteProgress.value,
          ),
          leadingInset: leadingInset,
          topInset: topInset,
          bottomInset: bottomInset,
          brightness: brightness,
        );
      },
    );
  }

  Widget _buildFrame(
    BuildContext context, {
    required MediaQueryData media,
    required bool side,
    required bool isUltraWideCockpit,
    required double fraction,
    required double leadingInset,
    required double topInset,
    required double bottomInset,
    required Brightness brightness,
  }) {
    final fullRail = side
        ? leadingInset + sideRailContentWidth(media.size.width)
        : 0.0;
    final rawRail = fullRail * fraction;
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    // 收到最后不到半像素时直接落位，避免亚像素来回取整把界面抖一下。
    final railWidth = rawRail <= pixel
        ? 0.0
        : (fullRail - rawRail) <= pixel
        ? fullRail
        : rawRail;
    final showRail = railWidth > 0;
    final contentWidth = (media.size.width - railWidth).clamp(
      0.0,
      media.size.width,
    );
    // 栏在时左安全区算在栏里；栏让开后安全区要交还给内容。
    // 两边按同一进度过渡，结束时不会突然多出一条刘海内边距。
    final paddingLeft = side
        ? media.padding.left * (1 - fraction)
        : media.padding.left;
    final viewPaddingLeft = side
        ? media.viewPadding.left * (1 - fraction)
        : media.viewPadding.left;

    // 栏这一列在页面导航器之外，底下没有任何东西——不铺色就是窗口默认的
    // 黑，浅色主题下白卡片会被套一圈黑框，连状态栏那一段也是黑的。
    // 铺页面底色，栏才像是浮在同一张纸上。
    final backdrop = Theme.of(context).scaffoldBackgroundColor;

        final railLeading = leadingInset +
            (media.size.width >= 1500 ? 22.0 : _railLeadingInset);
        final railTrailing =
            media.size.width >= 1500 ? 22.0 : _railTrailingInset;
        final railTop = landscapeTopBreathingGap(
          viewportHeight: media.size.height,
          systemTopInset: topInset,
        );
        final railBottom =
            bottomInset +
            (media.size.height >= 540 ? 20.0 : _railBottomGap);
        final injectFramelessTop = side && topInset <= 4;
        final effectiveTopPadding = injectFramelessTop
            ? railTop
            : media.padding.top;
        final effectiveTopViewPadding = injectFramelessTop
            ? railTop
            : media.viewPadding.top;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          key: const ValueKey('side-rail'),
          width: railWidth,
          child: ColoredBox(
            color: backdrop,
            // 宽度跟着播放器进度收，但栏内容保持原宽并往左滑出，避免文字被挤扁。
            child: showRail
              ? ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: fullRail,
                    maxWidth: fullRail,
                    child: Transform.translate(
                      offset: Offset(-fullRail * (1 - fraction), 0),
                      child: _RailOverlay(
                        key: ValueKey(brightness),
                        child: Padding(
                          // Floating card, not a docked panel. An inset on
                          // every side keeps the rail reading as one object
                          // above the page — in landscape and on desktop.
                          //
                          // 右侧留得比左侧宽：卡片投影 blur 22、下偏 8，往右
                          // 铺出去二十来点，而这一列到此为止——右边紧挨着的
                          // 内容面板会盖掉溢出的部分，投影就在一条竖线上被
                          // 齐齐切断。右侧留 20 让投影自然衰减完，切点落在
                          // 几乎透明的地方，接缝就看不见了。
                          //
                          // 左侧原来只有 8，卡片贴着窗口左缘，选中的那颗 tab
                          // 药丸看着像被挤在边上；挪到 14，卡片往右一点点，
                          // 左边也有地方放投影（原来 8 点连 blur 22 的一半都
                          // 不到）。
                          padding: EdgeInsets.fromLTRB(
                            railLeading,
                            railTop,
                            railTrailing,
                            railBottom,
                          ),
                          child: OrigoChromeSurface(
                            borderRadius: BorderRadius.circular(24),
                            style: AppGlassStyle.bar,
                            emphasized: true,
                            // 这里不能用玻璃，必须实色。
                            //
                            // BackdropFilter 采样的是"自己下面压着的东西"。
                            // 侧栏是 Row 的左列，页面在右列——侧栏底下什么
                            // 都没有，于是采样结果是一层黑：浅色下白 76%
                            // 叠黑 = 中灰 (193,193,193)，深色下几乎纯黑。
                            // 表现就是"背景像一块死板的灰片，跟页面无关"。
                            //
                            // blur 0 走实色分支：浅色白、深色比页面亮一档，
                            // 配合 0.8px 亮边和投影，浮起关系才是对的。
                            blur: 0,
                            child: Material(
                              type: MaterialType.transparency,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: ListenableBuilder(
                                  // 和竖屏顶栏用同一个「视觉当前页」：页面一
                                  // 滑进来，侧栏的高亮与该页的动作就跟着到位，
                                  // 不用等路由补完。
                                  listenable: rootHeaderBranchIndex,
                                  builder: (context, _) {
                                    return RootSideNav(
                                      selectedIndex: rootHeaderBranchIndex.value,
                                      headers: rootHeaderController,
                                      currentPath: _path,
                                      onTap: selectRootBranch,
                                      onOpenSync: () {
                                        if (!routerMatchIs('/sync')) {
                                          unawaited(appRouter.push('/sync'));
                                        }
                                      },
                                      onPushLocation: (location) {
                                        if (!routerMatchIs(location)) {
                                          unawaited(appRouter.push(location));
                                        }
                                      },
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
          ),
        ),
        Expanded(
          key: const ValueKey('side-content'),
          child: UltraWideCockpitScope(
            isUltraWide: isUltraWideCockpit,
            hasInjectedTopInset: injectFramelessTop,
            child: MediaQuery(
              data: media.copyWith(
                size: Size(contentWidth, media.size.height),
                padding: media.padding.copyWith(
                  left: paddingLeft,
                  top: effectiveTopPadding,
                ),
                viewPadding: media.viewPadding.copyWith(
                  left: viewPaddingLeft,
                  top: effectiveTopViewPadding,
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
      ],
    );
  }
}

/// Gives the rail its own overlay so tooltips work without joining the
/// page navigator.
class _RailOverlay extends StatefulWidget {
  const _RailOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<_RailOverlay> createState() => _RailOverlayState();
}

class _RailOverlayState extends State<_RailOverlay> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (context) => widget.child,
  );

  @override
  void didUpdateWidget(covariant _RailOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  void dispose() {
    _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}
