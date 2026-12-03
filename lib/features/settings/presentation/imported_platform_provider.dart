import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/music_source/platform/imported_platform_store.dart';
import '../../../core/music_source/platform/platform_api_import_source.dart';

final importedPlatformStoreProvider = Provider<ImportedPlatformStore>(
  (ref) => ImportedPlatformStore(),
);

final platformApiImportSourceProvider = Provider<PlatformApiImportSource>(
  (ref) => PlatformApiImportSource(),
);

final importedPlatformsProvider =
    NotifierProvider<ImportedPlatformsNotifier, List<ImportedPlatform>>(
      ImportedPlatformsNotifier.new,
    );

class ImportedPlatformsNotifier extends Notifier<List<ImportedPlatform>> {
  @override
  List<ImportedPlatform> build() {
    final changes = ImportedPlatformRegistry.changes;
    void publish() => state = changes.value;
    changes.addListener(publish);
    ref.onDispose(() => changes.removeListener(publish));
    return changes.value;
  }

  Future<void> remove(String platformId) =>
      ref.read(importedPlatformStoreProvider).remove(platformId);
}
