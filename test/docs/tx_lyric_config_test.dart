import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/qrc_decoder.dart';
import 'package:koyze/features/lyric/data/lyric_parser.dart';

/// 交付给用户的平台配置里，QQ 音乐的歌词接口必须真的能拿到逐字时间轴。
///
/// 之前这里配的是 `fcg_query_lyric_new.fcg` 明文 LRC 接口，收藏里 QQ 的歌
/// 全都只有整行高亮。这条测试盯住三件事：用哪个接口、密文怎么解、解开后
/// 解析器能不能认出字级时间。
void main() {
  late PlatformApi tx;

  setUpAll(() {
    final raw = File('docs/platform-tx.json').readAsStringSync();
    tx = parsePlatformApiJson(raw);
  });

  test('歌词接口走逐字（QRC）通道', () {
    final lyric = tx.calls.firstWhere((call) => call.id == 'lyric');
    expect(lyric.url, contains('musicu.fcg'));
    final request = (lyric.body['req_1'] as Map).cast<String, Object?>();
    expect(request['module'], 'music.musichallSong.PlayLyricInfo');
    final param = (request['param'] as Map).cast<String, Object?>();
    expect(param['qrc'], 1);
    expect(param['songMID'], '{songmid}');
  });

  test('主歌词按 qrc 解、翻译按 base64 解', () {
    final lyric = tx.calls.firstWhere((call) => call.id == 'lyric');
    final response = lyric.response;
    expect(response, isNotNull);
    expect(response!.fields['lyric'], 'req_1.data.lyric');
    expect(response.decodeFor('lyric'), PlatformApiTextDecode.qrc);
    expect(response.decodeFor('translation'), PlatformApiTextDecode.base64);
  });

  test('配置导出再导入，decode 不丢', () {
    final again = parsePlatformApiJson(tx.toPrettyJson());
    final response = again.calls.firstWhere((c) => c.id == 'lyric').response!;
    expect(response.decodeFor('lyric'), PlatformApiTextDecode.qrc);
    expect(response.decodeFor('translation'), PlatformApiTextDecode.base64);
  });

  test('五合一包里的 tx 也是同一份歌词配置', () {
    final bundle =
        jsonDecode(
              File('docs/platforms-five-bundle.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final entry = (bundle['platforms'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((item) => item['platform'] == 'tx');
    final api = parsePlatformApiJson(jsonEncode(entry));
    final response = api.calls.firstWhere((c) => c.id == 'lyric').response!;
    expect(response.decodeFor('lyric'), PlatformApiTextDecode.qrc);
  });

  test('真实响应密文解出来是带字级时间的歌词', () {
    // 与 qrc_decoder_test 用的是同一份抓包：这里多走一遍「配置声明的解码」
    // 这条路径，确认运行时拿到的就是能逐字高亮的文本。
    final hex = File(
      'test/fixtures/qq_qrc_qingtian.hex',
    ).readAsStringSync().trim();
    final text = applyQrcTextDecode(hex);
    expect(text, isNot(hex));
    final lyrics = LyricParser.parseQrc(text);
    expect(lyrics.lines.any((line) => line.hasWordTiming), isTrue);
  });
}
