import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:koyze/core/audio/audio_handler.dart';
import 'package:koyze/core/audio/equalizer_bridge.dart';
import 'package:koyze/core/state/buildless_notifier.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/equalizer/domain/autoeq.dart';
import 'package:koyze/features/equalizer/domain/equalizer_preset.dart';
import 'package:koyze/features/equalizer/domain/equalizer_settings.dart';
import '../../../core/logging/app_log.dart';

/// 均衡器设置的持久化键。
const String equalizerSettingsStorageKey = 'equalizer_settings_v1';

/// 均衡器桥。
///
/// iOS / macOS / Windows 上没有任何可用的实现，此时返回不支持的空实现，
/// 界面据此展示说明而不是一堆拖不动的滑块。
final equalizerBridgeProvider = Provider<EqualizerBridge>((ref) {
  final handler = _currentHandler();
  if (handler is LxAudioHandler) return handler.equalizer;
  return const UnsupportedEqualizerBridge();
});

/// 读取全局音频处理器；启动引导尚未完成时 `audioHandler` 还是未初始化的
/// late 变量，读取会抛错，这里按「没有处理器」处理。
AudioHandler? _currentHandler() {
  try {
    return audioHandler;
  } catch (_) {
    return null;
  }
}

@immutable
class EqualizerState {
  const EqualizerState({
    this.settings = const EqualizerSettings(),
    this.supported = false,
    this.unavailable = EqualizerUnavailable.platform,
    this.layout,
    this.loading = true,
  });

  final EqualizerSettings settings;

  /// 当前平台是否有可用的均衡器实现。
  final bool supported;

  /// 不可用的原因。只在 [supported] 为 false 时才有意义。
  ///
  /// 界面必须区分「平台本来就没有」和「平台有但引擎回退了」——后者是可
  /// 诊断的问题（libmpv 没加载起来），说成「当前平台不支持」会把用户
  /// 引向错误的结论。
  final EqualizerUnavailable unavailable;

  /// 设备真实频段布局；播放器还没激活过时为 null。
  final EqualizerBandLayout? layout;

  /// 是否还在读取持久化设置。
  final bool loading;

  /// 界面实际使用的布局：真实布局没拿到时先按兜底布局展示，
  /// 这样用户不必先播放一首歌才能看到均衡器。
  EqualizerBandLayout get effectiveLayout => layout ?? kFallbackEqualizerLayout;

  /// 设备真实布局是否已就绪。
  bool get layoutReady => layout != null;

  /// 滑块是否可拖动。
  bool get interactive => supported && settings.enabled;

  /// 当前要展示 / 施加的频段增益。
  List<double> get gains => settings.gainsFor(effectiveLayout);

  EqualizerState copyWith({
    EqualizerSettings? settings,
    bool? supported,
    EqualizerUnavailable? unavailable,
    EqualizerBandLayout? layout,
    bool? loading,
  }) => EqualizerState(
    settings: settings ?? this.settings,
    supported: supported ?? this.supported,
    unavailable: unavailable ?? this.unavailable,
    layout: layout ?? this.layout,
    loading: loading ?? this.loading,
  );
}

/// 设置页副标题。
String equalizerSubtitle(EqualizerState state, {Locale? locale}) {
  final en = locale?.languageCode == 'en';
  if (!state.supported) {
    return switch (state.unavailable) {
      EqualizerUnavailable.engineFallback =>
        en ? 'Unavailable: audio engine fell back' : '不可用：音频引擎已回退',
      EqualizerUnavailable.platform =>
        en ? 'Not supported on this platform' : '当前平台不支持',
    };
  }
  if (!state.settings.enabled) return en ? 'Off' : '未开启';
  final preset = _presetSubtitle(state.settings.presetId, en: en);
  return en ? 'On · $preset' : '已开启 · $preset';
}

String _presetSubtitle(String id, {required bool en}) {
  if (!en) return equalizerPresetLabel(id);
  return switch (id) {
    'flat' => 'Flat',
    'pop' => 'Pop',
    'rock' => 'Rock',
    'jazz' => 'Jazz',
    'classical' => 'Classical',
    'electronic' => 'Electronic',
    'folk' => 'Folk',
    'vocal' => 'Vocal',
    'bass' => 'Bass boost',
    'treble' => 'Treble boost',
    _ => 'Custom',
  };
}

/// 均衡器设置的读取入口，测试可替换。
final equalizerStorageProvider = Provider<StorageLoader>(
  (ref) =>
      () => StorageService.instance,
);

final equalizerProvider = NotifierProvider<EqualizerNotifier, EqualizerState>(
  EqualizerNotifier.new,
);

/// 从桥推导「不可用原因」。
///
/// 桥自己知道为什么不可用（[UnsupportedEqualizerBridge.reason]），但
/// [EqualizerBridge] 接口不该为此多一个字段——支持均衡器的实现根本没有
/// 「原因」可言。所以在这里按具体类型取，取不到就按平台不支持处理。
EqualizerUnavailable _unavailableOf(EqualizerBridge bridge) =>
    bridge is UnsupportedEqualizerBridge
    ? bridge.reason
    : EqualizerUnavailable.platform;

class EqualizerNotifier extends BuildlessNotifier<EqualizerState> {
  EqualizerNotifier({EqualizerBridge? bridge, StorageLoader? storage})
    : _bridgeOverride = bridge,
      _storageOverride = storage,
      super(
        EqualizerState(
          supported: bridge?.isSupported ?? false,
          unavailable: bridge == null
              ? EqualizerUnavailable.platform
              : _unavailableOf(bridge),
        ),
      ) {
    // Direct instantiation (tests) has no provider to build, so the restore
    // starts here; provider-hosted instances start it from [build].
    if (bridge != null) {
      _bridge = bridge;
      if (storage != null) _storage = storage;
      _restoreStarted = true;
      _restored = _restore();
    }
  }

  final EqualizerBridge? _bridgeOverride;
  final StorageLoader? _storageOverride;
  EqualizerBridge _bridge = const UnsupportedEqualizerBridge();
  StorageLoader _storage = () => StorageService.instance;
  Future<void> _restored = Future<void>.value();
  bool _restoreStarted = false;

  /// 首次读取持久化设置完成的信号（测试用）。
  @visibleForTesting
  Future<void> get restored => _restored;

  @override
  EqualizerState build() {
    _bridge = _bridgeOverride ?? ref.watch(equalizerBridgeProvider);
    _storage = _storageOverride ?? ref.watch(equalizerStorageProvider);
    if (!_restoreStarted) {
      _restoreStarted = true;
      publish(
        EqualizerState(
          supported: _bridge.isSupported,
          unavailable: _unavailableOf(_bridge),
        ),
      );
      _restored = _restore();
    }
    return super.build();
  }

  Future<void> _restore() async {
    var settings = const EqualizerSettings();
    try {
      final raw = (await _storage()).getJson(equalizerSettingsStorageKey);
      if (raw != null) settings = EqualizerSettings.fromJson(raw);
    } catch (error) {
      AppLog.instance.record('equalizer', 'equalizer load failed, using defaults: $error', level: AppLogLevel.warning);
      // 读取失败按默认值处理，不影响进入页面。
    }
    if (!mounted) return;
    publish(value.copyWith(settings: settings, loading: false));
    if (!_bridge.isSupported) return;
    // 先登记并施加期望状态：播放器还没激活时桥会记下来，激活后自己补上，
    // 用户不必重进页面。
    await _bridge.apply(
      enabled: settings.enabled,
      gains: settings.gainsFor(value.effectiveLayout),
      // AutoEQ 走参数均衡：原始滤波器逐个下发，Q 值不丢。其它预设没有
      // 这个概念，传空列表让桥退回固定频段。
      biquads: settings.usesParametricAutoEq
          ? settings.autoEqBiquads
          : const <AutoEqBiquad>[],
      preampDb: settings.usesParametricAutoEq ? settings.preampDb : 0,
    );
    await _refreshLayout();
  }

  Future<void> setEnabled(bool enabled) =>
      _commit(value.settings.copyWith(enabled: enabled));

  /// 选择预设：按当前布局把曲线采样成频段增益。
  Future<void> selectPreset(String presetId) => _commit(
    value.settings.copyWith(
      presetId: presetId,
      gains: gainsForPreset(presetId, value.effectiveLayout.centerFrequencies),
    ),
  );

  /// 拖动单个频段：切到「自定义」。
  Future<void> setBandGain(int index, double gain) async {
    final layout = value.effectiveLayout;
    if (index < 0 || index >= layout.bandCount) return;
    final gains = List<double>.of(value.settings.gainsFor(layout));
    gains[index] = layout.clampGain(gain);
    await _commit(
      value.settings.copyWith(presetId: kCustomPresetId, gains: gains),
    );
  }

  /// 复位成原声（保留总开关）。
  Future<void> resetToFlat() => selectPreset(kDefaultPresetId);

  /// 导入 AutoEQ 文件（ParametricEQ.txt / GraphicEQ.txt）。
  ///
  /// 返回 false 表示文件里没有可识别的滤波器或采样点——这时宁可直接报错，
  /// 也不要悄悄换成一条平直的曲线，让用户以为导入成功了。
  Future<bool> importAutoEq(String content, {required String name}) async {
    final profile = parseAutoEq(content, name: name);
    if (profile == null || profile.curve.length < 2) return false;
    await _commit(
      value.settings.copyWith(
        presetId: kAutoEqPresetId,
        autoEqName: profile.name,
        autoEqCurve: profile.curve,
        // 保留原始滤波器与 Preamp：ParametricEQ 走参数均衡，不再降采样。
        autoEqBiquads: profile.biquads,
        preampDb: profile.preampDb,
      ),
    );
    return true;
  }

  /// 调整 Preamp。只对 AutoEQ 有效。
  ///
  /// 允许用户改是因为耳机阻抗不匹配时，同一个 AutoEQ 方案在不同设备上
  /// 需要的余量不一样；但下限锁在 -24 dB，再低就是「听不见」而不是「不削波」。
  Future<void> setPreamp(double preampDb) {
    if (!preampDb.isFinite) return Future<void>.value();
    return _commit(
      value.settings.copyWith(preampDb: preampDb.clamp(-24.0, 12.0)),
    );
  }

  /// 重新读取设备频段布局。播放器刚激活时用得上。
  Future<void> refreshLayout() => _refreshLayout();

  Future<void> _commit(EqualizerSettings settings) async {
    publish(value.copyWith(settings: settings));
    await _persist(settings);
    if (!_bridge.isSupported) return;
    await _bridge.apply(
      enabled: settings.enabled,
      gains: settings.gainsFor(value.effectiveLayout),
      // AutoEQ 走参数均衡：原始滤波器逐个下发，Q 值不丢。其它预设没有
      // 这个概念，传空列表让桥退回固定频段。
      biquads: settings.usesParametricAutoEq
          ? settings.autoEqBiquads
          : const <AutoEqBiquad>[],
      preampDb: settings.usesParametricAutoEq ? settings.preampDb : 0,
    );
    await _refreshLayout();
  }

  Future<void> _refreshLayout() async {
    final layout = await _bridge.loadLayout();
    if (!mounted || layout == null || layout == value.layout) return;
    publish(value.copyWith(layout: layout));
  }

  Future<void> _persist(EqualizerSettings settings) async {
    try {
      final storage = await _storage();
      await storage.setJson(equalizerSettingsStorageKey, settings.toJson());
    } catch (error) {
      AppLog.instance.record('equalizer', 'equalizer persist failed: $error', level: AppLogLevel.warning);
      // 持久化失败不影响本次生效。
    }
  }
}
