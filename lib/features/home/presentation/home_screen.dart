import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../l10n/app_strings.dart';
import '../../../core/widgets/pressable.dart';
import '../../../core/widgets/frosted_tab_header.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../core/widgets/sleep_timer_sheet.dart';
import '../../download/presentation/download_provider.dart';
import '../../player/presentation/player_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import 'home_hero_card.dart';
import 'home_quick_provider.dart';
import '../../../core/widgets/koyze_sheet.dart';
import '../../../core/widgets/fx_switch.dart';
import '../../../core/motion/list_entrance.dart';
import '../../../core/widgets/origo_chrome.dart';

/// 首页：搜索入口 + 可切换的歌单大卡片 + 快捷功能。
/// 竖屏单列、大屏居中并自适应列数，底部导航由 MainScaffold 提供。
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quickSettings = ref.watch(homeQuickSettingsProvider);
    final quickIds = [
      for (final id in quickSettings.order)
        if (quickSettings.enabled.contains(id)) id,
    ];

    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // 搜索页的键盘不应改变下层首页的布局或搜索条的收拢落点。
        resizeToAvoidBottomInset: false,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final isWide = width >= 720;
            final isLandscapeShell = RootShellLayout.usesSideNavigationOf(
              context,
            );
            final isUltraWide = isUltraWideCockpitOf(context);
            final contentWidth = isLandscapeShell
                ? min(width, isUltraWide ? 1520.0 : 1140.0)
                : shellContentWidth(width);
            // 横屏手机与平板/桌面宽屏统一启用左右双栏看板：左主卡 + 右搜索与快捷方式，
            // 竖屏窄窗（含 420×3000 内容高度契约测试）保持原有纵向排布。
            final isLandscape =
                (isLandscapeShell && width >= 500) ||
                (width > height * 1.12 && width >= 520);
            final headerExtent = isLandscapeShell
                ? 0.0
                : FrostedTabHeader.extent(context);
            final obscured = RootShellLayout.obscuredBottomOf(context);

            return Stack(
              children: [
                Positioned.fill(
                  child: OrigoAmbientBackdrop(
                    leadingColor: AppColors.accentOf(context),
                    trailingColor: Theme.of(context).colorScheme.secondary,
                    child: const SizedBox.expand(),
                  ),
                ),
                if (isLandscape)
                  _buildLandscapeBody(
                    context,
                    ref,
                    contentWidth: contentWidth,
                    headerExtent: headerExtent,
                    obscuredBottom: obscured,
                    quickIds: quickIds,
                    isUltraWide: isUltraWide,
                  )
                else
                  _buildPortraitBody(
                    context,
                    ref,
                    contentWidth: contentWidth,
                    headerExtent: headerExtent,
                    obscuredBottom: obscured,
                    isWide: isWide,
                    columns: isWide ? 4 : 2,
                    quickIds: quickIds,
                  ),
                // 竖屏和侧栏都只发布标题：顶栏由根壳层渲染，页面自己不画，
                // 这样切 tab 时栏不会跟着页面横移。
                RootHeaderPublisher(
                  index: 0,
                  title: 'Koyze',
                  actions: [
                    FrostedHeaderButton(
                      icon: Icons.tune_rounded,
                      label: S.of(context).heroCardActionShort,
                      semanticLabel: S.of(context).heroCardSettingsAction,
                      onTap: () => _showHeroCardSettings(context),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Portrait: search, hero stage, shortcut grid, all in one scroll column.
  Widget _buildPortraitBody(
    BuildContext context,
    WidgetRef ref, {
    required double contentWidth,
    required double headerExtent,
    required double obscuredBottom,
    required bool isWide,
    required int columns,
    required List<String> quickIds,
  }) {
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          isWide ? 0 : 16,
          headerExtent == 0 ? 24 : headerExtent + 12,
          isWide ? 0 : 16,
          28 + obscuredBottom,
        ),
        child: SizedBox(
          width: contentWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListEntrance(index: 0, child: _buildSearchBar(context)),
              const SizedBox(height: 20),
              const ListEntrance(index: 1, child: HomeHeroCard()),
              const SizedBox(height: 24),
              ListEntrance(
                index: 2,
                child: _buildQuickSectionTitle(
                  context,
                  S.of(context).shortcuts,
                ),
              ),
              const SizedBox(height: 12),
              _buildQuickGrid(context, ref, columns, quickIds),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  /// Landscape: hero on the left, search plus shortcuts on the right. The hero
  /// fills the row height instead of pinning 218 points, and the shortcut list
  /// scrolls on its own so the page itself never scrolls.
  Widget _buildLandscapeBody(
    BuildContext context,
    WidgetRef ref, {
    required double contentWidth,
    required double headerExtent,
    required double obscuredBottom,
    required List<String> quickIds,
    bool isUltraWide = false,
  }) {
    final screenH = MediaQuery.sizeOf(context).height;
    final tightCockpit = isUltraWide && screenH < 540;
    final top = headerExtent == 0
        ? landscapeFramelessTopInset(context)
        : headerExtent + 8;
    final bottomPad =
        (tightCockpit ? 10.0 : landscapeFramelessBottomGap(context)) +
        obscuredBottom;
    final horizontalPad = contentWidth >= 1100
        ? 24.0
        : (contentWidth >= 900 ? 20.0 : 16.0);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          horizontalPad,
          top,
          horizontalPad,
          bottomPad,
        ),
        child: LayoutBuilder(
          builder: (context, outer) {
            final spacious = outer.maxHeight >= 460;
            final largeCockpit =
                isUltraWide && contentWidth >= 1200 && outer.maxHeight >= 520;
            // 手机/车机矮横屏紧贴视口高度；平板/桌面高横屏给到 520pt 舒展高度；
            // 1.0x 原生 1920×720 车机屏舒展至最高 590pt，与底部悬浮迷你条精确衔接。
            final rowHeight = min(
              outer.maxHeight,
              largeCockpit
                  ? 590.0
                  : (spacious
                        ? 520.0
                        : (screenH * (isUltraWide ? 0.86 : 0.80)).clamp(
                            240.0,
                            430.0,
                          )),
            );
            return SizedBox(
              width: contentWidth,
              height: rowHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: isUltraWide ? 4 : 5,
                    child: const ListEntrance(
                      index: 0,
                      child: HomeHeroCard(height: null),
                    ),
                  ),
                  SizedBox(width: spacious ? 22 : 16),
                  Expanded(
                    flex: isUltraWide ? 7 : 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListEntrance(
                          index: 0,
                          child: Row(
                            children: [
                              Expanded(child: _buildSearchBar(context)),
                              const SizedBox(width: 10),
                              FrostedHeaderButton(
                                icon: Icons.tune_rounded,
                                label: S.of(context).heroCardActionShort,
                                semanticLabel:
                                    S.of(context).heroCardSettingsAction,
                                onTap: () => _showHeroCardSettings(context),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          height: spacious ? 18 : (tightCockpit ? 10 : 12),
                        ),
                        ListEntrance(
                          index: 1,
                          child: _buildQuickSectionTitle(
                            context,
                            S.of(context).shortcuts,
                          ),
                        ),
                        SizedBox(height: spacious ? 10 : 8),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final dense = !spacious;
                              final spacing = dense ? 10.0 : 12.0;
                              const bottomFade = 14.0;
                              final columns = isUltraWide
                                  ? (box.maxWidth >= 760 && quickIds.length >= 7
                                        ? 4
                                        : (box.maxWidth >= 420 ? 3 : 2))
                                  : (box.maxWidth >= 500 ? 3 : 2);
                              final rows = (quickIds.length / columns).ceil();
                              final minTileHeight = dense ? 48.0 : 60.0;
                              final minGridHeight =
                                  rows * minTileHeight + (rows - 1) * spacing;
                              final needsScroll = minGridHeight > box.maxHeight;
                              final fadePad = needsScroll ? bottomFade : 0.0;
                              final tileHeight =
                                  ((box.maxHeight -
                                              fadePad -
                                              (rows - 1) * spacing) /
                                          rows)
                                      .clamp(
                                        minTileHeight,
                                        dense
                                            ? (isUltraWide ? 96.0 : 74.0)
                                            : (largeCockpit ? 244.0 : 120.0),
                                      );
                              final grid = _buildQuickGrid(
                                context,
                                ref,
                                columns,
                                quickIds,
                                dense: dense,
                                tileHeight: tileHeight,
                              );
                              if (!needsScroll) {
                                return grid;
                              }
                              return ShaderMask(
                                shaderCallback: (rect) => const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white,
                                    Colors.white,
                                    Colors.transparent,
                                  ],
                                  stops: [0, 0.9, 1],
                                ).createShader(rect),
                                blendMode: BlendMode.dstIn,
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.only(
                                    bottom: bottomFade,
                                  ),
                                  child: grid,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    // mutedText 在白玻璃上只有 2.5:1，15pt 的占位符读起来发灰；
    // 提到 secondaryText，和卡片副标题用同一档。
    final hint = AppColors.secondaryText(context);
    final label = S.of(context).searchSongsHint;
    return Pressable(
      borderRadius: BorderRadius.circular(18),
      semanticLabel: label,
      captureExpandRect: true,
      onTap: () => context.push('/search?entry=home'),
      child: OrigoChromeSurface(
        borderRadius: BorderRadius.circular(18),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        accent: AppColors.accentOf(context),
        // 背后是整页的纯色底，模糊前后一模一样；省掉这次全屏采样。
        // 用 solidBehind 而不是只写 backdrop: false——后者只在虚化关着时
        // 才省，虚化开着（出厂就是开的）照样会为一片纯色抓一次背景。
        backdrop: false,
        solidBehind: true,
        child: Row(
          children: [
            Icon(Icons.search_rounded, color: hint, size: 21),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: hint,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -0.1,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.arrow_forward_rounded, color: hint, size: 17),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickSectionTitle(BuildContext context, String title) {
    // Section label, not a second page title: smaller, tracked out, muted.
    final titleStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.2,
      color: AppColors.secondaryText(context),
    );
    return Row(
      children: [
        Text(title, style: titleStyle),
        const Spacer(),
        Pressable(
          semanticLabel: S.of(context).shortcutSettings,
          onTap: () => _showQuickSettings(context),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: SizedBox(
              width: 16,
              height: 16,
              child: CustomPaint(
                painter: _QuickEditPenPainter(
                  color: AppColors.secondaryText(context),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickGrid(
    BuildContext context,
    WidgetRef ref,
    int columns,
    List<String> quickIds, {
    bool dense = false,
    double? tileHeight,
  }) {
    final entries = [
      for (final id in quickIds)
        homeQuickFeatures.firstWhere((entry) => entry.id == id),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // 卡间留白比卡内更松：卡小了之后如果间隔还贴着 10，四行会读成
        // 一张被切开的表，而不是八张独立的卡。
        final spacing = dense ? 10.0 : 12.0;
        final tileWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var index = 0; index < entries.length; index++)
              SizedBox(
                width: tileWidth,
                child: ListEntrance(
                  key: ValueKey('quick-${entries[index].id}'),
                  index: index,
                  child: _QuickEntryCard(
                    entry: entries[index],
                    dense: dense,
                    tileHeight: tileHeight,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _sheetHeader(
    BuildContext context, {
    required String title,
    required String closeLabel,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KoyzeSheetTitle(
          title: title,
          closeTooltip: closeLabel,
          onClose: () => Navigator.pop(context),
        ),
      ],
    );
  }

  void _showHeroCardSettings(BuildContext context) {
    final maxHeight = koyzeSheetMaxHeight(context);
    showKoyzeSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sheetHeader(
                context,
                title: S.of(context).heroCardSettings,
                closeLabel: S.of(context).closeHeroCardSettings,
              ),
              const HomeHeroCardSettings(),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  void _showQuickSettings(BuildContext context) {
    final maxHeight = koyzeSheetMaxHeight(context);
    showKoyzeSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final settings = ref.watch(homeQuickSettingsProvider);
          final enabled = settings.enabled;
          final notifier = ref.read(homeQuickSettingsProvider.notifier);
          final order = settings.order;
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _sheetHeader(
                  context,
                  title: S.of(context).shortcutSettings,
                  closeLabel: S.of(context).closeShortcutSettings,
                ),
                Flexible(
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    itemCount: order.length,
                    onReorderItem: notifier.reorder,
                    itemBuilder: (context, index) {
                      final feature = homeQuickFeatures.firstWhere(
                        (item) => item.id == order[index],
                      );
                      final active = enabled.contains(feature.id);
                      return ListTile(
                        key: ValueKey(feature.id),
                        leading: Icon(
                          feature.icon,
                          color: AppColors.accentOf(context),
                        ),
                        title: Text(
                          S.of(context).quickTitle(feature.id),
                          style: TextStyle(
                            color: active
                                ? AppColors.onScaffold(context)
                                : AppColors.mutedText(context),
                          ),
                        ),
                        subtitle: Text(
                          S.of(context).quickSubtitle(feature.id),
                          style: TextStyle(
                            color: AppColors.mutedText(context),
                            fontSize: 12,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FxSwitch(
                              value: active,
                              onChanged: (value) =>
                                  notifier.setEnabled(feature.id, value),
                            ),
                            ReorderableDragStartListener(
                              index: index,
                              child: Icon(
                                Icons.drag_handle_rounded,
                                color: AppColors.mutedText(context),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 快捷功能特殊交互。
class _QuickEntryCard extends ConsumerWidget {
  final HomeQuickFeature entry;

  /// Landscape has roughly 190 points for the whole list; dropping the
  /// caption fits four tiles instead of two and a half.
  final bool dense;

  /// 覆盖默认行高。平板横屏的右栏放得下更高的卡，撑满后与左侧 hero 齐底。
  final double? tileHeight;

  const _QuickEntryCard({
    required this.entry,
    this.dense = false,
    this.tileHeight,
  });

  void _toggleTheme(WidgetRef ref) {
    final current = ref.read(themeModeProvider);
    final next = current == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    ref.read(themeModeProvider.notifier).setThemeMode(next);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 启用各入口自带的语义柔和色徽章（与歌单页预设卡片色彩语言一致），
    // 让 2×4 快捷网格一眼可辨，不再整排同色难以定位。
    final color = entry.color;
    final isPageEntry = entry.action == null && entry.route.isNotEmpty;
    return Pressable(
      borderRadius: BorderRadius.circular(18),
      captureExpandRect: isPageEntry,
      onTap: () {
        switch (entry.action) {
          case HomeQuickAction.sleepTimer:
            showSleepTimerSheet(context, ref);
          case HomeQuickAction.themeToggle:
            _toggleTheme(ref);
          case null:
            if (entry.route == 'localPlaylist' ||
                entry.route == 'favoritesPlaylist' ||
                entry.route == 'recentPlaylist') {
              context.pushNamed(
                'playlistDetail',
                pathParameters: {
                  'playlistId': switch (entry.route) {
                    'localPlaylist' => 'local',
                    'favoritesPlaylist' => 'favorites',
                    _ => 'recent',
                  },
                },
              );
            } else {
              context.push(entry.route);
            }
        }
      },
      child: _buildCardBody(context, ref, color),
    );
  }

  /// 下载中任务数（只有下载入口的卡用得到，其它入口返回 0）。
  int _activeDownloadCount(WidgetRef ref) {
    if (!entry.route.contains('download')) return 0;
    return ref.watch(downloadCountProvider);
  }

  Widget _buildCardBody(BuildContext context, WidgetRef ref, Color color) {
    // The whole tile is tappable, so the trailing arrow only stole width from
    // the label — at 2 columns it was the reason "Local music" clipped.
    //
    // Height is fixed rather than content-driven: the tiles live in a Wrap, so
    // a two-line caption on one card would otherwise make its whole run taller
    // and leave the neighbours floating against different baselines.
    // 图标在卡内垂直居中，上下留白天然等于 (height - iconExtent) / 2，也
    // 就是卡片的内容区高度——内容区正好等于图标，所以"把图标放大"和"把留白
    // 压小"是同一件事。常规卡 68 高配 52 图标，留白 8（原来 34/17）；横屏
    // 紧凑档 52 高配 40 图标，留白 6。
    // 卡高与图标一起再收一档：62/46 的时候图标占掉卡高 74%，卡面上几乎
    // 没有留白，八张摞起来是一堵方格墙。56/36 让上下各留 10（原来 8），
    // 卡间也从 10 拉到 12——要的呼吸感是「留白变多」，不是「整块变小」，
    // 所以卡压 6、图标压 10，留白反而涨了。
    final height = tileHeight ?? (dense ? 46.0 : 56.0);
    // 1.0x 1920×720 等高宽屏下快捷卡可自然撑高至 120–244pt：切为座舱竖排布局
    // （左上大图标徽章 + 左下大号标题与实时状态），让快捷卡底缘与左侧主卡精确齐平。
    if (!dense && height >= 120) {
      final badgeExtent = (height * 0.30).clamp(44.0, 56.0).toDouble();
      return SizedBox(
        height: height,
        child: OrigoChromeSurface(
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.all(18),
          backdrop: false,
          solidBehind: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: badgeExtent,
                    height: badgeExtent,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(badgeExtent * 0.30),
                      border: Border.all(color: color.withValues(alpha: 0.22)),
                    ),
                    child: Icon(
                      entry.icon,
                      color: color,
                      size: badgeExtent * 0.52,
                    ),
                  ),
                  if (_activeDownloadCount(ref) case final count when count > 0)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: _StatusDot(count: count, color: color),
                    ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    S.of(context).quickTitle(entry.id),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      height: 1.18,
                      letterSpacing: -0.25,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                  const SizedBox(height: 5),
                  _QuickStatusSubtitle(entry: entry, fontSize: 13),
                ],
              ),
            ],
          ),
        ),
      );
    }
    // 图标固定占卡高 2/3，剩下三分之一平分给上下留白。写死数值的话，
    // 横屏那列是按可用高度撑开的（52~78 都可能），同一个 36 在矮卡里顶边、
    // 在高卡里又会浮在中间。
    final iconExtent = (height * 0.66).clamp(30.0, 46.0).toDouble();
    final inset = (height - iconExtent) / 2;
    return SizedBox(
      height: height,
      child: OrigoChromeSurface(
        borderRadius: BorderRadius.circular(18),
        padding: EdgeInsets.all(inset),
        // 一屏十张快捷卡，每张都在同一块纯色底上抓一次背景，却看不出差别。
        // 改成实色混合同一个底色，八次全屏采样直接省掉。
        backdrop: false,
        solidBehind: true,
        child: Row(
          children: [
            // 图标块 + 可选的状态角标（下载任务进行中）。
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: iconExtent,
                  height: iconExtent,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(iconExtent * 0.29),
                    border: Border.all(color: color.withValues(alpha: 0.20)),
                  ),
                  child: Icon(entry.icon, color: color, size: iconExtent * 0.5),
                ),
                if (_activeDownloadCount(ref) case final count when count > 0)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: _StatusDot(count: count, color: color),
                  ),
              ],
            ),
            SizedBox(width: dense ? 9 : 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    S.of(context).quickTitle(entry.id),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: dense ? 13.5 : 14.5,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                      letterSpacing: -0.2,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                  if (!dense) ...[
                    const SizedBox(height: 3.5),
                    // One line: the caption is short enough to sit under the
                    // title without wrapping; a second line only stretched the
                    // card taller against its neighbours.
                    //
                    // 这一行不再是常量：睡眠定时开着就报倒计时、主题卡报当前
                    // 模式、下载卡报进行中的任务数。八张结构一模一样的卡里，
                    // 只有这几张会「说话」，扫一眼就能看出哪个功能是活的。
                    _QuickStatusSubtitle(entry: entry),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 16pt 实心圆角铅笔，笔画体量贴近顶栏 [FrostedHeaderButton] 的 tune 图标。
/// 高度锁在标题字号内，避免撑高「快捷功能」这一行。
class _QuickEditPenPainter extends CustomPainter {
  const _QuickEditPenPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.scale(side / 24, side / 24);

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final pencil = Path()..fillType = PathFillType.evenOdd;
    pencil.moveTo(3.6, 21.0);
    pencil.lineTo(4.0, 14.6);
    pencil.lineTo(14.8, 3.8);
    pencil.cubicTo(15.55, 3.05, 16.75, 3.05, 17.5, 3.8);
    pencil.lineTo(20.2, 6.5);
    pencil.cubicTo(20.95, 7.25, 20.95, 8.45, 20.2, 9.2);
    pencil.lineTo(9.4, 20.0);
    pencil.close();
    // 笔尖三角缺口，16pt 下也能看出是笔而不是楔块。
    pencil.moveTo(5.2, 19.15);
    pencil.lineTo(5.45, 16.2);
    pencil.lineTo(7.85, 18.85);
    pencil.close();
    // 笔杆箍：对角开一条缝，体量接近 tune 滑块的圆角横档。
    pencil.moveTo(13.55, 6.35);
    pencil.lineTo(17.65, 10.45);
    pencil.lineTo(16.35, 11.75);
    pencil.lineTo(12.25, 7.65);
    pencil.close();
    canvas.drawPath(pencil, fill);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _QuickEditPenPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 快捷卡副标题：默认是静态说明，状态类卡片改成实时状态。
class _QuickStatusSubtitle extends ConsumerWidget {
  const _QuickStatusSubtitle({required this.entry, this.fontSize = 11.5});

  final HomeQuickFeature entry;
  final double fontSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.16,
      letterSpacing: 0,
      color: AppColors.secondaryText(context),
    );
    Widget text(String value) => Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );

    final s = S.of(context);
    switch (entry.action) {
      case HomeQuickAction.sleepTimer:
        final state = ref.watch(sleepTimerProvider);
        if (state is! SleepTimerIdle) {
          return _SleepCountdown(state: state, style: style);
        }
      case HomeQuickAction.themeToggle:
        final mode = ref.watch(themeModeProvider);
        return text(switch (mode) {
          ThemeMode.dark => s.darkMode,
          ThemeMode.light => s.lightMode,
          ThemeMode.system => s.followSystem,
        });
      case null:
        if (entry.route.contains('download')) {
          final count = ref.watch(downloadCountProvider);
          if (count > 0) return text('${s.downloads} · $count');
        }
    }
    return text(s.quickSubtitle(entry.id));
  }
}

/// 睡眠定时的倒计时：30 秒刷新一次就够了（文案精确到分）。
class _SleepCountdown extends StatefulWidget {
  const _SleepCountdown({required this.state, required this.style});

  final SleepTimerState state;
  final TextStyle style;

  @override
  State<_SleepCountdown> createState() => _SleepCountdownState();
}

class _SleepCountdownState extends State<_SleepCountdown> {
  Timer? _ticker;

  void _syncTimer() {
    if (widget.state is SleepTimerRunning) {
      _ticker ??= Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _SleepCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.runtimeType != widget.state.runtimeType) {
      _syncTimer();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      sleepTimerSubtitle(
        widget.state,
        locale: Localizations.localeOf(context),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    );
  }
}

/// 图标右上角的小角标：一个实心圆点 + 数字。
class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.count, required this.color});

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: Theme.of(context).scaffoldBackgroundColor,
          width: 1.2,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 9 ? '9+' : '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          height: 1.0,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
