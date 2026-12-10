import 'package:flutter/material.dart';

/// 平台图标：圆形网络图。
///
/// 图标地址来自导入配置的 `iconUrl`。网络图不可靠——地址可能失效、CDN
/// 可能拒绝请求——所以加载中和失败都占着同一个固定尺寸的槽位，旁边的
/// 文字不会跟着跳动；失败时由 [fallback] 接管（品牌色点或留空）。
///
/// 小图标按 3 倍尺寸解码缓存，高 DPI 屏不糊，内存也不浪费。
class PlatformIcon extends StatelessWidget {
  const PlatformIcon({
    super.key,
    required this.url,
    required this.size,
    this.fallback,
  });

  final String url;
  final double size;

  /// 地址为空或加载失败时占住槽位的组件；不传则留空（槽位尺寸不变）。
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return fallback ?? const SizedBox.shrink();
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: Image.network(
          url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * 3).round(),
          cacheHeight: (size * 3).round(),
          frameBuilder: (context, child, frame, _) =>
              frame == null ? const SizedBox.shrink() : child,
          errorBuilder: (_, __, ___) => fallback ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}