import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local/settings_service.dart';

class YtmAuthState {
  const YtmAuthState({
    this.cookie = '',
    this.sapisid = '',
    this.accountName = '',
    this.isSyncing = false,
  });

  final String cookie;
  final String sapisid;
  final String accountName;
  final bool isSyncing;

  bool get isSignedIn => cookie.isNotEmpty && sapisid.isNotEmpty;

  YtmAuthState copyWith({
    String? cookie,
    String? sapisid,
    String? accountName,
    bool? isSyncing,
  }) {
    return YtmAuthState(
      cookie: cookie ?? this.cookie,
      sapisid: sapisid ?? this.sapisid,
      accountName: accountName ?? this.accountName,
      isSyncing: isSyncing ?? this.isSyncing,
    );
  }
}

/// Manages YouTube Music cookie & SAPISIDHASH authentication.
class YtmAuthNotifier extends StateNotifier<YtmAuthState> {
  YtmAuthNotifier(this._prefs)
      : super(
          YtmAuthState(
            cookie: _prefs.getString(_kCookie) ?? '',
            sapisid: _prefs.getString(_kSapisid) ?? '',
            accountName: _prefs.getString(_kAccountName) ?? '',
          ),
        );

  final SharedPreferences _prefs;

  static const _kCookie = 'lumen_ytm_cookie';
  static const _kSapisid = 'lumen_ytm_sapisid';
  static const _kAccountName = 'lumen_ytm_account_name';
  static const String origin = 'https://music.youtube.com';

  static String extractSapisid(String rawCookie) {
    for (final part in rawCookie.split(';')) {
      final trimmed = part.trim();
      final eqIdx = trimmed.indexOf('=');
      if (eqIdx <= 0) continue;
      final key = trimmed.substring(0, eqIdx).trim();
      final val = trimmed.substring(eqIdx + 1).trim();
      if (key == 'SAPISID' || key == '__Secure-3PAPISID') {
        return val;
      }
    }
    return '';
  }

  /// Generates `SAPISIDHASH <timestamp>_<sha1>` authorization header.
  static String buildSapisidHash(String sapisid, {int? timestampSeconds}) {
    final ts = timestampSeconds ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
    final payload = '$ts $sapisid $origin';
    final digest = sha1.convert(utf8.encode(payload)).toString();
    return 'SAPISIDHASH ${ts}_$digest';
  }

  Map<String, String> buildAuthHeaders() {
    if (!state.isSignedIn) return const {};
    return {
      'Cookie': state.cookie,
      'Authorization': buildSapisidHash(state.sapisid),
      'X-Origin': origin,
      'X-Goog-AuthUser': '0',
    };
  }

  Future<bool> saveCookie(String rawCookie, {String? accountName}) async {
    final cleaned = rawCookie.trim();
    final sapisid = extractSapisid(cleaned);
    if (cleaned.isEmpty || sapisid.isEmpty) return false;

    final name = (accountName ?? '').trim().isNotEmpty
        ? accountName!.trim()
        : (state.accountName.isNotEmpty ? state.accountName : 'YouTube Music');

    state = state.copyWith(
      cookie: cleaned,
      sapisid: sapisid,
      accountName: name,
    );

    await _prefs.setString(_kCookie, cleaned);
    await _prefs.setString(_kSapisid, sapisid);
    await _prefs.setString(_kAccountName, name);
    return true;
  }

  Future<void> setAccountName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(accountName: trimmed);
    await _prefs.setString(_kAccountName, trimmed);
  }

  void setSyncing(bool syncing) {
    state = state.copyWith(isSyncing: syncing);
  }

  Future<void> signOut() async {
    state = const YtmAuthState();
    await _prefs.remove(_kCookie);
    await _prefs.remove(_kSapisid);
    await _prefs.remove(_kAccountName);
  }
}

final ytmAuthProvider =
    StateNotifierProvider<YtmAuthNotifier, YtmAuthState>((ref) {
  return YtmAuthNotifier(ref.watch(sharedPreferencesProvider));
});
