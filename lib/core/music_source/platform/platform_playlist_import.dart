/// 一次「从分享链接导入歌单」的结果。
///
/// 只带纯数据，不依赖 `features/playlist` 的模型：平台层负责把链接变成歌单，
/// 歌单怎么落库由调用方决定。这样 `core` 不必反向引用歌单页的领域对象。
library;

import '../../../features/player/domain/music_item.dart';

class PlatformPlaylistResult {
  const PlatformPlaylistResult({
    required this.platformId,
    required this.playlistId,
    required this.name,
    required this.songs,
  });

  final String platformId;

  /// 平台侧的歌单 id（从链接里抽出来的那个）。
  final String playlistId;

  final String name;

  final List<MusicItem> songs;

  bool get isEmpty => songs.isEmpty;
}
