import 'dart:async';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../l10n/app_strings.dart';
import '../../../core/music_source/platform/music_platform.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/adaptive_song_list.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../../core/widgets/card_play_button.dart';
import '../../../core/widgets/favorite_button.dart';
import '../../../core/widgets/frosted_tab_header.dart';
import '../../../core/widgets/root_shell_layout.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/platform_icon.dart';
import '../../../core/widgets/song_artwork.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/pressable.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import 'leaderboard_provider.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/glass_config.dart';
import '../../../core/theme/platform_colors.dart';
import 'leaderboard_settings_screen.dart';
import '../../../core/logging/app_log.dart';

/// 「其他榜单」紧凑行的卡片高度：50 封面 + 上下各留 10。
///
/// 主卡区副卡已改为方形（边长随半宽走，见 [_HeroChartArea]），不再与
/// 紧凑行共用这个高度；紧凑行保持原样，一页里除主卡区外仍是同一档。
const double kSecondaryChartHeight = 70;

/// 榜单页：按已保存的布局展示各平台，支持隐藏平台和榜单。
///
/// 每个平台段的主卡区固定取这一段排在最前的三个榜：第一个当 boss 大卡，
/// 后面两个当并排的方形副卡（边长随半宽，高度跟宽度走）。不按榜名匹配
/// ——有的平台没有「热歌榜」，或名字完全不同（例如汽水的官方榜），按名
/// 字找会让主卡区缺行。顺序沿用平台配置/用户排好的布局顺序，第一个榜就
/// 是这一页最该被点的那一个。
class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key, this.standalone = false});

  final bool standalone;

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen> {
  /// 当前选中的平台。
  ///
  /// 曾经可空，`null` 代表「全部」并额外渲染一颗同名胶囊。那颗胶囊去掉后
  /// 筛选变成了四选一的单选：没有「不筛选」这个状态，进页面必然停在一个
  /// 平台上。空值仍保留，仅表示「还没初始化」——首帧的真实平台列表还没
  /// 算出来，由 [_resolvePlatformFilter] 落成第一个平台。
  String? _platformFilter;

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(leaderboardCategoriesProvider);
    final layout = ref.watch(leaderboardLayoutProvider);
    final names = ref.watch(platformDisplayNamesProvider);
    final icons = ref.watch(platformIconsProvider);
    final fullNames = ref.watch(platformFullNamesProvider);

    // 按布局过滤出可见/隐藏
    final categoryByKey = <String, LeaderboardCategory>{};
    final activePlatforms = <String?>{};
    for (final category
        in categoriesAsync.valueOrNull ?? const <LeaderboardCategory>[]) {
      categoryByKey['category:${category.id}'] = category;
      activePlatforms.add(category.platform);
    }

    final s = S.of(context);
    // 侧栏壳层与独立宽屏路由都走双栏版式；后者虽没有侧栏，页面本身
    // 已经拿到了完整宽度（shellContentWidth 上限 900），仍按竖屏单列
    // 渲染会把主卡区撑得过大。
    final wideViewport = MediaQuery.sizeOf(context).width >= 720;
    final isLandscapeShell =
        RootShellLayout.usesSideNavigationOf(context) ||
        (widget.standalone && wideViewport);
    void openSettings() => showLeaderboardSettingsSheet(context);
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: widget.standalone,
        appBar: widget.standalone
            ? KoyzePageAppBar(
                title: s.charts,
                actions: [
                  IconButton(
                    icon: const Icon(Icons.dashboard_customize_rounded),
                    tooltip: s.chartSettings,
                    onPressed: openSettings,
                  ),
                ],
              )
            : null,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final contentWidth = shellContentWidth(constraints.maxWidth);

            return Center(
              child: SizedBox(
                width: contentWidth,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: categoriesAsync.when(
                        loading: () => Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: AppLoadingIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                AppColors.accentOf(context),
                              ),
                            ),
                          ),
                        ),
                        error: (error, _) => Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: AppColors.error,
                                size: 48,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                '${S.of(context).loadSongsFailed}: $error',
                                style: TextStyle(
                                  color: AppColors.secondaryText(context),
                                ),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: () => ref.invalidate(
                                  leaderboardCategoriesProvider,
                                ),
                                child: Text(S.of(context).retry),
                              ),
                            ],
                          ),
                        ),
                        data: (categories) {
                          if (categories.isEmpty) {
                            return Center(
                              child: Text(
                                S.of(context).noChartData,
                                style: TextStyle(
                                  color: AppColors.mutedText(context),
                                ),
                              ),
                            );
                          }
                          // 等布局状态恢复并补齐新分类。
                          if (layout.isEmpty) {
                            return Center(
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: AppLoadingIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    AppColors.accentOf(context),
                                  ),
                                ),
                              ),
                            );
                          }
                          final visible = <LeaderboardLayoutItem>[];
                          for (final item in layout) {
                            if (!item.hidden &&
                                (item.isPlatform
                                    ? activePlatforms.contains(item.platformId)
                                    : categoryByKey.containsKey(item.key))) {
                              visible.add(item);
                            }
                          }

                          if (visible.isEmpty) {
                            return Center(
                              child: Text(
                                S.of(context).chartsHidden,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.mutedText(context),
                                ),
                              ),
                            );
                          }
                          return _buildLeaderboardList(
                            context,
                            visible,
                            categoryByKey,
                            contentWidth,
                            isLandscapeShell,
                            names,
                            icons,
                            fullNames,
                          );
                        },
                      ),
                    ),
                    // 只发布标题：顶栏由根壳层渲染，切 tab 时不会跟着页面走。
                    if (!widget.standalone)
                      Positioned(
                        left: 0,
                        top: 0,
                        width: 0,
                        height: 0,
                        child: RootHeaderPublisher(
                          index: 1,
                          title: s.charts,
                          actions: [
                            FrostedHeaderButton(
                              icon: Icons.dashboard_customize_rounded,
                              semanticLabel: s.chartSettings,
                              onTap: openSettings,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 竖屏单列（主卡 + 紧凑行分级），横屏按平台三列并排。
  Widget _buildLeaderboardList(
    BuildContext context,
    List<LeaderboardLayoutItem> visible,
    Map<String, LeaderboardCategory> categoryByKey,
    double contentWidth,
    bool isLandscapeShell,
    Map<String, String> names,
    Map<String, String> icons,
    Map<String, String> fullNames,
  ) {
    final sections = _groupByPlatform(visible, categoryByKey);
    // 侧栏模式（横屏 / 桌面）才用左右分栏，但窗口拉窄时两栏会互相挤，
    // 这时退回单列：左栏最窄也要 240，右栏再留 300 才装得下歌名。
    final useColumns = isLandscapeShell && contentWidth >= 560;
    if (useColumns) {
      // 横屏 / 桌面走左栏，没有顶部标题栏，只需躲开状态栏。
      return Padding(
        padding: EdgeInsets.only(top: 12 + MediaQuery.paddingOf(context).top),
        child: _buildBrowseColumns(
          context,
          sections,
          contentWidth,
          names,
          icons,
          fullNames,
        ),
      );
    }
    // 竖屏：**不要**在这一层套 top padding。
    //
    // 早先这里包了 `Padding(top: 顶栏高度)`，滚动视口整个被推到标题栏下沿，
    // 内容裁在自己的盒子里，永远到不了栏背后——栏背后只剩一块纯色页面底，
    // 而「模糊一层纯色」和「什么都不做」在屏幕上是同一个像素。表现就是「四
    // 个 tab 页里只有设置页看得到磨砂」：设置页把留白写在 ListView 的
    // padding 里，视口从屏幕顶开始，内容才会从栏背后穿过。
    // 现在留白改由 sliver 承担（见 [_buildPortraitBrowse]），视口回到 y=0。
    return _buildPortraitBrowse(
      context,
      sections,
      contentWidth,
      names,
      icons,
      fullNames,
    );
  }

  /// 竖屏：分级单列——主卡区（热歌榜大卡 + 新歌/飙升半宽卡）在前，
  /// 「其他榜单」紧凑行在后。
  ///
  /// 顶栏标题由根壳层发布（26px「榜单」），页面内不再重复大标题，也不再写
  /// 「CHARTS / N 个榜单」——榜单数量已经进了各自的平台胶囊，列表里那条
  /// 「QQ音乐 · 8 个榜单」分组标题同样多余：胶囊选中的就是那一家，再说一遍
  /// 只是把同一句话说三次。
  Widget _buildPortraitBrowse(
    BuildContext context,
    List<_LeaderboardSection> sections,
    double contentWidth,
    Map<String, String> names,
    Map<String, String> icons,
    Map<String, String> fullNames,
  ) {
    final shown = _filteredSections(sections);
    final heroes = [
      for (final section in shown) ...section.heroes,
    ];
    final rest = [
      for (final section in shown) ...section.cards,
    ];
    final platforms = _platformsOf(sections);
    final counts = _chartCountByPlatform(sections);
    final selected = _resolvePlatformFilter(platforms);
    final topInset = widget.standalone
        ? koyzeAppBarExtent(context)
        : FrostedTabHeader.extent(context);
    final bottomInset = widget.standalone
        ? MediaQuery.paddingOf(context).bottom
        : RootShellLayout.obscuredBottomOf(context);
    return CustomScrollView(
      // 用旧参数：CI 的 Flutter 3.44.9 与鸿蒙 fork 3.47.7 都要能编，
      // ScrollCacheExtent 只在 3.41+ 才有，跨版本时旧写法更保险。
      // ignore: deprecated_member_use
      cacheExtent: 400,
      slivers: [
        // 让出根壳层标题栏的高度，但**写成 sliver 而不是外层 Padding**：
        // 视口必须从屏幕顶开始，滚起来的内容才会从栏背后穿过，栏上的磨砂
        // 才有东西可糊。写成外层 Padding 的话滚动视口被压到栏下沿，内容
        // 永远到不了栏背后，磨砂看起来就是「没生效」。
        //
        // 平台胶囊吸在这段留白下面（见 [_PlatformTabsHeader]），所以留白改由
        // 吸顶头自己带：写成两个 sliver 的话，吸顶头贴的是视口顶，会被状态栏
        // 和标题栏压住。
        if (platforms.length < 2)
          SliverToBoxAdapter(child: SizedBox(height: topInset))
        else
          SliverPersistentHeader(
            pinned: true,
            delegate: _PlatformTabsHeader(
              topInset: topInset,
              // 不再往上叠进顶栏：两块磨砂共用一条边界，顶栏底边那道
              // 折射亮线就不会横切在胶囊条上方（原来 6 点是这条接缝光带的
              // 直接来源）。条子贴住顶栏底缘，上下留白统一成 8。
              tabOverlap: 0,
              platforms: platforms,
              counts: counts,
              names: names,
              icons: icons,
              fullNames: fullNames,
              selected: selected,
              onSelect: (platform) =>
                  setState(() => _platformFilter = platform),
            ),
          ),
        if (heroes.isEmpty && rest.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(
                S.of(context).chartsHidden,
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.mutedText(context)),
              ),
            ),
          )
        else
          // 主卡区最多三张（一张 boss + 两张副卡），一次构建不会引发全量
          // 请求；其余榜单交给 SliverList.builder 只构建可见范围（含
          // cacheExtent），四十多个榜不会一进页面就发四十多个请求——旧实现
          // 用 SliverToBoxAdapter + Column 一次性构建全段，正是担心的场景。
          SliverPadding(
            // 顶部只留 2：胶囊下沿自带 8 的间距，再给 12 会空出一条断层。
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
            sliver: SliverList.builder(
              itemCount:
                  (heroes.isEmpty ? 0 : 1) +
                  (heroes.isEmpty || rest.isEmpty ? 0 : 1) +
                  rest.length,
              itemBuilder: (context, index) {
                var offset = 0;
                if (heroes.isNotEmpty) {
                  if (index == offset) {
                    return _HeroChartArea(
                      heroes: heroes,
                      onOpen: (chart) => _openCategory(context, chart),
                      onPlay: (chart) => _playLeaderboard(ref, chart),
                      onOpenSettings: () =>
                          showLeaderboardSettingsSheet(context),
                    );
                  }
                  offset++;
                }
                // 分节标签只夹在主卡区和紧凑行之间：没有主卡时整页都是
                // 紧凑行，再写「其他」就没有所指了。
                if (offset == 1 && rest.isNotEmpty) {
                  if (index == offset) {
                    return _OtherChartsLabel(label: S.of(context).otherCharts);
                  }
                  offset++;
                }
                final chart = rest[index - offset];
                // 行间距放在卡片外：这样一行的 Pressable 矩形就是卡片本身
                // 的高度，不会被 8 点空隙撑高一截。
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _LeaderboardChartTile(
                    category: chart,
                    onOpen: () => _openCategory(context, chart),
                    onPlay: () => _playLeaderboard(ref, chart),
                  ),
                );
              },
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: 20 + bottomInset)),
      ],
    );
  }

  /// 每个平台有多少个榜。按平台累加而不是取第一条：布局里同一个平台被
  /// 拆成两段时（用户手动排过序），总数要是两段之和。
  Map<String, int> _chartCountByPlatform(List<_LeaderboardSection> sections) {
    final counts = <String, int>{};
    for (final section in sections) {
      final platform = section.platform;
      if (platform == null) continue;
      counts[platform] = (counts[platform] ?? 0) + section.chartCount;
    }
    return counts;
  }

  /// 横屏：方案 A 的三列并排，一列一个平台。
  ///
  /// 横屏没有磨砂顶栏，所以这里补完整的 CHARTS / 榜单头部；竖屏那个
  /// 大标题由根壳层负责，两处不重复。
  Widget _buildBrowseColumns(
    BuildContext context,
    List<_LeaderboardSection> sections,
    double contentWidth,
    Map<String, String> names,
    Map<String, String> icons,
    Map<String, String> fullNames,
  ) {
    final shown = _filteredSections(sections);
    if (shown.isEmpty) {
      return Center(
        child: Text(
          S.of(context).chartsHidden,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.mutedText(context)),
        ),
      );
    }
    // 三列是方案 A 的目标形态；窗口窄到装不下时降两列、再降单列，
    // 宁可少一列也不要把榜名挤成省略号。
    final maxColumns = contentWidth >= 700 ? 3 : (contentWidth >= 460 ? 2 : 1);
    final visible = shown.length > maxColumns
        ? shown.sublist(0, maxColumns)
        : shown;
    final divider = AppColors.onScaffold(context).withValues(alpha: 0.07);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 数量不再单独占一行：四家各有多少个榜已经写进下面的胶囊里，
              // 这里再报一遍总数只是把同一件事说两次。
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CHARTS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.8,
                      color: AppColors.accentOf(context),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    S.of(context).charts,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      height: 1,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_platformsOf(sections).length >= 2)
                _platformTabsGrid(
                  context,
                  platforms: _platformsOf(sections),
                  counts: _chartCountByPlatform(sections),
                  names: names,
                  icons: icons,
                  fullNames: fullNames,
                  selected: _resolvePlatformFilter(_platformsOf(sections)),
                  dense: true,
                  onSelect: (platform) =>
                      setState(() => _platformFilter = platform),
                ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < visible.length; index++) ...[
                if (index > 0) Container(width: 0.5, color: divider),
                Expanded(
                  child: _buildPlatformColumn(context, visible[index], names),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 横屏的一列：列头（平台色点 + 名称 + 数量）+ 该平台的榜单列表。
  Widget _buildPlatformColumn(
    BuildContext context,
    _LeaderboardSection section,
    Map<String, String> names,
  ) {
    final charts = section.allCards;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          child: _buildColumnHeader(context, section, names),
        ),
        Expanded(
          child: charts.isEmpty
              ? Center(
                  child: Text(
                    S.of(context).noChartData,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.mutedText(context),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 720
                        ? 3
                        : (constraints.maxWidth >= 460 ? 2 : 1);
                    final listPadding = EdgeInsets.only(
                      left: 14,
                      right: 14,
                      bottom: 12 + RootShellLayout.obscuredBottomOf(context),
                    );
                    if (columns == 1) {
                      return ListView.builder(
                        padding: listPadding,
                        itemCount: charts.length,
                        itemBuilder: (context, index) {
                          final chart = charts[index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _LeaderboardChartCell(
                              category: chart,
                              onOpen: () => _openCategory(context, chart),
                              onPlay: () => _playLeaderboard(ref, chart),
                            ),
                          );
                        },
                      );
                    }
                    return GridView.builder(
                      padding: listPadding,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisExtent: 64,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: charts.length,
                      itemBuilder: (context, index) {
                        final chart = charts[index];
                        return _LeaderboardChartCell(
                          category: chart,
                          onOpen: () => _openCategory(context, chart),
                          onPlay: () => _playLeaderboard(ref, chart),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// 分段里出现过的平台，按首次出现顺序（即用户排好的顺序）。
  List<String> _platformsOf(List<_LeaderboardSection> sections) {
    final platforms = <String>[];
    for (final section in sections) {
      final platform = section.platform;
      if (platform != null && !platforms.contains(platform)) {
        platforms.add(platform);
      }
    }
    return platforms;
  }

  /// 把筛选落到一个真实存在的平台上。
  ///
  /// 默认取第一个平台：胶囊去掉「全部」后没有「不筛选」这个状态，进页面
  /// 必须停在一个平台上。用户选中的平台若因为设置里被隐藏而消失，也退回
  /// 第一个——否则整页会空掉，用户还以为数据没了。
  String? _resolvePlatformFilter(List<String> platforms) {
    if (platforms.isEmpty) return null;
    final current = _platformFilter;
    if (current != null && platforms.contains(current)) return current;
    return platforms.first;
  }

  /// 平台筛选后的分段。
  ///
  /// 恒停在一个平台上：没有「全部」，所以这里不再有「返回全量」的分支。
  /// 选中的平台整段消失（用户在设置里隐藏了它）时退回第一个平台，而不是
  /// 返回全量——返回全量会让四个平台一起冒出来，和刚去掉的「全部」等价。
  List<_LeaderboardSection> _filteredSections(
    List<_LeaderboardSection> sections,
  ) {
    final filter = _resolvePlatformFilter(_platformsOf(sections));
    if (filter == null) return sections;
    final matching = <_LeaderboardSection>[
      for (final section in sections)
        if (section.platform == filter) section,
    ];
    return matching;
  }

  /// 按平台切段：平台标题卡出一个新段，段内是这一平台的全部榜单。
  /// 段头可能为 null（第一个榜单之前没有平台标题），此时不吸顶。
  List<_LeaderboardSection> _groupByPlatform(
    List<LeaderboardLayoutItem> visible,
    Map<String, LeaderboardCategory> categoryByKey,
  ) {
    final sections = <_LeaderboardSection>[];
    LeaderboardLayoutItem? header;
    var cards = <LeaderboardCategory>[];

    void flush() {
      // 只剩平台头也要留着这一段：某个平台的分类没拿到时，宁可显示一个空段，
      // 也不要让整个平台凭空消失——用户会以为设置里丢了他的榜单。
      if (cards.isNotEmpty || header != null) {
        // 主卡区固定取这一段排在最前的三个榜：第一个做 boss 大卡，后两个
        // 做副卡。其余保持用户排好的顺序。不按「热歌榜 / 新歌榜 / 飙升榜」
        // 的名字挑——平台没这个榜、或换了名字时，主卡区会缺行，副卡也会
        // 只剩一张；按位置取则每个平台都能凑齐 boss + 两张副卡。
        final heroes = cards.take(3).toList(growable: false);
        final heroIds = {for (final hero in heroes) hero.id};
        final rest = cards
            .where((card) => !heroIds.contains(card.id))
            .toList(growable: false);
        sections.add(
          _LeaderboardSection(header: header, heroes: heroes, cards: rest),
        );
      }
      cards = <LeaderboardCategory>[];
      header = null;
    }

    for (final item in visible) {
      if (item.isPlatform) {
        flush();
        header = item;
        continue;
      }
      final category = categoryByKey[item.key];
      if (category != null) cards.add(category);
    }
    flush();
    return sections;
  }

  /// 横屏列头：平台色点 + 名称 + 数量，底部一条细线。
  Widget _buildColumnHeader(
    BuildContext context,
    _LeaderboardSection section,
    Map<String, String> names,
  ) {
    final platform = section.platform ?? 'other';
    final divider = AppColors.onScaffold(context).withValues(alpha: 0.07);
    return Container(
      padding: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: divider, width: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: _platformColor(context, platform),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              names[platform] ?? platform,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: AppColors.onScaffold(context),
              ),
            ),
          ),
          if (section.chartCount > 0)
            Text(
              '${section.chartCount}',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.mutedText(context),
                fontFeatures: AppText.tabular,
              ),
            ),
        ],
      ),
    );
  }

  void _openCategory(BuildContext context, LeaderboardCategory category) {
    context.push(
      '/leaderboard/detail?id=${Uri.encodeComponent(category.id)}'
      '&name=${Uri.encodeComponent(category.name)}',
    );
  }

  Future<void> _playLeaderboard(
    WidgetRef ref,
    LeaderboardCategory category,
  ) async {
    try {
      // 等待榜单歌曲加载完成再播放，避免首次点击时缓存为空而静默失败。
      final songs = await ref.read(
        leaderboardSongsProvider(category.id).future,
      );
      if (songs.isEmpty) return;
      final service = ref.read(playerServiceProvider);
      unawaited(
        service.setQueue(
          songs,
          startIndex: 0,
          manualPlayName: songs.first.name,
          leaderboardId: category.id,
        ),
      );
    } catch (error) {
      AppLog.instance.record('leaderboard', 'load failed, PlayerMessageListener shows it: $error', level: AppLogLevel.warning);
      // 播放失败由 PlayerMessageListener 统一提示。
    }
  }

  /// 平台品牌色集中在 [platformBrandColor] 里，榜单设置与导入弹窗共用
  /// 同一份取值，换色不会只改到其中一页。
  Color _platformColor(BuildContext context, String platform) =>
      platformBrandColor(context, platform);
}

/// 榜单卡的底色，与「歌单」页 `_PresetCard`（OrigoChromeSurface → chrome 档）
/// 完全同一层。
///
/// 榜单卡与预设歌单卡都不需要实时采样：卡下面只有页面底色、没有内容穿过去，
/// 模糊本来也看不出差别——这里直接按 chrome 档的染色透明度把底色合成到
/// 页面底色上，出图一致、开销为零。
///
/// 别改用 `GlassSurface` 的 `blur: 0` 分支：那条路把透明度强制成 0.94
/// （低内存模式的兜底），比歌单卡实一档，颜色就差了两个色阶。
Color _leaderboardCardFill(BuildContext context) => Color.alphaBlend(
  AppGlass.fillColor(context, style: AppGlassStyle.chrome),
  AppColors.scaffold(context),
);

/// 榜单卡封面。
///
/// 优先用榜首歌曲的封面——榜单目录接口自带封面的平台只有少数，多数平台
/// （酷我静态目录尤其）根本没这个字段，只能从榜首那首歌上取。榜首歌曲
/// 自己也可能没封面（榜单接口只给 id / albumid），交给 [SongArtwork] 按
/// 平台配置补一次；补不到再退回榜单自带的封面，最后才是占位图。
///
/// [variant] 只影响占位图的配色：boss 卡的拼贴有几格同时回落成占位图时，
/// 每格换一个色相，才不至于并排三块一模一样。
Widget _leaderboardCover(
  BuildContext context, {
  required MusicItem? song,
  required String? coverUrl,
  required String platform,
  required String name,
  required int cacheWidth,
  required double iconSize,
  int variant = 0,
}) {
  final placeholder = _LeaderboardPlaceholder(
    platform: platform,
    name: name,
    iconSize: iconSize,
    variant: variant,
  );
  final urlCover = coverUrl == null || coverUrl.isEmpty
      ? null
      : ArtworkImage(
          coverUrl,
          cacheWidth: cacheWidth,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder,
        );
  if (song == null) return urlCover ?? placeholder;
  return SongArtwork(
    song,
    cacheWidth: cacheWidth,
    fit: BoxFit.cover,
    placeholder: urlCover ?? placeholder,
  );
}

/// 竖屏主卡区：第一个榜当 boss 大卡 + 后面两个榜当并排的方形副卡。
///
/// 副卡是正方形：边长取半宽（两卡均分主卡区宽度、中间留 10），高度跟
/// 宽度走，用 [AspectRatio] 钉死 1:1；封面 1:1 吃满卡内，榜名与榜首浮在
/// 图上（见 [_HalfChartCard]）。主卡区最多三张（见 [_LeaderboardSection.heroes]），
/// 一次构建不会引发全量详情请求；其余榜单仍交给 SliverList 懒构建（见
/// [_buildPortraitBrowse]）。
class _HeroChartArea extends StatelessWidget {
  const _HeroChartArea({
    required this.heroes,
    required this.onOpen,
    required this.onPlay,
    required this.onOpenSettings,
  });

  final List<LeaderboardCategory> heroes;
  final ValueChanged<LeaderboardCategory> onOpen;
  final ValueChanged<LeaderboardCategory> onPlay;

  /// 平台榜单不足三个、副卡位只能放占位卡时，点占位卡去榜单设置看看。
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final first = heroes.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HeroChartCard(
          category: first,
          onOpen: () => onOpen(first),
          onPlay: () => onPlay(first),
        ),
        // 副卡固定两个位置：平台榜单不足三个时补一张占位卡，主卡区的
        // 版式在任何平台上都保持不变（不会只剩一张副卡、右边空一截）。
        // 两张都是方形：Expanded 给死宽度，AspectRatio 把高度钉成同宽。
        Row(
          children: [
            Expanded(
              child: AspectRatio(aspectRatio: 1, child: _heroSlot(first, 1)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: AspectRatio(aspectRatio: 1, child: _heroSlot(first, 2)),
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _heroSlot(LeaderboardCategory first, int index) {
    if (index < heroes.length) {
      final chart = heroes[index];
      return _HalfChartCard(
        category: chart,
        onOpen: () => onOpen(chart),
        onPlay: () => onPlay(chart),
      );
    }
    return _PlaceholderChartCard(
      platform: first.platform ?? 'other',
      onTap: onOpenSettings,
      variant: index,
    );
  }
}

/// 主卡区的大卡：这一段排在最前的榜（不一定是「热歌榜」）的全宽放大形态。
///
/// 封面是榜首三首的拼贴；榜单目录接口多数不给封面字段，拼贴里每张都走
/// [SongArtwork] 补图链路。右上角一圈平台品牌色光晕点出归属。
class _HeroChartCard extends ConsumerWidget {
  const _HeroChartCard({
    required this.category,
    required this.onOpen,
    required this.onPlay,
  });

  final LeaderboardCategory category;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = category.platform ?? 'other';
    final songs = ref.watch(leaderboardSongsProvider(category.id)).valueOrNull;
    final topSongs = songs == null
        ? const <MusicItem>[]
        : songs.take(3).toList(growable: false);
    final songLine = topSongs.isEmpty
        ? null
        : [
            for (var index = 0; index < topSongs.length; index++)
              '${index + 1} ${topSongs[index].name}',
          ].join('   ');
    final cardFill = _leaderboardCardFill(context);
    final brand = platformBrandColor(context, platform);

    return Pressable(
      // 与首页、设置页同一套卡片展开转场：记下这一行的屏幕矩形，
      // 详情页由 expandablePage 做矩形 morph，关闭时沿原路收拢回来。
      captureExpandRect: true,
      borderRadius: BorderRadius.circular(18),
      onTap: onOpen,
      semanticLabel: category.name,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: cardFill,
              border: Border.fromBorderSide(AppGlass.hairline(context)),
            ),
            child: Stack(
              children: [
                // 品牌色光晕：大半藏在卡片外，Stack 的硬边裁剪会把它
                // 修成卡片内的一弧亮色。
                Positioned(
                  right: -40,
                  top: -60,
                  child: IgnorePointer(
                    child: Container(
                      width: 180,
                      height: 180,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            brand.withValues(alpha: 0.26),
                            brand.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _HeroCollage(
                        category: category,
                        platform: platform,
                        songs: topSongs,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              category.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                                height: 1.2,
                                color: AppColors.onScaffold(context),
                              ),
                            ),
                            if (songs != null && songs.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                S.of(context).chartSongCount(songs.length),
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.2,
                                  color: AppColors.mutedText(context),
                                ),
                              ),
                            ],
                            if (songLine != null) ...[
                              const SizedBox(height: 5),
                              Text(
                                songLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.2,
                                  color: AppColors.secondaryText(context),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      _TilePlayButton(
                        category: category,
                        onPressed: onPlay,
                        diameter: 44,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 大卡封面的三连拼贴：榜首三首各占一格，错落叠放。
/// 歌曲还没加载出来时退成一格（榜单自带封面或占位图）。
class _HeroCollage extends StatelessWidget {
  const _HeroCollage({
    required this.category,
    required this.platform,
    required this.songs,
  });

  final LeaderboardCategory category;
  final String platform;
  final List<MusicItem> songs;

  static const double _boxWidth = 96;
  static const double _boxHeight = 72;
  static const double _cover = 56;
  static const double _step = 20;

  @override
  Widget build(BuildContext context) {
    final count = songs.isEmpty ? 1 : (songs.length > 3 ? 3 : songs.length);
    final start = (_boxWidth - (_cover + _step * (count - 1))) / 2;
    return SizedBox(
      width: _boxWidth,
      height: _boxHeight,
      child: Stack(
        children: [
          for (var index = 0; index < count; index++)
            Positioned(
              left: start + _step * index,
              top: index.isEven ? 8 : 0,
              child: _collageCover(
                context,
                song: index < songs.length ? songs[index] : null,
                index: index,
              ),
            ),
        ],
      ),
    );
  }

  Widget _collageCover(
    BuildContext context, {
    required MusicItem? song,
    required int index,
  }) {
    // 不再给每格垫一圈卡片色：浅色主题下那圈底色看着就是「白边」，用户
    // 要的是透明的封面。叠放的分缝改用一层浅阴影勾出来，深浅主题都成立。
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: _cover,
          height: _cover,
          child: _leaderboardCover(
            context,
            song: song,
            coverUrl: category.coverUrl,
            platform: platform,
            name: category.name,
            cacheWidth: 132,
            iconSize: 20,
            variant: index,
          ),
        ),
      ),
    );
  }
}

/// 压图白字的文字阴影：一层薄黑，深浅封面上都读得清。
const Shadow _overlayTextShadow = Shadow(
  color: Color(0x73000000),
  blurRadius: 3,
  offset: Offset(0, 1),
);

/// 主卡区的方形副卡（新歌榜 / 飙升榜）：封面 1:1 吃满内宽，榜名 + 榜首
/// 一首浮在图上。
///
/// 边长由 [_HeroChartArea] 的 AspectRatio 钉成 1:1；方形内宽就是封面边长，
/// 封面是真正的 1:1，不被裁横。封面旁边没有放文字的地方，于是白字压在
/// 底部渐变遮罩上，播放键同样浮在封面右下角——方形、1:1 封面、独立文字行
/// 三者只能取二，这版选了前两个。
class _HalfChartCard extends ConsumerWidget {
  const _HalfChartCard({
    required this.category,
    required this.onOpen,
    required this.onPlay,
  });

  final LeaderboardCategory category;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = category.platform ?? 'other';
    final songs = ref.watch(leaderboardSongsProvider(category.id)).valueOrNull;
    final topSong = songs == null || songs.isEmpty ? null : songs.first;

    return Pressable(
      captureExpandRect: true,
      borderRadius: BorderRadius.circular(18),
      onTap: onOpen,
      semanticLabel: category.name,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _leaderboardCardFill(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.fromBorderSide(AppGlass.hairline(context)),
        ),
        // 玻璃框留着（10 留白 + 发丝边可见），内里整块交给封面：方形内宽
        // 即封面边长，真 1:1。文字与播放键浮在图上，见 Positioned 一层。
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              Positioned.fill(
                child: _leaderboardCover(
                  context,
                  song: topSong,
                  coverUrl: category.coverUrl,
                  platform: platform,
                  name: category.name,
                  cacheWidth: 480,
                  iconSize: 28,
                ),
              ),
              // 底部遮罩：只压暗下缘一条，给白字兜底可读性；上缘透明，
              // 封面主体颜色不受影响。
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 64,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.62),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // 右侧留 48 = 播放键（8 + 32）+ 8 空隙，文字不会钻到键下面。
              Positioned(
                left: 10,
                right: 48,
                bottom: 9,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                        height: 1.2,
                        color: Colors.white,
                        shadows: [_overlayTextShadow],
                      ),
                    ),
                    if (topSong != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        topSong.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.2,
                          color: Colors.white.withValues(alpha: 0.8),
                          shadows: const [_overlayTextShadow],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: _TilePlayButton(
                  category: category,
                  onPressed: onPlay,
                  diameter: 32,
                  onOverlay: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 主卡区副卡的占位：平台榜单不足三个、又要保住两格版式时出现。
///
/// 它不是「加载中」骨架，而是一个常驻入口：点开榜单设置，看看有没有被
/// 隐藏的榜单可以补回来。尺寸与版式与 [_HalfChartCard] 完全一致——同样
/// 是方形、封面 1:1 吃满内宽、文字压图，只是封面恒为占位图、播放键换成
/// 设置图标。
class _PlaceholderChartCard extends StatelessWidget {
  const _PlaceholderChartCard({
    required this.platform,
    required this.onTap,
    this.variant = 0,
  });

  final String platform;
  final VoidCallback onTap;
  final int variant;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      semanticLabel: S.of(context).moreCharts,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _leaderboardCardFill(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.fromBorderSide(AppGlass.hairline(context)),
        ),
        // 与 [_HalfChartCard] 同一套压图版式：封面 1:1 吃满内宽，文字浮
        // 在遮罩上；播放键换成设置图标，占位封面本身就是浅色渐变，白字
        // 一样要靠遮罩兜底。
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              Positioned.fill(
                child: _leaderboardCover(
                  context,
                  song: null,
                  coverUrl: null,
                  platform: platform,
                  name: 'more-charts',
                  cacheWidth: 480,
                  iconSize: 28,
                  variant: variant,
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 64,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.62),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // 右侧留 36 = 设置图标（10 + 18）+ 8 空隙。
              Positioned(
                left: 10,
                right: 36,
                bottom: 9,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      S.of(context).moreCharts,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                        height: 1.2,
                        color: Colors.white,
                        shadows: [_overlayTextShadow],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      S.of(context).chartSettings,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.2,
                        color: Colors.white.withValues(alpha: 0.8),
                        shadows: const [_overlayTextShadow],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: Colors.white.withValues(alpha: 0.9),
                  shadows: const [_overlayTextShadow],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「其他榜单」分节标签，只夹在主卡区和紧凑行之间。
class _OtherChartsLabel extends StatelessWidget {
  const _OtherChartsLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.6,
          color: AppColors.mutedText(context),
        ),
      ),
    );
  }
}

/// 竖屏「其他榜单」的紧凑行：36 封面 + 榜名 + 前两首 + 播放键。
///
/// 主卡升级后这一档只承载非主榜：比主卡区矮一档，把首屏让给热歌 / 新歌 /
/// 飙升。
///
/// 做成 ConsumerWidget 而不是在 SliverList.builder 的 itemBuilder 里
/// `ref.watch`——itemBuilder 是在布局阶段跑的，在那里注册依赖会被 Riverpod
/// 判成「build 之外改状态」。放进自己的 build 后还有个好处：只有真正被
/// 构建出来的行才订阅 songs provider，四十多个榜不会一进页面就全量请求。
class _LeaderboardChartTile extends ConsumerWidget {
  const _LeaderboardChartTile({
    required this.category,
    required this.onOpen,
    required this.onPlay,
  });

  final LeaderboardCategory category;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = category.platform ?? 'other';
    final songs = ref.watch(leaderboardSongsProvider(category.id)).valueOrNull;
    final topSongs = songs == null
        ? const <MusicItem>[]
        : songs.take(2).toList(growable: false);
    final songLine = topSongs.isEmpty
        ? null
        : [
            for (var index = 0; index < topSongs.length; index++)
              '${index + 1} ${topSongs[index].name}',
          ].join('   ');

    return Pressable(
      captureExpandRect: true,
      borderRadius: BorderRadius.circular(18),
      onTap: onOpen,
      semanticLabel: category.name,
      child: Container(
        height: kSecondaryChartHeight,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: _leaderboardCardFill(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.fromBorderSide(AppGlass.hairline(context)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 50,
                height: 50,
                child: _leaderboardCover(
                  context,
                  song: songs == null || songs.isEmpty ? null : songs.first,
                  coverUrl: category.coverUrl,
                  platform: platform,
                  name: category.name,
                  cacheWidth: 120,
                  iconSize: 18,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                      height: 1.2,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                  if (songLine != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      songLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.2,
                        color: AppColors.mutedText(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            _TilePlayButton(
              category: category,
              onPressed: onPlay,
              diameter: 30,
            ),
          ],
        ),
      ),
    );
  }
}

/// 横屏一列里的一行榜单：更紧凑，压在浅色块上（方案 A 的列内形态）。
class _LeaderboardChartCell extends ConsumerWidget {
  const _LeaderboardChartCell({
    required this.category,
    required this.onOpen,
    required this.onPlay,
  });

  final LeaderboardCategory category;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = category.platform ?? 'other';
    final songs = ref.watch(leaderboardSongsProvider(category.id)).valueOrNull;
    // 与竖屏卡一致：只有榜名和前三首，不留平台 / 数量这类副标题。
    final topSongs = songs == null
        ? const <MusicItem>[]
        : songs.take(3).toList(growable: false);
    final songLine = topSongs.isEmpty
        ? null
        : [for (final song in topSongs) song.name].join(' · ');

    return Pressable(
      captureExpandRect: true,
      borderRadius: BorderRadius.circular(12),
      onTap: onOpen,
      semanticLabel: category.name,
      // 和竖屏卡、歌单卡同一层底色，只是按列内尺寸收了一档。
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: _leaderboardCardFill(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.fromBorderSide(AppGlass.hairline(context)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 36,
                height: 36,
                child: _leaderboardCover(
                  context,
                  song: songs == null || songs.isEmpty ? null : songs.first,
                  coverUrl: category.coverUrl,
                  platform: platform,
                  name: category.name,
                  cacheWidth: 108,
                  iconSize: 16,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: AppColors.onScaffold(context),
                    ),
                  ),
                  if (songLine != null) ...[
                    // 同竖屏卡：两行之间留一口气，别挤成一块。列内是紧凑
                    // 档，收到 4。
                    const SizedBox(height: 4),
                    Text(
                      songLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.2,
                        color: AppColors.mutedText(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            _TilePlayButton(
              category: category,
              onPressed: onPlay,
              diameter: 26,
            ),
          ],
        ),
      ),
    );
  }
}

/// 列表行上的播放键。
///
/// 不复用 [_LeaderboardPlayButton]：那个带 BackdropFilter，卡片形态只有三张
/// 时无所谓，铺成四十几行就是四十几层实时模糊。这里用纯色圆底，正在播放时
/// 换成强调色 + 旋转音符，状态语义与卡片版一致。
class _TilePlayButton extends ConsumerWidget {
  const _TilePlayButton({
    required this.category,
    required this.onPressed,
    required this.diameter,
    this.onOverlay = false,
  });

  final LeaderboardCategory category;
  final VoidCallback onPressed;
  final double diameter;

  /// 浮在封面图上时用：浅色半透明底在封面上等于隐形，换深色半透明底 +
  /// 白图标。卡片底色上的常规用法不传，保持原样。
  final bool onOverlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isNowPlaying = ref.watch(
      currentMusicProvider.select((music) {
        final service = ref.read(playerServiceProvider);
        return music != null && service.nowPlayingLeaderboardId == category.id;
      }),
    );
    final onColor = AppColors.onScaffold(context);
    final accent = AppColors.accentOf(context);
    final background = isNowPlaying
        ? accent
        : onOverlay
              ? Colors.black.withValues(alpha: 0.35)
              : onColor.withValues(alpha: 0.06);
    final iconColor = isNowPlaying || onOverlay ? Colors.white : onColor;
    return CardPlayButton(
      size: diameter,
      tooltip: isNowPlaying
          ? S.of(context).nowPlayingNamed(category.name)
          : S.of(context).playNamed(category.name),
      color: iconColor,
      backgroundColor: background,
      onPressed: onPressed,
      icon: isNowPlaying
          ? _NowPlayingSpin(
              child: Icon(
                Icons.music_note,
                color: Colors.white,
                size: diameter * 0.62,
              ),
            )
          : Icon(
              Icons.play_arrow_rounded,
              color: iconColor,
              size: diameter * 0.78,
            ),
    );
  }
}

/// 平台胶囊按「每行至多四颗、行数均分」排列，每颗撑满所在行的宽度。
///
/// 五家平台不排成 4+1——末行孤零零一颗太冷清，改成 3+2 两行均分；行数
/// 由 `(n + 3) ~/ 4` 定，余数摊进前几行。每行独立等分可用宽度，所以
/// 3 颗的行比 2 颗的行窄一点，但行行都顶到左右边距，不留空档；边距由
/// 外层容器给出，胶囊本身不贴屏幕边缘。
///
/// 数量写进胶囊里（`QQ音乐 8`），所以页面不再需要「8 个榜单」那行摘要，
/// 也不再需要在列表里重复一遍分组标题。
///
/// 顶层函数而不是 `_LeaderboardScreenState` 的方法：吸顶头
/// （[_PlatformTabsHeader]）要在一个没有 state 引用的地方重建这排胶囊。
Widget _platformTabsGrid(
  BuildContext context, {
  required List<String> platforms,
  required Map<String, int> counts,
  required Map<String, String> names,
  required Map<String, String> icons,
  required Map<String, String> fullNames,
  required String? selected,
  required ValueChanged<String> onSelect,
  bool dense = false,
}) {
  const maxPerRow = 4;
  const spacing = 6.0;
  final rowCount = (platforms.length + maxPerRow - 1) ~/ maxPerRow;
  // 均分：前 extra 行多摊一颗。5 → 3+2，7 → 4+3，8 → 4+4。
  final base = platforms.length ~/ rowCount;
  final extra = platforms.length % rowCount;

  return LayoutBuilder(
    builder: (context, constraints) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var row = 0; row < rowCount; row++) ...[
            if (row > 0) const SizedBox(height: spacing),
            () {
              // 每行独立等分：3 颗的行格窄、2 颗的行格宽，行行撑满。
              final rowSize = base + (row < extra ? 1 : 0);
              final cellWidth =
                  (constraints.maxWidth - spacing * (rowSize - 1)) / rowSize;
              final rowStart = row * base + (row < extra ? row : extra);
              return Row(
                children: [
                  for (var column = 0; column < rowSize; column++) ...[
                    if (column > 0) const SizedBox(width: spacing),
                    SizedBox(
                      width: cellWidth,
                      child: () {
                        final platform = platforms[rowStart + column];
                        return _PlatformTab(
                          key: ValueKey('platform-tab-$platform'),
                          platform: platform,
                          label: names[platform] ?? platform,
                          iconUrl: icons[platform] ?? '',
                          fullName: fullNames[platform] ?? '',
                          count: counts[platform] ?? 0,
                          selected: selected == platform,
                          dense: dense,
                          onTap: () => onSelect(platform),
                        );
                      }(),
                    ),
                  ],
                ],
              );
            }(),
          ],
        ],
      );
    },
  );
}

/// 一颗平台胶囊：选中＝该平台品牌玻璃底，未选中＝透明底 + 品牌色细边。
///
/// 未选中不铺底色，只保留轮廓，让四颗胶囊仍然清晰可辨，同时把视觉焦点
/// 留给当前平台。
///
/// 选中态的白字对比度由 [platformBrandFill] 保证（≥ 4.5:1）——品牌原色
/// 直接铺白字，QQ 绿和酷我黄是读不出来的。
class _PlatformTab extends StatelessWidget {
  const _PlatformTab({
    super.key,
    required this.platform,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.iconUrl = '',
    this.fullName = '',
    this.dense = false,
  });

  final String platform;

  /// 短名（[MusicPlatform.shortName]）。有图标时与图标搭配展示。
  final String label;

  /// 配置里的图标地址；为空时胶囊文字回退到 [fullName]。
  final String iconUrl;

  /// 平台全名。没有图标时用它撑宽胶囊——宽底上只放两个字的短名太空。
  final String fullName;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    // 不透明度和虚化是全局信号，改了不会让这一页重建——这里直接听，拖动
    // 设置里的滑杆时胶囊当帧跟着变。
    return ListenableBuilder(
      listenable: Listenable.merge([
        GlassEffectConfig.surfaceOpacityListenable,
        GlassEffectConfig.surfaceBlurListenable,
      ]),
      builder: (context, _) => _buildPill(context),
    );
  }

  Widget _buildPill(BuildContext context) {
    final fill = platformBrandFill(platform);
    final hue = platformBrandHue(platform);
    // 胶囊内容「图标优先」：有图标画图标 + 短名；没图标才上全名撑版面
    // ——宽底胶囊上只放两个字的短名显得空。全名也缺时退回短名。
    final hasIcon = iconUrl.isNotEmpty;
    final text = hasIcon || fullName.isEmpty ? label : fullName;
    // 玻璃三件套全部来自设置：染色浓度是「界面不透明度」，背后采样按
    // 「虚化」缩放，和导航栏、迷你播放器同一套。
    final alpha = GlassEffectConfig.surfaceAlpha;
    final sigma = GlassEffectConfig.userBlurEnabled
        ? GlassEffectConfig.scaleSurfaceBlur(
            AppGlass.blurFor(AppGlassStyle.regular),
          )
        : 0.0;
    final tint = fill.withValues(alpha: alpha);
    final onTint = _textOnTint(context, tint);

    return Pressable(
      borderRadius: BorderRadius.circular(999),
      selected: selected,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        height: dense ? 30 : 34,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          // 未选中也保留轻量品牌边缘；底色仍完全透明。
          border: selected
              ? null
              : Border.all(color: hue.withValues(alpha: 0.42), width: 1),
          // 光晕用的是品牌原色而不是压深后的填充色：填充色做投影只是一圈
          // 灰影，原色才看得出「这是哪一家」。原色在这里不承担文字对比。
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: hue.withValues(alpha: 0.32),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Stack(
            children: [
              // 未选中不铺任何底色：四颗都带色底会平均分掉视线，只让当前
              // 那一颗亮起来，"现在在哪一家"才是第一眼看到的。
              if (selected) ...[
                if (sigma > 0)
                  Positioned.fill(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                      child: const SizedBox.expand(),
                    ),
                  ),
                Positioned.fill(child: ColoredBox(color: tint)),
                // 淡到几乎看不见时，靠一圈同色发丝边把形状留住——玻璃面
                // 在别处也都有这条边。
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: hue.withValues(alpha: 0.32),
                          width: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              Center(
                child: Padding(
                  // 呼吸感：内容与胶囊圆弧之间留一点距离；真放不下时
                  // FittedBox 整颗等比缩，不截断成「QQ Mus…」。
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasIcon) ...[
                          PlatformIcon(url: iconUrl, size: dense ? 14 : 16),
                          const SizedBox(width: 5),
                        ],
                        Text(
                          text,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: dense ? 11 : 12.5,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                            letterSpacing: -0.3,
                            height: 1.2,
                            color: selected
                                ? onTint
                                : AppColors.secondaryText(context),
                          ),
                        ),
                        const SizedBox(width: 3),
                        // 数量当上标：它是标签的注脚，不该和平台名一样重。
                        Transform.translate(
                          offset: const Offset(0, -3),
                          child: Text(
                            '$count',
                            style: TextStyle(
                              fontSize: dense ? 9 : 9.5,
                              fontWeight: FontWeight.w800,
                              height: 1,
                              letterSpacing: 0,
                              color: selected
                                  ? onTint
                                  : AppColors.mutedText(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 胶囊上的字色。
  ///
  /// 玻璃是半透明的，白色压不压得住取决于「染色层盖在什么上面」，而这里
  /// 唯一确定的衬底是页面底色：浅色主题下最亮、深色主题下最暗，其中浅色
  /// 是白字最危险的那一侧（65% 的琥珀压在白底上只有 2.5:1）。所以拿页面
  /// 底色算一遍：白字够 4.5 就用白字，不够就退回同色系的深色——浅色主题
  /// 下胶囊是「淡色底 + 品牌深字」，深色主题下仍是「品牌底 + 白字」。
  Color _textOnTint(BuildContext context, Color tint) {
    final blended = Color.alphaBlend(tint, AppColors.scaffold(context));
    final white = 1.05 / (blended.computeLuminance() + 0.05);
    if (white >= 4.5) return Colors.white;
    return Color.lerp(platformBrandFill(platform), Colors.black, 0.62)!;
  }
}

/// 吸顶的平台胶囊条。
///
/// 为什么不用 `SliverToBoxAdapter`：榜单有四五十行，滚到下半屏时想换平台
/// 得先滚回顶部。钉住之后随时能切。
///
/// [topInset] 是磨砂标题栏的高度，条子必须留出这一段再把胶囊画在下面：
/// 直接贴视口顶会被状态栏和「榜单」标题压住。那一段留白保持透明，标题栏
/// 的磨砂才照得到从背后滚过的内容（画成实色会把磨砂毁掉）。
///
/// 整行（含磨砂背景）再上移 [_tabOverlap] 与 Tab 栏底缘重叠，消掉两栏之间
/// 的接缝；药丸本身仍在行内留出上间距，不贴 Tab 栏。可见的上间距与底部
/// 间距相等，药丸在露出的整行里居中。
///
/// 胶囊条的背景复用顶部 tab 栏的磨砂玻璃，滚动内容穿过时仍能保持文字可读；
/// 上方标题栏留白不加第二层玻璃，避免和根壳层的磨砂重复采样。
class _PlatformTabsHeader extends SliverPersistentHeaderDelegate {
  const _PlatformTabsHeader({
    required this.topInset,
    required this.tabOverlap,
    required this.platforms,
    required this.counts,
    required this.names,
    required this.icons,
    required this.fullNames,
    required this.selected,
    required this.onSelect,
  });

  final double topInset;
  final double tabOverlap;
  final List<String> platforms;
  final Map<String, int> counts;
  final Map<String, String> names;
  final Map<String, String> icons;
  final Map<String, String> fullNames;
  final String? selected;
  final ValueChanged<String> onSelect;

  static const double _stripHeight = 34;
  static const double _rowSpacing = 6;
  // 与顶栏底缘齐平，上下留白同为 8，药丸在露出的整行里居中。
  static const EdgeInsets _stripPadding = EdgeInsets.fromLTRB(20, 8, 20, 8);

  int get _rowCount => (platforms.length + 3) ~/ 4;
  double get _tabsHeight =>
      _rowCount * _stripHeight + (_rowCount - 1) * _rowSpacing;

  @override
  double get minExtent =>
      topInset - tabOverlap + _tabsHeight + _stripPadding.vertical;

  @override
  double get maxExtent => minExtent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Column(
      children: [
        SizedBox(height: topInset - tabOverlap),
        SizedBox(
          height: _tabsHeight + _stripPadding.vertical,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GradientAppBarBackground(
                background: koyzeAppBarBackground(context),
                liquidBottomEdge: false,
                child: const SizedBox.expand(),
              ),
              Padding(
                padding: _stripPadding,
                child: _platformTabsGrid(
                  context,
                  platforms: platforms,
                  counts: counts,
                  names: names,
                  icons: icons,
                  fullNames: fullNames,
                  selected: selected,
                  onSelect: onSelect,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  bool shouldRebuild(covariant _PlatformTabsHeader old) {
    return old.topInset != topInset ||
        old.tabOverlap != tabOverlap ||
        old.selected != selected ||
        !listEquals(old.platforms, platforms) ||
        !mapEquals(old.counts, counts) ||
        !mapEquals(old.names, names) ||
        !mapEquals(old.icons, icons) ||
        !mapEquals(old.fullNames, fullNames);
  }
}

/// 一个平台段：平台标题（可能为 null）+ 该平台的主卡 + 其余榜单的辅卡。
class _LeaderboardSection {
  const _LeaderboardSection({
    required this.header,
    required this.cards,
    this.heroes = const <LeaderboardCategory>[],
  });

  final LeaderboardLayoutItem? header;

  /// 段首主卡：按布局顺序取的前三个榜——第一个是 boss 大卡，后两个是
  /// 并排副卡。平台不足三个榜时主卡区用「更多榜单」占位卡补满两个副卡位。
  final List<LeaderboardCategory> heroes;

  /// 辅卡，已排除 [heroes]。
  final List<LeaderboardCategory> cards;

  /// 这一段实际展示的榜单总数，含主卡。
  int get chartCount => cards.length + heroes.length;

  /// 目录型布局（横屏左栏）用的完整列表：主榜在前，其余按用户排好的顺序。
  List<LeaderboardCategory> get allCards => [...heroes, ...cards];

  /// 布局项的平台标识；`null` 段没有标题，不会吸顶。
  String? get platform => header?.platformId;
}

/// 封面加载失败或无封面时的渐变占位。
///
/// 没有封面的榜很常见（静态目录尤其），所以这里不是「兜底灰块」：用平台
/// 品牌色做一层有方向的渐变，再压一团柔光和一枚榜单图标。同一张卡里的
/// 多格拼贴用 [variant] 错开配色与角度，避免并排出现三块相同的图。
class _LeaderboardPlaceholder extends StatelessWidget {
  final String platform;
  final String name;
  final double iconSize;
  final int variant;

  const _LeaderboardPlaceholder({
    required this.platform,
    required this.name,
    this.iconSize = 48,
    this.variant = 0,
  });

  @override
  Widget build(BuildContext context) {
    final seed = _hashString('$platform|$name|$variant');
    final random = Random(seed);
    final palette = _palette(platform);
    final baseColor = palette[(seed + variant) % palette.length];
    final accentColor = palette[(seed + variant + 1) % palette.length];
    final highlightColor = Color.alphaBlend(
      Colors.white.withValues(alpha: 0.24),
      baseColor,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment(
            random.nextDouble() * 2 - 1,
            random.nextDouble() * 2 - 1,
          ),
          end: Alignment(
            random.nextDouble() * 2 - 1,
            random.nextDouble() * 2 - 1,
          ),
          colors: [highlightColor, baseColor, accentColor],
          stops: const [0, 0.56, 1],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 角上一团柔光：纯渐变太像「加载失败的色块」，有一处亮斑
          // 就有封面的体积感。
          Positioned(
            right: -iconSize * 0.9,
            top: -iconSize * 0.9,
            child: Container(
              width: iconSize * 2.6,
              height: iconSize * 2.6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    Colors.white.withValues(alpha: 0.3),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: Icon(
              Icons.bar_chart_rounded,
              color: Colors.white.withValues(alpha: 0.94),
              size: iconSize,
              shadows: const [
                Shadow(
                  color: Color(0x40000000),
                  blurRadius: 7,
                  offset: Offset(0, 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Color> _palette(String platform) => [
    platformBrandFill(platform),
    platformBrandHue(platform),
  ];

  static int _hashString(String input) {
    var hash = 0;
    for (final code in input.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return hash;
  }
}

/// 正在播放的榜单按钮：音符持续旋转（4s/圈），营造"正在播放"的灵动感。
class _NowPlayingSpin extends StatefulWidget {
  const _NowPlayingSpin({required this.child});

  final Widget child;

  @override
  State<_NowPlayingSpin> createState() => _NowPlayingSpinState();
}

class _NowPlayingSpinState extends State<_NowPlayingSpin>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.maybeOf(context)?.accessibleNavigation == true) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(turns: _controller, child: widget.child);
  }
}

/// 通过 ID 和名称显示的排行榜详情页（用于路由）
class LeaderboardDetailScreenById extends ConsumerWidget {
  final String id;
  final String name;
  const LeaderboardDetailScreenById({
    super.key,
    required this.id,
    required this.name,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songsAsync = ref.watch(leaderboardSongsProvider(id));

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // 列表可滚动到栏内部（栏高度不变），顶栏磨砂才可见。
        extendBodyBehindAppBar: true,
        appBar: KoyzePageAppBar(title: name),
        body: songsAsync.when(
          loading: () => Center(
            child: AppLoadingIndicator(color: AppColors.accentOf(context)),
          ),
          error: (e, _) => Center(
            child: Text(
              '${S.of(context).loadSongsFailed}: $e',
              style: TextStyle(color: AppColors.mutedText(context)),
            ),
          ),
          data: (songs) {
            if (songs.isEmpty) {
              return Center(
                child: Text(
                  S.of(context).noSongData,
                  style: TextStyle(color: AppColors.mutedText(context)),
                ),
              );
            }
            return AdaptiveSongList.builder(
              cacheExtent: 420,
              landscapeItemExtent: 82,
              padding: koyzeAppBarContentPadding(context, extra: 8, bottom: 16),
              itemCount: songs.length,
              itemBuilder: (context, index) => _LeaderboardSongRow(
                song: songs[index],
                index: index,
                onTap: () {
                  ref
                      .read(playerServiceProvider)
                      .setQueue(
                        songs,
                        startIndex: index,
                        manualPlayName: songs[index].name,
                      );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LeaderboardSongRow extends ConsumerWidget {
  const _LeaderboardSongRow({
    required this.song,
    required this.index,
    required this.onTap,
  });

  final MusicItem song;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 共享的收藏集合由 favoriteIdsProvider 缓存，行内直接查 Set。
    final favoriteSongs =
        ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    final isPlaying = ref.watch(
      currentMusicProvider.select(
        (current) => current?.identityKey == song.identityKey,
      ),
    );
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GlassSurface(
          style: AppGlassStyle.regular,
          borderRadius: BorderRadius.circular(16),
          // 每行都在同一块纯白页面底上，模糊前后是同一个颜色。榜单能有上百行，
          // 一屏可见十来行——不改这一处，滚动时每帧要白跑十几次背景采样。
          //
          // solidBehind 是必须的：只写 backdrop: false 时，虚化档一开（出厂
          // 即开）这些行又会重新采样，而这正是「引入虚化后滑动掉帧」的来源。
          backdrop: false,
          solidBehind: true,
          border: Border.fromBorderSide(
            AppGlass.hairline(context, emphasized: false),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  SizedBox(
                    width: 32,
                    child: isPlaying
                        ? Icon(
                            Icons.play_arrow,
                            size: 22,
                            color: AppColors.accentOf(context),
                          )
                        : Text(
                            '${index + 1}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: index < 3
                                  ? AppColors.accentOf(context)
                                  : AppColors.mutedText(context),
                              fontSize: 14,
                              fontWeight: index < 3
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              fontFeatures: AppText.tabular,
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.cardBorder(context)),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SongArtwork(
                        song,
                        cacheWidth: 96,
                        fit: BoxFit.cover,
                        placeholder: Icon(
                          Icons.music_note,
                          color: AppColors.mutedText(context),
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.name,
                          style: TextStyle(
                            color: isPlaying
                                ? AppColors.accentOf(context)
                                : AppColors.onScaffold(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          song.singer,
                          style: TextStyle(
                            color: AppColors.mutedText(context),
                            fontSize: 12,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  FavoriteButton(
                    song: song,
                    isFavorite: isFavoriteMusic(song, favoriteSongs),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
