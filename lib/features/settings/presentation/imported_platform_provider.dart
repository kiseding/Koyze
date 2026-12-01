import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../../core/music_source/platform/platform_api_import_source.dart';
import '../../../core/state/buildless_notifier.dart';

final importedPlatformStoreProvider = Provider<ImportedPlatformStore>(
  (ref) => ImportedPlatformStore(),
);

final platformApiImportSourceProvider = Provider<PlatformApiImportSource>(
  (ref) => PlatformApiImportSource(),
);

/// 已导入的平台。启动阶段由 `main.dart` 预载进
/// [ImportedPlatformRegistry]，所以这里首次读取就能拿到值，不会先空一帧。
final importedPlatformsProvider =
    NotifierProvider<ImportedPlatformsNotifier, List<ImportedPlatform>>(
      ImportedPlatformsNotifier.new,
    );

class ImportedPlatformsNotifier
    extends BuildlessNotifier<List<ImportedPlatform>> {
  ImportedPlatformsNotifier({ImportedPlatformStore? store})
    : _storeOverride = store,
      super(ImportedPlatformRegistry.platforms);

  final ImportedPlatformStore? _storeOverride;

  ImportedPlatformStore get _store =>
      _storeOverride ?? ref.read(importedPlatformStoreProvider);

  Future<ImportedPlatformOutcome> importJson(
    String json, {
    required String source,
    String origin = '',
  }) async {
    final outcome = await _store.importJson(
      json,
      source: source,
      origin: origin,
    );
    publish(ImportedPlatformRegistry.platforms);
    return outcome;
  }

  Future<ImportedPlatformOutcome> importFromLink(String url) async {
    final text = await ref.read(platformApiImportSourceProvider).fetch(url);
    final host = Uri.tryParse(url)?.host ?? url;
    return importJson(text, source: 'link', origin: host);
  }

  Future<void> remove(String platformId) async {
    await _store.remove(platformId);
    publish(ImportedPlatformRegistry.platforms);
  }
}
