import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../../core/state/buildless_notifier.dart';
import '../../player/domain/music_item.dart';
import '../../settings/presentation/imported_platform_provider.dart';
import 'search_provider.dart';

/// 歌单检索的结果。
///
/// 单曲走 [SearchNotifier]，歌单另开一份状态：两者的翻页节奏、空态文案和
/// 加载时机都不一样（歌单只在切到那一格时才发请求），塞进同一个 state
/// 会让「有没有结果」这件事变得歧义——用户停在单曲页时歌单是空的，
/// 但不能因此把整页判成无结果。
class SearchPlaylistState {
  const SearchPlaylistState({
    this.query = '',
    this.sourceId = '',
    this.items = const [],
    this.page = 1,
    this.isLoading = false,
    this.hasMore = true,
    this.loaded = false,
    this.error,
  });

  final String query;
  final String sourceId;
  final List<MusicItem> items;
  final int page;
  final bool isLoading;
  final bool hasMore;

  /// 这一轮关键词是否已经请求过（哪怕是空结果）。区分「还没查」和
  /// 「查过但没有」——否则空结果会在每次重建时重发一次请求。
  final bool loaded;
  final String? error;

  SearchPlaylistState copyWith({
    String? query,
    String? sourceId,
    List<MusicItem>? items,
    int? page,
    bool? isLoading,
    bool? hasMore,
    bool? loaded,
    String? error,
  }) {
    return SearchPlaylistState(
      query: query ?? this.query,
      sourceId: sourceId ?? this.sourceId,
      items: items ?? this.items,
      page: page ?? this.page,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      loaded: loaded ?? this.loaded,
      error: error,
    );
  }
}

typedef PlaylistSearchLoader =
    Future<List<MusicItem>> Function(String query, String sourceId, int page);

class SearchPlaylistNotifier extends BuildlessNotifier<SearchPlaylistState> {
  SearchPlaylistNotifier([PlaylistSearchLoader? load])
    : _loadOverride = load,
      _load = load ?? ((query, sourceId, page) async => const []),
      super(const SearchPlaylistState());

  final PlaylistSearchLoader? _loadOverride;
  PlaylistSearchLoader _load;
  int _generation = 0;

  /// 每页与单曲列表一致，翻页判定（返回满一页就还有下一页）才对得上。
  static const int pageSize = 20;

  @override
  SearchPlaylistState build() {
    if (_loadOverride == null) {
      _load = (query, sourceId, page) => ref
          .read(musicSourceServiceProvider)
          .search(
            query,
            customSourceId: sourceId,
            page: page,
            limit: pageSize,
            type: 'songlist',
          );
    }
    return super.build();
  }

  /// 拉取一轮歌单结果。同一关键词 + 同一来源已经查过就直接返回，
  /// 界面每次重建都调它也不会重复发请求。
  Future<void> search(String rawQuery, String sourceId) async {
    final query = rawQuery.trim();
    if (query.isEmpty) {
      reset();
      return;
    }
    if (value.loaded &&
        value.query == query &&
        value.sourceId == sourceId &&
        (value.items.isNotEmpty || value.isLoading)) {
      return;
    }
    final generation = ++_generation;
    publish(
      SearchPlaylistState(
        query: query,
        sourceId: sourceId,
        isLoading: true,
      ),
    );
    await _loadPage(
      generation: generation,
      query: query,
      sourceId: sourceId,
      page: 1,
      append: false,
    );
  }

  Future<void> loadMore() async {
    if (value.isLoading || !value.hasMore || !value.loaded) return;
    final generation = value.query.isEmpty ? ++_generation : _generation;
    publish(value.copyWith(isLoading: true, error: null));
    await _loadPage(
      generation: generation,
      query: value.query,
      sourceId: value.sourceId,
      page: value.page + 1,
      append: true,
    );
  }

  Future<void> _loadPage({
    required int generation,
    required String query,
    required String sourceId,
    required int page,
    required bool append,
  }) async {
    try {
      final items = await _load(query, sourceId, page);
      if (!_owns(generation, query, sourceId)) return;
      publish(
        value.copyWith(
          items: append ? [...value.items, ...items] : items,
          page: page,
          isLoading: false,
          hasMore: items.length >= pageSize,
          loaded: true,
          error: null,
        ),
      );
    } catch (error) {
      if (!_owns(generation, query, sourceId)) return;
      publish(
        value.copyWith(
          isLoading: false,
          hasMore: false,
          loaded: true,
          error: error.toString(),
        ),
      );
    }
  }

  bool _owns(int generation, String query, String sourceId) =>
      mounted &&
      generation == _generation &&
      value.query == query &&
      value.sourceId == sourceId;

  void reset() {
    _generation++;
    publish(const SearchPlaylistState());
  }

  @override
  void onTeardown() {
    _generation++;
  }
}

final searchPlaylistProvider =
    NotifierProvider<SearchPlaylistNotifier, SearchPlaylistState>(
      SearchPlaylistNotifier.new,
    );

/// 当前音源是否声明了歌单检索接口。
///
/// 平台能力完全来自导入的配置：没有 `songListSearch` 的平台不该出现
/// 「歌单」这一格，否则点进去永远是空列表，用户会以为歌单搜不到。
/// 判断不认平台 id，只看配置里有没有这条接口。
final searchSourceSupportsPlaylistsProvider = Provider<bool>((ref) {
  final sourceId = ref.watch(selectedSourceIdProvider);
  final platforms = ref.watch(importedPlatformsProvider);
  bool declares(ImportedPlatform platform) =>
      platform.api.calls.any((call) => call.id == 'songListSearch');
  if (sourceId == 'all') return platforms.any(declares);
  return platforms.any((platform) => platform.id == sourceId && declares(platform));
});
