import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/music_source/platform/configured_platform.dart';
import 'package:koyze/core/music_source/platform/platform_api_config.dart';
import 'package:koyze/core/music_source/platform/platform_artwork.dart';
import 'package:koyze/core/music_source/platform/platform_manager.dart';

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

  test('平台管理器只对声明了规则的来源改写封面', () {
    const thumbnail = 'https://img.example.com/240/album/a.jpg';
    final configured = ConfiguredPlatform(api: const PlatformApi(
      platformId: 'demo',
      name: 'Demo',
      shortName: 'Demo',
      baseUrl: 'https://api.example.com',
      referer: '',
      userAgent: '',
      calls: [],
      artwork: PlatformApiArtwork(
        upgrades: [PlatformApiArtworkRule(pattern: '/240/', replace: '/1000/')],
        fallbacks: [PlatformApiArtworkRule(pattern: '/240/', replace: '/120/')],
      ),
    ));
    final manager = PlatformManager(platforms: [configured]);
    addTearDown(configured.dispose);

    expect(manager.upgradedArtwork('demo', thumbnail),
        'https://img.example.com/1000/album/a.jpg');
    expect(manager.artworkVariants('demo', thumbnail), [
      'https://img.example.com/1000/album/a.jpg',
      thumbnail,
      'https://img.example.com/120/album/a.jpg',
    ]);
    expect(manager.upgradedArtwork('other', thumbnail), isNull);
    expect(manager.artworkVariants('other', thumbnail), [thumbnail]);
  });

  test('artwork rewrite rules reject non-https or undeclared hosts', () {
    const src = 'https://img.example.com/200/a.jpg';
    const unsafeRules = PlatformApiArtwork(
      hosts: ['img.example.com'],
      upgrades: [
        PlatformApiArtworkRule(
          pattern: '^https://img\\.example\\.com/.*',
          replace: 'file:///etc/passwd',
        ),
        PlatformApiArtworkRule(
          pattern: '^https://img\\.example\\.com/.*',
          replace: 'http://127.0.0.1/a.jpg',
        ),
        PlatformApiArtworkRule(
          pattern: '^https://img\\.example\\.com/(.*)',
          replace: r'https://evil.example/steal?u=$1',
        ),
      ],
      fallbacks: [
        PlatformApiArtworkRule(
          pattern: '^https://img\\.example\\.com/(.*)',
          replace: r'https://evil.example/fallback?u=$1',
        ),
      ],
    );

    expect(upgradedArtworkUrl(src, unsafeRules), isNull);
    expect(artworkVariantUrls(src, unsafeRules), [src]);
  });
}
