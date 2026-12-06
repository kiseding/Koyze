// Copyright 2024 Koyze Contributors
// Licensed under the Apache License, Version 2.0

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 封面拼贴：2–4 张图拼成一张方形封面。
///
/// 歌单本身没有封面字段时，用前几首歌的封面拼一张——比「首字 + 单色渐变」
/// 更接近成熟流媒体客户端的观感，而且不需要任何额外请求（调用方手上已经有
/// 当前页的歌曲）。
///
/// 只有 1 张就直接铺满；2–4 张走 2×2；不足 4 张的空位用底色补齐，避免出现
/// 半张图半块纯色的「没画完」观感。
class ArtworkCollage extends StatelessWidget {
  const ArtworkCollage({
    super.key,
    required this.artworks,
    required this.size,
    required this.radius,
    required this.fallback,
    this.artworkBuilder,
  });

  /// 候选封面地址，按顺序取前 4 个非空值。
  final List<String?> artworks;
  final double size;
  final double radius;

  /// 一张都没有时显示的内容（首字 / 图标）。
  final Widget fallback;

  /// 单张图的构建器。默认什么都不画，交给外部注入（core 层不依赖图片缓存）。
  final Widget Function(String url, double size)? artworkBuilder;

  @override
  Widget build(BuildContext context) {
    final urls = <String>[
      for (final url in artworks)
        if (url != null && url.trim().isNotEmpty) url,
    ];
    final builder = artworkBuilder;

    Widget tile(int index) {
      if (builder == null || index >= urls.length) {
        return DecoratedBox(
          decoration: BoxDecoration(color: AppColors.cardAlt(context)),
        );
      }
      return builder(urls[index], size / 2);
    }

    if (builder == null || urls.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(width: size, height: size, child: fallback),
      );
    }
    if (urls.length == 1) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(width: size, height: size, child: builder(urls[0], size)),
      );
    }
    final gap = size >= 40 ? 1.5 : 1.0;
    final half = (size - gap) / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: Column(
          children: [
            Row(
              children: [
                SizedBox(width: half, height: half, child: tile(0)),
                SizedBox(width: gap),
                SizedBox(width: half, height: half, child: tile(1)),
              ],
            ),
            SizedBox(height: gap),
            Row(
              children: [
                SizedBox(width: half, height: half, child: tile(2)),
                SizedBox(width: gap),
                SizedBox(width: half, height: half, child: tile(3)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
