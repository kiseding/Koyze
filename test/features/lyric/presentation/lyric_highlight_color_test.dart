import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/theme/app_colors.dart';
import 'package:koyze/features/lyric/domain/lyric.dart';
import 'package:koyze/features/lyric/presentation/interlude_dots.dart';
import 'package:koyze/features/lyric/presentation/lyric_provider.dart';
import 'package:koyze/features/lyric/presentation/lyric_view.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 只暴露固定状态的 LyricNotifier，避免测试触发真实的歌词请求。
class _StubLyricNotifier extends LyricNotifier {
  _StubLyricNotifier(LyricLoadState initial)
    : super((_) async => Lyrics.empty()) {
    publish(initial);
  }

  @override
  Future<void> select(MusicItem? music, {bool force = false}) async {}
}

void main() {
  const accent = Color(0xFF1DB954);
  const offsetMs = 300;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      LyricOffsetNotifier.storageKey: offsetMs,
    });
    StorageService.resetInstanceForTesting();
    await StorageService.instance;
  });

  Widget harness({
    required Lyrics lyrics,
    Duration position = const Duration(seconds: 7),
    Brightness brightness = Brightness.dark,
  }) {
    return ProviderScope(
      overrides: [
        currentLyricLoadProvider.overrideWith(
          () => _StubLyricNotifier(LyricLoadState(lyrics: lyrics)),
        ),
        currentMusicProvider.overrideWithValue(
          MusicItem(
            id: 't1',
            name: '歌',
            singer: '手',
            duration: const Duration(seconds: 200),
            source: 'local',
          ),
        ),
        seekProvider.overrideWithValue((duration) async {}),
        playerPositionProvider.overrideWith(
          () => PositionNotifier()..update(position),
        ),
        isPlayingProvider.overrideWithValue(const AsyncData(false)),
      ],
      child: MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          brightness: brightness,
          colorScheme: ColorScheme.fromSeed(
            seedColor: accent,
            brightness: brightness,
          ),
        ),
        home: const Scaffold(
          body: SizedBox(height: 340, child: LyricView(isFullScreen: true)),
        ),
      ),
    );
  }

  Lyrics withWordTiming() => const Lyrics(
    raw: '',
    lines: [
      LyricLine(time: Duration.zero, text: '第一句'),
      LyricLine(
        time: Duration(seconds: 5),
        text: '第二句',
        words: [
          LyricWord(time: Duration(seconds: 5), text: '第'),
          LyricWord(time: Duration(seconds: 6), text: '二'),
          LyricWord(time: Duration(seconds: 7), text: '句'),
        ],
      ),
    ],
  );

  Lyrics plain() => const Lyrics(
    raw: '',
    lines: [
      LyricLine(time: Duration.zero, text: '第一句'),
      LyricLine(time: Duration(seconds: 5), text: '第二句'),
    ],
  );

  // 取实际渲染样式，包含继承、动画插值及 Text 自己指定的颜色。
  Color? effectiveColorOf(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text)).text.style?.color;

  Future<void> advanceTo(WidgetTester tester, int milliseconds) async {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LyricView)),
      listen: false,
    );
    container
        .read(playerPositionProvider.notifier)
        .update(Duration(milliseconds: milliseconds));
    await tester.pump();
  }

  testWidgets('开唱后的当前行使用主题强调色', (tester) async {
    await tester.pumpWidget(harness(lyrics: plain()));
    await tester.pump();

    final theme = Theme.of(tester.element(find.byType(LyricView)));
    expect(
      effectiveColorOf(tester, '第二句'),
      theme.colorScheme.primary,
      reason: '当前行文字必须是主题 primary（强调色）',
    );
  });

  testWidgets('非当前行不是强调色', (tester) async {
    await tester.pumpWidget(harness(lyrics: plain()));
    await tester.pump();

    final theme = Theme.of(tester.element(find.byType(LyricView)));
    final other = effectiveColorOf(tester, '第一句');
    expect(other, isNotNull);
    expect(
      other,
      isNot(theme.colorScheme.primary),
      reason: '非当前行不该和当前行同色，否则看不出当前位置',
    );
  });

  testWidgets('到逐字行开唱后才启用逐字高亮', (tester) async {
    await tester.pumpWidget(
      harness(lyrics: withWordTiming(), position: const Duration(seconds: 3)),
    );
    await tester.pump();
    expect(effectiveColorOf(tester, '第二句'), Colors.white);
    expect(find.text('第'), findsNothing);

    await advanceTo(tester, 7000);

    final theme = Theme.of(tester.element(find.byType(LyricView)));
    // 逐字行会把每个字拆成独立的 Text。已唱的字应带强调色。
    final wordTexts = tester
        .widgetList<Text>(find.byType(Text))
        .where((t) => const ['第', '二', '句'].contains(t.data))
        .toList();
    expect(wordTexts, isNotEmpty, reason: '逐字行应渲染出单个字的 Text');

    final hasAccent = wordTexts.any(
      (t) => t.style?.color == theme.colorScheme.primary,
    );
    expect(hasAccent, isTrue, reason: '逐字歌词必须至少有一个字用强调色，否则 KTV 效果失效');
  });

  testWidgets('浅色主题下逐字高亮不退化为黑色', (tester) async {
    await tester.pumpWidget(
      harness(lyrics: withWordTiming(), brightness: Brightness.light),
    );
    await tester.pump();

    final theme = Theme.of(tester.element(find.byType(LyricView)));
    final wordTexts = tester
        .widgetList<Text>(find.byType(Text))
        .where((t) => const ['第', '二', '句'].contains(t.data))
        .toList();
    expect(wordTexts, isNotEmpty);

    expect(
      wordTexts.any((t) => t.style?.color == theme.colorScheme.primary),
      isTrue,
      reason: '浅色主题下强调色仍应是主题 primary，而不是纯黑',
    );
    expect(
      wordTexts.any((t) => t.style?.color == Colors.black),
      isFalse,
      reason: '不应出现硬编码的黑色，那会盖掉主题色',
    );
  });

  testWidgets('普通歌词提前滚到下一句，等起唱时间到了才变色', (tester) async {
    await tester.pumpWidget(
      harness(lyrics: plain(), position: const Duration(seconds: 2)),
    );
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.byType(LyricView)));
    final accent = theme.colorScheme.primary;
    final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
    final initialOffset = scroll.offset;
    final dots = find.byType(InterludeDots);
    final dotsState = tester.state(dots);

    // 本行从 0 开始，下一行 5s。两者都受 +300ms 歌词偏移校准。
    await advanceTo(tester, 2250 + offsetMs - 1);
    expect(effectiveColorOf(tester, '第一句'), accent);
    expect(scroll.offset, initialOffset);

    await advanceTo(tester, 2250 + offsetMs);
    expect(effectiveColorOf(tester, '第二句'), Colors.white);
    // 滚动在帧尾发起，下一帧起才开始计时。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final upcomingOffset = scroll.offset;
    expect(upcomingOffset, greaterThan(initialOffset));
    expect(effectiveColorOf(tester, '第一句'), isNot(accent));
    expect(tester.state(dots), same(dotsState));
    expect(
      tester.widget<InterludeDots>(dots).start,
      const Duration(milliseconds: 2250),
    );
    expect(tester.widget<InterludeDots>(dots).end, const Duration(seconds: 5));

    await advanceTo(tester, 5000 + offsetMs - 1);
    expect(effectiveColorOf(tester, '第二句'), Colors.white);

    await advanceTo(tester, 5000 + offsetMs);
    await tester.pumpAndSettle();
    expect(effectiveColorOf(tester, '第二句'), accent);
    expect(scroll.offset, upcomingOffset);
    expect(dots, findsNothing);

    await advanceTo(tester, 5000 + offsetMs - 1);
    expect(effectiveColorOf(tester, '第二句'), Colors.white);
  });

  testWidgets('起点为零的首句也按校准时间高亮', (tester) async {
    await tester.pumpWidget(harness(lyrics: plain(), position: Duration.zero));
    await tester.pump();

    final theme = Theme.of(tester.element(find.byType(LyricView)));
    final inactive = AppColors.textPrimary.withValues(alpha: 0.35);
    expect(effectiveColorOf(tester, '第一句'), inactive);

    await advanceTo(tester, offsetMs);
    await tester.pumpAndSettle();
    expect(effectiveColorOf(tester, '第一句'), theme.colorScheme.primary);

    await advanceTo(tester, offsetMs - 1);
    expect(effectiveColorOf(tester, '第一句'), inactive);
  });

  testWidgets('歌词为空时不抛异常', (tester) async {
    await tester.pumpWidget(harness(lyrics: Lyrics.empty()));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
