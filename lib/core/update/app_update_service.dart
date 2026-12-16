import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersionLabel,
    required this.latestTag,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.releasePageUrl,
    required this.isPrerelease,
  });

  final String currentVersionLabel;
  final String latestTag;
  final String releaseTitle;
  final String releaseNotes;
  final String downloadUrl;
  final String releasePageUrl;
  final bool isPrerelease;
}

class ParsedAppVersion {
  const ParsedAppVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.build = 0,
  });

  final int major;
  final int minor;
  final int patch;
  final int build;

  static ParsedAppVersion? tryParse(String raw, {int fallbackBuild = 0}) {
    final cleaned = raw.trim();
    final semverMatch = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(cleaned);
    if (semverMatch == null) return null;

    final major = int.parse(semverMatch.group(1)!);
    final minor = int.parse(semverMatch.group(2)!);
    final patch = int.parse(semverMatch.group(3)!);

    final buildMatch =
        RegExp(r'(?:-b|\+|-uat\.|-rc\.|-beta\.)(\d+)', caseSensitive: false)
            .firstMatch(cleaned);
    final build =
        buildMatch != null ? int.parse(buildMatch.group(1)!) : fallbackBuild;

    return ParsedAppVersion(
      major: major,
      minor: minor,
      patch: patch,
      build: build,
    );
  }

  /// Returns `true` when [latest] is strictly newer than [current].
  static bool isNewer({
    required String currentVersionName,
    required int currentVersionCode,
    required String latestTag,
  }) {
    final current = tryParse(
      currentVersionName,
      fallbackBuild: currentVersionCode,
    );
    final latest = tryParse(latestTag);
    if (current == null || latest == null) return false;

    if (latest.major != current.major) return latest.major > current.major;
    if (latest.minor != current.minor) return latest.minor > current.minor;
    if (latest.patch != current.patch) return latest.patch > current.patch;

    // Only treat same-semver tags as newer when the tag carries an explicit
    // higher build suffix (e.g. v1.0.0-b5 or v1.0.0-uat.5 > versionCode 3).
    return latest.build > 0 && latest.build > current.build;
  }
}

/// Checks GitHub Releases (`ZackBoyya/Lumen`) for newer Prod or UAT builds.
class AppUpdateService {
  AppUpdateService({
    http.Client? client,
    Future<({String versionName, int versionCode})> Function()? versionReader,
    Future<bool> Function(String url)? urlOpener,
    bool? isUatOverride,
  })  : _client = client ?? http.Client(),
        _versionReader = versionReader ?? readInstalledVersion,
        _urlOpener = urlOpener ?? openExternalUrl,
        _isUat = isUatOverride ?? AppConfig.isUat;

  static const String repoOwner = 'ZackBoyya';
  static const String repoName = 'Lumen';
  static const MethodChannel _appInfoChannel =
      MethodChannel('com.lumen.lumen/app_info');

  static const Set<String> _trustedDownloadHosts = {
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };

  final http.Client _client;
  final Future<({String versionName, int versionCode})> Function()
      _versionReader;
  final Future<bool> Function(String url) _urlOpener;
  final bool _isUat;

  static Future<({String versionName, int versionCode})>
      readInstalledVersion() async {
    try {
      final result = await _appInfoChannel
          .invokeMapMethod<String, dynamic>('getAppVersion');
      if (result != null) {
        final name = (result['versionName']?.toString() ?? '').trim();
        final code = (result['versionCode'] as num?)?.toInt() ?? 1;
        if (name.isNotEmpty) {
          return (versionName: name, versionCode: code);
        }
      }
    } on MissingPluginException {
      // Fallback for unit tests and non-Android targets.
    } on PlatformException {
      // Fallback to compile-time config below.
    }
    return (versionName: AppConfig.versionTag, versionCode: 1);
  }

  static bool isTrustedReleaseUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    if (!_trustedDownloadHosts.contains(host)) return false;
    if (host == 'github.com' &&
        !uri.path.toLowerCase().startsWith('/zackboyya/lumen/')) {
      return false;
    }
    return true;
  }

  static Future<bool> openExternalUrl(String url) async {
    if (!isTrustedReleaseUrl(url)) return false;
    try {
      final opened = await _appInfoChannel.invokeMethod<bool>(
        'openExternalUrl',
        {'url': url},
      );
      return opened == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openDownloadUrl(String url) => _urlOpener(url);

  Future<({String versionName, int versionCode})> getInstalledVersion() =>
      _versionReader();

  static String formatInstalledVersion(String versionName, int versionCode) {
    final normalized =
        versionName.startsWith('v') ? versionName : 'v$versionName';
    if (versionCode > 1) {
      return '$normalized (Build $versionCode)';
    }
    return normalized;
  }

  /// Returns [AppUpdateInfo] when a newer GitHub Release exists, else `null`.
  Future<AppUpdateInfo?> checkForUpdate() async {
    try {
      final installed = await _versionReader();
      final release = await _fetchTargetRelease();
      if (release == null) return null;

      final latestTag = (release['tag_name']?.toString() ?? '').trim();
      if (latestTag.isEmpty) return null;

      final hasUpdate = ParsedAppVersion.isNewer(
        currentVersionName: installed.versionName,
        currentVersionCode: installed.versionCode,
        latestTag: latestTag,
      );
      if (!hasUpdate) return null;

      final releasePageUrl = (release['html_url']?.toString() ?? '').trim();
      if (!isTrustedReleaseUrl(releasePageUrl)) return null;

      final apkUrl = _pickBestApkUrl(release['assets']);
      final downloadUrl =
          (apkUrl != null && isTrustedReleaseUrl(apkUrl)) ? apkUrl : releasePageUrl;

      final rawTitle = (release['name']?.toString() ?? '').trim();
      final rawNotes = (release['body']?.toString() ?? '').trim();

      return AppUpdateInfo(
        currentVersionLabel: formatInstalledVersion(
          installed.versionName,
          installed.versionCode,
        ),
        latestTag: latestTag,
        releaseTitle: rawTitle.isNotEmpty ? rawTitle : 'Lumen $latestTag',
        releaseNotes: rawNotes,
        downloadUrl: downloadUrl,
        releasePageUrl: releasePageUrl,
        isPrerelease: release['prerelease'] == true,
      );
    } catch (e) {
      debugPrint('AppUpdateService check skipped: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> _fetchTargetRelease() async {
    const headers = {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'Lumen-App-Updater',
    };

    if (!_isUat) {
      final uri = Uri.parse(
        'https://api.github.com/repos/$repoOwner/$repoName/releases/latest',
      );
      final resp =
          await _client.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic> && decoded['draft'] != true) {
        return decoded;
      }
      return null;
    }

    final uri = Uri.parse(
      'https://api.github.com/repos/$repoOwner/$repoName/releases?per_page=10',
    );
    final resp =
        await _client.get(uri, headers: headers).timeout(const Duration(seconds: 8));
    if (resp.statusCode != 200) return null;
    final decoded = jsonDecode(resp.body);
    if (decoded is! List) return null;

    for (final item in decoded.whereType<Map<String, dynamic>>()) {
      if (item['draft'] == true) continue;
      final tag = (item['tag_name']?.toString() ?? '').toLowerCase();
      if (item['prerelease'] == true || tag.contains('-uat')) {
        return item;
      }
    }
    return null;
  }

  String? _pickBestApkUrl(dynamic rawAssets) {
    if (rawAssets is! List) return null;
    String? universalApk;
    for (final asset in rawAssets.whereType<Map<String, dynamic>>()) {
      final name = (asset['name']?.toString() ?? '').toLowerCase();
      final url = (asset['browser_download_url']?.toString() ?? '').trim();
      if (!name.endsWith('.apk') || url.isEmpty) continue;
      if (name.contains('arm64')) {
        return url;
      }
      universalApk ??= url;
    }
    return universalApk;
  }
}

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  return AppUpdateService();
});

final installedAppVersionProvider =
    FutureProvider<({String versionName, int versionCode})>((ref) {
  return ref.watch(appUpdateServiceProvider).getInstalledVersion();
});
