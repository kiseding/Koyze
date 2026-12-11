/// 导入一份平台接口配置。
///
/// 与 [PlatformApi.toJson] 同一形状：查看页复制出来的 JSON 可以直接存档、
/// 发给别人，再从文件或链接导回来。导入不是「信任的代码」——它只描述
/// 明文 HTTP 请求，因此这里把范围卡死：
///
/// * 只接受 HTTPS 绝对地址（或以 `/` 开头、配合 `baseUrl` 的相对地址），
///   避免明文与内网地址被写进配置；
/// * 只接受 `none` / `form` / `json` 三种请求体编码；
/// * 签名（`sign`）是例外：它是配置作者自己声明的摘要规则，密钥也由作者
///   提供。这类配置导出时会带着密钥，界面上有提示；
/// * 必须有 `search`，否则这个平台无法出现在搜索里；
/// * 列表型接口必须声明响应字段映射，否则拿不到歌名与 id；
/// * 多步接口最多三步（[maxPlatformApiChainSteps]），`extract` 只能从
///   上一步的响应或响应头里取字符串，没有条件判断、没有循环。
///
/// 校验失败一律抛 [PlatformApiImportException]，消息直接展示给用户——
/// 「导入失败」四个字帮不上忙，得说清是哪一条接口、哪个字段。
library;

import 'dart:convert';

import 'platform_api_config.dart';

/// 单个导入文件的上限。
const int maxPlatformImportBytes = 512 * 1024;

/// 一份配置最多多少条接口（多步调用按步数计）。
const int maxImportedPlatformCalls = 40;

/// 一条接口最多声明几个上游取值。
const int maxPlatformApiExtractKeys = 8;

/// 一份配置里最多带多少个平台。与导入平台总数上限对齐：一份「平台包」
/// 至少不该比整个应用能装的平台还多。
const int maxPlatformsPerBundle = 20;

/// 搜索与 NAS 等虚拟来源占用的 id，导入平台不能重名。
///
/// 除应用已有的虚拟入口外，平台标识由导入配置声明。
const Set<String> reservedPlatformIds = {
  'all',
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

/// 一份配置最多写几条歌单链接规则。实际平台不会超过两三条，留出余量给
/// 短链、移动站、旧版路径这几种入口。
const int maxPlaylistLinks = 8;

/// 一条链接规则最多点名几个域名片段。
const int maxPlaylistHosts = 8;

/// 一条链接规则最多给几个取 id 的正则。
const int maxPlaylistIdPatterns = 8;

/// 封面尺寸规则最多几条（升级与降级各算）。
const int maxArtworkRules = 6;

/// 响应映射里认识的逻辑字段。写错键名时直接报错，而不是安静地少一列。
const Set<String> _knownFieldKeys = {
  'id',
  'name',
  'singer',
  'album',
  'albumId',
  'duration',
  'artwork',
  'songmid',
  'hash',
  'cover',
  'lyric',
  'translation',
  'author',
  'content',
  'time',
  'likes',
  'avatar',
  'replyTo',
  'location',
  'hotList',
  'total',
  'hasMore',
  'albumReleaseDate',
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

/// 从 JSON 文本解析一份平台配置（必须是单平台）。
///
/// 平台包（`platforms` 数组或顶层数组）要走 [parsePlatformApisJson]——
/// 这里直接报错，避免「只装进去第一个平台」这种安静的半份导入。
PlatformApi parsePlatformApiJson(String rawJson) {
  final apis = parsePlatformApisJson(rawJson);
  if (apis.length > 1) {
    throw PlatformApiImportException('这份配置里有 ${apis.length} 个平台，请用批量导入一次装完。');
  }
  return apis.single;
}

/// 从 JSON 文本解析「一个或多个平台」。
///
/// 三种外壳都认，导入方不需要让用户区分格式：
/// - 单平台直接写：`{ "platform": "id", "calls": [...] }`
/// - 带版本的单平台：`{ "format": ..., "platform": { ... } }`
/// - 平台包：`{ "format": ..., "platforms": [ { ... }, { ... } ] }`
///   或直接一个数组 `[ { ... }, { ... } ]`
List<PlatformApi> parsePlatformApisJson(String rawJson) {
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
  final entries = _platformEntriesOf(decoded);
  final apis = <PlatformApi>[];
  final seen = <String>{};
  for (final entry in entries) {
    final api = parsePlatformApiMap(entry);
    if (!seen.add(api.platformId)) {
      throw PlatformApiImportException('这份配置里「${api.platformId}」出现了不止一次。');
    }
    apis.add(api);
  }
  return apis;
}

/// 把解出来的 JSON 拆成若干个平台对象，统一三种外壳。
List<Map<String, dynamic>> _platformEntriesOf(Object? decoded) {
  final entries = <Map<String, dynamic>>[];
  void addAll(List<Object?> items) {
    for (final item in items) {
      if (item is! Map) {
        throw const PlatformApiImportException('platforms 里的每一项都必须是对象。');
      }
      entries.add(item.cast<String, dynamic>());
    }
  }

  if (decoded is List) {
    addAll(decoded);
  } else if (decoded is Map) {
    final map = decoded.cast<String, dynamic>();
    final platforms = map['platforms'];
    if (platforms is List) {
      addAll(platforms);
    } else if (platforms != null) {
      throw const PlatformApiImportException('platforms 必须是数组。');
    } else {
      entries.add(map);
    }
  } else {
    throw const PlatformApiImportException('配置的根节点必须是一个对象或对象数组。');
  }

  if (entries.isEmpty) {
    throw const PlatformApiImportException('配置里没有平台。');
  }
  if (entries.length > maxPlatformsPerBundle) {
    throw PlatformApiImportException(
      '一份配置最多 $maxPlatformsPerBundle 个平台，这份有 ${entries.length} 个。',
    );
  }
  return entries;
}

/// 只读出配置里的平台 id（可能是多个），用来决定这份文件该装到哪。
///
/// 解析失败返回空列表，由正式解析去报具体错误——这里不承担校验责任，
/// 否则同一份坏文件会先在这里报一个含糊的错。
List<String?> peekPlatformApiIds(String rawJson) {
  try {
    final decoded = jsonDecode(stripPlatformApiBom(rawJson));
    final entries = _platformEntriesOf(decoded);
    return [
      for (final entry in entries)
        if (_idOfEntry(entry) != null) _idOfEntry(entry),
    ];
  } on PlatformApiImportException {
    return const [];
  } on FormatException {
    return const [];
  }
}

String? _idOfEntry(Map<String, dynamic> entry) {
  var root = entry;
  final wrapped = entry['platform'];
  if (wrapped is Map && entry['calls'] == null) {
    root = wrapped.cast<String, dynamic>();
  }
  final id = root['platform'];
  return id is String ? id.trim() : null;
}

/// 只读出配置里的第一个平台 id，兼容旧的单平台调用点。
String? peekPlatformApiId(String rawJson) {
  final ids = peekPlatformApiIds(rawJson);
  return ids.isEmpty ? null : ids.first;
}

/// 从已经解析好的对象构造平台配置。
PlatformApi parsePlatformApiMap(Map<String, dynamic> raw) {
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
  if (reservedPlatformIds.contains(platformId)) {
    throw PlatformApiImportException('「$platformId」是应用保留标识，导入的平台不能占用。');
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
  // 图标地址和 baseUrl 一样是平台自己域名下的资源，只收 HTTPS；上限 512
  // 字符够放 CDN 长链接，又不至于让一条写错的地址把整份配置拖垮。
  final iconUrl = _optionalString(root, 'iconUrl')?.trim() ?? '';
  if (iconUrl.length > 512) {
    throw const PlatformApiImportException('iconUrl 最长 512 个字符。');
  }
  _checkHttps(iconUrl, 'iconUrl', allowEmpty: true);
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
  final search = searchMatches.first;
  if ((search.terminal.response ?? search.response) == null) {
    throw const PlatformApiImportException(
      'search 接口必须提供 response 字段映射，否则无法从响应里取出歌曲。',
    );
  }

  return PlatformApi(
    platformId: platformId,
    name: name,
    shortName: shortName,
    baseUrl: baseUrl,
    userAgent: userAgent,
    referer: referer,
    iconUrl: iconUrl,
    headers: headers,
    notes: notes,
    calls: calls,
    leaderboards: _parseLeaderboards(root['leaderboards']),
    playlist: _parsePlaylist(root['playlist'], calls),
    artwork: _parseArtwork(root['artwork']),
    scriptFields: _parseScriptFields(root['scriptFields']),
    checkQuery: _parseCheckQuery(root),
  );
}

Map<String, String> _parseScriptFields(Object? raw) {
  final fields = _stringMap(raw, 'scriptFields');
  if (fields.length > 32 ||
      fields.entries.any(
        (entry) =>
            !_variablePattern.hasMatch(entry.key) ||
            entry.value.trim().isEmpty ||
            entry.value.length > 256,
      )) {
    throw const PlatformApiImportException('scriptFields 最多 32 项，字段名或取值路径无效。');
  }
  return Map.unmodifiable(fields);
}

String _parseCheckQuery(Map<String, dynamic> root) {
  final query = _optionalString(root, 'checkQuery')?.trim() ?? '';
  if (query.length > 128) {
    throw const PlatformApiImportException('checkQuery 最长 128 个字符。');
  }
  return query;
}

/// 静态榜单目录：没有榜单列表接口时，让配置直接列出榜单 id 与名称。
List<PlatformApiLeaderboard> _parseLeaderboards(Object? raw) {
  if (raw == null) return const [];
  if (raw is! List) {
    throw const PlatformApiImportException('leaderboards 必须是数组。');
  }
  if (raw.length > maxImportedPlatformLeaderboards) {
    throw const PlatformApiImportException(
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

/// 歌单链接导入规则的解析与校验。
///
/// 这里额外卡两件事：**正则**与**跳转**。配置里的正则会在用户粘贴的链接上
/// 执行，而 Dart 的 RegExp 没有超时机制，所以拒绝嵌套量词（`(\d+)+` 这种
/// 能让回溯爆炸的写法），并限制输入长度；`followRedirect` 会让应用按配置里
/// 的地址去发请求，因此只允许 https、且跳转次数由执行器限死。
PlatformApiPlaylist? _parsePlaylist(Object? raw, List<PlatformApiCall> calls) {
  if (raw == null) return null;
  if (raw is! Map) {
    throw const PlatformApiImportException('playlist 必须是对象。');
  }
  final map = raw.cast<String, dynamic>();
  final callIds = {for (final call in calls) call.id};

  final linksRaw = map['links'];
  if (linksRaw is! List || linksRaw.isEmpty) {
    throw const PlatformApiImportException('playlist.links 必须是非空数组。');
  }
  if (linksRaw.length > maxPlaylistLinks) {
    throw PlatformApiImportException(
      'playlist.links 最多 $maxPlaylistLinks 条，这份有 ${linksRaw.length} 条。',
    );
  }
  final links = <PlatformApiPlaylistLink>[];
  for (var index = 0; index < linksRaw.length; index++) {
    final entry = linksRaw[index];
    final path = 'playlist.links[$index]';
    if (entry is! Map) {
      throw PlatformApiImportException('$path 必须是对象。');
    }
    final item = entry.cast<String, dynamic>();
    final hosts = _stringList(item['hosts'], '$path.hosts');
    if (hosts.length > maxPlaylistHosts) {
      throw PlatformApiImportException('$path.hosts 最多 $maxPlaylistHosts 条。');
    }
    for (final host in hosts) {
      final trimmed = host.trim();
      if (trimmed.isEmpty ||
          trimmed.length > 64 ||
          trimmed.contains('/') ||
          trimmed.contains(' ')) {
        throw PlatformApiImportException(
          '$path.hosts 里的「$host」不像域名片段：不要带路径、空格，长度 1–64。',
        );
      }
    }
    final patterns = _stringList(item['idPatterns'], '$path.idPatterns');
    if (patterns.isEmpty || patterns.length > maxPlaylistIdPatterns) {
      throw PlatformApiImportException(
        '$path.idPatterns 需要 1–$maxPlaylistIdPatterns 条正则。',
      );
    }
    for (final pattern in patterns) {
      _checkSafePattern(pattern, '$path.idPatterns');
    }
    links.add(
      PlatformApiPlaylistLink(
        hosts: [for (final host in hosts) host.trim().toLowerCase()],
        idPatterns: [for (final pattern in patterns) pattern],
        followRedirect: item['followRedirect'] == true,
      ),
    );
  }

  final detail = _requiredString(map, 'detail', 'playlist.detail').trim();
  if (!callIds.contains(detail)) {
    throw PlatformApiImportException('playlist.detail 指向的接口「$detail」不存在。');
  }
  final name = _optionalString(map, 'name')?.trim() ?? '';
  _checkPath(name, 'playlist.name');
  final nameCallRaw = _optionalString(map, 'nameCall')?.trim() ?? '';
  if (nameCallRaw.isNotEmpty && !callIds.contains(nameCallRaw)) {
    throw PlatformApiImportException(
      'playlist.nameCall 指向的接口「$nameCallRaw」不存在。',
    );
  }

  final paging = _parsePlaylistPaging(map['paging']);
  final trackIds = _optionalString(map, 'trackIds')?.trim() ?? '';
  _checkPath(trackIds, 'playlist.trackIds');
  final batch = _parsePlaylistBatch(map['batch'], callIds, detail: detail);
  if (trackIds.isNotEmpty && batch == null) {
    throw const PlatformApiImportException(
      'playlist.trackIds 声明了「先取 id 再批量查」，必须同时给出 playlist.batch。',
    );
  }
  if (trackIds.isEmpty && batch != null) {
    throw const PlatformApiImportException(
      'playlist.batch 只在 playlist.trackIds 非空时生效，请补上 id 数组路径。',
    );
  }

  final responseRaw = map['response'];
  final response = responseRaw == null
      ? null
      : _parseResponseMap(responseRaw, 'playlist.response');

  // 执行器最终要按一份字段映射把响应变成歌曲；映射可以写在 playlist 上，
  // 也可以写在真正返回曲目的那条 call 上。
  final sourceCallId = batch != null && batch.call.isNotEmpty
      ? batch.call
      : detail;
  final sourceCall = calls.firstWhere((call) => call.id == sourceCallId);
  final hasFieldMap =
      response != null ||
      (sourceCall.terminal.response ?? sourceCall.response) != null;
  if (!hasFieldMap) {
    throw PlatformApiImportException(
      '接口「$sourceCallId」没有 response 字段映射，导入后取不到歌名与 id。'
      '请在 playlist.response 里补一份。',
    );
  }

  return PlatformApiPlaylist(
    links: links,
    detail: detail,
    name: name,
    nameCall: nameCallRaw.isEmpty ? null : nameCallRaw,
    paging: paging,
    trackIds: trackIds,
    batch: batch,
    response: response,
  );
}

PlatformApiPlaylistPaging? _parsePlaylistPaging(Object? raw) {
  if (raw == null) return null;
  if (raw is! Map) {
    throw const PlatformApiImportException('playlist.paging 必须是对象。');
  }
  final map = raw.cast<String, dynamic>();
  final pageParam = _requiredString(
    map,
    'pageParam',
    'playlist.paging.pageParam',
  ).trim();
  if (!_variablePattern.hasMatch(pageParam)) {
    throw const PlatformApiImportException(
      'playlist.paging.pageParam 必须是字母或下划线开头的标识符。',
    );
  }
  final sizeParam = _optionalString(map, 'sizeParam')?.trim() ?? '';
  if (sizeParam.isNotEmpty && !_variablePattern.hasMatch(sizeParam)) {
    throw const PlatformApiImportException(
      'playlist.paging.sizeParam 必须是字母或下划线开头的标识符。',
    );
  }
  final pageSize = _intInRange(
    map['pageSize'],
    'playlist.paging.pageSize',
    fallback: 100,
    min: 1,
    // 酷我这类接口一次给 1000 首；再大就该考虑分批接口了。
    max: 1000,
  );
  final startPage = _intInRange(
    map['startPage'],
    'playlist.paging.startPage',
    fallback: 1,
    min: 0,
    max: 10000,
  );
  final maxPages = _intInRange(
    map['maxPages'],
    'playlist.paging.maxPages',
    fallback: 30,
    min: 1,
    max: 100,
  );
  return PlatformApiPlaylistPaging(
    pageParam: pageParam,
    sizeParam: sizeParam.isEmpty ? null : sizeParam,
    pageSize: pageSize,
    startPage: startPage,
    maxPages: maxPages,
  );
}

PlatformApiPlaylistBatch? _parsePlaylistBatch(
  Object? raw,
  Set<String> callIds, {
  required String detail,
}) {
  if (raw == null) return null;
  if (raw is! Map) {
    throw const PlatformApiImportException('playlist.batch 必须是对象。');
  }
  final map = raw.cast<String, dynamic>();
  final call = _optionalString(map, 'call')?.trim() ?? '';
  if (call.isNotEmpty && !callIds.contains(call)) {
    throw PlatformApiImportException('playlist.batch.call 指向的接口「$call」不存在。');
  }
  final idsParam = _optionalString(map, 'idsParam')?.trim() ?? 'ids';
  if (!_variablePattern.hasMatch(idsParam)) {
    throw const PlatformApiImportException(
      'playlist.batch.idsParam 必须是字母或下划线开头的标识符。',
    );
  }
  final encode = (_optionalString(map, 'encode')?.trim() ?? 'join')
      .toLowerCase();
  if (encode != 'join' && encode != 'json') {
    throw const PlatformApiImportException(
      'playlist.batch.encode 只能是 join（逗号拼接）或 json。',
    );
  }
  final itemTemplateRaw = map['itemTemplate'];
  if (itemTemplateRaw != null && itemTemplateRaw is! Map) {
    throw const PlatformApiImportException(
      'playlist.batch.itemTemplate 必须是对象。',
    );
  }
  return PlatformApiPlaylistBatch(
    call: call,
    size: _intInRange(
      map['size'],
      'playlist.batch.size',
      fallback: 100,
      min: 1,
      max: 500,
    ),
    concurrency: _intInRange(
      map['concurrency'],
      'playlist.batch.concurrency',
      fallback: 3,
      min: 1,
      max: 8,
    ),
    idsParam: idsParam,
    encode: encode,
    itemTemplate: itemTemplateRaw == null
        ? null
        : (itemTemplateRaw as Map).map((key, value) => MapEntry('$key', value)),
  );
}

int _intInRange(
  Object? raw,
  String field, {
  required int fallback,
  required int min,
  required int max,
}) {
  if (raw == null) return fallback;
  final value = raw is int ? raw : int.tryParse('$raw');
  if (value == null) {
    throw PlatformApiImportException('$field 必须是整数。');
  }
  if (value < min || value > max) {
    throw PlatformApiImportException('$field 必须在 $min–$max 之间。');
  }
  return value;
}

void _checkPath(String path, String field) {
  if (path.isEmpty) return;
  if (path.contains('\r') || path.contains('\n')) {
    throw PlatformApiImportException('$field 含换行。');
  }
}

/// 正则安全启发式：拒绝嵌套量词，限制长度。
///
/// `/a+` 这类单层量词是线性回溯；`(\d+)*` 才会在长输入上指数爆炸。这里不
/// 做完整的正则分析，只拦最典型的那种写法——配置作者真要绕过，也只能把
/// 自己卡死，链接长度另有上限兜底。
void _checkSafePattern(String pattern, String field) {
  if (pattern.length > 160) {
    throw PlatformApiImportException('$field 里的正则最长 160 个字符。');
  }
  if (pattern.contains('\r') || pattern.contains('\n')) {
    throw PlatformApiImportException('$field 里的正则含换行。');
  }
  try {
    RegExp(pattern);
  } on FormatException catch (error) {
    throw PlatformApiImportException('$field 里的正则不合法：${error.message}');
  }
  if (_hasUnsafeBacktracking(pattern)) {
    throw PlatformApiImportException(
      '$field 里的「$pattern」含嵌套量词或高回溯风险写法，'
      '在长链接上会回溯爆炸，请改写。',
    );
  }
}

/// 括号里已经有一个量词、括号外又跟一个量词。
final RegExp _nestedQuantifier = RegExp(r'\([^()]*[*+][^()]*\)\s*[*+{]');
final RegExp _nestedGroupInQuantified = RegExp(r'\([^)]*\([^)]*\)[^)]*\)\s*[*+{]');
final RegExp _braceInQuantifiedGroup = RegExp(r'\([^()]*\{[0-9,]+\}[^()]*\)\s*[*+{]');
final RegExp _alternationInQuantifiedGroup = RegExp(r'\([^()]*\|[^()]*\)\s*[*+{]');
final RegExp _backReference = RegExp(r'\\[1-9]');
final RegExp _adjacentUnbounded = RegExp(r'(?:\.\*|\.\+).*?(?:\.\*|\.\+)');

bool _hasUnsafeBacktracking(String pattern) {
  return _nestedQuantifier.hasMatch(pattern) ||
      _nestedGroupInQuantified.hasMatch(pattern) ||
      _braceInQuantifiedGroup.hasMatch(pattern) ||
      _alternationInQuantifiedGroup.hasMatch(pattern) ||
      _backReference.hasMatch(pattern) ||
      _adjacentUnbounded.hasMatch(pattern);
}

/// 封面尺寸规则。纯字符串变换，但正则会跑在接口返回的地址上，同样要过
/// 安全启发式（拒绝嵌套量词），并限制替换串长度。
PlatformApiArtwork? _parseArtwork(Object? raw) {
  if (raw == null) return null;
  if (raw is! Map) {
    throw const PlatformApiImportException('artwork 必须是对象。');
  }
  final map = raw.cast<String, dynamic>();
  final hosts = _stringList(map['hosts'], 'artwork.hosts');
  if (hosts.length > maxPlaylistHosts) {
    throw const PlatformApiImportException(
      'artwork.hosts 最多 $maxPlaylistHosts 项。',
    );
  }
  final hostPattern = RegExp(
    r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$',
  );
  final normalizedHosts = <String>{};
  for (final host in hosts) {
    final value = host.trim().toLowerCase();
    if (value.length > 253 || !hostPattern.hasMatch(value)) {
      throw PlatformApiImportException('artwork.hosts 里的「$host」必须是域名。');
    }
    normalizedHosts.add(value);
  }
  final upgrades = _parseArtworkRules(map['upgrades'], 'artwork.upgrades');
  final fallbacks = _parseArtworkRules(map['fallbacks'], 'artwork.fallbacks');
  if (normalizedHosts.isEmpty && upgrades.isEmpty && fallbacks.isEmpty) {
    throw const PlatformApiImportException(
      'artwork 至少要给一项 hosts、upgrades 或 fallbacks。',
    );
  }
  return PlatformApiArtwork(
    hosts: normalizedHosts.toList(growable: false),
    upgrades: upgrades,
    fallbacks: fallbacks,
  );
}

List<PlatformApiArtworkRule> _parseArtworkRules(Object? raw, String field) {
  if (raw == null) return const [];
  if (raw is! List) {
    throw PlatformApiImportException('$field 必须是数组。');
  }
  if (raw.length > maxArtworkRules) {
    throw PlatformApiImportException('$field 最多 $maxArtworkRules 条。');
  }
  final rules = <PlatformApiArtworkRule>[];
  for (var index = 0; index < raw.length; index++) {
    final entry = raw[index];
    final path = '$field[$index]';
    if (entry is! Map) {
      throw PlatformApiImportException('$path 必须是对象。');
    }
    final item = entry.cast<String, dynamic>();
    final pattern = _requiredString(item, 'pattern', '$path.pattern');
    _checkSafePattern(pattern, '$path.pattern');
    final replace = _optionalString(item, 'replace') ?? '';
    if (replace.length > 300) {
      throw PlatformApiImportException('$path.replace 最长 300 个字符。');
    }
    if (replace.contains('\r') || replace.contains('\n')) {
      throw PlatformApiImportException('$path.replace 含换行。');
    }
    rules.add(PlatformApiArtworkRule(pattern: pattern, replace: replace));
  }
  return rules;
}

/// Validate an edited endpoint with the same rules as a JSON import.
PlatformApiCall parsePlatformApiCall(
  Map<String, dynamic> raw, {
  required String baseUrl,
}) => _parseCall(raw, 'calls', baseUrl: baseUrl, depth: 1, nested: false);

PlatformApiCall _parseCall(
  Map<String, dynamic> raw,
  String path, {
  required String baseUrl,
  int depth = 1,
  bool nested = false,
}) {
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
    _ => throw PlatformApiImportException(
      '接口「$path」的 responseType「$responseTypeRaw」不支持。',
    ),
  };

  final decodeRaw =
      _optionalString(raw, 'decode')?.trim().toLowerCase() ?? 'none';
  final textDecode = _parseTextDecode(decodeRaw, '$path · decode');
  if (raw['signPath'] != null) {
    throw PlatformApiImportException('接口「$path」不支持 signPath，请使用通用 sign 配置。');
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
      : _parseResponseMap(responseRaw, path);

  if (!nested) {
    if (_listCallIds.contains(id) && response == null && then == null) {
      throw PlatformApiImportException('接口「$id」是列表接口，必须提供 response 映射。');
    }
    if (id == 'lyric' &&
        responseType == PlatformApiResponseType.json &&
        then == null &&
        response?.fields['lyric'] == null &&
        response?.lyricLines == null) {
      throw const PlatformApiImportException(
        'lyric 接口返回 JSON 时，必须用 response.fields.lyric 指明歌词文本的路径，'
        '或用 response.lyricLines 声明逐行数组（time + text）。',
      );
    }
  }

  // decode 作用在「一个文本值」上：整体文本响应，或映射出来的单个字段。
  // JSON 响应里只有用 response.fields.lyric 指明了唯一文本字段时才允许
  // base64；列表接口与逐行数组没有唯一的文本位置，仍然拒绝。
  if (textDecode != PlatformApiTextDecode.none &&
      responseType == PlatformApiResponseType.json &&
      response?.fields['lyric'] == null) {
    throw PlatformApiImportException(
      '接口「$path」是 JSON 响应，decode: ${textDecode.name} 需要把歌词文本路径'
      '写在 response.fields.lyric 里（例如 {"fields": {"lyric": "content"}}）。',
    );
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
    sign: sign,
    extract: extract,
    then: then,
    response: response,
    timeoutSeconds: timeout,
    notes: _stringList(raw['notes'], '$path.notes'),
  );
}

/// 解码方式：`none` / `base64` / `qrc`。
PlatformApiTextDecode _parseTextDecode(String raw, String field) =>
    switch (raw.trim().toLowerCase()) {
      'none' || '' => PlatformApiTextDecode.none,
      'base64' => PlatformApiTextDecode.base64,
      'qrc' => PlatformApiTextDecode.qrc,
      _ => throw PlatformApiImportException(
        '$field 不支持，只能是 base64 或 qrc。',
      ),
    };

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

PlatformApiResponseMap _parseResponseMap(Object raw, String callId) {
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
    lyricLines: _parseLyricLines(map['lyricLines'], callId),
    failure: _parseFailure(map['failure'], callId),
    decodes: _parseFieldDecodes(map['decode'], fields, callId),
    notes: _stringList(map['notes'], '接口「$callId」的 response.notes'),
  );
}

/// 按字段声明的解码：`{"lyric": "qrc", "translation": "base64"}`。
Map<String, PlatformApiTextDecode> _parseFieldDecodes(
  Object? raw,
  Map<String, String> fields,
  String callId,
) {
  if (raw == null) return const {};
  if (raw is! Map) {
    throw PlatformApiImportException(
      '接口「$callId」的 response.decode 必须是对象，例如 {"lyric": "qrc"}。',
    );
  }
  final result = <String, PlatformApiTextDecode>{};
  for (final entry in raw.entries) {
    final key = '${entry.key}';
    if (!fields.containsKey(key)) {
      throw PlatformApiImportException(
        '接口「$callId」的 response.decode 里的「$key」不在 response.fields 中。',
      );
    }
    final value = entry.value;
    if (value is! String) {
      throw PlatformApiImportException(
        '接口「$callId」的 response.decode「$key」必须是字符串。',
      );
    }
    final decode = _parseTextDecode(
      value,
      '接口「$callId」的 response.decode「$key」',
    );
    if (decode != PlatformApiTextDecode.none) result[key] = decode;
  }
  return result;
}

/// 业务失败判定。
PlatformApiFailure? _parseFailure(Object? raw, String callId) {
  if (raw == null) return null;
  if (raw is! Map) {
    throw PlatformApiImportException('接口「$callId」的 response.failure 必须是对象。');
  }
  final map = raw.cast<String, dynamic>();
  final code = _optionalString(map, 'code')?.trim() ?? '';
  if (code.isEmpty) {
    throw PlatformApiImportException(
      '接口「$callId」的 response.failure.code 必须是非空路径。',
    );
  }
  final codes = _stringList(
    map['codes'],
    '接口「$callId」的 response.failure.codes',
  );
  return PlatformApiFailure(code: code, codes: codes);
}

/// 歌词逐行数组的声明。
PlatformApiLyricLines? _parseLyricLines(Object? raw, String callId) {
  if (raw == null) return null;
  if (raw is! Map) {
    throw PlatformApiImportException('接口「$callId」的 response.lyricLines 必须是对象。');
  }
  final map = raw.cast<String, dynamic>();
  String required(String key) {
    final value = _optionalString(map, key)?.trim() ?? '';
    if (value.isEmpty) {
      throw PlatformApiImportException(
        '接口「$callId」的 response.lyricLines.$key 必须是非空路径。',
      );
    }
    return value;
  }

  final timeUnit = _optionalString(map, 'timeUnit')?.trim() ?? 'seconds';
  if (timeUnit != 'seconds' && timeUnit != 'milliseconds') {
    throw PlatformApiImportException(
      '接口「$callId」的 response.lyricLines.timeUnit 只能是 seconds 或 milliseconds。',
    );
  }

  return PlatformApiLyricLines(
    path: required('path'),
    time: required('time'),
    text: required('text'),
    timeUnit: timeUnit,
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
  if (allowPlaceholder) {
    final schemeIdx = value.indexOf('://');
    if (schemeIdx > 0) {
      final afterScheme = value.substring(schemeIdx + 3);
      final pathStart = afterScheme.indexOf(RegExp(r'[/?#]'));
      final authority = pathStart < 0
          ? afterScheme
          : afterScheme.substring(0, pathStart);
      if (_placeholderPattern.hasMatch(authority)) {
        throw PlatformApiImportException('$field 的域名部分不允许包含占位符。');
      }
    }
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
