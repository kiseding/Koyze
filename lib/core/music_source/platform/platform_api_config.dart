/// 一个在线平台的全部接口定义。
///
/// 四个内置音源（QQ、酷狗、酷我、网易）原先各自把地址、参数、请求头写在
/// 方法体里，同一个平台换个域名要翻遍整个类，也没法一眼看清"这家到底调了
/// 哪些接口"。这里把它们统一成纯数据：一条请求 = 一个 [PlatformApiCall]，
/// 平台 = 一份 [PlatformApi]。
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
/// * 加密不在这里做。[PlatformApiBodyEncoding.eapi] 这类标记只说明"参数
///   需要先签名再放进 params"，具体密钥和算法仍归平台实现，因为那是各家的
///   私事，不是可复用的形状。
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;

/// 一条调用链最多几步。多一步就要多一次往返，也更容易因为上游改版而失效；
/// 三步足够覆盖"取 id → 取详情 → 取歌词"这种最常见的串行结构。
const int maxPlatformApiChainSteps = 3;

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

  /// 网易 eapi：明文参数经 md5 签名与 AES-128-ECB 后放入 `params`。
  eapi,

  /// 网易 weapi：AES-128-CBC 两层 + RSA，产出 `params` 与 `encSecKey`。
  weapi,

  /// 酷我 wbd：参数加密后拼到查询串（见 `WbdCrypto.buildParam`）。
  wbd,
}

/// 响应以什么形式交给平台自己的解析器。
enum PlatformApiResponseType {
  /// Dio 直接解码成 Map/List。
  json,

  /// 纯文本，例如酷我歌词的字节流由平台自行解码。
  text,

  /// JSONP，需要先剥掉回调函数外壳。
  jsonp,

  /// 原始字节，例如酷我的加密歌词。
  bytes,
}

/// 文本响应在解析前要不要先解码。
///
/// 有些接口把 LRC 放进 Base64 字段里（网易的部分镜像、自建曲库都会这么干）。
/// 只做 Base64 这一种：它没有密钥、没有算法选择，解码结果是确定的；再往上
/// 就该归平台代码了。
enum PlatformApiTextDecode { none, base64 }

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

  /// 解析时必须注意的特殊处理。
  final List<String> notes;

  Map<String, dynamic> toJson() => {
    'listPath': listPath,
    'fields': fields,
    'durationUnit': durationUnit,
    if (artworkTemplate != null) 'artworkTemplate': artworkTemplate,
    if (notes.isNotEmpty) 'notes': notes,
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
    this.signPath,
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

  /// eapi / weapi 的签名路径；其他编码为 null。
  final String? signPath;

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
    if (signPath != null) 'signPath': signPath,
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
/// 有些平台（例如汽水）没有公开的「榜单目录」接口，但每个榜单的地址是公开
/// 且稳定的。让配置自带目录，导入后榜单页就能列出它们，不必再套一层 HTTP
/// 中转。列表歌曲由 `rankSongs` 接口按这里的 id 拉取。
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
    this.headers = const {},
    this.notes = const [],
    this.leaderboards = const [],
  });

  /// 与 `MusicPlatform.id` 一致：`tx` / `kg` / `kw` / `wy`。
  final String platformId;

  final String name;
  final String shortName;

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
      signPath: request.signPath,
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
    'baseUrl': baseUrl,
    'userAgent': userAgent,
    'referer': referer,
    if (headers.isNotEmpty) 'headers': headers,
    if (notes.isNotEmpty) 'notes': notes,
    if (leaderboards.isNotEmpty)
      'leaderboards': leaderboards
          .map((board) => board.toJson())
          .toList(growable: false),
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
    this.signPath,
  });

  final PlatformApiCall call;
  final Uri uri;
  final Map<String, Object?> query;
  final Map<String, Object?> body;
  final Map<String, String> headers;

  /// 已填好占位符的签名路径；只有 eapi / weapi 接口才有。
  final String? signPath;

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
    if (signPath != null) 'signPath': signPath,
    if (query.isNotEmpty) 'query': query,
    if (body.isNotEmpty) 'body': body,
  };
}

/// 占位符：变量名，或「变量 运算符 整数/变量」的简单算式。
final RegExp _placeholder = RegExp(
  r'\{([A-Za-z_][A-Za-z0-9_]*(?:\s*[+\-*]\s*(?:[A-Za-z_][A-Za-z0-9_]*|\d+))?)\}',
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

Object? _valueOf(String raw, Map<String, Object?> values, String template) {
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
      r'^\{([A-Za-z_][A-Za-z0-9_]*(?:\s*[+\-*]\s*(?:[A-Za-z_][A-Za-z0-9_]*|\d+))?)\}$',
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
      signPath: signPath == null
          ? null
          : renderPlatformApiTemplate(signPath!, values),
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
