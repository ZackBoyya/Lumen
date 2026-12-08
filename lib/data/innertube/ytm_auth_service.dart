import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../local/settings_service.dart';

/// Encrypted key-value store backed by Android Keystore (`AES/GCM/NoPadding`).
abstract interface class SecureSessionVault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class AndroidKeystoreVault implements SecureSessionVault {
  const AndroidKeystoreVault();

  static const MethodChannel _channel =
      MethodChannel('com.lumen.lumen/secure_vault');

  @override
  Future<String?> read(String key) async {
    try {
      return await _channel.invokeMethod<String>('read', {'key': key});
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _channel.invokeMethod<bool>('write', {'key': key, 'value': value});
    } on MissingPluginException {
      // Ignored in environments without native Android channel.
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _channel.invokeMethod<bool>('delete', {'key': key});
    } on MissingPluginException {
      // Ignored in environments without native Android channel.
    }
  }
}

class PreloadedYtmSecrets {
  const PreloadedYtmSecrets({
    required this.cookie,
    required this.sapisid,
    required this.vault,
  });

  final String cookie;
  final String sapisid;
  final SecureSessionVault vault;

  /// Loads encrypted credentials from Android Keystore and migrates any legacy
  /// plaintext SharedPreferences cookies out of unencrypted XML.
  static Future<PreloadedYtmSecrets> load(
    SharedPreferences prefs, {
    SecureSessionVault vault = const AndroidKeystoreVault(),
  }) async {
    var cookie = await vault.read(YtmAuthNotifier._kCookie) ?? '';
    var sapisid = await vault.read(YtmAuthNotifier._kSapisid) ?? '';

    final legacyCookie = prefs.getString(YtmAuthNotifier._kCookie) ?? '';
    final legacySapisid = prefs.getString(YtmAuthNotifier._kSapisid) ?? '';

    if (cookie.isEmpty && legacyCookie.isNotEmpty) {
      cookie = legacyCookie;
      await vault.write(YtmAuthNotifier._kCookie, cookie);
    }
    if (sapisid.isEmpty && legacySapisid.isNotEmpty) {
      sapisid = legacySapisid;
      await vault.write(YtmAuthNotifier._kSapisid, sapisid);
    }
    if (legacyCookie.isNotEmpty) {
      await prefs.remove(YtmAuthNotifier._kCookie);
    }
    if (legacySapisid.isNotEmpty) {
      await prefs.remove(YtmAuthNotifier._kSapisid);
    }

    return PreloadedYtmSecrets(cookie: cookie, sapisid: sapisid, vault: vault);
  }
}

final preloadedYtmSecretsProvider =
    Provider<PreloadedYtmSecrets?>((ref) => null);

class YtmAuthState {
  const YtmAuthState({
    this.cookie = '',
    this.sapisid = '',
    this.accountName = '',
    this.accountHandle = '',
    this.avatarUrl = '',
    this.isSyncing = false,
  });

  final String cookie;
  final String sapisid;
  final String accountName;
  final String accountHandle;
  final String avatarUrl;
  final bool isSyncing;

  bool get isSignedIn => cookie.isNotEmpty && sapisid.isNotEmpty;

  YtmAuthState copyWith({
    String? cookie,
    String? sapisid,
    String? accountName,
    String? accountHandle,
    String? avatarUrl,
    bool? isSyncing,
  }) {
    return YtmAuthState(
      cookie: cookie ?? this.cookie,
      sapisid: sapisid ?? this.sapisid,
      accountName: accountName ?? this.accountName,
      accountHandle: accountHandle ?? this.accountHandle,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      isSyncing: isSyncing ?? this.isSyncing,
    );
  }
}

/// Manages YouTube Music cookie & SAPISIDHASH authentication.
class YtmAuthNotifier extends StateNotifier<YtmAuthState> {
  YtmAuthNotifier(
    this._prefs, {
    PreloadedYtmSecrets? preloadedSecrets,
  })  : _vault = preloadedSecrets?.vault,
        super(
          YtmAuthState(
            cookie: (preloadedSecrets?.cookie ?? '').isNotEmpty
                ? preloadedSecrets!.cookie
                : (_prefs.getString(_kCookie) ?? ''),
            sapisid: (preloadedSecrets?.sapisid ?? '').isNotEmpty
                ? preloadedSecrets!.sapisid
                : (_prefs.getString(_kSapisid) ?? ''),
            accountName: _prefs.getString(_kAccountName) ?? '',
            accountHandle: _prefs.getString(_kAccountHandle) ?? '',
            avatarUrl: _prefs.getString(_kAvatarUrl) ?? '',
          ),
        );

  final SharedPreferences _prefs;
  final SecureSessionVault? _vault;

  static const _kCookie = 'lumen_ytm_cookie';
  static const _kSapisid = 'lumen_ytm_sapisid';
  static const _kAccountName = 'lumen_ytm_account_name';
  static const _kAccountHandle = 'lumen_ytm_account_handle';
  static const _kAvatarUrl = 'lumen_ytm_avatar_url';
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

  Future<bool> saveCookie(
    String rawCookie, {
    String? accountName,
    String? accountHandle,
    String? avatarUrl,
  }) async {
    final cleaned = rawCookie.trim();
    final sapisid = extractSapisid(cleaned);
    if (cleaned.isEmpty || sapisid.isEmpty) return false;

    final name = (accountName ?? '').trim().isNotEmpty
        ? accountName!.trim()
        : (state.accountName.isNotEmpty ? state.accountName : 'YouTube Music');
    final handle = (accountHandle ?? '').trim().isNotEmpty
        ? accountHandle!.trim()
        : state.accountHandle;
    final avatar = (avatarUrl ?? '').trim().isNotEmpty
        ? avatarUrl!.trim()
        : state.avatarUrl;

    state = state.copyWith(
      cookie: cleaned,
      sapisid: sapisid,
      accountName: name,
      accountHandle: handle,
      avatarUrl: avatar,
    );

    final vault = _vault;
    if (vault != null) {
      await vault.write(_kCookie, cleaned);
      await vault.write(_kSapisid, sapisid);
      await _prefs.remove(_kCookie);
      await _prefs.remove(_kSapisid);
    } else {
      await _prefs.setString(_kCookie, cleaned);
      await _prefs.setString(_kSapisid, sapisid);
    }
    await _prefs.setString(_kAccountName, name);
    if (handle.isNotEmpty) {
      await _prefs.setString(_kAccountHandle, handle);
    }
    if (avatar.isNotEmpty) {
      await _prefs.setString(_kAvatarUrl, avatar);
    }
    return true;
  }

  Future<void> setAccountProfile({
    required String name,
    String handle = '',
    String avatarUrl = '',
  }) async {
    final nextName = name.trim().isNotEmpty ? name.trim() : state.accountName;
    final nextHandle =
        handle.trim().isNotEmpty ? handle.trim() : state.accountHandle;
    final nextAvatar =
        avatarUrl.trim().isNotEmpty ? avatarUrl.trim() : state.avatarUrl;

    state = state.copyWith(
      accountName: nextName,
      accountHandle: nextHandle,
      avatarUrl: nextAvatar,
    );

    if (nextName.isNotEmpty) {
      await _prefs.setString(_kAccountName, nextName);
    }
    if (nextHandle.isNotEmpty) {
      await _prefs.setString(_kAccountHandle, nextHandle);
    }
    if (nextAvatar.isNotEmpty) {
      await _prefs.setString(_kAvatarUrl, nextAvatar);
    }
  }

  Future<void> setAccountName(String name) async {
    await setAccountProfile(name: name);
  }

  void setSyncing(bool syncing) {
    state = state.copyWith(isSyncing: syncing);
  }

  Future<void> signOut() async {
    state = const YtmAuthState();
    await _vault?.delete(_kCookie);
    await _vault?.delete(_kSapisid);
    await _prefs.remove(_kCookie);
    await _prefs.remove(_kSapisid);
    await _prefs.remove(_kAccountName);
    await _prefs.remove(_kAccountHandle);
    await _prefs.remove(_kAvatarUrl);
  }
}

final ytmAuthProvider =
    StateNotifierProvider<YtmAuthNotifier, YtmAuthState>((ref) {
  return YtmAuthNotifier(
    ref.watch(sharedPreferencesProvider),
    preloadedSecrets: ref.watch(preloadedYtmSecretsProvider),
  );
});
