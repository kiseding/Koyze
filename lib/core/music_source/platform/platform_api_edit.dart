/// 内置平台接口的本地修改。
///
/// 四个内置平台的接口是编译期常量，但域名和参数经常需要跟着服务端调整；
/// 每次改个地址就要重新编译一版并不现实。这里给内置平台留一条「本地补丁」：
/// 只记录被改动过的字段，运行时叠加到 [PlatformApi] 上。
///
/// 补丁只覆盖请求形状（名称、方法、地址、参数、请求体、请求头、超时）。
/// 响应解析仍由各平台自己的代码负责——把 `response` 映射也开放编辑，只会
/// 让界面显示一份「看起来生效、实际没人读」的配置。
///
/// 除了逐字段改，还可以整份替换：导入文件指向某个内置平台时，文件里的配置
/// 会存进 [PlatformApiOverride.replacement]，成为补丁的新基准。之后在应用内
/// 做的修改仍然只是相对它的差异，删除补丁就回到编译期内置值。
///
/// 存补丁而不是整份配置，是为了让应用后续更新内置接口时，没被用户改过的
/// 字段仍然跟着升级。
library;

import 'dart:convert';

import 'platform_api_catalog.dart';
import 'platform_api_config.dart';
import 'platform_api_import.dart';

final RegExp _callIdPattern = RegExp(r'^[a-z][A-Za-z0-9_]{0,31}$');
final RegExp _headerNamePattern = RegExp(r"^[A-Za-z0-9!#$%&'*+.^_`|~-]+$");
final RegExp _placeholderPattern = RegExp(r'\{[A-Za-z_][A-Za-z0-9_]*\}');

class PlatformApiEditException implements Exception {
  const PlatformApiEditException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一条接口被改动的字段；null 表示沿用内置值。
class PlatformApiCallPatch {
  const PlatformApiCallPatch({
    this.label,
    this.method,
    this.url,
    this.query,
    this.body,
    this.headers,
    this.timeoutSeconds,
  });

  final String? label;
  final PlatformApiMethod? method;
  final String? url;
  final Map<String, Object?>? query;
  final Map<String, Object?>? body;
  final Map<String, String>? headers;
  final int? timeoutSeconds;

  bool get isEmpty =>
      label == null &&
      method == null &&
      url == null &&
      query == null &&
      body == null &&
      headers == null &&
      timeoutSeconds == null;

  PlatformApiCall applyTo(PlatformApiCall base) {
    return PlatformApiCall(
      id: base.id,
      label: label ?? base.label,
      description: base.description,
      method: method ?? base.method,
      url: url ?? base.url,
      query: query ?? base.query,
      body: body ?? base.body,
      headers: headers ?? base.headers,
      bodyEncoding: base.bodyEncoding,
      responseType: base.responseType,
      textDecode: base.textDecode,
      signPath: base.signPath,
      sign: base.sign,
      extract: base.extract,
      then: base.then,
      response: base.response,
      timeoutSeconds: timeoutSeconds ?? base.timeoutSeconds,
      notes: base.notes,
    );
  }

  Map<String, dynamic> toJson() => {
    if (label != null) 'label': label,
    if (method != null) 'method': method!.name.toUpperCase(),
    if (url != null) 'url': url,
    if (query != null) 'query': query,
    if (body != null) 'body': body,
    if (headers != null) 'headers': headers,
    if (timeoutSeconds != null) 'timeoutSeconds': timeoutSeconds,
  };

  /// 存储里的单条补丁。类型不对或地址不再是 HTTPS 时返回 null，由上层
  /// 退回内置值——宁可用默认接口，也不要拿着一份坏地址去请求。
  static PlatformApiCallPatch? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = raw.cast<String, dynamic>();
    final label = _cleanString(map['label']);
    final url = _cleanString(map['url']);
    if (url != null && !_isAllowedCallUrl(url)) return null;
    final method = _methodFromName(map['method']);
    final timeout = _readTimeout(map['timeoutSeconds']);
    final query = _objectMap(map['query']);
    final body = _objectMap(map['body']);
    final headers = _stringMap(map['headers']);
    final patch = PlatformApiCallPatch(
      label: label,
      method: method,
      url: url,
      query: query,
      body: body,
      headers: headers,
      timeoutSeconds: timeout,
    );
    return patch.isEmpty ? null : patch;
  }
}

/// 一个内置平台的全部本地修改。
class PlatformApiOverride {
  const PlatformApiOverride({
    required this.platformId,
    required this.updatedAt,
    this.name,
    this.shortName,
    this.calls = const {},
    this.replacement,
  });

  final String platformId;
  final String? name;
  final String? shortName;

  /// 接口 id → 该接口被改动的字段。
  final Map<String, PlatformApiCallPatch> calls;

  /// 从文件导入的整份配置；非空时替换掉编译期常量，成为补丁的新基准。
  final PlatformApi? replacement;

  final DateTime updatedAt;

  bool get isEmpty =>
      replacement == null && name == null && shortName == null && calls.isEmpty;

  /// 把补丁叠到配置上。没有整份替换时基准就是 [base]；有替换时先换成
  /// 替换里的接口，再套用逐字段修改。
  PlatformApi applyTo(PlatformApi base) {
    if (base.platformId != platformId) return base;
    final replacement = this.replacement;
    final source = replacement != null && replacement.platformId == platformId
        ? replacement
        : base;
    return PlatformApi(
      platformId: source.platformId,
      name: name ?? source.name,
      shortName: shortName ?? source.shortName,
      baseUrl: source.baseUrl,
      userAgent: source.userAgent,
      referer: source.referer,
      headers: source.headers,
      calls: [
        for (final call in source.calls) calls[call.id]?.applyTo(call) ?? call,
      ],
      notes: source.notes,
      // 榜单目录与歌单导入规则不属于「逐字段可编辑」的范围，但补丁叠上去
      // 之后不能把它们弄丢：整份替换里带的歌单规则要一直生效。
      leaderboards: source.leaderboards,
      playlist: source.playlist,
      artwork: source.artwork,
    );
  }

  Map<String, dynamic> toJson() => {
    'platform': platformId,
    if (name != null) 'name': name,
    if (shortName != null) 'shortName': shortName,
    if (calls.isNotEmpty)
      'calls': {
        for (final entry in calls.entries) entry.key: entry.value.toJson(),
      },
    if (replacement != null) 'replacement': replacement!.toJson(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  /// 解析一条存储记录。平台 id 不认识、或补丁全部无效时返回 null。
  static PlatformApiOverride? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = raw.cast<String, dynamic>();
    final platformId = _cleanString(map['platform']);
    if (platformId == null ||
        !editableBuiltInPlatformIds.contains(platformId)) {
      return null;
    }
    final calls = <String, PlatformApiCallPatch>{};
    final callsRaw = map['calls'];
    if (callsRaw is Map) {
      for (final entry in callsRaw.entries) {
        final id = '${entry.key}';
        if (!_callIdPattern.hasMatch(id)) continue;
        final patch = PlatformApiCallPatch.fromJson(entry.value);
        if (patch != null) calls[id] = patch;
      }
    }
    final override = PlatformApiOverride(
      platformId: platformId,
      name: _cleanString(map['name']),
      shortName: _cleanString(map['shortName']),
      calls: calls,
      replacement: _parseReplacement(map['replacement'], platformId),
      updatedAt:
          DateTime.tryParse('${map['updatedAt'] ?? ''}') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
    return override.isEmpty ? null : override;
  }
}

/// 存储里的整份替换配置。坏掉或 id 对不上就当作没有，回落到内置值。
PlatformApi? _parseReplacement(Object? raw, String platformId) {
  if (raw is! Map) return null;
  try {
    final api = parsePlatformApiMap(
      raw.cast<String, dynamic>(),
      mode: PlatformApiParseMode.builtInReplacement,
    );
    return api.platformId == platformId ? api : null;
  } on PlatformApiImportException {
    return null;
  }
}

/// 从编辑界面的结果构造补丁，并逐项校验。
///
/// [calls] 是「接口 id → 编辑后的完整接口」；与 [base] 相同的字段不会写进
/// 补丁。校验失败抛 [PlatformApiEditException]，消息直接展示给用户。
///
/// [base] 是补丁的基准：没有整份替换时是内置配置，有替换时是那份替换配置。
/// [replacement] 原样带进结果，避免保存一次逐字段修改就把导入的整份配置
/// 丢掉。
PlatformApiOverride buildPlatformApiOverride({
  required PlatformApi base,
  required String name,
  required String shortName,
  required Map<String, PlatformApiCall> calls,
  PlatformApi? replacement,
  DateTime? now,
}) {
  if (!editableBuiltInPlatformIds.contains(base.platformId)) {
    throw PlatformApiEditException('${base.name}不支持在应用内修改接口。');
  }
  final cleanName = name.trim();
  if (cleanName.isEmpty) {
    throw const PlatformApiEditException('平台名称不能为空。');
  }
  if (cleanName.length > 40) {
    throw const PlatformApiEditException('平台名称最长 40 个字符。');
  }
  var cleanShort = shortName.trim();
  if (cleanShort.isEmpty) cleanShort = cleanName;
  if (cleanShort.length > 16) {
    throw const PlatformApiEditException('短名最长 16 个字符。');
  }

  final patches = <String, PlatformApiCallPatch>{};
  for (final baseCall in base.calls) {
    final edited = calls[baseCall.id];
    if (edited == null) {
      throw PlatformApiEditException('接口「${baseCall.label}」缺失，无法保存。');
    }
    validatePlatformApiCall(edited);
    final patch = _diffCall(baseCall, edited);
    if (patch != null) patches[baseCall.id] = patch;
  }

  return PlatformApiOverride(
    platformId: base.platformId,
    name: cleanName == base.name ? null : cleanName,
    shortName: cleanShort == base.shortName ? null : cleanShort,
    calls: patches,
    replacement: replacement,
    updatedAt: now ?? DateTime.now(),
  );
}

/// 校验一条接口的请求字段；编辑页在弹层里也会单独调用。
void validatePlatformApiCall(PlatformApiCall call) {
  final label = call.label.trim();
  if (label.isEmpty) {
    throw PlatformApiEditException('接口「${call.id}」的名称不能为空。');
  }
  if (label.length > 40) {
    throw PlatformApiEditException('接口「${call.id}」的名称最长 40 个字符。');
  }
  if (!_isAllowedCallUrl(call.url)) {
    throw PlatformApiEditException(
      '接口「$label」的地址必须是 HTTPS 绝对地址，或以 / 开头、配合 baseUrl 的相对地址。',
    );
  }
  if (call.timeoutSeconds < 1 || call.timeoutSeconds > 30) {
    throw PlatformApiEditException('接口「$label」的超时必须在 1–30 秒之间。');
  }
  for (final entry in call.headers.entries) {
    if (!_headerNamePattern.hasMatch(entry.key)) {
      throw PlatformApiEditException('接口「$label」的请求头名「${entry.key}」不合法。');
    }
    if (entry.value.contains('\r') || entry.value.contains('\n')) {
      throw PlatformApiEditException('接口「$label」的请求头「${entry.key}」包含换行。');
    }
  }
  for (final key in call.query.keys) {
    if (key.trim().isEmpty || key.contains('&') || key.contains('=')) {
      throw PlatformApiEditException('接口「$label」的参数名「$key」不合法。');
    }
  }
}

PlatformApiCallPatch? _diffCall(PlatformApiCall base, PlatformApiCall edited) {
  final label = edited.label.trim() == base.label ? null : edited.label.trim();
  final method = edited.method == base.method ? null : edited.method;
  final url = edited.url.trim() == base.url ? null : edited.url.trim();
  final timeout = edited.timeoutSeconds == base.timeoutSeconds
      ? null
      : edited.timeoutSeconds;
  final query = _sameJson(edited.query, base.query) ? null : edited.query;
  final body = _sameJson(edited.body, base.body) ? null : edited.body;
  final headers = _sameStringMap(edited.headers, base.headers)
      ? null
      : edited.headers;
  final patch = PlatformApiCallPatch(
    label: label,
    method: method,
    url: url,
    query: query,
    body: body,
    headers: headers,
    timeoutSeconds: timeout,
  );
  return patch.isEmpty ? null : patch;
}

bool _sameJson(Object? a, Object? b) {
  try {
    return jsonEncode(a) == jsonEncode(b);
  } catch (_) {
    return false;
  }
}

bool _sameStringMap(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}

bool _isHttpsUrl(String value) {
  final probe = value.replaceAll(_placeholderPattern, 'placeholder');
  final uri = Uri.tryParse(probe);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

/// 接口地址：HTTPS 绝对地址，或以 `/` 开头、由平台 baseUrl 拼起来的相对路径。
bool _isAllowedCallUrl(String value) {
  final trimmed = value.trim();
  if (trimmed.startsWith('/') && !trimmed.startsWith('//')) {
    return !trimmed.contains(RegExp(r'\s'));
  }
  return _isHttpsUrl(trimmed);
}

PlatformApiMethod? _methodFromName(Object? raw) {
  if (raw is! String) return null;
  return switch (raw.trim().toLowerCase()) {
    'get' => PlatformApiMethod.get,
    'post' => PlatformApiMethod.post,
    _ => null,
  };
}

int? _readTimeout(Object? raw) {
  final value = raw is int ? raw : int.tryParse('${raw ?? ''}');
  if (value == null || value < 1 || value > 30) return null;
  return value;
}

String? _cleanString(Object? raw) {
  if (raw is! String) return null;
  final value = raw.trim();
  return value.isEmpty ? null : value;
}

Map<String, Object?>? _objectMap(Object? raw) {
  if (raw is! Map) return null;
  return raw.map((key, value) => MapEntry('$key', value));
}

Map<String, String>? _stringMap(Object? raw) {
  if (raw is! Map) return null;
  final result = <String, String>{};
  for (final entry in raw.entries) {
    final value = entry.value;
    if (value is! String) return null;
    result['${entry.key}'] = value;
  }
  return result;
}
