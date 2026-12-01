import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_catalog.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_edit.dart';

void main() {
  PlatformApiCall editCall(
    PlatformApiCall base, {
    String? label,
    PlatformApiMethod? method,
    String? url,
    Map<String, Object?>? query,
    Map<String, String>? headers,
    int? timeoutSeconds,
  }) {
    return PlatformApiCall(
      id: base.id,
      label: label ?? base.label,
      description: base.description,
      method: method ?? base.method,
      url: url ?? base.url,
      query: query ?? base.query,
      body: base.body,
      headers: headers ?? base.headers,
      bodyEncoding: base.bodyEncoding,
      responseType: base.responseType,
      signPath: base.signPath,
      response: base.response,
      timeoutSeconds: timeoutSeconds ?? base.timeoutSeconds,
      notes: base.notes,
    );
  }

  Map<String, PlatformApiCall> kugouCalls() => {
    for (final call in kugouApi.calls) call.id: call,
  };

  test('改过的字段进补丁，未改的字段不写', () {
    final calls = kugouCalls();
    final search = kugouApi.call('search')!;
    calls['search'] = editCall(
      search,
      label: '歌曲搜索',
      url: 'https://search.example.com/api',
      query: {'keyword': '{keyword}', 'page': '{page}'},
      headers: {'User-Agent': 'custom-agent'},
      timeoutSeconds: 8,
    );

    final override = buildPlatformApiOverride(
      base: kugouApi,
      name: '我的酷狗',
      shortName: '酷狗A',
      calls: calls,
      now: DateTime.utc(2026, 12, 1),
    );

    expect(override.name, '我的酷狗');
    expect(override.shortName, '酷狗A');
    expect(override.calls.keys, ['search']);
    final patch = override.calls['search']!;
    expect(patch.label, '歌曲搜索');
    expect(patch.url, 'https://search.example.com/api');
    expect(patch.query, {'keyword': '{keyword}', 'page': '{page}'});
    expect(patch.timeoutSeconds, 8);
    expect(patch.method, isNull);

    final applied = override.applyTo(kugouApi);
    expect(applied.name, '我的酷狗');
    expect(applied.shortName, '酷狗A');
    expect(applied.call('search')!.url, 'https://search.example.com/api');
    expect(applied.call('search')!.response, same(search.response));
    expect(applied.call('album')!.url, kugouApi.call('album')!.url);
    expect(applied.call('album')!.headers, kugouApi.call('album')!.headers);
  });

  test('没有任何改动时补丁为空', () {
    final override = buildPlatformApiOverride(
      base: kugouApi,
      name: kugouApi.name,
      shortName: kugouApi.shortName,
      calls: kugouCalls(),
    );
    expect(override.isEmpty, isTrue);
    expect(override.applyTo(kugouApi).toJson(), kugouApi.toJson());
  });

  test('非法地址、空名称、超时越界与坏请求头都会被拒绝', () {
    final calls = kugouCalls();
    final search = kugouApi.call('search')!;

    expect(
      () => buildPlatformApiOverride(
        base: kugouApi,
        name: '   ',
        shortName: '',
        calls: calls,
      ),
      throwsA(
        isA<PlatformApiEditException>().having(
          (error) => error.message,
          'message',
          contains('平台名称'),
        ),
      ),
    );

    calls['search'] = editCall(search, url: 'http://search.example.com');
    expect(
      () => buildPlatformApiOverride(
        base: kugouApi,
        name: kugouApi.name,
        shortName: kugouApi.shortName,
        calls: calls,
      ),
      throwsA(
        isA<PlatformApiEditException>().having(
          (error) => error.message,
          'message',
          contains('HTTPS'),
        ),
      ),
    );

    calls['search'] = editCall(search, timeoutSeconds: 0);
    expect(
      () => buildPlatformApiOverride(
        base: kugouApi,
        name: kugouApi.name,
        shortName: kugouApi.shortName,
        calls: calls,
      ),
      throwsA(
        isA<PlatformApiEditException>().having(
          (error) => error.message,
          'message',
          contains('超时'),
        ),
      ),
    );

    calls['search'] = editCall(search, headers: {'Bad Header': 'x'});
    expect(
      () => buildPlatformApiOverride(
        base: kugouApi,
        name: kugouApi.name,
        shortName: kugouApi.shortName,
        calls: calls,
      ),
      throwsA(isA<PlatformApiEditException>()),
    );
  });

  test('补丁可以存成 JSON 再读回来', () {
    final calls = kugouCalls();
    calls['search'] = editCall(
      kugouApi.call('search')!,
      label: '搜索',
      query: {'keyword': '{keyword}'},
    );
    final original = buildPlatformApiOverride(
      base: kugouApi,
      name: '酷狗备用',
      shortName: '备用',
      calls: calls,
      now: DateTime.utc(2026, 12, 1),
    );

    final decoded = PlatformApiOverride.fromJson(original.toJson());
    expect(decoded, isNotNull);
    expect(decoded!.name, '酷狗备用');
    expect(decoded.calls['search']!.query, {'keyword': '{keyword}'});
    expect(decoded.applyTo(kugouApi).call('search')!.query, {
      'keyword': '{keyword}',
    });
  });

  test('存储里的坏记录被丢掉，不会拿坏地址去请求', () {
    expect(
      PlatformApiOverride.fromJson({'platform': 'tx', 'name': '改错了平台'}),
      isNull,
    );

    final onlyBadUrl = PlatformApiOverride.fromJson({
      'platform': 'kg',
      'calls': {
        'search': {'url': 'http://insecure.example.com'},
      },
    });
    expect(onlyBadUrl, isNull);

    final mixed = PlatformApiOverride.fromJson({
      'platform': 'kg',
      'calls': {
        'search': {'url': 'http://insecure.example.com'},
        'album': {'timeoutSeconds': 6},
      },
    });
    expect(mixed, isNotNull);
    expect(mixed!.calls.keys, ['album']);
  });
}
