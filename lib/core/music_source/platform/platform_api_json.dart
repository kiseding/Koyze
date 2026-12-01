/// 从响应里按路径取字段。
///
/// 路径语法与接口目录里的 `response.fields` 一致：
///
/// * `data.lists` —— 逐层取对象字段；
/// * `Singers[].name` —— `[]` 表示「这一层是数组，逐项取后面的路径」，
///   多个结果拼成 `A/B`（歌手列表），空值自动丢掉；
/// * `data.info[0]` —— 方括号里是数字时取指定下标。
///
/// 只认识对象与数组，不认识 JSONPath 的过滤、通配等语法：接口目录里没用到，
/// 多支持一种语法就多一处要解释的行为。
library;

final RegExp _segmentPattern = RegExp(r'^(.*?)\[(\d*)\]$');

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

/// 路径指向的第一个原始值（保留数字类型，用于时长）。
Object? readPlatformApiFirst(Object? root, String path) {
  for (final value in readPlatformApiValues(root, path)) {
    if (value != null) return value;
  }
  return null;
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
String? normalizePlatformArtworkUrl(String? raw) {
  var value = raw?.trim() ?? '';
  if (value.isEmpty) return null;
  if (value.startsWith('//')) value = 'https:$value';
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme == 'http') return uri.replace(scheme: 'https').toString();
  if (uri.scheme != 'https') return null;
  return uri.toString();
}
