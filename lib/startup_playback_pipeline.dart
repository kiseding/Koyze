// 从 main.dart 拆出的播放缓存与 URL 解析管线：音源服务、播放缓存、
// AudioHandler、下载服务与常听预缓存的接线。逻辑逐字搬移，无行为
// 变化；启动顺序的上下文见 main.dart。
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:koyze/core/audio/audio_handler.dart';
import 'package:koyze/core/audio/audio_runtime.dart';
import 'package:koyze/core/audio/playback_cache_service.dart';
import 'package:koyze/core/storage/cache_maintenance_service.dart';
import 'package:koyze/core/storage/portable_mode.dart';
import 'package:koyze/features/download/presentation/download_provider.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/player/presentation/precache_provider.dart';
import 'package:koyze/features/search/presentation/search_provider.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:koyze/startup_lifecycle.dart';

/// 把播放缓存接进 AudioHandler 与各消费方：缓存创建 → URL 解析器
///（一次解析 → 租约缓存或已校验流）→ [LxAudioHandler.urlResolver] /
/// [LxAudioHandler.onError] → 常听预缓存钩子。
Future<void> wirePlaybackPipeline({
  required ProviderContainer container,
  required LxAudioHandler lxHandler,
  required AudioRuntime runtime,
  required ResourceDisposalTracker disposals,
  required CacheMaintenanceService cacheMaintenance,
}) async {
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
}
