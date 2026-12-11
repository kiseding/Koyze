import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/motion/motion_tokens.dart';
import '../../../core/performance/low_memory.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/glass_config.dart';
import '../../../core/widgets/artwork_image.dart';

/// 预模糊后的低分辨率背景贴图 LRU 缓存。
///
/// 每首封面在每个模糊档位下仅离屏卷积一次生成 128×128 的 [ui.Image]，展示时直接
/// 用 [RawImage] 交由 GPU 双线性放大。相比原先在 Impeller 上每帧 60–120fps
/// 重算整屏 `ImageFiltered(sigma: 51)`，GPU 负载几乎归零。
class _PreblurredBackdropCache {
  static const int _maxEntries = 6;
  static final LinkedHashMap<String, ui.Image> _entries =
      LinkedHashMap<String, ui.Image>();

  static String keyFor(String url, double blur) => '$url@${(blur * 2).round()}';

  static ui.Image? acquire(String key) {
    final existing = _entries.remove(key);
    if (existing == null) return null;
    _entries[key] = existing;
    return existing.clone();
  }

  static void put(String key, ui.Image image) {
    final old = _entries.remove(key);
    old?.dispose();
    _entries[key] = image.clone();
    while (_entries.length > _maxEntries) {
      final oldestKey = _entries.keys.first;
      _entries.remove(oldestKey)?.dispose();
    }
  }
}

/// 一张封面铺满整块区域并虚化，不含底色与遮罩。
///
/// 播放页的背景切换要在两张封面之间交叉淡入，所以虚化必须能单独拿出
/// 一层来用；遮罩与底色由调用方叠加一次，两张叠在一起时才不会压两遍。
///
/// [flowing] 打开后做极慢的漂移（缩放 + 微旋转 + 平移）。虚化结果已按
/// `(artwork, blur)` 离屏烘焙成 128×128 缓存贴图，漂移时只变换一张极小
/// 纹理且限频到 ~20fps（26 秒周期下每步位移 < 0.04px，肉眼完全连续），
/// 在后台、省电模式或简化特效下自动停表。
class PlayerBackdropArtwork extends StatefulWidget {
  const PlayerBackdropArtwork({
    super.key,
    required this.artwork,
    required this.blur,
    this.flowing = false,
  });

  final String? artwork;

  /// 已经换算过的生效 sigma（含性能模式缩放）。0 表示不虚化。
  final double blur;

  /// 是否缓慢漂移。
  final bool flowing;

  @override
  State<PlayerBackdropArtwork> createState() => _PlayerBackdropArtworkState();
}

class _PlayerBackdropArtworkState extends State<PlayerBackdropArtwork>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const int _bakedSize = 128;
  static const int _minFrameIntervalUs = 50000; // ~20fps for 26s ultra-slow drift

  AnimationController? _controller;
  final ValueNotifier<double> _phase = ValueNotifier<double>(0.5);
  int _lastTickUs = 0;
  bool _appResumed = true;
  bool _reduceMotion = false;

  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  ui.Image? _bakedImage;
  String? _bakedKey;
  int _bakeGeneration = 0;
  bool _bakeFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleBake();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = LowMemory.active || reduceMotion(context);
    _syncController();
  }

  @override
  void didUpdateWidget(PlayerBackdropArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artwork != widget.artwork ||
        (oldWidget.blur * 2).round() != (widget.blur * 2).round()) {
      _scheduleBake();
    }
    if (oldWidget.flowing != widget.flowing) {
      _syncController();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncController();
  }

  bool get _shouldAnimate =>
      widget.flowing && _appResumed && !_reduceMotion && !LowMemory.active;

  void _syncController() {
    if (!_shouldAnimate) {
      _controller?.stop();
      return;
    }
    _controller ??= AnimationController(
      vsync: this,
      // 慢到看不出"在动"，只在过一会儿回来时发现构图变了。
      duration: const Duration(seconds: 26),
      value: _phase.value,
    )..addListener(_onControllerTick);
    if (!_controller!.isAnimating) {
      _lastTickUs = 0;
      _controller!.repeat(reverse: true);
    }
  }

  void _onControllerTick() {
    final controller = _controller;
    if (controller == null) return;
    final nowUs = DateTime.now().microsecondsSinceEpoch;
    if (_lastTickUs != 0 && nowUs - _lastTickUs < _minFrameIntervalUs) {
      return;
    }
    _lastTickUs = nowUs;
    final next = Curves.easeInOut.transform(controller.value);
    if ((_phase.value - next).abs() > 0.0004) {
      _phase.value = next;
    }
  }

  void _disposeStream() {
    if (_imageStream != null && _imageListener != null) {
      _imageStream!.removeListener(_imageListener!);
    }
    _imageStream = null;
    _imageListener = null;
  }

  void _replaceBakedImage(ui.Image? next, String? key) {
    final previous = _bakedImage;
    _bakedImage = next;
    _bakedKey = key;
    if (previous != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        previous.dispose();
      });
    }
  }

  void _scheduleBake() {
    _disposeStream();
    _bakeGeneration++;
    _bakeFailed = false;
    final url = widget.artwork;
    final blur = widget.blur;
    if (url == null || url.isEmpty || blur <= 0) {
      if (_bakedImage != null) {
        _replaceBakedImage(null, null);
      }
      return;
    }
    final key = _PreblurredBackdropCache.keyFor(url, blur);
    if (_bakedKey == key && _bakedImage != null) return;

    final cached = _PreblurredBackdropCache.acquire(key);
    if (cached != null) {
      _replaceBakedImage(cached, key);
      if (mounted) setState(() {});
      return;
    }

    final gen = _bakeGeneration;
    final provider = ResizeImage.resizeIfNeeded(
      160,
      null,
      ArtworkNetworkImage(url),
    );
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        if (gen != _bakeGeneration || !mounted) {
          info.dispose();
          return;
        }
        _disposeStream();
        unawaited(_bakeFromImage(info, key, blur, gen));
      },
      onError: (_, _) {
        if (gen != _bakeGeneration || !mounted) return;
        _disposeStream();
      },
    );
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
  }

  Future<void> _bakeFromImage(
    ImageInfo info,
    String key,
    double blur,
    int gen,
  ) async {
    try {
      final src = info.image;
      final srcSize = Size(src.width.toDouble(), src.height.toDouble());
      const dstSize = Size(_bakedSize * 1.0, _bakedSize * 1.0);
      final fitted = applyBoxFit(BoxFit.cover, srcSize, dstSize);
      final inputSubrect = Alignment.center.inscribe(
        fitted.source,
        Offset.zero & srcSize,
      );
      final outputSubrect = Alignment.center.inscribe(
        fitted.destination,
        Offset.zero & dstSize,
      );
      // 将屏幕空间的模糊半径等比折算到 128px 烘焙纹理空间，GPU 双线性放大后
      // 柔和度与全屏 sigma 一致，但只算一次。
      final scaledSigma = (blur * (_bakedSize / 420.0)).clamp(0.5, 24.0);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final paint = Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = AppGlass.liquidFilter(
          blur: scaledSigma,
          saturation: 1.45,
        );
      canvas.drawImageRect(src, inputSubrect, outputSubrect, paint);
      final picture = recorder.endRecording();
      final baked = await picture.toImage(_bakedSize, _bakedSize);
      picture.dispose();
      info.dispose();

      _PreblurredBackdropCache.put(key, baked);
      if (gen != _bakeGeneration || !mounted) {
        baked.dispose();
        return;
      }
      setState(() {
        _replaceBakedImage(baked, key);
      });
    } catch (_) {
      info.dispose();
      if (gen != _bakeGeneration || !mounted) return;
      setState(() {
        _bakeFailed = true;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeStream();
    _bakedImage?.dispose();
    _bakedImage = null;
    _controller?.dispose();
    _phase.dispose();
    super.dispose();
  }

  Widget _transformed(Widget child, double t) => Transform.translate(
    offset: Offset((t - 0.5) * 18, (0.5 - t) * 12),
    child: Transform.rotate(
      angle: (t - 0.5) * 0.012,
      child: Transform.scale(scale: 1.08 + t * 0.05, child: child),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final url = widget.artwork;
    if (url == null || url.isEmpty) {
      return const ColoredBox(color: Colors.transparent);
    }

    final Widget content;
    if (widget.blur <= 0) {
      content = ArtworkImage(
        url,
        cacheWidth: 360,
        fit: BoxFit.cover,
        deferDuringEntrance: false,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    } else if (_bakedImage != null) {
      content = RawImage(
        image: _bakedImage,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.low,
      );
    } else if (_bakeFailed) {
      content = ImageFiltered(
        imageFilter: AppGlass.liquidFilter(
          blur: widget.blur,
          saturation: 1.45,
        ),
        child: ArtworkImage(
          url,
          cacheWidth: 160,
          fit: BoxFit.cover,
          deferDuringEntrance: false,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      );
    } else {
      return const ColoredBox(color: Colors.transparent);
    }

    final layer = RepaintBoundary(child: SizedBox.expand(child: content));

    if (!_shouldAnimate || _controller == null) {
      return _transformed(layer, _phase.value);
    }

    return ValueListenableBuilder<double>(
      valueListenable: _phase,
      builder: (context, t, child) => _transformed(child!, t),
      child: layer,
    );
  }
}

/// 播放页背景的完整合成：底色 + 虚化封面 + 可读性遮罩。
///
/// 播放页与设置里的预览面板共用这一层，所以「预览看到的」和「真的进去
/// 看到的」不会因为参数取整方式不同而对不上。
class PlayerBackdropSurface extends StatelessWidget {
  const PlayerBackdropSurface({
    super.key,
    required this.artwork,
    required this.blur,
    required this.scrim,
    this.flowing = false,
  });

  final String? artwork;

  /// 生效 sigma，见 `PlayerBackdrop.effectiveBlur`。
  final double blur;

  /// 遮罩不透明度，0~1。
  final double scrim;

  /// 是否让背景缓慢漂移。
  final bool flowing;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final uniformScrim = GlassEffectConfig.playerBackdropScrimFor(
      brightness,
      opacity: scrim,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: Theme.of(context).scaffoldBackgroundColor),
        PlayerBackdropArtwork(artwork: artwork, blur: blur, flowing: flowing),
        ColoredBox(color: uniformScrim),
      ],
    );
  }
}
