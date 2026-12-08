// 从 main.dart 拆出的启动音频栈装配：音频会话、mpv 引擎、AudioService
// 初始化、中断与输出路由订阅。逻辑逐字搬移，无行为变化；启动顺序的
// 上下文见 main.dart。
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:koyze/core/audio/audio_handler.dart';
import 'package:koyze/core/audio/audio_runtime.dart';
import 'package:koyze/core/audio/audio_session_config.dart';
import 'package:koyze/core/audio/playback_engine_factory.dart';
import 'package:koyze/core/logging/app_log.dart';
import 'package:koyze/core/logging/ohos_hilog.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:koyze/startup_lifecycle.dart';

/// 装配播放栈：音频会话 → mpv 引擎 → [LxAudioHandler] → AudioService →
/// 中断 / 输出路由订阅。
///
/// 返回 [lxHandler]（供后续管线装配、桌面媒体会话与锁屏同步使用）与
/// [runtime]（缓存与设备事件的归属）。全局 [audioHandler] 也在此赋值。
Future<({LxAudioHandler lxHandler, AudioRuntime runtime})>
configurePlaybackStack({
  required ResourceDisposalTracker disposals,
  required AudioQualityOption persistedAudioQuality,
}) async {
  final session = await AudioSession.instance;
  await session.configure(musicAudioSessionConfiguration());
  AppLog.instance.record('audio.session', 'audio session configured');
  // 引擎只有 mpv 一条路：均衡器 / 交叉馈送 / 限幅 / 实时频谱全挂在
  // mpv 的滤镜链与 FFT 管线上，退回 just_audio 等于让它们集体失效，
  // 用户看到的只是「均衡器不可用」。libmpv 起不来就直接抛，由
  // `_bootstrap` 落到启动失败页并给出具体原因；不再静默降级。
  final engine = await createMpvPlaybackEngine();
  // 引擎类型只记一行：鸿蒙上没有 stdout，需额外进 hilog，才能在
  // `hdc shell hilog` 里确认 libmpv 已经加载。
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
  return (lxHandler: lxHandler, runtime: runtime);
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
