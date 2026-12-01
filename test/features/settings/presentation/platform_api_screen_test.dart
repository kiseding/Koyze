import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/settings/presentation/platform_api_screen.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';

void main() {
  testWidgets('平台接口页按平台切换并展开接口详情', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const PlatformApiScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // 默认展示第一个平台 QQ，四个平台都可切换。
    expect(find.text('QQ'), findsOneWidget);
    expect(find.text('酷我'), findsOneWidget);
    expect(find.text('网易'), findsOneWidget);
    expect(find.text('酷狗'), findsOneWidget);
    expect(find.text('QQ音乐'), findsOneWidget);

    await tester.tap(find.text('酷我'));
    await tester.pumpAndSettle();
    expect(find.text('酷我音乐'), findsOneWidget);

    // 展开搜索接口：参数名与备注都应该出现。
    final card = find.byKey(const ValueKey('platform-api-kw-search'));
    await tester.tapAt(tester.getTopLeft(card) + const Offset(40, 30));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -280));
    await tester.pumpAndSettle();
    expect(find.text('参数'), findsOneWidget);
    expect(find.text('client'), findsOneWidget);
    expect(find.text('all'), findsOneWidget);
    expect(find.text('搜索、专辑、歌单搜索共用一个 /r.s 接口，靠 st / ft 参数区分。'), findsOneWidget);
    expect(find.text('rn 有隐藏上限：传 100 及以上反而只返回 10 首。'), findsOneWidget);
  });
}
