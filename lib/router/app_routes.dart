import '../features/nas/domain/self_hosted_kind.dart';

/// 应用级路由路径常量与安全 URI 构造器。
///
/// 统一编码所有动态 query / path 参数，避免手工拼接字符串在包含 `&`、`?`、
/// `#`、`%` 或中文字符时破坏路由匹配。
abstract final class AppRoutes {
  static const String home = '/';
  static const String leaderboard = '/leaderboard';
  static const String playlist = '/playlist';
  static const String settings = '/settings';
  static const String search = '/search';
  static const String artist = '/artist';
  static const String album = '/album';
  static const String songList = '/songlist';
  static const String quickLeaderboard = '/quick/leaderboard';
  static const String quickPlaylist = '/quick/playlist';
  static const String quickSettings = '/quick/settings';
  static const String player = '/player';
  static const String localMusic = '/local-music';
  static const String localFileManager = '/local-file-manager';
  static const String download = '/download';
  static const String downloadFolder = '/download-folder';
  static const String customSource = '/custom-source';
  static const String platformApis = '/platform-apis';
  static const String platformApiEdit = '/platform-apis/edit';
  static const String aiAssistant = '/ai-assistant';
  static const String aiSchedules = '/ai-schedules';
  static const String aiSettings = '/ai-settings';
  static const String equalizer = '/equalizer';
  static const String subsonic = '/subsonic';
  static const String subsonicSettings = '/subsonic-settings';
  static const String subsonicCollection = '/subsonic/collection';
  static const String leaderboardSettings = '/leaderboard-settings';
  static const String leaderboardDetail = '/leaderboard/detail';
  static const String sync = '/sync';
  static const String smartPlaylists = '/smart-playlists';
  static const String stats = '/stats';
  static const String terms = '/terms';
  static const String lyricDisplay = '/lyric-display';
  static const String duplicates = '/duplicates';
  static const String recommend = '/recommend';

  static const List<String> rootBranchLocations = <String>[
    home,
    leaderboard,
    playlist,
    settings,
  ];

  static String playerUri({bool openLyrics = false}) =>
      openLyrics ? '$player?lyrics=1' : player;

  static String searchUri({bool fromHome = false}) =>
      fromHome ? '$search?entry=home' : search;

  static String platformApiEditUri(String platformId) => Uri(
    path: platformApiEdit,
    queryParameters: <String, String>{'id': platformId},
  ).toString();

  static String subsonicSettingsUri({SelfHostedKind? kind}) => kind == null
      ? subsonicSettings
      : Uri(
          path: subsonicSettings,
          queryParameters: <String, String>{'kind': kind.name},
        ).toString();

  static String playlistDetailUri(String playlistId, {String? focusSongId}) {
    final encodedId = Uri.encodeComponent(playlistId);
    final path = '$playlist/detail/$encodedId';
    if (focusSongId == null || focusSongId.isEmpty) return path;
    return Uri(
      path: path,
      queryParameters: <String, String>{'focusSongId': focusSongId},
    ).toString();
  }

  static String leaderboardDetailUri({
    required String id,
    required String name,
  }) => Uri(
    path: leaderboardDetail,
    queryParameters: <String, String>{'id': id, 'name': name},
  ).toString();

  static String artistUri({
    required String name,
    String platform = '',
    String source = '',
  }) => Uri(
    path: artist,
    queryParameters: <String, String>{
      'name': name,
      if (platform.isNotEmpty) 'platform': platform,
      if (source.isNotEmpty) 'source': source,
    },
  ).toString();

  static String albumUri({
    required String album,
    String artist = '',
    String albumId = '',
    String platform = '',
    String source = '',
    int? year,
  }) => Uri(
    path: AppRoutes.album,
    queryParameters: <String, String>{
      'album': album,
      if (artist.isNotEmpty) 'artist': artist,
      if (albumId.isNotEmpty) 'albumId': albumId,
      if (platform.isNotEmpty) 'platform': platform,
      if (source.isNotEmpty) 'source': source,
      if (year != null) 'year': '$year',
    },
  ).toString();

  static String songListUri({
    required String id,
    required String name,
    String singer = '',
    String source = '',
    String platform = '',
  }) => Uri(
    path: songList,
    queryParameters: <String, String>{
      'id': id,
      'name': name,
      if (singer.isNotEmpty) 'singer': singer,
      if (source.isNotEmpty) 'source': source,
      if (platform.isNotEmpty) 'platform': platform,
    },
  ).toString();
}
