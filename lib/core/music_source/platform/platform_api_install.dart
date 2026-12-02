/// 把平台配置装进应用：一份配置可以只带一个平台，也可以带一包平台。
///
/// 应用不内置任何平台，所有配置一律按导入平台保存，出现在搜索来源与榜单里；
/// 播放地址始终由用户导入的音源脚本解析。判断放在这里而不是界面里：文件与
/// 链接两个入口、以及以后的其它入口都走同一条规则，不会出现「文件能装、链接
/// 却不能」这种偏差。
library;

import 'imported_platform_store.dart';
import 'platform_api_catalog.dart';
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

  /// 导入平台时对应的记录。
  final ImportedPlatform? imported;

  bool get replacedBuiltIn => kind == PlatformApiInstallKind.replacedBuiltIn;
}

/// 一次导入的结果。单平台配置时 [items] 只有一个元素。
class PlatformApiInstallBundle {
  const PlatformApiInstallBundle(this.items);

  final List<PlatformApiInstallResult> items;

  bool get isSingle => items.length == 1;

  int get count => items.length;

  List<String> get platformIds => [for (final item in items) item.platformId];

  /// 覆盖了多少个同 id 的旧平台，提示里用来区分「新增」与「更新」。
  int get updatedCount => items.where((item) => item.replaced).length;

  /// 单平台时就是那个平台的结果；多平台时给最后一个（界面会停在它上面）。
  PlatformApiInstallResult get last => items.last;
}

/// 解析并安装一份配置，支持一份配置里带多个平台。
///
/// 全部解析通过后才落盘，中途失败会把已经装进去的那几个撤回，不留半份状态。
/// [expectedPlatformId] 用于「换 API」入口：给定了就要求配置里**只有一个**
/// 平台且与它一致，否则在酷狗页选了一份包含 QQ 的包会悄悄多装几个平台。
Future<PlatformApiInstallBundle> installPlatformApisJson(
  String rawJson, {
  required ImportedPlatformStore importedStore,
  required PlatformApiOverrideStore overrideStore,
  required String source,
  String origin = '',
  String? expectedPlatformId,
  DateTime? now,
}) async {
  final apis = parsePlatformApisJson(rawJson);
  final ids = [for (final api in apis) api.platformId];

  if (expectedPlatformId != null) {
    if (ids.length != 1 || ids.single != expectedPlatformId) {
      throw PlatformApiImportException(
        '「换 API」只能换这一个平台，但这份配置是'
        '「${_platformLabelsOf(ids)}」，与「${_platformLabelOf(expectedPlatformId)}」'
        '不一致。要装多个平台请用新增导入。',
      );
    }
  }

  // 容量预检：新增了几个平台，加进去会不会超出总数上限。
  final before = {
    for (final platform in ImportedPlatformRegistry.platforms)
      platform.id: platform,
  };
  final additions = ids.where((id) => !before.containsKey(id)).length;
  if (before.length + additions > importedStore.maxPlatforms) {
    throw PlatformApiImportException(
      '最多只能导入 ${importedStore.maxPlatforms} 个平台，'
      '这次要占用 ${before.length + additions} 个。',
    );
  }

  final items = <PlatformApiInstallResult>[];
  try {
    for (final api in apis) {
      final outcome = await importedStore.importApi(
        api,
        source: source,
        origin: origin,
      );
      items.add(
        PlatformApiInstallResult(
          kind: PlatformApiInstallKind.imported,
          platformId: outcome.platform.id,
          name: api.shortName.isEmpty ? api.name : api.shortName,
          replaced: outcome.replaced,
          imported: outcome.platform,
        ),
      );
    }
  } catch (error) {
    // 一包里有一个写失败，就把整包撤回：否则用户看到「导入失败」，平台列表
    // 里却多了几个，下次导入还会撞 id。
    for (final api in apis) {
      final previous = before[api.platformId];
      try {
        if (previous == null) {
          await importedStore.remove(api.platformId);
        } else {
          await importedStore.importApi(
            previous.api,
            source: previous.source,
            origin: previous.origin,
          );
        }
      } catch (_) {
        // 回滚本身失败就只能保持现状，原始的失败原因更有价值。
      }
    }
    rethrow;
  }
  return PlatformApiInstallBundle(items);
}

/// 安装单平台配置。多平台包请用 [installPlatformApisJson]。
Future<PlatformApiInstallResult> installPlatformApiJson(
  String rawJson, {
  required ImportedPlatformStore importedStore,
  required PlatformApiOverrideStore overrideStore,
  required String source,
  String origin = '',
  String? expectedPlatformId,
  DateTime? now,
}) async {
  final bundle = await installPlatformApisJson(
    rawJson,
    importedStore: importedStore,
    overrideStore: overrideStore,
    source: source,
    origin: origin,
    expectedPlatformId: expectedPlatformId,
    now: now,
  );
  if (!bundle.isSingle) {
    throw PlatformApiImportException('这份配置里有 ${bundle.count} 个平台，请用批量导入一次装完。');
  }
  return bundle.items.single;
}

/// 提示里展示的平台名：已知平台用短名，导入平台与未知 id 用 id 本身。
String _platformLabelOf(String? id) {
  if (id == null || id.isEmpty) return '无法识别的配置';
  return platformApiFor(id)?.shortName ?? id;
}

String _platformLabelsOf(List<String> ids) =>
    ids.map(_platformLabelOf).join('、');
