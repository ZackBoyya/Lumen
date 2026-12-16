import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';

part 'database.g.dart';

class TracksTable extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get artist => text()();
  TextColumn get album => text().withDefault(const Constant(''))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  TextColumn get artworkUrl => text().withDefault(const Constant(''))();
  TextColumn get codec => text().withDefault(const Constant('Opus'))();
  IntColumn get bitrateKbps => integer().withDefault(const Constant(160))();
  IntColumn get sampleRateHz => integer().withDefault(const Constant(48000))();
  IntColumn get bitDepth => integer().withDefault(const Constant(16))();
  TextColumn get streamSource =>
      text().withDefault(const Constant('YouTube Music'))();
  BoolColumn get isLocal => boolean().withDefault(const Constant(false))();
  TextColumn get localPath => text().nullable()();
  BoolColumn get isLiked => boolean().withDefault(const Constant(false))();
  BoolColumn get isDownloaded => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class PlaylistsTable extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  TextColumn get artworkUrl => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

class PlaylistTracksTable extends Table {
  TextColumn get playlistId =>
      text().references(PlaylistsTable, #id, onDelete: KeyAction.cascade)();
  TextColumn get trackId =>
      text().references(TracksTable, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {playlistId, trackId};
}

class HistoryTable extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get trackId =>
      text().references(TracksTable, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get playedAt => dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(
  tables: [TracksTable, PlaylistsTable, PlaylistTracksTable, HistoryTable],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  static QueryExecutor _openConnection() {
    return LazyDatabase(() async {
      final dir = await getApplicationDocumentsDirectory();
      final file = File(p.join(dir.path, 'lumen_library.sqlite'));
      return NativeDatabase.createInBackground(file);
    });
  }

  Track _rowToTrack(TracksTableData row) {
    return Track(
      id: row.id,
      title: row.title,
      artist: row.artist,
      album: row.album,
      duration: Duration(milliseconds: row.durationMs),
      artworkUrl: row.artworkUrl,
      codec: row.codec,
      bitrateKbps: row.bitrateKbps,
      sampleRateHz: row.sampleRateHz,
      bitDepth: row.bitDepth,
      streamSource: row.streamSource,
      isLocal: row.isLocal,
      localPath: row.localPath,
      isLiked: row.isLiked,
      isDownloaded: row.isDownloaded,
    );
  }

  TracksTableCompanion _trackToCompanion(
    Track track, {
    bool? isLikedOverride,
    bool? isDownloadedOverride,
    String? localPathOverride,
  }) {
    return TracksTableCompanion(
      id: Value(track.id),
      title: Value(track.title),
      artist: Value(track.artist),
      album: Value(track.album),
      durationMs: Value(track.duration.inMilliseconds),
      artworkUrl: Value(track.artworkUrl),
      codec: Value(track.codec),
      bitrateKbps: Value(track.bitrateKbps),
      sampleRateHz: Value(track.sampleRateHz),
      bitDepth: Value(track.bitDepth),
      streamSource: Value(track.streamSource),
      isLocal: Value(track.isLocal),
      localPath: localPathOverride != null
          ? Value(localPathOverride)
          : (track.localPath != null ? Value(track.localPath) : const Value.absent()),
      isLiked: isLikedOverride != null
          ? Value(isLikedOverride)
          : const Value.absent(),
      isDownloaded: isDownloadedOverride != null
          ? Value(isDownloadedOverride)
          : const Value.absent(),
      updatedAt: Value(DateTime.now()),
    );
  }

  Future<void> upsertTrack(Track track) async {
    final existing = await (select(tracksTable)
          ..where((t) => t.id.equals(track.id)))
        .getSingleOrNull();
    if (existing == null) {
      await into(tracksTable).insert(
        TracksTableCompanion.insert(
          id: track.id,
          title: track.title,
          artist: track.artist,
          album: Value(track.album),
          durationMs: Value(track.duration.inMilliseconds),
          artworkUrl: Value(track.artworkUrl),
          codec: Value(track.codec),
          bitrateKbps: Value(track.bitrateKbps),
          sampleRateHz: Value(track.sampleRateHz),
          bitDepth: Value(track.bitDepth),
          streamSource: Value(track.streamSource),
          isLocal: Value(track.isLocal),
          localPath: Value(track.localPath),
          isLiked: Value(track.isLiked),
          isDownloaded: Value(track.isDownloaded),
        ),
      );
    } else {
      await (update(tracksTable)..where((t) => t.id.equals(track.id)))
          .write(_trackToCompanion(track));
    }
  }

  Future<Track?> getTrackById(String id) async {
    final row = await (select(tracksTable)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : _rowToTrack(row);
  }

  Future<bool> toggleLike(Track track) async {
    final existing = await (select(tracksTable)
          ..where((t) => t.id.equals(track.id)))
        .getSingleOrNull();
    final nextLiked = !(existing?.isLiked ?? track.isLiked);
    await setLiked(track, nextLiked);
    return nextLiked;
  }

  Future<void> setLiked(Track track, bool liked) async {
    final existing = await (select(tracksTable)
          ..where((t) => t.id.equals(track.id)))
        .getSingleOrNull();
    if (existing == null) {
      await upsertTrack(track.copyWith(isLiked: liked));
    } else {
      await (update(tracksTable)..where((t) => t.id.equals(track.id))).write(
        TracksTableCompanion(
          isLiked: Value(liked),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
  }

  Future<void> upsertPlaylistWithTracks({
    required String id,
    required String name,
    String description = '',
    String artworkUrl = '',
    required List<Track> tracks,
  }) async {
    final existing = await (select(playlistsTable)
          ..where((p) => p.id.equals(id)))
        .getSingleOrNull();
    if (existing == null) {
      await createPlaylist(
        id: id,
        name: name,
        description: description,
        artworkUrl: artworkUrl,
      );
    } else {
      await (update(playlistsTable)..where((p) => p.id.equals(id))).write(
        PlaylistsTableCompanion(
          name: Value(name),
          description: Value(description),
          artworkUrl: Value(artworkUrl),
        ),
      );
    }

    for (final track in tracks) {
      await addTrackToPlaylist(id, track);
    }
  }

  Stream<List<Track>> watchLikedTracks() {
    final query = select(tracksTable)
      ..where((t) => t.isLiked.equals(true))
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    return query.watch().map((rows) => rows.map(_rowToTrack).toList());
  }

  Future<void> markDownloaded(Track track, String localFilePath) async {
    await upsertTrack(track);
    await (update(tracksTable)..where((t) => t.id.equals(track.id))).write(
      TracksTableCompanion(
        isDownloaded: const Value(true),
        localPath: Value(localFilePath),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> removeDownload(String trackId) async {
    await (update(tracksTable)..where((t) => t.id.equals(trackId))).write(
      TracksTableCompanion(
        isDownloaded: const Value(false),
        localPath: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Stream<List<Track>> watchDownloadedTracks() {
    final query = select(tracksTable)
      ..where((t) => t.isDownloaded.equals(true))
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    return query.watch().map((rows) => rows.map(_rowToTrack).toList());
  }

  Stream<List<Track>> watchLocalTracks() {
    final query = select(tracksTable)
      ..where((t) => t.isLocal.equals(true))
      ..orderBy([(t) => OrderingTerm.asc(t.title)]);
    return query.watch().map((rows) => rows.map(_rowToTrack).toList());
  }

  Future<void> recordPlayHistory(Track track) async {
    await upsertTrack(track);
    await into(historyTable).insert(
      HistoryTableCompanion.insert(
        trackId: track.id,
        playedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> clearHistory() async {
    await delete(historyTable).go();
  }

  Stream<List<Track>> watchHistory({int limit = 30}) {
    final query = select(historyTable).join([
      innerJoin(tracksTable, tracksTable.id.equalsExp(historyTable.trackId)),
    ])
      ..orderBy([OrderingTerm.desc(historyTable.playedAt)])
      ..limit(limit * 2);

    return query.watch().map((rows) {
      final seen = <String>{};
      final result = <Track>[];
      for (final row in rows) {
        final track = _rowToTrack(row.readTable(tracksTable));
        if (seen.add(track.id)) {
          result.add(track);
          if (result.length >= limit) break;
        }
      }
      return result;
    });
  }

  Future<PlaylistModel> createPlaylist({
    required String id,
    required String name,
    String description = '',
    String artworkUrl = '',
  }) async {
    final now = DateTime.now();
    await into(playlistsTable).insert(
      PlaylistsTableCompanion.insert(
        id: id,
        name: name,
        description: Value(description),
        artworkUrl: Value(artworkUrl),
        createdAt: Value(now),
      ),
    );
    return PlaylistModel(
      id: id,
      name: name,
      description: description,
      artworkUrl: artworkUrl,
      trackCount: 0,
      createdAt: now,
    );
  }

  Future<void> deletePlaylist(String playlistId) async {
    await (delete(playlistsTable)..where((p) => p.id.equals(playlistId))).go();
  }

  Future<void> addTrackToPlaylist(String playlistId, Track track) async {
    await upsertTrack(track);
    final existing = await (select(playlistTracksTable)
          ..where((pt) => pt.playlistId.equals(playlistId)))
        .get();
    final alreadyPresent = existing.any((pt) => pt.trackId == track.id);
    if (alreadyPresent) return;

    final nextPos = existing.isEmpty
        ? 0
        : existing.map((e) => e.position).reduce((a, b) => a > b ? a : b) + 1;

    await into(playlistTracksTable).insert(
      PlaylistTracksTableCompanion.insert(
        playlistId: playlistId,
        trackId: track.id,
        position: nextPos,
      ),
    );
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    await (delete(playlistTracksTable)
          ..where(
            (pt) => pt.playlistId.equals(playlistId) & pt.trackId.equals(trackId),
          ))
        .go();
  }

  Stream<List<PlaylistModel>> watchPlaylists() {
    return select(playlistsTable).watch().asyncMap((rows) async {
      final result = <PlaylistModel>[];
      for (final row in rows) {
        final countQuery = await (select(playlistTracksTable)
              ..where((pt) => pt.playlistId.equals(row.id)))
            .get();
        result.add(
          PlaylistModel(
            id: row.id,
            name: row.name,
            description: row.description,
            artworkUrl: row.artworkUrl,
            trackCount: countQuery.length,
            createdAt: row.createdAt,
          ),
        );
      }
      return result;
    });
  }

  Stream<List<Track>> watchPlaylistTracks(String playlistId) {
    final query = (select(playlistTracksTable)
          ..where((pt) => pt.playlistId.equals(playlistId))
          ..orderBy([(pt) => OrderingTerm.asc(pt.position)]))
        .join([
      innerJoin(tracksTable, tracksTable.id.equalsExp(playlistTracksTable.trackId)),
    ]);
    return query
        .watch()
        .map((rows) => rows.map((r) => _rowToTrack(r.readTable(tracksTable))).toList());
  }
}
