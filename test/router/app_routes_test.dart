import 'package:flutter_test/flutter_test.dart';
import 'package:koyze/features/nas/domain/self_hosted_kind.dart';
import 'package:koyze/router/app_routes.dart';

void main() {
  group('AppRoutes URI builders', () {
    test('platformApiEditUri encodes special characters safely', () {
      final raw = AppRoutes.platformApiEditUri('my&platform=1#beta');
      final uri = Uri.parse(raw);
      expect(uri.path, AppRoutes.platformApiEdit);
      expect(uri.queryParameters['id'], 'my&platform=1#beta');
    });

    test('subsonicSettingsUri serializes SelfHostedKind as query param', () {
      final raw = AppRoutes.subsonicSettingsUri(kind: SelfHostedKind.jellyfin);
      final uri = Uri.parse(raw);
      expect(uri.path, AppRoutes.subsonicSettings);
      expect(
        SelfHostedKind.tryParse(uri.queryParameters['kind']),
        SelfHostedKind.jellyfin,
      );
      expect(AppRoutes.subsonicSettingsUri(), AppRoutes.subsonicSettings);
    });

    test('playlistDetailUri encodes path segment and optional focusSongId', () {
      final raw = AppRoutes.playlistDetailUri(
        'my/list%20#1',
        focusSongId: 'song&42',
      );
      final uri = Uri.parse(raw);
      expect(uri.pathSegments.last, 'my/list%20#1');
      expect(uri.queryParameters['focusSongId'], 'song&42');
    });

    test('leaderboardDetailUri and artist/album/songList preserve values', () {
      final lb = Uri.parse(
        AppRoutes.leaderboardDetailUri(id: 'tx:26', name: '热歌 & 飙升'),
      );
      expect(lb.path, AppRoutes.leaderboardDetail);
      expect(lb.queryParameters['id'], 'tx:26');
      expect(lb.queryParameters['name'], '热歌 & 飙升');

      final artist = Uri.parse(
        AppRoutes.artistUri(name: 'A & B', platform: 'wy', source: 'wy'),
      );
      expect(artist.path, AppRoutes.artist);
      expect(artist.queryParameters['name'], 'A & B');

      final album = Uri.parse(
        AppRoutes.albumUri(album: '100% Pure', artist: 'X/Y', year: 2024),
      );
      expect(album.path, AppRoutes.album);
      expect(album.queryParameters['album'], '100% Pure');
      expect(album.queryParameters['year'], '2024');
    });
  });
}
