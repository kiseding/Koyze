import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audio_service/audio_service.dart';
import 'dart:async';
import 'dart:io';
import 'package:koyze/app.dart';
import 'package:koyze/core/audio/audio_handler.dart';
import 'package:koyze/core/audio/audio_runtime.dart';
import 'package:koyze/core/audio/audio_session_config.dart';
import 'package:koyze/core/audio/playback_cache_service.dart';
import 'package:koyze/core/audio/playback_engine_factory.dart';
import 'package:koyze/core/logging/app_log.dart';
import 'package:koyze/core/logging/ohos_hilog.dart';
import 'package:koyze/core/monitoring/monitoring_service.dart';
import 'package:koyze/core/performance/low_memory.dart';
import 'package:koyze/core/music_source/platform/imported_platform_store.dart';
import 'package:koyze/core/storage/cache_maintenance_service.dart';
import 'package:koyze/core/storage/portable_mode.dart';
import 'package:koyze/core/widgets/artwork_disk_cache.dart';
import 'package:koyze/core/widgets/liquid_glass_filter.dart';
import 'package:koyze/core/desktop/desktop_media_channel.dart';
import 'package:koyze/core/desktop/desktop_media_session.dart';
import 'package:koyze/core/desktop/desktop_lyric_window_channel.dart';
import 'package:koyze/core/desktop/desktop_lyric_window_controller.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/custom_source/presentation/custom_source_provider.dart';
import 'package:koyze/features/local_music/presentation/local_music_provider.dart';
import 'package:koyze/features/local_music/domain/android_directory_access.dart';
import 'package:koyze/features/local_music/domain/security_scoped_directory.dart';
import 'package:koyze/features/search/presentation/search_provider.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/features/download/domain/download_task.dart';
import 'package:koyze/features/download/presentation/download_provider.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/player/presentation/precache_provider.dart';
import 'package:koyze/features/player/presentation/lock_screen_sync.dart';
import 'package:koyze/features/lyric/presentation/lyric_provider.dart';
import 'package:audio_session/audio_session.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:koyze/features/playlist/data/file_playlist_repository.dart';
import 'package:koyze/features/sync/data/sync_identity_store.dart';
import 'package:koyze/router/app_router.dart';
import 'package:koyze/startup_lifecycle.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final bootstrapStatus = ValueNotifier<StartupBootstrapState>(
    const StartupBootstrapState.loading(),
  );
  runApp(
    StartupBootstrapGate(
      status: bootstrapStatus,
      onRetry: () {
        bootstrapStatus.value = const StartupBootstrapState.loading();
        unawaited(_bootstrap(bootstrapStatus));
      },
    ),
  );
  unawaited(_bootstrap(bootstrapStatus));
}

Future<void> _bootstrap(
  ValueNotifier<StartupBootstrapState> bootstrapStatus,
) async {
  try {
    await _bootstrapUnsafe(bootstrapStatus);
  } catch (error, stackTrace) {
    AppLog.instance.record(
      'startup',
      'bootstrap setup failed: $error',
      level: AppLogLevel.error,
      stackTrace: stackTrace,
    );
    bootstrapStatus.value = StartupBootstrapState.failed(error);
  }
}

Future<void> _bootstrapUnsafe(
  ValueNotifier<StartupBootstrapState> bootstrapStatus,
) async {
  // 诊断日志不再在启动时挂上：它只在该面板被打开时记录，关闭即停。这里只装
  // 崩溃捕获与健康监测——它们的全局处理器常驻，且不依赖用户是否在看日志。
  // 启动阶段的失败会通过 StartupBootstrapState 报给界面，不靠内存日志兜底。
  try {
    await MonitoringService().initialize(MonitoringConfig.production);
  } catch (error, stackTrace) {
    AppLog.instance.record(
      'monitoring',
      'monitoring initialization failed: $error',
      level: AppLogLevel.error,
      stackTrace: stackTrace,
    );
  }
  await LowMemory.detect();
  // 液态玻璃的背景滤镜着色器：只在启动时编译一次，之后所有玻璃面共用。
  // 放在这里是为了让首帧就能用上真材质——玻璃面在启动画面之后立刻就出现，
  // 晚一步加载会看到一次「毛玻璃 → 液态玻璃」的跳变。编译失败只记日志，
  // 设置里的开关随之置灰，材质退回普通毛玻璃，不影响启动。
  await LiquidGlassShader.init();
  await PortableMode.initialize();
  final portableRoot = PortableMode.root;
  if (portableRoot != null) {
    SharedPreferencesStorePlatform.instance = PortablePreferencesStore(
      '$portableRoot${Platform.pathSeparator}config.json',
    );
    ArtworkDiskCache.configureRoot(
      '$portableRoot${Platform.pathSeparator}artwork_cache',
    );
  }
  // 创建 Riverpod Container 以在应用启动前访问 Providers
  final preferences = await SharedPreferences.getInstance();
  // 导入的平台要在任何 Provider 之前进内存：默认搜索平台、上次选中的搜索源
  // 都是同步读 id 的，晚一步就会把这些 id 当成"不认识"而回落到 QQ。
  ImportedPlatformRegistry.hydrate(
    decodeImportedPlatforms(
      preferences.getString(ImportedPlatformStore.storageKey),
    ),
  );
  // 内置平台的本地补丁同理：四个内置源构造时立刻要读，不能等 Provider 起来。
  // Establish stable anonymous identity before any later sync integration.
  await SyncIdentityStore(preferences: () async => preferences).load();
  final documents = await getApplicationDocumentsDirectory();
  final playlistRepository = FilePlaylistRepository(
    directory: () async => documents,
    preferences: preferences,
  );
  final cacheMaintenance = CacheMaintenanceService();
  final disposals = ResourceDisposalTracker();
  final container = ProviderContainer(
    overrides: [
      playlistRepositoryProvider.overrideWithValue(playlistRepository),
      resourceDisposalTrackerProvider.overrideWithValue(disposals),
      cacheMaintenanceProvider.overrideWithValue(cacheMaintenance),
    ],
  );
  final lifecycle = StartupLifecycle(container, disposals);

  final persistedAudioQuality =
      AudioQualityOption.values[(preferences.getInt('audio_quality') ??
              AudioQualityOption.high.index)
          .clamp(0, AudioQualityOption.values.length - 1)];
  container
      .read(audioQualityProvider.notifier)
      .applyCommitted(persistedAudioQuality);
  container
      .read(wifiOnlyDownloadProvider.notifier)
      .applyCommitted(preferences.getBool('wifi_only_download') ?? true);
  // 下载服务创建时只读一次下载目录（运行期再改走 switchDownloadDirectory），
  // 所以必须在建服务之前把持久化的值灌进去，否则自定义目录要等下次启动才生效。
  container
      .read(downloadDirectoryProvider.notifier)
      .applyCommitted(preferences.getString('download_directory'));

  await lifecycle
      .run(() async {
        final connectivity = Connectivity();
        void recordNetworkTransports(List<ConnectivityResult> results) {
          final transports = results.map((result) => result.name).toSet();
          final offline = transports.isEmpty || transports.contains('none');
          AppLog.instance.record(
            'network.connectivity',
            'transports=${transports.isEmpty ? 'none' : transports.join(',')}',
            level: offline ? AppLogLevel.warning : AppLogLevel.info,
          );
        }

        try {
          recordNetworkTransports(await connectivity.checkConnectivity());
          final connectivitySubscription = connectivity.onConnectivityChanged
              .listen(recordNetworkTransports);
          disposals.register(connectivitySubscription.cancel);
        } catch (error, stackTrace) {
          AppLog.instance.record(
            'network.connectivity',
            'connectivity monitoring unavailable: $error',
            level: AppLogLevel.warning,
            stackTrace: stackTrace,
          );
        }

        final session = await AudioSession.instance;
        await session.configure(musicAudioSessionConfiguration());
        AppLog.instance.record('audio.session', 'audio session configured');
        // 引擎只有 mpv 一条路：均衡器 / 交叉馈送 / 限幅 / 实时频谱全挂在
        // mpv 的滤镜链与 FFT 管线上，退回 just_audio 等于让它们集体失效，
        // 用户看到的只是「均衡器不可用」。libmpv 起不来就直接抛，由
        // `_bootstrap` 落到启动失败页并给出具体原因；不再静默降级。
        final engine = await createMpvPlaybackEngine();
        // 引擎选型只记一行：鸿蒙上出问题时要第一眼看出走的是 mpv 还是
        // just_audio，而 AppLog 只在诊断面板打开时收集，这里额外进 hilog。
        ohosLog('KoyzeMpv', 'playback engine = ${engine.runtimeType}');
        final lxHandler = LxAudioHandler(
          engine: engine,
          beginAutoNextBackgroundTask: Platform.isIOS
              ? () async {
                  const channel = MethodChannel(
                    'koyze/auto_next_background_task',
                  );
                  final token = await channel.invokeMethod<String>('begin');
                  if (token == null) return null;
                  return () => channel.invokeMethod<void>('end', token);
                }
              : null,
          prepareForPlayback: () async {
            AppLog.instance.record(
              'audio.session',
              'audio session activation requested',
            );
            final activated = await session.setActive(true);
            AppLog.instance.record(
              'audio.session',
              'audio session activation result=$activated',
              level: activated ? AppLogLevel.info : AppLogLevel.warning,
            );
            if (!activated) {
              throw StateError('Audio session activation was denied');
            }
          },
        );
        lxHandler.preferredQuality = audioQualityToken(persistedAudioQuality);
        final runtime = await initializeOwnedAudioRuntime(
          registerDisposal: disposals.register,
          disposeHandler: lxHandler.dispose,
          initialize: (_) async {},
        );
        audioHandler = await AudioService.init(
          builder: () => lxHandler,
          config: const AudioServiceConfig(
            androidNotificationChannelId: 'com.koyze.app.audio',
            androidNotificationChannelName: 'Koyze Playback',
            androidNotificationOngoing: false,
            androidStopForegroundOnPause: false,
            androidNotificationIcon: 'mipmap/ic_launcher',
            fastForwardInterval: Duration(seconds: 10),
            rewindInterval: Duration(seconds: 10),
          ),
        );
        AppLog.instance.record('audio.service', 'audio service initialized');
        // Android 13+ 需动态申请通知权限，否则后台播放通知/媒体控制不可见。
        // 放到 AudioService.init 之后，静默异步请求，不阻塞启动（iOS 无需此权限）。
        if (Platform.isAndroid) {
          unawaited(_requestNotificationPermission());
        }
        AudioProcessingState? previousProcessingState;
        bool? previousPlaying;
        int? previousQueueIndex;
        final playbackStateSubscription = lxHandler.playbackState.listen((
          state,
        ) {
          if (state.processingState == previousProcessingState &&
              state.playing == previousPlaying &&
              state.queueIndex == previousQueueIndex) {
            return;
          }
          previousProcessingState = state.processingState;
          previousPlaying = state.playing;
          previousQueueIndex = state.queueIndex;
          AppLog.instance.record(
            'audio.state',
            'processing=${state.processingState.name} playing=${state.playing} '
                'queueIndex=${state.queueIndex}',
            level:
                state.processingState == AudioProcessingState.idle &&
                    state.playing
                ? AppLogLevel.warning
                : AppLogLevel.info,
          );
        });
        disposals.register(playbackStateSubscription.cancel);
        String? previousMediaId;
        final mediaItemSubscription = lxHandler.mediaItem.listen((item) {
          if (item?.id == previousMediaId) return;
          previousMediaId = item?.id;
          AppLog.instance.record(
            'audio.media',
            item == null
                ? 'current media cleared'
                : 'current media id=${item.id}',
          );
        });
        disposals.register(mediaItemSubscription.cancel);
        runtime.attachAudioSession<AudioInterruptionEvent>(
          interruptionEvents: session.interruptionEventStream,
          noisyEvents: session.becomingNoisyEventStream,
          onInterruption: (event) async {
            final ignored = event.type == AudioInterruptionType.unknown;
            AppLog.instance.record(
              'audio.interruption',
              'type=${event.type.name} begin=${event.begin} ignored=$ignored',
              level: ignored
                  ? AppLogLevel.info
                  : (event.begin ? AppLogLevel.warning : AppLogLevel.info),
            );
            if (ignored) return;
            if (event.begin) {
              await lxHandler.beginAudioInterruption(
                duck: event.type == AudioInterruptionType.duck,
              );
            } else {
              await lxHandler.endAudioInterruption(
                mayResume:
                    event.type == AudioInterruptionType.pause ||
                    event.type == AudioInterruptionType.duck,
              );
            }
          },
          onNoisy: () {
            AppLog.instance.record(
              'audio.route',
              'audio output became noisy',
              level: AppLogLevel.warning,
            );
            return lxHandler.handleBecomingNoisy();
          },
        );
        runtime.attachAudioDeviceChanges<AudioDevicesChangedEvent>(
          deviceEvents: session.devicesChangedEventStream,
          onDeviceChanged: (event) {
            final addedOutputs = event.devicesAdded
                .where((device) => device.isOutput)
                .toList(growable: false);
            final removedOutputs = event.devicesRemoved
                .where((device) => device.isOutput)
                .toList(growable: false);
            String outputDeviceSummary(Iterable devices) {
              final summaries = devices.map(
                (device) =>
                    'id=${device.id} name=${device.name} type=${device.type}',
              );
              return summaries.isEmpty ? 'none' : summaries.join('; ');
            }

            AppLog.instance.record(
              'audio.route',
              'outputs added=[${outputDeviceSummary(addedOutputs)}] '
                  'removed=[${outputDeviceSummary(removedOutputs)}]',
              level: AppLogLevel.warning,
            );
            if (addedOutputs.isEmpty && removedOutputs.isEmpty) {
              AppLog.instance.record(
                'audio.route',
                'device change ignored because no audio output changed',
              );
              return Future<void>.value();
            }
            return lxHandler.handleAudioOutputRouteChanged();
          },
        );

        // 3. 初始化自定义音源
        await container.read(customSourceServiceProvider).init();

        // 3.5 初始化歌单持久化
        await container.read(playlistServiceProvider).init();

        // 3.58 iOS：先把用户授权过的 security-scoped 目录重新激活，再让下载
        // 服务去读自定义下载目录。
        //
        // 顺序是关键。用户可以在「设置 → 下载目录」里选 iOS「文件」App 里的
        // 目录（路径形如 .../AppGroup/[uuid]/File Provider Storage/Music/）。
        // 那种目录只有拿到 security-scoped 授权才可读写，而授权要在每次进程
        // 启动时从 bookmark 恢复。恢复动作原来只藏在
        // LocalMusicLibrary.init() 里（3.55），比下载服务（3.6）还晚——于是
        // 下载服务一上来就 `create()` / `list()` 一个还没授权的目录，直接
        // PathAccessException 把整个启动流程打断。
        //
        // 幂等：原生侧的 restore() 对已经激活的目录直接跳过，不会再
        // startAccessing 一次（iOS 的访问计数成对，多 start 就多欠一次
        // stop）。恢复失败也不抛，只返回能恢复的那些路径；真不可用的目录
        // 由下载服务自己降级到默认目录。
        await SecurityScopedDirectory.restore();

        // 3.6 初始化下载服务持久化（downloadDirectory 需在 init 后可用）
        await container.read(downloadServiceProvider).init();

        // 3.55 初始化本地音乐索引（启动时校验并清理失效文件），
        // 并默认纳入下载目录，下载完成后自动刷新本地歌单。
        final localMusicInit = container
            .read(localMusicInitProvider)
            .catchError((Object e) {
              debugPrint('[startup] 本地音乐索引初始化失败: $e');
            });
        unawaited(
          localMusicInit.then((_) async {
            try {
              final downloadService = container.read(downloadServiceProvider);
              final downloadDir = downloadService.downloadDirectory;
              final library = await container.read(
                localMusicLibraryProvider.future,
              );
              await library.init();
              if (downloadDir != null && downloadDir.isNotEmpty) {
                await library.setDownloadDirectory(downloadDir);
                for (final task in downloadService.tasks.where(
                  (task) =>
                      task.status == DownloadStatus.completed &&
                      task.savePath?.isNotEmpty == true,
                )) {
                  await library.upsertDownloadedSong(
                    path: task.savePath!,
                    title: task.name,
                    artist: task.singer,
                    album: task.album ?? '',
                    source: task.source ?? '',
                    platform: task.platform ?? task.source ?? '',
                    songmid: task.songmid,
                    hash: task.hash,
                    artwork: task.artwork,
                    duration: task.duration,
                  );
                }
              }
              final importedAudio =
                  await AndroidDirectoryAccess.pendingImportedAudio();
              if (importedAudio != null) {
                await library.upsertAndroidImportedAudio(importedAudio);
                AppLog.instance.record(
                  'local_music.external_import',
                  'file=${importedAudio['fileName']} uri=${importedAudio['contentUri']}',
                );
              }
              // Always refresh the visible local playlist from the local index.
              // Plain scanned folders can receive scrape/tag fixes without the
              // download directory path being configured.
              await container
                  .read(playlistServiceProvider)
                  .replaceLocalSongs(library.songs);
              final completion = downloadService.tasksStream.listen((
                tasks,
              ) async {
                if (!tasks.any(
                  (task) => task.status == DownloadStatus.completed,
                )) {
                  return;
                }
                try {
                  final library = await container.read(
                    localMusicLibraryProvider.future,
                  );
                  await library.rescanDownloadDirectory();
                  for (final task in tasks) {
                    final savePath = task.savePath;
                    if (task.status != DownloadStatus.completed ||
                        savePath == null ||
                        savePath.isEmpty) {
                      continue;
                    }
                    await library.upsertDownloadedSong(
                      path: savePath,
                      title: task.name,
                      artist: task.singer,
                      album: task.album ?? '',
                      source: task.source ?? '',
                      platform: task.platform ?? task.source ?? '',
                      songmid: task.songmid,
                      hash: task.hash,
                      artwork: task.artwork,
                      duration: task.duration,
                    );
                  }
                  // 下载文件可能不含内嵌封面：把任务记录里的在线封面关联到索引。
                  final pathToArtwork = <String, String>{};
                  for (final task in tasks) {
                    final savePath = task.savePath;
                    final artwork = task.artwork;
                    if (savePath != null &&
                        savePath.isNotEmpty &&
                        artwork != null &&
                        artwork.isNotEmpty) {
                      pathToArtwork[savePath] = artwork;
                    }
                  }
                  await library.applyDownloadArtwork(pathToArtwork);
                  await container
                      .read(playlistServiceProvider)
                      .replaceLocalSongs(library.songs);
                } catch (error) {
                  debugPrint('[startup] 下载完成刷新本地歌单失败: $error');
                }
              });
              disposals.register(completion.cancel);
            } catch (error) {
              debugPrint('[startup] 关联下载目录失败: $error');
            }
          }),
        );

        // 4. 关键：连接 AudioHandler 和 MusicSourceService + 播放缓存
        final playbackCache = PlaybackCacheService(
          cacheRootOverride: PortableMode.root == null
              ? null
              : '${PortableMode.root!}${Platform.pathSeparator}playback_cache',
        );
        runtime.ownCache(playbackCache.dispose);
        await playbackCache.init();
        container.read(downloadServiceProvider).setPlaybackCache(playbackCache);
        disposals.register(
          cacheMaintenance.attachPlaybackCache(playbackCache.clear),
        );

        {
          sourceService() => container.read(musicSourceServiceProvider);

          final playbackResolver = PlaybackUrlResolver<MusicItem>(
            resolvePlayableUrl: (music, {required preferredQuality}) {
              return sourceService().resolvePlayableUrl(
                music,
                preferredQuality: preferredQuality,
                allowCrossPlatformFallback: false,
                allowQualityFallback: false,
              );
            },
            resolvePlayableUrlWithCancel:
                (music, {required preferredQuality, cancelToken}) {
                  return sourceService().resolvePlayableUrl(
                    music,
                    preferredQuality: preferredQuality,
                    cancelToken: cancelToken,
                    allowCrossPlatformFallback: false,
                    allowQualityFallback: false,
                  );
                },
            fallbackPlatformsProvider: () => sourceService().fallbackPlatforms,
            matchFallbackTrack: (music, platform, cancelToken) =>
                sourceService().matchPlaybackFallback(
                  music,
                  platform,
                  cancelToken,
                ),
            resolveFallbackPlayableUrl:
                (music, {required platform, required preferredQuality}) {
                  return sourceService().resolvePlayableUrl(
                    music.copyWith(source: platform, platform: platform),
                    allowSamePlatformRefresh: false,
                    preferredQuality: preferredQuality,
                    allowCrossPlatformFallback: false,
                    allowQualityFallback: false,
                  );
                },
            resolveFallbackPlayableUrlWithCancel:
                (
                  music, {
                  required platform,
                  required preferredQuality,
                  cancelToken,
                }) {
                  return sourceService().resolvePlayableUrl(
                    music.copyWith(source: platform, platform: platform),
                    allowSamePlatformRefresh: false,
                    preferredQuality: preferredQuality,
                    cancelToken: cancelToken,
                    allowCrossPlatformFallback: false,
                    allowQualityFallback: false,
                  );
                },
            acquireOrDownload: playbackCache.acquireOrDownloadForResolution,
            acquireOrDownloadWithHeaders:
                ({
                  required remoteUrl,
                  required platform,
                  required songId,
                  required quality,
                  required headers,
                  fromCustomSource = false,
                  trustedNetwork = false,
                }) => playbackCache.acquireOrDownloadForResolution(
                  remoteUrl: remoteUrl,
                  platform: platform,
                  songId: songId,
                  quality: quality,
                  fromCustomSource: fromCustomSource,
                  trustedNetwork: trustedNetwork,
                  headers: headers,
                ),
            acquireCustomOrDownload:
                ({
                  required remoteUrl,
                  required platform,
                  required songId,
                  required quality,
                }) => playbackCache.acquireOrDownloadForResolution(
                  remoteUrl: remoteUrl,
                  platform: platform,
                  songId: songId,
                  quality: quality,
                  fromCustomSource: true,
                ),
            validateStream: playbackCache.validateStream,
            validateStreamWithHeaders:
                ({
                  required remoteUrl,
                  required platform,
                  required quality,
                  required headers,
                  fromCustomSource = false,
                  trustedNetwork = false,
                }) => playbackCache.validateStream(
                  remoteUrl: remoteUrl,
                  platform: platform,
                  quality: quality,
                  fromCustomSource: fromCustomSource,
                  trustedNetwork: trustedNetwork,
                  headers: headers,
                ),
            validateCustomStream:
                ({required remoteUrl, required platform, required quality}) =>
                    playbackCache.validateStream(
                      remoteUrl: remoteUrl,
                      platform: platform,
                      quality: quality,
                      fromCustomSource: true,
                    ),
            validateCustomStreamWithHeaders:
                ({
                  required remoteUrl,
                  required platform,
                  required quality,
                  required headers,
                  fromCustomSource = true,
                  trustedNetwork = false,
                }) => playbackCache.validateStream(
                  remoteUrl: remoteUrl,
                  platform: platform,
                  quality: quality,
                  fromCustomSource: fromCustomSource,
                  trustedNetwork: trustedNetwork,
                  headers: headers,
                ),
            cancelCacheKey: playbackCache.cancelKey,
            songIdFor: (music) {
              if (music.songmid?.isNotEmpty == true) return music.songmid!;
              if (music.hash?.isNotEmpty == true) return music.hash!;
              return music.id;
            },
            platformFor: (music) =>
                music.platform.isNotEmpty ? music.platform : music.source,
          );
          lxHandler.attachPlaybackCache(
            classifyExisting: playbackCache.classifyExisting,
            acquireExisting: playbackCache.acquireExisting,
            cancelCacheKey: playbackCache.cancelKey,
            cancelAllTrackedCacheWork: playbackResolver.cancelAllTracked,
            discardCacheKey: playbackCache.invalidate,
          );

          // 设置 URL 解析器：音质一次解析 → 租约缓存或已校验流式 HTTPS
          lxHandler.urlResolver = (mediaId, [extras]) async {
            debugPrint('[urlResolver] 开始解析: mediaId=$mediaId');
            // 优先用调用方传入的 extras（预加载下一首时 mediaItem 仍是当前曲）
            final Map<String, dynamic>? rawExtras =
                extras ??
                (lxHandler.mediaItem.value?.id == mediaId
                    ? lxHandler.mediaItem.value?.extras
                    : null) ??
                () {
                  // 仅按 id 从队列查找，禁止回落到“当前曲”extras（会播错歌）
                  if (audioHandler is LxAudioHandler) {
                    for (final m
                        in (audioHandler as LxAudioHandler).queueItems) {
                      if (m.id == mediaId && m.extras != null) {
                        return Map<String, dynamic>.from(m.extras!);
                      }
                    }
                  }
                  return null;
                }();
            if (rawExtras != null) {
              final musicItem = MusicItem.fromJson(
                Map<String, dynamic>.from(rawExtras),
              );
              // 本地文件不应进入网络音源解析链；Windows 尤其会因盘符
              // 路径被当成远程歌曲而解析失败。
              final localPath = musicItem.meta?['filePath']?.toString();
              final contentUri = musicItem.meta?['contentUri']?.toString();
              final localUrl =
                  musicItem.url ??
                  ((contentUri != null && contentUri.isNotEmpty)
                      ? contentUri
                      : (localPath != null && localPath.isNotEmpty
                            ? Uri.file(localPath).toString()
                            : null));
              if ((musicItem.source == 'local' ||
                      musicItem.meta?['local'] == true) &&
                  localUrl != null &&
                  localUrl.isNotEmpty) {
                final localUri = Uri.tryParse(localUrl);
                final localFile = localUri?.scheme == 'file'
                    ? File(localUri!.toFilePath())
                    : null;
                debugPrint(
                  '[urlResolver] local playback url=$localUrl path=${localFile?.path} '
                  'exists=${localFile?.existsSync()} contentUri=${localUri?.scheme == 'content'}',
                );
                return localUrl;
              }
              debugPrint(
                '[urlResolver] 歌曲信息: platform=${musicItem.platform}, source=${musicItem.source}, songmid=${musicItem.songmid}',
              );
              final qualityOption = container.read(audioQualityProvider);
              const qualityMap = {
                AudioQualityOption.low: '128k',
                AudioQualityOption.high: '320k',
                AudioQualityOption.lossless: 'flac',
                AudioQualityOption.lossless24: 'flac24bit',
                AudioQualityOption.hires: 'hires',
              };
              // extras 可携带强制音质（改设置后 re-resolve）；否则读全局设置
              final forced = rawExtras['requestedQuality']?.toString();
              final requested = (forced != null && forced.isNotEmpty)
                  ? forced
                  : (qualityMap[qualityOption] ?? '320k');
              if (audioHandler is LxAudioHandler) {
                (audioHandler as LxAudioHandler).preferredQuality = requested;
              }
              final resolutionGeneration = rawExtras['_playbackGeneration'];
              final preloadRequestToken = rawExtras['_preloadRequestToken'];
              final resolutionCancelToken =
                  rawExtras['_playbackResolutionCancelToken'];
              final resolution = await playbackResolver.resolve(
                musicItem,
                preferredQuality: requested,
                exclusive: resolutionGeneration is int,
                cancelToken: resolutionCancelToken is CancelToken
                    ? resolutionCancelToken
                    : null,
                // 缓存下载阶段单独计时：整首落盘可能要几十秒到几分钟，
                // 不能和「音源多久给出地址」共用一个预算。
                onCacheDownloadStarted: () {
                  final notify = rawExtras['_playbackCacheDownloadStarted'];
                  if (notify is void Function()) notify();
                },
              );
              if (resolution == null) {
                debugPrint('[urlResolver] 源未返回可播地址(q=$requested)');
                if (!container
                    .read(musicSourceServiceProvider)
                    .hasEnabledCustomSource) {
                  lxHandler.onError?.call('未启用任何音源，请先在「设置 → 高级 → 自定义源」导入并启用音源');
                }
                return null;
              }
              if (resolutionGeneration is int) {
                final accepted = lxHandler.acceptResolvedPlayback(
                  mediaId: mediaId,
                  generation: resolutionGeneration,
                  resolution: resolution,
                );
                if (!accepted) return null;
              } else if (preloadRequestToken is int) {
                final accepted = lxHandler.acceptPreloadedPlayback(
                  mediaId: mediaId,
                  requestToken: preloadRequestToken,
                  resolution: resolution,
                );
                if (!accepted) return null;
              } else {
                // Resolutions without handler authority retain no playback lease.
                await resolution.leaseOrNull?.release();
              }
              return resolution.playableUrl;
            }
            debugPrint(
              '[urlResolver] 无法获取歌曲信息: mediaId=$mediaId hasExtras=${rawExtras != null}',
            );
            return null;
          };

          // 设置错误消息回调
          lxHandler.onError = (message) {
            container.read(playerMessageProvider.notifier).state = message;
          };

          // 常听预缓存要复用同一条解析链（音源服务 + 播放缓存都在这里装配），
          // 所以把解析器接进 provider 侧的可写钩子。租约用完即释放：预取的
          // 目的是把文件留在缓存目录里，而不是长期占住它。
          container.read(playbackPrewarmProvider).wire((
            song, {
            required quality,
          }) async {
            final resolution = await playbackResolver.resolve(
              song,
              preferredQuality: quality,
            );
            await resolution?.leaseOrNull?.release();
            return resolution?.playableUrl;
          });
        }

        // 恢复上次播放会话：默认只加载队列并暂停，自动恢复由设置控制。
        // 异步执行，不阻塞 runApp：否则音源不可用时 URL 解析会卡住首帧
        // 渲染，造成启动白屏。
        unawaited(
          restorePlaybackSession(
            container: container,
            autoplay: preferences.getBool('auto_resume_playback') ?? false,
          ).catchError((Object e) {
            debugPrint('[startup] 恢复播放会话失败: $e');
          }),
        );

        // 桌面端系统媒体面板（Windows SMTC / Linux MPRIS）。要排在播放会话
        // 恢复之前：恢复出来的队列会立刻触发一次元数据推送，面板一打开就是
        // 正确的那首歌，而不是空白。
        if (DesktopMediaSession.supported) {
          final mediaSession = DesktopMediaSession(
            source: AudioHandlerMediaSource(lxHandler),
            channel: MethodChannelDesktopMediaChannel(),
          );
          disposals.register(mediaSession.dispose);
          unawaited(mediaSession.init());

          container.read(currentLyricLoadProvider);
          final lyricController = DesktopLyricWindowController(
            channel: MethodChannelDesktopLyricWindowChannel(),
            storage: () => StorageService.instance,
            lyrics: () => container.read(currentLyricLoadProvider).lyrics,
            position: () => container.read(playerPositionProvider),
            onEnabledChanged: (enabled) async {
              container
                  .read(desktopLyricEnabledProvider.notifier)
                  .setEnabled(enabled);
            },
            onFontSizeChanged: (fontSize) async {
              container
                  .read(desktopLyricFontSizeProvider.notifier)
                  .setFontSize(fontSize);
            },
          );
          final lyricEnabledSubscription = container.listen<bool>(
            desktopLyricEnabledProvider,
            (_, next) => unawaited(lyricController.setEnabled(next)),
          );
          final lyricLockSubscription = container.listen<bool>(
            desktopLyricLockedProvider,
            (_, next) => unawaited(
              lyricController.updateStyle(
                locked: next,
                fontSize: container.read(desktopLyricFontSizeProvider),
              ),
            ),
          );
          final lyricFontSizeSubscription = container.listen<int>(
            desktopLyricFontSizeProvider,
            (_, next) => unawaited(
              lyricController.updateStyle(
                locked: container.read(desktopLyricLockedProvider),
                fontSize: next,
              ),
            ),
          );
          final lyricDataSubscription = container.listen<LyricLoadState>(
            currentLyricLoadProvider,
            (_, __) => unawaited(lyricController.refresh()),
          );
          disposals.register(() async {
            lyricEnabledSubscription.close();
            lyricLockSubscription.close();
            lyricFontSizeSubscription.close();
            lyricDataSubscription.close();
            await lyricController.dispose();
          });
          unawaited(
            lyricController.init(
              enabled: preferences.getBool('desktop_lyric_enabled') ?? false,
              locked: preferences.getBool('desktop_lyric_locked') ?? false,
              fontSize: preferences.getInt('desktop_lyric_font_size') ?? 28,
            ),
          );
        }

        if (Platform.isIOS) {
          final lockScreenSync = LockScreenSyncService(
            lxHandler,
            currentLyricLine: () {
              // 与「锁屏歌词」开关保持同一条规则，否则关掉开关后小组件仍在
              // 显示歌词，用户会以为设置没生效。
              if (!container.read(lockScreenLyricEnabledProvider)) return '';
              final lyrics = container.read(currentLyricLoadProvider).lyrics;
              return lyrics.getCurrentLine(lxHandler.engine.position)?.text ??
                  '';
            },
          );
          disposals.register(lockScreenSync.dispose);
          unawaited(lockScreenSync.init());

          // 小组件点击深链：冷启动与热启动。
          var widgetRoutingActive = true;
          unawaited(
            HomeWidget.initiallyLaunchedFromHomeWidget().then((uri) {
              if (widgetRoutingActive) routeWidgetLaunch(uri);
            }),
          );
          final widgetClickSubscription = HomeWidget.widgetClicked.listen((
            uri,
          ) {
            if (widgetRoutingActive) routeWidgetLaunch(uri);
          });
          disposals.register(() async {
            widgetRoutingActive = false;
            await widgetClickSubscription.cancel();
          });
        }

        bootstrapStatus.value = StartupBootstrapState.ready(
          OwnedProviderScope(lifecycle: lifecycle, child: const LxMusicApp()),
        );
      })
      .catchError((Object error, StackTrace stackTrace) {
        AppLog.instance.record(
          'startup',
          'bootstrap failed: $error',
          level: AppLogLevel.error,
          stackTrace: stackTrace,
        );
        bootstrapStatus.value = StartupBootstrapState.failed(error);
      });
}

/// Android 13+ 动态申请通知权限（后台播放通知/媒体控制可见所需）。
Future<void> _requestNotificationPermission() async {
  try {
    await Permission.notification.request();
  } catch (error) {
    AppLog.instance.record(
      'android.notification',
      'notification permission request failed: $error',
      level: AppLogLevel.warning,
    );
  }
}
