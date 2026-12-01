import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/music_source/platform/music_platform.dart';
import '../../../core/music_source/platform/built_in_source_manager.dart';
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
    extends BuildlessNotifier<AsyncValue<List<LeaderboardCategory>>> {
  LeaderboardCategoriesNotifier([StorageLoader? storage])
    : _storage = storage ?? (() => StorageService.instance),
      super(const AsyncValue.loading()) {
    // A directly-constructed instance has no `build()`, so the load starts
    // here. Provider-hosted instances skip this and start in [build].
    if (storage != null) _startInit();
  }

  static const _cacheKey = 'leaderboard_categories_cache_v1';

  final StorageLoader _storage;
  Ref? _ref;
  bool _refreshing = false;
  bool _initStarted = false;
  Object? _lastSourceService;

  @override
  AsyncValue<List<LeaderboardCategory>> build() {
    _ref = ref;
    // 导入 / 删除平台（或修改内置配置）会重建音源服务。榜单分类也要跟着
    // 重取，否则用户在设置里导入汽水后回到榜单页仍只有原来四家，得重启。
    final service = ref.watch(musicSourceServiceProvider);
    if (_initStarted && !identical(service, _lastSourceService)) {
      unawaited(_refresh());
    }
    _lastSourceService = service;
    _startInit();
    return super.build();
  }

  void _startInit() {
    if (_initStarted) return;
    _initStarted = true;
    unawaited(_init());
  }

  Future<void> _init() async {
    final cached = await _loadCache();
    if (!mounted) return;
    if (cached.isNotEmpty) {
      publish(AsyncValue.data(cached));
      unawaited(_refresh());
    } else {
      await _refresh();
    }
  }

  /// 拉取最新榜单：成功覆盖状态并落盘；失败时若已有缓存则静默保留。
  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final builtIn = _ref?.read(builtInSourcesProvider);
      if (builtIn == null) return;
      final fresh = await builtIn.getAllLeaderboardCategories();
      if (!mounted) return;
      // getAllLeaderboardCategories 把单个平台的超时或异常当成空列表吞掉
      // （每个平台 12 秒）。如果拿回来的结果直接覆盖并落盘，一次网络抖动
      // 就会把那个平台的榜单从缓存里抹掉——酷我 41 个榜曾经因此整段消失，
      // 而且之后再启动永远只有另外两个平台。没拿到的平台沿用上一次的数据。
      final merged = _keepPlatformsMissingFrom(fresh);
      publish(AsyncValue.data(merged));
      await _persist(merged);
    } catch (error, stackTrace) {
      if (!mounted) return;
      if (value is! AsyncData) {
        publish(AsyncValue.error(error, stackTrace));
      }
    } finally {
      _refreshing = false;
    }
  }

  /// 这次没返回的平台，用上一次已经拿到的补回来。
  List<LeaderboardCategory> _keepPlatformsMissingFrom(
    List<LeaderboardCategory> fresh,
  ) {
    final previous = value.valueOrNull ?? const <LeaderboardCategory>[];
    if (previous.isEmpty) return fresh;
    if (fresh.isEmpty) return previous;
    final freshPlatforms = <String?>{
      for (final category in fresh) category.platform,
    };
    final missing = previous
        .where((category) => !freshPlatforms.contains(category.platform))
        .toList(growable: false);
    if (missing.isEmpty) return fresh;
    return [...fresh, ...missing];
  }

  /// 手动刷新入口（重试按钮 / 刷新按钮经 invalidate 重建也可）。
  Future<void> refresh() => _refresh();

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

  Future<void> _persist(List<LeaderboardCategory> categories) async {
    try {
      final storage = await _storage();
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
  bool _loadStarted = false;

  @override
  List<LeaderboardLayoutItem> build() {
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

  /// 用最新分类生成默认布局（仅当尚无布局时）。
  void ensureDefaultLayout(List<LeaderboardCategory> categories) {
    if (value.isNotEmpty) {
      _migrateOldDefaultOrder();
      _appendMissingPlatforms(categories);
      return;
    }
    const platformOrder = defaultPlatformOrder;
    final items = <LeaderboardLayoutItem>[];
    for (final platform in platformOrder) {
      final platformCategories = categories
          .where((c) => c.platform == platform)
          .toList();
      if (platformCategories.isEmpty) continue;
      items.add(
        LeaderboardLayoutItem(key: 'platform:$platform', hidden: false),
      );
      for (final category in platformCategories) {
        items.add(
          LeaderboardLayoutItem(key: 'category:${category.id}', hidden: false),
        );
      }
    }
    for (final platform in {
      for (final c in categories) c.platform,
    }.where((p) => p != null && !platformOrder.contains(p))) {
      items.add(
        LeaderboardLayoutItem(key: 'platform:$platform', hidden: false),
      );
    }
    publish(items);
    _persist();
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

  /// 已有布局时，把这次新出现的平台整块补到末尾。
  ///
  /// 新增音源（例如酷狗）不能让老用户看不到对应榜单，同时也不能打乱用户
  /// 自己调过的顺序与隐藏状态，所以只追加、不重排。
  void _appendMissingPlatforms(List<LeaderboardCategory> categories) {
    final known = value
        .where((item) => item.isPlatform)
        .map((item) => item.platformId)
        .whereType<String>()
        .toSet();
    final additions = <LeaderboardLayoutItem>[];

    void addPlatform(String platform) {
      if (known.contains(platform)) return;
      final platformCategories = categories
          .where((category) => category.platform == platform)
          .toList();
      if (platformCategories.isEmpty) return;
      known.add(platform);
      additions.add(
        LeaderboardLayoutItem(key: 'platform:$platform', hidden: false),
      );
      for (final category in platformCategories) {
        additions.add(
          LeaderboardLayoutItem(key: 'category:${category.id}', hidden: false),
        );
      }
    }

    for (final platform in defaultPlatformOrder) {
      addPlatform(platform);
    }
    for (final platform in {
      for (final category in categories)
        if (category.platform != null) category.platform!,
    }) {
      addPlatform(platform);
    }

    if (additions.isEmpty) return;
    publish([...value, ...additions]);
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
