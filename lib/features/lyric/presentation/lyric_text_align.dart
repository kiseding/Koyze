// 歌词水平对齐的索引 → Flutter 对齐方式映射。
//
// 歌词列表和设置页预览必须用同一套映射，否则设置里选了「靠右」、进播放页
// 却是另一个样子。索引与 LyricTextAlignNotifier 的常量一一对应：
// 0 靠左 / 1 居中 / 2 靠右；越界值退回靠左（默认值），不崩溃。

import 'package:flutter/material.dart';

/// 普通 Text 行（歌词行、翻译行、预览行）用的对齐。
TextAlign lyricTextAlignOf(int index) => switch (index) {
  1 => TextAlign.center,
  2 => TextAlign.right,
  _ => TextAlign.left,
};

/// KTV 逐字行用的 Wrap 对齐。
///
/// 逐字歌词是一串 Wrap 出来的词块，没有 Text 的 textAlign 可用，得单独映射。
/// 注意用 start/end 而不是 left/right：RTL 语言下「靠左」应是行首。
WrapAlignment lyricWrapAlignmentOf(int index) => switch (index) {
  1 => WrapAlignment.center,
  2 => WrapAlignment.end,
  _ => WrapAlignment.start,
};
