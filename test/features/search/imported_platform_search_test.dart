import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_edit.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/platform_api_override_store.dart';
import 'package:koyze/features/nas/domain/nas_url.dart';
import 'package:koyze/features/search/presentation/search_provider.dart';

ImportedPlatform _imported() => ImportedPlatform(
  api: parsePlatformApiMap({
    'platform': 'migu',
    'name': '咪咕音乐',
    'shortName': '咪咕',
    'baseUrl': 'https://api.example.com',
    'calls': [
      {
        'id': 'search',
        'label': '搜索',
        'method': 'GET',
        'url': 'https://api.example.com/search',
        'query': {'q': '{keyword}'},
        'response': {
          'listPath': 'data.songs',
          'fields': {'id': 'id', 'name': 'name'},
        },
      },
    ],
  }),
  importedAt: DateTime(2026, 1, 1),
);

void main() {
  setUp(() {
    ImportedPlatformRegistry.clearForTesting();
    PlatformApiOverrideRegistry.clearForTesting();
  });
  tearDown(() {
    ImportedPlatformRegistry.clearForTesting();
    PlatformApiOverrideRegistry.clearForTesting();
  });

  test('未导入时导入平台的 id 不被接受', () {
    expect(canonicalSearchPlatform('migu'), 'tx');
    expect(isAllowedSearchPlatform('migu'), isFalse);
  });

  test('导入后出现在搜索来源列表里', () {
    ImportedPlatformRegistry.upsert(_imported());
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final sources = container.read(allSearchSourcesProvider);
    final migu = sources.where((source) => source.id == 'migu');
    expect(migu, hasLength(1));
    expect(migu.single.name, '咪咕');

    // 位置在四家内置平台之后、本地来源之前。
    final ids = sources.map((source) => source.id).toList();
    expect(ids.indexOf('migu'), greaterThan(ids.indexOf('kg')));
    expect(ids.indexOf('migu'), lessThan(ids.indexOf('local')));
  });

  test('酷狗改名后，搜索来源胶囊跟着换', () {
    PlatformApiOverrideRegistry.hydrate([
      PlatformApiOverride(
        platformId: 'kg',
        shortName: '酷狗A',
        updatedAt: DateTime(2026, 12, 1),
      ),
    ]);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final sources = container.read(allSearchSourcesProvider);
    final kg = sources.firstWhere((source) => source.id == 'kg');
    expect(kg.name, '酷狗A');
  });

  test('导入后默认搜索平台与上次选择都能保留该 id', () {
    ImportedPlatformRegistry.upsert(_imported());

    expect(isAllowedSearchPlatform('migu'), isTrue);
    expect(canonicalSearchPlatform('migu'), 'migu');
  });
}
