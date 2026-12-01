import '../../../features/lyric/domain/lyric.dart';
import '../../../features/player/domain/music_item.dart';
import 'configured_platform.dart';
import 'music_platform.dart';
import 'kg_source.dart';
import 'kw_source.dart';
import 'platform_api_override_store.dart';
import 'tx_source.dart';
import 'wy_source.dart';

class BuiltInSourceManager {
  final Map<String, MusicPlatform> _platforms = {};

  /// 四家内置平台。搜索服务在构造时会在这个列表后面接上导入的平台。
  /// 每家都读「内置值 + 本地补丁 + 导入的整份替换」之后的配置，改名或改
  /// 地址后无需重启即可生效；这个列表由搜索服务在补丁变化时重建。
  static List<MusicPlatform> builtInPlatforms() => [
    KwSource(api: effectiveBuiltInPlatformApi('kw')),
    TxSource(api: effectiveBuiltInPlatformApi('tx')),
    WySource(api: effectiveBuiltInPlatformApi('wy')),
    KgSource(api: effectiveBuiltInPlatformApi('kg')),
  ];

  BuiltInSourceManager({List<MusicPlatform>? platforms}) {
    for (final platform in platforms ?? builtInPlatforms()) {
      _register(platform);
    }
  }

  void _register(MusicPlatform platform) {
    _platforms[platform.id] = platform;
  }

  MusicPlatform? get(String id) => _platforms[id];

  List<MusicPlatform> get all => _platforms.values.toList();

  List<String> get allIds => _platforms.keys.toList();

  Future<List<MusicItem>> search(
    String platformId,
    String keyword, {
    int page = 1,
    int limit = 20,
  }) async {
    final platform = _platforms[platformId];
    if (platform == null) return [];
    return platform.search(keyword, page: page, limit: limit);
  }

  Future<String?> getLyric(String platformId, MusicItem music) async {
    final platform = _platforms[platformId];
    if (platform == null) return null;
    return platform.getLyric(music);
  }

  Future<List<MusicItem>> getAlbumSongs(
    String platformId,
    String albumId, {
    int limit = 300,
  }) async {
    final platform = _platforms[platformId];
    if (platform == null) return const [];
    return platform.getAlbumSongs(albumId, limit: limit);
  }

  /// 带翻译 / 音译的歌词；平台未覆盖时退化成 [getLyric]。
  Future<LyricPayload?> getLyricPayload(
    String platformId,
    MusicItem music,
  ) async {
    final platform = _platforms[platformId];
    if (platform == null) return null;
    return platform.getLyricPayload(music);
  }

  Future<String?> getArtwork(String platformId, MusicItem music) async {
    final platform = _platforms[platformId];
    if (platform == null) return null;
    return platform.getArtwork(music);
  }

  Future<List<LeaderboardCategory>> getLeaderboardCategories(
    String platformId,
  ) async {
    final platform = _platforms[platformId];
    if (platform == null) return [];
    return platform.getLeaderboardCategories();
  }

  Future<List<MusicItem>> getLeaderboardSongs(
    String platformId,
    String leaderboardId, {
    int page = 1,
    int limit = 100,
  }) async {
    final platform = _platforms[platformId];
    if (platform == null) return [];
    return platform.getLeaderboardSongs(
      leaderboardId,
      page: page,
      limit: limit,
    );
  }

  Future<List<LeaderboardCategory>> getAllLeaderboardCategories() async {
    // 并行拉取各平台，避免首屏封面串行过慢
    final results = await Future.wait(
      _platforms.values.map((p) async {
        try {
          return await p.getLeaderboardCategories().timeout(
            const Duration(seconds: 12),
          );
        } catch (_) {
          return <LeaderboardCategory>[];
        }
      }),
    );
    return results.expand((e) => e).toList();
  }

  Future<List<MusicItem>> searchSongLists(
    String platformId,
    String keyword, {
    int page = 1,
    int limit = 20,
  }) async {
    final platform = _platforms[platformId];
    if (platform == null) return [];
    return platform.searchSongLists(keyword, page: page, limit: limit);
  }

  Future<List<MusicItem>> getSongListDetail(
    String platformId,
    String songListId, {
    int page = 1,
    int limit = 50,
  }) async {
    final platform = _platforms[platformId];
    if (platform == null) return [];
    return platform.getSongListDetail(songListId, page: page, limit: limit);
  }

  void dispose() {
    for (final platform in _platforms.values) {
      if (platform is KwSource) platform.dispose();
      if (platform is TxSource) platform.dispose();
      if (platform is WySource) platform.dispose();
      if (platform is KgSource) platform.dispose();
      if (platform is ConfiguredPlatform) platform.dispose();
    }
  }
}
