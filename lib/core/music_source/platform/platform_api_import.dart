/// 导入一份平台接口配置。
///
/// 与 [PlatformApi.toJson] 同一形状：查看页复制出来的 JSON 可以直接存档、
/// 发给别人，再从文件或链接导回来。导入不是「信任的代码」——它只描述
/// 明文 HTTP 请求，因此这里把范围卡死：
///
/// * 只接受 HTTPS 绝对地址（或以 `/` 开头、配合 `baseUrl` 的相对地址），
///   避免明文与内网地址被写进配置；
/// * 只接受 `none` / `form` / `json` 三种请求体编码。eapi / weapi / wbd
///   需要各平台的私钥与算法，导入的配置没有地方放密钥，也不该把密钥
///   跟着文件传播；
/// * 签名（`sign`）是例外：它是配置作者自己声明的摘要规则，密钥也由作者
///   提供。这类配置导出时会带着密钥，界面上有提示；
/// * 必须有 `search`，否则这个平台无法出现在搜索里；
/// * 列表型接口必须声明响应字段映射，否则拿不到歌名与 id；
/// * 多步接口最多三步（[maxPlatformApiChainSteps]），`extract` 只能从
///   上一步的响应或响应头里取字符串，没有条件判断、没有循环。
///
/// 校验失败一律抛 [PlatformApiImportException]，消息直接展示给用户——
/// 「导入失败」四个字帮不上忙，得说清是哪一条接口、哪个字段。
///
/// 上面的限制针对「导入一个新平台」。替换内置平台（[PlatformApiParseMode
/// .builtInReplacement]）走的是内置 Source 里手写的加密与解析，所以
/// eapi / weapi / wbd、`bytes` 响应、`signPath` 与空字段路径都放行，也不
/// 强制响应映射——那几项本来就不由配置驱动。
library;

import 'dart:convert';

import 'platform_api_catalog.dart';
import 'platform_api_config.dart';

/// 解析模式。
enum PlatformApiParseMode {
  /// 作为新平台导入：只能用明文请求，列表接口必须能映射响应。
  importedPlatform,

  /// 替换内置平台的请求配置。内置 Source 自己处理加密与字节响应，
  /// 解析器也不读 `response` 映射，所以这几项限制在替换时放开。
  builtInReplacement,
}

/// 单个导入文件的上限。29 条内置接口导出来约 20 KiB，512 KiB 足够宽松，
/// 又能挡住把整个仓库当配置拖进来的情况。
const int maxPlatformImportBytes = 512 * 1024;

/// 一份配置最多多少条接口（多步调用按步数计）。
const int maxImportedPlatformCalls = 40;

/// 一条接口最多声明几个上游取值。
const int maxPlatformApiExtractKeys = 8;

/// 内置平台与搜索里的虚拟来源占用的 id。
///
/// 新增平台不能占用这些 id；四个内置 id 可以「替换」——配置会变成那个平台
/// 的请求配置，而不是多出一个同名平台。
const Set<String> reservedPlatformIds = {
  'all',
  'tx',
  'kg',
  'kw',
  'wy',
  'mg',
  'local',
  'favorites',
  'subsonic',
  'emby',
  'jellyfin',
  'plex',
  'audiostation',
  'webdav',
};

/// 导入配置没写 User-Agent 时用的默认值。
const String defaultImportedUserAgent =
    'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

/// 一份配置最多声明多少个静态榜单。
const int maxImportedPlatformLeaderboards = 100;

/// 响应映射里认识的逻辑字段。写错键名时直接报错，而不是安静地少一列。
const Set<String> _knownFieldKeys = {
  'id',
  'name',
  'singer',
  'album',
  'duration',
  'artwork',
  'songmid',
  'hash',
  'cover',
  'lyric',
};

const Set<String> _listCallIds = {
  'search',
  'album',
  'rankSongs',
  'rankCategories',
  'songListSearch',
  'songListDetail',
  'comments',
  'similar',
};

final RegExp _platformIdPattern = RegExp(r'^[a-z][a-z0-9_]{1,23}$');
final RegExp _callIdPattern = RegExp(r'^[a-z][A-Za-z0-9_]{0,31}$');
final RegExp _variablePattern = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,31}$');
final RegExp _headerNamePattern = RegExp(r"^[A-Za-z0-9!#$%&'*+.^_`|~-]+$");
final RegExp _placeholderPattern = RegExp(r'\{[A-Za-z_][A-Za-z0-9_]*\}');
final RegExp _leaderboardIdPattern = RegExp(r'^[A-Za-z0-9_.:-]{1,64}$');

class PlatformApiImportException implements Exception {
  const PlatformApiImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 去掉 UTF-8 BOM。
///
/// 从文件读来的字节通常已经剪掉 BOM，但链接里的文本不会——同样一份配置，
/// 存成带 BOM 的文件能导入，放到静态托管上却解析失败，排查起来很费劲。
String stripPlatformApiBom(String raw) =>
    raw.isNotEmpty && raw.codeUnitAt(0) == 0xFEFF ? raw.substring(1) : raw;

/// 从 JSON 文本解析一份平台配置。
PlatformApi parsePlatformApiJson(
  String rawJson, {
  PlatformApiParseMode mode = PlatformApiParseMode.importedPlatform,
}) {
  final text = stripPlatformApiBom(rawJson);
  if (text.trim().isEmpty) {
    throw const PlatformApiImportException('配置是空的。');
  }
  if (utf8.encode(text).length > maxPlatformImportBytes) {
    throw const PlatformApiImportException('配置超过 512 KiB，拒绝导入。');
  }
  late final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (error) {
    throw PlatformApiImportException('不是合法的 JSON：${error.message}');
  }
  if (decoded is! Map) {
    throw const PlatformApiImportException('配置的根节点必须是一个对象。');
  }
  return parsePlatformApiMap(decoded.cast<String, dynamic>(), mode: mode);
}

/// 只读出配置里的平台 id，用来决定这份文件该装到哪。
///
/// 解析失败返回 null，由正式解析去报具体错误——这里不承担校验责任，
/// 否则同一份坏文件会先在这里报一个含糊的错。
String? peekPlatformApiId(String rawJson) {
  try {
    final decoded = jsonDecode(stripPlatformApiBom(rawJson));
    if (decoded is! Map) return null;
    var root = decoded;
    final wrapped = decoded['platform'];
    if (wrapped is Map && decoded['calls'] == null) {
      root = wrapped.cast<String, dynamic>();
    }
    final id = root['platform'];
    return id is String ? id.trim() : null;
  } on FormatException {
    return null;
  }
}

/// 从已经解析好的对象构造平台配置。
PlatformApi parsePlatformApiMap(
  Map<String, dynamic> raw, {
  PlatformApiParseMode mode = PlatformApiParseMode.importedPlatform,
}) {
  final replacing = mode == PlatformApiParseMode.builtInReplacement;
  // 兼容两种外壳：直接是 PlatformApi.toJson() 的结果，或
  // `{ "format": ..., "platform": { ... } }` 这种带版本信息的包裹。
  var root = raw;
  final wrapped = raw['platform'];
  if (wrapped is Map && raw['calls'] == null) {
    root = wrapped.cast<String, dynamic>();
  }

  final platformId = _requiredString(root, 'platform', 'platform').trim();
  if (!_platformIdPattern.hasMatch(platformId)) {
    throw const PlatformApiImportException(
      'platform 只能是小写字母开头、由小写字母、数字和下划线组成的 2–24 位标识。',
    );
  }
  if (replacing) {
    if (!editableBuiltInPlatformIds.contains(platformId)) {
      throw PlatformApiImportException('「$platformId」不是可在应用内修改的内置平台，不能作为替换导入。');
    }
  } else if (reservedPlatformIds.contains(platformId)) {
    throw PlatformApiImportException('「$platformId」是内置或保留标识，导入的平台不能占用。');
  }

  final name = _requiredString(root, 'name', 'name').trim();
  if (name.length > 40) {
    throw const PlatformApiImportException('name 最长 40 个字符。');
  }
  final shortNameRaw = _optionalString(root, 'shortName')?.trim() ?? '';
  if (shortNameRaw.length > 16) {
    throw const PlatformApiImportException('shortName 最长 16 个字符。');
  }
  final shortName = shortNameRaw.isEmpty ? name : shortNameRaw;

  final baseUrl = _optionalString(root, 'baseUrl')?.trim() ?? '';
  _checkHttps(baseUrl, 'baseUrl', allowEmpty: true);
  final referer = _optionalString(root, 'referer')?.trim() ?? '';
  _checkHttps(referer, 'referer', allowEmpty: true);
  final userAgent =
      _optionalString(root, 'userAgent')?.trim() ?? defaultImportedUserAgent;
  if (userAgent.isEmpty) {
    throw const PlatformApiImportException('userAgent 不能是空字符串。');
  }

  final headers = _stringMap(root['headers'], 'headers');
  _checkHeaderLines(headers, 'headers');
  final notes = _stringList(root['notes'], 'notes');
  if (notes.length > 20) {
    throw const PlatformApiImportException('notes 最多 20 条。');
  }

  final callsRaw = root['calls'];
  if (callsRaw is! List || callsRaw.isEmpty) {
    throw const PlatformApiImportException('calls 必须是非空数组。');
  }
  if (callsRaw.length > maxImportedPlatformCalls) {
    throw PlatformApiImportException(
      '接口最多 $maxImportedPlatformCalls 条，这份有 ${callsRaw.length} 条。',
    );
  }

  final calls = <PlatformApiCall>[];
  final seenIds = <String>{};
  var totalSteps = 0;
  for (var index = 0; index < callsRaw.length; index++) {
    final entry = callsRaw[index];
    if (entry is! Map) {
      throw PlatformApiImportException('calls[$index] 必须是对象。');
    }
    final call = _parseCall(
      entry.cast<String, dynamic>(),
      'calls[$index]',
      baseUrl: baseUrl,
      mode: mode,
    );
    if (!seenIds.add(call.id)) {
      throw PlatformApiImportException('接口 id「${call.id}」重复了。');
    }
    totalSteps += call.chainLength;
    calls.add(call);
  }
  if (totalSteps > maxImportedPlatformCalls) {
    throw PlatformApiImportException(
      '把多步接口展开后共 $totalSteps 步，超过上限 $maxImportedPlatformCalls。',
    );
  }

  final searchMatches = calls.where((call) => call.id == 'search');
  if (searchMatches.isEmpty) {
    throw const PlatformApiImportException('缺少 search 接口，平台无法搜索。');
  }
  if (!replacing) {
    final search = searchMatches.first;
    final searchResponse = search.terminal.response ?? search.response;
    if (searchResponse == null) {
      throw const PlatformApiImportException(
        'search 接口必须提供 response 字段映射，否则无法从响应里取出歌曲。',
      );
    }
  }

  return PlatformApi(
    platformId: platformId,
    name: name,
    shortName: shortName,
    baseUrl: baseUrl,
    userAgent: userAgent,
    referer: referer,
    headers: headers,
    notes: notes,
    calls: calls,
    leaderboards: _parseLeaderboards(root['leaderboards']),
  );
}

/// 静态榜单目录：没有榜单列表接口时，让配置直接列出榜单 id 与名称。
List<PlatformApiLeaderboard> _parseLeaderboards(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List) {
    throw const PlatformApiImportException('leaderboards 必须是数组。');
  }
  if (raw.length > maxImportedPlatformLeaderboards) {
    throw PlatformApiImportException(
      'leaderboards 最多 $maxImportedPlatformLeaderboards 个。',
    );
  }
  final boards = <PlatformApiLeaderboard>[];
  final seen = <String>{};
  for (var index = 0; index < raw.length; index++) {
    final entry = raw[index];
    final path = 'leaderboards[$index]';
    if (entry is! Map) {
      throw PlatformApiImportException('$path 必须是对象。');
    }
    final item = entry.cast<String, dynamic>();
    final id = _optionalString(item, 'id')?.trim() ?? '';
    if (!_leaderboardIdPattern.hasMatch(id)) {
      throw PlatformApiImportException(
        '$path.id 只能是 1–64 位字母、数字、下划线、点、冒号或连字符。',
      );
    }
    final name = _optionalString(item, 'name')?.trim() ?? '';
    if (name.isEmpty || name.length > 40) {
      throw PlatformApiImportException('$path.name 必须是 1–40 个字符。');
    }
    final cover = _optionalString(item, 'coverUrl')?.trim() ?? '';
    if (cover.isNotEmpty) _checkHttps(cover, '$path.coverUrl');
    if (!seen.add(id)) {
      throw PlatformApiImportException('榜单 id「$id」重复了。');
    }
    boards.add(PlatformApiLeaderboard(id: id, name: name, coverUrl: cover));
  }
  return boards;
}

PlatformApiCall _parseCall(
  Map<String, dynamic> raw,
  String path, {
  required String baseUrl,
  PlatformApiParseMode mode = PlatformApiParseMode.importedPlatform,
  int depth = 1,
  bool nested = false,
}) {
  final replacing = mode == PlatformApiParseMode.builtInReplacement;
  if (depth > maxPlatformApiChainSteps) {
    throw PlatformApiImportException(
      '多步接口最多 $maxPlatformApiChainSteps 步，「$path」已经是第 $depth 步。',
    );
  }

  final idRaw = _optionalString(raw, 'id')?.trim() ?? '';
  if (!nested) {
    if (idRaw.isEmpty) {
      throw PlatformApiImportException('$path.id 必须是非空字符串。');
    }
    if (!_callIdPattern.hasMatch(idRaw)) {
      throw PlatformApiImportException('$path.id 必须以小写字母开头，只含字母、数字或下划线。');
    }
  } else if (idRaw.isNotEmpty && !_callIdPattern.hasMatch(idRaw)) {
    throw PlatformApiImportException('$path.id 必须以小写字母开头，只含字母、数字或下划线。');
  }
  final id = idRaw;

  final labelRaw = _optionalString(raw, 'label')?.trim() ?? '';
  final label = labelRaw.isEmpty ? id : labelRaw;

  final methodRaw =
      _optionalString(raw, 'method')?.trim().toLowerCase() ?? 'get';
  final method = switch (methodRaw) {
    'get' => PlatformApiMethod.get,
    'post' => PlatformApiMethod.post,
    _ => throw PlatformApiImportException(
      '接口「$path」的 method「$methodRaw」不支持，只能是 GET 或 POST。',
    ),
  };

  final encodingRaw =
      _optionalString(raw, 'bodyEncoding')?.trim().toLowerCase() ?? 'none';
  final bodyEncoding = switch (encodingRaw) {
    'none' || '' => PlatformApiBodyEncoding.none,
    'form' => PlatformApiBodyEncoding.form,
    'json' => PlatformApiBodyEncoding.json,
    'eapi' when replacing => PlatformApiBodyEncoding.eapi,
    'weapi' when replacing => PlatformApiBodyEncoding.weapi,
    'wbd' when replacing => PlatformApiBodyEncoding.wbd,
    'eapi' || 'weapi' || 'wbd' => throw PlatformApiImportException(
      '接口「$path」需要 $encodingRaw 加密，导入的平台只支持明文请求。',
    ),
    _ => throw PlatformApiImportException(
      '接口「$path」的 bodyEncoding「$encodingRaw」不支持。',
    ),
  };

  final responseTypeRaw =
      _optionalString(raw, 'responseType')?.trim().toLowerCase() ?? 'json';
  final responseType = switch (responseTypeRaw) {
    'json' || '' => PlatformApiResponseType.json,
    'text' => PlatformApiResponseType.text,
    'jsonp' => PlatformApiResponseType.jsonp,
    'bytes' when replacing => PlatformApiResponseType.bytes,
    'bytes' => throw PlatformApiImportException(
      '接口「$path」返回原始字节，需要平台私有的解码逻辑，不能由配置驱动。',
    ),
    _ => throw PlatformApiImportException(
      '接口「$path」的 responseType「$responseTypeRaw」不支持。',
    ),
  };

  final decodeRaw =
      _optionalString(raw, 'decode')?.trim().toLowerCase() ?? 'none';
  final textDecode = switch (decodeRaw) {
    'none' || '' => PlatformApiTextDecode.none,
    'base64' => PlatformApiTextDecode.base64,
    _ => throw PlatformApiImportException(
      '接口「$path」的 decode「$decodeRaw」不支持，只能是 base64。',
    ),
  };
  if (textDecode == PlatformApiTextDecode.base64 &&
      responseType == PlatformApiResponseType.json) {
    throw PlatformApiImportException(
      '接口「$path」是 JSON 响应，decode: base64 只能配合 text / jsonp 使用。',
    );
  }

  if (raw['signPath'] != null && !replacing) {
    throw PlatformApiImportException('接口「$path」带签名路径，导入的平台不支持 eapi/weapi 签名。');
  }

  final url = _requiredString(raw, 'url', '$path.url').trim();
  _checkUrl(url, '$path.url', baseUrl: baseUrl);

  final query = _objectMap(raw['query'], '$path.query');
  final body = _objectMap(raw['body'], '$path.body');
  final headers = _stringMap(raw['headers'], '$path.headers');
  _checkHeaderLines(headers, '$path.headers');

  final timeoutRaw = raw['timeoutSeconds'];
  final timeout = timeoutRaw is int
      ? timeoutRaw
      : int.tryParse('${timeoutRaw ?? ''}') ?? 10;
  if (timeout < 1 || timeout > 30) {
    throw PlatformApiImportException('接口「$path」的 timeoutSeconds 必须在 1–30 之间。');
  }

  final sign = _parseSign(raw['sign'], '$path.sign');

  final thenRaw = raw['then'];
  final hasThen = thenRaw != null;
  if (hasThen && thenRaw is! Map) {
    throw PlatformApiImportException('$path.then 必须是对象。');
  }
  final then = hasThen
      ? _parseCall(
          (thenRaw as Map).cast<String, dynamic>(),
          '$path.then',
          baseUrl: baseUrl,
          mode: mode,
          depth: depth + 1,
          nested: true,
        )
      : null;

  final extract = _parseExtract(
    raw['extract'],
    '$path.extract',
    hasThen: hasThen,
  );

  final responseRaw = raw['response'];
  final response = responseRaw == null
      ? null
      : _parseResponseMap(responseRaw, path, allowEmptyPath: replacing);

  if (!nested && !replacing) {
    if (_listCallIds.contains(id) && response == null && then == null) {
      throw PlatformApiImportException('接口「$id」是列表接口，必须提供 response 映射。');
    }
    if (id == 'lyric' &&
        responseType == PlatformApiResponseType.json &&
        then == null &&
        response?.fields['lyric'] == null) {
      throw const PlatformApiImportException(
        'lyric 接口返回 JSON 时，response.fields 里必须用 lyric 指明歌词文本的路径。',
      );
    }
  }

  return PlatformApiCall(
    id: id,
    label: label,
    method: method,
    url: url,
    description: _optionalString(raw, 'description')?.trim() ?? '',
    query: query,
    body: body,
    headers: headers,
    bodyEncoding: bodyEncoding,
    responseType: responseType,
    textDecode: textDecode,
    signPath: _optionalString(raw, 'signPath')?.trim(),
    sign: sign,
    extract: extract,
    then: then,
    response: response,
    timeoutSeconds: timeout,
    notes: _stringList(raw['notes'], '$path.notes'),
  );
}

PlatformApiSign? _parseSign(Object? raw, String field) {
  if (raw == null) return null;
  if (raw is! Map) {
    throw PlatformApiImportException('$field 必须是对象。');
  }
  final map = raw.cast<String, dynamic>();

  final algorithmRaw = _requiredString(map, 'algorithm', '$field.algorithm');
  final algorithm = switch (algorithmRaw.trim().toLowerCase()) {
    'md5' => PlatformApiSignAlgorithm.md5,
    'sha1' => PlatformApiSignAlgorithm.sha1,
    'sha256' => PlatformApiSignAlgorithm.sha256,
    'hmac-md5' || 'hmacmd5' => PlatformApiSignAlgorithm.hmacMd5,
    'hmac-sha1' || 'hmacsha1' => PlatformApiSignAlgorithm.hmacSha1,
    'hmac-sha256' || 'hmacsha256' => PlatformApiSignAlgorithm.hmacSha256,
    _ => throw PlatformApiImportException(
      '$field.algorithm「$algorithmRaw」不支持；可用：md5、sha1、sha256、'
      'hmac-md5、hmac-sha1、hmac-sha256。',
    ),
  };

  final template = _requiredString(map, 'template', '$field.template');
  if (template.length > 512) {
    throw PlatformApiImportException('$field.template 最长 512 个字符。');
  }
  if (template.contains('\r') || template.contains('\n')) {
    throw PlatformApiImportException('$field.template 不能包含换行。');
  }

  final signField = _requiredString(map, 'field', '$field.field').trim();
  if (!_headerNamePattern.hasMatch(signField)) {
    throw PlatformApiImportException('$field.field「$signField」不合法。');
  }

  final targetRaw = _optionalString(map, 'target')?.trim().toLowerCase() ?? '';
  final target = switch (targetRaw) {
    '' || 'query' => PlatformApiSignTarget.query,
    'body' => PlatformApiSignTarget.body,
    'header' => PlatformApiSignTarget.header,
    _ => throw PlatformApiImportException(
      '$field.target「$targetRaw」不支持，只能是 query、body 或 header。',
    ),
  };

  final encodingRaw =
      _optionalString(map, 'encoding')?.trim().toLowerCase() ?? '';
  final encoding = switch (encodingRaw) {
    '' || 'hex' => PlatformApiSignEncoding.hex,
    'base64' => PlatformApiSignEncoding.base64,
    _ => throw PlatformApiImportException(
      '$field.encoding「$encodingRaw」不支持，只能是 hex 或 base64。',
    ),
  };

  final key = _optionalString(map, 'key')?.trim() ?? '';
  if (key.length > 512) {
    throw PlatformApiImportException('$field.key 最长 512 个字符。');
  }
  if (algorithm.isHmac && key.isEmpty) {
    throw PlatformApiImportException('${algorithm.apiName} 需要提供 $field.key。');
  }

  return PlatformApiSign(
    algorithm: algorithm,
    template: template,
    field: signField,
    target: target,
    encoding: encoding,
    uppercase: map['uppercase'] == true,
    key: key,
  );
}

Map<String, String> _parseExtract(
  Object? raw,
  String field, {
  required bool hasThen,
}) {
  if (raw == null) return const {};
  if (raw is! Map) {
    throw PlatformApiImportException('$field 必须是对象。');
  }
  if (!hasThen) {
    throw PlatformApiImportException('$field 只有在声明了 then（多步接口）时才有意义。');
  }
  if (raw.length > maxPlatformApiExtractKeys) {
    throw PlatformApiImportException('$field 最多 $maxPlatformApiExtractKeys 项。');
  }
  final result = <String, String>{};
  for (final entry in raw.entries) {
    final key = '${entry.key}'.trim();
    if (!_variablePattern.hasMatch(key)) {
      throw PlatformApiImportException(
        '$field 里的变量名「$key」不合法：字母或下划线开头，只含字母、数字和下划线。',
      );
    }
    final value = entry.value;
    if (value is! String || value.trim().isEmpty) {
      throw PlatformApiImportException('$field 里的「$key」必须是非空字符串路径。');
    }
    if (value.contains('\r') || value.contains('\n')) {
      throw PlatformApiImportException('$field 里的「$key」包含换行。');
    }
    result[key] = value.trim();
  }
  return result;
}

PlatformApiResponseMap _parseResponseMap(
  Object raw,
  String callId, {
  bool allowEmptyPath = false,
}) {
  if (raw is! Map) {
    throw PlatformApiImportException('接口「$callId」的 response 必须是对象。');
  }
  final map = raw.cast<String, dynamic>();
  final listPath = _optionalString(map, 'listPath')?.trim() ?? '';

  final fieldsRaw = map['fields'];
  final fields = <String, String>{};
  if (fieldsRaw != null) {
    if (fieldsRaw is! Map) {
      throw PlatformApiImportException('接口「$callId」的 response.fields 必须是对象。');
    }
    for (final entry in fieldsRaw.entries) {
      final key = '${entry.key}';
      if (!_knownFieldKeys.contains(key)) {
        throw PlatformApiImportException(
          '接口「$callId」的字段「$key」不认识；可用字段：'
          '${_knownFieldKeys.join('、')}。',
        );
      }
      final value = entry.value;
      final paths = switch (value) {
        final String text => [text],
        final List items => [
          for (final item in items)
            if (item is String)
              item
            else
              throw PlatformApiImportException(
                '接口「$callId」的字段「$key」里每一项都必须是路径字符串。',
              ),
        ],
        _ => throw PlatformApiImportException(
          '接口「$callId」的字段「$key」必须是字符串路径或路径数组。',
        ),
      };
      final cleaned = <String>[];
      for (final path in paths) {
        final trimmed = path.trim();
        if (trimmed.isEmpty) {
          // 内置配置用空路径表示「这个字段不映射」，替换时保留原样。
          if (allowEmptyPath) {
            cleaned.add('');
            continue;
          }
          throw PlatformApiImportException('接口「$callId」的字段「$key」含空路径。');
        }
        if (trimmed.contains('\r') || trimmed.contains('\n')) {
          throw PlatformApiImportException('接口「$callId」的字段「$key」含换行。');
        }
        cleaned.add(trimmed);
      }
      if (cleaned.isEmpty) {
        throw PlatformApiImportException('接口「$callId」的字段「$key」必须至少给一条路径。');
      }
      // 内部统一成 `||` 分隔的候选路径，导出的 JSON 也就只有这一种写法。
      fields[key] = cleaned.join('||');
    }
  }

  final durationUnit =
      _optionalString(map, 'durationUnit')?.trim() ?? 'seconds';
  if (durationUnit != 'seconds' && durationUnit != 'milliseconds') {
    throw PlatformApiImportException(
      '接口「$callId」的 durationUnit 只能是 seconds 或 milliseconds。',
    );
  }

  final artworkTemplate = _optionalString(map, 'artworkTemplate')?.trim() ?? '';
  if (artworkTemplate.isNotEmpty) {
    _checkHttps(
      artworkTemplate,
      '接口「$callId」的 artworkTemplate',
      allowPlaceholder: true,
    );
  }

  return PlatformApiResponseMap(
    listPath: listPath,
    fields: fields,
    durationUnit: durationUnit,
    artworkTemplate: artworkTemplate.isEmpty ? null : artworkTemplate,
    notes: _stringList(map['notes'], '接口「$callId」的 response.notes'),
  );
}

String _requiredString(Map<String, dynamic> raw, String key, String field) {
  final value = raw[key];
  if (value is! String || value.trim().isEmpty) {
    throw PlatformApiImportException('$field 必须是非空字符串。');
  }
  return value;
}

String? _optionalString(Map<String, dynamic> raw, String key) {
  final value = raw[key];
  return value is String ? value : null;
}

Map<String, Object?> _objectMap(Object? raw, String field) {
  if (raw == null) return const {};
  if (raw is! Map) {
    throw PlatformApiImportException('$field 必须是对象。');
  }
  return raw.map((key, value) => MapEntry('$key', value));
}

Map<String, String> _stringMap(Object? raw, String field) {
  if (raw == null) return const {};
  if (raw is! Map) {
    throw PlatformApiImportException('$field 必须是对象。');
  }
  final result = <String, String>{};
  for (final entry in raw.entries) {
    final value = entry.value;
    if (value is! String) {
      throw PlatformApiImportException('$field 的值必须是字符串。');
    }
    result['${entry.key}'] = value;
  }
  return result;
}

List<String> _stringList(Object? raw, String field) {
  if (raw == null) return const [];
  if (raw is! List) {
    throw PlatformApiImportException('$field 必须是数组。');
  }
  return [
    for (final item in raw)
      if (item is String)
        item
      else
        throw PlatformApiImportException('$field 的每一项都必须是字符串。'),
  ];
}

void _checkHeaderLines(Map<String, String> headers, String field) {
  for (final entry in headers.entries) {
    if (!_headerNamePattern.hasMatch(entry.key)) {
      throw PlatformApiImportException('$field 里的请求头名「${entry.key}」不合法。');
    }
    if (entry.value.contains('\r') || entry.value.contains('\n')) {
      throw PlatformApiImportException('$field 里的请求头「${entry.key}」包含换行。');
    }
  }
}

/// 地址校验：绝对 HTTPS，或以 `/` 开头且平台填了 baseUrl 的相对路径。
void _checkUrl(String value, String field, {required String baseUrl}) {
  if (value.startsWith('//')) {
    throw PlatformApiImportException('$field 不能是协议相对地址，请写完整 https://。');
  }
  if (value.startsWith('/')) {
    if (baseUrl.isEmpty) {
      throw PlatformApiImportException('$field 是相对地址，平台必须先填 baseUrl。');
    }
    if (value.contains('\r') || value.contains('\n')) {
      throw PlatformApiImportException('$field 包含换行。');
    }
    return;
  }
  _checkHttps(value, field, allowPlaceholder: true);
}

void _checkHttps(
  String value,
  String field, {
  bool allowEmpty = false,
  bool allowPlaceholder = false,
}) {
  if (value.isEmpty) {
    if (allowEmpty) return;
    throw PlatformApiImportException('$field 不能为空。');
  }
  // 先把占位符换成普通字符再解析：`{albumId}` 在 Uri 里不是合法路径段。
  final probe = allowPlaceholder
      ? value.replaceAll(_placeholderPattern, 'placeholder')
      : value;
  final uri = Uri.tryParse(probe);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw PlatformApiImportException('$field 必须是 HTTPS 绝对地址。');
  }
  if (uri.userInfo.isNotEmpty) {
    throw PlatformApiImportException('$field 不能包含用户名或密码。');
  }
}
