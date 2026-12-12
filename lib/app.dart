import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:koyze/core/performance/low_memory.dart';
import 'package:koyze/core/theme/app_theme.dart';
import 'package:koyze/core/theme/cover_palette_provider.dart';
import 'package:koyze/core/theme/glass_config.dart';
import 'package:koyze/core/theme/system_bars.dart';

import 'package:koyze/core/widgets/app_notification.dart';
import 'package:koyze/core/widgets/compact_high_resolution_scale.dart';
import 'package:koyze/router/app_router.dart';
import 'package:koyze/features/car_mode/presentation/car_mode_provider.dart';
import 'package:koyze/features/settings/presentation/force_landscape_binding.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:koyze/features/player/platform/android_floating_player.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/player/presentation/precache_provider.dart';
import 'package:koyze/features/lyric/presentation/lock_screen_lyric.dart';
import 'package:koyze/features/stats/presentation/play_history_provider.dart';
import 'package:koyze/core/windows/windows_caption_bar.dart';
import 'package:koyze/core/windows/windows_close_handler.dart';
import 'package:koyze/features/sync/presentation/cloud_sync_provider.dart';
import 'package:koyze/features/sync/presentation/sync_phase1_provider.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/features/custom_source/presentation/custom_source_provider.dart';
import 'package:koyze/features/home/presentation/independent_side_rail.dart';
import 'package:koyze/features/sync/presentation/startup_cloud_login_prompt.dart';
import 'package:koyze/features/ai/presentation/ai_schedule_provider.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';

class PlayerMessageListener extends ConsumerStatefulWidget {
  const PlayerMessageListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PlayerMessageListener> createState() =>
      _PlayerMessageListenerState();
}

class _PlayerMessageListenerState extends ConsumerState<PlayerMessageListener> {
  @override
  void initState() {
    super.initState();
    ref.listenManual<String?>(
      playerMessageProvider,
      (previous, next) => _deliver(next),
    );
    // 首帧之后再处理已经存在的消息。`fireImmediately: true` 会在 initState
    // 里同步把 provider 写回 null，树被锁定时会触发"build 期间修改
    // provider"的断言——整棵树重建（横竖屏切换、主题切换）时必现。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _deliver(ref.read(playerMessageProvider));
    });
  }

  void _deliver(String? next) {
    if (next == null) return;
    final delivered = showAppNotification(
      next,
      type: AppNotificationType.error,
    );
    if (delivered && ref.read(playerMessageProvider) == next) {
      ref.read(playerMessageProvider.notifier).state = null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class LxMusicApp extends ConsumerWidget {
  const LxMusicApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final manualAccent = ref.watch(accentColorProvider);
    // 跟随封面时用取色结果替换强调色；取不到（封面缺失/纯黑白/加载中）就
    // 退回手选色，界面不会出现一段时间没有主题色的空档。
    final followCover = ref.watch(coverThemedAccentProvider);
    final coverPalette = followCover
        ? ref.watch(coverPaletteProvider).valueOrNull
        : null;
    final accentColor = coverPalette?.accent ?? manualAccent;
    final language = ref.watch(appLanguageProvider);
    final forceLandscape = ref.watch(landscapeShellProvider);
    final landscapeScale = ref.watch(landscapeScaleProvider);
    final simplifyEffects = ref.watch(simplifyEffectsProvider);
    LowMemory.active = simplifyEffects;
    GlassEffectConfig.applyPerformanceMode(reduceEffects: simplifyEffects);
    // 合理限制解码图片内存上限，防止高分辨率封面长期占用显存导致手机发热和 OOM。
    final targetImageCacheBytes = simplifyEffects
        ? 30 * 1024 * 1024
        : 60 * 1024 * 1024;
    if (PaintingBinding.instance.imageCache.maximumSizeBytes !=
        targetImageCacheBytes) {
      PaintingBinding.instance.imageCache.maximumSizeBytes =
          targetImageCacheBytes;
    }
    // 界面材质的统一不透明度：玻璃面只剩透明度，这一档在根节点写进静态配置，
    // 之后所有 GlassSurface / LiquidGlassSurface 取值时都会乘上它。
    GlassEffectConfig.setSurfaceOpacity(ref.watch(glassOpacityProvider));
    // 「虚化」同理：0 为出厂档（不采样背后），往上才逐级打开毛玻璃。
    GlassEffectConfig.setSurfaceBlur(ref.watch(glassBlurProvider));
    // 液态玻璃：玻璃面的成形方式（折射着色器 / 模拟材质），同样写进静态配置，
    // 已建好的玻璃面靠 liquidGlassListenable 当帧换材质。
    GlassEffectConfig.setLiquidGlass(ref.watch(liquidGlassProvider));
    ref.watch(playbackSessionRecorderProvider);
    ref.watch(playbackVolumeBindingProvider);
    ref.watch(playbackSpeedBindingProvider);
    ref.watch(playbackTuningBindingProvider);
    ref.watch(replayGainBindingProvider);
    ref.watch(audioEnhancementBindingProvider);
    ref.watch(queueArtworkWarmerProvider);
    ref.watch(recentPlayRecorderProvider);
    ref.watch(playHistoryRecorderProvider);
    ref.watch(lockScreenLyricProvider);
    ref.watch(precacheRunnerProvider);
    ref.watch(ratingServiceProvider);
    // Attach every local sync target before the first Pull can run. Without
    // this, settings may sync while playlist/history/source events arrive
    // before their lazy providers are initialized.
    ref.watch(playlistServiceProvider);
    ref.watch(customSourceServiceProvider);
    // AI 定时任务的到点检查：只在真的有启用中的任务时才开轮询，
    // 所以这里 watch 一直是常驻的，成本就是一次 provider 读取。
    ref.watch(aiScheduleRunnerProvider);

    return MaterialApp.router(
      title: 'Koyze',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(seedColor: accentColor),
      darkTheme: AppTheme.darkTheme(seedColor: accentColor),
      themeMode: themeMode,
      locale: language.materialLocale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      localeResolutionCallback: (locale, supported) {
        if (locale == null) return const Locale('zh');
        for (final item in supported) {
          if (item.languageCode == locale.languageCode) return item;
        }
        return const Locale('zh');
      },
      themeAnimationDuration: LowMemory.active
          ? Duration.zero
          : const Duration(milliseconds: 300),
      themeAnimationCurve: Curves.easeOutCubic,
      routerConfig: appRouter,
      builder: (context, child) {
        // 系统栏图标配色必须包在**所有页面之外**：Flutter 每帧按状态栏
        // 位置的图层内容决定图标颜色，根页面没有 AppBar 就一个
        // AnnotatedRegion 都没有，引擎会停在默认的亮色图标上——浅色主题
        // 白底白字就是这么来的。这里给整棵树一个兜底，页面自己的 AppBar
        // region 在更上层，仍然优先。
        final framed = KoyzeSystemBars(
          child: CompactHighResolutionFrame(
            forceLandscape: forceLandscape,
            landscapeScale: landscapeScale,
            child: WindowsCaptionFrame(
              child: IndependentSideRail(
                child: WindowsCloseHandler(
                  navigatorKey: rootNavigatorKey,
                  child: CloudSyncHost(
                    child: AppNotificationHost(
                      child: PlayerMessageListener(
                        child: AndroidFloatingPlayerHost(
                          child: ForceLandscapeBinding(
                            child: StartupCloudLoginPrompt(
                              child: child ?? const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        if (!LowMemory.active) return framed;
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: framed,
        );
      },
    );
  }
}

class CloudSyncHost extends ConsumerStatefulWidget {
  const CloudSyncHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CloudSyncHost> createState() => _CloudSyncHostState();
}

class _CloudSyncHostState extends ConsumerState<CloudSyncHost>
    with WidgetsBindingObserver {
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _appForeground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.read(cloudSyncProvider);
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      // 回网时若在前台才触发补偿检查；后台收到网络事件不拉起同步。
      if (_appForeground &&
          results.any((result) => result != ConnectivityResult.none)) {
        ref.read(cloudSyncProvider.notifier).resumed();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appForeground = state == AppLifecycleState.resumed;
    final backgrounded =
        state == AppLifecycleState.paused || state == AppLifecycleState.hidden;
    ref.read(playerPositionProvider.notifier).setAppBackgrounded(backgrounded);
    final sync = ref.read(cloudSyncProvider.notifier);
    if (state == AppLifecycleState.resumed) {
      sync.resumed();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      sync.paused();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
