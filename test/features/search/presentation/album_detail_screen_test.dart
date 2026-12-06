import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/widgets/koyze_page_app_bar.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/search/domain/album_tracks.dart';
import 'package:koyze/features/search/presentation/album_detail_screen.dart';
import 'package:koyze/features/search/presentation/album_tracks_provider.dart';
import 'package:koyze/l10n/app_strings.dart';

const _statusBarHeight = 28.0;
const _size = Size(390, 700);
const _locale = Locale('en');
const _page = AlbumDetailScreen(
  albumName: 'Album title',
  artistName: 'Summary artist',
  albumId: 'album-id',
  platform: 'tx',
  source: 'tx',
);

Future<void> _pump(WidgetTester tester, AlbumTrackList tracks) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _size;
  tester.view.padding = const FakeViewPadding(top: _statusBarHeight);
  tester.view.viewPadding = const FakeViewPadding(top: _statusBarHeight);
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        albumTracksProvider.overrideWith((ref, query) async => tracks),
        currentMusicProvider.overrideWithValue(null),
      ],
      child: const MaterialApp(locale: _locale, home: _page),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the summary scrolls with the tracks', (tester) async {
    await _pump(
      tester,
      AlbumTrackList(
        origin: AlbumTracksOrigin.search,
        albumName: _page.albumName,
        artistName: _page.artistName,
        songs: List.generate(
          24,
          (index) => MusicItem(
            id: '$index',
            name: 'Track $index',
            singer: 'Track artist',
            source: 'tx',
            isPlayable: false,
          ),
        ),
      ),
    );
    final bar = find.byType(KoyzePageAppBar);
    final barBottom = tester.getRect(bar).bottom;
    expect(barBottom, _statusBarHeight + 60);
    expect(tester.getRect(find.byType(Viewport)), Offset.zero & _size);

    final cover = find.byIcon(Icons.album_rounded);
    final track = find.text('Track 0');
    expect(tester.getCenter(cover).dy, barBottom + 12 + 14 + 44);
    final initialTrackY = tester.getCenter(track).dy;
    expect(initialTrackY, greaterThan(tester.getRect(cover).bottom));

    tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .jumpTo(initialTrackY - barBottom + 24);
    await tester.pumpAndSettle();
    expect(tester.getCenter(track).dy, closeTo(barBottom - 24, 0.01));
    expect(tester.getRect(bar).bottom, barBottom);
  });

  testWidgets('an empty album stays centered below the app bar', (
    tester,
  ) async {
    await _pump(
      tester,
      AlbumTrackList(
        origin: AlbumTracksOrigin.search,
        albumName: _page.albumName,
        artistName: _page.artistName,
        songs: const [],
      ),
    );
    final barBottom = tester.getRect(find.byType(KoyzePageAppBar)).bottom;
    final message = find.text(S.fromLocale(_locale).albumTracksEmpty);
    expect(tester.getCenter(message).dy, (barBottom + _size.height) / 2);
  });
}
