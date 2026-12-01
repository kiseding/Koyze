import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_json.dart';

void main() {
  group('响应路径', () {
    const payload = {
      'data': {
        'lists': [
          {
            'name': 'A',
            'singers': [
              {'name': '甲'},
              {'name': '乙'},
            ],
            'album': {'name': '专辑一'},
            'id': 12,
          },
          {'name': 'B', 'id': 13.0},
        ],
        'info': [
          {'title': '第一张'},
        ],
      },
    };

    test('点号路径逐层取值', () {
      expect(readPlatformApiString(payload, 'data.missing.title'), '');
      expect(readPlatformApiString(payload, 'data.info[0].title'), '第一张');
      expect(readPlatformApiFirst(payload, 'data.info[0].title'), '第一张');
    });

    test('数组占位符展开并拼接', () {
      final names = readPlatformApiString(
        payload,
        'data.lists[0].singers[].name',
      );
      expect(names, '甲/乙');
    });

    test('列表路径支持根数组与嵌套数组', () {
      expect(readPlatformApiList(payload, 'data.lists'), hasLength(2));
      expect(readPlatformApiList(payload, ''), hasLength(1));
      expect(readPlatformApiList(payload, 'data.missing'), isEmpty);
    });

    test('数字去掉多余小数位', () {
      final second = readPlatformApiList(payload, 'data.lists')[1] as Map;
      expect(readPlatformApiString(second, 'id'), '13');
    });
  });

  group('封面模板', () {
    test('占位符齐全时拼出地址', () {
      expect(
        renderPlatformApiArtwork('https://img.example.com/{albummid}.jpg', {
          'albummid': 'abc',
        }),
        'https://img.example.com/abc.jpg',
      );
    });

    test('缺字段时不生成半截地址', () {
      expect(
        renderPlatformApiArtwork('https://img.example.com/{albummid}.jpg', {
          'albummid': '',
        }),
        isNull,
      );
    });

    test('协议相对地址补 https，http 升级', () {
      expect(
        normalizePlatformArtworkUrl('//img.example.com/a.jpg'),
        'https://img.example.com/a.jpg',
      );
      expect(
        normalizePlatformArtworkUrl('http://img.example.com/a.jpg'),
        'https://img.example.com/a.jpg',
      );
      expect(
        normalizePlatformArtworkUrl('ftp://img.example.com/a.jpg'),
        isNull,
      );
      expect(normalizePlatformArtworkUrl('not a url'), isNull);
    });
  });
}
