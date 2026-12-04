import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_manager.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';

PlatformApi _api(String id) => parsePlatformApiMap({
  'platform': id,
  'name': '$id 平台',
  'baseUrl': 'https://$id.example.com',
  'calls': [
    {
      'id': 'search',
      'label': '搜索',
      'method': 'GET',
      'url': 'https://$id.example.com/search',
      'query': {'kw': '{keyword}'},
      'response': {
        'listPath': 'songs',
        'fields': {'id': 'id', 'name': 'name'},
      },
    },
  ],
});

void main() {
  test('默认管理器不内置任何平台', () {
    final manager = PlatformManager();
    addTearDown(manager.dispose);

    // 平台集合完全来自导入配置，编译期不注册任何具体平台。
    expect(manager.allIds, isEmpty);
    expect(manager.get('tx'), isNull);
    expect(manager.get('kg'), isNull);
  });

  test('导入任意 id 的配置都会注册，且按配置执行', () {
    final manager = PlatformManager.fromApis([_api('demo'), _api('migu')]);
    addTearDown(manager.dispose);

    expect(manager.allIds, ['demo', 'migu']);
    expect(manager.get('demo'), isNotNull);
    expect(manager.get('migu')!.name, 'migu 平台');
    expect(manager.get('unknown'), isNull);
  });
}
