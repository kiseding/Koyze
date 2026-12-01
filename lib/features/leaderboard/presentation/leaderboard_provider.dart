import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/music_source/platform/music_platform.dart';
import '../../../core/music_source/platform/built_in_source_manager.dart';
import '../../../core/music_source/platform/configured_platform.dart';
import '../../../core/state/buildless_notifier.dart';
import '../../../core/storage/storage_service.dart';
import '../../search/presentation/search_provider.dart';
import '../../player/domain/music_item.dart';
import '../../../core/logging/app_log.dart';

final builtInSourcesProvider = Provider<BuiltInSourceManager>((ref) {
  final musicSourceService = ref.watch(musicSourceServiceProvider);
  return musicSourceService.builtInSources;
});

// 排行榜分类列表：磁盘缓存优先（冷启动直接渲染上次的榜单），
// 后台拉取最新覆盖并落盘；失败且无缓存才进入错误态。
final leaderboardCategoriesProvider =
    NotifierProvider<
      LeaderboardCategoriesNotifier,
      AsyncValue<List<LeaderboardCategory>>
    >(LeaderboardCategoriesNotifier.new);

class LeaderboardCategoriesNotifier
    extends Notifier<AsyncValue<List<LeaderboardCategory>>> {
  LeaderboardCategoriesNotifier([StorageLoader? storage])
    : _storage = storage ?? (() => StorageService.instance);

  static const _cacheKey = 'leaderboard_categories_cache_v1';

  final StorageLoader _storage;
  BuiltInSourceManager? _sources;
  Map<String, List<LeaderboardCategory>> _local = const {};
  List<LeaderboardCategory>? _remote;
  Future<void>? _refreshing;
  int _generation = 0;

  @override
  AsyncValue<List<LeaderboardCategory>> build() {
    final sources = ref.watch(builtInSourcesProvider);
    // This notifier is kept alive when a watched dependency changes. Invalidate
    // requests started with the previous platform configuration before starting
    // a refresh for the new source set.
    _generation++;
    _refreshing = null;
    _sources = sources;
    // 本地目录以当前配置为准，无需等其它平台的网络请求；删除后也不从缓存补回。
    _local = {
      for (final platform in sources.all)
        if (platform case ConfiguredPlatform(
          :final localLeaderboardCategories?,
        ))
          platform.id: localLeaderboardCategories,
    };
    final previous = _remote;
    if (previous != null) _remote = _activeRemote(previous, sources);
    ref.onDispose(() {
      _generation++;
      _sources = null;
      _refreshing = null;
    });
    unawaited(refresh());
    return _currentData ?? const AsyncValue.loading();
  }

  AsyncValue<List<LeaderboardCategory>>? get _currentData {
    if (_remote == null && _local.values.every((list) => list.isEmpty)) {
      return null;
    }
    return AsyncValue.data([
      ...?_remote,
      for (final list in _local.values) ...list,
    ]);
  }

  List<LeaderboardCategory> _activeRemote(
    List<LeaderboardCategory> categories,
    BuiltInSourceManager sources,
  ) {
    final ids = sources.allIds.toSet()..removeAll(_local.keys);
    return categories.where((c) => ids.contains(c.platform)).toList();
  }

  /// 手动刷新并等待同一代的平台请求，不让较旧的结果覆盖新配置。
  Future<void> refresh() {
    final sources = _sources;
    if (sources == null) return Future.value();
    final generation = _generation;
    return _refreshing ??= Future.microtask(
      () => _refresh(sources, generation),
    );
  }

  Future<void> _refresh(BuiltInSourceManager sources, int generation) async {
    if (generation != _generation) return;
    try {
      if (_remote == null) {
        final cached = await _loadCache();
        if (generation != _generation) return;
        final retained = _activeRemote(cached, sources);
        if (retained.isNotEmpty) {
          _remote = retained;
          state = _currentData!;
        }
      }
      final fresh = await sources.getAllLeaderboardCategories();
      if (generation != _generation) return;
      final remote = _activeRemote(fresh, sources);
      final freshIds = {for (final category in remote) category.platform};
      // 单个平台超时只返回空列表：保留仍启用的平台上次拿到的榜单。
      final merged = [
        ...remote,
        for (final category in _remote ?? const <LeaderboardCategory>[])
          if (!freshIds.contains(category.platform)) category,
      ];
      _remote = merged;
      state = _currentData!;
      // 静态目录已随平台配置保存，分类缓存只保存需要从接口取回的榜单。
      await _persist(merged, generation);
    } catch (error, stackTrace) {
      if (generation == _generation && _currentData == null) {
        state = AsyncValue.error(error, stackTrace);
      }
    } finally {
      if (generation == _generation) _refreshing = null;
    }
  }

  Future<List<LeaderboardCategory>> _loadCache() async {
    try {
      final storage = await _storage();
      final raw = storage.getJsonList(_cacheKey);
      final list = <LeaderboardCategory>[];
      for (final item in raw) {
        final id = item['id']?.toString();
        final name = item['name']?.toString();
        if (id == null || id.isEmpty || name == null) continue;
        list.add(
          LeaderboardCategory(
            id: id,
            name: name,
            platform: item['platform']?.toString(),
            coverUrl: item['coverUrl']?.toString(),
          ),
        );
      }
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _persist(
    List<LeaderboardCategory> categories,
    int generation,
  ) async {
    try {
      final storage = await _storage();
      if (generation != _generation) return;
      await storage.setJsonList(_cacheKey, [
        for (final c in categories)
          {
            'id': c.id,
            'name': c.name,
            'platform': c.platform,
            'coverUrl': c.coverUrl,
          },
      ]);
    } catch (error) {
      AppLog.instance.record(
        'leaderboard.layout',
        'saving leaderboard layout failed: $error',
        level: AppLogLevel.info,
      );
    }
  }
}

/// 布局项：平台或具体榜单。
/// - [platform] 为 `platform:<id>`
/// - 榜单为 `category:<platform>:<id>`（与 LeaderboardCategory.id 一致）
class LeaderboardLayoutItem {
  const LeaderboardLayoutItem({required this.key, required this.hidden});

  final String key;
  final bool hidden;

  static const platformPrefix = 'platform:';
  static const categoryPrefix = 'category:';

  bool get isPlatform => key.startsWith(platformPrefix);
  bool get isCategory => key.startsWith(categoryPrefix);

  String? get platformId =>
      isPlatform ? key.substring(platformPrefix.length) : null;

  String? get categoryId =>
      isCategory ? key.substring(categoryPrefix.length) : null;

  LeaderboardLayoutItem copyWith({bool? hidden}) {
    return LeaderboardLayoutItem(key: key, hidden: hidden ?? this.hidden);
  }

  Map<String, dynamic> toJson() => {'key': key, 'hidden': hidden};

  factory LeaderboardLayoutItem.fromJson(Map<String, dynamic> json) {
    return LeaderboardLayoutItem(
      key: json['key']?.toString() ?? '',
      hidden: json['hidden'] == true,
    );
  }
}

/// 榜单页布局：平台与榜单的固定平台顺序及显隐。
final leaderboardLayoutProvider =
    NotifierProvider<LeaderboardLayoutNotifier, List<LeaderboardLayoutItem>>(
      LeaderboardLayoutNotifier.new,
    );

class LeaderboardLayoutNotifier
    extends BuildlessNotifier<List<LeaderboardLayoutItem>> {
  static const _key = 'leaderboard_layout_v1';
  static const _orderVersionKey = 'leaderboard_layout_order_version';
  static const _orderVersion = 2;
  static const defaultPlatformOrder = ['tx', 'kw', 'wy', 'kg'];

  LeaderboardLayoutNotifier({StorageLoader? storage})
    : _storage = storage ?? (() => StorageService.instance),
      super(const []) {
    // Direct instantiation (tests) has no provider to build, so the read
    // starts here; provider-hosted instances start it from [build].
    if (storage != null) _startLoad();
  }

  final StorageLoader _storage;
  int _generation = 0;
  bool _needsOrderMigration = false;
  Future<void>? _loading;

  @override
  List<LeaderboardLayoutItem> build() {
    _startLoad();
    ref.listen(leaderboardCategoriesProvider, (_, next) {
      if (next.hasValue) unawaited(_syncWithCategories());
    }, fireImmediately: true);
    return super.build();
  }

  void _startLoad() {
    _loading ??= _load();
  }

  Future<void> _syncWithCategories() async {
    // 先恢复用户设置；等待期间收到多次更新时，统一使用最新的分类。
    await _loading;
    if (!mounted) return;
    final categories = ref.read(leaderboardCategoriesProvider).valueOrNull;
    if (categories != null) ensureDefaultLayout(categories);
  }

  Future<void> _load() async {
    final generation = _generation;
    try {
      final storage = await _storage();
      final raw = storage.getJsonList(_key);
      _needsOrderMigration =
          (storage.getInt(_orderVersionKey) ?? 1) < _orderVersion;
      if (generation == _generation && raw.isNotEmpty) {
        publish(
          raw
              .map(LeaderboardLayoutItem.fromJson)
              .where((item) => item.key.isNotEmpty)
              .toList(),
        );
      }
    } catch (error) {
      AppLog.instance.record(
        'leaderboard.layout',
        'loading leaderboard layout failed: $error',
        level: AppLogLevel.info,
      );
    }
  }

  Future<void> _persist() async {
    final generation = ++_generation;
    try {
      await (await _storage()).setJsonList(
        _key,
        value.map((item) => item.toJson()).toList(),
      );
      await (await _storage()).setInt(_orderVersionKey, _orderVersion);
    } catch (_) {
      if (generation == _generation) {}
    }
  }

  /// 补齐新平台和榜单，保留已有布局记录及其显隐设置。
  void ensureDefaultLayout(List<LeaderboardCategory> categories) {
    if (categories.isEmpty) return;
    if (value.isNotEmpty) _migrateOldDefaultOrder();
    final grouped = <String, List<LeaderboardCategory>>{};
    for (final category in categories) {
      final platform = category.platform;
      if (platform != null) {
        grouped.putIfAbsent(platform, () => []).add(category);
      }
    }
    final keys = {for (final item in value) item.key};
    final items = <LeaderboardLayoutItem>[];

    void appendCharts(LeaderboardLayoutItem? header) {
      if (header == null) return;
      for (final category in grouped[header.platformId] ?? const []) {
        final key = 'category:${category.id}';
        if (keys.add(key)) {
          items.add(LeaderboardLayoutItem(key: key, hidden: header.hidden));
        }
      }
    }

    LeaderboardLayoutItem? header;
    for (final item in value) {
      if (item.isPlatform) {
        appendCharts(header);
        header = item;
      }
      items.add(item);
    }
    appendCharts(header);

    for (final platform in {...defaultPlatformOrder, ...grouped.keys}) {
      final key = 'platform:$platform';
      if (!grouped.containsKey(platform) || !keys.add(key)) continue;
      final header = LeaderboardLayoutItem(key: key, hidden: false);
      items.add(header);
      appendCharts(header);
    }
    if (items.length == value.length) return;
    publish(items);
    unawaited(_persist());
  }

  void _migrateOldDefaultOrder() {
    if (!_needsOrderMigration) return;
    _needsOrderMigration = false;
    final platforms = value
        .where((item) => item.isPlatform)
        .map((item) => item.platformId)
        .whereType<String>()
        .toList();
    // Only migrate the shipped legacy order. Custom platform orders remain
    // untouched; category order and hidden flags within each block are kept.
    if (platforms.length < 2 || platforms[0] != 'kw' || platforms[1] != 'tx') {
      _persist();
      return;
    }
    final blocks = <String, List<LeaderboardLayoutItem>>{};
    String? currentPlatform;
    for (final item in value) {
      if (item.isPlatform) currentPlatform = item.platformId;
      if (currentPlatform != null) {
        blocks.putIfAbsent(currentPlatform, () => []).add(item);
      }
    }
    final reordered = <LeaderboardLayoutItem>[];
    for (final platform in defaultPlatformOrder) {
      reordered.addAll(blocks.remove(platform) ?? const []);
    }
    for (final block in blocks.values) {
      reordered.addAll(block);
    }
    if (reordered.length == value.length) publish(reordered);
    _persist();
  }

  /// 平台总开关：连同其下所有榜单一起切换。
  ///
  /// 只切平台头是不够的：关掉时榜单还留在「显式可见」状态，再打开会得到
  /// 一个空平台；反过来，打开时只恢复平台头，其下的榜仍然是隐藏的。
  /// 用户点的是「这个平台要不要显示」，语义上就是整块。
  void setPlatformVisible(String platformId, bool visible) {
    _setHidden(
      (item) =>
          item.isPlatform && item.platformId == platformId ||
          item.isCategory &&
              item.categoryId?.startsWith('$platformId:') == true,
      !visible,
    );
  }

  /// 隐藏平台：隐藏平台头及其全部榜单。
  void hidePlatform(String platformId) => setPlatformVisible(platformId, false);

  void hideCategory(String categoryId) {
    _setHidden((item) => item.key == 'category:$categoryId', true);
  }

  void restoreItem(String key) {
    _setHidden((item) => item.key == key, false);
  }

  void restoreAll() {
    publish([for (final item in value) item.copyWith(hidden: false)]);
    _persist();
  }

  void _setHidden(bool Function(LeaderboardLayoutItem) match, bool hidden) {
    var changed = false;
    publish([
      for (final item in value)
        if (match(item) && item.hidden != hidden)
          (changed = true, item.copyWith(hidden: hidden)).$2
        else
          item,
    ]);
    if (changed) _persist();
  }
}

// 排行榜歌曲
final leaderboardSongsProvider = FutureProvider.family<List<MusicItem>, String>(
  (ref, leaderboardId) async {
    final builtIn = ref.watch(builtInSourcesProvider);
    // 从 categoryId 中提取平台信息
    // 格式: "platform:id"，如 "kw:93"
    final parts = leaderboardId.split(':');
    if (parts.length != 2) return [];
    final platformId = parts[0];
    final id = parts[1];
    return builtIn.getLeaderboardSongs(platformId, id);
  },
);
