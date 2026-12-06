import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_log.dart';
import '../../home/presentation/home_quick_provider.dart';
import '../../leaderboard/presentation/leaderboard_provider.dart';
import '../../settings/presentation/settings_provider.dart';
import '../domain/syncable_settings.dart';

/// 同步协议与本地设置状态之间的桥。
///
/// 同步链路只认「键 = 字符串」这一对，而本地状态是一堆互不相同的 Riverpod
/// notifier。这个类负责把两边对上：
///
/// * [wire] 订阅所有可同步项，值变化时回调 `record`，由调用方决定是否入队。
/// * [apply] 把云端下发的字符串写回对应的 notifier。
///
/// 按「键」分支而不是给每个 notifier 各写一遍 `ref.listen`，是因为上传与
/// 下发必须共用同一份键清单：漏掉一端就会变成「A 设备改完传上去，B 设备
/// 收到却不认识」。
///
/// 不参与同步的键（主题深浅色、音量、桌面歌词窗口、自建服务地址、均衡器）
/// 由 [kLocalOnlySettingKeys] 排除，这里不建绑定，收到时按未知键忽略。
final class SyncSettingBridge {
  const SyncSettingBridge();

  /// 订阅全部可同步项。
  ///
  /// 第一次订阅不会立刻上报（[Ref.listen] 默认不 `fireImmediately`），这正是
  /// 想要的：启动时不该把全量设置再推一遍。
  void wire(Ref ref, void Function(String key, String value) record) {
    void toggle<T>(
      NotifierProvider<Notifier<T>, T> provider,
      String key,
      bool Function(T value) read,
    ) {
      ref.listen(provider, (previous, next) {
        if (previous == next) return;
        record(key, read(next).toString());
      });
    }

    void raw<T>(
      NotifierProvider<Notifier<T>, T> provider,
      String key,
      String Function(T value) encode,
    ) {
      ref.listen(provider, (previous, next) {
        if (previous == next) return;
        record(key, encode(next));
      });
    }

    // ---- 音质与下载 ----
    raw(audioQualityProvider, 'audio_quality', (v) => v.index.toString());
    raw(downloadQualityProvider, 'download_quality', (v) => v.index.toString());
    toggle(wifiOnlyDownloadProvider, 'wifi_only_download', (v) => v);
    toggle(autoResumePlaybackProvider, 'auto_resume_playback', (v) => v);
    raw(defaultSearchPlatformProvider, 'default_search_platform', (v) => v);
    raw(appLanguageProvider, 'app_language', (v) => v.name);

    // ---- 外观 ----
    raw(accentColorProvider, 'app_accent_color', _encodeColor);
    toggle(coverThemedAccentProvider, 'accent_follows_cover', (v) => v);
    raw(glassOpacityProvider, 'glass_surface_opacity', _encodeDouble);
    raw(glassBlurProvider, 'glass_surface_blur', _encodeDouble);
    toggle(liquidGlassProvider, 'liquid_glass_enabled', (v) => v);
    raw(playerBackdropBlurProvider, 'player_backdrop_blur', _encodeDouble);
    raw(playerBackdropScrimProvider, 'player_backdrop_scrim', _encodeDouble);
    toggle(flowingBackdropProvider, 'player_flowing_backdrop', (v) => v);

    // ---- 播放增强 ----
    toggle(replayGainEnabledProvider, 'replay_gain_enabled', (v) => v);
    toggle(skipSilenceEnabledProvider, 'skip_silence_enabled', (v) => v);

    // ---- 歌词 ----
    toggle(lockScreenLyricEnabledProvider, 'lock_screen_lyric_enabled', (v) => v);
    toggle(lyricTranslationProvider, 'lyric_show_translation', (v) => v);
    raw(lyricScaleProvider, 'lyric_scale', _encodeDouble);
    raw(lyricAlignProvider, 'lyric_align', _encodeDouble);
    raw(lyricTextAlignProvider, 'lyric_text_align', (v) => '$v');
    raw(lyricBlurProvider, 'lyric_blur', _encodeDouble);
    raw(lyricEntranceProvider, 'lyric_single_line_animation', (v) => '$v');

    // ---- 缓存 ----
    toggle(precacheEnabledProvider, 'precache_recent_enabled', (v) => v);
    raw(precacheCountProvider, 'precache_recent_count', (v) => '$v');

    // ---- 结构化设置 ----
    raw(
      audioEnhancementProvider,
      'audio_enhancement_v1',
      (v) => jsonEncode(v.toJson()),
    );
    raw(
      playerSpectrumProvider,
      'player_spectrum_v1',
      (v) => jsonEncode(v.toJson()),
    );
    raw(
      leaderboardLayoutProvider,
      'leaderboard_layout_v1',
      (v) => jsonEncode([for (final item in v) item.toJson()]),
    );
    raw(
      homeQuickSettingsProvider,
      'home_quick_features_v2',
      (v) => jsonEncode({
        'order': v.order,
        'enabled': v.enabled.toList(growable: false),
      }),
    );
  }

  /// 把云端值写回本地。返回 false 表示这个键不认识、或值不合法已丢弃。
  Future<bool> apply(Ref ref, String key, String value) async {
    final setting = _byKey(key);
    if (setting == null) {
      // 更老或更新的客户端推来的未知键：记一笔就走，别把整轮同步搞挂。
      AppLog.instance.record('cloud.sync', '忽略未知设置项：$key');
      return false;
    }
    final decoded = setting.decode(value);
    if (decoded == null) {
      AppLog.instance.record(
        'cloud.sync',
        '忽略非法设置值：$key=$value',
        level: AppLogLevel.info,
      );
      return false;
    }
    return _applyDecoded(ref, key, decoded);
  }

  SyncableSetting? _byKey(String key) {
    for (final setting in kSyncableSettings) {
      if (setting.key == key) return setting;
    }
    return null;
  }

  Future<bool> _applyDecoded(Ref ref, String key, String value) async {
    switch (key) {
      // ---- 音质与下载 ----
      case 'audio_quality':
        final index = int.tryParse(value);
        if (index == null) return false;
        final next = AudioQualityOption.values[(index).clamp(
          0,
          AudioQualityOption.values.length - 1,
        )];
        await ref.read(audioQualityProvider.notifier).setQuality(next);
      case 'download_quality':
        final index = int.tryParse(value);
        if (index == null) return false;
        final next = AudioQualityOption.values[(index).clamp(
          0,
          AudioQualityOption.values.length - 1,
        )];
        await ref.read(downloadQualityProvider.notifier).setQuality(next);
      case 'wifi_only_download':
        await ref.read(wifiOnlyDownloadProvider.notifier).setWifiOnly(
          value == 'true',
        );
      case 'auto_resume_playback':
        await ref.read(autoResumePlaybackProvider.notifier).setAutoResume(
          value == 'true',
        );
      case 'default_search_platform':
        await ref.read(defaultSearchPlatformProvider.notifier).setPlatform(value);
      case 'app_language':
        await ref
            .read(appLanguageProvider.notifier)
            .setLanguage(AppLanguage.parse(value));

      // ---- 外观 ----
      case 'app_accent_color':
        final argb = int.tryParse(value);
        if (argb == null) return false;
        await ref.read(accentColorProvider.notifier).setAccentColor(
          Color(argb),
        );
      case 'accent_follows_cover':
        ref.read(coverThemedAccentProvider.notifier).setEnabled(value == 'true');
      case 'glass_surface_opacity':
        final parsed = double.tryParse(value);
        if (parsed == null) return false;
        await ref.read(glassOpacityProvider.notifier).commitOpacity(parsed);
      case 'glass_surface_blur':
        final parsed = double.tryParse(value);
        if (parsed == null) return false;
        await ref.read(glassBlurProvider.notifier).commitBlur(parsed);
      case 'liquid_glass_enabled':
        ref.read(liquidGlassProvider.notifier).setEnabled(value == 'true');
      case 'player_backdrop_blur':
        final parsed = double.tryParse(value);
        if (parsed == null) return false;
        await ref.read(playerBackdropBlurProvider.notifier).commitBlur(parsed);
      case 'player_backdrop_scrim':
        final parsed = double.tryParse(value);
        if (parsed == null) return false;
        await ref
            .read(playerBackdropScrimProvider.notifier)
            .commitScrim(parsed);
      case 'player_flowing_backdrop':
        ref.read(flowingBackdropProvider.notifier).setEnabled(value == 'true');

      // ---- 播放增强 ----
      case 'replay_gain_enabled':
        ref.read(replayGainEnabledProvider.notifier).setEnabled(value == 'true');
      case 'skip_silence_enabled':
        ref.read(skipSilenceEnabledProvider.notifier).setEnabled(value == 'true');

      // ---- 歌词 ----
      case 'lock_screen_lyric_enabled':
        ref
            .read(lockScreenLyricEnabledProvider.notifier)
            .setEnabled(value == 'true');
      case 'lyric_show_translation':
        ref.read(lyricTranslationProvider.notifier).setEnabled(value == 'true');
      case 'lyric_scale':
        final parsed = double.tryParse(value);
        if (parsed == null) return false;
        ref.read(lyricScaleProvider.notifier).setScale(parsed);
      case 'lyric_align':
        final parsed = double.tryParse(value);
        if (parsed == null) return false;
        ref.read(lyricAlignProvider.notifier).setAlign(parsed);
      case 'lyric_text_align':
        final index = int.tryParse(value);
        if (index == null) return false;
        ref.read(lyricTextAlignProvider.notifier).setAlign(index);
      case 'lyric_blur':
        final parsed = double.tryParse(value);
        if (parsed == null) return false;
        ref.read(lyricBlurProvider.notifier).setBlur(parsed);
      case 'lyric_single_line_animation':
        final index = int.tryParse(value);
        if (index == null) return false;
        ref.read(lyricEntranceProvider.notifier).setAnimation(index);

      // ---- 缓存 ----
      case 'precache_recent_enabled':
        ref.read(precacheEnabledProvider.notifier).setEnabled(value == 'true');
      case 'precache_recent_count':
        final count = int.tryParse(value);
        if (count == null) return false;
        ref.read(precacheCountProvider.notifier).setCount(count);

      // ---- 结构化设置 ----
      case 'audio_enhancement_v1':
        final raw = _decodeJson(value);
        if (raw is! Map) return false;
        await ref
            .read(audioEnhancementProvider.notifier)
            .applyRemoteJson(Map<String, dynamic>.from(raw));
      case 'player_spectrum_v1':
        final raw = _decodeJson(value);
        if (raw is! Map) return false;
        await ref
            .read(playerSpectrumProvider.notifier)
            .applyRemoteJson(Map<String, dynamic>.from(raw));
      case 'leaderboard_layout_v1':
        final raw = _decodeJson(value);
        if (raw is! List) return false;
        await ref
            .read(leaderboardLayoutProvider.notifier)
            .applyRemoteLayout([
              for (final item in raw)
                if (item is Map)
                  LeaderboardLayoutItem.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
            ]);
      case 'home_quick_features_v2':
        final raw = _decodeJson(value);
        if (raw is! Map) return false;
        final order = raw['order'];
        final enabled = raw['enabled'];
        if (order is! List) return false;
        await ref
            .read(homeQuickSettingsProvider.notifier)
            .applyRemote(
              order: [for (final id in order) id.toString()],
              enabled: {
                for (final id in enabled is List ? enabled : const [])
                  id.toString(),
              },
            );
      default:
        return false;
    }
    return true;
  }

  static Object? _decodeJson(String value) {
    try {
      return jsonDecode(value);
    } catch (_) {
      return null;
    }
  }

  /// 定点后再去掉尾随零：`0.6500` → `0.65`，`1.0000` → `1`。
  ///
  /// 直接用 `toString()` 会把浮点噪声（`0.6499999999999999`）写进云端，
  /// 另一台设备读回来虽然能用，但本地会误判成「值变了」而反复回传。
  static String _encodeDouble(double value) {
    final fixed = value.toStringAsFixed(4);
    if (!fixed.contains('.')) return fixed;
    return fixed.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  static String _encodeColor(Color value) => value.toARGB32().toString();
}