import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/network/dio_client.dart';
import '../innertube/stream_resolver.dart';
import '../local/database.dart';

/// Unified repository for user library, playlists, history, offline downloads,
/// and local audio file scanning.
class LibraryRepository {
  LibraryRepository({
    required AppDatabase database,
    required this._streamResolver,
    Dio? downloadDio,
  }) : _db = database,
       _dio = downloadDio ?? DioClient.createGeneralDio();

  final AppDatabase _db;
  final StreamResolver _streamResolver;
  final Dio _dio;

  static const _supportedAudioExts = {
    '.mp3',
    '.flac',
    '.m4a',
    '.aac',
    '.opus',
    '.ogg',
    '.wav',
  };

  Stream<List<Track>> watchLikedTracks() => _db.watchLikedTracks();
  Stream<List<Track>> watchDownloadedTracks() => _db.watchDownloadedTracks();
  Stream<List<Track>> watchLocalTracks() => _db.watchLocalTracks();
  Stream<List<Track>> watchHistory({int limit = 30}) =>
      _db.watchHistory(limit: limit);
  Stream<List<PlaylistModel>> watchPlaylists() => _db.watchPlaylists();
  Stream<List<Track>> watchPlaylistTracks(String playlistId) =>
      _db.watchPlaylistTracks(playlistId);

  Future<bool> toggleLike(Track track) => _db.toggleLike(track);
  Future<void> recordPlayHistory(Track track) => _db.recordPlayHistory(track);

  Future<PlaylistModel> createPlaylist(String name, {String description = ''}) {
    final id = 'pl_${DateTime.now().millisecondsSinceEpoch}';
    return _db.createPlaylist(id: id, name: name, description: description);
  }

  Future<void> deletePlaylist(String playlistId) =>
      _db.deletePlaylist(playlistId);

  Future<void> addTrackToPlaylist(String playlistId, Track track) =>
      _db.addTrackToPlaylist(playlistId, track);

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) =>
      _db.removeTrackFromPlaylist(playlistId, trackId);

  /// Downloads the audio-only stream to app documents storage and records it in Drift.
  Future<Track?> downloadTrack(
    Track track, {
    void Function(double progress)? onProgress,
  }) async {
    final resolved = await _streamResolver.resolveTrackStream(track) ?? track;
    final url = resolved.audioUrl;
    if (url == null || url.isEmpty) return null;

    final docsDir = await getApplicationDocumentsDirectory();
    final downloadsDir = Directory(p.join(docsDir.path, 'lumen_downloads'));
    if (!downloadsDir.existsSync()) {
      await downloadsDir.create(recursive: true);
    }

    final safeId = resolved.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    if (safeId.isEmpty) {
      throw ArgumentError.value(resolved.id, 'track.id', 'Invalid track ID');
    }
    final ext = resolved.codec.toLowerCase().contains('opus') ? 'webm' : 'm4a';
    final filePath = p.normalize(p.join(downloadsDir.path, '$safeId.$ext'));
    if (!p.isWithin(downloadsDir.path, filePath)) {
      throw StateError('Resolved download path escaped downloads directory');
    }

    await _dio.download(
      url,
      filePath,
      onReceiveProgress: (received, total) {
        if (total > 0 && onProgress != null) {
          onProgress(received / total);
        }
      },
    );

    await _db.markDownloaded(resolved, filePath);
    return resolved.copyWith(isDownloaded: true, localPath: filePath);
  }

  Future<void> deleteDownload(Track track) async {
    final path = track.localPath;
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (file.existsSync()) {
        await file.delete();
      }
    }
    await _db.removeDownload(track.id);
  }

  /// Scans a directory (e.g. device Music folder) for local audio files.
  Future<List<Track>> scanLocalDirectory(Directory directory) async {
    if (!directory.existsSync()) return const [];
    final discovered = <Track>[];

    await for (final entity in directory.list(recursive: true)) {
      if (entity is! File) continue;
      final ext = p.extension(entity.path).toLowerCase();
      if (!_supportedAudioExts.contains(ext)) continue;

      final filename = p.basenameWithoutExtension(entity.path);
      final codec = switch (ext) {
        '.flac' => 'FLAC',
        '.opus' => 'Opus',
        '.m4a' || '.aac' => 'AAC',
        '.wav' => 'PCM',
        _ => 'MP3',
      };
      final isLossless = ext == '.flac' || ext == '.wav';

      final track = Track(
        id: 'local_${entity.path.hashCode}',
        title: filename,
        artist: 'Local Storage',
        album: p.basename(entity.parent.path),
        codec: codec,
        bitrateKbps: isLossless ? 1411 : 320,
        sampleRateHz: isLossless ? 96000 : 44100,
        bitDepth: isLossless ? 24 : 16,
        streamSource: 'Local Device Storage',
        isLocal: true,
        localPath: entity.path,
      );
      await _db.upsertTrack(track);
      discovered.add(track);
    }
    return discovered;
  }
}
