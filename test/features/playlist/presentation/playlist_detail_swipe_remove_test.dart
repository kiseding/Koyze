import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/core/storage/storage_service.dart';
import 'package:koyze/core/widgets/koyze_swipe_action_tile.dart';
import 'package:koyze/features/player/domain/music_item.dart';
import 'package:koyze/features/player/domain/player_service.dart';
import 'package:koyze/features/player/presentation/player_provider.dart';
import 'package:koyze/features/playlist/data/playlist_repository.dart';
import 'package:koyze/features/playlist/domain/playlist.dart';
import 'package:koyze/features/playlist/presentation/playlist_detail_screen.dart';
import 'package:koyze/features/playlist/presentation/playlist_provider.dart';
import 'package:koyze/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  MusicItem track(int index) => MusicItem(
    id: 'track-$index',
    name: 'Song $index',
    singer: 'Artist $index',
    album: 'Album $index',
    duration: const Duration(minutes: 3, seconds: 25),
    source: 'kw',
    platform: 'kw',
  );

  Future<ProviderContainer> pumpPlaylist(
    WidgetTester tester, {
    required String playlistId,
    required List<Playlist> playlists,
  }) async {
    SharedPreferences.setMockInitialValues({
      'local_music_artwork_prompt_dismissed': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final storage = StorageService.forTesting(prefs);
    final repository = _MemoryRepository(
      PlaylistSnapshot(schemaVersion: 1, playlists: playlists),
    );
    final container = ProviderContainer(
      overrides: [
        playlistRepositoryProvider.overrideWithValue(repository),
        playerServiceProvider.overrideWithValue(PlayerService()),
        localArtworkPromptStorageProvider.overrideWith((ref) async => storage),
      ],
    );
    addTearDown(container.dispose);
    await container.read(playlistServiceProvider).init();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PlaylistDetailScreen(playlistId: playlistId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  for (final playlistId in ['favorites', 'local', 'recent', 'custom-1']) {
    testWidgets(
      '$playlistId rows have no 3-dot button and remove via left swipe',
      (tester) async {
        final now = DateTime.utc(2026);
        final songs = [track(0), track(1)];
        final playlists = [
          Playlist(
            id: 'favorites',
            name: 'Favorites',
            createdAt: now,
            updatedAt: now,
            songs: playlistId == 'favorites' ? songs : const [],
          ),
          Playlist(
            id: 'local',
            name: 'Local music',
            createdAt: now,
            updatedAt: now,
            songs: playlistId == 'local' ? songs : const [],
          ),
          Playlist(
            id: 'recent',
            name: 'Recent',
            createdAt: now,
            updatedAt: now,
            songs: playlistId == 'recent' ? songs : const [],
          ),
          Playlist(
            id: 'custom-1',
            name: 'Road Trip',
            createdAt: now,
            updatedAt: now,
            songs: playlistId == 'custom-1' ? songs : const [],
          ),
        ];

        final container = await pumpPlaylist(
          tester,
          playlistId: playlistId,
          playlists: playlists,
        );

        // Song rows show 1-based sequential numbers and have no 3-dot button.
        expect(find.text('1'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        final rowOverflowIcons = find.descendant(
          of: find.byType(KoyzeSwipeActionTile),
          matching: find.byIcon(Icons.more_vert),
        );
        expect(rowOverflowIcons, findsNothing);

        // Swipe left on the first song to reveal the Remove button.
        expect(find.text('Song 0'), findsOneWidget);
        expect(find.text('Remove'), findsNothing);

        await tester.drag(find.text('Song 0'), const Offset(-130, 0));
        await tester.pumpAndSettle();

        expect(find.text('Remove'), findsOneWidget);
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();

        final updated = container
            .read(playlistServiceProvider)
            .getPlaylist(playlistId)!;
        expect(updated.songCount, 1);
        expect(updated.songs.single.id, 'track-1');
      },
    );
  }
}

final class _MemoryRepository implements PlaylistRepository {
  _MemoryRepository(this.snapshot);

  PlaylistSnapshot snapshot;

  @override
  Future<PlaylistSnapshot> load() async => snapshot;

  @override
  Future<void> save(PlaylistSnapshot value) async {
    snapshot = value;
  }
}
