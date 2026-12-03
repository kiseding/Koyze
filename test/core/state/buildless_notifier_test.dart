import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/state/buildless_notifier.dart';

final _versionProvider = StateProvider<int>((_) => 0);

class _Counter extends BuildlessNotifier<int> {
  _Counter() : super(0);

  @override
  int build() {
    // 依赖一个可变的 provider，用来模拟「配置变了，provider 重建」。
    ref.watch(_versionProvider);
    return super.build();
  }

  void bump() => publish(value + 1);
}

final _counterProvider = NotifierProvider<_Counter, int>(_Counter.new);

void main() {
  // Riverpod 在重建前会先跑上一轮 build 注册的 onDispose。BuildlessNotifier
  // 曾把这个回调当成「实例已销毁」，于是重建之后所有 publish 都被静默丢弃，
  // 界面停在旧状态直到应用重启——用户看到的就是「改了配置要重启才生效」。
  test('provider 重建之后仍然能发布状态', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(_counterProvider, (_, _) {});

    container.read(_counterProvider.notifier).bump();
    expect(container.read(_counterProvider), 1);

    container.read(_versionProvider.notifier).state = 1;
    expect(container.read(_counterProvider), 1, reason: '重建本身不该丢状态');

    container.read(_counterProvider.notifier).bump();
    expect(container.read(_counterProvider), 2, reason: '重建之后 publish 必须仍然生效');
  });

  test('容器销毁之后发布不再生效', () {
    final notifier = _Counter();
    addTearDown(notifier.dispose);
    notifier.bump();
    expect(notifier.value, 1);

    notifier.dispose();
    notifier.bump();
    expect(notifier.value, 1, reason: '已释放的实例不该再改状态');
  });
}
