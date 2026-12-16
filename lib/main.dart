import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/config/app_config.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/innertube/webview_js_bridge.dart';
import 'data/innertube/ytm_auth_service.dart';
import 'data/local/settings_service.dart';
import 'player/audio_player_handler.dart';
import 'player/player_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final prefs = await SharedPreferences.getInstance();
  final preloadedSecrets = await PreloadedYtmSecrets.load(prefs);
  final audioHandler = await AudioService.init<AudioPlayerHandler>(
    builder: () => AudioPlayerHandler(),
    config: AudioServiceConfig(
      androidNotificationChannelId: AppConfig.notificationChannelId,
      androidNotificationChannelName: AppConfig.notificationChannelName,
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );

  final gapless = prefs.getBool('lumen_gapless_enabled') ?? true;
  final crossfade = prefs.getInt('lumen_crossfade_seconds') ?? 4;
  final speed = prefs.getDouble('lumen_playback_speed') ?? 1.0;
  final skipSilence = prefs.getBool('lumen_skip_silence') ?? false;
  final normalize = prefs.getBool('lumen_loudness_normalization') ?? false;
  await audioHandler.setGaplessEnabled(gapless);
  await audioHandler.setCrossfadeSeconds(crossfade);
  await audioHandler.setSpeed(speed);
  await audioHandler.setSkipSilenceEnabled(skipSilence);
  await audioHandler.setLoudnessNormalization(normalize);

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        preloadedYtmSecretsProvider.overrideWithValue(preloadedSecrets),
        audioHandlerProvider.overrideWithValue(audioHandler),
      ],
      child: const LumenApp(),
    ),
  );
}

class LumenApp extends ConsumerWidget {
  const LumenApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: LumenTheme.dark(),
      routerConfig: router,
      builder: (context, child) {
        return Stack(
          children: [
            const Positioned(
              left: 0,
              top: 0,
              child: HiddenWebViewHost(),
            ),
            ?child,
          ],
        );
      },
    );
  }
}
