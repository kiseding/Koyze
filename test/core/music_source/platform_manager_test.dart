import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_manager.dart';
import 'package:koyze/features/player/domain/music_item.dart';

/// 构造一份最小的可导入平台配置：只有一个搜索接口，返回固定歌名。
PlatformApi _api(String id) => parsePlatformApiMap({
  'platform': id,
  'name': '测试平台 $id',
  'shortName': id,
  'baseUrl': 'https://example.com',
  'calls': [
    {
      'id': 'search',
      'label': '搜索',
      'method': 'GET',
      'url': 'https://example.com/search',
      'query': {'q': '{keyword}'},
      'response': {
        'listPath': 'songs',
        'fields': {'id': 'id', 'name': 'name', 'singer': 'singer'},
      },
    },
  ],
});

void main() {
  test('默认不注册任何平台', () {
    final manager = PlatformManager();
    expect(manager.allIds, isEmpty);
    expect(manager.all, isEmpty);
    expect(manager.get('tx'), isNull);
    expect(manager.get('anything'), isNull);
  });

  test('任意 id 的导入配置都能注册，包括曾被视为内置的 id', () {
    // 管理器不认识任何具体平台名：tx 和 demo 都只是普通 id。
    final manager = PlatformManager.fromApis([_api('tx'), _api('demo')]);
    expect(manager.allIds, containsAll(['tx', 'demo']));
    expect(manager.contains('tx'), isTrue);
    expect(manager.contains('demo'), isTrue);
    expect(manager.get('tx')!.name, '测试平台 tx');
    expect(manager.get('demo')!.name, '测试平台 demo');
  });

  test('保留的虚拟来源 id 与平台 id 不冲突', () {
    // all / local / favorites 属于虚拟来源，不是音乐平台，注册表里没有它们。
    final manager = PlatformManager.fromApis([_api('demo')]);
    expect(manager.contains('all'), isFalse);
    expect(manager.contains('local'), isFalse);
    expect(manager.contains('favorites'), isFalse);
    expect(manager.contains('demo'), isTrue);
  });

  test('delivery 只按 id 委托，平台名无论取什么值都一视同仁', () async {
    final manager = PlatformManager.fromApis([_api('custom_name')]);
    // 未注册的平台一律拿不到元数据，不会有按名字放行的特例。
    expect(await manager.search('unknown', 'x'), isEmpty);
    expect(
      await manager.getLyric(
        'unknown',
        MusicItem(id: '1', name: 'x', singer: 's', source: 'unknown'),
      ),
      isNull,
    );
    expect(await manager.getLeaderboardCategories('unknown'), isEmpty);
  });
}
