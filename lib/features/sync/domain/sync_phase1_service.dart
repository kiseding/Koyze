import 'package:uuid/uuid.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'dart:convert';

import '../../../core/logging/app_log.dart';
import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../cloud/domain/cloud_api_client.dart';
import '../data/sync_cursor_store.dart';
import '../data/sync_identity_store.dart';
import '../data/sync_outbox_repository.dart';
import 'sync_account.dart';
import 'sync_event.dart';
import 'syncable_settings.dart';
import '../../playlist/domain/playlist_service.dart';
import '../../playlist/domain/playlist.dart';
import '../../player/domain/music_item.dart';
import '../presentation/cloud_playlist_merge.dart';
import '../domain/rating_store.dart';
import '../../custom_source/domain/custom_source.dart';
import '../../custom_source/domain/custom_source_service.dart';

final class SyncReport {
  const SyncReport({
    required this.deviceId,
    required this.completedAt,
    required this.counts,
  });
  final String deviceId;
  final DateTime completedAt;
  final Map<String, int> counts;

  static Future<SyncReport> fromCurrentState({
    required String deviceId,
    required PlaylistService playlists,
    required RatingStore ratings,
    required CustomSourceService sources,
    required DateTime completedAt,
    List<ImportedPlatform> platforms = const [],
  }) async {
    final allPlaylists = await playlists.getAllPlaylists();
    final favorite = await playlists.getAllSongs('favorites');
    return SyncReport(
      deviceId: deviceId,
      completedAt: completedAt,
      counts: {
        '收藏歌曲': favorite.length,
        '普通歌单': allPlaylists
            .where(
              (item) => !{'favorites', 'recent', 'local'}.contains(item.id),
            )
            .length,
        '评分': (await ratings.load()).length,
        '设置': kSyncableSettingKeys.length,
        '自定义音源': sources.sources.length,
        if (platforms.isNotEmpty) '导入平台': platforms.length,
      },
    );
  }

  factory SyncReport.fromEvents({
    required String deviceId,
    required List<SyncEvent> uploaded,
    required List<Map<String, dynamic>> downloaded,
    required DateTime completedAt,
  }) {
    final counts = <String, int>{};
    for (final event in [...uploaded, ...downloaded.map(_eventFromRemote)]) {
      final key = _resourceName(event.eventType);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    return SyncReport(
      deviceId: deviceId,
      completedAt: completedAt,
      counts: counts,
    );
  }
}

String _resourceName(String type) => switch (type) {
  'favorite.add' || 'favorite.remove' => '收藏',
  'playlist.create' ||
  'playlist.rename' ||
  'playlist.delete' ||
  'playlist_item.add' ||
  'playlist_item.remove' ||
  'playlist_item.move' => '歌单',
  'rating.set' || 'rating.remove' => '评分',
  'setting.set' => '设置',
  'custom_source.upsert' || 'custom_source.remove' => '自定义音源',
  'platform_api.upsert' || 'platform_api.remove' => '导入平台',
  _ => '其他',
};

SyncEvent _eventFromRemote(Map<String, dynamic> raw) => SyncEvent(
  eventId: raw['eventId']?.toString() ?? '',
  localUserId: raw['localUserId']?.toString() ?? '',
  deviceId: raw['deviceId']?.toString() ?? '',
  accountId: null,
  eventType: raw['eventType']?.toString() ?? '',
  entityId: raw['entityId']?.toString() ?? '',
  payload: raw['payload'] is Map
      ? Map<String, dynamic>.from(raw['payload'])
      : const {},
  createdAt: DateTime.fromMillisecondsSinceEpoch(
    (raw['createdAt'] as num?)?.toInt() ?? 0,
    isUtc: true,
  ),
);

final class SyncPhase1Service {
  SyncPhase1Service({
    required this.api,
    SyncIdentityStore? identity,
    SyncOutboxRepository? outbox,
    SyncCursorStore? cursor,
  }) : identity = identity ?? SyncIdentityStore(),
       outbox = outbox ?? SyncOutboxRepository(),
       cursor = cursor ?? SyncCursorStore();

  final CloudApiClient api;
  final SyncIdentityStore identity;
  final SyncOutboxRepository outbox;
  final SyncCursorStore cursor;
  PlaylistService? _playlists;
  RatingStore? _ratings;
  Future<void> Function(String key, String value)? _settingApplier;
  CustomSourceService? _sources;
  ImportedPlatformStore? _platforms;
  void Function(bool applying)? onApplyingRemote;
  void Function(String message)? onProgress;
  void Function(SyncEvent event)? onLocalEventRecorded;

  void attachPlaylists(PlaylistService service) {
    _playlists = service;
  }

  void attachRatings(RatingStore store) => _ratings = store;
  void attachSettingApplier(
    Future<void> Function(String key, String value) applier,
  ) => _settingApplier = applier;
  void attachSources(CustomSourceService service) => _sources = service;
  void attachPlatforms(ImportedPlatformStore store) => _platforms = store;

  List<CustomSource> get sources => _sources?.sources ?? const [];
  List<ImportedPlatform> get platforms =>
      _platforms == null ? const [] : ImportedPlatformRegistry.platforms;

  final Uuid _uuid = const Uuid();

  Future<SyncAccount> account() => identity.load();

  Future<SyncEvent> enqueue({
    required String eventType,
    required String entityId,
    Map<String, dynamic> payload = const {},
  }) async {
    final account = await identity.load();
    final event = SyncEvent(
      eventId: 'evt_${_uuid.v4()}',
      localUserId: account.localUserId,
      deviceId: account.deviceId,
      accountId: account.accountId,
      eventType: eventType,
      entityId: entityId,
      payload: payload,
      createdAt: DateTime.now().toUtc(),
    );
    await outbox.append(event);
    onLocalEventRecorded?.call(event);
    return event;
  }

  Future<void> recordSetting(String key, String value) async {
    await enqueue(
      eventType: 'setting.set',
      entityId: key,
      payload: {'value': value},
    );
  }

  Future<void> recordSource(CustomSource source) async {
    // 启用状态是本设备偏好，不上传到云端（避免 A 设备的启用状态
    // 被同步到 B 设备导致"同时启用多个音源"）。
    final definition = source.copyWith(isEnabled: false).toJson();
    await enqueue(
      eventType: 'custom_source.upsert',
      entityId: source.id,
      payload: {'source': definition},
    );
  }

  Future<void> recordSourceRemoval(String id) async {
    await enqueue(eventType: 'custom_source.remove', entityId: id);
  }

  /// 上传一份导入的平台配置。
  ///
  /// 整份 [PlatformApi.toJson] 一起走：它是「这个平台怎么发请求」的完整描述，
  /// 拆成字段逐条同步只会让两端拼出一个谁都不认识的半成品。
  Future<void> recordPlatform(ImportedPlatform platform) async {
    await enqueue(
      eventType: 'platform_api.upsert',
      entityId: platform.id,
      payload: {
        'importedAt': platform.importedAt.toUtc().toIso8601String(),
        'api': platform.api.toJson(),
      },
    );
  }

  Future<void> recordPlatformRemoval(String id) async {
    await enqueue(eventType: 'platform_api.remove', entityId: id);
  }

  Future<int> pendingCount() async => (await outbox.load()).length;

  Future<SyncReport?> pushLocalEventsOnly() async {
    if (!api.isLoggedIn) return null;
    final account = await identity.load();
    final uploaded = await push();
    return SyncReport.fromEvents(
      deviceId: account.deviceId,
      uploaded: uploaded,
      downloaded: const [],
      completedAt: DateTime.now().toUtc(),
    );
  }

  Future<List<SyncEvent>> push() async {
    final account = await identity.load();
    if (!api.isLoggedIn) return const [];
    final activeAccountId = account.accountId ?? api.accountId ?? api.username;
    final activeScope = _accountScope(activeAccountId);
    final previousScope = await identity.lastSyncedAccount();
    final allowAnonymous =
        previousScope == null ||
        activeScope == null ||
        previousScope == activeScope;
    final events = await outbox.load();
    final eligible = events
        .where((event) {
          if (event.accountId == account.accountId) return true;
          // Anonymous events are the only local events eligible for the first
          // merge into a newly authenticated account, never across account switches.
          return allowAnonymous && event.accountId == null;
        })
        .toList(growable: false);
    if (eligible.isEmpty) return const [];
    final uploaded = <SyncEvent>[];
    final oversized = <String>{};
    final batches = _byteBoundedEventBatches(
      deviceId: account.deviceId,
      events: eligible,
      oversized: oversized,
    ).toList(growable: false);
    final skipped = eligible
        .where((event) => oversized.contains(event.eventId))
        .toList(growable: false);
    if (skipped.isNotEmpty) {
      // 超过单条上限的事件会被永久隔离：留在 outbox 里只会在每轮同步重试时
      // 反复失败，而它永远不会变小。移出队列并留下可诊断的记录。
      await outbox.removeProcessed(oversized);
      AppLog.instance.record(
        'cloud.sync',
        '跳过 ${skipped.length} 条超大事件（上限 1.5 MiB）：'
        '${skipped.map((event) => event.eventType).toSet().join('、')}',
        level: AppLogLevel.warning,
      );
    }
    var completedEvents = 0;
    for (var index = 0; index < batches.length; index++) {
      final batch = batches[index];
      final favoriteCount = batch
          .where((event) => event.eventType == 'favorite.add')
          .length;
      onProgress?.call(
        favoriteCount > 0
            ? '上传收藏：第 ${index + 1}/${batches.length} 批，已处理 $completedEvents/${eligible.length} 条，当前批 $favoriteCount 首'
            : '上传变更：第 ${index + 1}/${batches.length} 批',
      );
      // 服务端整体拒绝（400 sync_event_payload_invalid）时会指出是哪一条事件
      // 不合法。那条无论重试多少次都过不去，留着只会让整轮同步永久失败、把
      // 同批及后续正常事件一起卡死。这里把它从批次与队列里摘掉后重发本批，
      // 直到这批能过或只剩被拒事件为止。其它错误照常抛出，交给上层重试。
      var remaining = batch;
      while (remaining.isNotEmpty) {
        final Map<String, dynamic> result;
        try {
          result = await api.pushSyncEvents(
            deviceId: account.deviceId,
            events: [for (final event in remaining) event.toJson()],
          );
        } on DioException catch (error) {
          final rejected = _rejectingEvent(error);
          if (rejected == null) rethrow;
          await outbox.removeProcessed({rejected.eventId});
          AppLog.instance.record(
            'cloud.sync',
            '跳过被服务端拒绝的事件 ${rejected.eventType} '
            '(${rejected.entityId})：${error.response?.data}',
            level: AppLogLevel.warning,
          );
          remaining = [
            for (final event in remaining)
              if (event.eventId != rejected.eventId) event,
          ];
          continue;
        }
        final accepted =
            (result['acceptedEventIds'] as List?)
                ?.map((value) => value.toString())
                .toSet() ??
            const <String>{};
        await outbox.removeProcessed(accepted);
        uploaded.addAll(
          remaining.where((event) => accepted.contains(event.eventId)),
        );
        completedEvents += accepted.length;
        break;
      }
    }
    // Do not advance the pull cursor from a push response. Pull must start at
    // the previous cursor so remote-device events are not skipped; only a
    // successful pull may advance the cursor.
    return uploaded;
  }

  Iterable<List<SyncEvent>> _byteBoundedEventBatches({
    required String deviceId,
    required List<SyncEvent> events,
    Set<String>? oversized,
  }) sync* {
    // 单条事件会落进 D1 的 sync_events.payload，而 D1 单行上限是 2 MB，
    // 所以单条预算不能超过它。这里取 1.5 MiB，留出 JSON wrapper 和编码差异
    // 的余量；服务端对应放宽到 2 MiB。
    //
    // 音源脚本可以到 2 MiB（custom_source_service 的导入上限），远超原来的
    // 220 KiB——那个数字是给收藏/歌单这类小事件定的，套到整份脚本上必然失败。
    const maximumBytes = 1536 * 1024;
    const maximumEvents = 180;
    var batch = <SyncEvent>[];
    for (final event in events) {
      final candidate = [...batch, event];
      final bytes = _encodedEventBytes(deviceId, candidate);
      if (bytes <= maximumBytes && candidate.length <= maximumEvents) {
        batch = candidate;
        continue;
      }
      if (batch.isEmpty) {
        // 单条就超限：隔离它，别连累队列里的其它事件。
        oversized?.add(event.eventId);
        continue;
      }
      yield batch;
      batch = [event];
      if (_encodedEventBytes(deviceId, batch) > maximumBytes) {
        oversized?.add(event.eventId);
        batch = [];
      }
    }
    if (batch.isNotEmpty) yield batch;
  }

  int _encodedEventBytes(String deviceId, List<SyncEvent> events) => utf8
      .encode(
        jsonEncode({
          'deviceId': deviceId,
          'events': [for (final item in events) item.toJson()],
        }),
      )
      .length;

  /// 从服务端的拒绝响应里解析出「哪一条事件不合法」。
  ///
  /// worker 在 `sync_event_payload_invalid` 时会把 `eventType` / `eventId` /
  /// `entityId` 一并返回；拿到就可以精准隔离那条事件。其它 400（请求级
  /// 问题）或没带 eventId 的响应返回 null，交给调用方按普通错误处理。
  ({String eventId, String eventType, String entityId})? _rejectingEvent(
    DioException error,
  ) {
    final response = error.response;
    if (response?.statusCode != 400) return null;
    final data = response?.data;
    if (data is! Map || data['error'] != 'sync_event_payload_invalid') {
      return null;
    }
    final eventId = data['eventId']?.toString() ?? '';
    if (eventId.isEmpty) return null;
    return (
      eventId: eventId,
      eventType: data['eventType']?.toString() ?? '',
      entityId: data['entityId']?.toString() ?? '',
    );
  }

  String? _accountScope(String? accountId) {
    if (accountId == null || accountId.isEmpty) return null;
    final rawBase = (api.baseUrl ?? '').trim();
    if (rawBase.isEmpty) return accountId;
    var origin = rawBase.toLowerCase();
    try {
      final parsed = Uri.parse(rawBase);
      if (parsed.hasScheme && parsed.host.isNotEmpty) {
        origin = parsed.origin.toLowerCase();
      }
    } catch (_) {}
    final originHash = sha256
        .convert(utf8.encode(origin))
        .toString()
        .substring(0, 16);
    return '${originHash}_$accountId';
  }

  Future<SyncReport?> sync() async {
    if (!api.isLoggedIn) return null;
    var account = await identity.load();
    final accountId = account.accountId ?? api.accountId ?? api.username;
    final accountScope = _accountScope(accountId);
    final previousAccountScope = await identity.lastSyncedAccount();
    final accountSwitched =
        accountScope != null &&
        previousAccountScope != null &&
        previousAccountScope != accountScope;
    var firstLoginCompleted =
        !accountSwitched &&
        accountId != null &&
        await identity.hasCompletedFirstLogin(accountId);
    if (!firstLoginCompleted &&
        !accountSwitched &&
        accountId != null &&
        (account.state == SyncAccountState.synced ||
            account.lastSyncAt != null)) {
      // Existing installs already finished first login before this flag existed.
      await identity.markFirstLoginCompleted(accountId);
      firstLoginCompleted = true;
    }
    if (accountId == null) {
      // A logged-in session without a stable identity must not bootstrap as a
      // first login; that path can replace local favorites/sources.
      firstLoginCompleted = true;
    }
    final firstSync = !firstLoginCompleted;
    if (accountId != null &&
        (account.accountId != accountId ||
            account.state == SyncAccountState.anonymous)) {
      account = await identity.setState(
        account,
        account.state == SyncAccountState.anonymous
            ? SyncAccountState.authenticated
            : account.state,
        accountId: accountId,
      );
    }
    await identity.setState(account, SyncAccountState.merging);
    try {
      if (accountSwitched) {
        // Switching accounts on the same device must not leak the previous
        // account's local favorites, playlists, ratings, or pending outbox.
        final pending = await outbox.load();
        final foreignIds = [
          for (final event in pending)
            if (event.accountId != accountId) event.eventId,
        ];
        if (foreignIds.isNotEmpty) {
          await outbox.removeProcessed(foreignIds);
        }
        await _playlists?.withoutSyncRecording(
          () => _playlists!.clearSyncableData(),
        );
        await _clearLocalFavorites();
        await _ratings?.clear();
        await cursor.clear(scope: accountScope);
      }
      final status = await api.fetchSyncAccountStatus();
      final cloudFavoriteCount =
          (status['favoriteCount'] as num?)?.toInt() ?? 0;
      final cloudHasFavorites = cloudFavoriteCount > 0;
      onProgress?.call('检查云端数据');
      if (firstSync && cloudHasFavorites) {
        // Login-first only: cloud favorites win. Later incremental sync must
        // not clear local or re-seed the discarded songs.
        onProgress?.call('云端已有收藏，改用云端数据');
        await _discardPendingFavoriteUploads(account);
        await _clearLocalFavorites();
      }
      // Seed the full local list only when this account has never established a
      // favorite baseline (first login, empty cloud). Never re-queue every
      // favorite just because localCount > cloudCount — starring one song
      // would otherwise upload the entire list and stall the device.
      await _ensureFavoriteBaseline(account);
      if (firstSync && status['hasCloudData'] == true) {
        // New devices should land on the compacted cloud state first. Replaying
        // the full favorite.add/remove history makes the list grow then shrink.
        onProgress?.call('下载云端数据');
        await _bootstrapFromSnapshot(
          preserveLocalFavoritesIfCloudEmpty: !cloudHasFavorites,
          cursorScope: accountScope,
        );
      }
      await identity.setState(account, SyncAccountState.syncing);
      onProgress?.call('上传本地变更');
      await push();
      onProgress?.call('应用其他设备变更');
      if (accountId != null &&
          !(await outbox.load()).any(
            (event) =>
                event.accountId == accountId &&
                event.eventId.startsWith('evt_favbase_'),
          )) {
        await identity.markFavoriteBaseline(accountId);
      }
      await _pullAll(cursorScope: accountScope);
      await identity.markSynced(account);
      if (accountId != null) {
        await identity.markFirstLoginCompleted(accountId);
      }
      if (accountScope != null) {
        await identity.markLastSyncedAccount(accountScope);
      }
      await identity.markFirstLoginUsed();
      return await SyncReport.fromCurrentState(
        deviceId: account.deviceId,
        playlists: _playlists!,
        ratings: _ratings!,
        sources: _sources!,
        platforms: platforms,
        completedAt: DateTime.now().toUtc(),
      );
    } catch (_) {
      await identity.setState(account, SyncAccountState.syncError);
      rethrow;
    }
  }

  Future<void> _ensureFavoriteBaseline(SyncAccount account) async {
    final accountId = account.accountId;
    final service = _playlists;
    if (accountId == null || service == null) return;
    if (await identity.hasFavoriteBaseline(accountId)) return;
    final favorites = await service.getAllSongs('favorites');
    for (final song in favorites) {
      final digest = sha256
          .convert(utf8.encode('$accountId|${song.identityKey}'))
          .toString()
          .substring(0, 32);
      await outbox.append(
        SyncEvent(
          eventId: 'evt_favbase_$digest',
          localUserId: account.localUserId,
          deviceId: account.deviceId,
          accountId: accountId,
          eventType: 'favorite.add',
          entityId: song.identityKey,
          payload: {'playlistId': 'favorites', 'song': song.toJson()},
          createdAt: DateTime.now().toUtc(),
        ),
      );
    }
    if (favorites.isEmpty) await identity.markFavoriteBaseline(accountId);
  }

  Future<void> _discardPendingFavoriteUploads(SyncAccount account) async {
    final events = await outbox.load();
    final discarded = [
      for (final event in events)
        if ((event.accountId == account.accountId || event.accountId == null) &&
            (event.eventType == 'favorite.add' ||
                event.eventType == 'favorite.remove'))
          event.eventId,
    ];
    if (discarded.isEmpty) return;
    await outbox.removeProcessed(discarded);
  }

  Future<void> _clearLocalFavorites() async {
    final service = _playlists;
    if (service == null) return;
    await service.withoutSyncRecording(() async {
      final playlists = [
        for (final playlist in await service.getAllPlaylists())
          playlist.id == 'favorites'
              ? playlist.copyWith(songs: const [])
              : playlist,
      ];
      await service.replaceAll(playlists, syncable: false);
    });
  }

  Future<void> fullResync() async {
    if (!api.isLoggedIn) return;
    await _bootstrapFromSnapshot();
    await _pullAll();
    await identity.markSynced(await identity.load());
  }

  Future<void> _bootstrapFromSnapshot({
    bool preserveLocalFavoritesIfCloudEmpty = false,
    String? cursorScope,
  }) async {
    final scope =
        cursorScope ??
        _accountScope(
          (await identity.load()).accountId ?? api.accountId ?? api.username,
        );
    final snapshot = await api.fetchSyncSnapshot();
    await _applySnapshot(
      snapshot,
      preserveLocalFavoritesIfCloudEmpty: preserveLocalFavoritesIfCloudEmpty,
    );
    final snapshotCursor = (snapshot['cursor'] as num?)?.toInt();
    if (snapshotCursor != null && snapshotCursor >= 0) {
      await cursor.write(snapshotCursor, scope: scope);
    } else {
      await cursor.clear(scope: scope);
    }
  }

  Future<void> _applySnapshot(
    Map<String, dynamic> snapshot, {
    bool preserveLocalFavoritesIfCloudEmpty = false,
  }) async {
    final service = _playlists;
    if (service == null ||
        _ratings == null ||
        _sources == null ||
        _settingApplier == null) {
      throw StateError('同步目标尚未初始化');
    }
    final rawPlaylists = snapshot['playlists'];
    if (rawPlaylists is! List) {
      throw const FormatException('sync snapshot playlists invalid');
    }
    final playlists = <Playlist>[];
    for (final raw in rawPlaylists) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final songs = (map['songs'] is List ? map['songs'] as List : const [])
          .whereType<Map>()
          .map(_snapshotSong)
          .whereType<MusicItem>()
          .toList(growable: false);
      final id = map['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      playlists.add(
        Playlist(
          id: id == 'love' ? 'favorites' : id,
          name: map['name']?.toString() ?? id,
          songs: songs,
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        ),
      );
    }
    final snapshotFavorites = playlists.where(
      (playlist) => playlist.id == 'favorites',
    );
    final snapshotFavoriteCount = snapshotFavorites.fold<int>(
      0,
      (count, playlist) => count + playlist.songs.length,
    );
    final localFavoriteCount = service.favorites?.songCount ?? 0;
    if (preserveLocalFavoritesIfCloudEmpty &&
        snapshotFavoriteCount == 0 &&
        localFavoriteCount > 0) {
      // replaceAll rebuilds missing system playlists as empty, so omitting
      // favorites would wipe the local list we still need to upload.
      playlists.removeWhere((playlist) => playlist.id == 'favorites');
      final localFavorites = service.favorites;
      if (localFavorites != null) {
        playlists.add(
          localFavorites.copyWith(
            songs: await service.getAllSongs('favorites'),
          ),
        );
      }
    }
    if (preserveLocalFavoritesIfCloudEmpty) {
      // Same guard for the other device-local system playlists: a snapshot
      // never carries them, and replaceAll would rebuild them empty, wiping
      // the local play history and the on-device library.
      for (final systemId in const ['recent', 'local']) {
        if (playlists.any((playlist) => playlist.id == systemId)) continue;
        final local = service.getPlaylist(systemId);
        if (local == null) continue;
        playlists.add(
          local.copyWith(songs: await service.getAllSongs(systemId)),
        );
      }
    }
    await service.withoutSyncRecording(
      () => service.replaceAll(playlists, syncable: false),
    );
    onApplyingRemote?.call(true);
    try {
      final settings = snapshot['settings'];
      if (settings is Map) {
        for (final entry in settings.entries) {
          final key = entry.key.toString();
          // 仅本地的键（主题深浅色、音量、桌面歌词、自建服务地址、均衡器）
          // 即使被更老的客户端写进云端，也不回灌到这台设备。
          if (kLocalOnlySettingKeys.contains(key)) continue;
          await _settingApplier!(key, entry.value.toString());
        }
      }
      final sources = snapshot['sources'];
      if (sources is List) {
        // 快照同步也只同步"源定义"：本地已存在的源保留本地启用状态，
        // 新增源默认禁用（启用状态是设备本地偏好）。
        final existingById = {for (final s in _sources!.sources) s.id: s};
        await _sources!.replaceAllSources([
          for (final raw in sources)
            if (raw is Map)
              () {
                final remote = CustomSource.fromJson(
                  Map<String, dynamic>.from(raw),
                );
                final local = existingById[remote.id];
                if (local != null) {
                  return remote.copyWith(isEnabled: local.isEnabled);
                }
                return remote.copyWith(isEnabled: false);
              }(),
        ]);
      }
      final platforms = snapshot['platforms'];
      if (platforms is List && _platforms != null) {
        // 快照里带了平台列表就以它为准；空列表同样有效——那意味着用户在其
        // 他设备上把所有导入平台都删了，这边也该跟着清空。字段不全的记录
        // 由 ImportedPlatform.fromJson 跳过，不让一条坏数据拖垮整份配置。
        await _platforms!.applyRemoteSnapshot(
          platforms
              .map(ImportedPlatform.fromJson)
              .whereType<ImportedPlatform>()
              .toList(growable: false),
        );
      }
    } finally {
      onApplyingRemote?.call(false);
    }
    final ratings = snapshot['ratings'];
    if (ratings is Map) {
      for (final entry in ratings.entries) {
        await _ratings!.applyRemote(
          entry.key.toString(),
          (entry.value as num).toInt(),
        );
      }
    }
  }

  Future<List<Map<String, dynamic>>> _pullAll({String? cursorScope}) async {
    final all = <Map<String, dynamic>>[];
    while (true) {
      final result = await pull(cursorScope: cursorScope);
      if (result['events'] is List) {
        all.addAll(
          (result['events'] as List).whereType<Map>().map(
            Map<String, dynamic>.from,
          ),
        );
      }
      if (result['hasMore'] != true) return all;
    }
  }

  Future<void> logout({
    bool clearLocalData = false,
    bool Function()? stillCurrent,
  }) async {
    final account = await identity.load();
    final scope = _accountScope(
      account.accountId ?? api.accountId ?? api.username,
    );
    if (stillCurrent != null && !stillCurrent()) return;
    if (clearLocalData) {
      if (stillCurrent != null && !stillCurrent()) return;
      final events = await outbox.load();
      await outbox.removeProcessed(events.map((event) => event.eventId));
      if (stillCurrent != null && !stillCurrent()) return;
      await _playlists?.clearSyncableData();
      await _ratings?.clear();
    }
    if (stillCurrent != null && !stillCurrent()) return;
    await cursor.clear(scope: scope);
    await identity.returnToAnonymous(account);
  }

  Future<Map<String, dynamic>> pull({String? cursorScope}) async {
    if (!api.isLoggedIn) return const {};
    final scope =
        cursorScope ??
        _accountScope(
          (await identity.load()).accountId ?? api.accountId ?? api.username,
        );
    final result = await api.pullSyncEvents(
      cursor: await cursor.read(scope: scope),
    );
    final applied = await applyPulledEvents(result['events']);
    if (!applied) throw StateError('同步数据尚未准备好，Cursor 未推进');
    final next = (result['cursor'] as num?)?.toInt();
    if (next != null) await cursor.write(next, scope: scope);
    return result;
  }

  Future<bool> applyPulledEvents(dynamic raw) async {
    final service = _playlists;
    if (raw is! List) return false;
    if (service == null ||
        _ratings == null ||
        _settingApplier == null ||
        _sources == null) {
      return false;
    }
    Future<void> apply() async {
      await _applyFavoriteBatch(service, raw);
      for (final item in raw) {
        if (item is! Map) continue;
        final event = Map<String, dynamic>.from(item);
        if (event['eventType'] == 'favorite.add' ||
            event['eventType'] == 'favorite.remove') {
          continue;
        }
        await _applyEvent(service, event);
      }
    }

    onApplyingRemote?.call(true);
    try {
      await service.withoutSyncRecording(apply);
    } finally {
      onApplyingRemote?.call(false);
    }
    return true;
  }

  Future<void> _applyFavoriteBatch(
    PlaylistService service,
    List<dynamic> raw,
  ) async {
    final favorite = service.favorites;
    if (favorite == null) return;
    final songs = [...await service.getAllSongs('favorites')];
    for (final item in raw) {
      if (item is! Map) continue;
      final event = Map<String, dynamic>.from(item);
      final type = event['eventType']?.toString();
      if (type == 'favorite.add') {
        final payload = event['payload'];
        final data = payload is Map
            ? Map<String, dynamic>.from(payload)
            : const <String, dynamic>{};
        final song = _song(data['song']);
        if (song != null &&
            !songs.any((item) => item.isSameCatalogTrack(song))) {
          songs.insert(
            0,
            song.copyWith(
              playlistItemId:
                  song.playlistItemId ?? event['entityId']?.toString(),
            ),
          );
        }
      } else if (type == 'favorite.remove') {
        final payload = event['payload'];
        final data = payload is Map
            ? Map<String, dynamic>.from(payload)
            : const <String, dynamic>{};
        final removed = _song(data['song']);
        final entityId = event['entityId']?.toString() ?? '';
        songs.removeWhere(
          (song) => removed != null
              ? song.isSameCatalogTrack(removed)
              : song.matchesCollectionId(entityId),
        );
      }
    }
    await service.replaceAll([
      for (final playlist in await service.getAllPlaylists())
        playlist.id == 'favorites'
            ? playlist.copyWith(songs: List.unmodifiable(songs))
            : playlist,
    ], syncable: false);
  }

  Future<void> _applyEvent(
    PlaylistService? service,
    Map<String, dynamic> event,
  ) async {
    final type = event['eventType']?.toString();
    final entityId = event['entityId']?.toString() ?? '';
    final payload = event['payload'];
    final data = payload is Map
        ? Map<String, dynamic>.from(payload)
        : const <String, dynamic>{};
    switch (type) {
      case 'favorite.add':
        if (service == null) return;
        final song = _song(data['song']);
        if (song != null) {
          await service.addSongToPlaylist(
            'favorites',
            song,
            playlistItemId: song.playlistItemId,
          );
        }
      case 'favorite.remove':
        if (service == null) return;
        final removed = _song(data['song']);
        await service.removeSongFromPlaylist(
          'favorites',
          removed?.identityKey ?? entityId,
        );
      case 'playlist.create':
        if (service == null) return;
        if (service.getPlaylist(entityId) == null) {
          await service.createPlaylist(
            id: entityId,
            name: data['name']?.toString() ?? entityId,
            description: data['description']?.toString(),
          );
        }
      case 'playlist.rename':
        if (service == null) return;
        if (service.getPlaylist(entityId) != null) {
          await service.updatePlaylist(
            id: entityId,
            name: data['name']?.toString(),
            description: data['description']?.toString(),
            coverUrl: data['coverUrl']?.toString(),
          );
        }
      case 'playlist.delete':
        if (service == null) return;
        if (service.getPlaylist(entityId) != null) {
          await service.deletePlaylist(entityId);
        }
      case 'playlist_item.add':
        if (service == null) return;
        final playlistId = data['playlistId']?.toString() ?? '';
        final song = _song(data['song']);
        if (playlistId.isNotEmpty &&
            song != null &&
            service.getPlaylist(playlistId) != null) {
          await service.addSongToPlaylist(
            playlistId,
            song,
            playlistItemId: song.playlistItemId,
          );
        }
      case 'playlist_item.remove':
        if (service == null) return;
        final playlistId = data['playlistId']?.toString() ?? '';
        final songId = data['songId']?.toString() ?? '';
        if (playlistId.isNotEmpty) {
          await service.removeSongFromPlaylist(playlistId, songId);
        }
      case 'playlist_item.move':
        if (service == null) return;
        final playlistId = data['playlistId']?.toString() ?? '';
        final songId = data['songId']?.toString() ?? '';
        final target = (data['index'] as num?)?.toInt();
        final playlist = service.getPlaylist(playlistId);
        if (playlist != null && target != null) {
          final old = playlist.songs.indexWhere(
            (song) => song.identityKey == songId,
          );
          if (old >= 0) {
            await service.sortSongsInPlaylist(
              playlistId,
              oldIndex: old,
              newIndex: target,
            );
          }
        }
      case 'rating.set':
        final rating = (data['rating'] as num?)?.toInt();
        if (rating != null && _ratings != null) {
          await _ratings!.applyRemote(entityId, rating);
        }
      case 'rating.remove':
        if (_ratings != null) await _ratings!.remove(entityId);
      case 'setting.set':
        final value = data['value']?.toString();
        if (value != null && !kLocalOnlySettingKeys.contains(entityId)) {
          await _settingApplier!(entityId, value);
        }
      case 'custom_source.upsert':
        final raw = data['source'];
        if (raw is Map) {
          final source = CustomSource.fromJson(Map<String, dynamic>.from(raw));
          // 启用状态是设备本地偏好：同步只同步"源定义"。
          // - 本地已有同 id 源：保留本地启用状态（避免远端 isEnabled
          //   默认值把本地已禁用的源重新启用，也避免"三个源同时启用"）；
          // - 本地没有该源：默认禁用，由用户显式启用。
          final merged = [
            for (final existing in _sources!.sources)
              if (existing.id == source.id)
                source.copyWith(isEnabled: existing.isEnabled)
              else
                existing,
            if (!_sources!.sources.any((item) => item.id == source.id))
              source.copyWith(isEnabled: false),
          ];
          // Preserve the server timestamp exactly. updateSource() intentionally
          // stamps DateTime.now() for user edits and would cause devices to
          // endlessly echo the same source as a new event.
          await _sources!.replaceAllSources(merged);
        }
      case 'custom_source.remove':
        await _sources!.deleteSource(entityId);
      case 'platform_api.upsert':
        if (_platforms == null) return;
        final raw = data['api'];
        if (raw is Map) {
          final parsed = ImportedPlatform.fromJson({
            'api': raw,
            'importedAt':
                data['importedAt']?.toString() ??
                DateTime.fromMillisecondsSinceEpoch(0).toIso8601String(),
            'source': data['source']?.toString() ?? 'file',
          });
          if (parsed != null) await _platforms!.upsertRemote(parsed);
        }
      case 'platform_api.remove':
        if (_platforms == null) return;
        await _platforms!.removeRemote(entityId);
    }
  }

  MusicItem? _song(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    try {
      return decodeCloudSong(map);
    } catch (_) {
      try {
        return MusicItem.fromJson(map);
      } catch (_) {
        return null;
      }
    }
  }

  MusicItem? _snapshotSong(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final songmid = map['songmid']?.toString() ?? '';
    final hash = map['hash']?.toString() ?? '';
    final rowId = map['id'];
    if (songmid.isNotEmpty || hash.isNotEmpty) {
      map['id'] = songmid.isNotEmpty ? songmid : hash;
    } else if (rowId != null) {
      map['id'] = rowId.toString();
    }
    if (map['platform'] == null && map['source'] != null) {
      map['platform'] = map['source'];
    }
    if (map['artwork'] == null && map['img'] != null) {
      map['artwork'] = map['img'];
    }
    if (map['album'] == null && map['albumName'] != null) {
      map['album'] = map['albumName'];
    }
    final duration = map['duration'];
    if (duration is String) {
      map['duration'] = int.tryParse(duration) ?? 0;
    }
    return _song(map);
  }
}
