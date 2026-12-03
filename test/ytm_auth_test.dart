import 'package:flutter_test/flutter_test.dart';

import 'package:lumen/data/innertube/innertube_parsers.dart';
import 'package:lumen/data/innertube/ytm_auth_service.dart';

void main() {
  test('YtmAuthNotifier extracts SAPISID and builds SAPISIDHASH', () {
    const cookie =
        'VISITOR_INFO1_LIVE=xyz; SAPISID=abc123SAPISID; SID=sidval';
    final sapisid = YtmAuthNotifier.extractSapisid(cookie);
    expect(sapisid, equals('abc123SAPISID'));

    final hash = YtmAuthNotifier.buildSapisidHash(
      sapisid,
      timestampSeconds: 1700000000,
    );
    expect(hash, startsWith('SAPISIDHASH 1700000000_'));
    expect(hash.split('_').last, hasLength(40));
  });

  test('InnerTubeParsers parses library playlists grid', () {
    final mockPlaylists = <String, dynamic>{
      'contents': {
        'singleColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'gridRenderer': {
                          'items': [
                            {
                              'musicTwoRowItemRenderer': {
                                'navigationEndpoint': {
                                  'browseEndpoint': {
                                    'browseId': 'VLPL123456',
                                  }
                                },
                                'title': {
                                  'runs': [
                                    {'text': 'My Gym Mix'}
                                  ]
                                },
                                'subtitle': {
                                  'runs': [
                                    {'text': 'Playlist • 24 songs'}
                                  ]
                                },
                                'thumbnailRenderer': {
                                  'musicThumbnailRenderer': {
                                    'thumbnail': {
                                      'thumbnails': [
                                        {
                                          'url':
                                              'https://lh3.googleusercontent.com/pl=w120-h120'
                                        }
                                      ]
                                    }
                                  }
                                }
                              }
                            }
                          ]
                        }
                      }
                    ]
                  }
                }
              }
            }
          ]
        }
      }
    };

    final playlists = InnerTubeParsers.parseLibraryPlaylists(mockPlaylists);
    expect(playlists, hasLength(1));
    expect(playlists.first.id, equals('VLPL123456'));
    expect(playlists.first.title, equals('My Gym Mix'));
    expect(playlists.first.artworkUrl, contains('=w544-h544-l90-rj'));
  });
}
