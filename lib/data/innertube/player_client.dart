/// HTTP identity and chunk-size policy for YouTube InnerTube `/player` clients
/// and their resulting `googlevideo.com` media streams, modeled on BitChord.
class PlayerClient {
  const PlayerClient({
    required this.profileId,
    required this.clientName,
    required this.clientVersion,
    required this.clientId,
    required this.userAgent,
    this.origin,
    this.platform,
    this.osName,
    this.osVersion,
    this.deviceMake,
    this.deviceModel,
    this.androidSdkVersion,
    this.playerUrl =
        'https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false',
    this.acceptsCookies = false,
    this.needsWatchConfig = false,
    this.requiresPoToken = false,
  });

  final String profileId;
  final String clientName;
  final String clientVersion;
  final String clientId;
  final String userAgent;

  /// Origin for browser-shaped clients only (`WEB_REMIX`, `WEB`, `TVHTML5`).
  /// Must remain `null` for native mobile clients (`IOS`, `ANDROID*`) so
  /// googlevideo never rejects/throttles a mismatched Origin header.
  final String? origin;
  final String? platform;
  final String? osName;
  final String? osVersion;
  final String? deviceMake;
  final String? deviceModel;
  final int? androidSdkVersion;
  final String playerUrl;
  final bool acceptsCookies;
  final bool needsWatchConfig;
  final bool requiresPoToken;

  String? get referer => origin != null ? '$origin/' : null;

  static const String _musicOrigin = 'https://music.youtube.com';
  static const String _youtubeOrigin = 'https://www.youtube.com';

  static const String webUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36';

  static const int defaultRangeBytes = 1024 * 1024; // 1 MiB
  static const int narrowRangeBytes = 512 * 1024; // 512 KiB

  static const PlayerClient webRemix = PlayerClient(
    profileId: 'WEB_REMIX',
    clientName: 'WEB_REMIX',
    clientVersion: '1.20260707.12.00',
    clientId: '67',
    userAgent: webUserAgent,
    origin: _musicOrigin,
    platform: 'DESKTOP',
    playerUrl:
        'https://music.youtube.com/youtubei/v1/player?prettyPrint=false',
    acceptsCookies: true,
    needsWatchConfig: true,
    requiresPoToken: true,
  );

  static const PlayerClient androidVr = PlayerClient(
    profileId: 'ANDROID_VR',
    clientName: 'ANDROID_VR',
    clientVersion: '1.65.10',
    clientId: '28',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.65.10 '
        '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    osName: 'Android',
    osVersion: '12L',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: 32,
  );

  static const PlayerClient androidVrLegacy = PlayerClient(
    profileId: 'ANDROID_VR_LEGACY',
    clientName: 'ANDROID_VR',
    clientVersion: '1.43.32',
    clientId: '28',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.43.32 '
        '(Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1; Cronet/107.0.5284.2)',
    osName: 'Android',
    osVersion: '12',
    deviceMake: 'Oculus',
    deviceModel: 'Quest 3',
    androidSdkVersion: 32,
  );

  static const PlayerClient ios = PlayerClient(
    profileId: 'IOS',
    clientName: 'IOS',
    clientVersion: '21.26.4',
    clientId: '5',
    userAgent:
        'com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
    osName: 'iPhone',
    osVersion: '18.3.2.22D82',
    deviceMake: 'Apple',
    deviceModel: 'iPhone16,2',
  );

  static const PlayerClient iosRecent = PlayerClient(
    profileId: 'IOS_RECENT',
    clientName: 'IOS',
    clientVersion: '21.29.1',
    clientId: '5',
    userAgent:
        'com.google.ios.youtube/21.29.1 (iPhone16,2; U; CPU iOS 18_5 like Mac OS X;)',
    osName: 'iPhone',
    osVersion: '18.5.22F76',
    deviceMake: 'Apple',
    deviceModel: 'iPhone16,2',
  );

  static const PlayerClient tvhtml5 = PlayerClient(
    profileId: 'TVHTML5',
    clientName: 'TVHTML5',
    clientVersion: '7.20260707.07.00',
    clientId: '7',
    userAgent:
        'Mozilla/5.0(SMART-TV; Linux; Tizen 4.0.0.2) AppleWebkit/605.1.15 '
        '(KHTML, like Gecko) SamsungBrowser/9.2 TV Safari/605.1.15',
    origin: _youtubeOrigin,
    platform: 'TV',
    playerUrl:
        'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
    acceptsCookies: true,
    needsWatchConfig: true,
  );

  static const PlayerClient androidMusic = PlayerClient(
    profileId: 'ANDROID_MUSIC',
    clientName: 'ANDROID_MUSIC',
    clientVersion: '8.39.42',
    clientId: '21',
    userAgent:
        'com.google.android.apps.youtube.music/8.39.42 '
        '(Linux; U; Android 15; en_US; Pixel 9 Pro; Build/AP4A.250205.002) gzip',
    osName: 'Android',
    osVersion: '15',
    deviceMake: 'Google',
    deviceModel: 'Pixel 9 Pro',
    androidSdkVersion: 35,
  );

  static const PlayerClient android = PlayerClient(
    profileId: 'ANDROID',
    clientName: 'ANDROID',
    clientVersion: '21.26.364',
    clientId: '3',
    userAgent:
        'com.google.android.youtube/21.26.364 '
        '(Linux; U; Android 15; en_US; Pixel 9 Pro; Build/AP4A.250205.002; Cronet/132.0.6834.79) gzip',
    osName: 'Android',
    osVersion: '15',
    deviceMake: 'Google',
    deviceModel: 'Pixel 9 Pro',
    androidSdkVersion: 35,
  );

  static const PlayerClient web = PlayerClient(
    profileId: 'WEB',
    clientName: 'WEB',
    clientVersion: '2.20260708.00.00',
    clientId: '1',
    userAgent: webUserAgent,
    origin: _youtubeOrigin,
    platform: 'DESKTOP',
    playerUrl:
        'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
    acceptsCookies: true,
    needsWatchConfig: true,
  );

  /// Fallback clients ordered for resilience when `WEB_REMIX` is unavailable or refused.
  static const List<PlayerClient> fallbackCatalog = [
    androidVr,
    ios,
    iosRecent,
    tvhtml5,
    android,
  ];

  /// Headers a media GET request to `googlevideo.com` must carry for a URL minted by this client.
  Map<String, String> mediaHeaders({String? userAgentOverride}) {
    final headers = <String, String>{
      'User-Agent': userAgentOverride ?? userAgent,
    };
    if (origin != null) {
      headers['Origin'] = origin!;
      headers['Referer'] = referer!;
    }
    return headers;
  }

  /// Headers for POSTing `/youtubei/v1/player` with this client identity.
  Map<String, String> apiHeaders({String? userAgentOverride}) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': userAgentOverride ?? userAgent,
      'X-YouTube-Client-Name': clientId,
      'X-YouTube-Client-Version': clientVersion,
    };
    if (origin != null) {
      headers['Origin'] = origin!;
      headers['Referer'] = referer!;
    }
    return headers;
  }

  /// InnerTube `context.client` payload matching this client identity.
  Map<String, dynamic> innerTubeContext({String? visitorData}) {
    return {
      'client': {
        'clientName': clientName,
        'clientVersion': clientVersion,
        if (visitorData != null && visitorData.isNotEmpty)
          'visitorData': visitorData,
        'hl': 'en',
        'gl': 'US',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
        if (platform != null) 'platform': platform,
        if (osName != null) 'osName': osName,
        if (osVersion != null) 'osVersion': osVersion,
        if (deviceMake != null) 'deviceMake': deviceMake,
        if (deviceModel != null) 'deviceModel': deviceModel,
        if (androidSdkVersion != null) 'androidSdkVersion': androidSdkVersion,
      },
    };
  }

  /// Resolves the client identity stamped inside a `googlevideo.com` URL's `c` / `cver` query params.
  static PlayerClient forStreamUrl(Uri url) {
    final name = (url.queryParameters['c'] ?? '').toUpperCase();
    final version = url.queryParameters['cver'];
    if (name.startsWith('IOS')) {
      return version == iosRecent.clientVersion ? iosRecent : ios;
    }
    if (name == 'ANDROID_VR') {
      return version == androidVrLegacy.clientVersion
          ? androidVrLegacy
          : androidVr;
    }
    if (name == 'ANDROID_MUSIC') return androidMusic;
    if (name.startsWith('ANDROID')) return android;
    if (name.startsWith('TVHTML5')) return tvhtml5;
    if (name == 'WEB_REMIX') return webRemix;
    if (name.startsWith('WEB') || name == 'MWEB') return web;
    return ios;
  }

  /// Largest single HTTP range `googlevideo.com` reliably serves without throttling or 403s.
  static int? rangeBytesFor(Uri url) {
    if (!url.host.toLowerCase().endsWith('googlevideo.com')) {
      return null;
    }
    final name = (url.queryParameters['c'] ?? '').toUpperCase();
    if (name == 'ANDROID_VR' || name.startsWith('TVHTML5_SIMPLY')) {
      return narrowRangeBytes;
    }
    return defaultRangeBytes;
  }
}
