import 'package:audio_service/audio_service.dart';

/// Immutable representation of a playable audio track across YouTube Music,
/// offline downloads, and local device storage.
class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    this.album = '',
    this.duration = Duration.zero,
    this.artworkUrl = '',
    this.audioUrl,
    this.codec = 'Opus',
    this.bitrateKbps = 160,
    this.sampleRateHz = 48000,
    this.bitDepth = 16,
    this.streamSource = 'YouTube Music',
    this.isLocal = false,
    this.localPath,
    this.isLiked = false,
    this.isDownloaded = false,
    this.paletteColors = const [],
    this.streamSizeBytes,
    this.streamMimeType,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final String artworkUrl;
  final String? audioUrl;
  final String codec;
  final int bitrateKbps;
  final int sampleRateHz;
  final int bitDepth;
  final String streamSource;
  final bool isLocal;
  final String? localPath;
  final bool isLiked;
  final bool isDownloaded;
  final List<int> paletteColors;
  final int? streamSizeBytes;
  final String? streamMimeType;

  String get qualityBadge {
    final sampleKhz = (sampleRateHz / 1000).toStringAsFixed(
      sampleRateHz % 1000 == 0 ? 0 : 1,
    );
    if (isLocal && (codec.toUpperCase() == 'FLAC' || codec.toUpperCase() == 'ALAC')) {
      return 'Hi-Res Lossless • $bitDepth-bit/${sampleKhz}kHz $codec';
    }
    if (isDownloaded) {
      return 'Offline • $codec ${bitrateKbps}kbps';
    }
    return 'YT Music • $codec ${bitrateKbps}kbps';
  }

  MediaItem toMediaItem() {
    return MediaItem(
      id: id,
      title: title,
      artist: artist,
      album: album.isEmpty ? 'YouTube Music' : album,
      duration: duration > Duration.zero ? duration : null,
      artUri: artworkUrl.isNotEmpty ? Uri.tryParse(artworkUrl) : null,
      extras: <String, dynamic>{
        'audioUrl': audioUrl,
        'codec': codec,
        'bitrateKbps': bitrateKbps,
        'sampleRateHz': sampleRateHz,
        'bitDepth': bitDepth,
        'streamSource': streamSource,
        'isLocal': isLocal,
        'localPath': localPath,
        'isLiked': isLiked,
        'isDownloaded': isDownloaded,
      },
    );
  }

  factory Track.fromMediaItem(MediaItem item) {
    final extras = item.extras ?? const <String, dynamic>{};
    return Track(
      id: item.id,
      title: item.title,
      artist: item.artist ?? 'Unknown Artist',
      album: item.album ?? '',
      duration: item.duration ?? Duration.zero,
      artworkUrl: item.artUri?.toString() ?? '',
      audioUrl: extras['audioUrl'] as String?,
      codec: (extras['codec'] as String?) ?? 'Opus',
      bitrateKbps: (extras['bitrateKbps'] as int?) ?? 160,
      sampleRateHz: (extras['sampleRateHz'] as int?) ?? 48000,
      bitDepth: (extras['bitDepth'] as int?) ?? 16,
      streamSource: (extras['streamSource'] as String?) ?? 'YouTube Music',
      isLocal: (extras['isLocal'] as bool?) ?? false,
      localPath: extras['localPath'] as String?,
      isLiked: (extras['isLiked'] as bool?) ?? false,
      isDownloaded: (extras['isDownloaded'] as bool?) ?? false,
    );
  }

  Track copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    String? artworkUrl,
    String? audioUrl,
    String? codec,
    int? bitrateKbps,
    int? sampleRateHz,
    int? bitDepth,
    String? streamSource,
    bool? isLocal,
    String? localPath,
    bool? isLiked,
    bool? isDownloaded,
    List<int>? paletteColors,
    int? streamSizeBytes,
    String? streamMimeType,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      duration: duration ?? this.duration,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      audioUrl: audioUrl ?? this.audioUrl,
      codec: codec ?? this.codec,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      sampleRateHz: sampleRateHz ?? this.sampleRateHz,
      bitDepth: bitDepth ?? this.bitDepth,
      streamSource: streamSource ?? this.streamSource,
      isLocal: isLocal ?? this.isLocal,
      localPath: localPath ?? this.localPath,
      isLiked: isLiked ?? this.isLiked,
      isDownloaded: isDownloaded ?? this.isDownloaded,
      paletteColors: paletteColors ?? this.paletteColors,
      streamSizeBytes: streamSizeBytes ?? this.streamSizeBytes,
      streamMimeType: streamMimeType ?? this.streamMimeType,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
