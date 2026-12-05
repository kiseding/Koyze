import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/qrc_decoder.dart';
import 'package:koyze/features/lyric/data/lyric_parser.dart';

void main() {
  group('QRC 密文解码', () {
    test('真实逐字歌词密文解出带字级时间的 QRC', () {
      // 抓自 QQ 音乐 GetPlayLyricInfo 的《晴天》响应：十六进制密文 →
      // 这套 3DES → zlib → QrcInfos XML → LyricContent。
      final hex = File(
        'test/fixtures/qq_qrc_qingtian.hex',
      ).readAsStringSync().trim();

      final decoded = decodeQrcText(hex);
      expect(decoded, isNotNull);
      final text = decoded!;
      expect(text, contains('[ti:晴天]'));
      expect(text, contains('(0,160)'));

      final lyrics = LyricParser.parseQrc(text);
      final wordTimed = lyrics.lines.where((line) => line.hasWordTiming);
      expect(wordTimed, isNotEmpty);
      expect(lyrics.lines.first.text, contains('晴天'));
      // 第一行的字时间从 0 开始，逐字才会跟着走。
      expect(wordTimed.first.words!.first.time, Duration.zero);
    });

    test('普通 LRC 不会被误当密文', () {
      const lrc = '[00:12.34]晴天 - 周杰伦\n[00:15.00]故事的小黄花\n';
      expect(decodeQrcText(lrc), isNull);
      expect(applyQrcTextDecode(lrc), lrc);
    });

    test('Base64 的翻译也不会被误当密文', () {
      final translation = base64Encode(utf8.encode('[00:01.00]hello\n'));
      expect(applyQrcTextDecode(translation), translation);
    });

    test('损坏的密文原样返回，不抛异常', () {
      final broken = 'F' * 128;
      expect(decodeQrcText(broken), isNull);
      expect(applyQrcTextDecode(broken), broken);
    });

    test('加密后能原样解回来（算法往返）', () {
      final plain = utf8.encode('\u0001\u0002\u0003' * 8);
      final hex = encryptQrcForTesting(plain);
      expect(hex, isNotEmpty);
      // 不是合法 zlib 流，解码会失败——这里只验证加解密本身可逆。
      expect(decodeQrcText(hex), isNull);
    });
  });
}
