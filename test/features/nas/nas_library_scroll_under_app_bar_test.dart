import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/core/widgets/koyze_song_tile.dart';
import 'package:koyze/features/nas/domain/nas_config.dart';
import 'package:koyze/features/nas/domain/nas_kind.dart';
import 'package:koyze/features/nas/domain/nas_library_groups.dart';
import 'package:koyze/features/nas/domain/self_hosted_kind.dart';
import 'package:koyze/features/nas/presentation/nas_collection_screen.dart';
import 'package:koyze/features/nas/presentation/nas_library_screen.dart';
import 'package:koyze/features/nas/presentation/nas_provider.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/features/subsonic/domain/subsonic_config.dart';
import 'package:koyze/features/subsonic/presentation/subsonic_library_screen.dart';
import 'package:koyze/features/subsonic/presentation/subsonic_provider.dart';
import 'package:koyze/l10n/app_strings.dart';

const _statusBarHeight = 28.0;
const _portrait = Size(390, 700);
const _landscape = Size(900, 400);
const _locale = Locale('en');

final _songs = List.generate(
  24,
  (index) => MusicItem(
    id: '$index',
    name: 'Track $index',
    singer: 'Artist $index',
    album: 'Album $index',
    source: 'webdav',
    platform: 'webdav',
    meta: {'folder': '/music/Folder $index'},
  ),
);

class _SelectedKind extends SelfHostedKindNotifier {
  _SelectedKind(this.kind);

  final SelfHostedKind kind;

  @override
  SelfHostedKind build() => kind;
}

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  SelfHostedKind kind = SelfHostedKind.subsonic,
  Size size = _portrait,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(top: _statusBarHeight);
  tester.view.viewPadding = const FakeViewPadding(top: _statusBarHeight);
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        selfHostedKindProvider.overrideWith(() => _SelectedKind(kind)),
        subsonicConnectedProvider.overrideWithValue(true),
        subsonicConfigProvider.overrideWithValue(SubsonicConfig.empty),
        subsonicLibrarySongsProvider.overrideWith((ref) async => _songs),
        nasConnectedProvider.overrideWith((ref, kind) => true),
        nasConfigProvider.overrideWith((ref, kind) => NasConfig.empty(kind)),
        nasLibrarySongsProvider.overrideWith((ref, kind) async => _songs),
        favoriteSongsProvider.overrideWith((ref) async => const []),
        isSongFavoriteProvider.overrideWith((ref, id) async => false),
      ],
      child: MaterialApp(locale: _locale, home: page),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _row(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(ListTile));

Finder get _verticalScroll => find.byWidgetPredicate(
  (widget) =>
      widget is Scrollable && widget.axisDirection == AxisDirection.down,
);

double _expectFullHeightViewport(WidgetTester tester, double screenHeight) {
  final viewport = find.descendant(
    of: _verticalScroll,
    matching: find.byType(Viewport),
  );
  expect(viewport, findsOneWidget);
  final rect = tester.getRect(viewport);
  expect(rect.top, 0);
  expect(rect.bottom, screenHeight);
  final appBar = find.byType(KoyzePageAppBar);
  return tester.getRect(appBar).bottom;
}

Future<void> _expectScrollsUnderAppBar(
  WidgetTester tester,
  Finder row,
  double barBottom,
) async {
  final initialTop = tester.getRect(row).top;
  final position = tester.state<ScrollableState>(_verticalScroll).position;
  position.jumpTo(initialTop - barBottom + 24);
  await tester.pumpAndSettle();
  expect(tester.getRect(row).top, closeTo(barBottom - 24, 0.01));
  expect(tester.getRect(row).bottom, greaterThan(barBottom));
  expect(tester.getRect(find.byType(KoyzePageAppBar)).bottom, barBottom);
}

void main() {
  for (final kind in NasKind.values) {
    testWidgets('${kind.routePrefix} scrolls under the app bar', (
      tester,
    ) async {
      await _pump(tester, NasLibraryScreen(kind: kind));
      final barBottom = _expectFullHeightViewport(tester, _portrait.height);
      expect(barBottom, _statusBarHeight + 60);
      final firstRow = _row('Track 0');
      expect(tester.getRect(firstRow).top, barBottom + 8);
      await _expectScrollsUnderAppBar(tester, firstRow, barBottom);
    });
  }

  for (final kind in [SelfHostedKind.subsonic, SelfHostedKind.webdav]) {
    testWidgets('/subsonic with ${kind.name} insets each tab once', (
      tester,
    ) async {
      await _pump(tester, const SubsonicLibraryScreen(), kind: kind);
      final strings = S.fromLocale(_locale);
      final barBottom =
          _statusBarHeight +
          60 +
          tester.widget<TabBar>(find.byType(TabBar)).preferredSize.height;
      final tabs = <String, String>{
        strings.songs: 'Track 0',
        strings.albums: 'Album 0',
        strings.artists: 'Artist 0',
        if (kind == SelfHostedKind.webdav) strings.folders: 'Folder 0',
      };
      expect(
        tester.widget<TabBar>(find.byType(TabBar)).tabs.length,
        tabs.length,
      );

      for (final tab in tabs.entries) {
        await tester.tap(find.widgetWithText(Tab, tab.key));
        await tester.pumpAndSettle();
        expect(_expectFullHeightViewport(tester, _portrait.height), barBottom);
        final firstRow = _row(tab.value);
        expect(tester.getRect(firstRow).top, barBottom + 8);
        await _expectScrollsUnderAppBar(tester, firstRow, barBottom);
      }
    });
  }

  testWidgets('刮削进度在滚动时保持在顶部标题栏下方', (tester) async {
    await _pump(
      tester,
      Scaffold(
        extendBodyBehindAppBar: true,
        appBar: const KoyzePageAppBar(title: 'NAS'),
        body: NasLibraryScrollView(
          scrapeProgress: (done: 1, total: _songs.length),
          semanticChildCount: _songs.length,
          slivers: [
            NasSongSliver(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 32),
              songs: _songs,
              onPlay: (_) {},
            ),
          ],
        ),
      ),
    );
    final barBottom = _expectFullHeightViewport(tester, _portrait.height);
    final progress = find.byType(LinearProgressIndicator);
    final progressY = tester.getTopLeft(progress).dy;
    expect(progressY, greaterThan(barBottom));

    tester.state<ScrollableState>(_verticalScroll).position.jumpTo(220);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(progress).dy, progressY);
    expect(
      tester.widget<LinearProgressIndicator>(progress).value,
      1 / _songs.length,
    );
  });

  testWidgets('/subsonic/collection scrolls its summary and landscape grid', (
    tester,
  ) async {
    await _pump(
      tester,
      NasCollectionScreen(
        collection: NasCollection(
          key: 'test',
          title: 'Collection title',
          subtitle: 'Collection subtitle',
          songs: _songs,
        ),
      ),
      size: _landscape,
    );
    final barBottom = _expectFullHeightViewport(tester, _landscape.height);
    final summary = find.byIcon(Icons.album_outlined);
    final summaryY = tester.getCenter(summary).dy;
    expect(summaryY, barBottom + 8 + 36);

    final firstRow = _row('Track 0');
    // 断言卡片本身的位置，而不是卡片内部 ListTile 的位置：内容在卡片内
    // 垂直居中后，ListTile 会比卡片顶边低 (行高 - 62) / 2。
    final firstCard = find.ancestor(
      of: find.text('Track 0'),
      matching: find.byType(KoyzeSongTile),
    );
    final secondCard = find.ancestor(
      of: find.text('Track 1'),
      matching: find.byType(KoyzeSongTile),
    );
    expect(tester.getRect(firstCard).top, barBottom + 8 + 72 + 12);
    expect(tester.getRect(firstCard).top, tester.getRect(secondCard).top);
    expect(
      tester.getRect(secondCard).left,
      greaterThan(tester.getRect(firstCard).left),
    );
    await _expectScrollsUnderAppBar(tester, firstRow, barBottom);
    expect(tester.getCenter(summary).dy, lessThan(barBottom));
  });
}