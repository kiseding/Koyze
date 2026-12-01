/// 用户导入的平台。
///
/// 四家内置平台的配置是编译期常量；导入的平台是数据：从文件或链接读进来、
/// 存到本地、启动时还原。为了让「默认搜索平台」「搜索来源胶囊」这些同步
/// 读取的地方能立刻看到它们，内存里保留一份 [ImportedPlatformRegistry]，
/// 启动阶段在创建 ProviderContainer 之前就把它灌满——否则冷启动时上次选中的
/// 导入平台会因为「还不认识这个 id」被重置成 QQ。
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

  static List<ImportedPlatform> get platforms {
    final items = _entries.values.toList(growable: false);
    items.sort((a, b) => a.importedAt.compareTo(b.importedAt));
    return items;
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
  }

  static void upsert(ImportedPlatform item) {
    _entries[item.id] = item;
  }

  static bool remove(String id) => _entries.remove(id) != null;

  @visibleForTesting
  static void clearForTesting() => _entries.clear();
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
  }) async {
    final existing = ImportedPlatformRegistry.get(api.platformId);
    if (existing == null &&
        ImportedPlatformRegistry.platforms.length >= maxPlatforms) {
      throw PlatformApiImportException('最多只能导入 $maxPlatforms 个平台。');
    }

    final item = ImportedPlatform(
      api: api,
      importedAt: DateTime.now(),
      source: source,
      origin: origin,
    );
    ImportedPlatformRegistry.upsert(item);
    try {
      await _persist();
    } catch (error) {
      // 写盘失败就回滚内存，否则界面显示已导入、重启后又消失。
      if (existing == null) {
        ImportedPlatformRegistry.remove(item.id);
      } else {
        ImportedPlatformRegistry.upsert(existing);
      }
      throw PlatformApiImportException('保存失败：$error');
    }
    return ImportedPlatformOutcome(platform: item, replaced: existing != null);
  }

  Future<void> remove(String id) async {
    final existing = ImportedPlatformRegistry.get(id);
    if (existing == null) return;
    ImportedPlatformRegistry.remove(id);
    try {
      await _persist();
    } catch (error) {
      ImportedPlatformRegistry.upsert(existing);
      throw PlatformApiImportException('删除失败：$error');
    }
  }

  Future<void> _persist() async {
    final storage = await _storage();
    final ok = await storage.setString(
      storageKey,
      encodeImportedPlatforms(ImportedPlatformRegistry.platforms),
    );
    if (!ok) throw const PlatformApiImportException('本地存储写入失败。');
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
