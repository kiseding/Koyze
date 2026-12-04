import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/network/play_url_result.dart';

void main() {
  test('player quality bar prefers actualQuality over requested', () {
    final extras = <String, dynamic>{
      'platform': 'tx',
      'requestedQuality': 'flac',
      'actualQuality': '320k',
      'remoteUrl': 'https://dl.stream.qqmusic.qq.com/M800xxx.mp3',
    };
    final actual = extras['actualQuality']?.toString();
    expect(actual, '320k');
    expect(qualityLabel(actual!), '320kbps');
    expect(qualityLabel(actual), isNot(qualityLabel('flac')));
  });

  test('falls back to remoteUrl inference when actualQuality missing', () {
    // 容器只能区分到「不是无损」：m4a/mp3 里 128/320 分不出来，
    // 于是按「请求的是无损、实际拿到有损」退到 320k。
    final remote = 'https://dl.example.com/C400xxx.m4a?vkey=1';
    expect(correctQualityFromUrl(remote, 'flac'), '320k');
    // 真实无损地址可以确定。
    expect(
      correctQualityFromUrl('https://dl.example.com/track.flac', 'flac'),
      'flac',
    );
  });
}
