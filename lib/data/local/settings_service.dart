import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AudioSettingsState {
  const AudioSettingsState({
    this.gaplessEnabled = true,
    this.crossfadeSeconds = 4,
    this.playbackSpeed = 1.0,
    this.preferOpusHighQuality = true,
  });

  final bool gaplessEnabled;
  final int crossfadeSeconds;
  final double playbackSpeed;
  final bool preferOpusHighQuality;

  AudioSettingsState copyWith({
    bool? gaplessEnabled,
    int? crossfadeSeconds,
    double? playbackSpeed,
    bool? preferOpusHighQuality,
  }) {
    return AudioSettingsState(
      gaplessEnabled: gaplessEnabled ?? this.gaplessEnabled,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      preferOpusHighQuality:
          preferOpusHighQuality ?? this.preferOpusHighQuality,
    );
  }
}

class SettingsNotifier extends StateNotifier<AudioSettingsState> {
  SettingsNotifier(this._prefs)
      : super(
          AudioSettingsState(
            gaplessEnabled: _prefs.getBool(_kGapless) ?? true,
            crossfadeSeconds: _prefs.getInt(_kCrossfade) ?? 4,
            playbackSpeed: _prefs.getDouble(_kSpeed) ?? 1.0,
            preferOpusHighQuality: _prefs.getBool(_kPreferOpus) ?? true,
          ),
        );

  final SharedPreferences _prefs;

  static const _kGapless = 'lumen_gapless_enabled';
  static const _kCrossfade = 'lumen_crossfade_seconds';
  static const _kSpeed = 'lumen_playback_speed';
  static const _kPreferOpus = 'lumen_prefer_opus';

  Future<void> setGapless(bool enabled) async {
    state = state.copyWith(gaplessEnabled: enabled);
    await _prefs.setBool(_kGapless, enabled);
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    final clamped = seconds.clamp(0, 12);
    state = state.copyWith(crossfadeSeconds: clamped);
    await _prefs.setInt(_kCrossfade, clamped);
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    state = state.copyWith(playbackSpeed: clamped);
    await _prefs.setDouble(_kSpeed, clamped);
  }

  Future<void> setPreferOpusHighQuality(bool preferOpus) async {
    state = state.copyWith(preferOpusHighQuality: preferOpus);
    await _prefs.setBool(_kPreferOpus, preferOpus);
  }
}

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('SharedPreferences must be overridden at startup');
});

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AudioSettingsState>((ref) {
  return SettingsNotifier(ref.watch(sharedPreferencesProvider));
});
