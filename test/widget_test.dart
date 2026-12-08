import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lumen/core/config/app_config.dart';
import 'package:lumen/core/models/track.dart';
import 'package:lumen/data/local/database.dart';
import 'package:lumen/data/local/settings_service.dart';
import 'package:lumen/data/repositories/repository_providers.dart';
import 'package:lumen/features/player/floating_mini_player.dart';
import 'package:lumen/features/search/collection_screen.dart';
import 'package:lumen/features/settings/settings_screen.dart';
import 'package:lumen/player/audio_player_handler.dart';
import 'package:lumen/player/player_providers.dart';

void main() {
  test('AppDatabase persists liked tracks and play history', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const track = Track(
      id: 'dQw4w9WgXcQ',
      title: 'Test Track',
      artist: 'Test Artist',
      album: 'Test Album',
      duration: Duration(seconds: 212),
    );

    final liked = await db.toggleLike(track);
    expect(liked, isTrue);

    final likedList = await db.watchLikedTracks().first;
    expect(likedList, hasLength(1));
    expect(likedList.first.id, equals('dQw4w9WgXcQ'));

    await db.recordPlayHistory(track);
    final history = await db.watchHistory().first;
    expect(history, hasLength(1));
  });

  testWidgets('FloatingMiniPlayer renders resolving track immediately while loading',
      (tester) async {
    const resolving = Track(
      id: '_Wj_dAYb_eo',
      title: 'Nona Kaka Sayang',
      artist: 'Maman Fvndy',
    );
    expect(CollectionScreen, isNotNull);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioHandlerProvider.overrideWithValue(AudioPlayerHandler()),
          currentTrackProvider.overrideWith((ref) => const Stream.empty()),
          isPlayingProvider.overrideWith((ref) => Stream.value(false)),
          positionProvider.overrideWith((ref) => Stream.value(Duration.zero)),
          durationProvider.overrideWith((ref) => Stream.value(Duration.zero)),
          resolvingTrackProvider.overrideWith((ref) => resolving),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Center(child: FloatingMiniPlayer()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Nona Kaka Sayang'), findsOneWidget);
    expect(find.textContaining('Resolving stream'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          audioHandlerProvider.overrideWithValue(AudioPlayerHandler()),
          currentTrackProvider.overrideWith((ref) => Stream.value(resolving)),
          isPlayingProvider.overrideWith((ref) => Stream.value(true)),
          positionProvider.overrideWith((ref) => Stream.value(Duration.zero)),
          durationProvider.overrideWith((ref) => Stream.value(Duration.zero)),
          resolvingTrackProvider.overrideWith((ref) => resolving),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Center(child: FloatingMiniPlayer()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
  });

  testWidgets(
      'SettingsScreen displays signed-out and signed-in account profile and persists audio toggle',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          audioHandlerProvider.overrideWithValue(AudioPlayerHandler()),
          likedTracksProvider.overrideWith((ref) => Stream.value(const [])),
          downloadedTracksProvider
              .overrideWith((ref) => Stream.value(const [])),
          playHistoryProvider.overrideWith((ref) => Stream.value(const [])),
          playlistsProvider.overrideWith((ref) => Stream.value(const [])),
          ytmSyncControllerProvider
              .overrideWith((ref) => _NoOpYtmSyncController(ref)),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Not signed in'), findsOneWidget);
    expect(find.text('Tap to sign in with Google'), findsOneWidget);
    expect(find.text('High-Quality Opus Stream'), findsOneWidget);

    // Toggle High-Quality Opus Stream and verify SharedPreferences persistence.
    expect(prefs.getBool('lumen_prefer_opus'), isNull);
    await tester.tap(find.text('High-Quality Opus Stream'));
    await tester.pump();
    expect(prefs.getBool('lumen_prefer_opus'), isFalse);

    // Render signed-in state with display name, handle, and signed-in controls.
    SharedPreferences.setMockInitialValues({
      'lumen_ytm_cookie': 'SAPISID=signed_in_token; SID=abc',
      'lumen_ytm_sapisid': 'signed_in_token',
      'lumen_ytm_account_name': 'Zack Boyya',
      'lumen_ytm_account_handle': '@zackboyya',
      'lumen_ytm_avatar_url': '',
    });
    final signedInPrefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(signedInPrefs),
          audioHandlerProvider.overrideWithValue(AudioPlayerHandler()),
          likedTracksProvider.overrideWith((ref) => Stream.value(const [])),
          downloadedTracksProvider
              .overrideWith((ref) => Stream.value(const [])),
          playHistoryProvider.overrideWith((ref) => Stream.value(const [])),
          playlistsProvider.overrideWith((ref) => Stream.value(const [])),
          ytmSyncControllerProvider
              .overrideWith((ref) => _NoOpYtmSyncController(ref)),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    expect(find.text('Zack Boyya'), findsOneWidget);
    expect(find.text('@zackboyya'), findsWidgets);
    expect(find.text('Signed in'), findsOneWidget);
    expect(find.text('Sync Library Now'), findsOneWidget);
    expect(find.text('Sign Out'), findsOneWidget);
  });

  test('AppConfig switches titles and channel metadata for UAT builds', () {
    expect(AppConfig.isUatEnv('prod'), isFalse);
    expect(AppConfig.appNameForEnv('prod'), equals('Lumen'));
    expect(AppConfig.brandHeaderForEnv('prod'), equals('LUMEN'));
    expect(AppConfig.versionTagForEnv('prod'), equals('v1.0.0'));

    expect(AppConfig.isUatEnv('uat'), isTrue);
    expect(AppConfig.isUatEnv('UAT'), isTrue);
    expect(AppConfig.appNameForEnv('uat'), equals('Lumen UAT'));
    expect(AppConfig.brandHeaderForEnv('uat'), equals('LUMEN UAT'));
    expect(
      AppConfig.notificationChannelIdForEnv('uat'),
      equals('com.lumen.lumen.uat.channel.audio'),
    );
    expect(
      AppConfig.notificationChannelNameForEnv('uat'),
      equals('Lumen UAT Playback'),
    );
    expect(AppConfig.versionTagForEnv('uat'), equals('v1.0.0-uat'));
  });
}

class _NoOpYtmSyncController extends YtmSyncController {
  _NoOpYtmSyncController(super.ref);

  @override
  Future<void> refreshAccountProfile() async {}

  @override
  Future<({int likedCount, int playlistCount})> syncLibrary() async =>
      (likedCount: 0, playlistCount: 0);
}
