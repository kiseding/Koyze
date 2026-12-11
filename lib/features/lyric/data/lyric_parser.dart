import '../domain/lyric.dart';

class _ParsedLine {
  final Duration time;
  final String text;
  final List<LyricWord>? words;
  const _ParsedLine({required this.time, required this.text, this.words});
}

class LyricParser {
  /// 是否包含逐字时间标签（LRCX / QRC / YRC 风格）。
  static bool hasWordTiming(String raw) {
    if (raw.isEmpty) return false;
    // LRCX: <0,180>字 或 <12,34,0>
    if (RegExp(r'<-?\d+,-?\d+(?:,-?\d+)?>').hasMatch(raw)) return true;
    // QRC: <mm:ss.xx>字 或 <mm:ss.xxx,ddd>
    if (RegExp(r'<\d{2}:\d{2}\.\d{2,3}(?:,\d+)?>').hasMatch(raw)) return true;
    // 逐字格式每行至少两个这样的时间标签。普通 LRC 里偶尔出现一对括号
    // 数字（吉他谱、译注），不能因此把整份歌词切到逐字解析器。
    // 覆盖两种括号写法：QRC 的 `(start,dur)`，以及网易 YRC 的
    // `(start,dur,extra)`（每行形如 `[start,dur](s,d,0)字(s,d,0)字`）。
    if (RegExp(
      r'\[\d+,\d+\][^\n]*(?:\(\d+,\d+(?:,\d+)?\)[^\n]*){2}',
    ).hasMatch(raw)) {
      return true;
    }
    // 三段式 `(start,dur,extra)` 是 YRC 独有的写法，出现一次就足以判定；
    // 普通 LRC 的译注不会是「三个逗号分隔的纯数字」。
    if (RegExp(r'\(\d+,\d+,\d+\)').hasMatch(raw)) return true;
    return false;
  }

  static Lyrics parseLrc(String lrc) {
    final lines = <LyricLine>[];
    final List<String> lineList = lrc.split('\n');
    final offset = _parseOffset(lrc);
    // 头部带 scale 标记的逐字歌词，字级时间戳的缩放系数在标记里。
    final hasTimingScale = RegExp(
      r'\[kuwo\s*:',
      caseSensitive: false,
    ).hasMatch(lrc);
    final timingScale = _parseTimingScale(lrc);

    final parsedLines = <_ParsedLine>[];
    for (final line in lineList) {
      if (_isCreditLine(_lineBody(line))) continue;
      final parsed = _parseLrcLine(
        line,
        hasTimingScale: hasTimingScale,
        timingScale: timingScale,
      );
      if (parsed != null) {
        parsedLines.add(parsed);
      }
    }

    // 应用 [offset:±ms]；字级时间优先作为行时间（酷我行戳常为 00:00）
    final adjusted = parsedLines.map((p) {
      var t = p.time + offset;
      List<LyricWord>? words = p.words;
      if (words != null && words.isNotEmpty) {
        words = [
          for (final w in words)
            LyricWord(
              time: w.time + offset,
              text: w.text,
              duration: w.duration,
            ),
        ];
        final firstWord = words.first.time;
        // 行时间明显落后于首字（含行戳为 0）时以首字为准
        // 带 scale 标记的格式行戳常为 00:00，行时间以首字为准，不能反过来抬。
        if (!hasTimingScale && firstWord > t) {
          t = firstWord;
        }
      }
      if (t < Duration.zero) t = Duration.zero;
      return _ParsedLine(time: t, text: p.text, words: words);
    }).toList();

    adjusted.sort((a, b) => a.time.compareTo(b.time));
    if (hasTimingScale) _clampWordsToNextLine(adjusted);

    int i = 0;
    while (i < adjusted.length) {
      final current = adjusted[i];
      String? translation;

      // 同一时间戳连写的多行是「原文 / 翻译」。日语歌词尤其常见：
      // 两行的行首时间戳完全一样，逐行读会变成两句同时高亮的重复歌词。
      // 只取紧随其后的第一行作为翻译，再多出来的保持原样另起一行。
      var cursor = i + 1;
      while (cursor < adjusted.length &&
          adjusted[cursor].time == current.time &&
          adjusted[cursor].text != current.text) {
        if (translation == null) {
          translation = adjusted[cursor].text;
        } else {
          break;
        }
        cursor++;
      }
      i = cursor;

      lines.add(
        LyricLine(
          time: current.time,
          text: current.text,
          translation: translation,
          words: current.words,
        ),
      );
    }

    return Lyrics(raw: lrc, lines: lines);
  }

  /// 把字级时间轴末尾超出行边界的那一段收回到下一行开始之前。
  ///
  /// 带 scale 头部标记的逐字歌词里，一行的最后一个字常常带一个跨到下行的
  /// 时长；不收边的话两行会同时高亮。
  static void _clampWordsToNextLine(List<_ParsedLine> lines) {
    for (var i = 0; i + 1 < lines.length; i++) {
      final words = lines[i].words;
      if (words == null || words.isEmpty) continue;
      final last = words.last;
      final duration = last.duration;
      if (duration == null || last.time + duration <= lines[i + 1].time) {
        continue;
      }
      final available = lines[i + 1].time - last.time;
      words[words.length - 1] = LyricWord(
        time: last.time,
        text: last.text,
        duration: available > Duration.zero ? available : Duration.zero,
      );
    }
  }

  /// LRC 全局偏移，如 `[offset:500]` / `[offset:-200]`
  static Duration _parseOffset(String raw) {
    final m = RegExp(
      r'\[offset\s*:\s*(-?\d+)\]',
      caseSensitive: false,
    ).firstMatch(raw);
    if (m == null) return Duration.zero;
    final ms = int.tryParse(m.group(1) ?? '') ?? 0;
    return Duration(milliseconds: ms);
  }

  /// 逐字歌词头部的 scale 标记，形如 `[<tag>:12345]`，值是八进制。
  ///
  /// 这是**歌词文件格式**的一部分（LRCX 的头部标签），不是平台判断：任何
  /// 平台只要吐出这种格式的歌词，都按同一套规则解析。
  static final RegExp _timingScalePattern = RegExp(
    r'\[kuwo\s*:\s*([^\]]+)\]',
    caseSensitive: false,
  );
  static final RegExp _lrcTagPattern = RegExp(
    r'\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]',
  );
  static final RegExp _msTagPattern = RegExp(r'\[\d+\]');
  static final RegExp _rangeTagPattern = RegExp(r'\[\d+\s*,\s*\d+\]');
  static final RegExp _yrcWordTagPattern = RegExp(
    r'\(\d+\s*,\s*\d+\s*,\s*\d+\)',
  );
  static final RegExp _qrcWordTagPattern = RegExp(r'\(\d+\s*,\s*\d+\)');
  static final RegExp _angleWordTagPattern = RegExp(
    r'<-?\d+,-?\d+(?:,-?\d+)?>',
  );
  static final RegExp _clockWordTagPattern = RegExp(
    r'<\d{2}:\d{2}\.\d{2,3}(?:,\d+)?>',
  );
  static final RegExp _duetLabelPattern = RegExp(
    r'^(?:男|女|合|主歌|副歌)[:：]?$',
    caseSensitive: false,
  );
  static final RegExp _copyrightPrefixPattern = RegExp(r'^.{0,16}版权\s*[:：]');
  static final RegExp _lrcLineTimePattern = RegExp(
    r'\[(?:(\d{2}):(\d{2})\.?(\d{0,3})|(\d+))\]',
  );
  static final RegExp _scaledWordCapturePattern = RegExp(
    r'<(-?\d+),(-?\d+)(?:,-?\d+)?>([^<]*)',
  );
  static final RegExp _qrcClockCapturePattern = RegExp(
    r'<(\d{2}):(\d{2})\.(\d{2,3})(?:,(\d+))?>([^<]*)',
  );

  static (int, int)? _parseTimingScale(String raw) {
    final match = _timingScalePattern.firstMatch(raw);
    if (match == null) return null;
    final value = int.tryParse(match.group(1)!.trim(), radix: 8);
    if (value == null) return null;
    final first = value ~/ 10;
    final second = value % 10;
    return first > 0 && second > 0 ? (first, second) : null;
  }

  static String _lineBody(String line) {
    return line
        .replaceAll(_lrcTagPattern, '')
        .replaceAll(_msTagPattern, '')
        .replaceAll(_rangeTagPattern, '')
        // 括号字级标签：QRC 是 `(start,dur)`，网易 YRC 多一段 `(start,dur,extra)`。
        .replaceAll(_yrcWordTagPattern, '')
        .replaceAll(_qrcWordTagPattern, '')
        .replaceAll(_angleWordTagPattern, '')
        .replaceAll(_clockWordTagPattern, '')
        .trim();
  }

  /// 删除常见的歌词贡献者/版权署名，但保留正常歌词与对唱标签。
  ///
  /// 这份名单按「真实歌词文件里出现过的角色」维护：逐字歌词（尤其汽水 KRC、
  /// 网易 YRC）几乎都带一整套制作名单，而且每行都有字级时间，不滤掉就会
  /// 出现「制作人 : 钱雷」被逐字高亮的怪画面。
  static bool _isCreditLine(String body) {
    final text = body.trim();
    if (text.isEmpty) return false;
    if (_duetLabelPattern.hasMatch(text)) {
      return false;
    }
    if (_creditPrefixPattern.hasMatch(text)) return true;
    // 「录音作品及MV版权：…」「××版权管理方：…」这类前缀很长、不好穷举，
    // 统一按「行首 16 字内出现 版权 + 冒号」判定。
    if (_copyrightPrefixPattern.hasMatch(text)) return true;
    return false;
  }

  /// 长前缀排在前面，避免 `词` 抢在 `词版权管理方` 之前匹配掉前半截。
  static final RegExp _creditPrefixPattern = RegExp(
    '^(?:'
    '${const <String>[
      '作词人', '作词', '作曲人', '作曲', '词曲', '编曲', '制作人', '制作',
      '出品人', '出品监制', '联合出品', '出品', '监制', '混音', '母带',
      '演唱', '演奏', '和声', '吉他', '贝斯', '键盘', '弦乐',
      '人声录音室', '人声录音', '人声编辑', '人声', '录音',
      '词版权管理方', '曲版权管理方', '版权管理方', '版权',
      '提供', '上传', '整理', '翻译', '译词', '原唱',
      '统筹', '企划', '策划', '发行', '词', '曲',
    ].join('|')}'
    r')(?:\s*[:：-]\s*|\s+)[^，。；;]{1,40}$',
    caseSensitive: false,
  );

  static _ParsedLine? _parseLrcLine(
    String line, {
    required bool hasTimingScale,
    required (int, int)? timingScale,
  }) {
    // 这种格式允许只用毫秒的行标记，如 `[12345]`。
    final matches = _lrcLineTimePattern.allMatches(line);

    if (matches.isEmpty) {
      return null;
    }

    final match = matches.first;
    final int milliseconds;
    if (match.group(4) != null) {
      milliseconds = int.parse(match.group(4)!);
    } else {
      final minutes = int.parse(match.group(1)!);
      final seconds = int.parse(match.group(2)!);
      final millisecondsStr = match.group(3) ?? '0';
      int fraction;
      if (millisecondsStr.isEmpty) {
        fraction = 0;
      } else if (millisecondsStr.length == 2) {
        fraction = int.parse(millisecondsStr) * 10;
      } else if (millisecondsStr.length == 1) {
        fraction = int.parse(millisecondsStr) * 100;
      } else {
        fraction = int.parse(millisecondsStr.substring(0, 3).padRight(3, '0'));
      }
      milliseconds = minutes * 60000 + seconds * 1000 + fraction;
    }

    final time = Duration(milliseconds: milliseconds);

    // 去掉全部行级时间标签后解析正文
    final body = line.replaceAll(_lrcLineTimePattern, '').trim();
    if (body.isEmpty) return null;

    final words = hasTimingScale
        ? timingScale == null
              ? null
              : _parseScaledWordTags(body, lineStart: time, scale: timingScale)
        : _parseWordTags(body, lineStart: time);
    if (words != null && words.isNotEmpty) {
      final text = words.map((w) => w.text).join();
      if (text.isEmpty) return null;
      return _ParsedLine(time: time, text: text, words: words);
    }

    // 无有效字级标签：剥离残留尖括号标签
    final text = body
        .replaceAll(_angleWordTagPattern, '')
        .replaceAll(_clockWordTagPattern, '')
        .trim();
    if (text.isEmpty) return null;
    return _ParsedLine(time: time, text: text);
  }

  /// 解析带 scale 缩放的字级标签 `<start,duration,?>`。
  static List<LyricWord>? _parseScaledWordTags(
    String body, {
    required Duration lineStart,
    required (int, int) scale,
  }) {
    final matches = _scaledWordCapturePattern.allMatches(body).toList();
    if (matches.isEmpty) return null;

    final words = <LyricWord>[];
    for (final match in matches) {
      final text = match.group(3) ?? '';
      if (text.isEmpty) continue;
      final first = int.parse(match.group(1)!);
      final second = int.parse(match.group(2)!);
      final relativeStart = ((first + second) / (scale.$1 * 2)).abs();
      final relativeEnd =
          relativeStart + ((first - second) / (scale.$2 * 2)).abs();
      final startMs = relativeStart.round();
      final endMs = relativeEnd.round();

      if (words.isNotEmpty) {
        final previous = words.last;
        final previousStart =
            previous.time.inMilliseconds - lineStart.inMilliseconds;
        final previousEnd =
            previousStart + (previous.duration?.inMilliseconds ?? 0);
        if (startMs < previousEnd) {
          final adjustedStart = previousStart.clamp(0, startMs);
          words[words.length - 1] = LyricWord(
            time: lineStart + Duration(milliseconds: adjustedStart),
            text: previous.text,
            duration: Duration(milliseconds: startMs - adjustedStart),
          );
        }
      }

      words.add(
        LyricWord(
          time: lineStart + Duration(milliseconds: startMs),
          text: text,
          duration: endMs > startMs
              ? Duration(milliseconds: endMs - startMs)
              : null,
        ),
      );
    }
    return words.isEmpty ? null : words;
  }

  /// 解析 LRCX / QRC 字级标签。
  ///
  /// 支持：
  /// - LRCX 相对：`词<0,180>语<180,200>`（start/duration 毫秒，相对行起点）
  /// - LRCX 前置：`<0,180>词<180,200>语`
  /// - QRC 时钟：`<00:12.34>字` 或 `<00:12.34,180>字`
  /// - 绝对毫秒：`<12100,180>字`（start 很大时按绝对时间）
  static List<LyricWord>? _parseWordTags(
    String body, {
    required Duration lineStart,
  }) {
    // QRC 时钟格式
    if (_qrcClockCapturePattern.hasMatch(body)) {
      final words = <LyricWord>[];
      for (final m in _qrcClockCapturePattern.allMatches(body)) {
        final minutes = int.parse(m.group(1)!);
        final seconds = int.parse(m.group(2)!);
        final ms = int.parse(m.group(3)!.padRight(3, '0'));
        final durMs = m.group(4) != null ? int.tryParse(m.group(4)!) : null;
        final text = m.group(5) ?? '';
        if (text.isEmpty) continue;
        words.add(
          LyricWord(
            time: Duration(
              minutes: minutes,
              seconds: seconds,
              milliseconds: ms,
            ),
            text: text,
            duration: durMs != null ? Duration(milliseconds: durMs) : null,
          ),
        );
      }
      return words.isEmpty ? null : words;
    }

    // LRCX / 绝对毫秒：<start,duration[,extra]>text
    if (!_scaledWordCapturePattern.hasMatch(body)) return null;

    final words = <LyricWord>[];
    final matches = _scaledWordCapturePattern.allMatches(body).toList();
    if (matches.isEmpty) return null;

    // yrc：正文以非 < 开头，且整体为「字<start,dur>」重复（字在标签前）
    final yrcLike =
        !body.trimLeft().startsWith('<') &&
        RegExp(
          r'^(?:[^<]+<-?\d+,-?\d+(?:,-?\d+)?>)+\s*[^<]*$',
        ).hasMatch(body.trim());

    if (yrcLike) {
      final yrc = RegExp(r'([^<]+)<(-?\d+),(-?\d+)(?:,-?\d+)?>');
      final yrcMatches = yrc.allMatches(body).toList();
      for (final m in yrcMatches) {
        final text = (m.group(1) ?? '').trim();
        final startMs = int.tryParse(m.group(2) ?? '') ?? 0;
        final durMs = int.tryParse(m.group(3) ?? '') ?? 0;
        if (text.isEmpty) continue;
        words.add(
          _wordFromOffset(
            lineStart: lineStart,
            startMs: startMs,
            durMs: durMs,
            text: text,
          ),
        );
      }
      // 末尾无标签的残余字
      if (yrcMatches.isNotEmpty) {
        final tail = body.substring(yrcMatches.last.end).trim();
        if (tail.isNotEmpty && words.isNotEmpty) {
          final prev = words.last;
          final start = prev.time + (prev.duration ?? Duration.zero);
          words.add(LyricWord(time: start, text: tail));
        }
      }
      return words.isEmpty ? null : words;
    }

    for (final m in matches) {
      final startMs = int.tryParse(m.group(1) ?? '') ?? 0;
      final durMs = int.tryParse(m.group(2) ?? '') ?? 0;
      final text = m.group(3) ?? '';
      if (text.isEmpty) continue;
      words.add(
        _wordFromOffset(
          lineStart: lineStart,
          startMs: startMs,
          durMs: durMs,
          text: text,
        ),
      );
    }
    return words.isEmpty ? null : words;
  }

  static LyricWord _wordFromOffset({
    required Duration lineStart,
    required int startMs,
    required int durMs,
    required String text,
  }) {
    // Generic LRCX/YRC labels are relative to the line. Large values used by
    // converted formats may already be absolute media timestamps.
    final lineMs = lineStart.inMilliseconds;
    final Duration time;
    if (startMs >= lineMs && startMs > 10000) {
      time = Duration(milliseconds: startMs);
    } else {
      time = lineStart + Duration(milliseconds: startMs < 0 ? 0 : startMs);
    }
    return LyricWord(
      time: time,
      text: text,
      duration: durMs > 0 ? Duration(milliseconds: durMs) : null,
    );
  }

  /// 把并列的翻译歌词挂到主歌词行上。
  ///
  /// 网易把两者放在同一次响应的两个字段里（`lrc` / `tlyric`），时间戳各自
  /// 独立、不保证逐字对齐。这里按时间戳匹配：先精确命中，再退到最近的一行
  /// （容差 80ms）——两者对不上的时候宁可少显示一行，也不要把上一句的翻译
  /// 挂到这一句上。
  static Lyrics attachParallelText(Lyrics lyrics, {String? translation}) {
    final translationMap = _timeMap(translation);
    if (translationMap.isEmpty) return lyrics;

    final lines = [
      for (final line in lyrics.lines)
        line.copyWith(
          translation:
              _lookupNearest(translationMap, line.time) ?? line.translation,
        ),
    ];
    return Lyrics(raw: lyrics.raw, lines: lines);
  }

  /// LRC → 时间戳（毫秒）到文本的映射。全局 `[offset:]` 一并应用，
  /// 否则主歌词平移了、翻译没平移，两行会错开。
  static Map<int, String> _timeMap(String? lrc) {
    if (lrc == null || lrc.trim().isEmpty) return const {};
    final offsetMs = _parseOffset(lrc).inMilliseconds;
    final result = <int, String>{};
    final regExp = RegExp(r'\[(\d{2}):(\d{2})[.:](\d{2,3})\]');
    for (final raw in lrc.split('\n')) {
      final match = regExp.firstMatch(raw);
      if (match == null) continue;
      final body = raw.replaceAll(regExp, '').trim();
      if (body.isEmpty) continue;
      final fraction = match.group(3)!.padRight(3, '0').substring(0, 3);
      final ms =
          int.parse(match.group(1)!) * 60000 +
          int.parse(match.group(2)!) * 1000 +
          int.parse(fraction) +
          offsetMs;
      if (ms < 0) continue;
      result[ms] = body;
    }
    return result;
  }

  static String? _lookupNearest(Map<int, String> map, Duration time) {
    if (map.isEmpty) return null;
    final key = time.inMilliseconds;
    final exact = map[key];
    if (exact != null) return exact;
    var bestDelta = 81;
    String? best;
    for (final entry in map.entries) {
      final delta = (entry.key - key).abs();
      if (delta < bestDelta) {
        bestDelta = delta;
        best = entry.value;
      }
    }
    return best;
  }

  static Lyrics parseQrc(String qrc) {
    final content = _extractQrcContent(qrc);
    final lines = <LyricLine>[];
    final List<String> lineList = content.split('\n');
    final offset = _parseOffset(content);

    for (final line in lineList) {
      if (_isCreditLine(_lineBody(line))) continue;
      final parsed = _parseQrcLine(line, offset: offset);
      if (parsed != null) {
        lines.add(parsed);
      }
    }

    lines.sort((a, b) => a.time.compareTo(b.time));
    return Lyrics(raw: qrc, lines: lines);
  }

  static String _extractQrcContent(String raw) {
    const marker = 'LyricContent="';
    final start = raw.indexOf(marker);
    if (start < 0) return raw;
    final contentStart = start + marker.length;
    final end = raw.indexOf('"', contentStart);
    if (end < 0) return raw.substring(contentStart);
    return raw.substring(contentStart, end);
  }

  static LyricLine? _parseQrcLine(
    String line, {
    Duration offset = Duration.zero,
  }) {
    final rangeTagMatch = RegExp(
      r'^\[\s*(\d+)\s*,\s*(\d+)\s*\]',
    ).firstMatch(line);
    if (rangeTagMatch != null) {
      final startMs = int.parse(rangeTagMatch.group(1)!);
      var time = Duration(milliseconds: startMs) + offset;
      if (time < Duration.zero) time = Duration.zero;
      final textPart = line.substring(rangeTagMatch.end);
      // KRC：`[起始,时长]<字偏移,字时长,0>字`，字偏移相对行首。行首时间戳
      // 与 QRC 相同，先按尖括号标签试一次，避免正文把 `<0,280,0>` 这类
      // 标签当成歌词显示出来。
      final krcWords = _parseKrcWordTags(textPart, lineStart: time - offset);
      if (krcWords != null) {
        final words = [
          for (final w in krcWords)
            LyricWord(
              time: w.time + offset,
              text: w.text,
              duration: w.duration,
            ),
        ];
        final text = words.map((w) => w.text).join();
        if (text.trim().isNotEmpty) {
          return LyricLine(time: time, text: text, words: words);
        }
      }
      final wordsRaw = _parseQrcWordTags(textPart);
      if (wordsRaw != null && wordsRaw.isNotEmpty) {
        final words = [
          for (final w in wordsRaw)
            LyricWord(
              // QRC 的字 start 是绝对毫秒（从歌曲开始），直接用 w.time
              //（可叠加 [offset:] 全局偏移）。不要加行 time，否则双重加导致
              // 逐字高亮时间整体偏移、唱几句后逐字消失。
              time: w.time + offset,
              text: w.text,
              duration: w.duration,
            ),
        ];
        final text = words.map((w) => w.text).join();
        if (text.isNotEmpty) {
          return LyricLine(time: time, text: text, words: words);
        }
      }
      final plain = textPart
          .replaceAll(RegExp(r'\(\d+,\d+(?:,\d+)?\)'), '')
          .trim();
      if (plain.isEmpty) return null;
      return LyricLine(time: time, text: plain);
    }

    final RegExp timeRegExp = RegExp(r'\[(\d{2}):(\d{2})\.(\d{2,3})\]');
    final match = timeRegExp.firstMatch(line);
    if (match == null) return null;

    final minutes = int.parse(match.group(1)!);
    final seconds = int.parse(match.group(2)!);
    final milliseconds = int.parse(match.group(3)!.padRight(3, '0'));
    var time =
        Duration(
          minutes: minutes,
          seconds: seconds,
          milliseconds: milliseconds,
        ) +
        offset;
    if (time < Duration.zero) time = Duration.zero;

    final textPart = line.substring(match.end);
    final wordsRaw = _parseWordTags(textPart, lineStart: time - offset);
    if (wordsRaw == null || wordsRaw.isEmpty) {
      final plain = textPart.replaceAll(RegExp(r'<[^>]+>'), '').trim();
      if (plain.isEmpty) return null;
      return LyricLine(time: time, text: plain);
    }

    final words = [
      for (final w in wordsRaw)
        LyricWord(time: w.time + offset, text: w.text, duration: w.duration),
    ];
    if (words.first.time > time) {
      time = words.first.time;
    }
    final text = words.map((w) => w.text).join();
    return LyricLine(time: time, text: text, words: words);
  }

  /// 解析 KRC 字级标签：`<offset,dur,0>字`。
  ///
  /// offset 是相对行首的毫秒，行首 `[starting_ms,duration_ms]` 已是绝对时间，
  /// 所以字时间 = 行首 + offset。
  static List<LyricWord>? _parseKrcWordTags(
    String body, {
    required Duration lineStart,
  }) {
    final matches = RegExp(
      r'<(-?\d+),(-?\d+)(?:,-?\d+)?>([^<]*)',
    ).allMatches(body.replaceAll('\r', '')).toList();
    if (matches.isEmpty) return null;

    final words = <LyricWord>[];
    for (final match in matches) {
      final text = match.group(3) ?? '';
      if (text.isEmpty) continue;
      final startMs = int.tryParse(match.group(1) ?? '') ?? 0;
      final durMs = int.tryParse(match.group(2) ?? '') ?? 0;
      words.add(
        LyricWord(
          time: lineStart + Duration(milliseconds: startMs < 0 ? 0 : startMs),
          text: text,
          duration: durMs > 0 ? Duration(milliseconds: durMs) : null,
        ),
      );
    }
    return words.isEmpty ? null : words;
  }

  /// 解析 QRC / MRC / YRC 字级标签。
  ///
  /// 两种书写顺序都要支持，而且同一份歌词里可能混着：
  ///
  /// * QRC / MRC：`文字(start,dur)` —— 时间标签跟在**字后面**；
  /// * 网易 YRC：`(start,dur,extra)文字` —— 时间标签在**字前面**，还多一段。
  ///
  /// start 都是相对歌曲开头的绝对毫秒。之前只认前者，收藏里大量来自网易的歌
  /// 整份 yrc 都解析不出逐字，退化成没有高亮的一行行文本。
  static List<LyricWord>? _parseQrcWordTags(String body) {
    final reg = RegExp(r'\((\d+),(\d+)(?:,\d+)?\)');
    final matches = reg.allMatches(body).toList();
    if (matches.isEmpty) return null;

    // 首个标签紧贴行首（前面只有空白）就是「标签在字前」的 YRC 写法。
    final tagFirst = body.substring(0, matches.first.start).trim().isEmpty;

    final words = <LyricWord>[];
    int timeOf(RegExpMatch m) => int.parse(m.group(1)!);
    int durOf(RegExpMatch m) => int.parse(m.group(2)!);

    if (tagFirst) {
      for (var i = 0; i < matches.length; i++) {
        final match = matches[i];
        final textStart = match.end;
        final textEnd = i + 1 < matches.length
            ? matches[i + 1].start
            : body.length;
        if (textEnd <= textStart) continue;
        final text = body.substring(textStart, textEnd);
        final startMs = timeOf(match);
        final durMs = durOf(match);
        words.add(
          LyricWord(
            time: Duration(milliseconds: startMs),
            text: text,
            duration: durMs > 0 ? Duration(milliseconds: durMs) : null,
          ),
        );
      }
      return words.isEmpty ? null : words;
    }

    var cursor = 0;
    for (final match in matches) {
      final text = body.substring(cursor, match.start);
      cursor = match.end;
      if (text.isEmpty) continue;
      final startMs = timeOf(match);
      final durMs = durOf(match);
      words.add(
        LyricWord(
          time: Duration(milliseconds: startMs),
          text: text,
          duration: durMs > 0 ? Duration(milliseconds: durMs) : null,
        ),
      );
    }
    final tail = body.substring(cursor);
    if (tail.isNotEmpty && words.isNotEmpty) {
      final last = words.last;
      words.add(
        LyricWord(
          time: last.time + (last.duration ?? Duration.zero),
          text: tail,
        ),
      );
    }
    return words.isEmpty ? null : words;
  }
}
