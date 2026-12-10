import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/features/lyric/domain/lyric.dart';
import 'package:koyze/features/lyric/presentation/lyric_provider.dart';
import 'package:koyze/features/lyric/presentation/lyric_view.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/settings/presentation/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 逐字歌词的动画缓存：动画已安定的词（唱完落定 / 尚未起振）必须跨帧复用
/// 同一个 Widget 实例，让框架的 updateChild 跳过子树重建；正在唱的词照常
/// 逐帧解算。这里验证的就是这两条契约——缓存命中时实例不变，缓存该失效
/// 时（seek 跳变）实例重建。
///
/// 时间轴约定（与 lyric_highlight_color_test 一致）：歌词偏移 +300ms，
/// 歌词位置 = 播放位置 - 300。逐字行从 5s 开始，词窗：第@5s、二@6s、句@7s
/// （无显式 duration，词尾按下一词起点 / +400ms 估算）。
void main() {
  const offsetMs = 300;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      LyricOffsetNotifier.storageKey: offsetMs,
    });
    StorageService.resetInstanceForTesting();
    await StorageService.instance;
  });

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

  // 播放 7000ms → 歌词位置 6700ms：第（唱完落定）、二（正在唱）、句（尚未起振）。
  const settledPos = Duration(milliseconds: 7000);

  Widget harness({required Duration position}) {
    return ProviderScope(
      overrides: [
        currentLyricLoadProvider.overrideWith(
          () => _StubLyricNotifier(LyricLoadState(lyrics: withWordTiming())),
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
        // 暂停：_KtvLyricLine 的 ticker 不启动，_local 冻结在外部位置，
        // 帧与帧之间只有「父级强制重建」，缓存行为才可断言。
        isPlayingProvider.overrideWithValue(const AsyncData(false)),
      ],
      child: MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF1DB954),
            brightness: Brightness.dark,
          ),
        ),
        home: const Scaffold(
          body: SizedBox(height: 340, child: LyricView(isFullScreen: true)),
        ),
      ),
    );
  }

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

  Color? effectiveColorOf(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text)).text.style?.color;

  Text wordText(WidgetTester tester, String data) =>
      tester.widget<Text>(find.text(data));

  testWidgets('安定的词跨帧复用同一实例，正在唱的词照常重建', (tester) async {
    await tester.pumpWidget(harness(position: settledPos));
    // 等切行缩放动画与定位滚动结束，字号稳定后缓存才不再被整批作废。
    await tester.pumpAndSettle();

    // 第：唱完落定（fill=1、上浮到顶）；句：尚未起振（fill=0）。
    final diBefore = wordText(tester, '第');
    final juBefore = wordText(tester, '句');
    // 二：正在唱（fill≈0.7，暗色底 + 裁剪亮色两层）。
    final erBefore = tester.widgetList<Text>(find.text('二')).first;

    // 位置前进 50ms（漂移 < 250ms 不对齐 _local），强制父级重建这一行。
    await advanceTo(tester, 7050);

    expect(
      wordText(tester, '第'),
      same(diBefore),
      reason: '唱完落定的词外观已固定，必须复用缓存实例跳过重建',
    );
    expect(
      wordText(tester, '句'),
      same(juBefore),
      reason: '尚未起振的词外观已固定，必须复用缓存实例跳过重建',
    );
    expect(
      tester.widgetList<Text>(find.text('二')).first,
      isNot(same(erBefore)),
      reason: '正在唱的词每帧都要重新解算，不能被缓存冻住',
    );
  });

  testWidgets('seek 跳变后缓存作废，词实例全部重建', (tester) async {
    await tester.pumpWidget(harness(position: settledPos));
    await tester.pumpAndSettle();

    final diBefore = wordText(tester, '第');

    // 跳到 8000ms：漂移 1000ms > 250ms，_local 对齐、缓存清空。
    await advanceTo(tester, 8000);

    expect(
      wordText(tester, '第'),
      isNot(same(diBefore)),
      reason: '位置跳变后旧缓存全部作废，不能复用跳变前的实例',
    );
  });

  testWidgets('缓存路径的渲染颜色与逐帧解算一致', (tester) async {
    await tester.pumpWidget(harness(position: settledPos));
    await tester.pumpAndSettle();

    final theme = Theme.of(tester.element(find.byType(LyricView)));
    // 第：fill=1 → 强调色；句：fill=0 → 暗色（不是强调色）。
    expect(effectiveColorOf(tester, '第'), theme.colorScheme.primary);
    expect(effectiveColorOf(tester, '句'), isNot(theme.colorScheme.primary));
  });
}

/// 只暴露固定状态的 LyricNotifier，避免测试触发真实的歌词请求。
class _StubLyricNotifier extends LyricNotifier {
  _StubLyricNotifier(LyricLoadState initial)
    : super((_) async => Lyrics.empty()) {
    publish(initial);
  }

  @override
  Future<void> select(MusicItem? music, {bool force = false}) async {}
}
