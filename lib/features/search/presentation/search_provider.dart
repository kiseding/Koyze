import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/music_source_service.dart';
import '../../../core/state/buildless_notifier.dart';
import '../../../core/storage/storage_service.dart';
import '../../player/domain/music_item.dart';
import '../../custom_source/presentation/custom_source_provider.dart';
import '../../local_music/presentation/local_music_provider.dart';
import '../../local_music/presentation/scrape_provider.dart';
import '../../settings/presentation/imported_platform_provider.dart';
import '../../settings/presentation/platform_override_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../playlist/presentation/playlist_provider.dart';
import '../../nas/domain/nas_kind.dart';
import '../../nas/domain/nas_url.dart';
import '../../nas/presentation/nas_provider.dart';
import '../../source_check/presentation/source_check_provider.dart';
import '../../subsonic/presentation/subsonic_provider.dart';
import '../domain/local_song_search.dart';
import '../../../core/logging/app_log.dart';
import '../../../core/music_source/platform/built_in_source_manager.dart';
import '../../../core/music_source/platform/configured_platform.dart';
import '../../../core/music_source/platform/platform_api_override_store.dart';
import '../../../core/music_source/platform/tx_source.dart';

final musicSourceServiceProvider = Provider<MusicSourceService>((ref) {
  final customSourceService = ref.watch(customSourceServiceProvider);
  final subsonicService = ref.watch(subsonicServiceProvider);
  // 导入的平台与内置平台一样，都是元数据源。导入/删除后这个 Provider 会
  // 重建，搜索立刻看到新的平台集合。
  final importedPlatforms = ref.watch(importedPlatformsProvider);
  // 酷狗的本地补丁会改变地址与名称；保存后同样重建，避免继续用旧配置。
  ref.watch(platformApiOverridesProvider);
  final nasServices = {
    for (final kind in NasKind.values)
      kind: ref.watch(nasServiceProvider(kind)),
  };
  final service = MusicSourceService(
    customSourceService,
    sourceCheckPolicy: ref.watch(sourceCheckPolicyProvider),
    subsonicService: subsonicService,
    nasServices: nasServices,
    builtInSources: BuiltInSourceManager(
      platforms: [
        ...BuiltInSourceManager.builtInPlatforms(),
        for (final imported in importedPlatforms)
          ConfiguredPlatform(api: imported.api),
      ],
    ),
  );
  ref.onDispose(service.dispose);
  return service;
});

// 音源平台模型
class SearchSourceItem {
  final String id;
  final String name;

  SearchSourceItem({required this.id, required this.name});
}

// 搜索下拉 / 设置「默认搜索平台」共用这份列表。
// 所有自建音乐服务器对外只有一条 NAS，未连接时搜索会回退到全网。
final allSearchSourcesProvider = Provider<List<SearchSourceItem>>((ref) {
  final imported = ref.watch(importedPlatformsProvider);
  // 酷狗改名后，搜索来源胶囊与默认平台选择器要跟着换文案。
  ref.watch(platformApiOverridesProvider);
  return [
    SearchSourceItem(id: 'all', name: '全网'),
    SearchSourceItem(id: 'tx', name: builtInPlatformShortName('tx') ?? 'QQ'),
    SearchSourceItem(id: 'kw', name: builtInPlatformShortName('kw') ?? '酷我'),
    SearchSourceItem(id: 'wy', name: builtInPlatformShortName('wy') ?? '网易'),
    SearchSourceItem(id: 'kg', name: builtInPlatformShortName('kg') ?? '酷狗'),
    for (final platform in imported)
      SearchSourceItem(
        id: platform.id,
        name: platform.api.shortName.isEmpty
            ? platform.api.name
            : platform.api.shortName,
      ),
    SearchSourceItem(id: 'local', name: '本地'),
    SearchSourceItem(id: 'favorites', name: '收藏'),
    SearchSourceItem(id: 'subsonic', name: 'NAS'),
  ];
});

final searchQueryProvider = StateProvider<String>((ref) => '');

final searchSuggestionsProvider =
    NotifierProvider<SearchSuggestionsNotifier, SearchSuggestionsState>(
      SearchSuggestionsNotifier.new,
    );

class SearchSuggestionsState {
  const SearchSuggestionsState({
    this.query = '',
    this.sourceId = '',
    this.items = const [],
    this.isLoading = false,
  });

  final String query;
  final String sourceId;
  final List<SearchSuggestion> items;
  final bool isLoading;
}

class SearchSuggestionsNotifier extends BuildlessNotifier<SearchSuggestionsState> {
  SearchSuggestionsNotifier({
    Future<List<SearchSuggestion>> Function(String query, String sourceId)? load,
    String Function()? readSelectedSource,
  }) : _load = load,
       _readSelectedSource = readSelectedSource,
       super(const SearchSuggestionsState());

  Future<List<SearchSuggestion>> Function(String query, String sourceId)? _load;
  String Function()? _readSelectedSource;
  int _generation = 0;

  @override
  SearchSuggestionsState build() {
    _load ??= (query, sourceId) async {
      if (sourceId != 'tx') return const [];
      final source = ref.read(musicSourceServiceProvider).builtInSources.get('tx');
      return source is TxSource ? source.searchSuggestions(query) : const [];
    };
    _readSelectedSource ??= () => ref.read(selectedSourceIdProvider);
    ref.listen<String>(selectedSourceIdProvider, (previous, next) {
      if (next != value.sourceId) {
        _generation++;
        publish(SearchSuggestionsState(sourceId: next));
      }
    });
    ref.onDispose(() => _generation++);
    return super.build();
  }

  Future<void> suggest(String rawQuery) async {
    final query = rawQuery.trim();
    final generation = ++_generation;
    final sourceId = _readSelectedSource?.call() ?? '';
    if (query.isEmpty || sourceId != 'tx') {
      publish(SearchSuggestionsState(query: query, sourceId: sourceId));
      return;
    }
    publish(SearchSuggestionsState(
      query: query,
      sourceId: sourceId,
      isLoading: true,
    ));
    try {
      final items = await _load!(query, sourceId);
      if (!_owns(generation, query, sourceId)) return;
      publish(SearchSuggestionsState(
        query: query,
        sourceId: sourceId,
        items: items,
      ));
    } catch (_) {
      if (!_owns(generation, query, sourceId)) return;
      publish(SearchSuggestionsState(query: query, sourceId: sourceId));
    }
  }

  bool _owns(int generation, String query, String sourceId) =>
      mounted &&
      generation == _generation &&
      value.query == query &&
      value.sourceId == sourceId &&
      (_readSelectedSource?.call() ?? '') == sourceId;

  void reset() {
    _generation++;
    publish(const SearchSuggestionsState());
  }

  @override
  void onTeardown() {
    _generation++;
  }
}

/// 上次在搜索面板里手动选过的音源，持久化。
///
/// 和设置页的「默认搜索平台」分开：默认平台是"没选过时用哪个"，这里是
/// "上次我选了哪个"。两者冲突时以用户最近一次手动选择为准。
final lastSearchSourceProvider =
    NotifierProvider<LastSearchSourceNotifier, String>(
      LastSearchSourceNotifier.new,
    );

class LastSearchSourceNotifier extends Notifier<String> {
  // The storage seam is injectable for tests. `Notifier` cannot take
  // constructor arguments, so it is bound by a provider override instead of an
  // argument; the default is production storage.
  StorageLoader? _storageOverride;

  @override
  String build() {
    final storage = _storageOverride ?? (() => StorageService.instance);
    _load(storage);
    return '';
  }

  static const storageKey = 'last_search_source';

  StorageLoader get _storage =>
      _storageOverride ?? (() => StorageService.instance);

  Future<void> _load(StorageLoader storage) async {
    try {
      final value = (await storage()).getString(storageKey) ?? '';
      if (value.isNotEmpty && state.isEmpty) state = value;
    } catch (_) {
      // 读不到就保持空，仍然回落到默认平台。
    }
  }

  Future<void> remember(String id) async {
    if (id.isEmpty || id == state) return;
    state = id;
    try {
      await (await _storage()).setString(storageKey, id);
    } catch (_) {
      // 写失败不影响本次会话里的选择。
    }
  }
}

// 默认腾讯；设置页可改 defaultSearchPlatform 并同步到此。
// 未连接 NAS 时不能停在 subsonic，否则搜索会打空源。
final selectedSourceIdProvider = StateProvider<String>((ref) {
  void fallbackIfNasGone(bool connected) {
    if (!connected &&
        canonicalSearchPlatform(ref.controller.state) == 'subsonic') {
      ref.controller.state = 'all';
    }
  }

  ref.listen<bool>(subsonicConnectedProvider, (previous, next) {
    fallbackIfNasGone(_anyNasConnected(ref));
  });
  for (final kind in NasKind.values) {
    ref.listen<bool>(nasConnectedProvider(kind), (previous, next) {
      fallbackIfNasGone(_anyNasConnected(ref));
    });
  }
  final initialDefault = canonicalSearchPlatform(
    ref.watch(defaultSearchPlatformProvider),
  );
  // 上次手动选的源读盘是异步的，回来后补上；此时状态还停在默认平台上
  // 才套用，用户已经点过别的胶囊就不覆盖。
  ref.listen<String>(lastSearchSourceProvider, (previous, next) {
    if (next.isEmpty) return;
    final current = canonicalSearchPlatform(ref.controller.state);
    if (current != initialDefault) return;
    final wanted = canonicalSearchPlatform(next);
    if (wanted == current) return;
    if (wanted == 'subsonic' && !_anyNasConnected(ref)) return;
    ref.controller.state = wanted;
  });
  if (initialDefault == 'subsonic' && !_anyNasConnected(ref)) {
    return 'all';
  }
  return initialDefault;
});

// 搜索状态类
class SearchState {
  final List<MusicItem> items;
  final List<MusicItem> localMatches;
  final int page;
  final int generation;
  final bool isLoading;
  final bool hasMore;
  final String? error;
  final String query;
  final String sourceId;

  SearchState({
    this.items = const [],
    this.localMatches = const [],
    this.page = 1,
    this.generation = 0,
    this.isLoading = false,
    this.hasMore = true,
    this.error,
    this.query = '',
    this.sourceId = '',
  });

  SearchState copyWith({
    List<MusicItem>? items,
    List<MusicItem>? localMatches,
    int? page,
    int? generation,
    bool? isLoading,
    bool? hasMore,
    String? error,
    String? query,
    String? sourceId,
  }) {
    return SearchState(
      items: items ?? this.items,
      localMatches: localMatches ?? this.localMatches,
      page: page ?? this.page,
      generation: generation ?? this.generation,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      error: error,
      query: query ?? this.query,
      sourceId: sourceId ?? this.sourceId,
    );
  }
}

typedef SearchLoader =
    Future<List<MusicItem>> Function(String query, String sourceId, int page);

/// 本地完全匹配查询：返回标题与关键词完全一致的本地歌曲（最多 [limit] 首）。
typedef LocalMatchLoader =
    Future<List<MusicItem>> Function(String query, int limit);

class SearchNotifier extends BuildlessNotifier<SearchState> {
  /// Arguments are optional so `SearchNotifier.new` can back the provider.
  /// Tests pass a loader directly to exercise the state machine without a
  /// container; the provider injects the real loader from [build].
  SearchNotifier([
    SearchLoader? load,
    String Function()? readSelectedSource,
    LocalMatchLoader? loadLocalMatches,
  ]) : _loadOverride = load,
       _readSelectedSourceOverride = readSelectedSource,
       _loadLocalMatches = loadLocalMatches,
       _load = load ?? ((query, sourceId, page) async => const []),
       _readSelectedSource = readSelectedSource ?? (() => 'all'),
       super(SearchState());

  final SearchLoader? _loadOverride;
  final String Function()? _readSelectedSourceOverride;
  LocalMatchLoader? _loadLocalMatches;
  SearchLoader _load;
  String Function() _readSelectedSource;
  int _generation = 0;

  @override
  SearchState build() {
    if (_loadOverride == null) _load = _defaultSearchLoader(ref);
    if (_readSelectedSourceOverride == null) {
      _readSelectedSource = () => ref.read(selectedSourceIdProvider);
    }
    _loadLocalMatches ??= _loadLocalMusicMatches(ref);
    return super.build();
  }

  Future<void> search(String rawQuery) async {
    final query = rawQuery.trim();
    final generation = ++_generation;
    if (query.isEmpty) {
      publish(SearchState(generation: generation));
      return;
    }
    final sourceId = _readSelectedSource();
    publish(
      SearchState(
        generation: generation,
        isLoading: true,
        query: query,
        sourceId: sourceId,
      ),
    );
    if (sourceId != 'local' && sourceId != 'favorites') {
      unawaited(_loadSupplementalLocalMatches(generation, query, sourceId));
    }
    await _loadPage(
      generation: generation,
      query: query,
      sourceId: sourceId,
      page: 1,
      append: false,
    );
  }

  Future<void> loadMore() async {
    if (value.isLoading || !value.hasMore || value.query.isEmpty) return;
    final generation = value.generation;
    final query = value.query;
    final sourceId = value.sourceId;
    final page = value.page + 1;
    publish(value.copyWith(isLoading: true, error: null));
    await _loadPage(
      generation: generation,
      query: query,
      sourceId: sourceId,
      page: page,
      append: true,
    );
  }

  Future<void> _loadSupplementalLocalMatches(
    int generation,
    String query,
    String sourceId,
  ) async {
    final localMatches = await _loadLocalMatches?.call(query, 5) ?? const [];
    if (_owns(generation, query, sourceId)) {
      publish(value.copyWith(localMatches: localMatches));
    }
  }

  Future<void> _loadPage({
    required int generation,
    required String query,
    required String sourceId,
    required int page,
    required bool append,
  }) async {
    try {
      final results = await _load(query, sourceId, page);
      if (!_owns(generation, query, sourceId)) return;
      publish(
        value.copyWith(
          items: append ? [...value.items, ...results] : results,
          page: page,
          isLoading: false,
          hasMore: results.length >= 20,
          error: null,
        ),
      );
    } catch (error) {
      if (!_owns(generation, query, sourceId)) return;
      publish(value.copyWith(isLoading: false, error: error.toString()));
    }
  }

  bool _owns(int generation, String query, String sourceId) =>
      mounted &&
      generation == _generation &&
      value.generation == generation &&
      value.query == query &&
      value.sourceId == sourceId;

  void reset() {
    final generation = ++_generation;
    publish(SearchState(generation: generation));
  }

  @override
  void onTeardown() {
    _generation++;
  }
}

final searchStateProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);

/// 本地曲库的拼音索引，跨搜索复用。
final localSongSearchCacheProvider = Provider<LocalSongSearchCache>(
  (ref) => LocalSongSearchCache(),
);

SearchLoader _defaultSearchLoader(Ref ref) {
  final service = ref.watch(musicSourceServiceProvider);
  final searchCache = ref.watch(localSongSearchCacheProvider);
  return (query, sourceId, page) async {
    if (sourceId == 'local' || sourceId == 'favorites') {
      final library = await ref.read(localMusicLibraryProvider.future);
      await library.init();
      final sourceSongs = sourceId == 'local'
          ? library.songs
          : await ref.read(playlistServiceProvider).getAllSongs('favorites');
      final index = await searchCache.indexFor(sourceSongs);
      final matches = [for (final hit in index.search(query)) hit.song];
      final start = (page - 1) * 20;
      if (start >= matches.length) return const [];
      return matches.skip(start).take(20).toList();
    }
    if (sourceId == 'subsonic' || nasKindIds.contains(sourceId)) {
      return _searchConnectedNas(ref, query, page, service);
    }
    return service.search(
      query,
      customSourceId: sourceId,
      page: page,
      type: 'music',
    );
  };
}

bool _anyNasConnected(Ref ref) {
  if (ref.read(subsonicConnectedProvider)) return true;
  for (final kind in NasKind.values) {
    if (ref.read(nasConnectedProvider(kind))) return true;
  }
  return false;
}

Future<List<MusicItem>> _searchConnectedNas(
  Ref ref,
  String query,
  int page,
  MusicSourceService service,
) async {
  final store = await ref.read(musicScrapeStoreProvider.future);
  final results = <MusicItem>[];
  final seen = <String>{};

  Future<void> addAll(List<MusicItem> songs) async {
    for (final song in store.overlayAll(songs)) {
      if (seen.add(song.identityKey)) results.add(song);
    }
  }

  final subsonic = ref.read(subsonicServiceProvider);
  await subsonic.init();
  if (subsonic.isConnected) {
    await addAll(await subsonic.search(query, page: page, limit: 20));
  }
  for (final kind in NasKind.values) {
    final nas = ref.read(nasServiceProvider(kind));
    await nas.init();
    if (!nas.isConnected) continue;
    await addAll(await nas.search(query, page: page, limit: 20));
  }
  if (results.isEmpty) {
    return service.search(
      query,
      customSourceId: 'all',
      page: page,
      type: 'music',
    );
  }
  return results;
}

/// 本地补充结果：标题、歌手、专辑都参与匹配，支持拼音与首字母。
LocalMatchLoader _loadLocalMusicMatches(Ref ref) {
  final searchCache = ref.read(localSongSearchCacheProvider);
  return (String query, int limit) async {
    try {
      final library = await ref.read(localMusicLibraryProvider.future);
      await library.init();
      final index = await searchCache.indexFor(library.songs);
      return [for (final hit in index.search(query, limit: limit)) hit.song];
    } catch (error) {
      return const [];
    }
  };
}

// 搜索历史记录（持久化）
final searchHistoryProvider =
    NotifierProvider<SearchHistoryNotifier, List<String>>(
      SearchHistoryNotifier.new,
    );

class SearchHistoryNotifier extends BuildlessNotifier<List<String>> {
  SearchHistoryNotifier({StorageLoader? storage})
    : _storage = storage ?? (() => StorageService.instance),
      super(const []) {
    // Direct instantiation (tests) has no provider to build, so the read
    // starts here; provider-hosted instances start it from [build].
    if (storage != null) _startLoad();
  }

  final StorageLoader _storage;
  int _generation = 0;
  bool _loadStarted = false;

  @override
  List<String> build() {
    _startLoad();
    return super.build();
  }

  void _startLoad() {
    if (_loadStarted) return;
    _loadStarted = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    final generation = _generation;
    try {
      final storage = await _storage();
      final stored = storage.getStringList('search_history');
      if (generation == _generation) publish(stored);
    } catch (error) {
      AppLog.instance.record(
        'search.history',
        'loading search history failed: $error',
        level: AppLogLevel.info,
      );
    }
  }

  Future<void> add(String keyword) async {
    if (keyword.trim().isEmpty) return;
    ++_generation;
    final previous = value;
    final updated = [keyword, ...value.where((s) => s != keyword)];
    if (updated.length > 20) updated.removeRange(20, updated.length);
    publish(updated);
    try {
      await (await _storage()).setStringList('search_history', updated);
    } catch (_) {
      _rollbackIfCurrent(updated, previous);
      rethrow;
    }
  }

  Future<void> remove(String keyword) async {
    ++_generation;
    final previous = value;
    final updated = value.where((s) => s != keyword).toList();
    publish(updated);
    try {
      await (await _storage()).setStringList('search_history', updated);
    } catch (_) {
      _rollbackIfCurrent(updated, previous);
      rethrow;
    }
  }

  Future<void> clear() async {
    ++_generation;
    final previous = value;
    const updated = <String>[];
    publish(updated);
    try {
      await (await _storage()).setStringList('search_history', updated);
    } catch (_) {
      if (value.isEmpty) publish(previous);
      rethrow;
    }
  }

  Future<void> replaceAll(List<String> values) async {
    final normalized = <String>[];
    for (final entry in values) {
      final keyword = entry.trim();
      if (keyword.isEmpty || normalized.contains(keyword)) continue;
      normalized.add(keyword);
      if (normalized.length == 20) break;
    }
    ++_generation;
    final previous = value;
    publish(normalized);
    try {
      await (await _storage()).setStringList('search_history', normalized);
    } catch (_) {
      _rollbackIfCurrent(normalized, previous);
      rethrow;
    }
  }

  void applyCommitted(List<String> next) {
    ++_generation;
    publish(next);
  }

  /// Undoes an optimistic write, but only if no newer write replaced it while
  /// the storage call was in flight.
  void _rollbackIfCurrent(List<String> written, List<String> previous) {
    if (identical(value, written) || value == written) publish(previous);
  }
}

// 热搜词（从酷我获取）
final hotSearchProvider = FutureProvider<List<String>>((ref) async {
  final musicSourceService = ref.watch(musicSourceServiceProvider);
  final builtIn = musicSourceService.builtInSources;
  final kwSource = builtIn.get('kw');
  if (kwSource == null) return _defaultHotSearch;
  try {
    final dio = kwSource.createDioForService();
    final response = await dio.get(
      'https://search.kuwo.cn/r.s',
      queryParameters: {
        'client': 'kt',
        'rn': '20',
        'pn': '0',
        'type': 'bang',
        'data': 'content',
        'show_copyright_off': '0',
        'isbang': '1',
        'bangid': '93',
      },
    );
    final data = response.data;
    if (data is Map) {
      final list = data['musiclist'] as List?;
      if (list != null) {
        return list
            .take(20)
            .map((item) => (item as Map)['SONGNAME'] as String? ?? '')
            .where((s) => s.isNotEmpty)
            .toList();
      }
    }
  } catch (error) {
    AppLog.instance.record(
      'search.hot',
      'loading hot search terms failed, using defaults: $error',
      level: AppLogLevel.info,
    );
  }
  return _defaultHotSearch;
});

const _defaultHotSearch = [
  '周杰伦',
  '薛之谦',
  '陈奕迅',
  '林俊杰',
  '邓紫棋',
  '毛不易',
  '华晨宇',
  '李荣浩',
  '周深',
  '张杰',
];
