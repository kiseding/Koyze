import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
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

  test('未导入时导入平台的 id 不被接受，回落到全网', () {
    expect(canonicalSearchPlatform('migu'), 'all');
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

    // 导入平台排在全网之后、本地来源之前。
    final ids = sources.map((source) => source.id).toList();
    expect(ids.indexOf('migu'), greaterThan(ids.indexOf('all')));
    expect(ids.indexOf('migu'), lessThan(ids.indexOf('local')));
  });

  test('导入配置的短名决定搜索来源胶囊文案', () {
    // 不再有内置平台补丁：名字完全来自用户导入的配置。
    final renamed = ImportedPlatform(
      api: parsePlatformApiMap({
        'platform': 'demo',
        'name': '演示平台',
        'shortName': '演示A',
        'baseUrl': 'https://api.example.com',
        'calls': [
          {
            'id': 'search',
            'label': '搜索',
            'method': 'GET',
            'url': 'https://api.example.com/search',
            'response': {
              'listPath': 'songs',
              'fields': {'id': 'id', 'name': 'name'},
            },
          },
        ],
      }),
      importedAt: DateTime(2026, 12, 1),
    );
    ImportedPlatformRegistry.upsert(renamed);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final sources = container.read(allSearchSourcesProvider);
    final demo = sources.firstWhere((source) => source.id == 'demo');
    expect(demo.name, '演示A');
  });

  test('导入后默认搜索平台与上次选择都能保留该 id', () {
    ImportedPlatformRegistry.upsert(_imported());

    expect(isAllowedSearchPlatform('migu'), isTrue);
    expect(canonicalSearchPlatform('migu'), 'migu');
  });
}
