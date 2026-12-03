// Copyright 2024 Koyze Contributors
// Licensed under the Apache License, Version 2.0

import 'package:flutter/foundation.dart';

import '../../player/domain/music_item.dart';

/// 从导入平台的搜索结果抽取的播放检测样本。
@immutable
class SourceCheckSample {
  const SourceCheckSample({
    required this.platform,
    required this.name,
    required this.singer,
    required this.songmid,
    this.hash,
    this.album = '',
    this.duration = Duration.zero,
    this.meta,
  });

  final String platform;
  final String name;
  final String singer;
  final String songmid;

  final String? hash;
  final String album;
  final Duration duration;

  final Map<String, dynamic>? meta;

  factory SourceCheckSample.fromMusicItem(MusicItem song) => SourceCheckSample(
    platform: song.platform,
    name: song.name,
    singer: song.singer,
    songmid: song.songmid ?? song.id,
    hash: song.hash,
    album: song.album,
    duration: song.duration,
    meta: song.meta,
  );

  MusicItem toMusicItem(String sourceId) => MusicItem(
    id: songmid,
    name: name,
    singer: singer,
    album: album,
    duration: duration,
    source: sourceId,
    platform: platform,
    songmid: songmid,
    hash: hash,
    meta: meta,
  );
}

/// 音质从高到低的实测顺序，和脚本 `qualitys` 声明取交集后再截断。
const List<String> sourceCheckQualityOrder = [
  'hires',
  'flac24bit',
  'flac',
  '320k',
  '192k',
  '128k',
];
