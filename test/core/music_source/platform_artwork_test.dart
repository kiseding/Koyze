import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/platform_api_catalog.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_artwork.dart';

void main() {
  group('封面尺寸规则', () {
    test('依次应用升级规则，返回第一版变化的地址', () {
      const rules = PlatformApiArtwork(
        upgrades: [
          PlatformApiArtworkRule(pattern: r'/w(\d+)/', replace: '/w500/'),
          PlatformApiArtworkRule(pattern: r'/w500/', replace: '/w1000/'),
        ],
      );

      expect(
        upgradedArtworkUrl('https://img.example.com/w120/a.jpg', rules),
        'https://img.example.com/w1000/a.jpg',
      );
    });

    test('没有规则命中时返回 null，调用方继续用原地址', () {
      const rules = PlatformApiArtwork(
        upgrades: [
          PlatformApiArtworkRule(pattern: r'/w(\d+)/', replace: '/w1000/'),
        ],
      );

      expect(upgradedArtworkUrl('https://img.example.com/a.jpg', rules), isNull);
      expect(upgradedArtworkUrl(null, rules), isNull);
      expect(upgradedArtworkUrl('https://img.example.com/a.jpg', null), isNull);
    });

    test('候选去重：升级版、原图、各条降级规则', () {
      const rules = PlatformApiArtwork(
        upgrades: [
          PlatformApiArtworkRule(pattern: r'/500/', replace: '/1000/'),
        ],
        fallbacks: [
          PlatformApiArtworkRule(pattern: r'/500/', replace: '/300/'),
          PlatformApiArtworkRule(pattern: r'/500/', replace: '/100/'),
        ],
      );

      expect(artworkVariantUrls('https://img.example.com/500/a.jpg', rules), [
        'https://img.example.com/1000/a.jpg',
        'https://img.example.com/500/a.jpg',
        'https://img.example.com/300/a.jpg',
        'https://img.example.com/100/a.jpg',
      ]);
    });

    test('替换串支持捕获组', () {
      const rules = PlatformApiArtwork(
        upgrades: [
          PlatformApiArtworkRule(
            pattern: r'(img\d)\.(\w+)/\d+/',
            replace: r'$1.$2/1000/',
          ),
        ],
      );

      expect(
        upgradedArtworkUrl('https://img1.jpg/200/a.jpg', rules),
        'https://img1.jpg/1000/a.jpg',
      );
    });

    test('没有 artwork 规则时只返回原图', () {
      expect(artworkVariantUrls('https://img.example.com/a.jpg', null), [
        'https://img.example.com/a.jpg',
      ]);
      expect(artworkVariantUrls('', null), isEmpty);
    });
  });

  group('内置平台的封面规则', () {
    String? upgrade(String platform, String url) =>
        upgradedArtworkUrl(url, platformApiFor(platform)?.artwork);

    test('四家都声明了尺寸规则', () {
      for (final id in ['tx', 'kw', 'wy', 'kg']) {
        expect(
          platformApiFor(id)?.artwork?.isEmpty,
          isFalse,
          reason: '$id 缺少 artwork 规则',
        );
      }
    });

    test('QQ 的 300 / 500 缩略图都升到 1000', () {
      expect(
        upgrade('tx', 'https://y.gtimg.cn/music/photo_new/T002R300x300M000a.jpg'),
        'https://y.gtimg.cn/music/photo_new/T002R1000x1000M000a.jpg',
      );
      expect(
        upgrade('tx', 'https://y.gtimg.cn/music/photo_new/T001R500x500M000a.jpg'),
        'https://y.gtimg.cn/music/photo_new/T001R1000x1000M000a.jpg',
      );
    });

    test('网易无论有没有 query 都换成 param=1000y1000', () {
      expect(
        upgrade('wy', 'https://p1.music.126.net/a.jpg'),
        'https://p1.music.126.net/a.jpg?param=1000y1000',
      );
      expect(
        upgrade('wy', 'https://p1.music.126.net/a.jpg?param=200y200'),
        'https://p1.music.126.net/a.jpg?param=1000y1000',
      );
    });

    test('酷狗只改宽度那一段，不动域名与专辑目录', () {
      expect(
        upgrade('kg', 'https://imge.kugou.com/stdmusic/240/20200101/a.jpg'),
        'https://imge.kugou.com/stdmusic/1000/20200101/a.jpg',
      );
    });
  });
}
