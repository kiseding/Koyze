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
/// * 占位符缺值直接抛 [ArgumentError]，不静默留下 `{keyword}` 去请求——
///   那种错误只会表现为"接口莫名返回空"，非常难查；
/// * 加密不在这里做。[PlatformApiBodyEncoding.eapi] 这类标记只说明"参数
///   需要先签名再放进 params"，具体密钥和算法仍归平台实现，因为那是各家的
///   私事，不是可复用的形状。
library;

import 'dart:convert';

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

/// 一条接口：地址、参数、请求头、响应形态。
class PlatformApiCall {
  const PlatformApiCall({
    required this.id,
    required this.label,
    required this.method,
    required this.url,
    this.description = '',
    this.query = const {},
    this.body = const {},
    this.headers = const {},
    this.bodyEncoding = PlatformApiBodyEncoding.none,
    this.responseType = PlatformApiResponseType.json,
    this.signPath,
    this.response,
    this.timeoutSeconds = 10,
    this.notes = const [],
  });

  /// 稳定标识，例如 `search`、`lyricDownload`。同一平台内唯一。
  final String id;

  /// 展示名，例如「搜索」「歌词下载」。
  final String label;

  /// 这条接口在做什么、为什么这么调。
  final String description;

  final PlatformApiMethod method;

  /// 地址模板；可含 `{albumId}` 这类占位符。
  final String url;

  /// 查询参数模板。值可以是字符串模板、数字、布尔或嵌套结构。
  final Map<String, Object?> query;

  /// 请求体模板，含义由 [bodyEncoding] 决定。
  final Map<String, Object?> body;

  /// 这条接口额外的请求头；平台公共头由 [PlatformApi.defaultHeaders] 提供。
  final Map<String, String> headers;

  final PlatformApiBodyEncoding bodyEncoding;
  final PlatformApiResponseType responseType;

  /// eapi / weapi 的签名路径；其他编码为 null。
  final String? signPath;

  final PlatformApiResponseMap? response;

  final int timeoutSeconds;

  /// 与 [description] 不同，这里放实现层面的坑，例如"专辑接口不返回歌手名"。
  final List<String> notes;

  bool get hasBody =>
      body.isNotEmpty || bodyEncoding != PlatformApiBodyEncoding.none;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    if (description.isNotEmpty) 'description': description,
    'method': method.name.toUpperCase(),
    'url': url,
    if (query.isNotEmpty) 'query': query,
    if (body.isNotEmpty) 'body': body,
    if (headers.isNotEmpty) 'headers': headers,
    if (bodyEncoding != PlatformApiBodyEncoding.none)
      'bodyEncoding': bodyEncoding.name,
    'responseType': responseType.name,
    if (signPath != null) 'signPath': signPath,
    if (response != null) 'response': response!.toJson(),
    'timeoutSeconds': timeoutSeconds,
    if (notes.isNotEmpty) 'notes': notes,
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
  });

  /// 与 `MusicPlatform.id` 一致：`tx` / `kg` / `kw` / `wy`。
  final String platformId;

  final String name;
  final String shortName;

  /// 主要服务地址，仅用于展示与拼接说明；每条 [PlatformApiCall.url] 都是
  /// 完整地址，避免换域名时要在两处改。
  final String baseUrl;

  final String userAgent;
  final String referer;

  /// 平台级附加请求头，例如酷我的 `Cookie: kw_token=`。
  final Map<String, String> headers;

  final List<PlatformApiCall> calls;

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
    final request = apiCall.resolve(values);
    return PlatformApiRequest(
      call: request.call,
      uri: request.uri,
      query: request.query,
      body: request.body,
      headers: {...defaultHeaders, ...request.headers},
      signPath: request.signPath,
    );
  }

  Map<String, dynamic> toJson() => {
    'platform': platformId,
    'name': name,
    'shortName': shortName,
    'baseUrl': baseUrl,
    'userAgent': userAgent,
    'referer': referer,
    if (headers.isNotEmpty) 'headers': headers,
    if (notes.isNotEmpty) 'notes': notes,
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

final RegExp _placeholder = RegExp(r'\{([A-Za-z_][A-Za-z0-9_]*)\}');

String _readValue(String key, Map<String, Object?> values, String template) {
  if (!values.containsKey(key)) {
    throw ArgumentError(
      '接口模板 $template 缺少参数 $key；'
      '已提供：${values.keys.join(', ')}',
    );
  }
  return '${values[key]}';
}

/// 把 `{name}` 换成实际值。缺值抛错，不留下没填的占位符。
String renderPlatformApiTemplate(String template, Map<String, Object?> values) {
  return template.replaceAllMapped(
    _placeholder,
    (match) => _readValue(match.group(1)!, values, template),
  );
}

/// 渲染参数值，支持嵌套 Map / List。
///
/// 单占位符保留原类型：`'{total}'` 配 `true` 得到布尔 `true`，这样 JSON
/// 请求体不会把布尔写成字符串。多个占位符或带前后缀时按字符串拼接。
Object? renderPlatformApiValue(Object? spec, Map<String, Object?> values) {
  if (spec is String) {
    final single = RegExp(r'^\{([A-Za-z_][A-Za-z0-9_]*)\}$').firstMatch(spec);
    if (single != null) {
      final key = single.group(1)!;
      if (!values.containsKey(key)) {
        throw ArgumentError('参数模板 $spec 缺少值 $key');
      }
      return values[key];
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
  /// 再与 [query] 合并。
  PlatformApiRequest resolve(Map<String, Object?> values) {
    final renderedQuery = renderPlatformApiMap(query, values);
    final uri = _buildUri(url, renderedQuery, values);
    return PlatformApiRequest(
      call: this,
      uri: uri,
      query: renderedQuery,
      body: renderPlatformApiMap(body, values),
      headers: {...headers},
      signPath: signPath == null
          ? null
          : renderPlatformApiTemplate(signPath!, values),
    );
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
