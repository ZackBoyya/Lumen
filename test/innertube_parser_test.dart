import 'package:flutter_test/flutter_test.dart';

import 'package:lumen/data/innertube/innertube_parsers.dart';

void main() {
  test('InnerTubeParsers parses home carousel and upscales artwork', () {
    final mockHome = <String, dynamic>{
      'contents': {
        'singleColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicCarouselShelfRenderer': {
                          'header': {
                            'musicCarouselShelfBasicHeaderRenderer': {
                              'title': {
                                'runs': [
                                  {'text': 'Quick Picks'}
                                ]
                              }
                            }
                          },
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'playlistItemData': {'videoId': 'abc123XYZ'},
                                'thumbnail': {
                                  'musicThumbnailRenderer': {
                                    'thumbnail': {
                                      'thumbnails': [
                                        {
                                          'url':
                                              'https://lh3.googleusercontent.com/art=w120-h120-l90-rj'
                                        }
                                      ]
                                    }
                                  }
                                },
                                'flexColumns': [
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {'text': 'Midnight Horizon'}
                                        ]
                                      }
                                    }
                                  },
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {'text': 'Aether • Obsidian • 3:42'}
                                        ]
                                      }
                                    }
                                  }
                                ]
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

    final sections = InnerTubeParsers.parseHomeFeed(mockHome);
    expect(sections, hasLength(1));
    expect(sections.first.title, equals('Quick Picks'));
    expect(sections.first.tracks, hasLength(1));

    final track = sections.first.tracks.first;
    expect(track.id, equals('abc123XYZ'));
    expect(track.title, equals('Midnight Horizon'));
    expect(track.artist, equals('Aether'));
    expect(track.album, equals('Obsidian'));
    expect(track.duration, equals(const Duration(minutes: 3, seconds: 42)));
    expect(track.artworkUrl, contains('=w544-h544-l90-rj'));
  });

  test('InnerTubeParsers parses search musicCardShelfRenderer and itemSectionRenderer', () {
    final mockSearch = <String, dynamic>{
      'contents': {
        'tabbedSearchResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicCardShelfRenderer': {
                          'title': {
                            'runs': [
                              {'text': 'Blinding Lights'}
                            ]
                          },
                          'subtitle': {
                            'runs': [
                              {'text': 'Song • The Weeknd • 3:20'}
                            ]
                          },
                          'onTap': {
                            'watchEndpoint': {'videoId': '4NRXx6U8ABQ'}
                          }
                        }
                      },
                      {
                        'itemSectionRenderer': {
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'playlistItemData': {'videoId': 'fHI8X4OXluQ'},
                                'flexColumns': [
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {'text': 'Save Your Tears'}
                                        ]
                                      }
                                    }
                                  },
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {'text': 'The Weeknd • After Hours • 3:35'}
                                        ]
                                      }
                                    }
                                  }
                                ]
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

    final results = InnerTubeParsers.parseSearchResults(mockSearch);
    expect(results.songs, hasLength(2));
    expect(results.songs[0].id, equals('4NRXx6U8ABQ'));
    expect(results.songs[0].title, equals('Blinding Lights'));
    expect(results.songs[1].id, equals('fHI8X4OXluQ'));
    expect(results.songs[1].title, equals('Save Your Tears'));
  });

  test('parseBrowseTracks extracts album header and fixed-column track durations', () {
    final mockAlbumBrowse = {
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicResponsiveHeaderRenderer': {
                          'thumbnail': {
                            'musicThumbnailRenderer': {
                              'thumbnail': {
                                'thumbnails': [
                                  {
                                    'url':
                                        'https://lh3.googleusercontent.com/album-art=w544-h544-l90-rj',
                                    'width': 544,
                                    'height': 544,
                                  }
                                ]
                              }
                            }
                          },
                          'title': {
                            'runs': [
                              {'text': 'After Hours'}
                            ]
                          },
                          'subtitle': {
                            'runs': [
                              {'text': 'Album'},
                              {'text': ' • '},
                              {'text': '2020'}
                            ]
                          },
                          'straplineTextOne': {
                            'runs': [
                              {'text': 'The Weeknd'}
                            ]
                          }
                        }
                      }
                    ]
                  }
                }
              }
            }
          ],
          'secondaryContents': {
            'sectionListRenderer': {
              'contents': [
                {
                  'musicShelfRenderer': {
                    'contents': [
                      {
                        'musicResponsiveListItemRenderer': {
                          'playlistItemData': {'videoId': 'E3QiD99jKWg'},
                          'flexColumns': [
                            {
                              'musicResponsiveListItemFlexColumnRenderer': {
                                'text': {
                                  'runs': [
                                    {
                                      'text': 'Alone Again',
                                      'navigationEndpoint': {
                                        'watchEndpoint': {
                                          'videoId': 'E3QiD99jKWg'
                                        }
                                      }
                                    }
                                  ]
                                }
                              }
                            },
                            {
                              'musicResponsiveListItemFlexColumnRenderer': {
                                'text': {}
                              }
                            }
                          ],
                          'fixedColumns': [
                            {
                              'musicResponsiveListItemFixedColumnRenderer': {
                                'text': {
                                  'runs': [
                                    {'text': '4:11'}
                                  ]
                                }
                              }
                            }
                          ]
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
    };

    final tracks = InnerTubeParsers.parseBrowseTracks(mockAlbumBrowse);
    expect(tracks, hasLength(1));
    expect(tracks.first.id, equals('E3QiD99jKWg'));
    expect(tracks.first.title, equals('Alone Again'));
    expect(tracks.first.artist, equals('The Weeknd'));
    expect(tracks.first.album, equals('After Hours'));
    expect(tracks.first.duration, equals(const Duration(minutes: 4, seconds: 11)));
    expect(
      tracks.first.artworkUrl,
      equals('https://lh3.googleusercontent.com/album-art=w544-h544-l90-rj'),
    );
  });

  test('extractBrowseAudioPlaylistId resolves OLAK playlist fallback from album header',
      () {
    final mockAlbumHeader = <String, dynamic>{
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicResponsiveHeaderRenderer': {
                          'buttons': [
                            {
                              'musicPlayButtonRenderer': {
                                'playNavigationEndpoint': {
                                  'watchPlaylistEndpoint': {
                                    'playlistId': 'OLAK5uy_mockAlbumList'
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

    expect(
      InnerTubeParsers.extractBrowseAudioPlaylistId(mockAlbumHeader),
      equals('OLAK5uy_mockAlbumList'),
    );
  });

  test('InnerTubeParsers extracts continuation token and parses home continuation shelves',
      () {
    final mockInitial = <String, dynamic>{
      'contents': {
        'singleColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': const [],
                    'continuations': [
                      {
                        'nextContinuationData': {
                          'continuation': '4qmFsgK_next_page_token',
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

    expect(
      InnerTubeParsers.extractHomeContinuationToken(mockInitial),
      equals('4qmFsgK_next_page_token'),
    );

    final mockContinuation = <String, dynamic>{
      'continuationContents': {
        'sectionListContinuation': {
          'contents': [
            {
              'musicImmersiveCarouselShelfRenderer': {
                'header': {
                  'musicCarouselShelfBasicHeaderRenderer': {
                    'title': {
                      'runs': [
                        {'text': 'Trending songs'}
                      ]
                    }
                  }
                },
                'contents': [
                  {
                    'musicResponsiveListItemRenderer': {
                      'playlistItemData': {'videoId': 'trend01'},
                      'flexColumns': [
                        {
                          'musicResponsiveListItemFlexColumnRenderer': {
                            'text': {
                              'runs': [
                                {'text': 'Starboy'}
                              ]
                            }
                          }
                        },
                        {
                          'musicResponsiveListItemFlexColumnRenderer': {
                            'text': {
                              'runs': [
                                {'text': 'The Weeknd'}
                              ]
                            }
                          }
                        }
                      ]
                    }
                  }
                ]
              }
            }
          ]
        }
      }
    };

    final contSections =
        InnerTubeParsers.parseHomeContinuation(mockContinuation);
    expect(contSections, hasLength(1));
    expect(contSections.first.title, equals('Trending songs'));
    expect(contSections.first.tracks.first.id, equals('trend01'));
  });
}
