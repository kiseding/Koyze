/// 用户导入的平台。
///
/// 文件和链接导入后在同一处存盘并发布，所有使用方共享最新的平台集合。
/// 冷启动应在创建 ProviderContainer 之前还原持久化配置。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../logging/app_log.dart';
import '../../storage/storage_service.dart';
import 'platform_api_config.dart';
import 'platform_api_import.dart';

/// 一份被导入的平台，连同它的来历。
class ImportedPlatform {
  const ImportedPlatform({
    required this.api,
    required this.importedAt,
    this.source = 'file',
    this.origin = '',
    this.url = '',
  });

  final PlatformApi api;
  final DateTime importedAt;

  /// `file` 或 `link`，只用于展示「从哪来的」。
  final String source;

  /// 文件名或链接主机名。
  final String origin;

  /// 链接导入时的完整链接（「更新」按钮按它重新下载配置）。文件导入为空。
  final String url;

  String get id => api.platformId;

  Map<String, dynamic> toJson() => {
    'api': api.toJson(),
    'importedAt': importedAt.toUtc().toIso8601String(),
    'source': source,
    if (origin.isNotEmpty) 'origin': origin,
    if (url.isNotEmpty) 'url': url,
  };

  /// 存储里的单条记录。字段不全或校验不过时返回 null，由调用方跳过。
  static ImportedPlatform? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final apiRaw = raw['api'];
    if (apiRaw is! Map) return null;
    try {
      final api = parsePlatformApiMap(apiRaw.cast<String, dynamic>());
      final importedAt =
          DateTime.tryParse('${raw['importedAt'] ?? ''}') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final source = raw['source'] == 'link' ? 'link' : 'file';
      final origin = raw['origin'] is String ? raw['origin'] as String : '';
      final url = raw['url'] is String ? raw['url'] as String : '';
      return ImportedPlatform(
        api: api,
        importedAt: importedAt,
        source: source,
        origin: origin,
        url: url,
      );
    } on PlatformApiImportException catch (error) {
      debugPrint('[imported-platform] 跳过一条无效记录: ${error.message}');
      return null;
    }
  }
}

/// 进程内的导入平台表。
///
/// 只做同步读写，不碰磁盘；持久化交给 [ImportedPlatformStore]。这样
/// `canonicalSearchPlatform` 这类纯函数也能判断一个 id 是不是导入平台。
class ImportedPlatformRegistry {
  ImportedPlatformRegistry._();

  static final Map<String, ImportedPlatform> _entries = {};

  static final _changes = ValueNotifier<List<ImportedPlatform>>(const []);

  static ValueListenable<List<ImportedPlatform>> get changes => _changes;
  static List<ImportedPlatform> get platforms => _changes.value;

  static void _publish() {
    _changes.value = List.unmodifiable(_entries.values);
  }

  static ImportedPlatform? get(String id) => _entries[id];

  static bool contains(String id) => _entries.containsKey(id);

  /// 展示名优先用短名（搜索胶囊只有两三个字的位置）。
  static String? displayName(String id) {
    final entry = _entries[id];
    if (entry == null) return null;
    return entry.api.shortName.isEmpty ? entry.api.name : entry.api.shortName;
  }

  static String? fullName(String id) => _entries[id]?.api.name;

  /// 启动时整体还原。
  static void hydrate(Iterable<ImportedPlatform> items) {
    _entries
      ..clear()
      ..addEntries(items.map((item) => MapEntry(item.id, item)));
    _publish();
  }

  @visibleForTesting
  static void upsert(ImportedPlatform item) {
    _entries[item.id] = item;
    _publish();
  }

  @visibleForTesting
  static void clearForTesting() => hydrate(const []);
}

/// 导入结果：是新增还是覆盖了同 id 的旧版本。
class ImportedPlatformOutcome {
  const ImportedPlatformOutcome({
    required this.platform,
    required this.replaced,
  });

  final ImportedPlatform platform;
  final bool replaced;
}

/// 导入平台的持久化与增删。
class ImportedPlatformStore {
  ImportedPlatformStore({StorageLoader? storage, this.maxPlatforms = 20})
    : _storage = storage ?? (() => StorageService.instance);

  static const storageKey = 'imported_platforms_v1';
  static const storageVersion = 1;

  final StorageLoader _storage;
  final int maxPlatforms;

  // 所有写入共享队列，防止并行导入或删除用旧快照覆盖已保存的配置。
  static Future<void>? _pendingWrite;

  static Future<T> _write<T>(Future<T> Function() operation) {
    final pending = _pendingWrite;
    final result = pending == null
        ? Future<T>.sync(operation)
        : pending.then((_) => operation());
    late final Future<void> tail;
    void clear() {
      if (identical(_pendingWrite, tail)) _pendingWrite = null;
    }

    tail = result.then<void>(
      (_) => clear(),
      onError: (Object _, StackTrace _) => clear(),
    );
    _pendingWrite = tail;
    return result;
  }

  /// 从文件或链接的原文导入。
  Future<ImportedPlatformOutcome> importJson(
    String rawJson, {
    required String source,
    String origin = '',
    String url = '',
  }) async {
    final api = parsePlatformApiJson(rawJson);
    return importApi(api, source: source, origin: origin, url: url);
  }

  /// 导入一份已解析的配置。同 id 视为更新。
  Future<ImportedPlatformOutcome> importApi(
    PlatformApi api, {
    required String source,
    String origin = '',
    String url = '',
    DateTime? now,
  }) async {
    final outcomes = await importBatch(
      [api],
      source: source,
      origin: origin,
      url: url,
      now: now,
    );
    return outcomes.single;
  }

  Future<List<ImportedPlatformOutcome>> importBatch(
    List<PlatformApi> apis, {
    required String source,
    String origin = '',
    String url = '',
    DateTime? now,
  }) => _write(() async {
    final next = {
      for (final item in ImportedPlatformRegistry.platforms) item.id: item,
    };
    final importedAt = now ?? DateTime.now();
    final outcomes = <ImportedPlatformOutcome>[];
    for (final api in apis) {
      final item = ImportedPlatform(
        api: api,
        importedAt: importedAt,
        source: source,
        origin: origin,
        url: url,
      );
      outcomes.add(
        ImportedPlatformOutcome(
          platform: item,
          replaced: next.containsKey(item.id),
        ),
      );
      next[item.id] = item;
    }
    if (next.length > maxPlatforms) {
      throw PlatformApiImportException('最多只能导入 $maxPlatforms 个平台。');
    }
    if (outcomes.isNotEmpty) {
      await _commit(
        _applyImportOrder(next.values.toList(), [
          for (final api in apis) api.platformId,
        ]),
      );
    }
    return outcomes;
  });

  /// 让这次导入的平台按用户确认时的顺序落位。
  ///
  /// 注册表（以及其上的搜索来源、榜单平台胶囊）都按这里的列表顺序展示，
  /// 排一次序就全链路生效。规则：
  /// - 这组平台已经在列表里：整体移动到「组内最早出现的那一个」原位置，
  ///   组内顺序听用户的，其它平台相对顺序不变；
  /// - 全是新导入的：本来就追加在末尾，继续留在末尾，只是组内顺序听用户的。
  static List<ImportedPlatform> _applyImportOrder(
    List<ImportedPlatform> items,
    List<String> orderedIds,
  ) {
    final wanted = {for (final id in orderedIds) id};
    if (wanted.isEmpty) return items;
    final byId = {for (final item in items) item.id: item};
    final selected = [
      for (final id in orderedIds)
        if (byId[id] case final item?) item,
    ];
    if (selected.length <= 1) return items;
    final insertAt = items.indexWhere((item) => wanted.contains(item.id));
    if (insertAt < 0) return items;
    final head = <ImportedPlatform>[];
    final tail = <ImportedPlatform>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (wanted.contains(item.id)) continue;
      (i < insertAt ? head : tail).add(item);
    }
    return [...head, ...selected, ...tail];
  }

  /// Edit a snapshot without overwriting a concurrent import or deletion.
  Future<void> update(ImportedPlatform original, PlatformApi api) =>
      _write(() async {
        if (api.platformId != original.id ||
            !identical(ImportedPlatformRegistry.get(original.id), original)) {
          throw const PlatformApiImportException('配置已更新或删除，请重新打开编辑页。');
        }
        await _commit([
          for (final item in ImportedPlatformRegistry.platforms)
            if (identical(item, original))
              ImportedPlatform(
                api: api,
                importedAt: original.importedAt,
                source: original.source,
                origin: original.origin,
                url: original.url,
              )
            else
              item,
        ]);
      });

  Future<void> remove(String id) => _write(() async {
    if (!ImportedPlatformRegistry.contains(id)) return;
    await _commit([
      for (final item in ImportedPlatformRegistry.platforms)
        if (item.id != id) item,
    ]);
  });

  // ---- 跨设备同步 ----
  //
  // 远端应用的三个入口与上面的导入/删除走同一条写入队列（防止并行写入用旧
  // 快照互相覆盖），但**不**复用 [_commit]：它失败会抛异常，而同步流程里
  // 一条设置写不进去只该记日志，不该让整轮同步失败、cursor 不推进。

  /// 远端新增或更新一个平台。
  ///
  /// [importedAt] 用远端时间：它只用于展示「什么时候导进来的」，沿用本机
  /// 当前时间会让两台设备对同一份配置显示不同来源。
  Future<bool> upsertRemote(ImportedPlatform platform) => _write(() async {
    final next = <ImportedPlatform>[
      for (final item in ImportedPlatformRegistry.platforms)
        if (item.id != platform.id) item,
      platform,
    ];
    return _commitRemote(next);
  });

  Future<bool> removeRemote(String id) => _write(() async {
    if (!ImportedPlatformRegistry.contains(id)) return true;
    return _commitRemote([
      for (final item in ImportedPlatformRegistry.platforms)
        if (item.id != id) item,
    ]);
  });

  /// 用远端整份列表替换本地（快照回放）。
  ///
  /// 与本地列表完全相同时直接返回，避免每轮同步都重写一次存储、进而触发
  /// 一次无意义的变更通知。
  Future<bool> applyRemoteSnapshot(List<ImportedPlatform> platforms) =>
      _write(() async {
        if (_samePlatforms(ImportedPlatformRegistry.platforms, platforms)) {
          return true;
        }
        return _commitRemote(platforms);
      });

  static bool _samePlatforms(
    List<ImportedPlatform> a,
    List<ImportedPlatform> b,
  ) {
    if (a.length != b.length) return false;
    final byId = {for (final item in a) item.id: item};
    for (final item in b) {
      final local = byId[item.id];
      if (local == null) return false;
      if (!_samePlatformApi(local.api, item.api)) return false;
    }
    return true;
  }

  /// 只比「配置内容」，不比导入时间与来源——同一份配置从文件导入还是从链接
  /// 导入，对播放没有区别，比较它们只会让两端反复判定为「变了」。
  static bool _samePlatformApi(PlatformApi a, PlatformApi b) =>
      jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  /// 远端应用的写入：失败只记日志，返回 false 让调用方决定是否重试。
  ///
  /// 这里**[maxPlatforms] 不生效**：上限是「手动导入」的防呆，不适用于另一台
  /// 设备已经导入好的集合。若远端确实超出，宁可全收下也不静默丢配置——丢了
  /// 用户会看到「某台设备上的平台在另一台消失」。
  Future<bool> _commitRemote(List<ImportedPlatform> next) async {
    try {
      final storage = await _storage();
      await storage.setString(storageKey, encodeImportedPlatforms(next));
    } catch (error) {
      AppLog.instance.record(
        'imported_platform.sync',
        'applying remote platforms failed: $error',
        level: AppLogLevel.warning,
      );
      return false;
    }
    ImportedPlatformRegistry.hydrate(next);
    return true;
  }

  Future<void> _commit(List<ImportedPlatform> next) async {
    try {
      final storage = await _storage();
      final ok = await storage.setString(
        storageKey,
        encodeImportedPlatforms(next),
      );
      if (!ok) throw const PlatformApiImportException('本地存储写入失败。');
    } catch (error) {
      throw PlatformApiImportException('保存失败：$error');
    }
    ImportedPlatformRegistry.hydrate(next);
  }
}

String encodeImportedPlatforms(List<ImportedPlatform> platforms) {
  return jsonEncode({
    'version': ImportedPlatformStore.storageVersion,
    'platforms': platforms.map((item) => item.toJson()).toList(growable: false),
  });
}

/// 解析本地存储。坏掉的单条记录跳过，不让一条旧数据拖垮整个列表。
List<ImportedPlatform> decodeImportedPlatforms(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  late final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException catch (error) {
    AppLog.instance.record(
      'imported_platform.decode',
      'dropping corrupted list: ${error.message}',
      level: AppLogLevel.warning,
    );
    return const [];
  }

  final list = switch (decoded) {
    final List items => items,
    {'platforms': final List items} => items,
    _ => const <Object?>[],
  };
  final result = <ImportedPlatform>[];
  for (final item in list) {
    final parsed = ImportedPlatform.fromJson(item);
    if (parsed != null) result.add(parsed);
  }
  return result;
}
