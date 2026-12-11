import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/updates/domain/update_service.dart';

void main() {
  group('版本号比较', () {
    test('主版本更新', () {
      expect(UpdateService.compareVersions('4.3.0', '4.2.0'), greaterThan(0));
    });

    test('段落数不同按 0 补齐', () {
      expect(UpdateService.compareVersions('4.2', '4.2.0'), 0);
      expect(UpdateService.compareVersions('4.2.1', '4.2'), greaterThan(0));
    });

    test('补丁号更新', () {
      expect(UpdateService.compareVersions('4.2.1', '4.2.0'), greaterThan(0));
      expect(UpdateService.compareVersions('4.1.9', '4.2.0'), lessThan(0));
    });
  });

  group('发行包地址校验', () {
    test('允许受信任的 GitHub HTTPS 地址', () {
      expect(
        UpdateService.isTrustedReleaseUrl(
          'https://github.com/kiseding/Koyze/releases/download/v7.1.3/Koyze-7.1.3.apk',
        ),
        isTrue,
      );
      expect(
        UpdateService.isTrustedReleaseUrl(
          'https://objects.githubusercontent.com/github-production-release-asset/app.apk',
        ),
        isTrue,
      );
    });

    test('拒绝明文 HTTP、非白名单域名和带凭据的 URL', () {
      expect(
        UpdateService.isTrustedReleaseUrl(
          'http://github.com/kiseding/Koyze/releases/download/v7.1.3/Koyze-7.1.3.apk',
        ),
        isFalse,
      );
      expect(
        UpdateService.isTrustedReleaseUrl('https://evil.com/app.apk'),
        isFalse,
      );
      expect(
        UpdateService.isTrustedReleaseUrl('https://u:p@github.com/app.apk'),
        isFalse,
      );
    });
  });
}
