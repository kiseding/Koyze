import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/music_source/platform/platform_api_edit.dart';
import '../../../core/music_source/platform/platform_api_override_store.dart';
import '../../../core/state/buildless_notifier.dart';

final platformApiOverrideStoreProvider = Provider<PlatformApiOverrideStore>(
  (ref) => PlatformApiOverrideStore(),
);

/// 内置平台的本地补丁。启动阶段由 `main.dart` 预载进
/// [PlatformApiOverrideRegistry]，所以首次读取就能拿到值。
final platformApiOverridesProvider =
    NotifierProvider<PlatformApiOverridesNotifier, List<PlatformApiOverride>>(
      PlatformApiOverridesNotifier.new,
    );

class PlatformApiOverridesNotifier
    extends BuildlessNotifier<List<PlatformApiOverride>> {
  PlatformApiOverridesNotifier({PlatformApiOverrideStore? store})
    : _storeOverride = store,
      super(PlatformApiOverrideRegistry.overrides);

  final PlatformApiOverrideStore? _storeOverride;

  PlatformApiOverrideStore get _store =>
      _storeOverride ?? ref.read(platformApiOverrideStoreProvider);

  Future<void> save(PlatformApiOverride override) async {
    await _store.save(override);
    publish(PlatformApiOverrideRegistry.overrides);
  }

  Future<void> reset(String platformId) async {
    await _store.reset(platformId);
    publish(PlatformApiOverrideRegistry.overrides);
  }

  /// 导入文件整份替换内置平台后，由界面调这里把新状态发出去。
  void reload() => publish(PlatformApiOverrideRegistry.overrides);
}
