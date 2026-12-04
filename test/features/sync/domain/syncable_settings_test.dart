import 'package:flutter_test/flutter_test.dart';

import 'package:koyze/features/sync/domain/syncable_settings.dart';

/// 同步设置目录的护栏。
///
/// 目录是上传与下发共用的唯一清单：任何一端按目录走、另一端硬编码，就会
/// 出现「A 改了传上去、B 收到不认识」的静默丢数据。所以这里把几件事钉死：
/// 键不重复、可同步键与仅本地键不重叠、类型校验真的会拒绝脏值。
void main() {
  test('同步键不重复', () {
    final keys = kSyncableSettings.map((setting) => setting.key).toList();
    expect(keys.toSet().length, keys.length, reason: '出现过重复的同步键');
  });

  test('可同步键与仅本地键不重叠', () {
    final overlap = kSyncableSettingKeys.intersection(kLocalOnlySettingKeys);
    expect(
      overlap,
      isEmpty,
      reason: '同一个键既标了可同步又标了仅本地，行为取决于谁先判断：$overlap',
    );
  });

  test('均衡器明确不参与同步', () {
    expect(kSyncableSettingKeys.contains(kEqualizerSyncKey), isFalse);
    expect(kLocalOnlySettingKeys.contains(kEqualizerSyncKey), isTrue);
  });

  test('每个可同步键都带展示名', () {
    for (final setting in kSyncableSettings) {
      expect(setting.label.trim(), isNotEmpty, reason: '${setting.key} 缺少展示名');
    }
  });

  group('decode 拒绝脏值', () {
    final toggle = kSyncableSettings.firstWhere(
      (setting) => setting.kind == SyncSettingKind.toggle,
    );
    final choice = kSyncableSettings.firstWhere(
      (setting) => setting.kind == SyncSettingKind.choice && setting.allowedValues != null,
    );
    final number = kSyncableSettings.firstWhere(
      (setting) => setting.kind == SyncSettingKind.number,
    );

    test('开关只认 true/false', () {
      expect(toggle.decode('true'), 'true');
      expect(toggle.decode('false'), 'false');
      expect(toggle.decode('1'), isNull);
      expect(toggle.decode('yes'), isNull);
      expect(toggle.decode('   '), isNull);
    });

    test('枚举只认白名单', () {
      expect(choice.decode(choice.allowedValues!.first), choice.allowedValues!.first);
      expect(choice.decode('__not_a_value__'), isNull);
    });

    test('数值只认可解析的数字', () {
      expect(number.decode('0.65'), '0.65');
      expect(number.decode('-6'), '-6');
      expect(number.decode('abc'), isNull);
    });

    test('整数值的浮点写法归一成整数', () {
      // 整数字段（预缓存曲目数、歌词入场动画）在别的客户端可能被序列化成
      // `3.0`；不归一的话 decode 放行、setter 的 int.tryParse 却会丢掉它。
      final count = kSyncableSettings.firstWhere(
        (setting) => setting.key == 'precache_recent_count',
      );
      expect(count.decode('3.0'), '3');
      expect(count.decode('12.000'), '12');
      expect(count.decode('3'), '3');
      // 非整数的数值仍有字段保留小数（不在这里强行取整）。
      expect(number.decode('0.6499'), '0.6499');
    });

    test('没有固定白名单的枚举放行任意非空值', () {
      // 默认搜索来源的合法取值随用户导入的平台变化，不能写死白名单；
      // 这里只做非空校验，具体合法性交给 setter。
      final open = kSyncableSettings.firstWhere(
        (setting) =>
            setting.kind == SyncSettingKind.choice &&
            setting.allowedValues == null,
      );
      expect(open.key, 'default_search_platform');
      expect(open.decode('tx'), 'tx');
      expect(open.decode('  kg  '), 'kg');
      expect(open.decode(''), isNull);
      expect(open.decode('   '), isNull);
    });
  });
}
