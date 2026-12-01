/// 把一份平台配置装进应用：内置平台替换，其它平台导入。
///
/// 两条路的区别只在「这份配置属于谁」：`platform` 是四个内置 id 之一时，
/// 配置会写进补丁表作为该平台的请求配置，删掉补丁就回到编译期内置值；
/// 其它 id 则按导入平台保存，出现在搜索来源列表里。
///
/// 判断放在这里而不是界面里：文件与链接两个入口、以及以后的其它入口都走
/// 同一条规则，不会出现「文件导入能替换、链接导入却不能」这种偏差。
library;

import 'imported_platform_store.dart';
import 'platform_api_catalog.dart';
import 'platform_api_edit.dart';
import 'platform_api_import.dart';
import 'platform_api_override_store.dart';

/// 配置装到了哪一类平台。
enum PlatformApiInstallKind { imported, replacedBuiltIn }

class PlatformApiInstallResult {
  const PlatformApiInstallResult({
    required this.kind,
    required this.platformId,
    required this.name,
    this.replaced = false,
    this.imported,
  });

  final PlatformApiInstallKind kind;
  final String platformId;

  /// 展示用的短名，直接放进提示文案。
  final String name;

  /// 导入平台时：覆盖了同 id 的旧版本。
  final bool replaced;

  /// 导入平台时对应的记录；替换内置平台时为 null。
  final ImportedPlatform? imported;

  bool get replacedBuiltIn => kind == PlatformApiInstallKind.replacedBuiltIn;
}

/// 解析并安装一份配置。解析失败抛 [PlatformApiImportException]。
///
/// [expectedPlatformId] 用于「替换这个平台的 API」入口：给定了就要求配置里
/// 的 `platform` 与它一致，否则在酷狗页选了一份 QQ 的文件会悄悄把 QQ 换掉。
Future<PlatformApiInstallResult> installPlatformApiJson(
  String rawJson, {
  required ImportedPlatformStore importedStore,
  required PlatformApiOverrideStore overrideStore,
  required String source,
  String origin = '',
  String? expectedPlatformId,
  DateTime? now,
}) async {
  final id = peekPlatformApiId(rawJson);
  if (expectedPlatformId != null && id != expectedPlatformId) {
    throw PlatformApiImportException(
      '这份配置是「${_platformLabelOf(id)}」，'
      '与「${_platformLabelOf(expectedPlatformId)}」不一致。',
    );
  }
  if (id != null && isEditableBuiltInPlatform(id)) {
    final api = parsePlatformApiJson(
      rawJson,
      mode: PlatformApiParseMode.builtInReplacement,
    );
    await overrideStore.save(
      PlatformApiOverride(
        platformId: api.platformId,
        replacement: api,
        updatedAt: now ?? DateTime.now(),
      ),
    );
    // 同一个 id 早先可能作为导入平台存在（旧版本没有这条分流），
    // 留着会盖住内置平台，这里顺手清掉。
    await importedStore.remove(api.platformId);
    return PlatformApiInstallResult(
      kind: PlatformApiInstallKind.replacedBuiltIn,
      platformId: api.platformId,
      name: api.shortName.isEmpty ? api.name : api.shortName,
    );
  }

  final outcome = await importedStore.importJson(
    rawJson,
    source: source,
    origin: origin,
  );
  final api = outcome.platform.api;
  return PlatformApiInstallResult(
    kind: PlatformApiInstallKind.imported,
    platformId: outcome.platform.id,
    name: api.shortName.isEmpty ? api.name : api.shortName,
    replaced: outcome.replaced,
    imported: outcome.platform,
  );
}

/// 提示里展示的平台名：内置平台用短名，导入平台与未知 id 用 id 本身。
String _platformLabelOf(String? id) {
  if (id == null || id.isEmpty) return '无法识别的配置';
  return platformApiFor(id)?.shortName ?? id;
}
