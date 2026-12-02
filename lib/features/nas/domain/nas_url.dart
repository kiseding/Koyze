import '../../subsonic/domain/subsonic_url.dart';
import '../../../core/music_source/platform/imported_platform_store.dart';
import 'nas_kind.dart';

const nasKindIds = {'emby', 'jellyfin', 'plex', 'audiostation', 'webdav'};

const nasSourceIds = {'subsonic', ...nasKindIds};

/// 虚拟搜索来源。音乐平台不在这里——它们完全来自用户导入的配置，
/// 在 [ImportedPlatformRegistry] 里按运行期 id 查。
const allowedSearchPlatforms = {
  'all',
  'local',
  'favorites',
  ...nasSourceIds,
};

/// 默认搜索来源：全网。应用不内置任何音乐平台，所以不再默认指向某一家。
const defaultSearchPlatform = 'all';

bool isAllowedSearchPlatform(String id) =>
    allowedSearchPlatforms.contains(id) ||
    ImportedPlatformRegistry.contains(id);

/// 对外搜索入口只有一条 NAS。旧备份 / 设置里的 emby 等 id 都归一到 `subsonic`。
/// 不认识的平台 id 一律回落到全网，不再偷偷换成某个内置平台。
String canonicalSearchPlatform(String? value) {
  final id = value?.trim() ?? '';
  if (id.isEmpty) return defaultSearchPlatform;
  if (nasSourceIds.contains(id)) return 'subsonic';
  return isAllowedSearchPlatform(id) ? id : defaultSearchPlatform;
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
