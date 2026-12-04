import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/features/source_check/presentation/source_check_provider.dart';

PlatformApi _api({String checkQuery = ''}) => PlatformApi(
  platformId: 'demo',
  name: 'Demo',
  shortName: 'D',
  baseUrl: 'https://example.com',
  userAgent: 'UA',
  referer: '',
  calls: const [],
  checkQuery: checkQuery,
);

void main() {
  // 曾经的实现要求平台配置里手写 `checkQuery`，没写就直接放弃取样。五个内置
  // 平台都没写，于是检测跑完一个平台也没测，界面回到「未检测」——看起来像
  // 这个功能根本没生效。
  test('平台没写取样关键词时用兜底关键词', () {
    final queries = sourceCheckQueriesFor(_api());
    expect(queries, sourceCheckFallbackQueries);
    expect(queries, isNotEmpty);
  });

  test('平台写明的关键词排在最前，兜底仍作为后备', () {
    final queries = sourceCheckQueriesFor(_api(checkQuery: '自定义关键词'));
    expect(queries.first, '自定义关键词');
    expect(queries.length, sourceCheckFallbackQueries.length + 1);
    expect(queries.toSet().length, queries.length, reason: '不应有重复关键词');
  });
}
