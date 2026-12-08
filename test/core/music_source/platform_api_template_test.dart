import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';

PlatformApiCall _call({
  String url = 'https://api.example.com/search',
  PlatformApiMethod method = PlatformApiMethod.get,
  Map<String, Object?> query = const {},
  Map<String, String> headers = const {},
  PlatformApiSign? sign,
  PlatformApiBodyEncoding bodyEncoding = PlatformApiBodyEncoding.none,
  Map<String, Object?> body = const {},
}) {
  return PlatformApiCall(
    id: 'search',
    label: '搜索',
    method: method,
    url: url,
    query: query,
    headers: headers,
    body: body,
    bodyEncoding: bodyEncoding,
    sign: sign,
  );
}

PlatformApi _api(PlatformApiCall call) => PlatformApi(
  platformId: 'demo',
  name: '示例',
  shortName: '示例',
  baseUrl: 'https://api.example.com/',
  userAgent: 'KoyzeTest/1.0',
  referer: 'https://example.com/',
  headers: const {'Accept': 'application/json'},
  calls: [call],
);

void main() {
  group('地址与请求头', () {
    test('以斜杠开头的地址按 baseUrl 拼接', () {
      final request = _api(
        _call(url: '/v1/search?shelf=1'),
      ).resolve('search', {'keyword': '晴天'});

      expect(
        request.uri.toString(),
        'https://api.example.com/v1/search?shelf=1',
      );
    });

    test('请求头里的占位符会被渲染', () {
      final request = _api(
        _call(
          headers: {'X-Keyword': 'kw:{keyword}', 'X-Page': '{page+1}'},
          query: {'q': '{keyword}'},
        ),
      ).resolve('search', {'keyword': '晴天', 'page': 1});

      expect(request.headers['X-Keyword'], 'kw:晴天');
      expect(request.headers['X-Page'], '2');
      // 平台公共头仍然在。
      expect(request.headers['Accept'], 'application/json');
      expect(request.headers['User-Agent'], 'KoyzeTest/1.0');
    });
  });

  group('运行时变量与算式', () {
    test('now / nowMs / nonce / uuid 都有值，且同一次请求内一致', () {
      final call = _call(
        query: {
          'a': '{nonce}',
          'b': '{nonce}',
          'c': '{now}',
          'd': '{nowMs}',
          'e': '{uuid}',
        },
      );
      final request = _api(call).resolve('search', {});

      expect(request.query['a'], request.query['b']);
      expect('${request.query['a']}', hasLength(16));
      final now = request.query['c']! as int;
      final nowMs = request.query['d']! as int;
      expect((nowMs / 1000).floor(), now);
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch('${request.query['e']}'),
        isTrue,
      );
    });

    test('算式保留整数类型，混在字符串里按文本拼接', () {
      final request = _api(
        _call(
          query: {
            'rn': '{limit*2}',
            'page': '{page+1}',
            'offset': '{offset+limit}',
            'label': 'p{page+1}',
          },
        ),
      ).resolve('search', {'limit': 20, 'page': 1, 'offset': 0});

      expect(request.query['rn'], 40);
      expect(request.query['page'], 2);
      expect(request.query['offset'], 20);
      expect(request.query['label'], 'p2');
    });

    test('digits 过滤器只取数字部分', () {
      final request = _api(
        _call(
          query: {
            'musicId': '{songmid|digits}',
            'label': 'id-{songmid | digits}',
            'plain': '{songmid}',
          },
        ),
      ).resolve('search', {'songmid': 'MUSIC_118990'});

      expect(request.query['musicId'], '118990');
      expect(request.query['label'], 'id-118990');
      expect(request.query['plain'], 'MUSIC_118990');
    });

    test('int 过滤器把字符串转成 JSON 数字', () {
      final request = _api(
        _call(
          query: {'topid': '{rankId|int}', 'plain': '{rankId}'},
        ),
      ).resolve('search', {'rankId': '26'});

      expect(request.query['topid'], 26);
      expect(request.query['plain'], '26');
    });

    test('int 过滤器保留已经是整数的值', () {
      final request = _api(
        _call(query: {'topid': '{rankId|int}'}),
      ).resolve('search', {'rankId': 62});

      expect(request.query['topid'], 62);
    });

    test('int 过滤器遇到非数字时抛错', () {
      expect(
        () => _api(
          _call(query: {'topid': '{rankId|int}'}),
        ).resolve('search', {'rankId': 'abc'}),
        throwsArgumentError,
      );
    });

    test('digits 过滤器取不到数字时抛错', () {
      expect(
        () => _api(
          _call(query: {'musicId': '{songmid|digits}'}),
        ).resolve('search', {'songmid': 'MUSIC_'}),
        throwsArgumentError,
      );
    });

    test('缺值时抛错，不会把占位符原样发出去', () {
      expect(
        () => _api(_call(query: {'q': '{keyword}'})).resolve('search', {}),
        throwsArgumentError,
      );
    });
  });

  group('签名', () {
    test('md5 十六进制大写，写进查询参数', () {
      final sign = const PlatformApiSign(
        algorithm: PlatformApiSignAlgorithm.md5,
        template: '{keyword}{now}',
        field: 'sign',
        uppercase: true,
      );
      final request = _api(
        _call(query: {'q': '{keyword}'}, sign: sign),
      ).resolve('search', {'keyword': 'abc', 'now': 1700000000});

      final expected = crypto.md5
          .convert(utf8.encode('abc1700000000'))
          .toString()
          .toUpperCase();
      expect(request.query['sign'], expected);
      expect(request.uri.queryParameters['sign'], expected);
    });

    test('hmac-sha1 base64 写进请求头，签名原文来自 {signQuery}', () {
      final sign = const PlatformApiSign(
        algorithm: PlatformApiSignAlgorithm.hmacSha1,
        template: '{signQuery}',
        field: 'X-Sign',
        target: PlatformApiSignTarget.header,
        encoding: PlatformApiSignEncoding.base64,
        key: 'secret',
      );
      final request = _api(
        _call(query: {'b': '2', 'a': '1'}, sign: sign),
      ).resolve('search', {});

      final expected = base64.encode(
        crypto.Hmac(
          crypto.sha1,
          utf8.encode('secret'),
        ).convert(utf8.encode('a=1&b=2')).bytes,
      );
      expect(request.headers['X-Sign'], expected);
      // 签名不混进查询串。
      expect(request.query.containsKey('X-Sign'), isFalse);
    });

    test('签名写进 JSON 请求体时保持字符串', () {
      final sign = const PlatformApiSign(
        algorithm: PlatformApiSignAlgorithm.sha256,
        template: '{signBody}',
        field: 'sign',
        target: PlatformApiSignTarget.body,
      );
      final request = _api(
        _call(
          method: PlatformApiMethod.post,
          bodyEncoding: PlatformApiBodyEncoding.json,
          body: {'q': '晴天'},
          sign: sign,
        ),
      ).resolve('search', {});

      final expected = crypto.sha256
          .convert(utf8.encode('{"q":"晴天"}'))
          .toString();
      expect(request.body['sign'], expected);
    });
  });
}
