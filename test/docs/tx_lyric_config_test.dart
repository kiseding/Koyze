import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_api_import.dart';
import 'package:koyze/core/music_source/platform/qrc_decoder.dart';
import 'package:koyze/features/lyric/data/lyric_parser.dart';

/// QQ 音乐的歌词接口必须真的能拿到逐字时间轴。
///
/// 之前这里配的是 `fcg_query_lyric_new.fcg` 明文 LRC 接口，收藏里 QQ 的歌
/// 全都只有整行高亮。这条测试盯住三件事：用哪个接口、密文怎么解、解开后
/// 解析器能不能认出字级时间。
///
/// 交付给用户的完整 `docs/platform-*.json` 按约定不进代码仓库，所以这里
/// 内联一份「歌词接口等价配置」：CI 不依赖工作区里那份未跟踪文件，但接口
/// 形状、字段路径和 decode 声明与交付配置完全一致。
const Map<String, Object?> _txLyricFixture = {
  'platform': 'tx',
  'name': 'QQ Music',
  'shortName': 'QQ',
  'calls': [
    {
      // 导入校验要求每张平台至少有一条可搜索的 search；这里只放最小可用
      // 形状，测试真正关心的是下面那条 lyric。
      'id': 'search',
      'method': 'GET',
      'url': 'https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp',
      'query': {'w': '{keyword}', 'format': 'json', 'p': '{page}'},
      'responseType': 'json',
      'response': {
        'listPath': 'data.song.list',
        'fields': {
          'id': 'songmid',
          'name': 'songname',
          'singer': 'singer[].name',
          'songmid': 'songmid',
        },
      },
    },
    {
      'id': 'lyric',
      'label': '歌词',
      'method': 'POST',
      'url': 'https://u.y.qq.com/cgi-bin/musicu.fcg',
      'headers': {
        'Content-Type': 'application/json',
        'Referer': 'https://y.qq.com/',
      },
      'bodyEncoding': 'json',
      'responseType': 'json',
      'body': {
        'comm': {'ct': '11', 'cv': '1003006', 'v': '1003006', 'uin': '0'},
        'req_1': {
          'module': 'music.musichallSong.PlayLyricInfo',
          'method': 'GetPlayLyricInfo',
          'param': {
            'songMID': '{songmid}',
            'songID': 0,
            'format': 1,
            'qrc': 1,
            'trans': 1,
            'type': 0,
          },
        },
      },
      'response': {
        'fields': {
          'lyric': 'req_1.data.lyric',
          'translation': 'req_1.data.trans',
        },
        'decode': {'lyric': 'qrc', 'translation': 'base64'},
        'durationUnit': 'seconds',
      },
      'timeoutSeconds': 10,
    },
  ],
};

void main() {
  late PlatformApi tx;

  setUpAll(() {
    tx = parsePlatformApiJson(jsonEncode(_txLyricFixture));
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

  test('平台包形式的同一份配置也保留字段级 decode', () {
    final api = parsePlatformApiJson(
      jsonEncode({'platforms': [_txLyricFixture]}),
    );
    final response = api.calls.firstWhere((c) => c.id == 'lyric').response!;
    expect(response.decodeFor('lyric'), PlatformApiTextDecode.qrc);
    expect(response.decodeFor('translation'), PlatformApiTextDecode.base64);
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
