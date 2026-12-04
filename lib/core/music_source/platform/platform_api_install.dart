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

/// 先校验整包，再一次落盘和发布。
Future<PlatformApiInstallBundle> installPlatformApisJson(
  String rawJson, {
  required ImportedPlatformStore importedStore,
  required String source,
  String origin = '',
  String? expectedPlatformId,
  DateTime? now,
}) async {
  final apis = parsePlatformApisJson(rawJson);
  _requireMatchingPlatform(apis, expectedPlatformId);
  final outcomes = await importedStore.importBatch(
    apis,
    source: source,
    origin: origin,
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
  String? expectedPlatformId,
  DateTime? now,
}) async {
  final api = parsePlatformApiJson(rawJson);
  _requireMatchingPlatform([api], expectedPlatformId);
  final outcome = await importedStore.importApi(
    api,
    source: source,
    origin: origin,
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
