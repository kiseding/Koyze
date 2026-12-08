import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../l10n/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/text/artist_names.dart';
import '../../../core/widgets/app_notification.dart';
import '../../../core/widgets/artwork_image.dart';
import '../../player/domain/music_item.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import '../../playlist/presentation/playlist_picker.dart';
import '../../download/presentation/download_provider.dart';
import 'search_chrome.dart';
import 'search_controls.dart';
import 'search_playlist_provider.dart';
import 'search_provider.dart';
import '../../../core/widgets/fx_icon_button.dart';
import '../../../core/widgets/favorite_button.dart';
import 'package:animations/animations.dart';
import '../../../core/motion/motion_tokens.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/koyze_sheet.dart';
import '../../../core/widgets/loading_widget.dart';
import '../../../core/widgets/gradient_bar_backgrounds.dart';
import '../../../core/widgets/koyze_page_app_bar.dart';
import '../../../core/widgets/route_entrance_gate.dart';
import '../../../core/widgets/root_shell_layout.dart';

const double _searchContentInset = 20;
const double _searchHeaderTop = 4;
const double _searchHeaderBottom = 8;
const double _searchTabsGap = 8;
const double _compactActionWidth = 96;

/// 聚合流里的四个分节。顺序即正文顺序，也是快速导航 chips 的顺序；
/// 歌单这一节只在当前音源声明了歌单检索时出现。
enum _FeedSection { songs, artists, albums, playlists }

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.fromHomeSearchBar = false});

  /// 首页搜索条保留实时查询，并在卡片展开完成后处理初始焦点。
  final bool fromHomeSearchBar;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final TextEditingController _searchController;
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _scrollController = ScrollController();
  bool _initialFocusHandled = false;
  Timer? _searchDebounce;

  /// 聚合流里每节先露出多少条，「查看全部」再展开。歌曲是唯一能真正
  /// 无限滚动的部分，先给一屏左右，别让别的分节被顶到很远。
  static const int _songsPreview = 8;
  static const int _groupsPreview = 10;

  /// 聚合流当前停留的分节，快速导航据此高亮；滚动时更新。
  _FeedSection _activeSection = _FeedSection.songs;

  /// 各分节标题的锚点：点 chip 时据此算出跳转偏移，滚动时据此判定激活态。
  final Map<_FeedSection, GlobalKey> _sectionKeys = {
    _FeedSection.songs: GlobalKey(),
    _FeedSection.artists: GlobalKey(),
    _FeedSection.albums: GlobalKey(),
    _FeedSection.playlists: GlobalKey(),
  };

  /// 已经点过「查看全部」展开的分节。展开后不再截断预览条数。
  final Set<_FeedSection> _expandedSections = <_FeedSection>{};

  /// 程序化滚动（点 chip）期间暂停「滚动联动激活」，否则途经的分节会
  /// 把高亮抢走，动画中途 chips 会来回跳。
  bool _suppressActiveUpdate = false;

  /// 当前这一屏的分节顺序（跟着结果变化），滚动回调读它判断激活态。
  List<_FeedSection> _feedSections = const <_FeedSection>[_FeedSection.songs];

  /// 正文开头让出标题栏的高度，滚动定位和激活态判定都要用。
  double _feedTopInset = 0;

  @override
  void initState() {
    super.initState();
    // 回填仍保存在 provider 中的结果关键词，不重新发请求。
    final query = widget.fromHomeSearchBar
        ? ref.read(searchStateProvider).query
        : '';
    _searchController = TextEditingController.fromValue(
      TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      ),
    );
    _scrollController.addListener(_onScroll);
  }

  void _focusAfterEntrance(bool settled) {
    if (!settled || _initialFocusHandled) return;
    _initialFocusHandled = true;
    if (_searchController.text.isNotEmpty) return;
    // 等展开到位后再让键盘改变视口。退场或被详情盖住时不再抢回焦点。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ModalRoute.isCurrentOf(context) != false &&
          _searchController.text.isEmpty &&
          !_searchFocus.hasFocus) {
        _searchFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    // 实时查询切换结果时，出场和进场列表会短暂共用 controller。
    if (_scrollController.positions.length != 1) return;
    final position = _scrollController.position;
    // 歌曲是唯一会真正翻页的部分：滑到整条流的底部时找下一批单曲。
    if (position.pixels >= position.maxScrollExtent - 100) {
      _loadMore();
    }
    _updateActiveSection();
  }

  void _loadMore() {
    ref.read(searchStateProvider.notifier).loadMore();
  }

  /// 切到歌单那一格时才发第一次请求：停在其他分类上不该为一个看不见的
  /// 列表付一次网络往返。
  void _ensurePlaylists() {
    final state = ref.read(searchStateProvider);
    if (state.query.isEmpty) return;
    final sourceId = state.sourceId.isEmpty
        ? ref.read(selectedSourceIdProvider)
        : state.sourceId;
    unawaited(
      ref.read(searchPlaylistProvider.notifier).search(state.query, sourceId),
    );
  }

  /// 点快速导航 chip：把它对应的分节标题平移到正文可见起点下方。
  ///
  /// 分节标题上挂了 GlobalKey，这里拿它的 render object 算出「标题贴到
  /// 视口顶部」需要滚多少，再减掉标题栏那一截，标题才会停在栏下而不是
  /// 钻到玻璃后面。
  void _scrollToSection(_FeedSection section) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _activeSection = section);
    final targetContext = _sectionKeys[section]?.currentContext;
    if (targetContext == null) return;
    final renderObject = targetContext.findRenderObject();
    if (renderObject == null || !renderObject.attached) return;
    final viewport = _viewportOf(renderObject);
    if (viewport == null) return;
    final reveal =
        viewport.getOffsetToReveal(renderObject, 0.0).offset - _feedTopInset;
    final position = _scrollController.position;
    _suppressActiveUpdate = true;
    _scrollController
        .animateTo(
          reveal.clamp(0.0, position.maxScrollExtent),
          duration: motionDuration(context, MotionDuration.normal),
          curve: MotionCurve.easeOut,
        )
        .whenComplete(() {
          _suppressActiveUpdate = false;
          // 不在这里重新判定激活态：末尾几节常常没有足够内容能滚到顶栏
          // 下方（滚动距离被 maxScrollExtent 截断），若按正文位置回算，
          // 刚点的 chip 会立刻跳回上一节。保持用户点中的那一节，等下一次
          // 手动滚动再由正文接管。
        });
  }

  /// 滚动时按各分节标题的位置判断现在读的是哪一节，激活对应 chip。
  void _updateActiveSection() {
    if (_suppressActiveUpdate) return;
    if (!_scrollController.hasClients) return;
    final sections = _feedSections;
    if (sections.isEmpty) return;
    final offset = _scrollController.offset;
    var next = sections.first;
    var matched = false;
    for (final section in sections) {
      final reveal = _revealOffset(section);
      if (reveal == null) continue;
      // 标题越过正文可见起点（标题栏下方）就算进入这一节；后面的节一旦
      // 越过判定线就覆盖前面的，正好对应阅读位置。
      if (offset + _feedTopInset + 8 >= reveal) {
        next = section;
        matched = true;
      }
    }
    if (!matched) next = sections.first;
    if (next != _activeSection) {
      setState(() => _activeSection = next);
    }
  }

  double? _revealOffset(_FeedSection section) {
    final sectionContext = _sectionKeys[section]?.currentContext;
    if (sectionContext == null) return null;
    final renderObject = sectionContext.findRenderObject();
    if (renderObject == null || !renderObject.attached) return null;
    return _viewportOf(
      renderObject,
    )?.getOffsetToReveal(renderObject, 0.0).offset;
  }

  RenderAbstractViewport? _viewportOf(RenderObject object) {
    try {
      return RenderAbstractViewport.of(object);
    } catch (_) {
      return null;
    }
  }

  /// 「查看全部」：歌曲 / 艺术家 / 专辑在节内展开，歌单去要下一页。
  void _onViewAll(_FeedSection section) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (section == _FeedSection.playlists) {
      ref.read(searchPlaylistProvider.notifier).loadMore();
      return;
    }
    setState(() => _expandedSections.add(section));
  }

  void _onSearch(String query, {bool recordHistory = true}) {
    final normalized = query.trim();
    _searchDebounce?.cancel();
    if (normalized.isEmpty) {
      ref.read(searchQueryProvider.notifier).state = '';
      ref.read(searchStateProvider.notifier).reset();
      ref.read(searchPlaylistProvider.notifier).reset();
      return;
    }
    ref.read(searchQueryProvider.notifier).state = normalized;
    // 新一次搜索从歌曲节重新开始：旧关键词展开过的分节不该把新结果也撑开。
    if (_activeSection != _FeedSection.songs || _expandedSections.isNotEmpty) {
      setState(() {
        _activeSection = _FeedSection.songs;
        _expandedSections.clear();
      });
    }
    ref.read(searchStateProvider.notifier).search(normalized);
    if (recordHistory) {
      ref.read(searchHistoryProvider.notifier).add(normalized);
    }
    // 聚合流里歌单和单曲同屏，换关键词就得一起重搜；不声明歌单检索的
    // 来源没有这一节，别白跑一趟网络。
    if (ref.read(searchSourceSupportsPlaylistsProvider)) _ensurePlaylists();
  }

  void _onQueryChanged(String query) {
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      _onSearch('');
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      _onSearch(query, recordHistory: false);
    });
  }

  void _submitQuery(String query) {
    _searchFocus.unfocus();
    _onSearch(query);
  }

  @override
  Widget build(BuildContext context) {
    final searchState = ref.watch(searchStateProvider);
    final selectedSourceId = ref.watch(selectedSourceIdProvider);
    final allSources = ref.watch(allSearchSourcesProvider);
    final searchHistory = ref.watch(searchHistoryProvider);
    final supportsPlaylists = ref.watch(searchSourceSupportsPlaylistsProvider);
    final playlistState = ref.watch(searchPlaylistProvider);

    final size = MediaQuery.sizeOf(context);
    // 横屏可用高度只有三百多，输入行和快速导航各压一档，别让头部吃掉半屏。
    final tight = size.height < 520;
    final fieldHeight = tight ? 42.0 : SearchFieldBar.defaultHeight;
    final chipsHeight = tight ? 28.0 : 32.0;

    // 分节内容头部（快速导航计数）和正文（聚合流）都要用，这里一次算好：
    // 歌手 / 专辑从已加载的单曲里现攒，歌单是另一条请求。
    final artists = _groupArtists(searchState.items);
    final albums = _groupAlbums(searchState.items);
    final playlists =
        playlistState.query == searchState.query &&
            playlistState.sourceId == searchState.sourceId
        ? playlistState.items
        : const <MusicItem>[];
    final feedSections = <_FeedSection>[
      // 歌曲节通常都在，只有「歌单搜到了、单曲一首没有」这种边角情况才
      // 缺席；这时留一个空的「歌曲 0」chip 只会是个点不动的死入口。
      if (searchState.items.isNotEmpty || searchState.localMatches.isNotEmpty)
        _FeedSection.songs,
      if (artists.isNotEmpty) _FeedSection.artists,
      if (albums.isNotEmpty) _FeedSection.albums,
      if (supportsPlaylists) _FeedSection.playlists,
    ];
    _feedSections = feedSections;
    final showsFeed = _showsFeed(
      searchState,
      playlists,
      supportsPlaylists: supportsPlaylists,
      playlistsLoaded: playlistState.loaded,
    );
    final quickSpecs = <_QuickSpec>[
      for (final section in feedSections)
        _QuickSpec(
          section: section,
          label: _sectionLabel(section),
          count: switch (section) {
            _FeedSection.songs =>
              searchState.items.length + searchState.localMatches.length,
            _FeedSection.artists => artists.length,
            _FeedSection.albums => albums.length,
            // 歌单还没请求过时不显示角标——「歌单 0」会是错的。
            _FeedSection.playlists =>
              playlistState.loaded ? playlists.length : null,
          },
        ),
    ];

    final controls = _buildControls(
      quickSpecs: quickSpecs,
      // 换源或换词后旧分节可能已经不在这一屏里，别让某个 chip 无主高亮。
      activeSection: feedSections.contains(_activeSection)
          ? _activeSection
          : (feedSections.isEmpty ? _FeedSection.songs : feedSections.first),
      showQuickNav: showsFeed,
      fieldHeight: fieldHeight,
      chipsHeight: chipsHeight,
    );
    final progress = searchState.isLoading
        ? LinearProgressIndicator(
            minHeight: 2,
            backgroundColor: Colors.transparent,
            valueColor: AlwaysStoppedAnimation<Color>(
              AppColors.accentOf(context),
            ),
          )
        : null;

    // 头部高度必须是确定的：正文的上内边距就取这个值，差一点就是首行
    // 压在标签上、或者白空一截。没有快速导航时把这一行整段收掉。
    final controlsHeight =
        _searchHeaderTop +
        fieldHeight +
        (showsFeed ? _searchTabsGap + chipsHeight : 0) +
        _searchHeaderBottom;
    final page = Scaffold(
      extendBodyBehindAppBar: true,
      appBar: KoyzePageAppBar(
        title: S.of(context).searchAction,
        // 音源下拉占掉原来输入框的位置：它是这一页的全局前提，放在
        // 输入框上方显得像一次性的筛选条件。
        customTitle: Padding(
          padding: const EdgeInsets.only(right: _searchContentInset),
          child: SearchSourceSelectButton(
            sources: allSources,
            selectedId: selectedSourceId,
            onSelected: _onSourceSelected,
            height: tight ? 36 : 40,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(controlsHeight),
          child: Stack(
            children: [
              SafeArea(top: false, bottom: false, child: controls),
              if (progress != null)
                Positioned(left: 0, right: 0, bottom: 0, child: progress),
            ],
          ),
        ),
      ),
      body: SafeArea(
        // 底部不裁：正文一直画到屏幕下缘，最后一格下方由各滚动视图自己
        // 补 [_bottomInset]。用 SafeArea 截断会在底栏位置留下一条什么都
        // 画不到的空白带，上下滑到底时都看得见。
        top: false,
        bottom: false,
        child: ShellContentFrame(
          child: Builder(
            builder: (context) {
              final topInset = koyzeAppBarExtent(context);
              _feedTopInset = topInset;
              return _buildMainContent(
                searchState,
                searchHistory,
                topInset: topInset,
                artists: artists,
                albums: albums,
                playlists: playlists,
                showsFeed: showsFeed,
              );
            },
          ),
        ),
      ),
    );
    if (!widget.fromHomeSearchBar) return page;
    return PopScope<Object?>(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        _searchDebounce?.cancel();
        _searchFocus.unfocus();
      },
      child: page,
    );
  }

  /// 换源：清掉上一家的歌单结果，把当前关键词在新来源上重跑一遍。
  void _onSourceSelected(String id) {
    _searchDebounce?.cancel();
    ref.read(selectedSourceIdProvider.notifier).state = id;
    unawaited(ref.read(lastSearchSourceProvider.notifier).remember(id));
    ref.read(searchPlaylistProvider.notifier).reset();
    if (_searchController.text.isNotEmpty) {
      _onSearch(_searchController.text);
    }
  }

  /// 标题栏下方的控制区：输入行 + 行外提交键，再下面是分节快速导航。
  ///
  /// 输入行不再占标题栏：那一格给了音源下拉。提交键搬到行外，输入区
  /// 只剩文字和一个清除键，长歌名才有地方显示。
  Widget _buildControls({
    required List<_QuickSpec> quickSpecs,
    required _FeedSection activeSection,
    required bool showQuickNav,
    required double fieldHeight,
    required double chipsHeight,
  }) {
    final field = SearchFieldBar(
      controller: _searchController,
      focusNode: _searchFocus,
      hintText: S.of(context).searchFieldHint,
      autofocus: !widget.fromHomeSearchBar,
      clearTooltip: S.of(context).clearSearch,
      submitTooltip: S.of(context).searchAction,
      height: fieldHeight,
      inlineSubmit: false,
      onChanged: widget.fromHomeSearchBar ? _onQueryChanged : null,
      onClear: () {
        _searchController.clear();
        _onSearch('');
      },
      onSubmit: widget.fromHomeSearchBar ? _submitQuery : _onSearch,
    );

    // 空输入时按钮不清空、也不变灰到看不见：点它只是把焦点交回输入行。
    final submit = ValueListenableBuilder<TextEditingValue>(
      valueListenable: _searchController,
      builder: (context, value, _) {
        final ready = value.text.trim().isNotEmpty;
        return SearchGoButton(
          size: fieldHeight,
          enabled: ready,
          tooltip: S.of(context).searchAction,
          onTap: ready
              ? () => _submitQuery(_searchController.text)
              : _searchFocus.requestFocus,
        );
      },
    );

    final controls = Padding(
      padding: const EdgeInsets.only(
        top: _searchHeaderTop,
        bottom: _searchHeaderBottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: _searchContentInset,
            ),
            child: Row(
              children: [
                Expanded(child: field),
                const SizedBox(width: 10),
                submit,
              ],
            ),
          ),
          if (showQuickNav) ...[
            const SizedBox(height: _searchTabsGap),
            SizedBox(
              height: chipsHeight,
              child: _QuickNavBar(
                key: const ValueKey('search-quick-nav'),
                specs: quickSpecs,
                active: activeSection,
                onSelected: _scrollToSection,
              ),
            ),
          ],
        ],
      ),
    );
    // 首页入口：卡片展开到位后再抢焦点，控件本身随卡片窗口一起展开。
    if (widget.fromHomeSearchBar) {
      return RouteEntranceGate(
        builder: (context, settled) {
          _focusAfterEntrance(settled);
          return controls;
        },
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motionDuration(context, const Duration(milliseconds: 320)),
      curve: MotionCurve.iosSpring,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - t)),
          child: child,
        ),
      ),
      child: controls,
    );
  }

  /// 分节标题（也是快速导航的文案）。
  String _sectionLabel(_FeedSection section) => switch (section) {
    _FeedSection.songs => S.of(context).songs,
    _FeedSection.artists => S.of(context).artists,
    _FeedSection.albums => S.of(context).albums,
    _FeedSection.playlists => S.of(context).playlists,
  };

  /// 是否呈结果态（聚合流）。
  ///
  /// 历史 / 加载骨架 / 报错各有自己的面板；真正无结果时也走空态面板。
  /// 只有这几条都不成立、且确实有内容（或歌单还在路上）时才铺聚合流。
  bool _showsFeed(
    SearchState searchState,
    List<MusicItem> playlists, {
    required bool supportsPlaylists,
    required bool playlistsLoaded,
  }) {
    if (searchState.items.isEmpty &&
        searchState.query.isEmpty &&
        !searchState.isLoading) {
      return false;
    }
    if (searchState.isLoading && searchState.items.isEmpty) return false;
    if (searchState.error != null && searchState.items.isEmpty) return false;
    final hasSongs =
        searchState.items.isNotEmpty || searchState.localMatches.isNotEmpty;
    if (hasSongs || playlists.isNotEmpty) return true;
    // 单曲为空但歌单还没查完时，先铺聚合流（歌单节显示加载中），别过早
    // 判定整页无结果。
    return supportsPlaylists && !playlistsLoaded;
  }

  /// 从歌曲结果里现攒歌手分组。
  ///
  /// 平台配置只声明了搜索接口，没有「歌手检索」这一条；与其为此新增一种
  /// 要各平台自己去实现的接口，不如把已经拿到的结果按歌手收拢——用户搜
  /// 一个词后想看的就是这些人的歌。多歌手的行按第一位归组，和点歌手名
  /// 进详情页的行为一致。
  List<_ArtistGroup> _groupArtists(List<MusicItem> songs) {
    final groups = <String, _ArtistGroup>{};
    for (final song in songs) {
      if (!song.isPlayable) continue;
      final names = splitArtistNames(song.singer);
      final name = names.isEmpty ? song.singer.trim() : names.first;
      if (name.isEmpty) continue;
      groups.putIfAbsent(name, () => _ArtistGroup(name)).songs.add(song);
    }
    return groups.values.toList();
  }

  List<_AlbumGroup> _groupAlbums(List<MusicItem> songs) {
    final groups = <String, _AlbumGroup>{};
    for (final song in songs) {
      if (!song.isPlayable) continue;
      final name = song.album.trim();
      if (name.isEmpty) continue;
      groups
          .putIfAbsent(name.toLowerCase(), () => _AlbumGroup(name))
          .songs
          .add(song);
    }
    return groups.values.toList();
  }

  Widget _buildSectionHeader(
    BuildContext context,
    String title, {
    Widget? trailing,
  }) {
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppColors.secondaryText(context),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.1,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  /// 系统手势区（home indicator）的高度。
  ///
  /// 正文画到屏幕下缘，这一截只作为滚动内容的尾部留白，避免最后一格被
  /// 手势条压住；它不再从身体区域里被整段裁掉。
  double get _bottomInset => MediaQuery.paddingOf(context).bottom;

  Widget _buildMainContent(
    SearchState searchState,
    List<String> searchHistory, {
    required double topInset,
    required List<_ArtistGroup> artists,
    required List<_AlbumGroup> albums,
    required List<MusicItem> playlists,
    required bool showsFeed,
  }) {
    // 状态切换（历史/加载/结果/错误）走 Fade Through：旧内容淡出、新内容淡入。
    return PageTransitionSwitcher(
      duration: motionDuration(context, MotionDuration.normal),
      reverse: true,
      transitionBuilder: (child, primaryAnimation, secondaryAnimation) {
        final curved = CurvedAnimation(
          parent: primaryAnimation,
          curve: MotionCurve.easeOut,
          reverseCurve: MotionCurve.easeIn,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(
              begin: MotionScale.contentIn,
              end: 1,
            ).animate(curved),
            child: child,
          ),
        );
      },
      child: _buildContentByState(
        searchState,
        searchHistory,
        topInset,
        artists: artists,
        albums: albums,
        playlists: playlists,
        showsFeed: showsFeed,
      ),
    );
  }

  Widget _buildContentByState(
    SearchState searchState,
    List<String> searchHistory,
    double topInset, {
    required List<_ArtistGroup> artists,
    required List<_AlbumGroup> albums,
    required List<MusicItem> playlists,
    required bool showsFeed,
  }) {
    Widget belowControls(Widget child) {
      final padding = EdgeInsets.only(top: topInset, bottom: _bottomInset);
      return Padding(padding: padding, child: child);
    }

    // 用「已提交的关键词」而不是输入框内容判断：用户正在打字但还没提交
    // 时，下面仍然该是历史和热搜，而不是一块「没有结果」。
    if (searchState.items.isEmpty &&
        searchState.query.isEmpty &&
        !searchState.isLoading) {
      return _buildHistory(searchHistory, topInset);
    }
    if (searchState.isLoading && searchState.items.isEmpty) {
      // 横屏可用高度只有三百多，少放两行，别让骨架自己就溢出。
      final size = MediaQuery.sizeOf(context);
      final wide = size.width > size.height * 1.15;
      return KeyedSubtree(
        key: const ValueKey('search-loading'),
        child: belowControls(_SearchSkeleton(rows: wide ? 4 : 6)),
      );
    }
    if (searchState.error != null && searchState.items.isEmpty) {
      return KeyedSubtree(
        key: const ValueKey('search-error'),
        child: belowControls(
          _SearchStatePanel(
            icon: Icons.cloud_off_rounded,
            tone: Theme.of(context).colorScheme.error,
            title: S.of(context).searchErrorTitle,
            hint: S.of(context).searchFailed(searchState.error ?? ''),
            action: _PanelAction(
              label: S.of(context).retry,
              onTap: () => ref
                  .read(searchStateProvider.notifier)
                  .search(searchState.query),
            ),
          ),
        ),
      );
    }
    // 真·无结果：单曲、本地匹配、歌单全空（且歌单也查完了）才给「搜索
    // 全部平台」这条出路。
    if (!showsFeed) {
      return KeyedSubtree(
        key: const ValueKey('search-empty-feed'),
        child: belowControls(_buildEmptyResults(searchState)),
      );
    }
    // 聚合流裹一层稳定 key：换关键词（generation 变）时只重建滚动视图、
    // 不触发整段淡入淡出，分节标题的 GlobalKey 也不会在同一帧里出现两份。
    return KeyedSubtree(
      key: const ValueKey('search-results-feed'),
      child: _buildAggregatedFeed(
        searchState,
        topInset,
        artists: artists,
        albums: albums,
        playlists: playlists,
      ),
    );
  }

  /// 聚合流：一条滚动流里依次铺歌曲、艺术家、专辑、歌单，最后是到底提示。
  ///
  /// 每节标题挂 GlobalKey，快速导航据此定位；歌曲是唯一会翻页的一节，
  /// 其余三节都来自已加载的数据，只在节内展开。横屏下歌曲改多列网格，
  /// 横向的艺术家 / 专辑条本身就能适应宽度。
  Widget _buildAggregatedFeed(
    SearchState searchState,
    double topInset, {
    required List<_ArtistGroup> artists,
    required List<_AlbumGroup> albums,
    required List<MusicItem> playlists,
  }) {
    final query = searchState.query;
    final localMatches = searchState.localMatches;
    final results = searchState.items;
    final favoriteSongs =
        ref.watch(favoriteSongsProvider).valueOrNull ?? const <MusicItem>[];
    final playlistState = ref.watch(searchPlaylistProvider);

    final songsTotal = localMatches.length + results.length;
    final artistsCount = artists.length;
    final albumsCount = albums.length;
    final playlistsCount = playlists.length;
    final showPlaylists = _feedSections.contains(_FeedSection.playlists);

    // 每节的预览条数：点过「查看全部」就全给，否则截到预览上限。
    final songsShown = _expandedSections.contains(_FeedSection.songs)
        ? songsTotal
        : math.min(songsTotal, _songsPreview);
    final localShown = math.min(localMatches.length, songsShown);
    final artistsShown = _expandedSections.contains(_FeedSection.artists)
        ? artistsCount
        : math.min(artistsCount, _groupsPreview);
    final albumsShown = _expandedSections.contains(_FeedSection.albums)
        ? albumsCount
        : math.min(albumsCount, _groupsPreview);
    final landscape = MediaQuery.sizeOf(context).aspectRatio > 1;

    return CustomScrollView(
      key: ValueKey('results-${searchState.generation}'),
      controller: _scrollController,
      physics: const ClampingScrollPhysics(),
      slivers: [
        if (topInset > 0) SliverToBoxAdapter(child: SizedBox(height: topInset)),
        // 歌曲：本地匹配在前、在线结果在后，合成一节。本地行的副题带
        // 强调色「本地」标签，和在线曲目区分开。
        if (songsTotal > 0) ...[
          SliverToBoxAdapter(
            child: _FeedSectionHeader(
              key: _sectionKeys[_FeedSection.songs],
              title: S.of(context).songs,
              count: songsTotal,
              onViewAll: songsShown < songsTotal
                  ? () => _onViewAll(_FeedSection.songs)
                  : null,
            ),
          ),
          if (landscape)
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: _searchContentInset,
              ),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: (MediaQuery.sizeOf(context).width / 250)
                      .floor()
                      .clamp(2, 4),
                  mainAxisExtent: MediaQuery.sizeOf(context).height < 500
                      ? 62
                      : 72,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 0,
                ),
                itemCount: songsShown,
                itemBuilder: (context, index) => index < localShown
                    ? _buildLocalSearchResult(
                        localMatches[index],
                        localMatches,
                        compact: true,
                        query: query,
                      )
                    : _buildOnlineSearchResult(
                        results[index - localShown],
                        results,
                        favoriteSongs,
                        compact: true,
                        query: query,
                      ),
              ),
            )
          else
            SliverList.builder(
              itemCount: songsShown,
              itemBuilder: (context, index) => index < localShown
                  ? _buildLocalSearchResult(
                      localMatches[index],
                      localMatches,
                      index: index,
                      divider: index < songsShown - 1,
                      query: query,
                    )
                  : _buildOnlineSearchResult(
                      results[index - localShown],
                      results,
                      favoriteSongs,
                      index: index - localShown,
                      divider: index < songsShown - 1,
                      query: query,
                    ),
            ),
          if (searchState.hasMore)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: searchState.isLoading
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: AppLoadingIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              AppColors.accentOf(context),
                            ),
                          ),
                        )
                      : Text(
                          S.of(context).slideForMore,
                          style: TextStyle(
                            color: AppColors.mutedText(context),
                            fontSize: 12,
                          ),
                        ),
                ),
              ),
            ),
        ],
        // 艺术家：从单曲现攒的分组，横滑卡片。
        if (artistsCount > 0) ...[
          SliverToBoxAdapter(
            child: _FeedSectionHeader(
              key: _sectionKeys[_FeedSection.artists],
              title: S.of(context).artists,
              count: artistsCount,
              onViewAll: artistsShown < artistsCount
                  ? () => _onViewAll(_FeedSection.artists)
                  : null,
            ),
          ),
          SliverToBoxAdapter(
            child: _ArtistRail(
              key: const ValueKey('search-artists-rail'),
              groups: artists.take(artistsShown).toList(),
              query: query,
              onTap: _openArtistPage,
            ),
          ),
        ],
        // 专辑：同样从单曲归组，横滑卡片。
        if (albumsCount > 0) ...[
          SliverToBoxAdapter(
            child: _FeedSectionHeader(
              key: _sectionKeys[_FeedSection.albums],
              title: S.of(context).albums,
              count: albumsCount,
              onViewAll: albumsShown < albumsCount
                  ? () => _onViewAll(_FeedSection.albums)
                  : null,
            ),
          ),
          SliverToBoxAdapter(
            child: _AlbumRail(
              key: const ValueKey('search-albums-rail'),
              groups: albums.take(albumsShown).toList(),
              query: query,
              onTap: _openAlbumPage,
            ),
          ),
        ],
        // 歌单：独立请求，加载中 / 空 / 有结果三态。
        if (showPlaylists) ...[
          SliverToBoxAdapter(
            child: _FeedSectionHeader(
              key: _sectionKeys[_FeedSection.playlists],
              title: S.of(context).playlists,
              count: playlistState.loaded ? playlistsCount : null,
              onViewAll: playlistState.loaded && playlistState.hasMore
                  ? () => _onViewAll(_FeedSection.playlists)
                  : null,
            ),
          ),
          if (playlistState.isLoading && playlists.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _searchContentInset,
                  vertical: 15,
                ),
                child: Text(
                  S.of(context).loadingEllipsis,
                  style: TextStyle(
                    color: AppColors.mutedText(context),
                    fontSize: 13,
                  ),
                ),
              ),
            )
          else if (playlists.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _searchContentInset,
                  vertical: 15,
                ),
                child: Text(
                  S.of(context).searchPlaylistEmptyHint,
                  style: TextStyle(
                    color: AppColors.mutedText(context),
                    fontSize: 13,
                  ),
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: playlistsCount,
              itemBuilder: (context, index) => _buildOnlineSearchResult(
                playlists[index],
                playlists,
                favoriteSongs,
                index: index,
                divider: index < playlistsCount - 1,
                query: query,
              ),
            ),
        ],
        // 到底提示：总数是各节条数之和；尾部留白让最后一格避开手势条。
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: 18, bottom: 12 + _bottomInset),
            child: Center(
              child: Text(
                S
                    .of(context)
                    .searchFeedEnd(
                      songsTotal + artistsCount + albumsCount + playlistsCount,
                    ),
                style: TextStyle(
                  color: AppColors.mutedText(context),
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _openArtistPage(_ArtistGroup group) {
    if (group.name.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    context.push(
      Uri(
        path: '/artist',
        queryParameters: {
          'name': group.name,
          'platform': group.platform,
          'source': group.source,
        },
      ).toString(),
    );
  }

  void _openAlbumPage(_AlbumGroup group) {
    FocusManager.instance.primaryFocus?.unfocus();
    final albumId = group.albumId;
    context.push(
      Uri(
        path: '/album',
        queryParameters: {
          'album': group.name,
          'artist': group.artist,
          if (albumId != null) 'albumId': albumId,
          'platform': group.platform,
          'source': group.source,
        },
      ).toString(),
    );
  }

  /// 无结果：说明为什么空，并给出最可能的出路。
  ///
  /// 已经在「全网」上搜过时不再建议切源——切到同一个源不会产生任何变化，
  /// 这时唯一有意义的动作是重试（平台偶发超时是第二常见的原因）。
  Widget _buildEmptyResults(SearchState searchState) {
    final query = searchState.query;
    final onAllSources = searchState.sourceId == 'all';
    return _SearchStatePanel(
      icon: Icons.search_off_rounded,
      title: S.of(context).searchEmptyTitle(query),
      hint: S.of(context).searchEmptyHint,
      action: _PanelAction(
        label: onAllSources
            ? S.of(context).retry
            : S.of(context).searchAllSources,
        onTap: () {
          if (!onAllSources) {
            ref.read(selectedSourceIdProvider.notifier).state = 'all';
          }
          ref.read(searchStateProvider.notifier).search(query);
        },
      ),
    );
  }

  Widget _buildLocalSearchResult(
    MusicItem local,
    List<MusicItem> localMatches, {
    int index = 0,
    bool divider = false,
    bool compact = false,
    String query = '',
  }) {
    void play() {
      // 选中结果就该收起键盘：输入法留着只会挡住接下来要看的内容。
      FocusManager.instance.primaryFocus?.unfocus();
      final playable = localMatches.where((e) => e.isPlayable).toList();
      ref
          .read(playerServiceProvider)
          .setQueue(
            playable,
            startIndex: playable.indexWhere(
              (e) => e.identityKey == local.identityKey,
            ),
            manualPlayName: local.name,
          );
    }

    if (compact) {
      return _CompactResultTile(
        item: local,
        query: query,
        isSonglist: false,
        isFavorite: false,
        showFavorite: false,
        localTag: true,
        onTap: play,
        onMore: () => _showSongMenu(local, localMatches),
      );
    }
    final playing = _isNowPlaying(local);
    return _ResultRowShell(
      showDivider: divider,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: _searchContentInset,
        ),
        minVerticalPadding: 7,
        onTap: play,
        onLongPress: () => _showSongMenu(local, localMatches),
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ResultIndex(index: index, playing: playing),
            _ArtworkTile(
              artwork: local.artwork,
              size: 46,
              fallbackIcon: Icons.audiotrack_rounded,
            ),
          ],
        ),
        title: _HighlightedText(
          text: local.name,
          query: query,
          style: TextStyle(
            color: AppColors.onScaffold(context),
            fontSize: 14.5,
            height: 1.25,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
        // 歌手名只是行内信息，不再是第二个跳转入口：结果行的点击已经
        // 是「播放这首」，副标题再抢一次点击只会让人误触。副题开头带
        // 强调色「本地」，和在线曲目区分开。
        subtitle: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: S.of(context).localTag,
                  style: TextStyle(
                    color: AppColors.accentOf(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (local.singer.trim().isNotEmpty)
                  TextSpan(text: ' · ${local.singer}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.secondaryText(context),
              fontSize: 12,
              height: 1.3,
            ),
          ),
        ),
        trailing: _DurationLabel(duration: local.duration),
      ),
    );
  }

  Widget _buildOnlineSearchResult(
    MusicItem item,
    List<MusicItem> results,
    List<MusicItem> favoriteSongs, {
    int index = 0,
    bool divider = false,
    bool compact = false,
    String query = '',
  }) {
    final isSonglist = !item.isPlayable;
    void open() {
      FocusManager.instance.primaryFocus?.unfocus();
      if (isSonglist) {
        // 走路由表：和设置子页一样拿到卡片转场与左缘右滑返回。
        // 之前用 `Navigator.push(MaterialPageRoute)` 绕过了路由表，
        // Android 没有左缘返回，iOS 也只有系统手势那一套。
        final query = Uri(
          queryParameters: {
            'id': item.id,
            'name': item.name,
            'singer': item.singer,
            'source': item.source,
            'platform': item.platform,
          },
        ).query;
        context.push('/songlist?$query');
        return;
      }
      final playable = results.where((e) => e.isPlayable).toList();
      final index = playable.indexWhere(
        (e) => e.identityKey == item.identityKey,
      );
      ref
          .read(playerServiceProvider)
          .setQueue(
            playable,
            startIndex: index < 0 ? 0 : index,
            manualPlayName: item.name,
          );
    }

    final menu = isSonglist
        ? null
        : () =>
              _showSongMenu(item, results.where((e) => e.isPlayable).toList());

    if (compact) {
      return _CompactResultTile(
        item: item,
        query: query,
        isSonglist: isSonglist,
        isFavorite: isFavoriteMusic(item, favoriteSongs),
        showFavorite: !isSonglist,
        onTap: open,
        onMore: menu,
      );
    }
    final playing = _isNowPlaying(item);
    return _ResultRowShell(
      showDivider: divider,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: _searchContentInset,
        ),
        minVerticalPadding: 7,
        onTap: open,
        onLongPress: menu,
        leading: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ResultIndex(index: index, playing: playing),
            _ArtworkTile(
              artwork: item.artwork,
              size: 46,
              fallbackIcon: isSonglist
                  ? Icons.queue_music_rounded
                  : Icons.music_note_rounded,
            ),
          ],
        ),
        title: _HighlightedText(
          text: item.name,
          query: query,
          style: TextStyle(
            color: AppColors.onScaffold(context),
            fontSize: 14.5,
            height: 1.25,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.1,
          ),
        ),
        subtitle: isSonglist
            ? Text(
                item.singer,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.secondaryText(context),
                  fontSize: 12,
                  height: 1.3,
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  '${item.singer}${item.album.isNotEmpty ? ' · ${item.album}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.secondaryText(context),
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ),
        trailing: isSonglist
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DurationLabel(duration: item.duration),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.mutedText(context),
                  ),
                ],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DurationLabel(duration: item.duration),
                  FavoriteButton(
                    song: item,
                    isFavorite: isFavoriteMusic(item, favoriteSongs),
                  ),
                  FxIconButton(
                    tooltip: S.of(context).moreActions,
                    padding: const EdgeInsets.all(8),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      color: AppColors.mutedText(context),
                      size: 19,
                    ),
                    onPressed: () => _showSongMenu(
                      item,
                      results.where((e) => e.isPlayable).toList(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// 结果行要不要显示「正在播放」。
  ///
  /// 播放器的当前曲目来自 audio_service 的 handler，它在启动引导完成前
  /// 是一个未初始化的 `late` 全局量。搜索结果页可能在这些场景里被构建
  /// （冷启动极早期、只验证列表排版的组件测试），此时没有可标的行，
  /// 不该让整页崩在 build 里。
  bool _isNowPlaying(MusicItem item) {
    try {
      return ref.watch(currentMusicProvider)?.identityKey == item.identityKey;
    } catch (_) {
      return false;
    }
  }

  Widget _buildHistory(List<String> searchHistory, double topInset) {
    final hotAsync = ref.watch(hotSearchProvider);

    return ListView(
      // 历史区和结果区共用同一条内容轨道，状态切换时不发生横向跳动。
      //
      // 横向内边距挪进下面那一层 Padding：`topInset` 是标题栏的高度，
      // 必须整段让出来（含左右），否则首行会横穿到栏左缘的返回键下面。
      padding: EdgeInsets.fromLTRB(0, topInset + 4, 0, 16 + _bottomInset),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _searchContentInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (searchHistory.isNotEmpty) ...[
                _buildSectionHeader(
                  context,
                  S.of(context).searchHistory,
                  trailing: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () =>
                          ref.read(searchHistoryProvider.notifier).clear(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Text(
                          S.of(context).clearHistory,
                          style: TextStyle(
                            color: AppColors.secondaryText(context),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final keyword in searchHistory)
                      _HistoryChip(
                        label: keyword,
                        onTap: () {
                          _searchController.text = keyword;
                          _onSearch(keyword);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 22),
              ],
              _buildSectionHeader(context, S.of(context).hotSearch),
              const SizedBox(height: 2),
              hotAsync.when(
                loading: () => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    S.of(context).loadingEllipsis,
                    style: TextStyle(
                      color: AppColors.mutedText(context),
                      fontSize: 13,
                    ),
                  ),
                ),
                error: (_, _) => const SizedBox.shrink(),
                data: (hots) => Column(
                  children: [
                    for (var i = 0; i < hots.length; i++)
                      _HotRow(
                        index: i,
                        label: hots[i],
                        onTap: () {
                          _searchController.text = hots[i];
                          _onSearch(hots[i]);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 结果行的操作菜单。用强类型而不是 `dynamic`：之前写成动态类型，
  /// 读错字段名（artist / singer）要到运行时才炸。
  void _showSongMenu(MusicItem item, List<MusicItem> playableItems) {
    showKoyzeSheet(
      context: context,
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KoyzeSheetHeader(
              title: item.name,
              subtitle: item.singer,
              artwork: item.artwork,
              onClose: () => Navigator.pop(ctx),
            ),
            koyzeSheetActionGap,
            KoyzeSheetAction(
              icon: Icons.play_arrow_rounded,
              label: S.of(context).playNow,
              onTap: () {
                Navigator.pop(ctx);
                final pIndex = playableItems.indexWhere(
                  (e) => e.identityKey == item.identityKey,
                );
                ref
                    .read(playerServiceProvider)
                    .setQueue(
                      playableItems.cast(),
                      startIndex: pIndex >= 0 ? pIndex : 0,
                      manualPlayName: item.name,
                    );
              },
            ),
            KoyzeSheetAction(
              icon: Icons.playlist_add_rounded,
              label: S.of(context).addToPlaylist,
              onTap: () {
                Navigator.pop(ctx);
                showPlaylistPicker(context: context, ref: ref, song: item);
              },
            ),
            KoyzeSheetAction(
              icon: Icons.favorite_border_rounded,
              label: S.of(context).favorite,
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  await ref.read(toggleFavoriteProvider)(item);
                } catch (error) {
                  if (!mounted) return;
                  showAppNotification(
                    '${S.of(context).favoriteFailed}: $error',
                    type: AppNotificationType.error,
                  );
                }
              },
            ),
            KoyzeSheetAction(
              icon: Icons.download_rounded,
              label: S.of(context).download,
              onTap: () {
                Navigator.pop(ctx);
                ref.read(downloadSongProvider)(item);
              },
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}

/// 结果行的序号列。
///
/// 正在播放的那一行把数字换成均衡器小图标：序号会随翻页和换关键词变化，
/// 播放位置不会——用一件不变的东西标出「就是这首」，比再叠一层高亮省地方。
class _ResultIndex extends StatelessWidget {
  const _ResultIndex({required this.index, required this.playing});

  final int index;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 26,
      child: Center(
        child: playing
            ? Icon(
                Icons.graphic_eq_rounded,
                size: 14,
                color: AppColors.accentOf(context),
              )
            : Text(
                '${index + 1}',
                style: TextStyle(
                  color: AppColors.mutedText(context).withValues(alpha: 0.85),
                  fontSize: 11,
                  height: 1.0,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
      ),
    );
  }
}

/// 时长列。未知时长（本地扫描前的文件、部分歌单）整格不占位。
class _DurationLabel extends StatelessWidget {
  const _DurationLabel({required this.duration});

  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (duration <= Duration.zero) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Text(
        formatTrackDuration(duration),
        style: TextStyle(
          color: AppColors.mutedText(context),
          fontSize: 11.5,
          height: 1.0,
          fontWeight: FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// `m:ss`，超过一小时才走 `h:mm:ss`。搜索结果里出现小时的只有长播客。
String formatTrackDuration(Duration duration) {
  final total = duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

/// 歌手分类里的一格：名字 + 归到这个名字下的歌。
class _ArtistGroup {
  _ArtistGroup(this.name);

  final String name;
  final List<MusicItem> songs = [];

  String? get artwork {
    for (final song in songs) {
      final art = song.artwork;
      if (art != null && art.isNotEmpty) return art;
    }
    return null;
  }

  String get platform => songs.isEmpty ? '' : songs.first.platform;

  String get source => songs.isEmpty ? '' : songs.first.source;
}

/// 专辑分类里的一格。同名专辑按第一个出现的条目取封面、歌手与 id。
class _AlbumGroup {
  _AlbumGroup(this.name);

  final String name;
  final List<MusicItem> songs = [];

  String? get artwork {
    for (final song in songs) {
      final art = song.artwork;
      if (art != null && art.isNotEmpty) return art;
    }
    return null;
  }

  String get artist {
    if (songs.isEmpty) return '';
    final names = splitArtistNames(songs.first.singer);
    return names.isEmpty ? songs.first.singer : names.first;
  }

  String? get albumId {
    for (final song in songs) {
      final id = song.albumId;
      if (id != null && id.isNotEmpty) return id;
    }
    return null;
  }

  String get platform => songs.isEmpty ? '' : songs.first.platform;

  String get source => songs.isEmpty ? '' : songs.first.source;
}

/// 结果行的分隔线外壳。线从封面右侧起笔，和 iOS 分组列表一致。
class _ResultRowShell extends StatelessWidget {
  const _ResultRowShell({required this.child, required this.showDivider});

  final Widget child;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        child,
        if (showDivider)
          Divider(
            height: 0.6,
            thickness: 0.6,
            indent: _searchContentInset + 46 + 16,
            endIndent: _searchContentInset,
            color: AppColors.cardBorder(context).withValues(alpha: 0.65),
          ),
      ],
    );
  }
}

/// 方形封面。没有封面时用一档浅填充 + 图标，而不是纯色块。
class _ArtworkTile extends StatelessWidget {
  const _ArtworkTile({
    required this.artwork,
    required this.size,
    required this.fallbackIcon,
  });

  final String? artwork;
  final double size;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.24);
    final hasArtwork = artwork != null && artwork!.isNotEmpty;
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.fill2(context),
            borderRadius: radius,
            border: Border.all(
              color: AppColors.cardBorder(context).withValues(alpha: 0.7),
              width: 0.6,
            ),
          ),
          child: hasArtwork
              ? ArtworkImage(
                  artwork!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _fallback(context),
                )
              : _fallback(context),
        ),
      ),
    );
  }

  Widget _fallback(BuildContext context) => Center(
    child: Icon(
      fallbackIcon,
      size: size * 0.42,
      color: AppColors.secondaryText(context),
    ),
  );
}

/// 搜索历史胶囊。Material 的 ActionChip 自带一层灰底和 8pt 圆角，夹在
/// 玻璃面板里像一个外来控件，这里改成与平台胶囊同族的写法。
class _HistoryChip extends StatelessWidget {
  const _HistoryChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final primary = AppColors.onScaffold(context);
    final borderRadius = BorderRadius.circular(17);
    return Material(
      color: primary.withValues(alpha: isDark ? 0.07 : 0.05),
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          // 用纵向内边距撑高而不是 height + alignment：后者会让胶囊在
          // Wrap 里占到整行宽。
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: Border.all(
              color: AppColors.cardBorder(context),
              width: 0.7,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: primary.withValues(alpha: 0.88),
              fontSize: 13,
              height: 1.0,
              fontWeight: FontWeight.w500,
              letterSpacing: -0.1,
            ),
          ),
        ),
      ),
    );
  }
}

/// 热搜行。前三名用强调色 + 更重的字重，其余回落到主文字色阶，靠数字
/// 列对齐形成节奏，不额外加徽标。
class _HotRow extends StatelessWidget {
  const _HotRow({
    required this.index,
    required this.label,
    required this.onTap,
  });

  final int index;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = AppColors.onScaffold(context);
    final accent = AppColors.accentOf(context);
    final top = index < 3;
    // 不加分隔线：十条通栏细线会把热搜压成一张表格。序号列本身就是节奏，
    // 行高留足、按压时整行浮起一层浅色就够了。
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '${index + 1}',
                    textAlign: TextAlign.left,
                    style: TextStyle(
                      color: top ? accent : primary.withValues(alpha: 0.66),
                      fontSize: top ? 15 : 14,
                      height: 1.0,
                      fontWeight: top ? FontWeight.w800 : FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primary.withValues(alpha: top ? 0.94 : 0.88),
                      fontSize: 14.5,
                      height: 1.0,
                      fontWeight: top ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
                Icon(
                  Icons.north_east_rounded,
                  size: 13,
                  color: AppColors.mutedText(context).withValues(alpha: 0.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 横屏网格用的紧凑结果行。
///
/// 同样的内容交给 [ListTile]，在 72pt 高的格子里会被 leading + trailing
/// 抢走大部分宽度，标题被压成 0 宽直接看不见。这里用 Row 自己排版：
/// 封面固定、标题吃掉剩余空间、动作按钮固定宽度。
class _CompactResultTile extends StatelessWidget {
  const _CompactResultTile({
    required this.item,
    required this.query,
    required this.isSonglist,
    required this.isFavorite,
    required this.showFavorite,
    required this.onTap,
    required this.onMore,
    this.localTag = false,
  });

  final MusicItem item;
  final String query;
  final bool isSonglist;
  final bool isFavorite;
  final bool showFavorite;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  /// 本地曲目：副题前加强调色「本地」，和同一节里的在线结果分开。
  final bool localTag;

  @override
  Widget build(BuildContext context) {
    final subtitle = isSonglist
        ? item.singer
        : '${item.singer}${item.album.isNotEmpty ? ' · ${item.album}' : ''}';
    return InkWell(
      onTap: onTap,
      onLongPress: onMore,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: AppColors.cardBorder(context).withValues(alpha: 0.22),
              width: 0.6,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            _ArtworkTile(
              artwork: item.artwork,
              size: 40,
              fallbackIcon: isSonglist
                  ? Icons.queue_music_rounded
                  : Icons.music_note_rounded,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HighlightedText(
                    text: item.name,
                    query: query,
                    style: TextStyle(
                      color: AppColors.onScaffold(context),
                      fontSize: 13.5,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  // 副标题不再单独做跳转：整行点击就是播放，行内再套一层
                  // 可点区域会把点击分成两个含义。
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: localTag
                        ? Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: S.of(context).localTag,
                                  style: TextStyle(
                                    color: AppColors.accentOf(context),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (subtitle.isNotEmpty)
                                  TextSpan(text: ' · $subtitle'),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.secondaryText(context),
                              fontSize: 11,
                              height: 1.2,
                            ),
                          )
                        : Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.secondaryText(context),
                              fontSize: 11,
                              height: 1.2,
                            ),
                          ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: _compactActionWidth,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (isSonglist)
                    const SizedBox(width: 48)
                  else if (showFavorite)
                    SizedBox(
                      width: 48,
                      child: FavoriteButton(
                        song: item,
                        isFavorite: isFavorite,
                        iconSize: 20,
                      ),
                    )
                  else
                    const SizedBox(width: 48),
                  SizedBox(
                    width: 48,
                    child: isSonglist
                        ? Center(
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: AppColors.mutedText(context),
                            ),
                          )
                        : FxIconButton(
                            tooltip: S.of(context).moreActions,
                            padding: const EdgeInsets.all(6),
                            icon: Icon(
                              Icons.more_vert_rounded,
                              color: AppColors.mutedText(context),
                              size: 18,
                            ),
                            onPressed: onMore,
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 把标题里命中搜索词的部分染成强调色。
///
/// 只做不区分大小写的子串匹配：搜索源返回的标题与用户输入未必同大小写，
/// 但字符顺序一致，逐个切片比拼正则更省事，也不用转义用户输入。
class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.query,
    required this.style,
  });

  final String text;
  final String query;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final needle = query.trim().toLowerCase();
    final haystack = text.toLowerCase();
    if (needle.isEmpty || !haystack.contains(needle)) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final accent = AppColors.accentOf(context);
    final spans = <TextSpan>[];
    var cursor = 0;
    while (cursor < text.length) {
      final hit = haystack.indexOf(needle, cursor);
      if (hit < 0) {
        spans.add(TextSpan(text: text.substring(cursor)));
        break;
      }
      if (hit > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, hit)));
      }
      final end = (hit + needle.length).clamp(hit, text.length);
      spans.add(
        TextSpan(
          text: text.substring(hit, end),
          style: TextStyle(color: accent, fontWeight: FontWeight.w700),
        ),
      );
      cursor = end;
    }
    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// 加载骨架：按真实结果行的骨架屏，比一个转圈更能说明「马上就有列表了」。
///
/// 整块共用一个 `AnimationController`，微光横扫由它驱动；行与行之间靠
/// 递减的不透明度拉开层次，让人一眼看出列表在往下延伸。
class _SearchSkeleton extends StatefulWidget {
  const _SearchSkeleton({this.rows = 6});

  final int rows;

  @override
  State<_SearchSkeleton> createState() => _SearchSkeletonState();
}

class _SearchSkeletonState extends State<_SearchSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  );
  var _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = reduceMotion(context);
    if (reduce == _reduced && (_reduced || _sweep.isAnimating)) return;
    _reduced = reduce;
    if (reduce) {
      // 减弱动效时不跑循环，停在中段让微光均匀分布。
      _sweep
        ..stop()
        ..value = 0.5;
    } else {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  // 每行长度固定不随机：骨架屏自己跳动比没有骨架还干扰。
  static const _titleFactors = [0.62, 0.48, 0.71, 0.54, 0.66, 0.44];
  static const _subFactors = [0.30, 0.24, 0.36, 0.27, 0.32, 0.22];

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark(context);
    final base = dark ? const Color(0xFF34343A) : const Color(0xFFDFDFE5);
    final glow = dark ? const Color(0xFF52525C) : const Color(0xFFFFFFFF);
    return AnimatedBuilder(
      animation: _sweep,
      // 子项只画实心块，颜色全交给遮罩上的横向渐变：整片列表共用一条扫光。
      // 让每个方块自带渐变的话，同一时刻每个块都亮在自己身上，看起来像一堆
      // 并排的斜纹，而不是一道光扫过列表。
      child: ListView.builder(
        primary: false,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        itemCount: widget.rows,
        itemBuilder: (context, index) => _SkeletonRow(
          titleFactor: _titleFactors[index % _titleFactors.length],
          subFactor: _subFactors[index % _subFactors.length],
          opacity: (1 - index * 0.09).clamp(0.56, 1.0),
        ),
      ),
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (rect) {
          // -0.25 → 1.25：光带从面板左外侧扫到右外侧，两端各留一段空转。
          final center = -0.25 + _sweep.value * 1.5;
          return LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [base, base, glow, base, base],
            stops: [
              0,
              (center - 0.15).clamp(0.0, 1.0),
              center.clamp(0.0, 1.0),
              (center + 0.15).clamp(0.0, 1.0),
              1,
            ],
          ).createShader(rect);
        },
        child: child,
      ),
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({
    required this.titleFactor,
    required this.subFactor,
    required this.opacity,
  });

  final double titleFactor;
  final double subFactor;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: Padding(
        // 与真实结果行同一条 gutter，加载态到结果态不会左右跳一下。
        padding: const EdgeInsets.fromLTRB(
          _searchContentInset,
          7,
          _searchContentInset,
          7,
        ),
        child: Row(
          children: [
            Container(
              width: AppSong.coverExtent,
              height: AppSong.coverExtent,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppSong.coverRadius),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonBar(widthFactor: titleFactor, height: 11),
                  const SizedBox(height: 8),
                  _SkeletonBar(widthFactor: subFactor, height: 9),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 按父级宽度的比例取长的骨架条。填充色是「占位符」，真实颜色来自外层
/// `ShaderMask` 的扫光，所以这里统一用不透明白。
class _SkeletonBar extends StatelessWidget {
  const _SkeletonBar({required this.widthFactor, required this.height});

  final double widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(height / 2),
          ),
        ),
      ),
    );
  }
}

/// 空结果 / 出错的统一版式：柔光徽标 + 标题 + 说明 + 可选动作。
class _SearchStatePanel extends StatelessWidget {
  const _SearchStatePanel({
    required this.icon,
    required this.title,
    required this.hint,
    this.tone,
    this.action,
  });

  final IconData icon;
  final String title;
  final String hint;
  final Color? tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final accent = tone ?? AppColors.accentOf(context);
    return Center(
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(30, 10, 30, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accent.withValues(alpha: 0.18),
                    accent.withValues(alpha: 0.04),
                  ],
                ),
                border: Border.all(
                  color: accent.withValues(alpha: 0.22),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.10),
                    blurRadius: 18,
                    spreadRadius: -6,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(icon, size: 25, color: accent.withValues(alpha: 0.9)),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.onScaffold(context),
                fontSize: 15,
                height: 1.3,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hint,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.mutedText(context),
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// 状态面板里的动作按钮。
///
/// 面板里只有一个动作，用实心 accent 胶囊给足点击优先级；淡底 + accent 字的
/// 淡描边在浅色主题里对比度只有 2.5:1，看着像禁用态。
class _PanelAction extends StatelessWidget {
  const _PanelAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    // 不直接用 colorScheme.onPrimary：浅色主题里它是白色，压在这个绿上只有
    // 2.4:1 对比度。按 accent 的明度自己挑墨色，换任何强调色都不会糊。
    final ink = ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : const Color(0xFF08130C);
    final radius = BorderRadius.circular(999);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: accent,
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.28),
                blurRadius: 14,
                spreadRadius: -4,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            child: Text(
              label,
              style: TextStyle(
                color: ink,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 快速导航的一格：分节 + 文案 + 条数（未知时为 null，不显示角标）。
class _QuickSpec {
  const _QuickSpec({
    required this.section,
    required this.label,
    required this.count,
  });

  final _FeedSection section;
  final String label;
  final int? count;
}

/// 聚合流顶部的分节快速导航：一排可横滑的圆角 chip，带条数角标。
///
/// 激活态用强调色实底 + 白字，其余是浅描边；点一下滚到对应分节，
/// 滚动时激活态也由正文反过来驱动。
class _QuickNavBar extends StatelessWidget {
  const _QuickNavBar({
    super.key,
    required this.specs,
    required this.active,
    required this.onSelected,
  });

  final List<_QuickSpec> specs;
  final _FeedSection active;
  final ValueChanged<_FeedSection> onSelected;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final accent = AppColors.accentOf(context);
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: _searchContentInset),
      itemCount: specs.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final spec = specs[index];
        final selected = spec.section == active;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onSelected(spec.section),
          child: AnimatedContainer(
            duration: motionDuration(context, MotionDuration.micro),
            curve: MotionCurve.easeOutQuart,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? accent
                  : AppColors.onScaffold(
                      context,
                    ).withValues(alpha: isDark ? 0.05 : 0.035),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? accent
                    : AppColors.cardBorder(context).withValues(alpha: 0.55),
                width: 0.9,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  spec.label,
                  maxLines: 1,
                  style: TextStyle(
                    color: selected
                        ? Colors.white
                        : AppColors.secondaryText(context),
                    fontSize: 12.5,
                    height: 1.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                  ),
                ),
                if (spec.count != null) ...[
                  const SizedBox(width: 5),
                  Text(
                    '${spec.count}',
                    maxLines: 1,
                    style: TextStyle(
                      color:
                          (selected
                                  ? Colors.white
                                  : AppColors.mutedText(context))
                              .withValues(alpha: selected ? 0.82 : 0.72),
                      fontSize: 11,
                      height: 1.0,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 聚合流分节头：粗标题 + 计数徽标 + 「查看全部 →」。
///
/// 只有还有没露出来的内容（或歌单还能翻页）时才给「查看全部」；挂在外层
/// 的 GlobalKey 就是快速导航和滚动定位用的锚点。
class _FeedSectionHeader extends StatelessWidget {
  const _FeedSectionHeader({
    super.key,
    required this.title,
    required this.count,
    this.onViewAll,
  });

  final String title;
  final int? count;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final isDark = AppColors.isDark(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _searchContentInset,
        18,
        _searchContentInset,
        8,
      ),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppColors.onScaffold(context),
              fontSize: 16,
              height: 1.0,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.18 : 0.13),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  color: accent,
                  fontSize: 11.5,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
          const Spacer(),
          if (onViewAll != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onViewAll,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    S.of(context).viewAll,
                    style: TextStyle(
                      color: accent,
                      fontSize: 12.5,
                      height: 1.0,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.arrow_forward_rounded, size: 15, color: accent),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 艺术家横滑条：圆形头像 + 名字，点进歌手页。
class _ArtistRail extends StatelessWidget {
  const _ArtistRail({
    super.key,
    required this.groups,
    required this.query,
    required this.onTap,
  });

  final List<_ArtistGroup> groups;
  final String query;
  final ValueChanged<_ArtistGroup> onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 112,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _searchContentInset),
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 16),
        itemBuilder: (context, index) {
          final group = groups[index];
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(group),
            child: SizedBox(
              width: 76,
              child: Column(
                children: [
                  ClipOval(
                    child: _ArtworkTile(
                      artwork: group.artwork,
                      size: 76,
                      fallbackIcon: Icons.person_rounded,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _HighlightedText(
                    text: group.name,
                    query: query,
                    style: TextStyle(
                      color: AppColors.secondaryText(context),
                      fontSize: 12,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 专辑横滑条：方形封面 + 名称 + 歌手，点进专辑页。
class _AlbumRail extends StatelessWidget {
  const _AlbumRail({
    super.key,
    required this.groups,
    required this.query,
    required this.onTap,
  });

  final List<_AlbumGroup> groups;
  final String query;
  final ValueChanged<_AlbumGroup> onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 150,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _searchContentInset),
        itemCount: groups.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final group = groups[index];
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(group),
            child: SizedBox(
              width: 104,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ArtworkTile(
                    artwork: group.artwork,
                    size: 104,
                    fallbackIcon: Icons.album_rounded,
                  ),
                  const SizedBox(height: 8),
                  _HighlightedText(
                    text: group.name,
                    query: query,
                    style: TextStyle(
                      color: AppColors.onScaffold(context),
                      fontSize: 12.5,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (group.artist.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      group.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.mutedText(context),
                        fontSize: 11,
                        height: 1.2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
