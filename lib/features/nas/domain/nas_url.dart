import '../../subsonic/domain/subsonic_url.dart';
import '../../../core/music_source/platform/imported_platform_store.dart';
import 'nas_kind.dart';

const nasKindIds = {'emby', 'jellyfin', 'plex', 'audiostation', 'webdav'};

const nasSourceIds = {'subsonic', ...nasKindIds};

const allowedSearchPlatforms = {
  'tx',
  'kw',
  'wy',
  'kg',
  'local',
  'favorites',
  ...nasSourceIds,
};

/// 搜索里可选的来源。内置平台与 NAS 之外，用户在「平台接口」里导入的平台
/// 也算——它们只在运行期存在，所以单独查一次注册表。
bool isAllowedSearchPlatform(String id) =>
    allowedSearchPlatforms.contains(id) ||
    ImportedPlatformRegistry.contains(id);

/// 对外搜索入口只有一条 NAS。旧备份 / 设置里的 emby 等 id 都归一到 `subsonic`。
String canonicalSearchPlatform(String? value) {
  final id = value?.trim() ?? '';
  if (id.isEmpty) return 'tx';
  if (nasSourceIds.contains(id)) return 'subsonic';
  return isAllowedSearchPlatform(id) ? id : 'tx';
}

String validateNasServiceUrl(String value) => validateSubsonicServiceUrl(value);

/// Normalizes a WebDAV root path so it can be stored in [NasConfig].
///
/// The value is non-sensitive configuration; credentials never belong here.
/// Empty input means the WebDAV server root.
String normalizeNasRootPath(String? value) {
  final raw = value?.trim() ?? '';
  if (raw.isEmpty) return '/';
  if (raw.contains('://')) {
    throw ArgumentError.value(value, 'rootPath', '根目录只需填写路径，例如 /music');
  }
  final stripped = raw.replaceFirst(RegExp(r'^/+'), '');
  if (stripped.isEmpty) return '/';
  return '/${stripped.replaceAll(RegExp(r'/+$'), '')}';
}

String nasHostLabel(String url) => subsonicHostLabel(url);

bool isNasMusic(String? source, String? platform) {
  return nasKindIds.contains(source) || nasKindIds.contains(platform);
}

NasKind? nasKindOf(String? source, String? platform) {
  return NasKind.tryParse(source) ?? NasKind.tryParse(platform);
}
