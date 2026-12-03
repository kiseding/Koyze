import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/music_source/platform/configured_platform.dart';
import '../../player/domain/music_item.dart';
import '../../search/presentation/search_provider.dart';
import '../domain/song_comment.dart';

final songInfoPlatformProvider = Provider.autoDispose
    .family<ConfiguredPlatform?, MusicItem>((ref, music) {
      final service = ref.watch(musicSourceServiceProvider);
      final platform = service.platformManager.get(service.resolvePlatform(music));
      return platform is ConfiguredPlatform ? platform : null;
    });

final songCommentsProvider = FutureProvider.autoDispose
    .family<SongCommentsPage?, MusicItem>((ref, music) async {
      return ref.watch(songInfoPlatformProvider(music))?.getComments(music);
    });

final similarSongsProvider = FutureProvider.autoDispose
    .family<List<MusicItem>, MusicItem>((ref, music) async {
      final platform = ref.watch(songInfoPlatformProvider(music));
      return platform == null ? const [] : platform.getSimilarSongs(music);
    });
