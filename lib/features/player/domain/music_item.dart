import '../../../core/network/outbound_url.dart';
import '../../nas/domain/nas_url.dart';
import '../../subsonic/domain/subsonic_url.dart';

class MusicItem {
  final String id;
  final String name;
  final String singer;
  final String album;
  final Duration duration;
  final String source; // 脚本 ID
  final String platform;
  final String? albumId;
  final String? artwork;
  final String? url;
  final String? lyricsUrl;
  final bool isPlayable;
  final String? songmid;
  final String? hash;
  final Map<String, dynamic>? meta; // 保存原始元数据，供自定义脚本使用
  final String? playlistItemId;

  MusicItem({
    required this.id,
    required this.name,
    required this.singer,
    this.album = '',
    this.duration = Duration.zero,
    required this.source,
    String? platform,
    this.albumId,
    String? artwork,
    this.url,
    this.lyricsUrl,
    this.isPlayable = true,
    this.songmid,
    this.hash,
    this.meta,
    this.playlistItemId,
  }) : platform = platform ?? source,
       artwork = _normalizeArtwork(source, platform ?? source, artwork);

  /// Stable identity for collection membership and playback queues.
  String get identityKey =>
      musicIdentityKey(id: id, source: source, platform: platform);

  String get _canonicalSongId {
    final mid = songmid?.trim() ?? '';
    return mid.isNotEmpty ? mid : id;
  }

  /// True when [token] refers to this song as a favorite/playlist member.
  /// Accepts the canonical identity, a unique raw id, or a playlist item id.
  bool matchesCollectionId(
    String token, {
    int Function(String id)? rawIdCount,
  }) {
    if (token.isEmpty) return false;
    if (token == identityKey || token == playlistItemId) return true;
    if (token != id && token != _canonicalSongId) return false;
    return rawIdCount == null || rawIdCount(token) == 1;
  }

  /// Same catalog track, even if source/platform metadata drifted.
  bool isSameCatalogTrack(MusicItem other) {
    if (identityKey == other.identityKey) return true;
    if (playlistItemId != null && playlistItemId == other.playlistItemId) {
      return true;
    }
    final left = _canonicalSongId;
    final right = other._canonicalSongId;
    if (left.isEmpty || right.isEmpty || left != right) return false;
    final sameSource =
        source.trim().toLowerCase() == other.source.trim().toLowerCase();
    final samePlatform =
        platform.trim().toLowerCase() == other.platform.trim().toLowerCase();
    return sameSource || samePlatform;
  }

  MusicItem copyWith({
    String? id,
    String? name,
    String? singer,
    String? album,
    String? albumId,
    Duration? duration,
    String? source,
    String? platform,
    String? artwork,
    String? url,
    String? lyricsUrl,
    bool? isPlayable,
    String? songmid,
    String? hash,
    Map<String, dynamic>? meta,
    String? playlistItemId,
  }) {
    return MusicItem(
      id: id ?? this.id,
      name: name ?? this.name,
      singer: singer ?? this.singer,
      album: album ?? this.album,
      albumId: albumId ?? this.albumId,
      duration: duration ?? this.duration,
      source: source ?? this.source,
      platform: platform ?? this.platform,
      artwork: artwork ?? this.artwork,
      url: url ?? this.url,
      lyricsUrl: lyricsUrl ?? this.lyricsUrl,
      isPlayable: isPlayable ?? this.isPlayable,
      songmid: songmid ?? this.songmid,
      hash: hash ?? this.hash,
      meta: meta ?? this.meta,
      playlistItemId: playlistItemId ?? this.playlistItemId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MusicItem && other.identityKey == identityKey;
  }

  @override
  int get hashCode => identityKey.hashCode;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'singer': singer,
      'album': album,
      if (albumId != null) 'albumId': albumId,
      'duration': duration.inSeconds,
      'source': source,
      'platform': platform,
      'artwork': artwork,
      'url': url,
      'lyricsUrl': lyricsUrl,
      'isPlayable': isPlayable,
      'songmid': songmid,
      'hash': hash,
      'meta': meta,
      'playlistItemId': playlistItemId,
    };
  }

  factory MusicItem.fromJson(Map<String, dynamic> json) {
    final source = json['source']?.toString() ?? '';
    final platform = json['platform']?.toString() ?? source;
    return MusicItem(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      singer: json['singer'] ?? '',
      album: json['album'] ?? '',
      albumId: json['albumId']?.toString(),
      duration: Duration(seconds: json['duration'] ?? 0),
      source: source,
      platform: platform,
      artwork: json['artwork']?.toString(),
      url: json['url'],
      lyricsUrl: json['lyricsUrl'],
      isPlayable: json['isPlayable'] ?? true,
      songmid: json['songmid'],
      hash: json['hash'],
      meta: json['meta'] != null
          ? Map<String, dynamic>.from(json['meta'])
          : null,
      playlistItemId: json['playlistItemId']?.toString(),
    );
  }

  static String? _normalizeArtwork(
    String source,
    String platform,
    String? artwork,
  ) {
    if (artwork == null) return null;
    if (isSubsonicMusic(source, platform) || isNasMusic(source, platform)) {
      return normalizeMediaUrl(artwork);
    }
    return normalizeOutboundUrl(artwork);
  }
}

String musicIdentityKey({
  required String id,
  required String source,
  required String platform,
}) {
  String part(String value) => Uri.encodeComponent(value.trim().toLowerCase());
  return '${part(source)}:${part(platform)}:${Uri.encodeComponent(id)}';
}
