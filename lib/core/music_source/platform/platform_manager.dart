import '../../../features/lyric/domain/lyric.dart';
import '../../../features/player/domain/music_item.dart';
import 'configured_platform.dart';
import 'music_platform.dart';
import 'platform_api_config.dart';
import 'platform_playlist_import.dart';

/// 元数据源管理器。
///
/// 应用不内置任何音乐平台：平台集合完全来自用户导入的 [PlatformApi] 配置，
/// 统一由 [ConfiguredPlatform] 执行。这里不生产播放地址，音频地址始终交给
/// 用户导入的音源脚本解析。管理器按 id 索引，不认识任何具体平台。
class PlatformManager {
  final Map<String, MusicPlatform> _platforms = {};

  PlatformManager({List<MusicPlatform>? platforms}) {
    for (final platform in platforms ?? const <MusicPlatform>[]) {
      _register(platform);
    }
  }

  /// 从一组导入配置构造平台集合。
  factory PlatformManager.fromApis(Iterable<PlatformApi> apis) =>
      PlatformManager(
        platforms: [for (final api in apis) ConfiguredPlatform(api: api)],
      );

  void _register(MusicPlatform platform) {
    _platforms[platform.id] = platform;
  }

  MusicPlatform? get(String id) => _platforms[id];

  bool contains(String id) => _platforms.containsKey(id);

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

  /// 平台能否单独补一次高清封面请求（声明了 `artwork` 接口）。
  bool supportsArtwork(String platformId) =>
      _platforms[platformId]?.supportsArtwork ?? false;

  /// 按平台配置把封面地址升到更大尺寸；没有规则或没有命中时返回 null。
  String? upgradedArtwork(String platformId, String? artwork) =>
      _platforms[platformId]?.upgradedArtwork(artwork);

  /// 封面备用候选。
  List<String> artworkVariants(String platformId, String? artwork) {
    final platform = _platforms[platformId];
    if (platform == null) {
      return artwork == null || artwork.isEmpty ? const [] : [artwork];
    }
    return platform.artworkVariants(artwork);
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

  // ---------------------------------------------------------------------------
  // 从分享链接导入歌单
  // ---------------------------------------------------------------------------

  /// 声明了「链接导入歌单」规则的平台。
  ///
  /// 歌单页用它决定下拉里列哪些平台——没写 `playlist` 的平台不该出现在
  /// 「粘贴链接」的入口里。
  List<MusicPlatform> get playlistImporters => [
    for (final platform in _platforms.values)
      if (platform is ConfiguredPlatform && platform.supportsPlaylistImport)
        platform,
  ];

  /// 拿一条分享链接去导入歌单。
  ///
  /// 顺序是「用户选的平台 → 域名对得上的平台 → 其余平台」：多个平台都能
  /// 把同一串数字当成歌单 id 时，域名是最可靠的线索。返回 null 表示没有
  /// 任何平台认领这条链接（不是失败）；某个平台认领后又取数失败会直接抛，
  /// 不再拿别的平台重试——换平台只会拿回一份不相干的歌单。
  Future<PlatformPlaylistResult?> importPlaylist(
    String input, {
    String? hint,
    void Function(int loaded, int total)? onProgress,
  }) async {
    final text = input.trim();
    if (text.isEmpty) return null;
    final candidates = <ConfiguredPlatform>[];
    final seen = <String>{};
    void add(MusicPlatform? platform) {
      if (platform is! ConfiguredPlatform) return;
      if (!platform.supportsPlaylistImport) return;
      if (seen.add(platform.id)) candidates.add(platform);
    }

    final preferred = hint == null ? null : _platforms[hint];
    add(preferred);
    for (final platform in _platforms.values) {
      if (platform is ConfiguredPlatform && platform.matchesPlaylistHost(text)) {
        add(platform);
      }
    }
    for (final platform in _platforms.values) {
      add(platform);
    }

    onProgress?.call(0, 0);
    for (final platform in candidates) {
      final result = await platform.importPlaylistFromLink(
        text,
        onProgress: onProgress,
      );
      if (result != null) return result;
    }
    return null;
  }

  void dispose() {
    for (final platform in _platforms.values) {
      if (platform is ConfiguredPlatform) platform.dispose();
    }
  }
}
