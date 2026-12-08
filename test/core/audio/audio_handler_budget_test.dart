import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ADR 0007（docs/adr/0007-split-audio-handler.md）的落地守卫：
// audio_handler.dart 是评审点名的上帝对象。已经照 ADR 拆出四个协作者
// （playback_volume_controller / playback_lease_registry /
// queue_occurrence_ledger / playback_interruption），但行数仍在涨：
// 4,085 → 3,854 → 4,605。这个测试把行数钉成棘轮——超了就红，逼着
// 下一次改动先拆协作者，而不是继续往一个文件里堆。
//
// 规则：
// - 文件变短了：把下面的预算同步调小，棘轮只往下走。
// - 确实要加代码：先拆出一个职责单一、可单测的协作者（每个先例都是
//   模板），在 PR 里说明拆了什么，再更新预算。
const kAudioHandlerMaxLines = 4605;

void main() {
  test('audio_handler.dart 不超过行数预算（ADR 0007 棘轮）', () {
    final lineCount = const LineSplitter().convert(
      File('lib/core/audio/audio_handler.dart').readAsStringSync(),
    ).length;
    expect(
      lineCount,
      lessThanOrEqualTo(kAudioHandlerMaxLines),
      reason:
          'audio_handler.dart 现在 $lineCount 行，超过预算 '
          '$kAudioHandlerMaxLines 行。照 ADR 0007 拆出一个职责单一的'
          '协作者（参考已拆出的四个先例），而不是继续往这个文件里加'
          '代码；确属不可避免的增长才允许调大预算，并说明理由。',
    );
  });
}
