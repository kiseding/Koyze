import '../../../core/music_source/platform/platform_manager.dart';
import '../../player/domain/music_item.dart';

class ImportedPlaylist {
  final String name;
  final String source;
  final String sourceId;
  final List<MusicItem> songs;

  const ImportedPlaylist({
    required this.name,
    required this.source,
    required this.sourceId,
    required this.songs,
  });
}

/// 把平台配置执行器的结果适配成歌单功能使用的模型。
///
/// 歌单链接、公开接口、分页和字段映射全部由 [PlatformManager] 中导入的
/// 平台 JSON 声明。这里不保留任何平台特判，也不接收 Cookie 或账号凭据，
/// 因此链接导入只能访问平台脚本公开声明的能力。
class PlaylistImportService {
  PlaylistImportService({required PlatformManager platforms})
    : _platforms = platforms;

  final PlatformManager _platforms;

  Future<ImportedPlaylist> import({
    required String input,
    String? platformHint,
    void Function(int loaded, int total)? onProgress,
  }) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('请输入歌单分享链接或数字 ID');
    }
    if (_platforms.playlistImporters.isEmpty) {
      throw const FormatException('还没有导入支持歌单链接的平台注册脚本，请先导入平台 JSON 配置');
    }

    final result = await _platforms.importPlaylist(
      trimmed,
      hint: platformHint,
      onProgress: onProgress,
    );
    if (result == null) {
      throw const FormatException('无法识别这条歌单链接，请选择正确的平台并确认歌单是公开的');
    }

    return ImportedPlaylist(
      name: result.name,
      source: result.platformId,
      sourceId: result.playlistId,
      songs: result.songs,
    );
  }
}
