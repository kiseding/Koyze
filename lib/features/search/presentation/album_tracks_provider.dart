import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/music_source_service.dart';
import '../../player/domain/music_item.dart';
import '../domain/album_tracks.dart';
import 'search_provider.dart';

typedef AlbumQuery = ({
  String album,
  String artist,
  String albumId,
  String platform,
  String source,
  int? year,
});

class AlbumTrackList {
  const AlbumTrackList({
    required this.songs,
    required this.origin,
    required this.albumName,
    required this.artistName,
    this.year,
  });

  final List<MusicItem> songs;
  final AlbumTracksOrigin origin;
  final String albumName;
  final String artistName;
  final int? year;

  bool get playable => songs.any((song) => song.isPlayable);
}

/// Prefer the imported album API. If it is unavailable, filter search hits
/// from the same source by album name.
final albumTracksProvider = FutureProvider.autoDispose
    .family<AlbumTrackList, AlbumQuery>((ref, query) async {
      final albumName = query.album.trim();
      final artistName = query.artist.trim();
      final service = ref.watch(musicSourceServiceProvider);
      final platformId = service.platformManager.contains(query.platform)
          ? query.platform
          : query.source.isNotEmpty
          ? query.source
          : query.platform;

      AlbumTrackList build(List<MusicItem> songs, AlbumTracksOrigin origin) =>
          AlbumTrackList(
            songs: songs,
            origin: origin,
            albumName: albumName,
            artistName: artistName,
            year: query.year,
          );

      if (query.albumId.isNotEmpty) {
        final songs = await service.getAlbumSongs(
          query.albumId,
          sourceId: platformId,
        );
        if (songs.isNotEmpty) {
          return build(
            fillAlbumIdentity(
              songs,
              albumName: albumName,
              artistName: artistName,
            ),
            AlbumTracksOrigin.platform,
          );
        }
      }

      if (albumName.isEmpty) return build(const [], AlbumTracksOrigin.search);
      final queryText = artistName.isEmpty ? albumName : '$artistName $albumName';
      final hits = await service.search(
        queryText,
        customSourceId: platformId,
        limit: 50,
        type: 'music',
      );
      return build(
        songsInAlbum(hits, albumName: albumName, artistName: artistName),
        AlbumTracksOrigin.search,
      );
    });

typedef ArtistAlbumTracksQuery = ({
  String albumId,
  String platform,
  String album,
  String artist,
});

/// The artist page shows the songs it already has when there is no album API.
final artistAlbumTracksProvider = FutureProvider.autoDispose
    .family<List<MusicItem>, ArtistAlbumTracksQuery>((ref, query) async {
      final service = ref.watch(musicSourceServiceProvider);
      if (query.albumId.isEmpty) return const [];
      final songs = await service.getAlbumSongs(
        query.albumId,
        sourceId: query.platform,
      );
      return fillAlbumIdentity(
        songs,
        albumName: query.album,
        artistName: query.artist,
      );
    });

/// Resolve a metadata-only track using the current platform's search.
Future<MusicItem?> resolveAlbumTrack(
  MusicSourceService service, {
  required MusicItem track,
  required String artistName,
  required String platformId,
}) async {
  final title = normalizeAlbumName(track.name);
  if (title.isEmpty) return null;
  final queries = {
    if (artistName.isNotEmpty) '${track.name} $artistName',
    '${track.name} ${track.album}'.trim(),
  };
  for (final query in queries) {
    final hits = await service.search(
      query,
      customSourceId: platformId,
      limit: 10,
      type: 'music',
    );
    for (final hit in hits) {
      if (hit.isPlayable && normalizeAlbumName(hit.name) == title) return hit;
    }
  }
  return null;
}
