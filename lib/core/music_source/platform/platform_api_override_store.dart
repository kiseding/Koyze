/// 内置平台补丁的持久化与运行时查询。
///
/// 与导入平台一样，补丁要在任何 Provider 之前进内存：冷启动时四个内置源
/// 会立刻读取它来构造请求，晚一步就会用回默认接口。存储结构与
/// [PlatformApiOverride] 一一对应，坏掉的单条记录直接跳过。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../logging/app_log.dart';
import '../../storage/storage_service.dart';
import 'platform_api_catalog.dart';
import 'platform_api_config.dart';
import 'platform_api_edit.dart';

/// 进程内的补丁表。只做同步读写，磁盘交给 [PlatformApiOverrideStore]。
class PlatformApiOverrideRegistry {
  PlatformApiOverrideRegistry._();

  static final Map<String, PlatformApiOverride> _entries = {};

  static List<PlatformApiOverride> get overrides {
    final items = _entries.values.toList(growable: false);
    items.sort((a, b) => a.platformId.compareTo(b.platformId));
    return items;
  }

  static PlatformApiOverride? get(String platformId) => _entries[platformId];

  static bool contains(String platformId) => _entries.containsKey(platformId);

  /// 改过的展示名；没改过返回 null，由界面回落到内置文案。
  static String? name(String platformId) => _entries[platformId]?.name;

  static String? shortName(String platformId) =>
      _entries[platformId]?.shortName;

  static void hydrate(Iterable<PlatformApiOverride> items) {
    _entries
      ..clear()
      ..addEntries(items.map((item) => MapEntry(item.platformId, item)));
  }

  static void upsert(PlatformApiOverride item) {
    _entries[item.platformId] = item;
  }

  static bool remove(String platformId) => _entries.remove(platformId) != null;

  @visibleForTesting
  static void clearForTesting() => _entries.clear();
}

/// 取一个内置平台当前生效的配置（内置值、整份替换与本地补丁叠在一起）。
PlatformApi effectiveBuiltInPlatformApi(String platformId) {
  final base = builtInPlatformApis.firstWhere(
    (api) => api.platformId == platformId,
  );
  return PlatformApiOverrideRegistry.get(platformId)?.applyTo(base) ?? base;
}

/// 展示用的名字：补丁短名，或整份替换里的短名；都没改过返回 null。
String? builtInPlatformShortName(String platformId) {
  final entry = PlatformApiOverrideRegistry.get(platformId);
  return entry?.shortName ?? entry?.replacement?.shortName;
}

/// 完整名字，规则同上。
String? builtInPlatformName(String platformId) {
  final entry = PlatformApiOverrideRegistry.get(platformId);
  return entry?.name ?? entry?.replacement?.name;
}

/// 这个内置平台的请求配置是否被导入文件整份替换过。
bool builtInPlatformIsReplaced(String platformId) =>
    PlatformApiOverrideRegistry.get(platformId)?.replacement != null;

/// 所有内置平台当前生效的配置，顺序与目录一致。
List<PlatformApi> effectiveBuiltInPlatformApis() => [
  for (final api in builtInPlatformApis)
    effectiveBuiltInPlatformApi(api.platformId),
];

/// 内置平台补丁的持久化。
class PlatformApiOverrideStore {
  PlatformApiOverrideStore({StorageLoader? storage})
    : _storage = storage ?? (() => StorageService.instance);

  static const storageKey = 'platform_api_overrides_v1';
  static const storageVersion = 1;

  final StorageLoader _storage;

  /// 保存一份补丁。空补丁等同于恢复默认。
  Future<void> save(PlatformApiOverride override) async {
    if (!editableBuiltInPlatformIds.contains(override.platformId)) {
      throw PlatformApiEditException('「${override.platformId}」不支持在应用内修改接口。');
    }
    if (override.isEmpty) {
      await reset(override.platformId);
      return;
    }
    final existing = PlatformApiOverrideRegistry.get(override.platformId);
    PlatformApiOverrideRegistry.upsert(override);
    try {
      await _persist();
    } catch (error) {
      // 写盘失败就回滚，否则界面显示已保存、重启后又变回默认。
      if (existing == null) {
        PlatformApiOverrideRegistry.remove(override.platformId);
      } else {
        PlatformApiOverrideRegistry.upsert(existing);
      }
      throw PlatformApiEditException('保存失败：$error');
    }
  }

  Future<void> reset(String platformId) async {
    final existing = PlatformApiOverrideRegistry.get(platformId);
    if (existing == null) return;
    PlatformApiOverrideRegistry.remove(platformId);
    try {
      await _persist();
    } catch (error) {
      PlatformApiOverrideRegistry.upsert(existing);
      throw PlatformApiEditException('恢复默认失败：$error');
    }
  }

  Future<void> _persist() async {
    final storage = await _storage();
    final ok = await storage.setString(
      storageKey,
      encodePlatformApiOverrides(PlatformApiOverrideRegistry.overrides),
    );
    if (!ok) throw const PlatformApiEditException('本地存储写入失败。');
  }
}

String encodePlatformApiOverrides(List<PlatformApiOverride> overrides) {
  return jsonEncode({
    'version': PlatformApiOverrideStore.storageVersion,
    'overrides': overrides.map((item) => item.toJson()).toList(growable: false),
  });
}

List<PlatformApiOverride> decodePlatformApiOverrides(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  late final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException catch (error) {
    AppLog.instance.record(
      'platform_api_override.decode',
      'dropping corrupted list: ${error.message}',
      level: AppLogLevel.warning,
    );
    return const [];
  }
  final list = switch (decoded) {
    final List items => items,
    {'overrides': final List items} => items,
    _ => const <Object?>[],
  };
  final result = <PlatformApiOverride>[];
  for (final item in list) {
    final parsed = PlatformApiOverride.fromJson(item);
    if (parsed != null) result.add(parsed);
  }
  return result;
}
