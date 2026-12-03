import 'track.dart';

/// User-created or remote YouTube Music playlist summary.
class PlaylistModel {
  const PlaylistModel({
    required this.id,
    required this.name,
    this.description = '',
    this.artworkUrl = '',
    this.trackCount = 0,
    required this.createdAt,
    this.browseId,
  });

  final String id;
  final String name;
  final String description;
  final String artworkUrl;
  final int trackCount;
  final DateTime createdAt;
  final String? browseId;
}

/// Home feed section returned by YouTube Music InnerTube.
class HomeSection {
  const HomeSection({
    required this.title,
    this.subtitle = '',
    this.tracks = const [],
    this.items = const [],
    this.isCarousel = true,
  });

  final String title;
  final String subtitle;
  final List<Track> tracks;
  final List<BrowseItem> items;
  final bool isCarousel;

  bool get isEmpty => tracks.isEmpty && items.isEmpty;
}

/// Search results grouped by category.
class SearchResults {
  const SearchResults({
    this.songs = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
  });

  final List<Track> songs;
  final List<BrowseItem> albums;
  final List<BrowseItem> artists;
  final List<BrowseItem> playlists;

  bool get isEmpty =>
      songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty;
}

/// Lightweight browse item for albums, artists, and remote playlists.
class BrowseItem {
  const BrowseItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.artworkUrl,
    required this.type,
    this.isWatchPlaylist = false,
    this.browseParams,
    this.accentColorValue,
  });

  final String id;
  final String title;
  final String subtitle;
  final String artworkUrl;
  final BrowseItemType type;
  final bool isWatchPlaylist;
  final String? browseParams;
  final int? accentColorValue;
}

enum BrowseItemType { album, artist, playlist }
