import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum StreamQuality {
  high('High', 'Best available bitrate', null),
  balanced('Balanced', 'Target ~128 kbps', 140),
  saver('Data Saver', 'Target ~70 kbps', 76);

  const StreamQuality(this.label, this.subtitle, this.maxBitrateKbps);
  final String label;
  final String subtitle;
  final int? maxBitrateKbps;

  static StreamQuality fromKey(String? key) {
    return StreamQuality.values.firstWhere(
      (q) => q.name == key,
      orElse: () => StreamQuality.high,
    );
  }
}

class AudioSettingsState {
  const AudioSettingsState({
    this.gaplessEnabled = true,
    this.crossfadeSeconds = 4,
    this.playbackSpeed = 1.0,
    this.preferOpusHighQuality = true,
    this.streamQuality = StreamQuality.high,
    this.skipSilenceEnabled = false,
    this.loudnessNormalization = false,
    this.autoPlayRadio = true,
    this.contentRegion = 'MY',
    this.contentLanguage = 'en',
    this.visitorData = '',
  });

  final bool gaplessEnabled;
  final int crossfadeSeconds;
  final double playbackSpeed;
  final bool preferOpusHighQuality;
  final StreamQuality streamQuality;
  final bool skipSilenceEnabled;
  final bool loudnessNormalization;
  final bool autoPlayRadio;
  final String contentRegion;
  final String contentLanguage;
  final String visitorData;

  /// Resolves `'AUTO'` to the device's country code (falling back to `'MY'`).
  String get effectiveContentRegion {
    final trimmed = contentRegion.trim().toUpperCase();
    if (trimmed.isNotEmpty && trimmed != 'AUTO') return trimmed;
    final country = PlatformDispatcher.instance.locale.countryCode?.trim();
    if (country != null && country.length == 2) {
      return country.toUpperCase();
    }
    return 'MY';
  }

  AudioSettingsState copyWith({
    bool? gaplessEnabled,
    int? crossfadeSeconds,
    double? playbackSpeed,
    bool? preferOpusHighQuality,
    StreamQuality? streamQuality,
    bool? skipSilenceEnabled,
    bool? loudnessNormalization,
    bool? autoPlayRadio,
    String? contentRegion,
    String? contentLanguage,
    String? visitorData,
  }) {
    return AudioSettingsState(
      gaplessEnabled: gaplessEnabled ?? this.gaplessEnabled,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      preferOpusHighQuality:
          preferOpusHighQuality ?? this.preferOpusHighQuality,
      streamQuality: streamQuality ?? this.streamQuality,
      skipSilenceEnabled: skipSilenceEnabled ?? this.skipSilenceEnabled,
      loudnessNormalization:
          loudnessNormalization ?? this.loudnessNormalization,
      autoPlayRadio: autoPlayRadio ?? this.autoPlayRadio,
      contentRegion: contentRegion ?? this.contentRegion,
      contentLanguage: contentLanguage ?? this.contentLanguage,
      visitorData: visitorData ?? this.visitorData,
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
            streamQuality:
                StreamQuality.fromKey(_prefs.getString(_kStreamQuality)),
            skipSilenceEnabled: _prefs.getBool(_kSkipSilence) ?? false,
            loudnessNormalization: _prefs.getBool(_kNormalize) ?? false,
            autoPlayRadio: _prefs.getBool(_kAutoPlayRadio) ?? true,
            contentRegion: _prefs.getString(_kContentRegion) ?? 'MY',
            contentLanguage: _prefs.getString(_kContentLanguage) ?? 'en',
            visitorData: _prefs.getString(_kVisitorData) ?? '',
          ),
        );

  final SharedPreferences _prefs;

  static const _kGapless = 'lumen_gapless_enabled';
  static const _kCrossfade = 'lumen_crossfade_seconds';
  static const _kSpeed = 'lumen_playback_speed';
  static const _kPreferOpus = 'lumen_prefer_opus';
  static const _kStreamQuality = 'lumen_stream_quality';
  static const _kSkipSilence = 'lumen_skip_silence';
  static const _kNormalize = 'lumen_loudness_normalization';
  static const _kAutoPlayRadio = 'lumen_auto_play_radio';
  static const _kContentRegion = 'lumen_content_region';
  static const _kContentLanguage = 'lumen_content_language';
  static const _kVisitorData = 'lumen_visitor_data';

  static const List<({String code, String label})> supportedRegions = [
    (code: 'AUTO', label: 'Device Region (Auto)'),
    (code: 'US', label: 'United States'),
    (code: 'MY', label: 'Malaysia'),
    (code: 'SG', label: 'Singapore'),
    (code: 'GB', label: 'United Kingdom'),
    (code: 'JP', label: 'Japan'),
    (code: 'KR', label: 'South Korea'),
    (code: 'ID', label: 'Indonesia'),
    (code: 'AU', label: 'Australia'),
    (code: 'CA', label: 'Canada'),
  ];

  static const List<({String code, String label})> supportedLanguages = [
    (code: 'en', label: 'English'),
    (code: 'ms', label: 'Bahasa Melayu'),
    (code: 'id', label: 'Bahasa Indonesia'),
    (code: 'ja', label: 'Japanese'),
    (code: 'ko', label: 'Korean'),
    (code: 'zh-CN', label: 'Chinese (Simplified)'),
  ];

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

  Future<void> setStreamQuality(StreamQuality quality) async {
    state = state.copyWith(streamQuality: quality);
    await _prefs.setString(_kStreamQuality, quality.name);
  }

  Future<void> setSkipSilenceEnabled(bool enabled) async {
    state = state.copyWith(skipSilenceEnabled: enabled);
    await _prefs.setBool(_kSkipSilence, enabled);
  }

  Future<void> setLoudnessNormalization(bool enabled) async {
    state = state.copyWith(loudnessNormalization: enabled);
    await _prefs.setBool(_kNormalize, enabled);
  }

  Future<void> setAutoPlayRadio(bool enabled) async {
    state = state.copyWith(autoPlayRadio: enabled);
    await _prefs.setBool(_kAutoPlayRadio, enabled);
  }

  Future<void> setContentRegion(String region) async {
    final normalized = region.trim().toUpperCase();
    if (normalized.isEmpty) return;
    state = state.copyWith(contentRegion: normalized);
    await _prefs.setString(_kContentRegion, normalized);
  }

  Future<void> setContentLanguage(String languageCode) async {
    final trimmed = languageCode.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(contentLanguage: trimmed);
    await _prefs.setString(_kContentLanguage, trimmed);
  }

  Future<void> setVisitorData(String visitorData) async {
    final trimmed = visitorData.trim();
    if (trimmed.isEmpty || trimmed == state.visitorData) return;
    state = state.copyWith(visitorData: trimmed);
    await _prefs.setString(_kVisitorData, trimmed);
  }
}

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('SharedPreferences must be overridden at startup');
});

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AudioSettingsState>((ref) {
  return SettingsNotifier(ref.watch(sharedPreferencesProvider));
});
