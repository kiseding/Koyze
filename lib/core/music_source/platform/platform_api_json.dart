/// 从响应里按路径取字段。
///
/// 路径语法与接口目录里的 `response.fields` 一致：
///
/// * `data.lists` —— 逐层取对象字段；
/// * `Singers[].name` —— `[]` 表示「这一层是数组，逐项取后面的路径」，
///   多个结果拼成 `A/B`（歌手列表），空值自动丢掉；
/// * `data.info[0]` —— 方括号里是数字时取指定下标；
/// * `data.name || data.title` —— 候选路径，按顺序取第一个非空值。
///
/// 只认识对象与数组，不认识 JSONPath 的过滤、通配等语法：接口目录里没用到，
/// 多支持一种语法就多一处要解释的行为。
library;

import 'dart:convert';

final RegExp _segmentPattern = RegExp(r'^(.*?)\[(\d*)\]$');

/// 把 `a.b || c.d` 拆成候选路径。单个路径原样返回。
List<String> splitPlatformApiPaths(String path) {
  final parts = path
      .split('||')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
  return parts.isEmpty ? const [''] : parts;
}

/// 取出一组值（数组路径会展开成多个）。
List<Object?> readPlatformApiValues(Object? root, String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return [root];
  final segments = trimmed.split('.').where((s) => s.isNotEmpty).toList();
  return _read(root, segments);
}

List<Object?> _read(Object? node, List<String> segments) {
  if (segments.isEmpty) return [node];
  final head = segments.first;
  final rest = segments.sublist(1);

  final match = _segmentPattern.firstMatch(head);
  if (match != null) {
    final key = match.group(1)!;
    final indexRaw = match.group(2)!;
    final base = key.isEmpty ? node : _child(node, key);
    if (indexRaw.isEmpty) {
      if (base is! List) return const [];
      return [for (final item in base) ..._read(item, rest)];
    }
    final index = int.tryParse(indexRaw);
    if (index == null || base is! List || index < 0 || index >= base.length) {
      return const [];
    }
    return _read(base[index], rest);
  }

  final child = _child(node, head);
  if (child == null) return const [];
  return _read(child, rest);
}

Object? _child(Object? node, String key) {
  if (node is Map) return node[key];
  return null;
}

/// 路径指向的数组；不是数组时返回空列表。
List<Object?> readPlatformApiList(Object? root, String path) {
  final values = readPlatformApiValues(root, path);
  final result = <Object?>[];
  for (final value in values) {
    if (value is List) {
      result.addAll(value);
    } else if (value != null) {
      result.add(value);
    }
  }
  return result;
}

/// 路径指向的文本；多个值用 `/` 连接，数字去掉多余的小数位。
String readPlatformApiString(Object? root, String path) {
  final values = readPlatformApiValues(root, path);
  final parts = <String>[];
  for (final value in values) {
    final text = platformApiScalarToString(value);
    if (text.isEmpty) continue;
    if (!parts.contains(text)) parts.add(text);
  }
  return parts.join('/');
}

/// 按候选路径依次尝试，返回第一个非空文本。
///
/// 字段映射允许 `a.b || a.c`：接口改版把 `name` 换成 `title` 时，旧路径先命中
/// 就继续用，两个都没有才当缺失——比整行消失好查。
String readPlatformApiStringAny(Object? root, String path) {
  for (final candidate in splitPlatformApiPaths(path)) {
    final text = readPlatformApiString(root, candidate);
    if (text.isNotEmpty) return text;
  }
  return '';
}

/// 路径指向的第一个原始值（保留数字类型，用于时长）。
Object? readPlatformApiFirst(Object? root, String path) {
  for (final value in readPlatformApiValues(root, path)) {
    if (value != null) return value;
  }
  return null;
}

/// 候选路径版本：逐条尝试，返回第一个取到的原始值。
Object? readPlatformApiFirstAny(Object? root, String path) {
  for (final candidate in splitPlatformApiPaths(path)) {
    final value = readPlatformApiFirst(root, candidate);
    if (value != null) return value;
  }
  return null;
}

/// 解 Base64 文本（支持 URL-safe 变体与省略的补位）。
///
/// 只做解码，不做猜测：解不出来就返回 null，让调用方把歌词当缺失处理。
String? decodePlatformApiBase64(String raw) {
  var text = raw.trim().replaceAll(RegExp(r'\s+'), '');
  if (text.isEmpty) return null;
  text = text.replaceAll('-', '+').replaceAll('_', '/');
  final remainder = text.length % 4;
  if (remainder > 0) text = text.padRight(text.length + 4 - remainder, '=');
  try {
    return utf8.decode(base64.decode(text), allowMalformed: true);
  } on FormatException {
    return null;
  }
}

String platformApiScalarToString(Object? value) {
  if (value == null) return '';
  if (value is String) return value.trim();
  if (value is num) {
    if (value is int) return '$value';
    if (value == value.roundToDouble()) return '${value.toInt()}';
    return '$value';
  }
  if (value is bool) return value ? 'true' : 'false';
  return '';
}

/// 用映射出的字段填封面模板（`https://.../{albummid}.jpg`）。
///
/// 模板里任何一个占位符缺值就返回 null——拼出半截地址的封面比没有封面更糟，
/// 它会被缓存成一个 404。
String? renderPlatformApiArtwork(String? template, Map<String, String> fields) {
  if (template == null || template.isEmpty) return null;
  var missing = false;
  final rendered = template.replaceAllMapped(
    RegExp(r'\{([A-Za-z_][A-Za-z0-9_]*)\}'),
    (match) {
      final value = fields[match.group(1)!] ?? '';
      if (value.isEmpty) missing = true;
      return value;
    },
  );
  if (missing) return null;
  return normalizePlatformArtworkUrl(rendered);
}

/// 封面地址统一成 https；`//host/path` 补协议。
///
/// 地址里可能还带模板占位符（酷狗返回 `.../stdmusic/{size}/...`）。这类
/// 地址不做 Uri 归一化：`Uri.toString()` 会把 `{` `}` 编码成 `%7B` `%7D`，
/// 之后的尺寸替换规则就再也匹配不上了。占位符原样留着，交给平台级
/// `artwork.upgrades` 去替换。
String? normalizePlatformArtworkUrl(String? raw) {
  var value = raw?.trim() ?? '';
  if (value.isEmpty) return null;
  if (value.startsWith('//')) value = 'https:$value';
  if (_artworkPlaceholder.hasMatch(value)) {
    // 不经过 Uri：编码过的占位符替换不回去。只校验 scheme 与 host 是否成形。
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme == 'https') return value;
    if (uri.scheme == 'http') {
      return value.replaceRange(0, uri.scheme.length, 'https');
    }
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme == 'http') return uri.replace(scheme: 'https').toString();
  if (uri.scheme != 'https') return null;
  return uri.toString();
}

/// 地址里的模板占位符，例如 `{size}`、`{w}`。
final RegExp _artworkPlaceholder = RegExp(r'\{[A-Za-z_][A-Za-z0-9_]*\}');
