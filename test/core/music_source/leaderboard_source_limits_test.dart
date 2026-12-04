import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/configured_platform.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';

void main() {
  late Dio dio;
  late ConfiguredPlatform platform;
  late List<RequestOptions> requests;

  setUp(() {
    requests = [];
    dio = Dio();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests.add(options);
      handler.resolve(Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: {
          'tracks': [
            {'id': '101', 'title': 'Song'},
          ],
        },
      ));
    }));
    final api = parsePlatformApiMap({
      'platform': 'demo',
      'name': 'Demo',
      'baseUrl': 'https://example.com',
      'calls': [
        for (final id in ['search', 'rankSongs'])
          {
            'id': id,
            'url': '/$id',
            if (id == 'rankSongs')
              'query': {'id': '{rankId}', 'page': '{page}', 'limit': '{limit}'},
            'response': {
              'listPath': 'tracks',
              'fields': {'id': 'id', 'name': 'title'},
            },
          },
      ],
      'leaderboards': [
        {'id': 'daily', 'name': 'Daily'},
        {'id': 'weekly', 'name': 'Weekly'},
      ],
    });
    platform = ConfiguredPlatform(api: api, dio: dio);
    addTearDown(platform.dispose);
    addTearDown(dio.close);
  });

  test('static chart categories do not prefetch songs', () async {
    final categories = await platform.getLeaderboardCategories();

    expect(categories.map((category) => category.id), ['demo:daily', 'demo:weekly']);
    expect(requests, isEmpty);
  });

  test('rank songs honor page and limit from the caller', () async {
    final songs = await platform.getLeaderboardSongs('demo:daily', page: 3, limit: 1);

    expect(songs.single.id, '101');
    expect(requests.single.uri.queryParameters, {
      'id': 'daily',
      'page': '3',
      'limit': '1',
    });
  });
}
