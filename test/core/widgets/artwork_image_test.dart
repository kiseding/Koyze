import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/widgets/artwork_image.dart';

void main() {
  const neteaseUrl =
      'https://p1.music.126.net/F0fTkmBTVykCa2o7Vgu1rQ==/109951173569626660.jpg';
  const qqUrl = 'https://y.gtimg.cn/music/photo_new/T002R300x300M000abc.jpg';

  // 请求头与封面尺寸都写在平台配置里：这里先按用户导入的配置注册两家，
  // 断言的是「配置生效」，而不是代码里认识某家 CDN。
  ImportedPlatform platform({
    required String id,
    required String referer,
    required String userAgent,
    required List<String> hosts,
    List<PlatformApiArtworkRule> upgrades = const [],
    List<PlatformApiArtworkRule> fallbacks = const [],
  }) => ImportedPlatform(
    api: PlatformApi(
      platformId: id,
      name: id,
      shortName: id,
      baseUrl: referer,
      userAgent: userAgent,
      referer: referer,
      calls: const [],
      artwork: hosts.isEmpty
          ? null
          : PlatformApiArtwork(
              hosts: hosts,
              upgrades: upgrades,
              fallbacks: fallbacks,
            ),
    ),
    importedAt: DateTime(2026),
  );

  setUp(() {
    ImportedPlatformRegistry.hydrate([
      platform(
        id: 'tx',
        referer: 'https://y.qq.com/',
        userAgent: 'QQMusic/1.0',
        hosts: ['gtimg.cn'],
        upgrades: [
          const PlatformApiArtworkRule(
            pattern: 'R(?:300x300|500x500)',
            replace: 'R1000x1000',
          ),
        ],
        fallbacks: [
          const PlatformApiArtworkRule(
            pattern: 'R(?:1000x1000|800x800)',
            replace: 'R500x500',
          ),
        ],
      ),
      platform(
        id: 'wy',
        referer: 'https://music.163.com/',
        userAgent: 'Mozilla/5.0 (Macintosh) NeteaseMusic',
        hosts: ['126.net'],
        upgrades: [
          const PlatformApiArtworkRule(pattern: r'(\?.*)?$', replace: '?param=1000y1000'),
        ],
        fallbacks: [
          const PlatformApiArtworkRule(pattern: r'(\?.*)?$', replace: '?param=500y500'),
          const PlatformApiArtworkRule(pattern: r'\?.*$', replace: ''),
        ],
      ),
      platform(
        id: 'kw',
        referer: 'https://www.kuwo.cn/',
        userAgent: 'Mozilla/5.0 (Linux) KuwoMusic',
        hosts: ['kuwo.cn'],
        upgrades: [const PlatformApiArtworkRule(pattern: '/120/', replace: '/500/')],
        fallbacks: [
          const PlatformApiArtworkRule(pattern: '/500/', replace: '/300/'),
          const PlatformApiArtworkRule(pattern: '/500/', replace: '/120/'),
        ],
      ),
    ]);
  });

  tearDown(ImportedPlatformRegistry.clearForTesting);

  test('artwork provider normalizes dynamic HTTP URLs', () {
    const image = ArtworkNetworkImage('http://images.example.com/cover.jpg');
    expect(image.resolvedUrl, 'https://images.example.com/cover.jpg');
  });

  test('netease artwork requests use browser headers', () {
    final headers = artworkRequestHeaders(neteaseUrl);
    expect(headers['User-Agent'], contains('Mozilla'));
    expect(headers['Referer'], 'https://music.163.com/');
    expect(artworkNeedsBrowserClient(neteaseUrl), isTrue);
  });

  test('non-netease artwork uses its own referer headers', () {
    final headers = artworkRequestHeaders(qqUrl);
    expect(headers['Referer'], 'https://y.qq.com/');
    expect(artworkNeedsBrowserClient(qqUrl), isTrue);
  });

  test('artwork loader closes client when request fails', () async {
    final client = FakeArtworkClient()..requestError = StateError('offline');
    final loader = ArtworkBytesLoader(createClient: () => client);

    await expectLater(
      loader.load(Uri.parse(qqUrl), const {}, (_, __) {}),
      throwsStateError,
    );
    expect(client.closeCalls, 1);
  });

  test('artwork loader rejects declared content length over limit', () async {
    final client = FakeArtworkClient.response(
      statusCode: 200,
      contentLength: 9,
      chunks: const [
        [1, 2]
      ],
    );
    final loader = ArtworkBytesLoader(
      createClient: () => client,
      maximumBytes: 8,
    );

    await expectLater(
      loader.load(Uri.parse(qqUrl), const {}, (_, __) {}),
      throwsA(isA<ArtworkLimitException>()),
    );
    expect(client.closeCalls, 1);
  });

  test('artwork loader rejects streamed bytes over limit and closes', () async {
    final client = FakeArtworkClient.response(
      statusCode: 200,
      contentLength: -1,
      chunks: const [
        [1, 2, 3],
        [4, 5, 6]
      ],
    );
    final loader = ArtworkBytesLoader(
      createClient: () => client,
      maximumBytes: 5,
    );

    await expectLater(
      loader.load(Uri.parse(qqUrl), const {}, (_, __) {}),
      throwsA(isA<ArtworkLimitException>()),
    );
    expect(client.closeCalls, 1);
  });

  test('artwork total timeout closes a stalled client', () async {
    final client = FakeArtworkClient.stalled();
    final loader = ArtworkBytesLoader(
      createClient: () => client,
      timeout: const Duration(milliseconds: 10),
    );

    await expectLater(
      loader.load(Uri.parse(qqUrl), const {}, (_, __) {}),
      throwsA(isA<TimeoutException>()),
    );
    expect(client.closeCalls, 1);
  });

  test('artwork loader closes client after successful load', () async {
    final client = FakeArtworkClient.response(
      statusCode: 200,
      contentLength: 4,
      chunks: const [
        [1, 2],
        [3, 4]
      ],
    );
    final loader = ArtworkBytesLoader(createClient: () => client);
    final received = <int>[];
    final bytes = await loader.load(
      Uri.parse(qqUrl),
      const {},
      (loaded, total) => received.add(loaded),
    );

    expect(bytes, Uint8List.fromList([1, 2, 3, 4]));
    expect(client.closeCalls, 1);
    expect(received, isNotEmpty);
  });

  test('artwork loader closes client on HTTP error status', () async {
    final client = FakeArtworkClient.response(
      statusCode: 403,
      contentLength: 2,
      chunks: const [
        [0x3C, 0x68]
      ],
    );
    final loader = ArtworkBytesLoader(createClient: () => client);

    await expectLater(
      loader.load(Uri.parse(qqUrl), const {}, (_, __) {}),
      throwsA(isA<NetworkImageLoadException>()),
    );
    expect(client.closeCalls, 1);
  });

  test('artwork fallbacks follow the configured rendition rules', () {
    // 1000 命中降级规则，退到 500。
    expect(
      artworkFallbackUrls(
        'https://y.gtimg.cn/music/photo_new/T002R1000x1000M000000MkMni19ClKG.jpg',
      ),
      [
        'https://y.gtimg.cn/music/photo_new/T002R500x500M000000MkMni19ClKG.jpg',
      ],
    );
    // 500 是升级规则里声明的起点，候选里只会出现更大的那版。
    expect(
      artworkFallbackUrls(
        'https://y.gtimg.cn/music/photo_new/T002R500x500M000000MkMni19ClKG.jpg',
      ),
      [
        'https://y.gtimg.cn/music/photo_new/T002R1000x1000M000000MkMni19ClKG.jpg',
      ],
    );
    expect(
      artworkFallbackUrls(
        'https://nas.example.test/rest/getCoverArt?id=abc&size=300',
      ),
      isEmpty,
    );
  });

  test('NetEase and Kuwo artwork keep lower-resolution fallbacks', () {
    expect(
      artworkFallbackUrls(
        'https://p1.music.126.net/cover.jpg?param=1000y1000',
      ),
      containsAll([
        'https://p1.music.126.net/cover.jpg?param=500y500',
        'https://p1.music.126.net/cover.jpg',
      ]),
    );
    expect(
      artworkFallbackUrls(
        'https://img1.kuwo.cn/star/albumcover/500/cover.jpg',
      ),
      containsAll([
        'https://img1.kuwo.cn/star/albumcover/300/cover.jpg',
        'https://img1.kuwo.cn/star/albumcover/120/cover.jpg',
      ]),
    );
  });

  test('injected loader does not affect ArtworkNetworkImage equality', () {
    final a = ArtworkNetworkImage(
      qqUrl,
      loader: ArtworkBytesLoader(createClient: FakeArtworkClient.new),
    );
    final b = const ArtworkNetworkImage(qqUrl);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('artwork loader strips auth headers on cross-origin redirect', () async {
    final requests = <(Uri url, _FakeHttpClientRequest request)>[];
    final client = FakeArtworkClient(
      onGetUrl: (url) async {
        late final _FakeHttpClientRequest req;
        if (url.host == 'nas.local') {
          req = _FakeHttpClientRequest(
            statusCode: 302,
            contentLength: 0,
            chunks: const [],
            responseHeaders: const {
              HttpHeaders.locationHeader: 'https://cdn.other.example/art.jpg',
            },
          );
        } else {
          req = _FakeHttpClientRequest(
            statusCode: 200,
            contentLength: 4,
            chunks: const [
              [1, 2, 3, 4],
            ],
          );
        }
        requests.add((url, req));
        return req;
      },
    );

    final bytes = await ArtworkBytesLoader(createClient: () => client).load(
      Uri.parse('https://nas.local:8096/Items/1/Images/Primary'),
      const {
        'X-Plex-Token': 'secret-plex',
        'Authorization': 'Bearer secret',
        'Accept': 'image/*',
        'User-Agent': 'KoyzeTest/1.0',
      },
      (_, __) {},
    );

    expect(bytes, [1, 2, 3, 4]);
    expect(requests.length, 2);
    expect(requests[0].$2.headers.value('x-plex-token'), 'secret-plex');
    expect(requests[0].$2.headers.value('authorization'), 'Bearer secret');
    expect(requests[1].$2.headers.value('x-plex-token'), isNull);
    expect(requests[1].$2.headers.value('authorization'), isNull);
    expect(requests[1].$2.headers.value('accept'), 'image/*');
  });

  test('artwork loader blocks https to http redirect downgrade', () async {
    final client = FakeArtworkClient(
      onGetUrl: (url) async => _FakeHttpClientRequest(
        statusCode: 302,
        contentLength: 0,
        chunks: const [],
        responseHeaders: const {
          HttpHeaders.locationHeader: 'http://cdn.other.example/art.jpg',
        },
      ),
    );

    await expectLater(
      ArtworkBytesLoader(createClient: () => client).load(
        Uri.parse('https://music.example/art.jpg'),
        const {'Authorization': 'Bearer secret'},
        (_, __) {},
      ),
      throwsA(isA<NetworkImageLoadException>()),
    );
  });
}

/// Deterministic [ArtworkHttpClient] for loader closure/limit tests.
class FakeArtworkClient implements ArtworkHttpClient {
  FakeArtworkClient({
    this.requestError,
    this.statusCode = 200,
    this.contentLength = -1,
    this.chunks = const [],
    this.stall = false,
    this.onGetUrl,
  });

  factory FakeArtworkClient.response({
    required int statusCode,
    required int contentLength,
    required List<List<int>> chunks,
  }) {
    return FakeArtworkClient(
      statusCode: statusCode,
      contentLength: contentLength,
      chunks: chunks,
    );
  }

  factory FakeArtworkClient.stalled() => FakeArtworkClient(stall: true);

  Object? requestError;
  final int statusCode;
  final int contentLength;
  final List<List<int>> chunks;
  final bool stall;
  final Future<HttpClientRequest> Function(Uri url)? onGetUrl;
  int closeCalls = 0;

  @override
  set userAgent(String? value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    if (requestError != null) {
      throw requestError!;
    }
    if (stall) {
      return Completer<HttpClientRequest>().future;
    }
    if (onGetUrl != null) {
      return onGetUrl!(url);
    }
    return _FakeHttpClientRequest(
      statusCode: statusCode,
      contentLength: contentLength,
      chunks: chunks,
    );
  }

  @override
  void close({bool force = false}) {
    closeCalls++;
  }
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest({
    required this.statusCode,
    required this.contentLength,
    required this.chunks,
    this.responseHeaders = const {},
  });

  final int statusCode;
  @override
  final int contentLength;
  final List<List<int>> chunks;
  final Map<String, String> responseHeaders;
  final _FakeHttpHeaders _headers = _FakeHttpHeaders();

  @override
  HttpHeaders get headers => _headers;

  @override
  Future<HttpClientResponse> close() async {
    return _FakeHttpClientResponse(
      statusCode: statusCode,
      contentLength: contentLength,
      chunks: chunks,
      responseHeaders: responseHeaders,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse({
    required this.statusCode,
    required this.contentLength,
    required List<List<int>> chunks,
    Map<String, String> responseHeaders = const {},
  }) : _chunks = chunks {
    responseHeaders.forEach((key, value) {
      _headers.set(key, value);
    });
  }

  @override
  final int statusCode;

  @override
  final int contentLength;

  final List<List<int>> _chunks;
  final _FakeHttpHeaders _headers = _FakeHttpHeaders();

  @override
  HttpHeaders get headers => _headers;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable(_chunks).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  Future<E> drain<E>([E? futureValue]) async => futureValue as E;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = [value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _values.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  String? value(String name) {
    final list = _values[name.toLowerCase()];
    return (list == null || list.isEmpty) ? null : list.first;
  }

  @override
  List<String>? operator [](String name) => _values[name.toLowerCase()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
