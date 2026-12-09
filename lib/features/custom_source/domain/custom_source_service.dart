import 'dart:async';
import 'dart:convert';

import '../../../core/logging/app_log.dart';
import '../../../core/network/ios_source_transport.dart';
import '../../../core/network/source_request_policy.dart';
import '../../../core/storage/storage_service.dart';
import '../domain/custom_source.dart';
import '../domain/custom_source_engine.dart';
import '../domain/lx_source_capabilities.dart';
import '../domain/source_script_safety.dart' as script_safety;
import '../domain/source_script_validation.dart';
import '../../player/domain/music_item.dart';

final class CustomSourceImportResult {
  const CustomSourceImportResult.ok() : success = true, reason = null;
  const CustomSourceImportResult.failed(this.reason) : success = false;

  final bool success;
  final String? reason;
}

/// Converts GitHub's human-facing file pages into direct script downloads.
///
/// Pasting a `github.com/.../blob/...` URL into the remote importer otherwise
/// downloads GitHub's HTML page, which cannot pass the source header check.
Uri normalizeCustomSourceScriptUrl(Uri uri) {
  final host = uri.host.toLowerCase();
  if (host != 'github.com' && host != 'www.github.com') return uri;

  final segments = uri.pathSegments;
  if (segments.length < 5) return uri;
  final kind = segments[2].toLowerCase();
  if (kind != 'blob' && kind != 'raw') return uri;

  final sourcePath = segments.sublist(3);
  if (sourcePath.isEmpty) return uri;
  return Uri(
    scheme: 'https',
    host: 'raw.githubusercontent.com',
    pathSegments: [segments[0], segments[1], ...sourcePath],
  );
}

class CustomSourceService {
  CustomSourceService({
    SourceRequestSandbox? importSandbox,
    this._storage,
    this._storageLoader,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _importSandbox =
           importSandbox ??
           SourceRequestSandbox(
             policy: SourceRequestPolicy(
               maximumResponseBytes: maximumScriptBytes,
             ),
             transport: IOSSourceTransport(
               maximumResponseBytes: maximumScriptBytes,
             ).call,
             maximumRedirects: 5,
             maximumInFlightBytes: maximumScriptBytes,
             maximumConcurrentResponseBodies: 1,
             maximumConcurrentRequests: 1,
           );

  static const String _storageKey = 'custom_sources';
  static const String _quarantineKey = 'custom_sources_quarantine';
  static const int maximumScriptBytes = 2 * 1024 * 1024;
  static const Duration importTimeout = Duration(seconds: 15);

  final List<CustomSource> _sources = [];
  final Map<String, CustomSourceEngine> _engines = {};
  final StreamController<int> _revisionController =
      StreamController<int>.broadcast(sync: true);
  final SourceRequestSandbox _importSandbox;
  final StorageLoader? _storageLoader;
  final DateTime Function() _clock;
  StorageService? _storage;
  bool _initialized = false;
  Future<void>? _initFuture;
  Future<void> _mutationTail = Future<void>.value();

  List<CustomSource> get sources => List.unmodifiable(_sources);
  List<CustomSource> get enabledSources =>
      _sources.where((s) => s.isEnabled).toList();
  Stream<int> get revisionStream => _revisionController.stream;
  int _revision = 0;

  Future<void> init() {
    if (_initialized) return Future.value();
    return _initFuture ??= _doInit();
  }

  Future<void> _doInit() async {
    try {
      _storage ??= await (_storageLoader ?? () => StorageService.instance)();
      await _loadSources();
      _initialized = true;
    } catch (e) {
      _initFuture = null;
      rethrow;
    }
  }

  bool _exceedsScriptByteLimit(String text) =>
      utf8.encode(text).length > maximumScriptBytes;

  Future<void> _loadSources() async {
    final jsonStr = _storage?.getString(_storageKey);
    if (jsonStr == null || jsonStr.isEmpty) return;

    final quarantine = _loadQuarantine();
    dynamic decoded;
    try {
      decoded = json.decode(jsonStr);
    } catch (error) {
      quarantine.add(_quarantineEntry(jsonStr, error));
      await _persistRecoveredSources(const [], quarantine);
      return;
    }
    if (decoded is! List) {
      quarantine.add(
        _quarantineEntry(decoded, const FormatException('root is not a list')),
      );
      await _persistRecoveredSources(const [], quarantine);
      return;
    }

    final loaded = <CustomSource>[];
    var sanitized = false;
    for (final record in decoded) {
      try {
        if (record is! Map) throw const FormatException('record is not a map');
        var source = CustomSource.fromJson(Map<String, dynamic>.from(record));
        if (source.id.trim().isEmpty ||
            source.name.trim().isEmpty ||
            source.script.trim().isEmpty) {
          throw const FormatException('required source field is empty');
        }
        if (source.isEnabled &&
            script_safety.hasUnsafeSynchronousLoop(source.script)) {
          source = source.copyWith(isEnabled: false);
          sanitized = true;
        }
        loaded.add(source);
      } catch (error) {
        quarantine.add(_quarantineEntry(record, error));
        sanitized = true;
      }
    }
    _publish(_dedupeSources(loaded));
    if (sanitized || _sources.length != decoded.length) {
      await _persistRecoveredSources(_sources, quarantine);
    }
  }

  Future<void> _persistRecoveredSources(
    List<CustomSource> sources,
    List<Map<String, dynamic>> quarantine,
  ) async {
    try {
      await _storage!.setString(_quarantineKey, json.encode(quarantine));
    } catch (error) {
      AppLog.instance.record('source.quarantine', 'persisting quarantine list failed: $error', level: AppLogLevel.warning);
    }
    try {
      await _saveSources(sources);
    } catch (error) {
      AppLog.instance.record('source.quarantine', 'saving sources after quarantine failed: $error', level: AppLogLevel.error);
    }
  }

  List<Map<String, dynamic>> _loadQuarantine() {
    final raw = _storage?.getString(_quarantineKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = json.decode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Map<String, dynamic> _quarantineEntry(Object? record, Object error) => {
    'record': record,
    'reason': error.toString(),
    'quarantinedAt': _clock().toUtc().toIso8601String(),
  };

  List<CustomSource> _dedupeSources(List<CustomSource> sources) {
    if (sources.isEmpty) return const [];
    final seenIds = <String>{};
    final seenNameAuthor = <String>{};
    final kept = <CustomSource>[];

    final ordered = [...sources]
      ..sort((a, b) {
        if (a.isEnabled != b.isEnabled) return a.isEnabled ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });

    for (final s in ordered) {
      final key = '${s.name}|${s.author}'.toLowerCase();
      if (seenIds.contains(s.id) || seenNameAuthor.contains(key)) {
        continue;
      }
      seenIds.add(s.id);
      seenNameAuthor.add(key);
      kept.add(s);
    }
    return kept;
  }

  Future<void> _saveSources(List<CustomSource> sources) async {
    final jsonList = sources.map((s) => s.toJson()).toList();
    await _storage!.setString(_storageKey, json.encode(jsonList));
  }

  Future<T> _mutate<T>(
    _SourceMutation<T> Function(List<CustomSource> current) calculate,
  ) {
    final operation = _mutationTail.then((_) async {
      final mutation = calculate(List<CustomSource>.of(_sources));
      final sources = mutation.sources
          .map(
            (source) =>
                source.isEnabled &&
                    script_safety.hasUnsafeSynchronousLoop(source.script)
                ? source.copyWith(isEnabled: false)
                : source,
          )
          .toList();
      await _saveSources(sources);
      _publish(sources);
      for (final id in mutation.invalidateEngines) {
        _engines[id]?.dispose();
        _engines.remove(id);
      }
      return mutation.result;
    });
    _mutationTail = operation.then<void>((_) {}, onError: (_, __) {});
    return operation;
  }

  void _publish(List<CustomSource> sources) {
    _sources
      ..clear()
      ..addAll(sources);
    _revisionController.add(++_revision);
  }

  Future<void> replaceAllSources(List<CustomSource> sources) async {
    // 同步路径只按 id 去重（同名不同 id 的云端源必须保留，
    // 不能按 name|author 折叠——否则从云端拉取的音源会被本地
    // 同名源顶掉而不显示）。
    final seenIds = <String>{};
    final merged = [
      for (final s in sources)
        if (seenIds.add(s.id)) s,
    ];
    await _mutate<void>((current) => _SourceMutation(merged, null));
  }

  Future<void> addSource(CustomSource source) async {
    await _mutate<void>(
      (current) => _SourceMutation(_dedupeSources([...current, source]), null),
    );
  }

  Future<void> updateSource(CustomSource source) async {
    await _mutate<void>((current) {
      final index = current.indexWhere((item) => item.id == source.id);
      if (index < 0) return _SourceMutation(current, null);
      current[index] = source.copyWith(updatedAt: DateTime.now());
      return _SourceMutation(
        _dedupeSources(current),
        null,
        invalidateEngines: {source.id},
      );
    });
  }

  Future<void> deleteSource(String id) async {
    await _mutate<void>(
      (current) => _SourceMutation(
        current.where((source) => source.id != id).toList(),
        null,
        invalidateEngines: {id},
      ),
    );
  }

  /// 切换源启用状态。启用时会立即初始化引擎（官方行为），
  /// 返回初始化是否成功；禁用返回 true。
  Future<bool> toggleSource(String id) async {
    final int index = _sources.indexWhere((source) => source.id == id);
    final CustomSource? target = index >= 0 ? _sources[index] : null;
    if (target == null) return true;
    final bool willEnable = !target.isEnabled;
    // 只按「静态可证的同步死循环」拦，判据和历史原因见
    // source_script_safety.dart 顶部。别在这里补混淆器指纹 / 增长循环之类的
    // 规则：fish、sixyin 那批混淆音源会被误杀，用户看到的就是
    // 「初始化失败，请检查脚本」，而脚本其实是好的。
    if (willEnable && script_safety.hasUnsafeSynchronousLoop(target.script)) {
      return false;
    }
    final previouslyEnabled = _sources
        .where((source) => source.isEnabled)
        .map((source) => source.id)
        .toSet();
    await _mutate<void>((current) {
      final curIndex = current.indexWhere((source) => source.id == id);
      if (curIndex >= 0) {
        for (int i = 0; i < current.length; i++) {
          if (i == curIndex) {
            current[i] = current[i].copyWith(isEnabled: willEnable);
          } else if (willEnable) {
            current[i] = current[i].copyWith(isEnabled: false);
          }
        }
      }
      return _SourceMutation(current, null);
    });
    // 启用时立即初始化引擎（真实加载脚本并注册 handler），
    // 而不是等到第一次请求才懒加载。
    if (willEnable) {
      final engine = _getEngine(id);
      try {
        final loaded = await engine.loadSource(target);
        if (loaded) return true;
      } catch (error) {
        AppLog.instance.record('custom_source', 'initialization step failed, rolled back below: $error', level: AppLogLevel.warning);
        // Failed initialization is rolled back below.
      }
      await _mutate<void>((current) {
        for (var i = 0; i < current.length; i++) {
          current[i] = current[i].copyWith(
            isEnabled: previouslyEnabled.contains(current[i].id),
          );
        }
        return _SourceMutation(current, null, invalidateEngines: {id});
      });
      return false;
    }
    return true;
  }

  CustomSourceEngine _getEngine(String sourceId) {
    if (!_engines.containsKey(sourceId)) {
      _engines[sourceId] = CustomSourceEngine();
    }
    return _engines[sourceId]!;
  }

  Future<String?> effectiveMusicQuality(
    String sourceId,
    String platform,
    String requested,
  ) async {
    final index = _sources.indexWhere((source) => source.id == sourceId);
    if (index < 0 || !_sources[index].isEnabled) return null;
    final source = _sources[index];
    final engine = _getEngine(sourceId);
    if (!await engine.loadSource(source)) return null;
    return engine.effectiveMusicQuality(platform, requested);
  }

  /// 加载脚本并读回它声明的能力表；脚本不存在或加载失败返回 null。
  ///
  /// 不看 `isEnabled`：音源检测需要能测「还没启用」的脚本，否则用户没法在启用前
  /// 先确认它到底通不通。
  Future<LxSourceCapabilities?> capabilitiesOf(String sourceId) async {
    final index = _sources.indexWhere((source) => source.id == sourceId);
    if (index < 0) return null;
    final engine = _getEngine(sourceId);
    if (!await engine.loadSource(_sources[index])) return null;
    return engine.capabilities;
  }

  Future<String?> getMusicUrl(
    String sourceId,
    MusicItem music, {
    String quality = '320k',
  }) async {
    final detailed = await getMusicUrlDetailed(
      sourceId,
      music,
      quality: quality,
    );
    return detailed?.url;
  }

  Future<({String url, String? type})?> getMusicUrlDetailed(
    String sourceId,
    MusicItem music, {
    String quality = '320k',
    bool requireEnabled = true,
  }) async {
    try {
      final customSource = _sources.firstWhere(
        (s) => s.id == sourceId,
        orElse: () => throw Exception('源不存在'),
      );
      if (requireEnabled && !customSource.isEnabled) return null;
      if (customSource.script.trim().isEmpty) {
        throw Exception('源脚本为空: ${customSource.name}');
      }
      final engine = _getEngine(sourceId);
      final loaded = await engine.loadSource(customSource);
      if (!loaded) {
        throw Exception('源脚本加载失败: ${customSource.name}');
      }
      return await engine.getMusicUrlDetailed(music, quality: quality);
    } catch (e) {
      // 向上抛出由调用方记录；勿静默吞掉导致“源没生效”难排查
      rethrow;
    }
  }

  Future<bool> importSource(String jsonStr) async {
    if (_exceedsScriptByteLimit(jsonStr)) return false;
    try {
      final json = jsonDecode(jsonStr);
      final source = CustomSource.fromJson(json as Map<String, dynamic>);
      final now = _clock();
      return await _mutate<bool>((current) {
        final index = current.indexWhere((item) => item.id == source.id);
        final invalidated = <String>{};
        if (index >= 0) {
          current[index] = source.copyWith(updatedAt: now);
          invalidated.add(source.id);
        } else {
          current.add(source);
        }
        return _SourceMutation(
          _dedupeSources(current),
          true,
          invalidateEngines: invalidated,
        );
      });
    } catch (e) {
      return false;
    }
  }

  Future<bool> importLxMusicScript(
    String script, {
    bool autoEnable = true,
    bool forceDisable = false,
  }) async {
    final result = await importLxMusicScriptWithResult(
      script,
      autoEnable: autoEnable,
      forceDisable: forceDisable,
    );
    return result.success;
  }

  Future<CustomSourceImportResult> importLxMusicScriptWithResult(
    String script, {
    bool autoEnable = true,
    bool forceDisable = false,
    String? sourceUrl,
  }) async {
    AppLog.instance.record(
      'custom_source.import',
      'script import started characters=${script.length}',
    );
    if (_exceedsScriptByteLimit(script)) {
      return _scriptImportFailure(
        '脚本超过 ${maximumScriptBytes ~/ (1024 * 1024)} MiB 大小限制。',
      );
    }
    if (!validateScript(script)) {
      return _scriptImportFailure('脚本头部无效：需要包含 /* ... */ 注释和非空的 @name。');
    }

    try {
      await init();
      final header = parseSourceScriptHeader(script)!;
      final name = header['name'] ?? '未命名音源';
      final description = header['description'] ?? '';
      final version = header['version'] ?? '1.0.0';
      final author = header['author'] ?? '未知';

      final saved = await _mutate<bool>((current) {
        final now = _clock();
        // 自动启用同样只看同步死循环（判据见 source_script_safety.dart 顶部）。
        // 别加严：fish 这类带混淆器陷阱的正常音源要能一次性导进来就能用。
        final shouldEnable =
            !forceDisable &&
            autoEnable &&
            !script_safety.hasUnsafeSynchronousLoop(script) &&
            !current.any((source) => source.isEnabled);
        final candidate = CustomSource(
          id: now.microsecondsSinceEpoch.toString(),
          name: name,
          description: description,
          version: version,
          author: author,
          sourceUrl: sourceUrl,
          script: script,
          createdAt: now,
          updatedAt: now,
          isEnabled: forceDisable ? false : shouldEnable,
        );
        final invalidated = <String>{};
        late final String targetId;
        final existingIndex = current.indexWhere(
          (source) => source.name == name && source.author == author,
        );
        if (existingIndex >= 0) {
          final old = current[existingIndex];
          current[existingIndex] = old.copyWith(
            description: description,
            version: version,
            // 没带链接的导入（比如手动粘贴同一份源）保留原链接，
            // 「更新」按钮才不会被一次粘贴弄丢。
            sourceUrl: sourceUrl,
            script: script,
            updatedAt: now,
            isEnabled: forceDisable ? false : old.isEnabled || shouldEnable,
          );
          targetId = old.id;
          invalidated.add(old.id);
        } else {
          current.add(candidate);
          targetId = candidate.id;
        }
        if (current.any(
          (source) => source.id == targetId && source.isEnabled,
        )) {
          for (var i = 0; i < current.length; i++) {
            if (current[i].id != targetId && current[i].isEnabled) {
              current[i] = current[i].copyWith(isEnabled: false);
            }
          }
        }
        return _SourceMutation(
          _dedupeSources(current),
          true,
          invalidateEngines: invalidated,
        );
      });
      AppLog.instance.record(
        'custom_source.persistence',
        'source mutation completed saved=$saved name="$name"',
      );
      if (!saved) {
        return _scriptImportFailure('音源保存失败：持久化操作没有确认成功。');
      }
      AppLog.instance.record(
        'custom_source.import',
        'script import succeeded name="$name" author="$author"',
      );
      return const CustomSourceImportResult.ok();
    } catch (error, stackTrace) {
      AppLog.instance.record(
        'custom_source.persistence',
        '音源保存失败：$error',
        level: AppLogLevel.error,
        stackTrace: stackTrace,
      );
      return _scriptImportFailure('音源保存失败：$error', stackTrace: stackTrace);
    }
  }

  CustomSourceImportResult _scriptImportFailure(
    String reason, {
    StackTrace? stackTrace,
  }) {
    AppLog.instance.record(
      'custom_source.import',
      reason,
      level: AppLogLevel.error,
      stackTrace: stackTrace,
    );
    return CustomSourceImportResult.failed(reason);
  }

  /// 下载 [url] 处的脚本。链接不合法、返回非 200、超时或不是合法 UTF-8
  /// 时返回 null；超时与取消由 [cancel] 处理。
  Future<String?> _downloadScript(
    String url,
    SourceRequestCancellation cancel,
  ) {
    return () async {
      final parsedUri = Uri.tryParse(url.trim());
      if (parsedUri == null ||
          parsedUri.scheme.toLowerCase() != 'https' ||
          parsedUri.host.isEmpty ||
          parsedUri.userInfo.isNotEmpty) {
        return null;
      }
      final importUri = normalizeCustomSourceScriptUrl(parsedUri);
      final response = await _importSandbox.request(importUri, const {
        'method': 'GET',
        'timeout': 15000,
        'httpsOnly': true,
      }, cancellation: cancel);
      return withSourceResponseLease(response, (owned) async {
        if (owned.statusCode != 200) return null;
        return utf8.decode(owned.bytes, allowMalformed: false);
      });
    }().timeout(
      importTimeout,
      onTimeout: () {
        cancel.cancel('import timeout');
        return null;
      },
    );
  }

  Future<bool> importSourceFromUrl(
    String url, {
    SourceRequestCancellation? cancellation,
  }) async {
    final cancel = cancellation ?? SourceRequestCancellation();
    try {
      final script = await _downloadScript(url, cancel);
      if (script == null || !validateScript(script)) return false;
      // Remote scripts remain disabled even when this is the first source,
      // and replacing an existing source also requires explicit re-enable.
      // 链接记在源上：卡片「更新」按钮之后按它重新下载。
      final result = await importLxMusicScriptWithResult(
        script,
        autoEnable: false,
        forceDisable: true,
        sourceUrl: url.trim(),
      );
      return result.success;
    } catch (_) {
      if (!cancel.isCancelled) cancel.cancel('import failed');
      return false;
    }
  }

  /// 按导入时记下的链接重新下载脚本，原地更新这个源。
  ///
  /// id、创建时间与启用状态保持不变；名称/描述/版本/作者/脚本以新脚本
  /// 文件头为准。没有链接、下载失败或脚本头无效时返回 false，提示由
  /// 调用方负责。
  Future<bool> updateSourceFromUrl(String id) async {
    final int index = _sources.indexWhere((source) => source.id == id);
    if (index < 0) return false;
    final url = _sources[index].sourceUrl;
    if (url == null || url.trim().isEmpty) return false;
    final cancel = SourceRequestCancellation();
    try {
      final script = await _downloadScript(url, cancel);
      if (script == null || !validateScript(script)) return false;
      final header = parseSourceScriptHeader(script);
      if (header == null) return false;
      final now = _clock();
      // 不过 _dedupeSources：同名不同 id 的云端源必须保留（见
      // replaceAllSources），按 name|author 去重会把刚更新的源顶掉。
      await _mutate<void>((current) {
        final position = current.indexWhere((source) => source.id == id);
        if (position < 0) return _SourceMutation(current, null);
        final old = current[position];
        current[position] = old.copyWith(
          name: header['name'] ?? old.name,
          description: header['description'] ?? '',
          version: header['version'] ?? old.version,
          author: header['author'] ?? old.author,
          script: script,
          updatedAt: now,
        );
        return _SourceMutation(current, null, invalidateEngines: {id});
      });
      return true;
    } catch (_) {
      if (!cancel.isCancelled) cancel.cancel('update failed');
      return false;
    }
  }

  String exportSource(String id) {
    final source = _sources.firstWhere((s) => s.id == id);
    return json.encode(source.toJson());
  }

  String exportAllSources() {
    final jsonList = _sources.map((s) => s.toJson()).toList();
    return json.encode(jsonList);
  }

  /// 校验音源脚本。与洛雪桌面端（`parseScriptInfo`）保持一致：
  /// 只要求脚本以 `/* ... */` 文件头注释开头，并从中解析出 `@name` 元数据，
  /// **不检查正文内容关键字**。
  ///
  /// 为什么这么宽松：
  /// - 音源脚本经常用 obfuscator.io / Unicode 变量名混淆（如 sixyin、lx），
  ///   混淆后正文不含 `EVENT_NAMES` / `musicUrl` 等明文关键字。
  ///   若校验正文关键字，这些能正常运行的源会被误拒（Windows 桌面端可用，
  ///   仅移动端被拦）。
  /// - 洛雪桌面端同样只做文件头校验，我们与其对齐，保证同一份源在两个端
  ///   行为一致。
  ///
  /// 文件头和正文启发式都不是沙箱。脚本可以导入和导出，但在运行时具备
  /// 可中断的执行期限之前保持禁用。
  /// - 文件头 `@name` 同时是导入后元数据（名称/作者/版本）的来源，要求它
  ///   存在可过滤掉纯文本、无注释的普通 JS 等非音源内容。
  bool validateScript(String script) {
    return isValidSourceScript(script);
  }

  static bool hasUnsafeSynchronousLoop(String script) =>
      script_safety.hasUnsafeSynchronousLoop(script);

  void dispose() {
    for (final engine in _engines.values) {
      engine.dispose();
    }
    _engines.clear();
    _revisionController.close();
  }
}

final class _SourceMutation<T> {
  const _SourceMutation(
    this.sources,
    this.result, {
    this.invalidateEngines = const {},
  });

  final List<CustomSource> sources;
  final T result;
  final Set<String> invalidateEngines;
}
