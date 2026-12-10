import 'imported_platform_store.dart';
import 'platform_api_config.dart';
import 'platform_api_import.dart';

class PlatformApiInstallResult {
  const PlatformApiInstallResult(this.outcome);

  final ImportedPlatformOutcome outcome;
  ImportedPlatform get imported => outcome.platform;
  String get platformId => imported.id;
  String get name => imported.api.shortName.isEmpty
      ? imported.api.name
      : imported.api.shortName;
  bool get replaced => outcome.replaced;
}

/// 一次导入的结果。单平台配置时 [items] 只有一个元素。
class PlatformApiInstallBundle {
  const PlatformApiInstallBundle(this.items);

  final List<PlatformApiInstallResult> items;

  bool get isSingle => items.length == 1;
  int get count => items.length;
  List<String> get platformIds => [for (final item in items) item.platformId];
  int get updatedCount => items.where((item) => item.replaced).length;
  PlatformApiInstallResult get last => items.last;
}

/// 解析一份配置里带的平台，但不落盘。
///
/// 导入前要先把它们列给用户勾选，所以「读出有哪些平台」必须和「写入」
/// 分开：解析阶段就报格式错误，用户不必先确认一遍再看到失败。
List<PlatformApi> parsePlatformApisForImport(String rawJson) =>
    parsePlatformApisJson(rawJson);

/// 先校验整包，再一次落盘和发布。
///
/// [platformIds] 非空时只导入这些平台——导入确认弹窗里被取消勾选的
/// 平台直接跳过，剩下的照常走批量落盘。**顺序就是用户拖动后的顺序**：
/// 平台列表、搜索来源与榜单胶囊都按它排列，所以这里不能当成 Set 用。
Future<PlatformApiInstallBundle> installPlatformApisJson(
  String rawJson, {
  required ImportedPlatformStore importedStore,
  required String source,
  String origin = '',
  String url = '',
  String? expectedPlatformId,
  Iterable<String>? platformIds,
  DateTime? now,
}) async {
  final apis = parsePlatformApisJson(rawJson);
  _requireMatchingPlatform(apis, expectedPlatformId);
  final selected = platformIds == null
      ? apis
      : [
          for (final id in platformIds)
            for (final api in apis)
              if (api.platformId == id) api,
        ];
  if (selected.isEmpty) {
    throw const PlatformApiImportException('没有勾选任何平台，取消导入。');
  }
  final outcomes = await importedStore.importBatch(
    selected,
    source: source,
    origin: origin,
    url: url,
    now: now,
  );
  return PlatformApiInstallBundle([
    for (final outcome in outcomes) PlatformApiInstallResult(outcome),
  ]);
}

Future<PlatformApiInstallResult> installPlatformApiJson(
  String rawJson, {
  required ImportedPlatformStore importedStore,
  required String source,
  String origin = '',
  String url = '',
  String? expectedPlatformId,
  DateTime? now,
}) async {
  final api = parsePlatformApiJson(rawJson);
  _requireMatchingPlatform([api], expectedPlatformId);
  final outcome = await importedStore.importApi(
    api,
    source: source,
    origin: origin,
    url: url,
    now: now,
  );
  return PlatformApiInstallResult(outcome);
}

void _requireMatchingPlatform(List<PlatformApi> apis, String? expectedId) {
  if (expectedId == null) return;
  if (apis.length == 1 && apis.single.platformId == expectedId) return;
  final target = ImportedPlatformRegistry.displayName(expectedId) ?? expectedId;
  final names = apis.map((api) => api.shortName).join('、');
  throw PlatformApiImportException(
    '「换 API」仅接受「$target」的单平台配置，选中的配置包含「$names」。',
  );
}

/// 供「先确认再落盘」的调用方复用同一套校验。
///
/// 确认弹窗在解析之后、写入之前就要拒绝不匹配的配置——不然用户勾完一圈
/// 平台，点确认才看到「换 API 不接受这份配置」。
void requireMatchingPlatform(
  List<PlatformApi> apis,
  String? expectedPlatformId,
) => _requireMatchingPlatform(apis, expectedPlatformId);
