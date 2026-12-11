import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/io/bounded_input.dart';
import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../../core/storage/storage_service.dart';
import '../../custom_source/domain/custom_source.dart';
import '../../custom_source/domain/custom_source_service.dart';
import '../../custom_source/domain/source_script_safety.dart' as script_safety;
import '../../nas/domain/nas_url.dart';
import '../../playlist/data/playlist_repository.dart';
import '../../playlist/domain/playlist.dart';
import '../../playlist/domain/playlist_service.dart';
import '../../sync/domain/syncable_settings.dart';
import '../presentation/settings_provider.dart';

const backupKeys = {
  'version',
  'timestamp',
  'playlists',
  'search_history',
  'theme_mode',
  'audio_quality',
  'download_quality',
  'wifi_only_download',
  'auto_resume_playback',
  'default_search_platform',
  'additional_settings',
  // v2 起补上的用户内容：评分、导入平台、AI 定时、推荐调校、播放历史、
  // 可播放曲目、均衡器、扫描规则、刮削身份。
  'ratings',
  'imported_platforms',
  'ai_schedules',
  'recommendation_tuning',
  'play_history',
  'playable_songs',
  'equalizer_settings',
  'local_scan_rules',
  'music_scrape',
};

/// 这些设置项在备份里已有独立顶层字段（保持与旧备份兼容），不再重复进
/// `additional_settings`。其余可同步项统一由 [kSyncableSettings] 派生。
const Set<String> kTopLevelBackupSettingKeys = <String>{
  'audio_quality',
  'download_quality',
  'wifi_only_download',
  'auto_resume_playback',
  'default_search_platform',
};

final class BackupLimits {
  const BackupLimits({
    this.maximumPlaylists = 500,
    this.maximumSongsPerPlaylist = 5000,
    this.maximumTotalSongs = 20000,
    this.maximumHistoryItems = 20,
    this.maximumHistoryStringLength = 64 * 1024,
    this.maximumPlayHistoryItems = 5000,
    this.maximumPlayableSongs = 200,
    this.maximumImportedPlatforms = 20,
    this.jsonBudget = const JsonBudget(),
  });

  static const int maximumFileBytes = 8 * 1024 * 1024;

  final int maximumPlaylists;
  final int maximumSongsPerPlaylist;
  final int maximumTotalSongs;
  final int maximumHistoryItems;
  final int maximumHistoryStringLength;
  final int maximumPlayHistoryItems;
  final int maximumPlayableSongs;
  final int maximumImportedPlatforms;
  final JsonBudget jsonBudget;
}

final class BackupData {
  const BackupData({
    required this.version,
    required this.timestamp,
    required this.playlists,
    required this.searchHistory,
    required this.themeMode,
    required this.audioQuality,
    required this.downloadQuality,
    required this.wifiOnlyDownload,
    this.autoResumePlayback = false,
    this.defaultSearchPlatform = 'all',
    this.additionalSettings = const {},
    this.ratings = const {},
    this.importedPlatforms = const [],
    this.aiSchedules = const [],
    this.recommendationTuning = const {},
    this.playHistory = const [],
    this.playableSongs = const {},
    this.equalizerSettings = const {},
    this.localScanRules = const {},
    this.musicScrape = const [],
  });

  final int version;
  final String? timestamp;
  final List<Playlist> playlists;
  final List<String> searchHistory;
  final ThemeMode themeMode;
  final AudioQualityOption audioQuality;
  final AudioQualityOption downloadQuality;
  final bool wifiOnlyDownload;
  final bool autoResumePlayback;
  final String defaultSearchPlatform;
  final Map<String, dynamic> additionalSettings;

  /// 用户内容（与设置分开存，恢复时会话级重建而非简单写键）。
  final Map<String, int> ratings;
  final List<Map<String, dynamic>> importedPlatforms;
  final List<Map<String, dynamic>> aiSchedules;
  final Map<String, dynamic> recommendationTuning;
  final List<Map<String, dynamic>> playHistory;
  final Map<String, dynamic> playableSongs;
  final Map<String, dynamic> equalizerSettings;
  final Map<String, dynamic> localScanRules;
  final List<Map<String, dynamic>> musicScrape;
}

final class BackupRestoreException implements Exception {
  const BackupRestoreException(this.original, this.compensation);

  final Object original;
  final Object compensation;

  @override
  String toString() =>
      'BackupRestoreException(original: $original, compensation: $compensation)';
}

PlaylistSnapshot decodeBackupPlaylists(Map<String, dynamic> backup) {
  final encoded = jsonEncode(backup);
  return PlaylistSnapshot(
    schemaVersion: 1,
    playlists: decodeBackup(encoded).playlists,
  );
}

Future<void> restoreBackupPlaylists(
  Map<String, dynamic> backup,
  Future<void> Function(List<Playlist>) replaceAll,
) async {
  final snapshot = decodeBackupPlaylists(backup);
  await replaceAll(snapshot.playlists);
}

BackupData decodeBackup(
  String source, {
  BackupLimits limits = const BackupLimits(),
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    rethrow;
  }
  _validateBackupJsonBudget(decoded, limits.jsonBudget);
  if (decoded is! Map) {
    throw const FormatException('backup root must be an object');
  }
  final root = Map<String, dynamic>.from(
    decoded.map((key, value) => MapEntry(key.toString(), value)),
  );
  for (final key in root.keys) {
    if (!backupKeys.contains(key)) {
      throw FormatException('unknown backup key: $key');
    }
  }
  if (root['version'] != 1) {
    throw const FormatException('backup version must be 1');
  }
  if (!root.containsKey('playlists') || root['playlists'] == null) {
    throw const FormatException('backup playlists are required');
  }

  final playlistsValue = root['playlists'];
  final snapshotObject = playlistsValue is List
      ? <String, dynamic>{'schemaVersion': 1, 'playlists': playlistsValue}
      : playlistsValue;
  if (snapshotObject is! Map) {
    throw const FormatException('backup playlists must be a list or snapshot');
  }
  final snapshot = const PlaylistSnapshotCodec().decode(
    jsonEncode(snapshotObject),
  );
  if (snapshot.playlists.length > limits.maximumPlaylists) {
    throw FormatException(
      'backup exceeds maximum playlists (${limits.maximumPlaylists})',
    );
  }
  var totalSongs = 0;
  for (final playlist in snapshot.playlists) {
    if (playlist.songs.length > limits.maximumSongsPerPlaylist) {
      throw FormatException(
        'playlist ${playlist.id} exceeds maximum songs per playlist',
      );
    }
    totalSongs += playlist.songs.length;
  }
  if (totalSongs > limits.maximumTotalSongs) {
    throw FormatException(
      'backup exceeds maximum total songs (${limits.maximumTotalSongs})',
    );
  }

  final searchHistory = _decodeSearchHistory(
    root['search_history'],
    limits: limits,
  );
  final themeMode = _decodeThemeMode(root['theme_mode']);
  final audioQuality = _decodeAudioQuality(
    root['audio_quality'],
    'audio_quality',
  );
  final downloadQuality = _decodeAudioQuality(
    root['download_quality'],
    'download_quality',
  );
  final wifiOnlyDownload = _decodeWifiOnly(root['wifi_only_download']);
  final autoResumePlayback = _decodeBool(
    root['auto_resume_playback'],
    field: 'auto_resume_playback',
    fallback: false,
  );
  final defaultSearchPlatform = _decodeSearchPlatform(
    root['default_search_platform'],
  );
  final additionalSettings = _decodeAdditionalSettings(
    root['additional_settings'],
  );
  final ratings = _decodeRatings(root['ratings']);
  final importedPlatforms = _decodeMapList(
    root['imported_platforms'],
    'imported_platforms',
    maximum: limits.maximumImportedPlatforms,
  );
  final aiSchedules = _decodeMapList(root['ai_schedules'], 'ai_schedules');
  final recommendationTuning = _decodeMap(
    root['recommendation_tuning'],
    'recommendation_tuning',
  );
  final playHistory = _decodeMapList(
    root['play_history'],
    'play_history',
    maximum: limits.maximumPlayHistoryItems,
  );
  final playableSongs = _decodeMap(root['playable_songs'], 'playable_songs');
  final equalizerSettings = _decodeMap(
    root['equalizer_settings'],
    'equalizer_settings',
  );
  final localScanRules = _decodeMap(root['local_scan_rules'], 'local_scan_rules');
  final musicScrape = _decodeMapList(root['music_scrape'], 'music_scrape');
  final timestamp = root['timestamp'];
  if (timestamp != null && timestamp is! String) {
    throw const FormatException('timestamp must be a string');
  }

  return BackupData(
    version: 1,
    timestamp: timestamp as String?,
    playlists: snapshot.playlists,
    searchHistory: searchHistory,
    themeMode: themeMode,
    audioQuality: audioQuality,
    downloadQuality: downloadQuality,
    wifiOnlyDownload: wifiOnlyDownload,
    autoResumePlayback: autoResumePlayback,
    defaultSearchPlatform: defaultSearchPlatform,
    additionalSettings: additionalSettings,
    ratings: ratings,
    importedPlatforms: importedPlatforms,
    aiSchedules: aiSchedules,
    recommendationTuning: recommendationTuning,
    playHistory: playHistory,
    playableSongs: playableSongs,
    equalizerSettings: equalizerSettings,
    localScanRules: localScanRules,
    musicScrape: musicScrape,
  );
}

/// 评分表：`{songId: 0..5}`。
///
/// 只保留合法范围，非法条目跳过而不是整份失败——评分是「能救多少救多少」的
/// 数据，为一条脏数据拒绝整份备份不划算。
Map<String, int> _decodeRatings(Object? raw) {
  if (raw == null) return const {};
  if (raw is! Map) {
    throw const FormatException('ratings must be an object');
  }
  final result = <String, int>{};
  for (final entry in raw.entries) {
    final id = entry.key.toString().trim();
    final value = entry.value;
    if (id.isEmpty) continue;
    final rating = value is num ? value.toInt() : int.tryParse('$value');
    if (rating == null || rating < 0 || rating > 5) continue;
    result[id] = rating;
  }
  return Map.unmodifiable(result);
}

Map<String, dynamic> _decodeMap(Object? raw, String field) {
  if (raw == null) return const {};
  if (raw is! Map) throw FormatException('$field must be an object');
  return Map<String, dynamic>.from(raw);
}

List<Map<String, dynamic>> _decodeMapList(
  Object? raw,
  String field, {
  int? maximum,
}) {
  if (raw == null) return const [];
  if (raw is! List) throw FormatException('$field must be a list');
  if (maximum != null && raw.length > maximum) {
    throw FormatException('$field exceeds $maximum items');
  }
  final result = <Map<String, dynamic>>[];
  for (final item in raw) {
    if (item is! Map) throw FormatException('$field items must be objects');
    result.add(Map<String, dynamic>.from(item));
  }
  return List.unmodifiable(result);
}

Map<String, dynamic> _decodeAdditionalSettings(Object? raw) {
  if (raw == null) return const {};
  if (raw is! Map) {
    throw const FormatException('additional_settings must be an object');
  }
  return Map<String, dynamic>.from(raw);
}

List<String> _decodeSearchHistory(Object? raw, {required BackupLimits limits}) {
  if (raw == null) return const [];
  if (raw is! List) {
    throw const FormatException('search_history must be a list');
  }
  if (raw.length > limits.maximumHistoryItems) {
    throw FormatException(
      'search_history exceeds ${limits.maximumHistoryItems} items',
    );
  }
  final history = <String>[];
  for (final item in raw) {
    if (item is! String || item.isEmpty) {
      throw const FormatException(
        'search_history items must be non-empty strings',
      );
    }
    if (item.length > limits.maximumHistoryStringLength) {
      throw FormatException(
        'search_history item exceeds ${limits.maximumHistoryStringLength} chars',
      );
    }
    history.add(item);
  }
  return List.unmodifiable(history);
}

ThemeMode _decodeThemeMode(Object? raw) {
  if (raw == null) return ThemeMode.system;
  if (raw is! int || raw < 0 || raw >= ThemeMode.values.length) {
    throw const FormatException('theme_mode must be a valid ThemeMode index');
  }
  return ThemeMode.values[raw];
}

AudioQualityOption _decodeAudioQuality(Object? raw, String field) {
  if (raw == null) {
    return field == 'download_quality'
        ? AudioQualityOption.high
        : AudioQualityOption.high;
  }
  if (raw is! int || raw < 0 || raw >= AudioQualityOption.values.length) {
    throw FormatException('$field must be a valid AudioQualityOption index');
  }
  return AudioQualityOption.values[raw];
}

bool _decodeWifiOnly(Object? raw) {
  if (raw == null) return true;
  if (raw is! bool) {
    throw const FormatException('wifi_only_download must be a bool');
  }
  return raw;
}

bool _decodeBool(Object? raw, {required String field, required bool fallback}) {
  if (raw == null) return fallback;
  if (raw is! bool) throw FormatException('$field must be a bool');
  return raw;
}

String _decodeSearchPlatform(Object? raw) {
  // 旧备份里可能写着已不再内置的平台 id（tx/kw/wy/kg）。应用不内置平台，
  // 这些 id 现在无效，回落到全网而不是让整份备份无法恢复。
  if (raw is! String) return defaultSearchPlatform;
  return canonicalSearchPlatform(raw);
}

final class BackupRestoreCoordinator {
  BackupRestoreCoordinator({
    required this._storage,
    required this._playlists,
    required this._publishCommitted,
  });

  final StorageService _storage;
  final PlaylistService _playlists;
  final void Function(BackupData) _publishCommitted;

  static final _preferenceKeys = {
    'search_history',
    'theme_mode',
    'audio_quality',
    'download_quality',
    'wifi_only_download',
    'auto_resume_playback',
    'default_search_platform',
    'leaderboard_layout_v1',
    'leaderboard_layout_order_version',
    'local_music_dirs_v1',
    'local_music_download_dir_v1',
    'local_music_android_mediastore_enabled_v1',
    'custom_sources',
    'app_language',
    // v2 新增：同步目录里的其余设置，以及用户内容。
    ...kSyncableSettingKeys,
    'sync_ratings_v1',
    'imported_platforms_v1',
    'ai_schedules_v1',
    'recommendation_tuning_v1',
    'play_history_v1',
    'playable_songs_v1',
    'equalizer_settings_v1',
    'local_scan_rules_v1',
    'music_scrape_v1',
  };

  /// `additional_settings` 允许写的键。
  ///
  /// 白名单而不是「照单全收」：备份文件来自外部，若允许任意键名，一份构造过的
  /// 备份就能把 `subsonic_config`、`ai_config` 这类带着地址与凭据的偏好盖掉。
  /// 这里只放行设置目录里的项，加上历史版本里就已经在备份中的几个。
  static final Set<String> _additionalSettingKeys = {
    ...kSyncableSettingKeys,
    'leaderboard_layout_order_version',
    'local_music_dirs_v1',
    'local_music_download_dir_v1',
    'custom_sources',
  };

  Future<void> restore(BackupData data) async {
    final previousPreferences = _storage.snapshot(_preferenceKeys);
    final previousPlaylists = PlaylistSnapshot(
      schemaVersion: 1,
      playlists: await _playlists.getAllPlaylists(),
    );
    var playlistWriteAttempted = false;

    try {
      await _storage.setStringList('search_history', data.searchHistory);
      await _storage.setInt('theme_mode', data.themeMode.index);
      await _storage.setInt('audio_quality', data.audioQuality.index);
      await _storage.setInt('download_quality', data.downloadQuality.index);
      await _storage.setBool('wifi_only_download', data.wifiOnlyDownload);
      await _storage.setBool('auto_resume_playback', data.autoResumePlayback);
      await _storage.setString(
        'default_search_platform',
        data.defaultSearchPlatform,
      );
      for (final entry in data.additionalSettings.entries) {
        if (!_additionalSettingKeys.contains(entry.key)) continue;
        await _writeAdditionalSetting(entry.key, entry.value);
      }
      await _writeUserContent(data);

      playlistWriteAttempted = true;
      await _playlists.replaceAll(data.playlists);
      _publishCommitted(data);
    } catch (error, stackTrace) {
      Object? compensationError;
      StackTrace? compensationStack;
      try {
        await _storage.restore(previousPreferences);
        if (playlistWriteAttempted) {
          await _playlists.restoreSnapshot(previousPlaylists);
        }
      } catch (rollbackError, rollbackStack) {
        compensationError = rollbackError;
        compensationStack = rollbackStack;
      }
      if (compensationError != null) {
        Error.throwWithStackTrace(
          BackupRestoreException(error, compensationError),
          compensationStack ?? stackTrace,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// 写入用户内容。
  ///
  /// 空集合一律**不写**（跳过），也不删本地：一份只含设置的备份不该把本机的
  /// 评分、播放历史、AI 任务清空。只有备份里确实带了内容，才按「整份替换」处理。
  Future<void> _writeUserContent(BackupData data) async {
    if (data.ratings.isNotEmpty) {
      await _storage.setString('sync_ratings_v1', jsonEncode(data.ratings));
    }
    if (data.importedPlatforms.isNotEmpty) {
      final platforms = [
        for (final raw in data.importedPlatforms)
          if (ImportedPlatform.fromJson(raw) case final parsed?) parsed,
      ];
      await _storage.setString(
        'imported_platforms_v1',
        encodeImportedPlatforms(platforms),
      );
      // 注册表是内存镜像，大量读取方（搜索、榜单、刮削）都从它取配置，
      // 只写存储不 hydrate 会让恢复后的这一轮会话仍读不到平台。
      ImportedPlatformRegistry.hydrate(platforms);
    }
    if (data.aiSchedules.isNotEmpty) {
      await _storage.setJsonList('ai_schedules_v1', data.aiSchedules);
    }
    if (data.recommendationTuning.isNotEmpty) {
      await _storage.setJson('recommendation_tuning_v1', data.recommendationTuning);
    }
    if (data.playHistory.isNotEmpty) {
      await _storage.setJsonList('play_history_v1', data.playHistory);
    }
    if (data.playableSongs.isNotEmpty) {
      await _storage.setJson('playable_songs_v1', data.playableSongs);
    }
    if (data.equalizerSettings.isNotEmpty) {
      await _storage.setJson('equalizer_settings_v1', data.equalizerSettings);
    }
    if (data.localScanRules.isNotEmpty) {
      await _storage.setJson('local_scan_rules_v1', data.localScanRules);
    }
    if (data.musicScrape.isNotEmpty) {
      await _storage.setJsonList('music_scrape_v1', data.musicScrape);
    }
  }

  Future<void> _writeAdditionalSetting(String key, Object? value) async {
    if (value == null) return;
    final syncable = _syncableSettingByKey[key];
    if (syncable != null) {
      await _writeValidatedSyncableSetting(key, syncable, value);
      return;
    }
    switch (key) {
      case 'leaderboard_layout_order_version':
        if (value is! int) {
          throw FormatException('invalid additional setting: $key');
        }
        await _storage.setInt(key, value);
      case 'local_music_dirs_v1':
        if (value is! List ||
            !value.every(
              (item) =>
                  item is String && item.isNotEmpty && !item.contains('\x00'),
            )) {
          throw FormatException('invalid additional setting: $key');
        }
        await _storage.setStringList(key, value.cast<String>());
      case 'local_music_download_dir_v1':
        if (value is! String || value.isEmpty || value.contains('\x00')) {
          throw FormatException('invalid additional setting: $key');
        }
        await _storage.setString(key, value);
      case 'custom_sources':
        final sanitized = _decodeAndValidateCustomSources(value);
        await _storage.setString(key, jsonEncode(sanitized));
      default:
        throw FormatException('unsupported additional setting: $key');
    }
  }

  static final Map<String, SyncableSetting> _syncableSettingByKey = {
    for (final setting in kSyncableSettings) setting.key: setting,
  };

  static const Set<String> _intChoiceKeys = {
    'audio_quality',
    'download_quality',
  };

  static const Set<String> _intNumberKeys = {
    'app_accent_color',
    'lyric_single_line_animation',
    'precache_recent_count',
  };

  Future<void> _writeValidatedSyncableSetting(
    String key,
    SyncableSetting setting,
    Object value,
  ) async {
    switch (setting.kind) {
      case SyncSettingKind.toggle:
        if (value is! bool) {
          throw FormatException('invalid additional setting: $key');
        }
        await _storage.setBool(key, value);
      case SyncSettingKind.choice:
        if (_intChoiceKeys.contains(key)) {
          if (value is! int ||
              value < 0 ||
              value >= AudioQualityOption.values.length) {
            throw FormatException('invalid additional setting: $key');
          }
          await _storage.setInt(key, value);
        } else {
          if (value is! String) {
            throw FormatException('invalid additional setting: $key');
          }
          final trimmed = value.trim();
          final allowed = setting.allowedValues;
          if (trimmed.isEmpty ||
              (allowed != null && !allowed.contains(trimmed))) {
            throw FormatException('invalid additional setting: $key');
          }
          await _storage.setString(key, trimmed);
        }
      case SyncSettingKind.number:
        if (_intNumberKeys.contains(key)) {
          if (value is! int) {
            throw FormatException('invalid additional setting: $key');
          }
          await _storage.setInt(key, value);
        } else {
          if (value is! num || !value.isFinite) {
            throw FormatException('invalid additional setting: $key');
          }
          await _storage.setDouble(key, value.toDouble());
        }
      case SyncSettingKind.json:
        if (value is Map) {
          await _storage.setJson(key, Map<String, dynamic>.from(value));
        } else if (value is List && value.every((item) => item is Map)) {
          await _storage.setJsonList(
            key,
            value.map((item) => Map<String, dynamic>.from(item as Map)).toList(),
          );
        } else if (value is String && value.trim().isNotEmpty) {
          jsonDecode(value);
          await _storage.setString(key, value);
        } else {
          throw FormatException('invalid additional setting: $key');
        }
    }
  }
}

void _validateBackupJsonBudget(Object? decoded, JsonBudget budget) {
  if (decoded is Map) {
    final additional = decoded['additional_settings'];
    if (additional is Map && additional.containsKey('custom_sources')) {
      final rawSources = additional['custom_sources'];
      if (rawSources != null) {
        validateJsonBudget(
          rawSources,
          JsonBudget(
            maximumDepth: budget.maximumDepth,
            maximumStringLength: CustomSourceService.maximumScriptBytes,
            maximumCollectionItems: budget.maximumCollectionItems,
          ),
        );
        _decodeAndValidateCustomSources(rawSources);
      }
      final trimmedAdditional = Map<Object?, Object?>.from(additional)
        ..remove('custom_sources');
      final trimmedRoot = Map<Object?, Object?>.from(decoded)
        ..['additional_settings'] = trimmedAdditional;
      validateJsonBudget(trimmedRoot, budget);
      return;
    }
  }
  validateJsonBudget(decoded, budget);
}

List<Map<String, dynamic>> _decodeAndValidateCustomSources(Object raw) {
  final Object? listObj;
  if (raw is String) {
    if (utf8.encode(raw).length > CustomSourceService.maximumScriptBytes * 8) {
      throw const FormatException('custom_sources exceeds size limit');
    }
    listObj = jsonDecode(raw);
  } else {
    listObj = raw;
  }
  if (listObj is! List) {
    throw const FormatException('custom_sources must be a JSON list');
  }
  if (listObj.length > 50) {
    throw const FormatException('custom_sources exceeds maximum count');
  }
  final result = <Map<String, dynamic>>[];
  for (final item in listObj) {
    if (item is! Map) {
      throw const FormatException('custom_sources entry must be an object');
    }
    final CustomSource parsed;
    try {
      parsed = CustomSource.fromJson(Map<String, dynamic>.from(item));
    } catch (_) {
      throw const FormatException('invalid custom_sources entry');
    }
    if (parsed.id.trim().isEmpty ||
        parsed.name.trim().isEmpty ||
        parsed.script.trim().isEmpty) {
      throw const FormatException('custom_sources entry missing required field');
    }
    if (utf8.encode(parsed.script).length >
        CustomSourceService.maximumScriptBytes) {
      throw const FormatException('custom_sources script exceeds size limit');
    }
    if (script_safety.hasUnsafeSynchronousLoop(parsed.script)) {
      throw const FormatException('custom_sources script contains unsafe loop');
    }
    result.add(parsed.copyWith(isEnabled: false).toJson());
  }
  return result;
}
