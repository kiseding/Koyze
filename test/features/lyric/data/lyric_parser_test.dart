import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/lyric/data/lyric_parser.dart';

void main() {
  test('parseLrc plain lines without word timing', () {
    const raw = '''
[00:12.00]第一行
[00:15.50]第二行
''';
    final lyrics = LyricParser.parseLrc(raw);
    expect(lyrics.lines.length, 2);
    expect(lyrics.lines[0].text, '第一行');
    expect(lyrics.lines[0].hasWordTiming, isFalse);
    expect(lyrics.lines[0].time, const Duration(seconds: 12));
  });

  test('普通 LRC 在估算行尾切换显示行，起始时间索引照常推进', () {
    final lyrics = LyricParser.parseLrc('''
[00:12.00]第一行
[00:15.50]第二行
[00:30.00]末行
''');
    const estimatedFirstEnd = Duration(milliseconds: 13575);
    const estimatedSecondEnd = Duration(seconds: 18);

    expect(lyrics.getCurrentLineIndex(const Duration(seconds: 11)), -1);
    expect(lyrics.estimatedLineEnd(0), estimatedFirstEnd);
    expect(
      lyrics.getCurrentLineIndex(
        estimatedFirstEnd - const Duration(milliseconds: 1),
      ),
      0,
    );
    expect(lyrics.getCurrentLineIndex(estimatedFirstEnd), 1);
    expect(lyrics.getTimedLineIndex(estimatedFirstEnd), 0);
    expect(lyrics.getTimedLineIndex(const Duration(milliseconds: 15500)), 1);
    expect(lyrics.estimatedLineEnd(1), estimatedSecondEnd);
    expect(lyrics.getCurrentLineIndex(estimatedSecondEnd), 2);
    expect(lyrics.estimatedLineEnd(2), isNull);
    expect(lyrics.getCurrentLineIndex(const Duration(seconds: 40)), 2);
  });

  test('parseLrc LRCX relative word tags', () {
    const raw = r'''
[00:10.00]<0,200>七<200,200>里<400,300>香
[00:15.00]下一行
''';
    final lyrics = LyricParser.parseLrc(raw);
    expect(lyrics.lines.length, 2);
    final line = lyrics.lines.first;
    expect(line.text, '七里香');
    expect(line.hasWordTiming, isTrue);
    expect(line.words!.length, 3);
    expect(line.words![0].text, '七');
    expect(line.words![0].time, const Duration(seconds: 10));
    expect(line.words![0].duration, const Duration(milliseconds: 200));
    expect(line.words![1].time, const Duration(milliseconds: 10200));
    expect(line.words![2].text, '香');
    expect(lyrics.estimatedLineEnd(0), const Duration(milliseconds: 10700));
    expect(lyrics.getCurrentLineIndex(const Duration(seconds: 14)), 0);
    expect(lyrics.getCurrentLineIndex(const Duration(seconds: 15)), 1);
  });

  test('parseLrc supports Kuwo millisecond row markers', () {
    const raw = r'''
[12340]<0,180>逐<180,220>字
[15000]下一句
''';
    final lyrics = LyricParser.parseLrc(raw);
    expect(lyrics.lines.length, 2);
    expect(lyrics.lines.first.time, const Duration(milliseconds: 12340));
    expect(lyrics.lines.first.text, '逐字');
    expect(lyrics.lines.first.hasWordTiming, isTrue);
  });

  test('parseLrc converts Kuwo encoded word timing using its scale tag', () {
    const raw = r'''
[kuwo:13]
[00:10.000]<1000,200>你<1800,200>好
[00:12.000]普通兜底
''';
    final lyrics = LyricParser.parseLrc(raw);
    expect(lyrics.lines[0].time, const Duration(milliseconds: 10000));
    expect(lyrics.lines[0].text, '你好');
    expect(lyrics.lines[0].hasWordTiming, isTrue);
    expect(lyrics.lines[0].words![0].time, const Duration(milliseconds: 10600));
    expect(
      lyrics.lines[0].words![0].duration,
      const Duration(milliseconds: 400),
    );
    expect(lyrics.lines[0].words![1].time, const Duration(milliseconds: 11000));
    expect(
      lyrics.lines[0].words![1].duration,
      const Duration(milliseconds: 800),
    );
    expect(lyrics.lines[1].text, '普通兜底');
    expect(lyrics.lines[1].hasWordTiming, isFalse);
  });

  test('invalid Kuwo timing scale falls back to plain line lyrics', () {
    const raw = r'''
[kuwo:invalid]
[00:10.000]<1000,200>普<1800,200>通
''';
    final lyrics = LyricParser.parseLrc(raw);
    expect(lyrics.lines.single.text, '普通');
    expect(lyrics.lines.single.hasWordTiming, isFalse);
    expect(lyrics.lines.single.time, const Duration(seconds: 10));
  });

  test('Kuwo final word cannot run beyond the next lyric line', () {
    const raw = r'''
[kuwo:13]
[00:10.000]<1000,200>前<1800,-800>句
[00:11.500]<0,0>后
''';
    final lyrics = LyricParser.parseLrc(raw);
    final last = lyrics.lines.first.words!.last;
    expect(last.time + last.duration!, lyrics.lines[1].time);
  });

  test('parseLrc yrc style word-before-tag', () {
    const raw = r'''
[00:05.00]你<0,180>好<180,220>吗
''';
    final lyrics = LyricParser.parseLrc(raw);
    expect(lyrics.lines.length, 1);
    final words = lyrics.lines.first.words!;
    expect(words.map((w) => w.text).join(), '你好吗');
    expect(words[0].duration, const Duration(milliseconds: 180));
    expect(words[1].time, const Duration(milliseconds: 5180));
  });

  test('parseQrc 网易 YRC 括号逐字行', () {
    // 网易云 yrc 的真实形态：行首是 [起始毫秒,时长]，字级标签写在**字前面**，
    // 并且比 QRC 多一个第三段（(start,dur,extra)）。收藏里的歌大量来自网易，
    // 之前只认「文字在前」的 (start,dur) 形式，整份 yrc 会退化成没有逐字的行。
    const raw = r'''
[206570,1850](206570,160,0)爱(206730,210,0)你(206940,210,0)孤(207150,270,0)身
[208420,1570](208420,150,0)爱(208570,210,0)你(208780,230,0)不(209010,240,0)跪
''';
    expect(LyricParser.hasWordTiming(raw), isTrue);

    final lyrics = LyricParser.parseQrc(raw);
    expect(lyrics.lines.length, 2);

    final first = lyrics.lines.first;
    expect(first.text, '爱你孤身');
    expect(first.time, const Duration(milliseconds: 206570));
    final words = first.words!;
    expect(words.map((w) => w.text).join(), '爱你孤身');
    expect(words.first.time, const Duration(milliseconds: 206570));
    expect(words.first.duration, const Duration(milliseconds: 160));
    expect(words[1].time, const Duration(milliseconds: 206730));
    expect(words.last.time, const Duration(milliseconds: 207150));
  });

  test('YRC 行里带空格的英文按标签切分，不吞掉标点', () {
    const raw =
        '[212010,1900](212010,220,0)不(212230,200,0)肯(212430,510,0)哭(212940,420,0)一(213360,190,0)场 '
        '(213550,60,0)((213550,60,0)You (213610,80,0)Are';
    final line = LyricParser.parseQrc(raw).lines.single;
    expect(line.text, '不肯哭一场 (You Are');
    expect(line.words!.map((w) => w.text).join(), '不肯哭一场 (You Are');
    // 每个词都带自己的时间，且严格递增。
    final times = line.words!.map((w) => w.time.inMilliseconds).toList();
    for (var i = 1; i < times.length; i++) {
      expect(times[i], greaterThanOrEqualTo(times[i - 1]));
    }
  });

  test('锚定在行首的 YRC 不会被当成普通 LRC', () {
    const raw = '[0,0](0,0,0) 作词 : 唐恬\n[206570,1850](206570,160,0)爱';
    // hasWordTiming 必须为真：否则上层会走 parseLrc 分支，逐字信息全丢。
    expect(LyricParser.hasWordTiming(raw), isTrue);
    expect(
      RegExp(r'^\s*\[\d+\s*,\s*\d+\]\s*\(\d+,\d+', multiLine: true)
          .hasMatch(raw),
      isTrue,
    );
  });

  test('parseQrc clock word tags', () {
    const raw = r'''
[00:12.34]<00:12.34>逐<00:12.50>字<00:12.70>歌
''';
    final lyrics = LyricParser.parseQrc(raw);
    expect(lyrics.lines.length, 1);
    final words = lyrics.lines.first.words!;
    expect(words.map((w) => w.text).join(), '逐字歌');
    expect(
      words[0].time,
      const Duration(minutes: 0, seconds: 12, milliseconds: 340),
    );
    expect(
      words[1].time,
      const Duration(minutes: 0, seconds: 12, milliseconds: 500),
    );
  });

  test('word fill progress for KTV', () {
    const raw = r'''
[00:10.00]<0,1000>A<1000,1000>B
''';
    final lyrics = LyricParser.parseLrc(raw);
    final line = lyrics.lines.first;
    expect(
      lyrics.getCurrentWordIndex(
        const Duration(seconds: 10, milliseconds: 500),
        0,
      ),
      0,
    );
    expect(
      lyrics.getWordFillProgress(
        const Duration(seconds: 10, milliseconds: 500),
        0,
        0,
      ),
      closeTo(0.5, 0.01),
    );
    expect(
      lyrics.getCurrentWordIndex(
        const Duration(seconds: 11, milliseconds: 200),
        0,
      ),
      1,
    );
    expect(line.words![1].text, 'B');
  });

  test('hasWordTiming detection', () {
    expect(LyricParser.hasWordTiming('[00:01.00]plain'), isFalse);
    expect(LyricParser.hasWordTiming(r'[00:01.00]<0,100>a'), isTrue);
    expect(LyricParser.hasWordTiming(r'<00:01.00>a'), isTrue);
  });

  test('parseQrc Tencent word tags with XML wrapper', () {
    const raw =
        r'''<?xml version="1.0"?><QrcInfos><LyricInfo LyricContent="[0,5890]A(0,368)B(368,368)C(736,368)D(1104,368)"/>''';
    final lyrics = LyricParser.parseQrc(raw);
    expect(lyrics.lines.length, 1);
    final line = lyrics.lines.first;
    expect(line.time, Duration.zero);
    expect(line.text, 'ABCD');
    expect(line.hasWordTiming, isTrue);
    expect(line.words!.length, 4);
    expect(line.words![1].time, const Duration(milliseconds: 368));
    expect(line.words![1].duration, const Duration(milliseconds: 368));
  });

  test('parseQrc Tencent raw timed lines', () {
    // 腾讯 QRC 的字 start 是绝对毫秒（从歌曲开始），与行时间一致。
    const raw = r'''[0,2250]A(0,368)B(368,368)
[2250,4500]C(2250,400)D(2650,300)''';
    final lyrics = LyricParser.parseQrc(raw);
    expect(lyrics.lines.length, 2);
    expect(lyrics.lines[0].text, 'AB');
    expect(lyrics.lines[0].hasWordTiming, isTrue);
    expect(lyrics.lines[1].time, const Duration(milliseconds: 2250));
    expect(lyrics.lines[1].words![0].time, const Duration(milliseconds: 2250));
    expect(lyrics.lines[1].words![1].time, const Duration(milliseconds: 2650));
  });

  test('parseQrc 汽水 KRC 逐字行', () {
    // 汽水 H5 SEO 返回的真实片段：行首是绝对毫秒与行时长，字标签相对行首。
    const raw =
        '[13760,1310]<0,280,0>哎<280,200,0>呀 <480,260,0>慌<740,260,0>啥'
        '\n[17520,3110]<0,390,0>慌<440,220,0>啥<660,210,0>子<880,390,0>嘛';
    final lyrics = LyricParser.parseQrc(raw);
    expect(lyrics.lines.length, 2);

    final first = lyrics.lines.first;
    expect(first.time, const Duration(milliseconds: 13760));
    expect(first.text, '哎呀 慌啥');
    expect(first.hasWordTiming, isTrue);
    expect(first.words!.length, 4);
    expect(first.words![0].duration, const Duration(milliseconds: 280));
    expect(first.words![2].time, const Duration(milliseconds: 14240));
    // 标签不能漏进歌词正文。
    expect(first.text.contains('<'), isFalse);

    final second = lyrics.lines[1];
    expect(second.time, const Duration(milliseconds: 17520));
    expect(second.text, '慌啥子嘛');
    expect(second.words!.last.time, const Duration(milliseconds: 18400));
  });

  test('hasWordTiming detects Tencent word tags', () {
    expect(LyricParser.hasWordTiming('[0,5890]A(0,368)B(368,368)'), isTrue);
    expect(LyricParser.hasWordTiming('[00:12.00]plain'), isFalse);
  });

  test('does not treat a single Kuwo parenthesized value as word timing', () {
    const raw = '[12340]普通歌词 (制作人: 123,456)';
    expect(LyricParser.hasWordTiming(raw), isFalse);
    final lyrics = LyricParser.parseLrc(raw);
    expect(lyrics.lines.single.text, '普通歌词 (制作人: 123,456)');
    expect(lyrics.lines.single.hasWordTiming, isFalse);
  });

  group('署名清洗', () {
    test('清除 LRC 普通行和逐字时间行中的署名', () {
      const raw = '''
[00:01.00]作词：林夕
[00:02.00]<0,100>编曲：<100,100>张三
[00:03.00]<0,100>你<100,100>好
''';

      final lyrics = LyricParser.parseLrc(raw);

      expect(lyrics.lines, hasLength(1));
      expect(lyrics.lines.single.text, '你好');
      expect(lyrics.lines.single.hasWordTiming, isTrue);
    });

    test('清除 Tencent QRC 行和逐字文本中的署名', () {
      const raw = r'''
[0,500]作词：林夕(0,200)张三(200,300)
[500,1000]作曲：张三(500,500)
[1000,1500]你好(1000,200)呀(1200,300)
''';

      final lyrics = LyricParser.parseQrc(raw);

      expect(lyrics.lines, hasLength(1));
      expect(lyrics.lines.single.text, '你好呀');
      expect(lyrics.lines.single.hasWordTiming, isTrue);
    });

    test('清除词曲与作词人作曲人署名', () {
      const raw = '''
[00:01.00]词：林夕
[00:02.00]曲：张三
[00:03.00]作词人：林夕
[00:04.00]作曲人：张三
[00:05.00]歌声还在
''';

      final lyrics = LyricParser.parseLrc(raw);

      expect(lyrics.lines.map((line) => line.text), ['歌声还在']);
    });

    test('Tencent QRC 逐字时间中的词曲署名也会清除', () {
      const raw = r'''
[0,100]词：(0,50)林夕(50,50)
[100,200]曲：(100,50)张三(150,50)
[200,300]作词人：(200,50)林夕(250,50)
[300,400]作曲人：(300,50)张三(350,50)
[400,500]歌词(400,50)正常(450,50)
''';

      final lyrics = LyricParser.parseQrc(raw);

      expect(lyrics.lines.map((line) => line.text), ['歌词正常']);
      expect(lyrics.lines.single.hasWordTiming, isTrue);
    });

    test('保留男声、女声、合唱和段落标签', () {
      const raw = '''
[00:01.00]男：你
[00:02.00]女：我
[00:03.00]合：我们
[00:04.00][主歌]相遇
[00:05.00][副歌]歌唱
[00:06.00]男
[00:07.00]女
[00:08.00]合
[00:09.00][主歌]
[00:10.00][副歌]
''';

      final lyrics = LyricParser.parseLrc(raw);

      expect(lyrics.lines.map((line) => line.text), [
        '男：你',
        '女：我',
        '合：我们',
        '[主歌]相遇',
        '[副歌]歌唱',
        '男',
        '女',
        '合',
        '[主歌]',
        '[副歌]',
      ]);
    });

    test('清除时钟格式 QRC 的署名但保留普通歌词', () {
      const raw = '''
[00:01.00]作词：林夕
[00:02.00]制作你的梦
[00:03.00]女：陪你
''';

      final lyrics = LyricParser.parseQrc(raw);

      expect(lyrics.lines.map((line) => line.text), ['制作你的梦', '女：陪你']);
    });

    test('署名关键词作为普通歌词开头时不误删', () {
      final lyrics = LyricParser.parseLrc('[00:01.00]制作你的梦');

      expect(lyrics.lines, hasLength(1));
      expect(lyrics.lines.single.text, '制作你的梦');
    });
  });

  test('parseQrc real Tencent XML with metadata and punctuation', () {
    const raw = r'''<?xml version="1.0" encoding="utf-8"?>
<QrcInfos>
<QrcHeadInfo SaveTime="215" Version="100"/>
<LyricInfo LyricCount="1">
<Lyric_1 LyricType="1" LyricContent="[ti:Test Song]
[ar:Artist]
[offset:0]
[0,5890]AB(0,368)C(368,368)D(736,368)
[5890,5900]EF(5890,1180)G(7070,1180)
"/>''';
    final lyrics = LyricParser.parseQrc(raw);
    expect(lyrics.lines.length, 2);
    expect(lyrics.lines[0].text, 'ABCD');
    expect(lyrics.lines[0].hasWordTiming, isTrue);
    expect(lyrics.lines[0].words![1].time, const Duration(milliseconds: 368));
    expect(lyrics.lines[1].words![1].time, const Duration(milliseconds: 7070));
    expect(lyrics.lines[1].words![1].text, 'G');
  });

  group('同时间戳多行', () {
    test('两行连写时第二行作为翻译，不再多出一句重复歌词', () {
      final lyrics = LyricParser.parseLrc('''
[00:15.03]悴んだ心
[00:15.03]憔悴的心
''');

      expect(lyrics.lines, hasLength(1));
      expect(lyrics.lines.single.text, '悴んだ心');
      expect(lyrics.lines.single.translation, '憔悴的心');
    });

    test('三行连写时第三行另起一行，不被吞掉', () {
      final lyrics = LyricParser.parseLrc('''
[00:15.03]悴んだ心
[00:15.03]憔悴的心
[00:15.03]shi zu n da ko ko ro
''');

      expect(lyrics.lines, hasLength(2));
      expect(lyrics.lines.first.translation, '憔悴的心');
      expect(lyrics.lines.last.text, 'shi zu n da ko ko ro');
      expect(lyrics.lines.last.translation, isNull);
    });

    test('两行连写仍然只挂翻译', () {
      final lyrics = LyricParser.parseLrc('''
[00:15.03]沈むように
[00:15.03]像要沉下去一般
''');

      expect(lyrics.lines, hasLength(1));
      expect(lyrics.lines.single.translation, '像要沉下去一般');
    });
  });

  group('attachParallelText', () {
    test('按时间戳挂上翻译', () {
      final main = LyricParser.parseLrc('''
[00:12.00]沈むように
[00:16.00]溶けてゆく
''');
      final merged = LyricParser.attachParallelText(
        main,
        translation: '''
[00:12.00]像要沉下去一般
[00:16.00]渐渐融化
''',
      );

      expect(merged.lines[0].translation, '像要沉下去一般');
      expect(merged.lines[1].translation, '渐渐融化');
    });

    test('时间戳差 80ms 内仍按最近一行挂载', () {
      final main = LyricParser.parseLrc('[00:12.00]原文');
      final merged = LyricParser.attachParallelText(
        main,
        translation: '[00:12.06]译文',
      );
      expect(merged.lines.single.translation, '译文');
    });

    test('差得太远时宁可留空也不错行', () {
      final main = LyricParser.parseLrc('[00:12.00]原文');
      final merged = LyricParser.attachParallelText(
        main,
        translation: '[00:13.50]别的句子',
      );
      expect(merged.lines.single.translation, isNull);
    });

    test('没有附加文本时原样返回', () {
      final main = LyricParser.parseLrc('[00:12.00]原文');
      final merged = LyricParser.attachParallelText(main);
      expect(identical(merged, main), isTrue);
    });
  });
}
