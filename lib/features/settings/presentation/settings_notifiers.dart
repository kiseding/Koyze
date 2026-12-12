import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_enhancement.dart';
import '../../../core/audio/audio_handler.dart';
import '../../../core/performance/low_memory.dart';
import '../../../core/storage/persisted_setting.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/theme/app_themes.dart';
import '../../../core/theme/glass_config.dart';
import '../../nas/domain/nas_url.dart';
import '../../player/domain/player_backdrop.dart';
import '../../player/domain/player_spectrum_settings.dart';
import 'settings_provider.dart' show AudioQualityOption, audioQualityToken;
import '../../../core/logging/app_log.dart';

// ---- Notifiers ----
//
// Migrated from `StateNotifier` to `Notifier` (review item #11).
//
// The migration is not a rename: `Notifier.state` only exists after `build()`
// has run inside a provider container, while twelve test files construct these
// notifiers directly and read `state` synchronously to exercise load/mutation
// races. Deleting that ability would have meant rewriting those tests against a
// `ProviderContainer`, which couples them to Riverpod instead of to the
// behaviour under test.
//
// The split used here solves both: `PersistedSetting<T>` (core/storage) is a
// plain object holding the value and the race rules, and the notifier is an
// adapter. Direct construction in a test still yields a working object with a
// synchronously readable `value`; under Riverpod the adapter mirrors it into
// `state`.

/// Shared adapter for one persisted scalar setting.
///
/// Subclasses supply the initial value, the storage key reader, and any
/// side effects that must run when the value changes.
abstract class _PersistedSettingNotifier<T> extends Notifier<T> {
  _PersistedSettingNotifier(this.initialValue, {StorageLoader? storage})
    : _setting = PersistedSetting<T>(
        initialValue: initialValue,
        storage: storage,
      );

  final T initialValue;
  final PersistedSetting<T> _setting;

  /// The durable state machine. Tests may drive it directly.
  @protected
  PersistedSetting<T> get setting => _setting;

  /// Current value, readable before [build] has run.
  ///
  /// Under Riverpod this is the same value as [state]; outside a container
  /// [state] is unavailable, so tests use this.
  T get value => _setting.value;

  /// Reads the persisted value. Returning null keeps [initialValue].
  T? readFrom(StorageService storage);

  /// Kicks off the async load. Production calls it from [build]; tests get it
  /// from the constructor so a direct instantiation behaves like the old
  /// `StateNotifier` did.
  void startLoad() {
    // ignore: discarded_futures
    _setting.load(readFrom).then((_) => _mirrorState());
  }

  void _mirrorState() {
    // `state` throws until `build()` has run inside a container. Direct
    // instantiation in a test never builds, and the value the test reads comes
    // from [value] instead.
    try {
      state = _setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'state not attached to a ProviderContainer: $error', level: AppLogLevel.warning);
      // Not attached to a ProviderContainer.
    }
  }

  @override
  T build() {
    ref.onDispose(onTeardown);
    startLoad();
    return _setting.value;
  }

  /// Called when the provider is disposed. Subclasses that hold timers or
  /// subscriptions override this instead of `dispose()`, which `Notifier` does
  /// not expose in Riverpod 2.x.
  @protected
  void onTeardown() {}

  /// Applies [value], persists it, and reports whether the write is still the
  /// newest one when it completes.
  @protected
  Future<bool> persist(
    T next,
    Future<bool> Function(StorageService storage) write,
  ) async {
    final owns = await _setting.set(next, write);
    _mirrorState();
    return owns;
  }

  /// Applies an already-persisted value (cloud restore / external commit).
  @protected
  void applyCommittedValue(T next) {
    _setting.applyCommitted(next);
    _mirrorState();
  }
}

class AccentColorNotifier extends _PersistedSettingNotifier<Color> {
  AccentColorNotifier({StorageLoader? storage})
    : super(AppThemes.defaultAccentColor, storage: storage) {
    startLoad();
  }

  static const String _storageKey = 'app_accent_color';

  @override
  Color? readFrom(StorageService storage) {
    final value = storage.getInt(_storageKey);
    return value == null ? null : Color(value);
  }

  Future<void> setAccentColor(Color color) async {
    if (value.toARGB32() == color.toARGB32()) return;
    await persist(
      color,
      (storage) => storage.setInt(_storageKey, color.toARGB32()),
    );
  }
}

class ThemeModeNotifier extends _PersistedSettingNotifier<ThemeMode> {
  ThemeModeNotifier({StorageLoader? storage})
    : super(ThemeMode.system, storage: storage) {
    startLoad();
  }

  @override
  ThemeMode? readFrom(StorageService storage) {
    final index = storage.getInt('theme_mode');
    return index == null
        ? null
        : ThemeMode.values[index.clamp(0, ThemeMode.values.length - 1)];
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await persist(mode, (storage) => storage.setInt('theme_mode', mode.index));
  }

  void applyCommitted(ThemeMode mode) {
    applyCommittedValue(mode);
  }
}

class AudioQualityNotifier
    extends _PersistedSettingNotifier<AudioQualityOption> {
  AudioQualityNotifier({
    StorageLoader? storage,
    Future<void> Function(String quality)? applyPreferredQuality,
  }) : _applyPreferredQuality =
           applyPreferredQuality ?? _applyPreferredQualityToHandler,
       super(AudioQualityOption.high, storage: storage) {
    startLoad();
  }

  final Future<void> Function(String quality) _applyPreferredQuality;

  static Future<void> _applyPreferredQualityToHandler(String quality) async {
    if (audioHandler is LxAudioHandler) {
      await (audioHandler as LxAudioHandler).applyPreferredQuality(quality);
    }
  }

  @override
  AudioQualityOption? readFrom(StorageService storage) {
    final index = storage.getInt('audio_quality');
    return index == null
        ? null
        : AudioQualityOption.values[index.clamp(
            0,
            AudioQualityOption.values.length - 1,
          )];
  }

  Future<void> setQuality(AudioQualityOption quality) async {
    final ownsPersistedValue = await persist(
      quality,
      (storage) => storage.setInt('audio_quality', quality.index),
    );
    if (!ownsPersistedValue) return;
    // 立即让正在播放的队列按新音质重解析，避免继续用旧 extras.url
    final token = audioQualityToken(quality);
    try {
      await _applyPreferredQuality(token);
    } catch (error) {
      AppLog.instance.record('settings', 'audio handler not initialized yet: $error', level: AppLogLevel.warning);
      // audioHandler 可能尚未 init（单测）；忽略
    }
  }

  void applyCommitted(AudioQualityOption quality) {
    applyCommittedValue(quality);
  }
}

class DownloadQualityNotifier
    extends _PersistedSettingNotifier<AudioQualityOption> {
  DownloadQualityNotifier({StorageLoader? storage})
    : super(AudioQualityOption.high, storage: storage) {
    startLoad();
  }

  @override
  AudioQualityOption? readFrom(StorageService storage) {
    final index = storage.getInt('download_quality');
    return index == null
        ? null
        : AudioQualityOption.values[index.clamp(
            0,
            AudioQualityOption.values.length - 1,
          )];
  }

  Future<void> setQuality(AudioQualityOption quality) async {
    await persist(
      quality,
      (storage) => storage.setInt('download_quality', quality.index),
    );
  }

  void applyCommitted(AudioQualityOption quality) {
    applyCommittedValue(quality);
  }
}

class WifiOnlyDownloadNotifier extends _PersistedSettingNotifier<bool> {
  WifiOnlyDownloadNotifier({StorageLoader? storage})
    : super(true, storage: storage) {
    startLoad();
  }

  @override
  bool? readFrom(StorageService storage) =>
      storage.getBool('wifi_only_download');

  Future<void> setWifiOnly(bool value) async {
    await persist(
      value,
      (storage) => storage.setBool('wifi_only_download', value),
    );
  }

  void applyCommitted(bool value) {
    applyCommittedValue(value);
  }
}

/// 下载目录。`null` 表示跟随平台默认（应用文档目录下的 `downloads`，
/// 便携模式是 exe 同级的 `portable_data/downloads`）。
///
/// 只存用户显式选过的路径：没存过就是默认，所以「恢复默认」= 删掉这条键，
/// 而不是写一个可能随平台/安装位置变化的绝对路径进设置。
class DownloadDirectoryNotifier extends _PersistedSettingNotifier<String?> {
  DownloadDirectoryNotifier({StorageLoader? storage})
    : super(null, storage: storage) {
    startLoad();
  }

  static const String _storageKey = 'download_directory';

  @override
  String? readFrom(StorageService storage) {
    final value = storage.getString(_storageKey)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  Future<void> setDirectory(String? value) async {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await persist(null, (storage) => storage.remove(_storageKey));
      return;
    }
    await persist(
      trimmed,
      (storage) => storage.setString(_storageKey, trimmed),
    );
  }

  void applyCommitted(String? value) {
    final trimmed = value?.trim();
    applyCommittedValue(trimmed == null || trimmed.isEmpty ? null : trimmed);
  }
}

class AutoResumePlaybackNotifier extends _PersistedSettingNotifier<bool> {
  AutoResumePlaybackNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  @override
  bool? readFrom(StorageService storage) =>
      storage.getBool('auto_resume_playback');

  Future<void> setAutoResume(bool value) async {
    await persist(
      value,
      (storage) => storage.setBool('auto_resume_playback', value),
    );
  }

  void applyCommitted(bool value) {
    applyCommittedValue(value);
  }
}

class AndroidFloatingPlayerNotifier extends _PersistedSettingNotifier<bool> {
  AndroidFloatingPlayerNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  @override
  bool? readFrom(StorageService storage) =>
      storage.getBool('android_floating_player');

  Future<void> setEnabled(bool value) async {
    await persist(
      value,
      (storage) => storage.setBool('android_floating_player', value),
    );
  }
}

class ForceLandscapeNotifier extends _PersistedSettingNotifier<bool> {
  ForceLandscapeNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  @override
  bool? readFrom(StorageService storage) => storage.getBool('force_landscape');

  Future<void> setEnabled(bool value) async {
    await persist(
      value,
      (storage) => storage.setBool('force_landscape', value),
    );
  }
}

/// 横屏缩放可选倍率（1.0× / 1.5× / 2.0×）。
const List<double> landscapeScaleOptions = <double>[1.0, 1.5, 2.0];

/// 将任意浮点值归约到合法的横屏缩放档位（默认 1.0×）。
double normalizeLandscapeScale(double? raw) {
  if (raw == null || !raw.isFinite) return 1.0;
  var best = landscapeScaleOptions.first;
  var bestDiff = (raw - best).abs();
  for (final option in landscapeScaleOptions.skip(1)) {
    final diff = (raw - option).abs();
    if (diff < bestDiff) {
      best = option;
      bestDiff = diff;
    }
  }
  return best;
}

String formatLandscapeScaleLabel(double scale) =>
    '${normalizeLandscapeScale(scale).toStringAsFixed(1)}×';

class LandscapeScaleNotifier extends _PersistedSettingNotifier<double> {
  LandscapeScaleNotifier({StorageLoader? storage})
    : super(1.0, storage: storage) {
    startLoad();
  }

  @override
  double? readFrom(StorageService storage) {
    final raw = storage.getDouble('landscape_ui_scale');
    return raw == null ? null : normalizeLandscapeScale(raw);
  }

  Future<void> setScale(double value) async {
    final normalized = normalizeLandscapeScale(value);
    await persist(
      normalized,
      (storage) => storage.setDouble('landscape_ui_scale', normalized),
    );
  }
}

class SimplifyEffectsNotifier extends _PersistedSettingNotifier<bool> {
  SimplifyEffectsNotifier({StorageLoader? storage})
    : super(LowMemory.active, storage: storage) {
    startLoad();
  }

  @override
  bool? readFrom(StorageService storage) {
    final stored = storage.getBool('simplify_effects');
    if (stored == null) return null;
    LowMemory.active = stored;
    return stored;
  }

  Future<void> setEnabled(bool value) async {
    final previous = LowMemory.active;
    LowMemory.active = value;
    try {
      await persist(
        value,
        (storage) => storage.setBool('simplify_effects', value),
      );
    } catch (_) {
      LowMemory.active = previous;
      rethrow;
    }
  }
}

/// 滑杆类设置的公共骨架：值立刻生效，写盘合并到停下之后。
///
/// 拖动一次滑块会回调几十上百次 `onChanged`，每次都写一遍 SharedPreferences
/// 既浪费又会让磁盘队列堆积。这里沿用音量的做法——内存值同步更新（界面跟手），
/// 落盘延后 [_writeDelay]，期间只保留最后一次；页面销毁时把还没落盘的那次补上。
abstract class _SliderSettingNotifier
    extends _PersistedSettingNotifier<double> {
  _SliderSettingNotifier(super.initialValue, {super.storage}) {
    startLoad();
  }

  static const Duration _writeDelay = Duration(milliseconds: 120);

  Timer? _persistTimer;
  double? _pending;

  /// 把越界值拉回合法区间。子类决定区间。
  double normalize(double value);

  /// 真正写盘。子类提供存储键。
  Future<bool> writeValue(StorageService storage, double value);

  @override
  void onTeardown() => flush();

  /// 立即生效、延迟落盘。
  void applyLive(double value) {
    final next = normalize(value);
    setting.applyCommitted(next);
    _mirrorState();
    _pending = next;
    _persistTimer?.cancel();
    _persistTimer = Timer(_writeDelay, flush);
  }

  /// 把还在等待的那次写入立刻发出去。
  ///
  /// 面板关掉、页面销毁、测试想跳过 120ms 的等待时都走这里。
  void flush() {
    _persistTimer?.cancel();
    _persistTimer = null;
    final pending = _pending;
    _pending = null;
    if (pending == null) return;
    unawaited(
      persist(
        pending,
        (storage) => writeValue(storage, pending),
      ).catchError((_) => false),
    );
  }

  /// 恢复出厂档位，并立刻落盘（不跟手的东西不需要延迟）。
  Future<void> resetTo(double value) async {
    _persistTimer?.cancel();
    _persistTimer = null;
    _pending = null;
    final next = normalize(value);
    await persist(next, (storage) => writeValue(storage, next));
  }
}

class PlayerBackdropBlurNotifier extends _SliderSettingNotifier {
  PlayerBackdropBlurNotifier({StorageLoader? storage})
    : super(PlayerBackdrop.defaultBlur, storage: storage);

  static const String _storageKey = 'player_backdrop_blur';

  @override
  double normalize(double value) => PlayerBackdrop.clampBlur(value);

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(_storageKey);
    return value == null ? null : PlayerBackdrop.clampBlur(value);
  }

  @override
  Future<bool> writeValue(StorageService storage, double value) =>
      storage.setDouble(_storageKey, value);

  /// 拖动中调用：立刻生效，120ms 后落盘。
  void setBlur(double value) => applyLive(value);

  /// 直接写定（无拖动），例如「恢复默认」。
  Future<void> commitBlur(double value) => resetTo(value);
}

class PlayerBackdropScrimNotifier extends _SliderSettingNotifier {
  PlayerBackdropScrimNotifier({StorageLoader? storage})
    : super(PlayerBackdrop.defaultScrim, storage: storage);

  static const String _storageKey = 'player_backdrop_scrim';

  @override
  double normalize(double value) => PlayerBackdrop.clampScrim(value);

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(_storageKey);
    return value == null ? null : PlayerBackdrop.clampScrim(value);
  }

  @override
  Future<bool> writeValue(StorageService storage, double value) =>
      storage.setDouble(_storageKey, value);

  void setScrim(double value) => applyLive(value);

  Future<void> commitScrim(double value) => resetTo(value);
}

/// 界面材质的不透明度倍率（0~1，默认 0）。
///
/// 界面上所有玻璃面（顶栏、卡片、菜单、胶囊）共用这一档，它统一缩放它们的
/// 染色浓度。播放器那层模糊背景不受影响。
class GlassOpacityNotifier extends _SliderSettingNotifier {
  GlassOpacityNotifier({StorageLoader? storage})
    : super(GlassEffectConfig.defaultSurfaceOpacity, storage: storage);

  static const String storageKey = 'glass_surface_opacity';

  @override
  double normalize(double value) => value.isFinite
      ? value.clamp(GlassEffectConfig.minSurfaceOpacity, 1.0).toDouble()
      : GlassEffectConfig.defaultSurfaceOpacity;

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(storageKey);
    return value == null ? null : normalize(value);
  }

  @override
  Future<bool> writeValue(StorageService storage, double value) =>
      storage.setDouble(storageKey, value);

  void setOpacity(double value) => applyLive(value);

  Future<void> commitOpacity(double value) => resetTo(value);
}

/// 玻璃面的「虚化」档位（0~1，默认 0.50；对应旧版满档强度）。
///
/// 0 就是不采样背后、只用透明混合；往上拖才逐级打开 BackdropFilter，1 是
/// 设计基线强度。它是倍率不是 sigma：各材质自带基线半径（顶栏 15、弹窗 25、
/// 播放器 60），这一档统一缩放它们。
///
/// 出厂给满档：虚化是这一版的主卖点，第一次进设置页就该看到效果，而不是先
/// 去猜哪个滑杆有用。嫌糊的人往下调，那条路比「默认没效果」友好得多。
class GlassBlurNotifier extends _SliderSettingNotifier {
  GlassBlurNotifier({StorageLoader? storage})
    : super(GlassEffectConfig.defaultSurfaceBlur, storage: storage);

  static const String storageKey = 'glass_surface_blur';

  @override
  double normalize(double value) => value.isFinite
      ? value.clamp(GlassEffectConfig.minSurfaceBlur, 1.0).toDouble()
      // 坏数据（NaN / Infinity）退到**关**，不是退到默认档。
      //
      // 退回默认档听着更「友好」，实际是惩罚：默认已经是 0.9 的满档模糊，
      // 一份损坏的偏好设置会让界面突然变成最贵的那个档位——低端机直接卡。
      // 坏数据只该回到「什么都不做」，用户想要虚化可以自己再拖。
      : GlassEffectConfig.minSurfaceBlur;

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(storageKey);
    return value == null ? null : normalize(value);
  }

  @override
  Future<bool> writeValue(StorageService storage, double value) =>
      storage.setDouble(storageKey, value);

  void setBlur(double value) => applyLive(value);

  /// 直接写定，不走 120ms 的拖动合并。
  ///
  /// 云端下发是一次性的赋值，没有「拖完再写」的语义；走 [applyLive] 会把值
  /// 挂在定时器上，同步流程接着往下跑、页面被替换时就容易丢掉这次写入。
  Future<void> commitBlur(double value) => resetTo(value);
}

/// 液态玻璃开关（折射着色器材质）。
///
/// 出厂打开，理由同「虚化」：材质本身是主卖点，第一次进设置页就该看到，
/// 而不是先去猜那个开关有什么用。它不改变浓度，只改变玻璃怎么成形——
/// 不透明度、虚化两档照常生效。
///
/// 关掉就是这一版之前的样子（低 alpha 染色 + 斜向高光 + 0.8px 亮边）。
class LiquidGlassNotifier extends _PersistedSettingNotifier<bool> {
  LiquidGlassNotifier({StorageLoader? storage})
    : super(GlassEffectConfig.defaultLiquidGlass, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'liquid_glass_enabled';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

class DefaultSearchPlatformNotifier extends _PersistedSettingNotifier<String> {
  DefaultSearchPlatformNotifier({StorageLoader? storage})
    : super(defaultSearchPlatform, storage: storage) {
    startLoad();
  }

  @override
  String? readFrom(StorageService storage) {
    final value = storage.getString('default_search_platform');
    if (value == null || !isAllowedSearchPlatform(value)) {
      return null;
    }
    return canonicalSearchPlatform(value);
  }

  Future<void> setPlatform(String platform) async {
    if (!isAllowedSearchPlatform(platform)) {
      return;
    }
    final normalized = canonicalSearchPlatform(platform);
    await persist(
      normalized,
      (storage) => storage.setString('default_search_platform', normalized),
    );
  }

  void applyCommitted(String platform) {
    applyCommittedValue(canonicalSearchPlatform(platform));
  }
}

enum AppLanguage {
  system,
  zh,
  en;

  static const supportedLocales = <Locale>[Locale('zh'), Locale('en')];

  Locale? get materialLocale => switch (this) {
    AppLanguage.system => null,
    AppLanguage.zh => const Locale('zh'),
    AppLanguage.en => const Locale('en'),
  };

  static AppLanguage parse(String? raw) => switch (raw) {
    'zh' => AppLanguage.zh,
    'en' => AppLanguage.en,
    _ => AppLanguage.system,
  };
}

class AppLanguageNotifier extends _PersistedSettingNotifier<AppLanguage> {
  AppLanguageNotifier({StorageLoader? storage})
    : super(AppLanguage.system, storage: storage) {
    startLoad();
  }

  static const String _storageKey = 'app_language';

  @override
  AppLanguage? readFrom(StorageService storage) =>
      AppLanguage.parse(storage.getString(_storageKey));

  Future<void> setLanguage(AppLanguage language) {
    return persist(
      language,
      (storage) => storage.setString(_storageKey, language.name),
    );
  }

  void applyCommitted(AppLanguage language) {
    applyCommittedValue(language);
  }
}

class PlaybackVolumeNotifier extends _PersistedSettingNotifier<double> {
  PlaybackVolumeNotifier({StorageLoader? storage})
    : super(1, storage: storage) {
    startLoad();
  }

  @override
  void onTeardown() => _flushPendingVolume();

  static const String _storageKey = 'playback_volume';

  Timer? _persistTimer;
  double? _pending;

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(_storageKey);
    if (value == null) return null;
    return value.clamp(0.0, 1.0).toDouble();
  }

  void setVolume(double value) {
    final clamped = value.clamp(0.0, 1.0).toDouble();
    setting.applyCommitted(clamped);
    _mirrorVolume();
    _pending = clamped;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 80), () {
      final pending = _pending;
      _pending = null;
      if (pending == null) return;
      unawaited(
        persist(pending, (storage) => storage.setDouble(_storageKey, pending)),
      );
    });
  }

  void _mirrorVolume() {
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
      // Direct instantiation outside a container.
    }
  }

  void _flushPendingVolume() {
    _persistTimer?.cancel();
    final pending = _pending;
    _pending = null;
    if (pending == null) return;
    unawaited(
      persist(pending, (storage) => storage.setDouble(_storageKey, pending)),
    );
  }
}

class DesktopLyricEnabledNotifier extends _PersistedSettingNotifier<bool> {
  DesktopLyricEnabledNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'desktop_lyric_enabled';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

class DesktopLyricFontSizeNotifier extends _PersistedSettingNotifier<int> {
  DesktopLyricFontSizeNotifier({StorageLoader? storage})
    : super(28, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'desktop_lyric_font_size';
  static const int minFontSize = 16;
  static const int maxFontSize = 72;

  static int clampFontSize(int value) => value.clamp(minFontSize, maxFontSize);

  @override
  int? readFrom(StorageService storage) {
    final value = storage.getInt(storageKey);
    return value == null ? null : clampFontSize(value);
  }

  void setFontSize(int fontSize) {
    final next = clampFontSize(fontSize);
    if (next == setting.value) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setInt(storageKey, next)));
  }
}

class DesktopLyricLockedNotifier extends _PersistedSettingNotifier<bool> {
  DesktopLyricLockedNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'desktop_lyric_locked';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setLocked(bool locked) {
    setting.applyCommitted(locked);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(locked, (storage) => storage.setBool(storageKey, locked)),
    );
  }
}

/// 锁屏 / 通知栏显示当前歌词行。默认关闭：它会让 mediaItem 频繁更新。
class LockScreenLyricNotifier extends _PersistedSettingNotifier<bool> {
  LockScreenLyricNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'lock_screen_lyric_enabled';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

/// 响度均衡（ReplayGain）。默认开启：它只在本曲有标签时生效，
/// 没有标签的歌完全不受影响。
class ReplayGainNotifier extends _PersistedSettingNotifier<bool> {
  ReplayGainNotifier({StorageLoader? storage}) : super(true, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'replay_gain_enabled';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

/// 播放音调（半音）。
///
/// 与倍速分开存：倍速改时间轴，音调改频率。范围 ±12 半音（一个八度），
/// 再宽会明显失真；0.5 步长足够覆盖「降半音跟唱」这类需求。
class PitchSemitonesNotifier extends _PersistedSettingNotifier<double> {
  PitchSemitonesNotifier({StorageLoader? storage})
    : super(0, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'pitch_semitones';

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(storageKey);
    if (value == null) return null;
    return normalizePitchSemitones(value);
  }

  void setSemitones(double semitones) {
    final next = normalizePitchSemitones(semitones);
    if (next == setting.value) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setDouble(storageKey, next)));
  }
}

/// 跳过静音。
///
/// 不再是 Android 专属：mpv 引擎用 `silenceremove` 滤镜实现，跑 mpv 的
/// 平台（Android / iOS / macOS / Windows / Linux / 鸿蒙）都生效；只有
/// 直接构造 just_audio 适配层（测试 / 旧调用方）时才仍是 Android
/// ExoPlayer 的原生能力。
class SkipSilenceNotifier extends _PersistedSettingNotifier<bool> {
  SkipSilenceNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'skip_silence_enabled';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

/// 播放/暂停时的音量淡入淡出。
class PlaybackFadeNotifier extends _PersistedSettingNotifier<bool> {
  PlaybackFadeNotifier({StorageLoader? storage})
    : super(true, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'playback_fade_enabled';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

/// 把任意输入夹到 ±12 半音，并保留两位小数。
///
/// 不吸附到 0.5 刻度：滑块本身是 0.5 步长，但 432Hz 预设需要 -0.3177 这种
/// 精细值，吸附会让它偏成 -0.5（约 427.5Hz），听起来就不是 432Hz 了。
double normalizePitchSemitones(double semitones) {
  if (!semitones.isFinite) return 0;
  final clamped = semitones.clamp(-12.0, 12.0);
  return (clamped * 100).roundToDouble() / 100;
}

/// 半音 → 频率倍数（12 平均律）。
double pitchFactorForSemitones(double semitones) =>
    math.pow(2, normalizePitchSemitones(semitones) / 12).toDouble();

/// 432Hz 调音相对 440Hz 的频率倍数。
final double kPitchFactor432Hz = 432 / 440;

/// 界面展示：0 显示「0」，其余带正负号并去掉尾随 0。
String pitchSemitonesLabel(double semitones) {
  final normalized = normalizePitchSemitones(semitones);
  if (normalized == 0) return '0';
  var text = normalized.toStringAsFixed(2);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '');
    text = text.replaceFirst(RegExp(r'\.$'), '');
  }
  return normalized > 0 ? '+$text' : text;
}

/// 播放倍速。
///
/// 只允许 0.5~2.0 的离散档位：低到 0 会让部分平台把播放器当暂停处理，
/// 高到 3 以上人声已经不可辨认，没有实际用途。档位固定也让界面不必
/// 展示「1.0499999×」这种数字。
class PlaybackSpeedNotifier extends _PersistedSettingNotifier<double> {
  PlaybackSpeedNotifier({StorageLoader? storage})
    : super(kDefaultPlaybackSpeed, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'playback_speed';

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(storageKey);
    if (value == null) return null;
    return normalizePlaybackSpeed(value);
  }

  void setSpeed(double speed) {
    final next = normalizePlaybackSpeed(speed);
    if (next == setting.value) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
      // Direct instantiation outside a container.
    }
    unawaited(persist(next, (storage) => storage.setDouble(storageKey, next)));
  }
}

/// 可选倍速档位。
const List<double> kPlaybackSpeedSteps = <double>[
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  1.75,
  2.0,
];

const double kDefaultPlaybackSpeed = 1.0;

/// 把任意输入吸附到最近的合法档位。NaN / 非正值回落到 1.0；
/// 超出范围的吸附到最近的那个端点档位。
double normalizePlaybackSpeed(double speed) {
  if (speed.isNaN || speed <= 0) return kDefaultPlaybackSpeed;
  var best = kPlaybackSpeedSteps.first;
  for (final step in kPlaybackSpeedSteps) {
    if ((step - speed).abs() < (best - speed).abs()) best = step;
  }
  return best;
}

/// 界面展示用：1.0 显示「正常」，其余保留两位以内的小数。
String playbackSpeedLabel(double speed) {
  final normalized = normalizePlaybackSpeed(speed);
  if (normalized == 1.0) return '1.0×';
  final text = normalized.toStringAsFixed(2);
  return '${text.endsWith('0') ? text.substring(0, text.length - 1) : text}×';
}

/// 常听预缓存开关。
///
/// 默认关闭：它会主动下载整首歌，属于「用流量换启动速度」的取舍，
/// 应该在用户明确同意之后才发生，而不是默认替他决定。
class PrecacheEnabledNotifier extends _PersistedSettingNotifier<bool> {
  PrecacheEnabledNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'precache_recent_enabled';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

/// 预缓存的曲目数量。
class PrecacheCountNotifier extends _PersistedSettingNotifier<int> {
  PrecacheCountNotifier({StorageLoader? storage})
    : super(kDefaultPrecacheCount, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'precache_recent_count';

  @override
  int? readFrom(StorageService storage) {
    final value = storage.getInt(storageKey);
    if (value == null) return null;
    return normalizePrecacheCount(value);
  }

  void setCount(int count) {
    final next = normalizePrecacheCount(count);
    if (next == setting.value) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setInt(storageKey, next)));
  }
}

const List<int> kPrecacheCountSteps = <int>[5, 10, 20];
const int kDefaultPrecacheCount = 10;

/// 吸附到最近的合法档位。
int normalizePrecacheCount(int count) {
  var best = kPrecacheCountSteps.first;
  for (final step in kPrecacheCountSteps) {
    if ((step - count).abs() < (best - count).abs()) best = step;
  }
  return best;
}

// ---- 歌词显示 ----
//
// 这几项只影响渲染，不改歌词数据本身：偏移是"用户耳朵对不上"的兜底，
// 比例是"我这台设备看不清"的兜底，翻译/音译是"我不想看两行"的兜底。

/// 歌词时间偏移，单位毫秒（-2000 ~ +2000，100ms 一档）。
///
/// 外挂字幕、live 版、不同版本前奏长度都会让歌词整体早/晚半秒，而歌词源
/// 由平台决定、用户改不了。给一个 ±2s 的滑杆是唯一可行的解法。
class LyricOffsetNotifier extends _PersistedSettingNotifier<int> {
  LyricOffsetNotifier({StorageLoader? storage})
    : super(defaultOffsetMs, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'lyric_offset_ms';

  /// 默认提前 100ms。
  ///
  /// 平台歌词的时间戳普遍比实际人声早一点点（尤其是带前奏的版本），
  /// 完全对齐 0 时听起来"字幕抢先唱"。给一个 −100ms 的初值比让用户
  /// 自己去拖滑杆更容易一上来就对上。
  static const int defaultOffsetMs = -100;

  static const int minOffsetMs = -2000;
  static const int maxOffsetMs = 2000;

  static int clampOffset(int value) => value.clamp(minOffsetMs, maxOffsetMs);

  @override
  int? readFrom(StorageService storage) {
    final value = storage.getInt(storageKey);
    return value == null ? null : clampOffset(value);
  }

  void setOffset(int milliseconds) {
    final next = clampOffset(milliseconds);
    if (next == setting.value) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setInt(storageKey, next)));
  }
}

/// 歌词字号倍率（0.85 ~ 1.35）。
class LyricScaleNotifier extends _PersistedSettingNotifier<double> {
  LyricScaleNotifier({StorageLoader? storage}) : super(1.0, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'lyric_scale';
  static const double minScale = 0.85;
  static const double maxScale = 1.35;

  static double clampScale(double value) => value.clamp(minScale, maxScale);

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(storageKey);
    return value == null ? null : clampScale(value);
  }

  void setScale(double scale) {
    final next = clampScale(scale);
    if ((next - setting.value).abs() < 0.001) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setDouble(storageKey, next)));
  }
}

/// 当前行在视口中的位置（0 = 顶部，1 = 底部）。默认 0.38 略偏上。
class LyricAlignNotifier extends _PersistedSettingNotifier<double> {
  LyricAlignNotifier({StorageLoader? storage}) : super(0.38, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'lyric_align';
  static const double minAlign = 0.22;
  static const double maxAlign = 0.62;

  static double clampAlign(double value) => value.clamp(minAlign, maxAlign);

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(storageKey);
    return value == null ? null : clampAlign(value);
  }

  void setAlign(double align) {
    final next = clampAlign(align);
    if ((next - setting.value).abs() < 0.001) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setDouble(storageKey, next)));
  }
}

/// 歌词的水平对齐：0 = 靠左，1 = 居中，2 = 靠右。
///
/// 与 [LyricAlignNotifier] 不是一回事：那个管「当前行停在视口什么高度」，
/// 这个管「每一行文字贴在左边、中间还是右边」。默认靠左——歌词是拿来读的，
/// 左对齐的行首稳定，长句换行时不会左右跳。
class LyricTextAlignNotifier extends _PersistedSettingNotifier<int> {
  LyricTextAlignNotifier({StorageLoader? storage}) : super(0, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'lyric_text_align';
  static const int left = 0;
  static const int center = 1;
  static const int right = 2;
  static const int maxAlign = 2;

  @override
  int? readFrom(StorageService storage) {
    final value = storage.getInt(storageKey);
    if (value == null) return null;
    return value.clamp(0, maxAlign);
  }

  void setAlign(int index) {
    final next = index.clamp(0, maxAlign);
    if (next == setting.value) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setInt(storageKey, next)));
  }
}

class LyricTranslationNotifier extends _PersistedSettingNotifier<bool> {
  LyricTranslationNotifier({StorageLoader? storage})
    : super(true, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'lyric_show_translation';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

/// 主题色是否跟随当前封面。
///
/// 关掉时用用户手选的颜色；打开时每首歌换一套配色，手选值保留下来——
/// 用户关掉开关应当回到他挑的那支颜色，而不是回到默认绿。
class CoverThemedAccentNotifier extends _PersistedSettingNotifier<bool> {
  CoverThemedAccentNotifier({StorageLoader? storage})
    : super(false, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'accent_follows_cover';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

/// 歌词上下两侧的模糊程度（0 = 完全不糊，1 = 最远那一行糊到认不出）。
///
/// 存的是 0~1 的档位而不是 sigma：实际模糊半径还要跟字号、屏密度一起换算，
/// 把「用户觉得多糊」和「渲染要多少像素」分开存，以后调曲线不用迁移数据。
class LyricBlurNotifier extends _PersistedSettingNotifier<double> {
  LyricBlurNotifier({StorageLoader? storage})
    : super(defaultBlur, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'lyric_blur';
  static const double minBlur = 0;
  static const double maxBlur = 1;

  /// 出厂值 15%。只让紧邻的两行带一点虚化、更远的行自然退到背景里，
  /// 当前行和上下各一行都还能看清——默认值不该先把歌词读糊。
  /// 想要更强景深自己往上拖，滑杆每档 5%。
  static const double defaultBlur = 0.15;

  static double clampBlur(double value) => value.clamp(minBlur, maxBlur);

  @override
  double? readFrom(StorageService storage) {
    final value = storage.getDouble(storageKey);
    return value == null ? null : clampBlur(value);
  }

  void setBlur(double blur) {
    final next = clampBlur(blur);
    if ((next - setting.value).abs() < 0.001) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setDouble(storageKey, next)));
  }
}

/// 单行歌词的入场动画（0 上滑 / 1 淡入 / 2 缩放 / 3 模糊）。
class SingleLineAnimationNotifier extends _PersistedSettingNotifier<int> {
  SingleLineAnimationNotifier({StorageLoader? storage})
    : super(0, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'lyric_single_line_animation';
  static const int maxAnimation = 3;

  @override
  int? readFrom(StorageService storage) {
    final value = storage.getInt(storageKey);
    if (value == null) return null;
    return value.clamp(0, maxAnimation);
  }

  void setAnimation(int index) {
    final next = index.clamp(0, maxAnimation);
    if (next == setting.value) return;
    setting.applyCommitted(next);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(persist(next, (storage) => storage.setInt(storageKey, next)));
  }
}

/// 播放页背景是否缓慢漂移（流光）。
class FlowingBackdropNotifier extends _PersistedSettingNotifier<bool> {
  FlowingBackdropNotifier({StorageLoader? storage})
    : super(true, storage: storage) {
    startLoad();
  }

  static const String storageKey = 'player_flowing_backdrop';

  @override
  bool? readFrom(StorageService storage) => storage.getBool(storageKey);

  void setEnabled(bool enabled) {
    setting.applyCommitted(enabled);
    try {
      if (state != setting.value) state = setting.value;
    } catch (error) {
      AppLog.instance.record('settings', 'setting state sync failed: $error', level: AppLogLevel.warning);
    }
    unawaited(
      persist(enabled, (storage) => storage.setBool(storageKey, enabled)),
    );
  }
}

/// 除均衡器之外的音频增强（交叉馈送 / 响度均衡 / 限幅）。
///
/// 三项存在同一个键里：它们都是「mpv af 链上的一个开关」，分开存会让
/// 首次进入设置页时触发三次独立的异步读取，而它们总是一起被施加。
class AudioEnhancementNotifier
    extends _PersistedSettingNotifier<AudioEnhancementSettings> {
  AudioEnhancementNotifier({StorageLoader? storage})
    : super(const AudioEnhancementSettings(), storage: storage) {
    startLoad();
  }

  static const String storageKey = 'audio_enhancement_v1';

  @override
  AudioEnhancementSettings? readFrom(StorageService storage) {
    final raw = storage.getJson(storageKey);
    if (raw == null) return null;
    return AudioEnhancementSettings.fromJson(raw);
  }

  Future<void> setCrossfeedEnabled(bool enabled) =>
      _commit(setting.value.copyWith(crossfeedEnabled: enabled));

  Future<void> setCrossfeedStrength(double strength) {
    if (!strength.isFinite) return Future<void>.value();
    return _commit(
      setting.value.copyWith(crossfeedStrength: strength.clamp(0.0, 1.0)),
    );
  }

  Future<void> setLoudnessEnabled(bool enabled) =>
      _commit(setting.value.copyWith(loudnessEnabled: enabled));

  Future<void> setLimiterEnabled(bool enabled) =>
      _commit(setting.value.copyWith(limiterEnabled: enabled));

  Future<void> _commit(AudioEnhancementSettings next) async {
    if (next == setting.value) return;
    await persist(
      next,
      (storage) => storage.setJson(storageKey, next.toJson()),
    );
  }

  /// 应用云端值（跨设备同步）。值相同就跳过写盘。
  Future<void> applyRemoteJson(Map<String, dynamic> raw) async {
    final next = AudioEnhancementSettings.fromJson(raw);
    if (next == setting.value) return;
    await persist(
      next,
      (storage) => storage.setJson(storageKey, next.toJson()),
    );
  }
}

/// 播放页实时频谱条的开关与样式。
///
/// 与 [AudioEnhancementNotifier] 同样是「一小组总是一起读的属性」，因此存在
/// 同一个 JSON 键里。但它和音频增强没有因果关系：频谱只是把已经播出来的
/// 声音画出来，不改声音本身，所以是独立一项。
class PlayerSpectrumNotifier
    extends _PersistedSettingNotifier<PlayerSpectrumSettings> {
  PlayerSpectrumNotifier({StorageLoader? storage})
    : super(const PlayerSpectrumSettings(), storage: storage) {
    startLoad();
  }

  static const String storageKey = 'player_spectrum_v1';

  @override
  PlayerSpectrumSettings? readFrom(StorageService storage) {
    final raw = storage.getJson(storageKey);
    if (raw == null) return null;
    return PlayerSpectrumSettings.fromJson(raw);
  }

  Future<void> setEnabled(bool enabled) =>
      _commit(setting.value.copyWith(enabled: enabled));

  Future<void> setStyle(SpectrumStyle style) =>
      _commit(setting.value.copyWith(style: style));

  Future<void> _commit(PlayerSpectrumSettings next) async {
    if (next == setting.value) return;
    await persist(
      next,
      (storage) => storage.setJson(storageKey, next.toJson()),
    );
  }

  /// 应用云端值（跨设备同步）。值相同就跳过写盘。
  Future<void> applyRemoteJson(Map<String, dynamic> raw) async {
    final next = PlayerSpectrumSettings.fromJson(raw);
    if (next == setting.value) return;
    await persist(
      next,
      (storage) => storage.setJson(storageKey, next.toJson()),
    );
  }
}
