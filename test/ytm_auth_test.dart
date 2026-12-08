import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('InnerTubeParsers parses account display name, handle, and avatar URL',
      () {
    final mockAccountMenu = <String, dynamic>{
      'actions': [
        {
          'openPopupAction': {
            'popup': {
              'multiPageMenuRenderer': {
                'header': {
                  'activeAccountHeaderRenderer': {
                    'accountName': {
                      'runs': [
                        {'text': 'Zack Boyya'}
                      ]
                    },
                    'channelHandle': {
                      'runs': [
                        {'text': '@zackboyya'}
                      ]
                    },
                    'accountPhoto': {
                      'thumbnails': [
                        {
                          'url': '//yt3.ggpht.com/avatar=s88-c-k-c0x00ffffff-no-rj'
                        }
                      ]
                    }
                  }
                }
              }
            }
          }
        }
      ]
    };

    final profile = InnerTubeParsers.parseAccountProfile(mockAccountMenu);
    expect(profile.name, equals('Zack Boyya'));
    expect(profile.handle, equals('@zackboyya'));
    expect(
      profile.avatarUrl,
      equals('https://yt3.ggpht.com/avatar=s88-c-k-c0x00ffffff-no-rj'),
    );
    expect(InnerTubeParsers.parseAccountName(mockAccountMenu), 'Zack Boyya');
  });

  test('YtmAuthNotifier persists and clears profile fields on signOut',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final notifier = YtmAuthNotifier(prefs);

    final ok = await notifier.saveCookie(
      'SAPISID=test_sapisid_value; SID=sidval',
      accountName: 'Zack Boyya',
      accountHandle: '@zackboyya',
      avatarUrl: 'https://yt3.ggpht.com/avatar.jpg',
    );
    expect(ok, isTrue);
    expect(notifier.state.isSignedIn, isTrue);
    expect(notifier.state.accountName, equals('Zack Boyya'));
    expect(notifier.state.accountHandle, equals('@zackboyya'));
    expect(
      notifier.state.avatarUrl,
      equals('https://yt3.ggpht.com/avatar.jpg'),
    );

    final reloaded = YtmAuthNotifier(prefs);
    expect(reloaded.state.accountName, equals('Zack Boyya'));
    expect(reloaded.state.accountHandle, equals('@zackboyya'));
    expect(reloaded.state.avatarUrl, equals('https://yt3.ggpht.com/avatar.jpg'));

    await notifier.signOut();
    expect(notifier.state.isSignedIn, isFalse);
    expect(notifier.state.accountName, isEmpty);
    expect(notifier.state.accountHandle, isEmpty);
    expect(notifier.state.avatarUrl, isEmpty);
  });

  test('PreloadedYtmSecrets migrates plaintext cookies into secure vault and removes plaintext keys',
      () async {
    SharedPreferences.setMockInitialValues({
      'lumen_ytm_cookie': 'SAPISID=legacy_sapisid; SID=legacy_sid',
      'lumen_ytm_sapisid': 'legacy_sapisid',
    });
    final prefs = await SharedPreferences.getInstance();
    final vault = _MemoryVault();

    final loaded = await PreloadedYtmSecrets.load(prefs, vault: vault);
    expect(loaded.cookie, equals('SAPISID=legacy_sapisid; SID=legacy_sid'));
    expect(loaded.sapisid, equals('legacy_sapisid'));
    expect(vault.data['lumen_ytm_cookie'], equals(loaded.cookie));
    expect(vault.data['lumen_ytm_sapisid'], equals(loaded.sapisid));
    expect(prefs.getString('lumen_ytm_cookie'), isNull);
    expect(prefs.getString('lumen_ytm_sapisid'), isNull);

    final notifier = YtmAuthNotifier(prefs, preloadedSecrets: loaded);
    expect(notifier.state.isSignedIn, isTrue);

    await notifier.saveCookie('SAPISID=new_sapi; SID=new_sid');
    expect(vault.data['lumen_ytm_cookie'], equals('SAPISID=new_sapi; SID=new_sid'));
    expect(vault.data['lumen_ytm_sapisid'], equals('new_sapi'));
    expect(prefs.getString('lumen_ytm_cookie'), isNull);
    expect(prefs.getString('lumen_ytm_sapisid'), isNull);

    await notifier.signOut();
    expect(vault.data, isEmpty);
  });
}

class _MemoryVault implements SecureSessionVault {
  final Map<String, String> data = {};

  @override
  Future<void> delete(String key) async => data.remove(key);

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;
}
