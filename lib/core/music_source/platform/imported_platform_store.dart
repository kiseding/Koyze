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
  });

  final PlatformApi api;
  final DateTime importedAt;

  /// `file` 或 `link`，只用于展示「从哪来的」。
  final String source;

  /// 文件名或链接主机名。
  final String origin;

  String get id => api.platformId;

  Map<String, dynamic> toJson() => {
    'api': api.toJson(),
    'importedAt': importedAt.toUtc().toIso8601String(),
    'source': source,
    if (origin.isNotEmpty) 'origin': origin,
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
      return ImportedPlatform(
        api: api,
        importedAt: importedAt,
        source: source,
        origin: origin,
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
  }) async {
    final api = parsePlatformApiJson(rawJson);
    return importApi(api, source: source, origin: origin);
  }

  /// 导入一份已解析的配置。同 id 视为更新。
  Future<ImportedPlatformOutcome> importApi(
    PlatformApi api, {
    required String source,
    String origin = '',
    DateTime? now,
  }) async {
    final outcomes = await importBatch(
      [api],
      source: source,
      origin: origin,
      now: now,
    );
    return outcomes.single;
  }

  Future<List<ImportedPlatformOutcome>> importBatch(
    List<PlatformApi> apis, {
    required String source,
    String origin = '',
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
    if (outcomes.isNotEmpty) await _commit(next.values.toList());
    return outcomes;
  });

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
