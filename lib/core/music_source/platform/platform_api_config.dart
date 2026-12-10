/// 一个在线平台的全部接口定义。
///
/// 平台的地址、参数、请求头和响应映射都来自导入的配置。一条请求对应一个
/// [PlatformApiCall]，一个平台对应一份 [PlatformApi]。
///
/// 约定：
///
/// * 字符串值里的 `{name}` 是占位符，由调用方在发请求前填值；
/// * 如果整个字符串只有一个占位符（`'{page}'`），渲染后保留原类型，数字
///   还是数字、布尔还是布尔，避免 JSON 请求体里出现 `"true"`；
/// * 占位符可以是「变量 运算符 整数/变量」的简单算式（`{limit*2}`、
///   `{page+1}`、`{offset+limit}`），只支持 `+ - *`，除法会让分页算错，
///   特意不支持；
/// * 运行时变量由 [withPlatformApiRuntimeValues] 注入：`{now}`（秒）、
///   `{nowMs}`（毫秒）、`{nonce}`（16 位随机十六进制）、`{uuid}`。同一次
///   请求里这些值只生成一次，所以签名与参数用的是同一个 nonce；
/// * 占位符缺值直接抛 [ArgumentError]，不静默留下 `{keyword}` 去请求——
///   那种错误只会表现为"接口莫名返回空"，非常难查；
/// * 地址可以写绝对地址，也可以写 `/api/search` 这样以斜杠开头的相对路径，
///   后者按 [PlatformApi.baseUrl] 拼接；
/// * 需要签名的平台用 [PlatformApiSign] 描述：先渲染模板，再按算法取摘要。
///   密钥写在配置里，导出文件就会带着它——这是导入配置的既定代价，界面会
///   提示；
/// * 多步接口用 [PlatformApiCall.extract] + [PlatformApiCall.then] 串起来：
///   上一步的响应按路径取出值，下一步的模板就能用。最多三步（见
///   [maxPlatformApiChainSteps]）；
/// * 请求体支持普通表单和 JSON。接口签名使用配置声明的标准摘要算法。
///
/// 除「发什么请求」之外，配置还能声明两件**与平台无关**的能力：
///
/// * [PlatformApiPlaylist]：从分享链接导入歌单。链接规则、取数接口、分页、
///   批量换详情都由它描述，执行器在 `ConfiguredPlatform` 里，不写任何平台名；
/// * [PlatformApiArtwork]：封面地址的尺寸改写。字段映射只能给出接口返回的
///   那个地址，缩略图放大要靠几条正则替换。
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;

/// 一条调用链最多几步。多一步就要多一次往返，也更容易因为上游改版而失效；
/// 三步足够覆盖"取 id → 取详情 → 取歌词"这种最常见的串行结构。
const int maxPlatformApiChainSteps = 3;

/// 用户粘贴的歌单链接最长多少字符。
///
/// 配置里的正则会在这段文本上执行，而 Dart 的 RegExp 没有超时机制，只能从
/// 输入侧设上限：正常分享链接不超过两百字符，2048 已经很宽松。
const int maxPlaylistInputLength = 2048;

/// 请求方法。四个平台只用到 GET 与 POST。
enum PlatformApiMethod { get, post }

/// 参数如何进入请求。
enum PlatformApiBodyEncoding {
  /// 参数全在查询串，请求体为空。
  none,

  /// `application/x-www-form-urlencoded`，[PlatformApiCall.body] 即表单字段。
  form,

  /// `application/json`，[PlatformApiCall.body] 即 JSON 对象。
  json,
}

/// 响应的传输格式。
enum PlatformApiResponseType {
  /// Dio 直接解码成 Map/List。
  json,

  /// 纯文本，例如 LRC 歌词。
  text,

  /// JSONP，需要先剥掉回调函数外壳。
  jsonp,
}

/// 文本响应在解析前要不要先解码。
///
/// 有些接口把歌词放进编码/加密过的字段里：
///
/// * [base64]：最常见的「Base64 包一层 LRC」，解码结果是确定的；
/// * [qrc]：逐字歌词以十六进制密文下发（非标准 3DES + zlib + `QrcInfos`
///   外壳），由运行时按格式解开，解不开就原样返回。
///
/// 两者都不带参数、不做算法选择，所以适合写进配置；再往上就该归平台代码了。
enum PlatformApiTextDecode { none, base64, qrc }

/// 签名算法。只收标准摘要，不收"某家自己发明的拼接规则"。
enum PlatformApiSignAlgorithm {
  md5,
  sha1,
  sha256,
  hmacMd5,
  hmacSha1,
  hmacSha256;

  bool get isHmac => this == hmacMd5 || this == hmacSha1 || this == hmacSha256;

  crypto.Hash get hash => switch (this) {
    md5 || hmacMd5 => crypto.md5,
    sha1 || hmacSha1 => crypto.sha1,
    sha256 || hmacSha256 => crypto.sha256,
  };

  /// 配置里写的名字（连字符形式，便于阅读）。
  String get apiName => switch (this) {
    md5 => 'md5',
    sha1 => 'sha1',
    sha256 => 'sha256',
    hmacMd5 => 'hmac-md5',
    hmacSha1 => 'hmac-sha1',
    hmacSha256 => 'hmac-sha256',
  };
}

/// 签名结果写到哪里。
enum PlatformApiSignTarget { query, body, header }

/// 签名结果的编码。
enum PlatformApiSignEncoding { hex, base64 }

/// 一条接口的签名规则。
///
/// 只描述"拿什么算、算完放哪"，不描述各家的私有拼接逻辑——那些仍然归
/// 平台代码。模板里可以用占位符、运行时变量，以及两个由本次请求渲染结果
/// 拼出来的伪变量：
///
/// * `{signQuery}`：查询参数按 key 升序拼成 `k=v&k=v`（不额外编码）；
/// * `{signBody}`：`form` 编码下同 `{signQuery}`；`json` 编码下是请求体的
///   JSON 文本；没有请求体时为空串。
class PlatformApiSign {
  const PlatformApiSign({
    required this.algorithm,
    required this.template,
    required this.field,
    this.target = PlatformApiSignTarget.query,
    this.encoding = PlatformApiSignEncoding.hex,
    this.uppercase = false,
    this.key = '',
  });

  final PlatformApiSignAlgorithm algorithm;

  /// 待签名原文的模板，例如 `{keyword}{secret}{now}`。
  final String template;

  /// 签名写进哪个字段。
  final String field;

  final PlatformApiSignTarget target;
  final PlatformApiSignEncoding encoding;

  /// 十六进制结果是否转大写。Base64 不受影响。
  final bool uppercase;

  /// HMAC 的密钥；普通摘要算法可以留空，也可以填了配合模板里的 `{key}`。
  final String key;

  /// 签名会不会把密钥带到配置里，界面据此提示。
  bool get carriesSecret => key.isNotEmpty;

  /// 模板里可以用 `{key}` 引用 [key]，省得把密钥再抄一遍。
  String compute(Map<String, Object?> values) {
    final rendered = renderPlatformApiTemplate(
      template,
      key.isEmpty ? values : {...values, 'key': key},
    );
    final input = utf8.encode(rendered);
    final crypto.Digest digest = algorithm.isHmac
        ? crypto.Hmac(algorithm.hash, utf8.encode(key)).convert(input)
        : algorithm.hash.convert(input);
    final text = encoding == PlatformApiSignEncoding.base64
        ? base64.encode(digest.bytes)
        : digest.toString();
    return uppercase ? text.toUpperCase() : text;
  }

  Map<String, dynamic> toJson() => {
    'algorithm': algorithm.apiName,
    'template': template,
    'field': field,
    if (target != PlatformApiSignTarget.query) 'target': target.name,
    if (encoding != PlatformApiSignEncoding.hex) 'encoding': encoding.name,
    if (uppercase) 'uppercase': true,
    if (key.isNotEmpty) 'key': key,
  };
}

/// 一条接口的响应字段映射。
///
/// 映射不是解析器的替代品——各家的嵌套、回退、音质 hash 仍需平台代码处理
/// ——它是"这个接口哪些字段能变成一首歌"的公开说明，查看页据此展示，测试
/// 据此确认字段没被接口改版悄悄搬走。
class PlatformApiResponseMap {
  const PlatformApiResponseMap({
    required this.listPath,
    this.fields = const {},
    this.durationUnit = 'seconds',
    this.artworkTemplate,
    this.lyricLines,
    this.failure,
    this.decodes = const {},
    this.notes = const [],
  });

  /// 歌曲数组在响应里的路径，用 `.` 分隔；根节点就是数组时留空。
  final String listPath;

  /// 逻辑字段 → 响应路径。键固定为 `id`、`name`、`singer`、`album`、
  /// `duration`、`artwork`、`songmid`、`hash`；路径里 `[]` 表示取数组每项。
  ///
  /// 一个字段可以给多个候选路径，用 `||` 分隔（`data.name || data.title`），
  /// 按顺序取第一个非空值——接口改版时先保命，比整行消失好。
  final Map<String, String> fields;

  /// 时长单位：`seconds` 或 `milliseconds`。
  final String durationUnit;

  /// 用字段拼封面地址的模板，例如 `https://.../{albummid}.jpg`。
  final String? artworkTemplate;

  /// 歌词按「逐行数组」返回时的声明（时间 + 文本）。有了它，
  /// `fields.lyric` 就不必存在——运行时按时间轴拼成 LRC。
  final PlatformApiLyricLines? lyricLines;

  /// 业务失败判定。接口用 200 + 错误码表示失败时，声明它才能把「失败」
  /// 和「成功但没数据」分开——否则调用方只会看到一个空列表。
  final PlatformApiFailure? failure;

  /// 单个字段的解码方式，覆盖接口级的 `decode`。
  ///
  /// 同一份响应里主歌词是密文、翻译是 Base64 很常见（逐字歌词接口就是），
  /// 所以解码要能按字段分别声明：`"decode": {"lyric": "qrc",
  /// "translation": "base64"}`。没写的字段沿用接口级 `decode`。
  final Map<String, PlatformApiTextDecode> decodes;

  /// 字段 [key] 该用哪种解码；没有单独声明时返回 null，由调用方回落到
  /// 接口级 `decode`。
  PlatformApiTextDecode? decodeFor(String key) => decodes[key];

  /// 解析时必须注意的特殊处理。
  final List<String> notes;

  Map<String, dynamic> toJson() => {
    'listPath': listPath,
    'fields': fields,
    'durationUnit': durationUnit,
    if (artworkTemplate != null) 'artworkTemplate': artworkTemplate,
    if (lyricLines != null) 'lyricLines': lyricLines!.toJson(),
    if (failure != null) 'failure': failure!.toJson(),
    if (decodes.isNotEmpty)
      'decode': {for (final e in decodes.entries) e.key: e.value.name},
    if (notes.isNotEmpty) 'notes': notes,
  };
}

/// 歌词是「每行一个对象」的数组时的映射：`data.lrclist[] {time, lineLyric}`。
///
/// 时间单位与 [PlatformApiResponseMap.durationUnit] 无关，单独声明：同一份响应里
/// 歌曲时长用秒、歌词时间戳用毫秒很常见。
class PlatformApiLyricLines {
  const PlatformApiLyricLines({
    required this.path,
    required this.time,
    required this.text,
    this.timeUnit = 'seconds',
  });

  /// 行数组在响应里的路径，`[]` 由运行时补。
  final String path;

  /// 每行里时间字段的路径，相对行对象。
  final String time;

  /// 每行里歌词文本字段的路径，相对行对象。
  final String text;

  /// 时间单位：`seconds` 或 `milliseconds`。
  final String timeUnit;

  Map<String, dynamic> toJson() => {
    'path': path,
    'time': time,
    'text': text,
    'timeUnit': timeUnit,
  };
}

/// 业务失败判定：接口用 HTTP 200 回错误码时，靠它区分「失败」与「空结果」。
///
/// [code] 是错误码所在的路径。命中 [codes] 里的任一值就抛错；[codes] 留空
/// 时只要该路径有值就算失败（适用于「非空即为错误信息」的接口）。
class PlatformApiFailure {
  const PlatformApiFailure({required this.code, this.codes = const []});

  /// 错误码在响应里的路径，例如 `status_info.status_msg`。
  final String code;

  /// 视为失败的取值。留空表示「路径有值即失败」。
  final List<String> codes;

  Map<String, dynamic> toJson() => {
    'code': code,
    if (codes.isNotEmpty) 'codes': codes,
  };
}

/// 一条接口：地址、参数、请求头、响应形态，以及可选的签名与后续步骤。
class PlatformApiCall {
  const PlatformApiCall({
    this.id = '',
    this.label = '',
    required this.method,
    required this.url,
    this.description = '',
    this.query = const {},
    this.body = const {},
    this.headers = const {},
    this.bodyEncoding = PlatformApiBodyEncoding.none,
    this.responseType = PlatformApiResponseType.json,
    this.textDecode = PlatformApiTextDecode.none,
    this.sign,
    this.extract = const {},
    this.then,
    this.response,
    this.timeoutSeconds = 10,
    this.notes = const [],
  });

  /// 稳定标识，例如 `search`、`lyricDownload`。同一平台内唯一。
  /// 只有调用链的第一步需要 id，后续步骤留空。
  final String id;

  /// 展示名，例如「搜索」「歌词下载」。
  final String label;

  /// 这条接口在做什么、为什么这么调。
  final String description;

  final PlatformApiMethod method;

  /// 地址模板；可含 `{albumId}` 这类占位符。以 `/` 开头时按平台 baseUrl
  /// 拼接，便于同一家换域名时只改一处。
  final String url;

  /// 查询参数模板。值可以是字符串模板、数字、布尔或嵌套结构。
  final Map<String, Object?> query;

  /// 请求体模板，含义由 [bodyEncoding] 决定。
  final Map<String, Object?> body;

  /// 这条接口额外的请求头；值可以含占位符。平台公共头由
  /// [PlatformApi.defaultHeaders] 提供。
  final Map<String, String> headers;

  final PlatformApiBodyEncoding bodyEncoding;
  final PlatformApiResponseType responseType;

  /// 文本响应是否要先做 Base64 解码（歌词接口常见）。
  final PlatformApiTextDecode textDecode;

  /// 明文接口的签名规则；不需要签名为 null。
  final PlatformApiSign? sign;

  /// 从本步响应里取值，供 [then] 使用。键是变量名，值是响应路径；
  /// `@header.xxx` 读响应头，`@status` 读状态码。
  final Map<String, String> extract;

  /// 下一步请求。为空表示这就是最后一步。
  final PlatformApiCall? then;

  final PlatformApiResponseMap? response;

  final int timeoutSeconds;

  /// 与 [description] 不同，这里放实现层面的坑，例如"专辑接口不返回歌手名"。
  final List<String> notes;

  bool get hasBody =>
      body.isNotEmpty || bodyEncoding != PlatformApiBodyEncoding.none;

  /// 这条接口（含调用链后续步骤）用到的全部占位符变量名。
  ///
  /// 只取变量名：`{rankId|int}` 记作 `rankId`，`{page+1}` 记作 `page`。
  /// 调用方据此判断接口的定位方式——按关键词搜，还是按单曲标识取详情。
  Set<String> get placeholderNames {
    final names = <String>{};
    void scan(Object? value) {
      if (value is String) {
        for (final match in _placeholder.allMatches(value)) {
          final raw = match.group(1)!.split('|').first.trim();
          names.add(
            raw
                .split(RegExp(r'[+\-*\s]'))
                .firstWhere((part) => part.isNotEmpty, orElse: () => raw),
          );
        }
      } else if (value is Map) {
        for (final entry in value.entries) {
          scan(entry.key);
          scan(entry.value);
        }
      } else if (value is Iterable) {
        for (final item in value) {
          scan(item);
        }
      }
    }

    scan(url);
    scan(query);
    scan(body);
    scan(headers);
    if (then != null) names.addAll(then!.placeholderNames);
    return names;
  }

  /// 调用链的步数；单步接口为 1。
  int get chainLength => then == null ? 1 : 1 + then!.chainLength;

  /// 链尾——响应映射与响应类型都以它为准。
  PlatformApiCall get terminal => then?.terminal ?? this;

  Map<String, dynamic> toJson() => {
    if (id.isNotEmpty) 'id': id,
    if (label.isNotEmpty) 'label': label,
    if (description.isNotEmpty) 'description': description,
    'method': method.name.toUpperCase(),
    'url': url,
    if (query.isNotEmpty) 'query': query,
    if (body.isNotEmpty) 'body': body,
    if (headers.isNotEmpty) 'headers': headers,
    if (bodyEncoding != PlatformApiBodyEncoding.none)
      'bodyEncoding': bodyEncoding.name,
    'responseType': responseType.name,
    if (textDecode != PlatformApiTextDecode.none) 'decode': textDecode.name,
    if (sign != null) 'sign': sign!.toJson(),
    if (extract.isNotEmpty) 'extract': extract,
    if (then != null) 'then': then!.toJson(),
    if (response != null) 'response': response!.toJson(),
    'timeoutSeconds': timeoutSeconds,
    if (notes.isNotEmpty) 'notes': notes,
  };
}

/// 配置里直接声明的一个榜单。
///
/// 有些平台没有可用的「榜单目录」接口，但已知榜单 ID 与名称。让配置自带
/// 目录，导入后榜单页就能列出它们。列表歌曲由 `rankSongs` 接口按这里的 ID
/// 拉取。
class PlatformApiLeaderboard {
  const PlatformApiLeaderboard({
    required this.id,
    required this.name,
    this.coverUrl = '',
  });

  /// 平台内的榜单 id；展示时会加上 `<platform>:` 前缀。
  final String id;
  final String name;
  final String coverUrl;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (coverUrl.isNotEmpty) 'coverUrl': coverUrl,
  };
}

/// 一条「分享链接 → 歌单 id」的识别规则。
///
/// 链接形态是平台自己的事：QQ 用 `/playlist/123`，酷我混用 `?id=` 与
/// `/playlist_detail/`，网易还会发 `163cn.tv` 短链。所以这里只描述两件事：
/// 域名要点名哪些，id 要从哪几个正则里取。
class PlatformApiPlaylistLink {
  const PlatformApiPlaylistLink({
    this.hosts = const [],
    required this.idPatterns,
    this.followRedirect = false,
  });

  /// 链接里必须出现的域名片段，不区分大小写。留空表示这条规则不限定域名
  /// ——用户直接粘一串数字时就是这种情形，此时由 [idPatterns] 的严格程度
  /// 决定要不要接。
  final List<String> hosts;

  /// 从链接里取 id 的正则，按顺序试，取第 1 个捕获组。不用 `(?<name>)`
  /// 的命名组：一份配置里组号比名字更容易核对，也少一种写法要支持。
  final List<String> idPatterns;

  /// 先请求这条链接、读 `Location` 再匹配 id。短链分享（网易 `163cn.tv`）
  /// 必须开这个：短链本身不含 id。
  final bool followRedirect;

  Map<String, dynamic> toJson() => {
    if (hosts.isNotEmpty) 'hosts': hosts,
    'idPatterns': idPatterns,
    if (followRedirect) 'followRedirect': true,
  };
}

/// 歌单曲目的分页规则。
///
/// 分页参数名各家不同（`page`/`pn`/`pageIndex`），起始页也不同；执行器只
/// 负责按这里说的名字填值，并在一页取不满时停下。
class PlatformApiPlaylistPaging {
  const PlatformApiPlaylistPaging({
    required this.pageParam,
    this.sizeParam,
    this.pageSize = 100,
    this.startPage = 1,
    this.maxPages = 30,
  });

  /// 页码参数名；同时会把 `page`、`pageIndex`（从 0 起）都填进变量表，
  /// 配置里用哪个都行。
  final String pageParam;

  /// 每页条数参数名，留空表示接口不支持指定页大小。
  final String? sizeParam;

  final int pageSize;

  /// 第一页的页码。酷我用 `pn=0`，酷狗用 `page=1`。
  final int startPage;

  /// 页数上限，防止接口在"不满一页"之外又返回满页而导致死循环。
  final int maxPages;

  Map<String, dynamic> toJson() => {
    'pageParam': pageParam,
    if (sizeParam != null && sizeParam!.isNotEmpty) 'sizeParam': sizeParam,
    'pageSize': pageSize,
    'startPage': startPage,
    'maxPages': maxPages,
  };
}

/// 「先拿 id 数组、再批量换详情」的规则。
///
/// 有些平台（网易）的歌单接口只回曲目 id，歌曲信息得另外按批查。批量请求
/// 的参数经常不是简单的逗号串（网易要 `[{"id":1,"v":0}]` 的 JSON），所以
/// 这里允许给单条 id 写模板，由执行器渲染成数组再按 [encode] 编码。
class PlatformApiPlaylistBatch {
  const PlatformApiPlaylistBatch({
    this.call = '',
    this.size = 100,
    this.concurrency = 3,
    this.idsParam = 'ids',
    this.encode = 'join',
    this.itemTemplate,
  });

  /// 批量接口的 call id。留空表示"沿用 detail"，只用于 detail 自己支持
  /// `ids` 参数的平台。
  final String call;

  /// 一次请求带多少个 id。接口对数量敏感时调小。
  final int size;

  /// 并发批数。太高容易被限流，也太不礼貌。
  final int concurrency;

  /// 编码后的 id 串写进哪个参数名。
  final String idsParam;

  /// `join`（`1,2,3`）或 `json`（`["1","2"]`）。给了 [itemTemplate] 时，
  /// `json` 编码的是渲染后的对象数组。
  final String encode;

  /// 单个 id 的元素模板，例如 `{"id": "{id}", "v": 0}`。留空则元素就是
  /// id 字符串本身。
  final Map<String, Object?>? itemTemplate;

  Map<String, dynamic> toJson() => {
    if (call.isNotEmpty) 'call': call,
    'size': size,
    'concurrency': concurrency,
    'idsParam': idsParam,
    'encode': encode,
    if (itemTemplate != null) 'itemTemplate': itemTemplate,
  };
}

/// 一份平台如何把分享链接变成歌单曲目。
///
/// 这是可选能力：没写这段的平台只是不支持「从链接导入」，搜索、歌词、
/// 封面、刮削都不受影响。
///
/// 两类形态都覆盖：
///
/// * **一次到位**（酷我、酷狗、QQ）：[detail] 直接返回曲目列表，需要翻页就
///   加 [paging]；
/// * **两段式**（网易）：[detail] 只返回 id 数组，声明 [trackIds] 后由
///   [batch] 描述的接口按批换详情。
class PlatformApiPlaylist {
  const PlatformApiPlaylist({
    required this.links,
    required this.detail,
    this.name = '',
    this.nameCall,
    this.paging,
    this.trackIds = '',
    this.batch,
    this.response,
  });

  final List<PlatformApiPlaylistLink> links;

  /// 取歌单的接口 id。执行器会传 `playlistId`，以及分页用的页码/页大小。
  final String detail;

  /// 歌单名在响应里的路径；留空时由 [nameCall] 或兜底名补上。
  final String name;

  /// 另发一条接口取歌单名的 call id（酷狗的 `special/info`）。
  final String? nameCall;

  final PlatformApiPlaylistPaging? paging;

  /// 曲目 id 数组在 detail 响应里的路径，例如 `playlist.trackIds[].id`。
  /// 非空时必须同时声明 [batch]。
  final String trackIds;

  final PlatformApiPlaylistBatch? batch;

  /// 曲目字段映射；为空时沿用 [detail] 那条 call 的 response。
  final PlatformApiResponseMap? response;

  bool get usesBatch => trackIds.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'links': links.map((link) => link.toJson()).toList(growable: false),
    'detail': detail,
    if (name.isNotEmpty) 'name': name,
    if (nameCall != null) 'nameCall': nameCall,
    if (paging != null) 'paging': paging!.toJson(),
    if (trackIds.isNotEmpty) 'trackIds': trackIds,
    if (batch != null) 'batch': batch!.toJson(),
    if (response != null) 'response': response!.toJson(),
  };
}

/// 一条封面地址改写规则。
///
/// 搜索结果里的封面常常是缩略图（`R500x500`、`/120/`、`?param=200y200`），
/// 各家 CDN 的写法互不相同。这类改写是纯字符串变换，没必要写进平台代码：
/// 用一条正则 + 替换串描述即可，`$1`…`$9` 引用捕获组。
class PlatformApiArtworkRule {
  const PlatformApiArtworkRule({required this.pattern, required this.replace});

  final String pattern;
  final String replace;

  Map<String, dynamic> toJson() => {'pattern': pattern, 'replace': replace};
}

/// 封面地址的升级与降级规则。
///
/// [upgrades] 依次叠加，得到「尽量大」的那版；[fallbacks] 各作用一次，产出
/// 备用候选——有些 CDN 元数据认得 1000px 的地址，实际取图却只放行 500px，
/// 播放器据此逐个重试。
class PlatformApiArtwork {
  const PlatformApiArtwork({
    this.hosts = const [],
    this.upgrades = const [],
    this.fallbacks = const [],
  });

  /// CDN hosts or parent domains, used by consumers that only have a URL.
  final List<String> hosts;
  final List<PlatformApiArtworkRule> upgrades;
  final List<PlatformApiArtworkRule> fallbacks;

  bool get isEmpty => hosts.isEmpty && upgrades.isEmpty && fallbacks.isEmpty;

  Map<String, dynamic> toJson() => {
    if (hosts.isNotEmpty) 'hosts': hosts,
    if (upgrades.isNotEmpty)
      'upgrades': upgrades.map((rule) => rule.toJson()).toList(growable: false),
    if (fallbacks.isNotEmpty)
      'fallbacks': fallbacks
          .map((rule) => rule.toJson())
          .toList(growable: false),
  };
}

/// 一份平台接口配置。
class PlatformApi {
  const PlatformApi({
    required this.platformId,
    required this.name,
    required this.shortName,
    required this.baseUrl,
    required this.userAgent,
    required this.referer,
    required this.calls,
    this.iconUrl = '',
    this.headers = const {},
    this.notes = const [],
    this.leaderboards = const [],
    this.playlist,
    this.artwork,
    this.scriptFields = const {},
    this.checkQuery = '',
  });

  /// 配置声明的稳定平台标识，用于匹配搜索结果和音源脚本。
  final String platformId;

  final String name;
  final String shortName;

  /// 平台图标地址（HTTPS），可为空。榜单胶囊、导入确认等界面拿它当平台
  /// 头像；为空时由界面回退到全名或品牌色点。
  final String iconUrl;

  /// 主要服务地址。既用于展示，也用于拼接 [PlatformApiCall.url] 里的
  /// 相对路径；每条绝对地址的接口仍然自带完整地址，换域名时不必改两处。
  final String baseUrl;

  final String userAgent;
  final String referer;

  /// 平台级附加请求头，例如酷我的 `Cookie: kw_token=`。
  final Map<String, String> headers;

  final List<PlatformApiCall> calls;

  /// 静态榜单目录。为空时走 `rankCategories` 接口；非空时优先用这里的值。
  final List<PlatformApiLeaderboard> leaderboards;

  /// 「从分享链接导入歌单」规则。为空表示这个平台不支持该入口。
  final PlatformApiPlaylist? playlist;

  /// 封面地址的尺寸改写规则。为空时原样使用接口返回的地址。
  final PlatformApiArtwork? artwork;

  /// Map LX script field names to paths in the original song response.
  final Map<String, String> scriptFields;

  /// Search term for the optional playback health check.
  final String checkQuery;

  /// 平台级注意事项，例如"全部接口免登录"。
  final List<String> notes;

  /// 发请求时默认带上的头；调用方可以在此基础上覆盖。
  Map<String, String> get defaultHeaders => {
    'User-Agent': userAgent,
    if (referer.isNotEmpty) 'Referer': referer,
    ...headers,
  };

  List<String> get callIds =>
      calls.map((call) => call.id).toList(growable: false);

  PlatformApiCall? call(String id) {
    for (final call in calls) {
      if (call.id == id) return call;
    }
    return null;
  }

  /// 取接口并渲染成一次可直接发出的请求。
  ///
  /// 缺接口或占位符缺值都会抛 [ArgumentError]：配置写错应该在测试里炸，
  /// 而不是在用户点搜索时悄悄返回空列表。
  PlatformApiRequest resolve(String callId, Map<String, Object?> values) {
    final apiCall = call(callId);
    if (apiCall == null) {
      throw ArgumentError.value(callId, 'callId', '$platformId 没有这个接口');
    }
    return resolveCall(apiCall, values);
  }

  /// 渲染任意一条接口（包括调用链里的后续步骤，它们没有 id）。
  PlatformApiRequest resolveCall(
    PlatformApiCall apiCall,
    Map<String, Object?> values,
  ) {
    // 运行时变量在这里生成一次，平台公共头与接口模板共用同一份，
    // 免得同一个 nonce 在参数和签名里各生成一次。
    final vars = withPlatformApiRuntimeValues(values);
    final request = apiCall.resolve(vars, baseUrl: baseUrl);
    return PlatformApiRequest(
      call: apiCall,
      uri: request.uri,
      query: request.query,
      body: request.body,
      headers: {..._renderHeaders(vars), ...request.headers},
    );
  }

  Map<String, String> _renderHeaders(Map<String, Object?> vars) => {
    'User-Agent': userAgent,
    if (referer.isNotEmpty) 'Referer': referer,
    for (final entry in headers.entries)
      entry.key: renderPlatformApiTemplate(entry.value, vars),
  };

  Map<String, dynamic> toJson() => {
    'platform': platformId,
    'name': name,
    'shortName': shortName,
    if (iconUrl.isNotEmpty) 'iconUrl': iconUrl,
    'baseUrl': baseUrl,
    'userAgent': userAgent,
    'referer': referer,
    if (headers.isNotEmpty) 'headers': headers,
    if (notes.isNotEmpty) 'notes': notes,
    if (leaderboards.isNotEmpty)
      'leaderboards': leaderboards
          .map((board) => board.toJson())
          .toList(growable: false),
    if (playlist != null) 'playlist': playlist!.toJson(),
    if (artwork != null && !artwork!.isEmpty) 'artwork': artwork!.toJson(),
    if (scriptFields.isNotEmpty) 'scriptFields': scriptFields,
    if (checkQuery.isNotEmpty) 'checkQuery': checkQuery,
    'calls': calls.map((call) => call.toJson()).toList(growable: false),
  };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

/// 渲染后的请求：地址、查询串、请求体都已填好值。
class PlatformApiRequest {
  const PlatformApiRequest({
    required this.call,
    required this.uri,
    required this.query,
    required this.body,
    required this.headers,
  });

  final PlatformApiCall call;
  final Uri uri;
  final Map<String, Object?> query;
  final Map<String, Object?> body;
  final Map<String, String> headers;

  String get method => call.method == PlatformApiMethod.post ? 'POST' : 'GET';

  /// 查询串的展示形式，查看页与测试用。
  String get queryPreview {
    if (query.isEmpty) return '';
    return query.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('&');
  }

  Map<String, dynamic> toJson() => {
    'method': method,
    'uri': uri.toString(),
    if (query.isNotEmpty) 'query': query,
    if (body.isNotEmpty) 'body': body,
  };
}

/// 占位符：变量名，或「变量 运算符 整数/变量」的简单算式。
final RegExp _placeholder = RegExp(
  r'\{([A-Za-z_][A-Za-z0-9_]*(?:\s*[+\-*]\s*(?:[A-Za-z_][A-Za-z0-9_]*|\d+))?'
  r'(?:\s*\|\s*(?:digits|int))?)\}',
);

final RegExp _arithmetic = RegExp(
  r'^([A-Za-z_][A-Za-z0-9_]*)\s*([+\-*])\s*([A-Za-z_][A-Za-z0-9_]*|\d+)$',
);

final RegExp _identifier = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

/// 注入运行时变量：`{now}`、`{nowMs}`、`{nonce}`、`{uuid}`。
///
/// 已经注入过的 map 原样返回——同一次请求里 `resolve` 会被调用多次
/// （接口本身、平台公共头），nonce 必须保持一致。
Map<String, Object?> withPlatformApiRuntimeValues(
  Map<String, Object?> values, {
  DateTime? now,
}) {
  if (values.containsKey('nonce') && values.containsKey('now')) return values;
  final clock = now ?? DateTime.now();
  final random = Random();
  return {
    'now': clock.millisecondsSinceEpoch ~/ 1000,
    'nowMs': clock.millisecondsSinceEpoch,
    'nonce': _randomHex(random, 16),
    'uuid': _randomUuid(random),
    ...values,
  };
}

String _randomHex(Random random, int length) {
  const digits = '0123456789abcdef';
  return List.generate(
    length,
    (_) => digits[random.nextInt(digits.length)],
    growable: false,
  ).join();
}

String _randomUuid(Random random) {
  String block(int length) => _randomHex(random, length);
  return '${block(8)}-${block(4)}-4${block(3)}-'
      '${'89ab'[random.nextInt(4)]}${block(3)}-${block(12)}';
}

/// 占位符的取值。
///
/// 支持 `{key}`、`{key+1}`、`{key*digits}` 之外，还支持两个取值过滤器：
///
/// * `{key|digits}` —— 从字符串里只取数字。同一个实体在不同接口里常带前缀
///   （`MUSIC_118990`），而参数只吃纯数字。结果是字符串，不会掉前导 0
///   （`003OUlho` 这种 songmid 去掉前导 0 就废了）。
/// * `{key|int}` —— 把值转成整数。榜单 id、分页号这类参数有些接口只认
///   JSON 数字，传字符串会被当成「没有这个榜单」而不是报错，排查起来很费劲。
Object? _valueOf(String raw, Map<String, Object?> values, String template) {
  var key = raw.trim();
  var digitsOnly = false;
  var asInt = false;
  final filter = RegExp(r'\|\s*(digits|int)$').firstMatch(key);
  if (filter != null) {
    digitsOnly = filter.group(1) == 'digits';
    asInt = filter.group(1) == 'int';
    key = key.substring(0, filter.start).trim();
  }

  final value = _valueOfPlain(key, values, template);
  if (asInt) return _asInt(value, raw, template);
  if (!digitsOnly) return value;
  final text = value is String ? value : '$value';
  final digits = RegExp(r'\d+').firstMatch(text)?.group(0);
  if (digits == null) {
    throw ArgumentError('占位符 {$raw} 的取值「$text」里没有数字（模板 $template）');
  }
  return digits;
}

Object? _valueOfPlain(
  String raw,
  Map<String, Object?> values,
  String template,
) {
  final key = raw.trim();
  if (values.containsKey(key)) return values[key];

  final arithmetic = _arithmetic.firstMatch(key);
  if (arithmetic != null) {
    final baseKey = arithmetic.group(1)!;
    final operator = arithmetic.group(2)!;
    final operandRaw = arithmetic.group(3)!;
    if (!values.containsKey(baseKey)) {
      throw ArgumentError(
        '接口模板 $template 缺少参数 $baseKey；'
        '已提供：${values.keys.join(', ')}',
      );
    }
    final base = _asInt(values[baseKey], baseKey, template);
    final int operand;
    if (RegExp(r'^\d+$').hasMatch(operandRaw)) {
      operand = int.parse(operandRaw);
    } else {
      if (!values.containsKey(operandRaw)) {
        throw ArgumentError(
          '接口模板 $template 缺少参数 $operandRaw；'
          '已提供：${values.keys.join(', ')}',
        );
      }
      operand = _asInt(values[operandRaw], operandRaw, template);
    }
    return switch (operator) {
      '+' => base + operand,
      '-' => base - operand,
      _ => base * operand,
    };
  }

  if (!_identifier.hasMatch(key)) {
    throw ArgumentError('占位符 {$key} 不是合法的变量名或算式');
  }
  throw ArgumentError(
    '接口模板 $template 缺少参数 $key；'
    '已提供：${values.keys.join(', ')}',
  );
}

int _asInt(Object? value, String key, String template) {
  final number = switch (value) {
    final int number => number,
    final double number => number.round(),
    final String text => int.tryParse(text.trim()),
    _ => null,
  };
  if (number == null) {
    throw ArgumentError('参数 $key 需要是整数才能参与算式（模板 $template）');
  }
  return number;
}

/// 把 `{name}` 换成实际值。缺值抛错，不留下没填的占位符。
String renderPlatformApiTemplate(String template, Map<String, Object?> values) {
  return template.replaceAllMapped(
    _placeholder,
    (match) => '${_valueOf(match.group(1)!, values, template)}',
  );
}

/// 渲染参数值，支持嵌套 Map / List。
///
/// 单占位符保留原类型：`'{total}'` 配 `true` 得到布尔 `true`，这样 JSON
/// 请求体不会把布尔写成字符串；`'{limit*2}'` 得到整数。多个占位符或带
/// 前后缀时按字符串拼接。
Object? renderPlatformApiValue(Object? spec, Map<String, Object?> values) {
  if (spec is String) {
    final single = RegExp(
      r'^\{([A-Za-z_][A-Za-z0-9_]*(?:\s*[+\-*]\s*(?:[A-Za-z_][A-Za-z0-9_]*|\d+))?'
      r'(?:\s*\|\s*(?:digits|int))?)\}$',
    ).firstMatch(spec);
    if (single != null) {
      return _valueOf(single.group(1)!, values, spec);
    }
    return renderPlatformApiTemplate(spec, values);
  }
  if (spec is Map) {
    return <String, Object?>{
      for (final entry in spec.entries)
        '${entry.key}': renderPlatformApiValue(entry.value, values),
    };
  }
  if (spec is List) {
    return spec
        .map((item) => renderPlatformApiValue(item, values))
        .toList(growable: false);
  }
  return spec;
}

Map<String, Object?> renderPlatformApiMap(
  Map<String, Object?> spec,
  Map<String, Object?> values,
) {
  final rendered = <String, Object?>{};
  for (final entry in spec.entries) {
    final value = renderPlatformApiValue(entry.value, values);
    if (value == null) continue;
    rendered[entry.key] = value;
  }
  return rendered;
}

extension PlatformApiCallResolve on PlatformApiCall {
  /// 渲染这条接口。地址里已有的查询串（例如 `?{signedParams}`）会保留，
  /// 再与 [query] 合并；签名在合并前算好，写进指定位置。
  ///
  /// [baseUrl] 只用于拼接以 `/` 开头的相对地址。
  PlatformApiRequest resolve(
    Map<String, Object?> inputValues, {
    String baseUrl = '',
  }) {
    final values = withPlatformApiRuntimeValues(inputValues);
    final query = renderPlatformApiMap(this.query, values);
    final body = renderPlatformApiMap(this.body, values);
    final headers = <String, String>{
      for (final entry in this.headers.entries)
        entry.key: renderPlatformApiTemplate(entry.value, values),
    };

    final sign = this.sign;
    if (sign != null) {
      final token = sign.compute({
        ...values,
        if (query.isNotEmpty) 'signQuery': _joinPairs(query),
        if (body.isNotEmpty) 'signBody': _encodeBody(body, bodyEncoding),
      });
      switch (sign.target) {
        case PlatformApiSignTarget.query:
          query[sign.field] = token;
        case PlatformApiSignTarget.body:
          body[sign.field] = token;
        case PlatformApiSignTarget.header:
          headers[sign.field] = token;
      }
    }

    final uri = _buildUri(_absoluteUrl(baseUrl), query, values);
    return PlatformApiRequest(
      call: this,
      uri: uri,
      query: query,
      body: body,
      headers: headers,
    );
  }

  String _absoluteUrl(String baseUrl) {
    if (!url.startsWith('/') || baseUrl.isEmpty) return url;
    return '${baseUrl.replaceAll(RegExp(r'/+$'), '')}$url';
  }

  Uri _buildUri(
    String url,
    Map<String, Object?> renderedQuery,
    Map<String, Object?> values,
  ) {
    final renderedUrl = renderPlatformApiTemplate(url, values);
    if (renderedQuery.isEmpty) return Uri.parse(renderedUrl);
    // Uri 只接受 String / Iterable<String>，这里把数字、布尔转成字符串；
    // 请求体仍保留原类型（由 renderPlatformApiMap 负责）。
    final queryValues = <String, dynamic>{};
    for (final entry in renderedQuery.entries) {
      final value = entry.value;
      if (value == null) continue;
      queryValues[entry.key] = value is Iterable
          ? value.map((item) => '$item').toList(growable: false)
          : '$value';
    }
    // 不经过 Uri.replace：地址模板里可能已经带了签名/加密查询串（酷我），
    // 那串 base64 里的 `+` 一旦被 queryParameters 解码就会变成空格。
    final extra = Uri(queryParameters: queryValues).query;
    final joiner = renderedUrl.contains('?') ? '&' : '?';
    return Uri.parse('$renderedUrl$joiner$extra');
  }
}

/// 按 key 升序拼 `k=v&k=v`。签名原文用，不做 URL 编码。
String _joinPairs(Map<String, Object?> values) {
  final keys = values.keys.toList(growable: false)..sort();
  return [
    for (final key in keys)
      if (values[key] != null) '$key=${values[key]}',
  ].join('&');
}

String _encodeBody(
  Map<String, Object?> body,
  PlatformApiBodyEncoding encoding,
) {
  return switch (encoding) {
    PlatformApiBodyEncoding.json => jsonEncode(body),
    PlatformApiBodyEncoding.form => _joinPairs(body),
    _ => '',
  };
}
