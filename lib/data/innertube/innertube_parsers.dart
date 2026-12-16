import '../../core/models/playlist.dart';
import '../../core/models/track.dart';

/// Parsers for YouTube Music InnerTube `browse`, `search`, and `next` payloads.
class InnerTubeParsers {
  InnerTubeParsers._();

  static List<HomeSection> parseHomeFeed(Map<String, dynamic> json) {
    final tabs = _asList(
      _path(json, [
        'contents',
        'singleColumnBrowseResultsRenderer',
        'tabs',
      ]),
    );
    if (tabs.isEmpty) return const [];

    final sectionContents = _asList(
      _path(tabs.first, [
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]),
    );

    return _parseSectionListContents(sectionContents);
  }

  /// Parses continuation pages returned by `/browse` for `FEmusic_home`.
  static List<HomeSection> parseHomeContinuation(Map<String, dynamic> json) {
    final direct = _asList(
      _path(json, [
        'continuationContents',
        'sectionListContinuation',
        'contents',
      ]),
    );
    if (direct.isNotEmpty) {
      return _parseSectionListContents(direct);
    }

    final actions = _asList(json['onResponseReceivedActions']);
    final sections = <HomeSection>[];
    for (final action in actions) {
      final items = _asList(
        _path(action, ['appendContinuationItemsAction', 'continuationItems']),
      );
      if (items.isNotEmpty) {
        sections.addAll(_parseSectionListContents(items));
      }
    }
    return sections;
  }

  /// Extracts the next `sectionListRenderer` / `sectionListContinuation` token.
  static String? extractHomeContinuationToken(Map<String, dynamic> json) {
    final initialContinuations = _asList(
      _path(json, [
        'contents',
        'singleColumnBrowseResultsRenderer',
        'tabs',
        0,
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'continuations',
      ]),
    );
    final contContinuations = _asList(
      _path(json, [
        'continuationContents',
        'sectionListContinuation',
        'continuations',
      ]),
    );
    final list = initialContinuations.isNotEmpty
        ? initialContinuations
        : contContinuations;
    for (final entry in list) {
      final token = _asString(
        _path(entry, ['nextContinuationData', 'continuation']),
      );
      if (token.isNotEmpty) return token;
    }
    return null;
  }

  static List<HomeSection> _parseSectionListContents(
    List<dynamic> sectionContents,
  ) {
    final sections = <HomeSection>[];

    for (final rawSection in sectionContents) {
      if (rawSection is! Map<String, dynamic>) continue;

      final grid = rawSection['gridRenderer'];
      if (grid is Map<String, dynamic>) {
        final gridTitle = _extractText(
          _path(grid, ['header', 'gridHeaderRenderer', 'title']),
        );
        final gridItems = <BrowseItem>[];
        for (final item in _asList(grid['items'])) {
          if (item is! Map<String, dynamic>) continue;
          final twoRow = item['musicTwoRowItemRenderer'];
          if (twoRow is Map<String, dynamic>) {
            final parsed = _parseTwoRowBrowseItem(twoRow);
            if (parsed != null) gridItems.add(parsed);
            continue;
          }
          final navBtn = item['musicNavigationButtonRenderer'];
          if (navBtn is Map<String, dynamic>) {
            final parsed = _parseNavButtonItem(navBtn);
            if (parsed != null) gridItems.add(parsed);
          }
        }
        if (gridItems.isNotEmpty) {
          sections.add(
            HomeSection(
              title: gridTitle.isEmpty ? 'Featured' : gridTitle,
              items: gridItems,
            ),
          );
        }
        continue;
      }

      final shelf = rawSection['musicShelfRenderer'];
      if (shelf is Map<String, dynamic>) {
        final shelfTitle = _extractText(shelf['title']);
        final tracks = <Track>[];
        final browseItems = <BrowseItem>[];
        for (final item in _asList(shelf['contents'])) {
          if (item is! Map<String, dynamic>) continue;
          final responsive = item['musicResponsiveListItemRenderer'];
          if (responsive is Map<String, dynamic>) {
            final track = _parseResponsiveTrack(responsive);
            if (track != null) {
              tracks.add(track);
            } else {
              final browseItem = _parseResponsiveBrowseItem(responsive);
              if (browseItem != null) browseItems.add(browseItem);
            }
          }
        }
        if (tracks.isNotEmpty || browseItems.isNotEmpty) {
          sections.add(
            HomeSection(
              title: shelfTitle.isEmpty ? 'Trending songs' : shelfTitle,
              tracks: tracks,
              items: browseItems,
            ),
          );
        }
        continue;
      }

      final carousel = rawSection['musicCarouselShelfRenderer'] ??
          rawSection['musicImmersiveCarouselShelfRenderer'];
      if (carousel is! Map<String, dynamic>) continue;

      final headerTitle = _extractText(
        _path(carousel, [
          'header',
          'musicCarouselShelfBasicHeaderRenderer',
          'title',
        ]),
      );
      final headerSubtitle = _extractText(
        _path(carousel, [
          'header',
          'musicCarouselShelfBasicHeaderRenderer',
          'strapline',
        ]),
      );
      final title = headerTitle.isEmpty ? 'Recommended' : headerTitle;

      final tracks = <Track>[];
      final browseItems = <BrowseItem>[];
      final items = _asList(carousel['contents']);
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final responsive = item['musicResponsiveListItemRenderer'];
        if (responsive is Map<String, dynamic>) {
          final track = _parseResponsiveTrack(responsive);
          if (track != null) {
            tracks.add(track);
          } else {
            final browseItem = _parseResponsiveBrowseItem(responsive);
            if (browseItem != null) browseItems.add(browseItem);
          }
          continue;
        }
        final twoRow = item['musicTwoRowItemRenderer'];
        if (twoRow is Map<String, dynamic>) {
          final track = _parseTwoRowTrack(twoRow);
          if (track != null) {
            tracks.add(track);
          } else {
            final browseItem = _parseTwoRowBrowseItem(twoRow);
            if (browseItem != null) browseItems.add(browseItem);
          }
        }
      }

      if (tracks.isNotEmpty || browseItems.isNotEmpty) {
        sections.add(
          HomeSection(
            title: title,
            subtitle: headerSubtitle,
            tracks: tracks,
            items: browseItems,
          ),
        );
      }
    }

    return sections;
  }

  static SearchResults parseSearchResults(Map<String, dynamic> json) {
    final songs = <Track>[];
    final albums = <BrowseItem>[];
    final artists = <BrowseItem>[];
    final playlists = <BrowseItem>[];

    final tabs = _asList(
      _path(json, [
        'contents',
        'tabbedSearchResultsRenderer',
        'tabs',
      ]),
    );
    if (tabs.isEmpty) return const SearchResults();

    final sectionContents = _asList(
      _path(tabs.first, [
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]),
    );

    for (final section in sectionContents) {
      if (section is! Map<String, dynamic>) continue;

      final cardShelf = section['musicCardShelfRenderer'];
      if (cardShelf is Map<String, dynamic>) {
        final topVideoId = _asString(
          _path(cardShelf, ['onTap', 'watchEndpoint', 'videoId']),
        );
        if (topVideoId.isNotEmpty) {
          final title = _extractText(cardShelf['title']);
          final subtitle = _extractText(cardShelf['subtitle']);
          final parts = subtitle.split('•').map((s) => s.trim()).toList();
          final artist = parts.length >= 2 ? parts[1] : (parts.isNotEmpty ? parts[0] : 'YouTube Music');
          songs.add(
            Track(
              id: topVideoId,
              title: title.isEmpty ? 'Unknown Track' : title,
              artist: artist,
              artworkUrl: _extractThumbnail(cardShelf),
            ),
          );
        }
        for (final nested in _asList(cardShelf['contents'])) {
          if (nested is! Map<String, dynamic>) continue;
          final renderer = nested['musicResponsiveListItemRenderer'];
          if (renderer is Map<String, dynamic>) {
            _addSearchResponsiveItem(
              renderer,
              shelfTitle: '',
              songs: songs,
              albums: albums,
              artists: artists,
              playlists: playlists,
            );
          }
        }
        continue;
      }

      final directShelf = section['musicShelfRenderer'];
      if (directShelf is Map<String, dynamic>) {
        final shelfTitle = _extractText(directShelf['title']).toLowerCase();
        for (final rawItem in _asList(directShelf['contents'])) {
          if (rawItem is! Map<String, dynamic>) continue;
          final renderer = rawItem['musicResponsiveListItemRenderer'];
          if (renderer is Map<String, dynamic>) {
            _addSearchResponsiveItem(
              renderer,
              shelfTitle: shelfTitle,
              songs: songs,
              albums: albums,
              artists: artists,
              playlists: playlists,
            );
          }
        }
        continue;
      }

      final itemSection = section['itemSectionRenderer'];
      if (itemSection is Map<String, dynamic>) {
        for (final inner in _asList(itemSection['contents'])) {
          if (inner is! Map<String, dynamic>) continue;
          final innerShelf = inner['musicShelfRenderer'];
          if (innerShelf is Map<String, dynamic>) {
            final shelfTitle = _extractText(innerShelf['title']).toLowerCase();
            for (final rawItem in _asList(innerShelf['contents'])) {
              if (rawItem is! Map<String, dynamic>) continue;
              final renderer = rawItem['musicResponsiveListItemRenderer'];
              if (renderer is Map<String, dynamic>) {
                _addSearchResponsiveItem(
                  renderer,
                  shelfTitle: shelfTitle,
                  songs: songs,
                  albums: albums,
                  artists: artists,
                  playlists: playlists,
                );
              }
            }
            continue;
          }
          final renderer = inner['musicResponsiveListItemRenderer'];
          if (renderer is Map<String, dynamic>) {
            _addSearchResponsiveItem(
              renderer,
              shelfTitle: '',
              songs: songs,
              albums: albums,
              artists: artists,
              playlists: playlists,
            );
          }
        }
      }
    }

    return SearchResults(
      songs: songs,
      albums: albums,
      artists: artists,
      playlists: playlists,
    );
  }

  static void _addSearchResponsiveItem(
    Map<String, dynamic> renderer, {
    required String shelfTitle,
    required List<Track> songs,
    required List<BrowseItem> albums,
    required List<BrowseItem> artists,
    required List<BrowseItem> playlists,
  }) {
    final browseId = _asString(
      _path(renderer, ['navigationEndpoint', 'browseEndpoint', 'browseId']),
    );
    final videoId = _extractVideoId(renderer);

    if (videoId.isNotEmpty) {
      final track = _parseResponsiveTrack(renderer);
      if (track != null && !songs.any((s) => s.id == track.id)) {
        songs.add(track);
      }
      return;
    }

    if (browseId.isEmpty) return;

    final title = _extractColumnText(renderer, 0);
    final subtitle = _extractColumnText(renderer, 1);
    final artwork = _extractThumbnail(renderer);
    final pageType = _asString(
      _path(renderer, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseEndpointContextSupportedConfigs',
        'browseEndpointContextMusicConfig',
        'pageType',
      ]),
    );

    if (pageType.contains('ALBUM') || shelfTitle.contains('album')) {
      albums.add(
        BrowseItem(
          id: browseId,
          title: title,
          subtitle: subtitle,
          artworkUrl: artwork,
          type: BrowseItemType.album,
        ),
      );
    } else if (pageType.contains('ARTIST') ||
        browseId.startsWith('UC') ||
        shelfTitle.contains('artist')) {
      artists.add(
        BrowseItem(
          id: browseId,
          title: title,
          subtitle: subtitle,
          artworkUrl: artwork,
          type: BrowseItemType.artist,
        ),
      );
    } else {
      playlists.add(
        BrowseItem(
          id: browseId,
          title: title,
          subtitle: subtitle,
          artworkUrl: artwork,
          type: BrowseItemType.playlist,
        ),
      );
    }
  }

  static List<Track> parseBrowseTracks(
    Map<String, dynamic> json, {
    String fallbackArtist = '',
    String fallbackAlbum = '',
    String fallbackArtwork = '',
  }) {
    final tracks = <Track>[];

    // Extract header metadata for Albums / Playlists (tracks inside albums omit thumbnails/artist).
    final twoColHeader = _path(json, [
      'contents',
      'twoColumnBrowseResultsRenderer',
      'tabs',
      0,
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
      0,
      'musicResponsiveHeaderRenderer',
    ]);
    final headerRenderer = twoColHeader is Map<String, dynamic>
        ? twoColHeader
        : _path(json, ['header', 'musicDetailHeaderRenderer']);

    var resolvedAlbum = fallbackAlbum;
    var resolvedArtist = fallbackArtist;
    var resolvedArt = fallbackArtwork;

    if (headerRenderer is Map<String, dynamic>) {
      final hdrTitle = _extractText(headerRenderer['title']);
      if (hdrTitle.isNotEmpty) resolvedAlbum = hdrTitle;
      final hdrStrap = _extractText(headerRenderer['straplineTextOne']);
      if (hdrStrap.isNotEmpty) resolvedArtist = hdrStrap;
      final hdrArt = _extractThumbnail(headerRenderer);
      if (hdrArt.isNotEmpty) resolvedArt = hdrArt;
    }

    // Album / Playlist two-column or single-column layouts
    final twoColSecondary = _asList(
      _path(json, [
        'contents',
        'twoColumnBrowseResultsRenderer',
        'secondaryContents',
        'sectionListRenderer',
        'contents',
      ]),
    );
    final twoColPrimary = _asList(
      _path(json, [
        'contents',
        'twoColumnBrowseResultsRenderer',
        'tabs',
        0,
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]),
    );
    final singleColTabs = _asList(
      _path(json, [
        'contents',
        'singleColumnBrowseResultsRenderer',
        'tabs',
      ]),
    );

    final sections = <dynamic>[
      ...twoColSecondary,
      ...twoColPrimary,
      if (singleColTabs.isNotEmpty)
        ..._asList(
          _path(singleColTabs.first, [
            'tabRenderer',
            'content',
            'sectionListRenderer',
            'contents',
          ]),
        ),
    ];

    for (final section in sections) {
      if (section is! Map<String, dynamic>) continue;
      final shelf =
          section['musicShelfRenderer'] ?? section['musicPlaylistShelfRenderer'];
      if (shelf is Map<String, dynamic>) {
        for (final item in _asList(shelf['contents'])) {
          if (item is! Map<String, dynamic>) continue;
          final renderer = item['musicResponsiveListItemRenderer'];
          if (renderer is Map<String, dynamic>) {
            final track = _parseResponsiveTrack(
              renderer,
              fallbackArtist: resolvedArtist,
              fallbackAlbum: resolvedAlbum,
              fallbackArtwork: resolvedArt,
            );
            if (track != null) tracks.add(track);
          }
        }
      }
      final carousel = section['musicCarouselShelfRenderer'];
      if (carousel is Map<String, dynamic>) {
        for (final item in _asList(carousel['contents'])) {
          if (item is! Map<String, dynamic>) continue;
          final responsive = item['musicResponsiveListItemRenderer'];
          if (responsive is Map<String, dynamic>) {
            final track = _parseResponsiveTrack(
              responsive,
              fallbackArtist: resolvedArtist,
              fallbackAlbum: resolvedAlbum,
              fallbackArtwork: resolvedArt,
            );
            if (track != null) tracks.add(track);
          }
          final twoRow = item['musicTwoRowItemRenderer'];
          if (twoRow is Map<String, dynamic>) {
            final track = _parseTwoRowTrack(twoRow);
            if (track != null) tracks.add(track);
          }
        }
      }
    }

    return tracks;
  }

  /// Extracts an underlying `OLAK5uy_...` / `PL...` / `RD...` audio playlist ID
  /// from an album/playlist `/browse` response header when track rows need `/next`.
  static String? extractBrowseAudioPlaylistId(Map<String, dynamic> json) {
    final twoColHeader = _path(json, [
      'contents',
      'twoColumnBrowseResultsRenderer',
      'tabs',
      0,
      'tabRenderer',
      'content',
      'sectionListRenderer',
      'contents',
      0,
      'musicResponsiveHeaderRenderer',
    ]);
    final header = twoColHeader is Map<String, dynamic>
        ? twoColHeader
        : _path(json, ['header', 'musicDetailHeaderRenderer']);
    if (header is! Map<String, dynamic>) return null;

    for (final btn in _asList(header['buttons'])) {
      if (btn is! Map<String, dynamic>) continue;
      final playId = _asString(_path(btn, [
        'musicPlayButtonRenderer',
        'playNavigationEndpoint',
        'watchPlaylistEndpoint',
        'playlistId',
      ]));
      if (playId.isNotEmpty) return playId;
    }

    final menuItems = _asList(_path(header, ['menu', 'menuRenderer', 'items']));
    for (final item in menuItems) {
      if (item is! Map<String, dynamic>) continue;
      final plId = _asString(_path(item, [
        'menuNavigationItemRenderer',
        'navigationEndpoint',
        'watchPlaylistEndpoint',
        'playlistId',
      ]));
      if (plId.isNotEmpty) return plId;
    }
    return null;
  }

  static List<BrowseItem> parseLibraryPlaylists(Map<String, dynamic> json) {
    final playlists = <BrowseItem>[];
    final tabs = _asList(
      _path(json, [
        'contents',
        'singleColumnBrowseResultsRenderer',
        'tabs',
      ]),
    );
    if (tabs.isEmpty) return playlists;

    final sectionContents = _asList(
      _path(tabs.first, [
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]),
    );

    for (final section in sectionContents) {
      if (section is! Map<String, dynamic>) continue;
      final grid = section['gridRenderer'];
      if (grid is! Map<String, dynamic>) continue;

      for (final item in _asList(grid['items'])) {
        if (item is! Map<String, dynamic>) continue;
        final twoRow = item['musicTwoRowItemRenderer'];
        if (twoRow is Map<String, dynamic>) {
          final parsed = _parseTwoRowBrowseItem(twoRow);
          if (parsed != null) playlists.add(parsed);
        }
      }
    }
    return playlists;
  }

  static String parseAccountName(Map<String, dynamic> json) {
    return parseAccountProfile(json).name;
  }

  /// Extracts YouTube Music account display name, `@handle`/email, and avatar URL
  /// from `/account/account_menu` (`activeAccountHeaderRenderer`).
  static ({String name, String handle, String avatarUrl}) parseAccountProfile(
    Map<String, dynamic> json,
  ) {
    final found = _extractAccountProfileRecursive(json);
    return found ?? (name: '', handle: '', avatarUrl: '');
  }

  static ({String name, String handle, String avatarUrl})?
      _extractAccountProfileRecursive(dynamic node) {
    if (node is Map<String, dynamic>) {
      if (node.containsKey('accountName')) {
        final name = _extractText(node['accountName']);
        final channelHandle = _extractText(node['channelHandle']);
        final email = _extractText(node['email']);
        final handle = channelHandle.isNotEmpty ? channelHandle : email;
        final photoThumbs = _asList(_path(node, ['accountPhoto', 'thumbnails']));
        final fallbackThumbs = photoThumbs.isNotEmpty
            ? photoThumbs
            : _asList(_path(node, ['avatar', 'thumbnails']));
        var avatarUrl = '';
        if (fallbackThumbs.isNotEmpty) {
          avatarUrl = _asString((fallbackThumbs.last as Map?)?['url']);
          if (avatarUrl.startsWith('//')) {
            avatarUrl = 'https:$avatarUrl';
          }
        }
        if (name.isNotEmpty || handle.isNotEmpty || avatarUrl.isNotEmpty) {
          return (name: name, handle: handle, avatarUrl: avatarUrl);
        }
      }
      for (final value in node.values) {
        final found = _extractAccountProfileRecursive(value);
        if (found != null) return found;
      }
    } else if (node is List<dynamic>) {
      for (final item in node) {
        final found = _extractAccountProfileRecursive(item);
        if (found != null) return found;
      }
    }
    return null;
  }

  static List<Track> parseUpNextTracks(Map<String, dynamic> json) {
    final tracks = <Track>[];
    final contents = _asList(
      _path(json, [
        'contents',
        'singleColumnMusicWatchNextResultsRenderer',
        'tabbedRenderer',
        'watchNextTabbedResultsRenderer',
        'tabs',
      ]),
    );
    if (contents.isEmpty) return tracks;

    final queueItems = _asList(
      _path(contents.first, [
        'tabRenderer',
        'content',
        'musicQueueRenderer',
        'content',
        'playlistPanelRenderer',
        'contents',
      ]),
    );

    for (final item in queueItems) {
      if (item is! Map<String, dynamic>) continue;
      final renderer = item['playlistPanelVideoRenderer'];
      if (renderer is! Map<String, dynamic>) continue;

      final videoId = _asString(renderer['videoId']);
      if (videoId.isEmpty) continue;

      final title = _extractText(renderer['title']);
      final artist = _extractText(renderer['shortBylineText']);
      final durationText = _extractText(renderer['lengthText']);
      final artwork = _extractThumbnail(renderer);

      tracks.add(
        Track(
          id: videoId,
          title: title.isEmpty ? 'Unknown Title' : title,
          artist: artist.isEmpty ? 'Unknown Artist' : artist,
          duration: _parseDuration(durationText),
          artworkUrl: artwork,
        ),
      );
    }
    return tracks;
  }

  static Track? _parseResponsiveTrack(
    Map<String, dynamic> renderer, {
    String fallbackArtist = '',
    String fallbackAlbum = '',
    String fallbackArtwork = '',
  }) {
    final videoId = _extractVideoId(renderer);
    if (videoId.isEmpty) return null;

    final title = _extractColumnText(renderer, 0);
    final secondary = _extractColumnText(renderer, 1);
    final parts = secondary
        .split('•')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final artist = parts.isNotEmpty && !_looksLikeDuration(parts.first)
        ? parts.first
        : (fallbackArtist.isNotEmpty ? fallbackArtist : 'Unknown Artist');
    final album = parts.length >= 2 && !_looksLikeDuration(parts[1])
        ? parts[1]
        : fallbackAlbum;

    var durationStr = parts.isNotEmpty && _looksLikeDuration(parts.last)
        ? parts.last
        : '';
    if (durationStr.isEmpty) {
      durationStr = _extractFixedColumnText(renderer, 0);
    }

    final thumb = _extractThumbnail(renderer);
    return Track(
      id: videoId,
      title: title.isEmpty ? 'Unknown Track' : title,
      artist: artist,
      album: album,
      duration: _parseDuration(durationStr),
      artworkUrl: thumb.isNotEmpty ? thumb : fallbackArtwork,
    );
  }

  static String _extractFixedColumnText(
    Map<String, dynamic> renderer,
    int index,
  ) {
    final cols = _asList(renderer['fixedColumns']);
    if (index >= cols.length) return '';
    return _extractText(
      _path(cols[index], ['musicResponsiveListItemFixedColumnRenderer', 'text']),
    );
  }

  static BrowseItem? _parseNavButtonItem(Map<String, dynamic> renderer) {
    final browseId = _asString(
      _path(renderer, ['clickCommand', 'browseEndpoint', 'browseId']),
    );
    if (browseId.isEmpty) return null;

    final title = _extractText(renderer['buttonText']);
    if (title.isEmpty) return null;

    final params = _asString(
      _path(renderer, ['clickCommand', 'browseEndpoint', 'params']),
    );
    final rawColor = _path(renderer, ['solid', 'leftStripeColor']);
    final colorValue = rawColor is int ? rawColor : null;

    return BrowseItem(
      id: browseId,
      title: title,
      subtitle: '',
      artworkUrl: '',
      type: BrowseItemType.playlist,
      browseParams: params.isNotEmpty ? params : null,
      accentColorValue: colorValue,
    );
  }

  static BrowseItem? _parseResponsiveBrowseItem(Map<String, dynamic> renderer) {
    final browseId = _asString(
      _path(renderer, ['navigationEndpoint', 'browseEndpoint', 'browseId']),
    );
    if (browseId.isEmpty) return null;

    final title = _extractColumnText(renderer, 0);
    final subtitle = _extractColumnText(renderer, 1);
    final pageType = _asString(
      _path(renderer, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseEndpointContextSupportedConfigs',
        'browseEndpointContextMusicConfig',
        'pageType',
      ]),
    );

    final type = (pageType.contains('ARTIST') || browseId.startsWith('UC'))
        ? BrowseItemType.artist
        : pageType.contains('ALBUM')
            ? BrowseItemType.album
            : BrowseItemType.playlist;

    return BrowseItem(
      id: browseId,
      title: title.isEmpty ? 'Artist' : title,
      subtitle: subtitle,
      artworkUrl: _extractThumbnail(renderer),
      type: type,
    );
  }

  static Track? _parseTwoRowTrack(Map<String, dynamic> renderer) {
    final videoId = _asString(
      _path(renderer, ['navigationEndpoint', 'watchEndpoint', 'videoId']),
    );
    if (videoId.isEmpty) return null;

    final title = _extractText(renderer['title']);
    final subtitle = _extractText(renderer['subtitle']);
    final parts = subtitle.split('•').map((s) => s.trim()).toList();
    final artist = parts.isNotEmpty && parts.first.isNotEmpty
        ? parts.first
        : 'YouTube Music';

    return Track(
      id: videoId,
      title: title.isEmpty ? 'Unknown Track' : title,
      artist: artist,
      artworkUrl: _extractThumbnail(renderer),
    );
  }

  static BrowseItem? _parseTwoRowBrowseItem(Map<String, dynamic> renderer) {
    final browseId = _asString(
      _path(renderer, ['navigationEndpoint', 'browseEndpoint', 'browseId']),
    );
    final watchPlaylistId = _asString(
      _path(renderer, [
        'navigationEndpoint',
        'watchPlaylistEndpoint',
        'playlistId',
      ]),
    );
    final id = browseId.isNotEmpty ? browseId : watchPlaylistId;
    if (id.isEmpty) return null;

    final title = _extractText(renderer['title']);
    final subtitle = _extractText(renderer['subtitle']);
    final pageType = _asString(
      _path(renderer, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseEndpointContextSupportedConfigs',
        'browseEndpointContextMusicConfig',
        'pageType',
      ]),
    );

    final type = pageType.contains('ALBUM')
        ? BrowseItemType.album
        : pageType.contains('ARTIST')
            ? BrowseItemType.artist
            : BrowseItemType.playlist;

    return BrowseItem(
      id: id,
      title: title.isEmpty ? 'Mix' : title,
      subtitle: subtitle,
      artworkUrl: _extractThumbnail(renderer),
      type: type,
      isWatchPlaylist: browseId.isEmpty && watchPlaylistId.isNotEmpty,
    );
  }

  static String _extractVideoId(Map<String, dynamic> renderer) {
    final direct = _asString(
      _path(renderer, [
        'overlay',
        'musicItemThumbnailOverlayRenderer',
        'content',
        'musicPlayButtonRenderer',
        'playNavigationEndpoint',
        'watchEndpoint',
        'videoId',
      ]),
    );
    if (direct.isNotEmpty) return direct;

    final directNav = _asString(
      _path(renderer, ['navigationEndpoint', 'watchEndpoint', 'videoId']),
    );
    if (directNav.isNotEmpty) return directNav;

    final doubleTap = _asString(
      _path(renderer, ['doubleTapCommand', 'watchEndpoint', 'videoId']),
    );
    if (doubleTap.isNotEmpty) return doubleTap;

    final playlistItemData = _asString(
      _path(renderer, ['playlistItemData', 'videoId']),
    );
    if (playlistItemData.isNotEmpty) return playlistItemData;

    final flexCols = _asList(renderer['flexColumns']);
    if (flexCols.isNotEmpty) {
      final runs = _asList(
        _path(flexCols.first, [
          'musicResponsiveListItemFlexColumnRenderer',
          'text',
          'runs',
        ]),
      );
      if (runs.isNotEmpty) {
        return _asString(
          _path(runs.first, ['navigationEndpoint', 'watchEndpoint', 'videoId']),
        );
      }
    }
    return '';
  }

  static String _extractColumnText(Map<String, dynamic> renderer, int index) {
    final cols = _asList(renderer['flexColumns']);
    if (index >= cols.length) return '';
    return _extractText(
      _path(cols[index], ['musicResponsiveListItemFlexColumnRenderer', 'text']),
    );
  }

  static String _extractThumbnail(Map<String, dynamic> renderer) {
    final thumbs = _asList(
      _path(renderer, [
        'thumbnail',
        'musicThumbnailRenderer',
        'thumbnail',
        'thumbnails',
      ]),
    );
    final fallbackThumbs = thumbs.isNotEmpty
        ? thumbs
        : _asList(
            _path(renderer, [
              'thumbnailRenderer',
              'musicThumbnailRenderer',
              'thumbnail',
              'thumbnails',
            ]),
          );
    final rawThumbs = fallbackThumbs.isNotEmpty
        ? fallbackThumbs
        : _asList(_path(renderer, ['thumbnail', 'thumbnails']));

    if (rawThumbs.isEmpty) return '';
    final url = _asString((rawThumbs.last as Map?)?['url']);
    return upscaleArtworkUrl(url);
  }

  /// Upgrades low-resolution Googleusercontent artwork URLs to 544x544.
  static String upscaleArtworkUrl(String url) {
    if (url.isEmpty) return '';
    return url.replaceAllMapped(
      RegExp(r'=w\d+-h\d+[^&\s]*'),
      (_) => '=w544-h544-l90-rj',
    );
  }

  static String _extractText(dynamic textObj) {
    if (textObj is! Map<String, dynamic>) return '';
    final simple = textObj['simpleText'];
    if (simple is String) return simple;
    final runs = _asList(textObj['runs']);
    return runs
        .whereType<Map<String, dynamic>>()
        .map((r) => _asString(r['text']))
        .join();
  }

  static bool _looksLikeDuration(String text) {
    return RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(text.trim());
  }

  static Duration _parseDuration(String text) {
    final parts = text.trim().split(':').map(int.tryParse).toList();
    if (parts.any((e) => e == null)) return Duration.zero;
    if (parts.length == 2) {
      return Duration(minutes: parts[0]!, seconds: parts[1]!);
    }
    if (parts.length == 3) {
      return Duration(hours: parts[0]!, minutes: parts[1]!, seconds: parts[2]!);
    }
    return Duration.zero;
  }

  static dynamic _path(dynamic root, List<Object> keys) {
    dynamic current = root;
    for (final key in keys) {
      if (key is String && current is Map<String, dynamic>) {
        current = current[key];
      } else if (key is int &&
          current is List<dynamic> &&
          key >= 0 &&
          key < current.length) {
        current = current[key];
      } else {
        return null;
      }
    }
    return current;
  }

  static List<dynamic> _asList(dynamic value) =>
      value is List<dynamic> ? value : const [];

  static String _asString(dynamic value) => value is String ? value : '';
}
