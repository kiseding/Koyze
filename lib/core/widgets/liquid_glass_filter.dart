// 文件说明：液态玻璃的背景滤镜着色器（见 shaders/liquid_glass.frag）。
// 技术要点：把背景截取直接交给 shader——边缘按斯涅尔定律弯折、RGB 分通道错位
// 出色散，再叠菲涅尔提亮与斜向高光。玻璃本身几乎没有填充色，透感来自光学
// 而不是染色，这是它和"一层低 alpha 底色 + 一道高光"最根本的区别。

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../logging/ohos_hilog.dart';

/// 液态玻璃着色器。
///
/// 只有 Impeller 等支持背景着色器滤镜的后端能用；软件渲染、Web 与部分老设备
/// 上 [available] 为 false，此时调用方应退回普通毛玻璃而不是画一块透明板。
abstract final class LiquidGlassShader {
  static ui.FragmentProgram? _program;

  /// 着色器是否已经编译好、且当前后端支持。
  static bool get available =>
      _program != null && ui.ImageFilter.isShaderFilterSupported;

  /// 首帧应用玻璃材质前加载并验证滤镜。失败时仍可使用普通毛玻璃。
  static Future<void> init() async {
    if (_program != null || kIsWeb) return;
    if (!ui.ImageFilter.isShaderFilterSupported) {
      ohosLog('KoyzeGlass', 'Shader filters unavailable; using frosted glass');
      return;
    }
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass.frag',
      );
      final probe = program.fragmentShader();
      try {
        ui.ImageFilter.shader(probe);
      } finally {
        probe.dispose();
      }
      _program = program;
      ohosLog('KoyzeGlass', 'Liquid glass shader filter ready');
    } catch (error) {
      debugPrint('液态玻璃滤镜初始化失败：$error');
      ohosLog(
        'KoyzeGlass',
        'Shader initialization failed: $error',
        error: true,
      );
    }
  }
}

/// 在子组件背后用液态玻璃着色器处理背景。
///
/// 和 [BackdropFilter] 一样只影响「这块玻璃背后的内容」，玻璃自己的子组件
/// 照常画在上面。同一画面里的多块玻璃通过 [BackdropGroup] 共用一次背景截取
/// ——背景截取在移动 GPU 上是这个效果里最贵的一步。
class LiquidGlassBackdrop extends SingleChildRenderObjectWidget {
  const LiquidGlassBackdrop({
    super.key,
    required this.radius,
    required this.frost,
    this.legible = false,
    this.tint,
    this.opacity = 1,
    this.bottomEdgeOnly = false,
    this.shareBackdrop = true,
    super.child,
  });

  /// 玻璃圆角（逻辑像素）。着色器里按正圆弧处理，与普通圆角矩形完全一致。
  final double radius;

  /// 着色器之前的模糊量（sigma）。0 表示完全清透，只靠折射成形。
  final double frost;

  /// 玻璃上是否压着文字。
  ///
  /// 完全清透时，下面列表里的文字会清清楚楚透上来，和这块玻璃自己的标题叠在
  /// 一起读不出来。承载文字的面（顶栏、迷你播放条、弹窗）因此额外加一层很淡
  /// 的色调压低背后内容的对比度；纯装饰的面保持零染色。
  final bool legible;

  /// 覆盖色调强度；为 null 时按 [legible] 与明暗取默认值。
  final double? tint;

  /// Multiplier for refraction, tint, and edge highlights.
  final double opacity;

  /// 整块通栏有折射，只有下缘有边缘弯折和高光。
  final bool bottomEdgeOnly;

  /// Whether this surface can share an ancestor's backdrop capture.
  final bool shareBackdrop;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderLiquidGlass(
      radius,
      frost,
      MediaQuery.devicePixelRatioOf(context),
      (shareBackdrop ? BackdropGroup.of(context)?.backdropKey : null),
      legible,
      tint,
      opacity,
      bottomEdgeOnly,
    )..dark = Theme.of(context).brightness == Brightness.dark;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderLiquidGlass renderObject,
  ) {
    renderObject
      ..radius = radius
      ..frost = frost
      ..dpr = MediaQuery.devicePixelRatioOf(context)
      ..backdropKey = (shareBackdrop
          ? BackdropGroup.of(context)?.backdropKey
          : null)
      ..legible = legible
      ..tint = tint
      ..opacity = opacity
      ..bottomEdgeOnly = bottomEdgeOnly
      ..dark = Theme.of(context).brightness == Brightness.dark;
  }
}

/// [LiquidGlassBackdrop] 的渲染对象。
class RenderLiquidGlass extends RenderProxyBox {
  /// 参数依次是：圆角、模糊量、设备像素比、共享采样键、承载文字、色调覆盖。
  RenderLiquidGlass(
    this._radius,
    this._frost,
    this._dpr,
    this._backdropKey,
    this._legible,
    this._tint,
    this._opacity,
    this._bottomEdgeOnly,
  );

  /// 裁剪区域每边多出的逻辑像素：折射会把玻璃外侧一两像素的背景弯进来，
  /// 不留这点余量，圆角边缘会被裁掉一条。
  static const double _pad = 1;

  double _radius;
  double _frost;
  double _dpr;
  BackdropKey? _backdropKey;
  bool _legible;
  double? _tint;
  double _opacity;
  bool _bottomEdgeOnly;

  bool _dark = false;
  bool _paramsDirty = true;

  @visibleForTesting
  Rect? get debugShaderBounds => _glass.layer?._bounds;

  ui.FragmentShader? _shader;
  final _clip = LayerHandle<ClipRectLayer>();
  final _glass = LayerHandle<_LiquidGlassLayer>();

  set radius(double value) {
    if (value == _radius) return;
    _radius = value;
    _paramsDirty = true;
    markNeedsPaint();
  }

  set frost(double value) {
    if (value == _frost) return;
    _frost = value;
    _paramsDirty = true;
    markNeedsPaint();
  }

  set dpr(double value) {
    if (value == _dpr) return;
    _dpr = value;
    _paramsDirty = true;
    markNeedsPaint();
  }

  set backdropKey(BackdropKey? value) {
    if (value == _backdropKey) return;
    _backdropKey = value;
    markNeedsPaint();
  }

  set legible(bool value) {
    if (value == _legible) return;
    _legible = value;
    _paramsDirty = true;
    markNeedsPaint();
  }

  set tint(double? value) {
    if (value == _tint) return;
    _tint = value;
    _paramsDirty = true;
    markNeedsPaint();
  }

  set opacity(double value) {
    if (value == _opacity) return;
    _opacity = value;
    _paramsDirty = true;
    markNeedsPaint();
  }

  set bottomEdgeOnly(bool value) {
    if (value == _bottomEdgeOnly) return;
    _bottomEdgeOnly = value;
    _paramsDirty = true;
    markNeedsPaint();
  }

  set dark(bool value) {
    if (value == _dark) return;
    _dark = value;
    _paramsDirty = true;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void dispose() {
    _clip.layer = null;
    _glass.layer = null;
    _shader?.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final program = LiquidGlassShader._program;
    // 没编译出着色器、或还没布局出尺寸：照常画子内容，别留一块空白。
    if (program == null || size.isEmpty) {
      super.paint(context, offset);
      return;
    }

    final layer = _glass.layer ??= _LiquidGlassLayer(this);
    layer.backdropKey = _backdropKey;
    final paintBounds = offset & size;
    if (_paramsDirty || layer._paintBounds != paintBounds) {
      _paramsDirty = false;
      layer.invalidateFilter(paintBounds);
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      (Offset.zero & size).inflate(_pad),
      (context, offset) => context.pushLayer(layer, super.paint, offset),
      oldLayer: _clip.layer,
    );
  }

  ui.ImageFilter? _createFilter(Rect bounds) {
    final scale = bounds.width / size.width;
    if (!scale.isFinite || scale <= 0 || !bounds.isFinite || bounds.isEmpty) {
      return null;
    }
    final effectiveDpr = _dpr * scale;

    // A submitted scene may still use the previous uniforms. Allocate a separate
    // shader for each distinct filter instead of mutating a submitted filter.
    _shader?.dispose();
    final shader = _shader = LiquidGlassShader._program!.fragmentShader();
    var i = 2; // 0、1 是输入纹理尺寸，由引擎填写。
    void f(double value) => shader.setFloat(i++, value);
    f(bounds.width * _dpr);
    f(bounds.height * _dpr);
    f(_radius * effectiveDpr);
    f(effectiveDpr);
    f(20); // 边缘厚度：逻辑像素，原版默认值。
    f(1); // 折射强度 100%。
    f(7); // 色散。
    // 边缘高光。深色背景上同样强度的高光会形成一圈亮边、看起来像两层叠在一起。
    f(_dark ? 0.55 : 0.9);
    // 色调强度：清透材质在浅色下完全不染，深色下仍留一层深灰，否则深色背景上
    // 只剩边缘高光、看起来像几层轮廓叠在一起。
    f(_tint ?? (_dark ? (_legible ? 0.40 : 0.28) : (_legible ? 0.14 : 0)));
    f(_opacity.clamp(0.0, 1.0));
    f(2); // 圆角指数：2 即正圆弧，与关闭液态玻璃时的圆角矩形逐像素一致。
    // Impeller takes the backdrop from the parent pass, not the rectangle
    // used to clip the filter output. Supply the origin in that input space.
    f(bounds.left * _dpr);
    f(bounds.top * _dpr);
    f(_bottomEdgeOnly ? 1 : 0);
    if (_dark) {
      f(0.11);
      f(0.11);
      f(0.12);
    } else {
      f(1);
      f(1);
      f(1);
    }
    final glass = ui.ImageFilter.shader(shader);
    if (_frost <= 0) return glass;
    return ui.ImageFilter.compose(
      outer: glass,
      inner: ui.ImageFilter.blur(
        sigmaX: _frost,
        sigmaY: _frost,
        tileMode: TileMode.clamp,
      ),
    );
  }
}

/// A scrolling viewport or a route transition can move a retained subtree
/// without calling its render objects' paint methods. Resolve the shader
/// uniforms while submitting the current scene, after those transforms settle.
class _LiquidGlassLayer extends BackdropFilterLayer {
  _LiquidGlassLayer(this.renderGlass);

  final RenderLiquidGlass renderGlass;
  Rect _paintBounds = Rect.zero;
  Rect? _bounds;
  bool _resolveAfterFollower = false;

  void invalidateFilter(Rect paintBounds) {
    _paintBounds = paintBounds;
    _bounds = null;
  }

  Rect? _boundsInBackdrop({bool followerResolved = false}) {
    // A route snapshot paints into a detached layer tree. Its transforms are
    // local to the image even while the render tree is moving on screen.
    var bounds = _paintBounds;
    Rect? passBounds;
    ContainerLayer child = this;
    for (var layer = parent; layer != null; layer = layer.parent) {
      final clip = layer.describeClipBounds();
      if (passBounds != null && clip != null) {
        passBounds = passBounds.intersect(clip);
      } else if (layer is ClipRectLayer &&
          layer.clipBehavior == Clip.antiAliasWithSaveLayer) {
        // Card collapse isolates the page so its glass cannot read the parent
        // route. The input texture starts at the isolated clip's origin.
        passBounds = clip;
      }

      Matrix4? transform;
      var offset = Offset.zero;
      if (layer is FollowerLayer) {
        if (!followerResolved) return null;
        transform = Matrix4.identity();
        layer.applyTransform(child, transform);
      } else if (layer is LeaderLayer) {
        offset = layer.offset;
      } else if (layer is OffsetLayer) {
        offset = layer.offset;
        // The root TransformLayer supplies the DPR already applied by the
        // shader uniforms. All other transforms are in logical pixels.
        if (layer is TransformLayer && layer.parent != null) {
          transform = layer.transform;
        }
      }
      if (transform != null) {
        bounds = MatrixUtils.transformRect(transform, bounds);
        if (passBounds != null) {
          passBounds = MatrixUtils.transformRect(transform, passBounds);
        }
      }
      if (offset != Offset.zero) {
        bounds = bounds.shift(offset);
        passBounds = passBounds?.shift(offset);
      }
      child = layer;
    }
    if (passBounds == null) return bounds;
    // Impeller rounds the offscreen pass origin down to physical pixels.
    final dpr = renderGlass._dpr;
    double align(double value) =>
        (value.clamp(0.0, double.infinity) * dpr).floorToDouble() / dpr;
    return bounds.translate(-align(passBounds.left), -align(passBounds.top));
  }

  void _updateFilter(Rect bounds) {
    if (_bounds == bounds) return;
    _bounds = bounds;
    filter = renderGlass._createFilter(bounds);
  }

  @override
  void updateSubtreeNeedsAddToScene() {
    if (renderGlass.attached && renderGlass.hasSize) {
      final bounds = _boundsInBackdrop();
      _resolveAfterFollower = bounds == null;
      if (bounds != null) {
        _updateFilter(bounds);
      } else {
        // The follower resolves its current transform in addToScene. Revisit
        // this layer even if the anchor moved without repainting the glass.
        markNeedsAddToScene();
      }
    }
    super.updateSubtreeNeedsAddToScene();
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (_resolveAfterFollower) {
      _updateFilter(_boundsInBackdrop(followerResolved: true)!);
    }
    if (filter != null) {
      super.addToScene(builder);
    } else {
      engineLayer = null;
      addChildrenToScene(builder);
    }
  }
}
