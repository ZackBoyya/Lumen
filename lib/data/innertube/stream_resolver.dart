import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../core/models/track.dart';
import '../../core/network/dio_client.dart';
import 'local_stream_proxy.dart';
import 'player_client.dart';
import 'webview_js_bridge.dart';
import 'ytm_auth_service.dart';

/// Raised/tracked when a track cannot be played for a content verdict
/// (age gate, geo-restriction, private/paid) that retries will not clear.
class PermanentlyUnplayableException implements Exception {
  const PermanentlyUnplayableException(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

class _CachedStream {
  const _CachedStream({required this.track, required this.expiresAt});

  final Track track;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class _WatchSessionConfig {
  const _WatchSessionConfig({
    required this.sts,
    required this.visitorData,
    required this.playerUrl,
    required this.userAgent,
    required this.fetchedAt,
  });

  final int sts;
  final String visitorData;
  final String playerUrl;
  final String userAgent;
  final DateTime fetchedAt;

  bool get isExpired =>
      DateTime.now().difference(fetchedAt) > const Duration(minutes: 30);
}

class _CookieHttpClient extends http.BaseClient {
  _CookieHttpClient(this._cookieBuilder);

  final String Function()? _cookieBuilder;
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final cookie = _cookieBuilder?.call() ?? '';
    if (cookie.isNotEmpty) {
      request.headers['Cookie'] = cookie;
    }
    return _inner.send(request);
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}

enum _ProbeVerdict { ok, refused, unreachable }

typedef _ResolvedCandidate = ({
  AudioOnlyStreamInfo info,
  Map<String, String> headers,
  String profileId,
  bool hasPoToken,
});

/// BitChord-modeled stream resolver combining:
/// 1. Multi-client InnerTube `/player` catalog (`WEB_REMIX` with dual BotGuard
///    PO Tokens + EJS Worker deciphering, plus `ANDROID_VR`, `IOS`, `TVHTML5`, `ANDROID`),
/// 2. `YoutubeExplode` watch-page failsafe,
/// 3. Pre-playback `1 MiB` auth-boundary HTTP probe reading `16 KiB` of audio bytes,
/// 4. Per-`(videoId, profileId)` 10-minute refusal exclusions, single-flight
///    coalescing, 10-minute unplayable verdicts, and 20-minute URL TTL.
class StreamResolver {
  StreamResolver({
    YoutubeExplode? yt,
    this._cookieBuilder,
    this._bridge,
    Dio? dio,
    this._httpClientFactory,
  })  : _ytOverride = yt,
        _dio = dio ?? DioClient.createGeneralDio();

  static const Duration _urlTtl = Duration(minutes: 20);
  static const Duration _excludeTtl = Duration(minutes: 10);
  static const Duration _unplayableTtl = Duration(minutes: 10);
  static const Duration _probeTimeout = Duration(seconds: 3);
  static const Duration _webRemixWarmBudget = Duration(milliseconds: 4500);
  static const Duration _webRemixColdCipherBudget = Duration(seconds: 12);
  static const int _authBoundaryBytes = 1024 * 1024; // 1 MiB
  static const int _probeReadBytes = 16 * 1024; // 16 KiB
  static const int _maxRemembered = 32;
  static const Set<int> _refusalCodes = {403, 404, 410};

  final String Function()? _cookieBuilder;
  final YoutubeExplode? _ytOverride;
  final BotGuardBridge? _bridge;
  final Dio _dio;
  final http.Client Function()? _httpClientFactory;
  http.Client? _ownedHttpClient;

  http.Client get _sharedHttpClient => _ownedHttpClient ??= IOClient(
        HttpClient()
          ..maxConnectionsPerHost = 6
          ..idleTimeout = const Duration(seconds: 30)
          ..connectionTimeout = const Duration(seconds: 6),
      );

  YoutubeHttpClient? _httpClient;
  YoutubeExplode? _ytInstance;
  LocalStreamProxy? _proxyInstance;
  _WatchSessionConfig? _watchConfig;

  final Map<String, _CachedStream> _cache = {};
  final Map<String, Future<Track?>> _inFlight = {};
  final Map<String, Map<String, DateTime>> _excludedProfiles = {};
  final Map<String, ({String reason, DateTime until})> _unplayable = {};

  String? lastError;
  bool lastWasRateLimited = false;
  bool lastIsPermanentError = false;

  YoutubeHttpClient get httpClient =>
      _httpClient ??= YoutubeHttpClient(_CookieHttpClient(_cookieBuilder));

  YoutubeExplode get _yt =>
      _ytInstance ??= _ytOverride ?? YoutubeExplode(httpClient: httpClient);

  LocalStreamProxy get _proxy => _proxyInstance ??= LocalStreamProxy(
        yt: _yt,
        clientFactory: _httpClientFactory,
        sharedClient: _httpClientFactory == null ? _sharedHttpClient : null,
        refreshStreamWithHeaders: _refreshForProxy,
        onPlaybackRefused: _onPlaybackRefused,
      );

  /// Clears cached URLs, per-client exclusions, and unplayable verdicts when
  /// the listener signs in or out of YouTube Music.
  void onSessionChanged() {
    _cache.clear();
    _excludedProfiles.clear();
    _unplayable.clear();
    _watchConfig = null;
  }

  void _onPlaybackRefused(
    Uri upstreamUrl,
    int statusCode,
    String? profileId,
  ) {
    if (!_refusalCodes.contains(statusCode)) return;
    if (!upstreamUrl.host.toLowerCase().endsWith('googlevideo.com')) return;
    final resolvedProfile =
        profileId ?? PlayerClient.forStreamUrl(upstreamUrl).profileId;
    for (final entry in _cache.entries.toList()) {
      final videoId = entry.key;
      if (entry.value.track.audioUrl?.endsWith('/stream/$videoId') ?? false) {
        _excludeProfile(videoId, resolvedProfile);
        _cache.remove(videoId);
      }
    }
  }

  void _excludeProfile(String videoId, String profileId) {
    final map = _excludedProfiles.putIfAbsent(videoId, () => {});
    map[profileId] = DateTime.now().add(_excludeTtl);
    debugPrint(
      'StreamResolver: excluding $profileId for $videoId (10 min cooldown)',
    );
  }

  Set<String> _excludedFor(String videoId) {
    final map = _excludedProfiles[videoId];
    if (map == null || map.isEmpty) return const {};
    final now = DateTime.now();
    map.removeWhere((_, until) => !now.isBefore(until));
    return map.keys.toSet();
  }

  String? _unplayableReason(String videoId) {
    final entry = _unplayable[videoId];
    if (entry == null) return null;
    if (DateTime.now().isBefore(entry.until)) return entry.reason;
    _unplayable.remove(videoId);
    return null;
  }

  void _rememberUnplayable(String videoId, String reason) {
    if (_unplayable.length >= _maxRemembered) {
      _unplayable.clear();
    }
    _unplayable[videoId] = (
      reason: reason,
      until: DateTime.now().add(_unplayableTtl),
    );
  }

  Future<
      ({
        AudioOnlyStreamInfo info,
        Map<String, String> headers,
        String? profileId,
      })?> _refreshForProxy(
    String videoId,
    int preferredTag,
  ) async {
    _cache.remove(videoId);
    _watchConfig = null;
    final preferOpus =
        preferredTag == 251 || preferredTag == 250 || preferredTag == 249;
    final candidate = await _walkClients(
      videoId,
      preferOpus: preferOpus,
      onPermanentReason: null,
    );
    if (candidate == null) return null;
    return (
      info: candidate.info,
      headers: candidate.headers,
      profileId: candidate.profileId,
    );
  }

  Future<Track?> resolveTrackStream(
    Track track, {
    bool preferOpus = true,
    int? maxBitrateKbps,
    bool forceRefresh = false,
  }) async {
    lastError = null;
    lastWasRateLimited = false;
    lastIsPermanentError = false;

    if (track.localPath != null && File(track.localPath!).existsSync()) {
      return track;
    }

    final blockedReason = _unplayableReason(track.id);
    if (blockedReason != null) {
      lastIsPermanentError = true;
      lastError = blockedReason;
      return null;
    }

    if (!forceRefresh && maxBitrateKbps == null) {
      final cached = _cache[track.id];
      final cachedUrl = cached?.track.audioUrl ?? '';
      if (cached != null &&
          !cached.isExpired &&
          _proxyInstance != null &&
          cachedUrl.startsWith('http://127.0.0.1:')) {
        debugPrint('StreamResolver (cached): ${track.id} -> $cachedUrl');
        return cached.track;
      }
    } else if (forceRefresh) {
      _cache.remove(track.id);
    }

    final flightKey = '${track.id}:$preferOpus:${maxBitrateKbps ?? 'max'}';
    if (!forceRefresh && _inFlight.containsKey(flightKey)) {
      return _inFlight[flightKey]!;
    }

    final future = _resolveUncached(
      track,
      preferOpus: preferOpus,
      maxBitrateKbps: maxBitrateKbps,
    );
    _inFlight[flightKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[flightKey], future)) {
        _inFlight.remove(flightKey);
      }
    }
  }

  Future<Track?> _resolveUncached(
    Track track, {
    required bool preferOpus,
    int? maxBitrateKbps,
  }) async {
    String? permanentReason;
    try {
      final chosen = await _walkClients(
        track.id,
        preferOpus: preferOpus,
        maxBitrateKbps: maxBitrateKbps,
        onPermanentReason: (reason) => permanentReason ??= reason,
      );

      if (chosen == null) {
        if (permanentReason != null) {
          _rememberUnplayable(track.id, permanentReason!);
          lastIsPermanentError = true;
          lastError = permanentReason;
        } else if (lastWasRateLimited) {
          lastError ??=
              'YouTube asked to verify this network. Sign in to YouTube Music (top-right profile) to play.';
        } else {
          lastError ??=
              'No playable audio streams available for "${track.title}".';
        }
        return null;
      }

      final best = chosen.info;
      final proxyUri = await _proxy.registerAndGetUri(
        best,
        headers: chosen.headers,
        profileId: chosen.profileId,
      );

      debugPrint(
        'StreamResolver: ${track.id} -> ${best.codec.mimeType} ${best.bitrate} '
        'profile=${chosen.profileId} client=${best.url.queryParameters['c']} '
        'size=${best.size.totalBytes} pot=${chosen.hasPoToken} proxy=$proxyUri',
      );

      final isOpus = best.codec.mimeType.contains('webm');
      final codecName = isOpus ? 'Opus' : 'AAC-LC';
      final sampleRate = isOpus ? 48000 : 44100;
      final kbps = (best.bitrate.bitsPerSecond / 1000).round();

      final resolved = track.copyWith(
        audioUrl: proxyUri.toString(),
        codec: codecName,
        bitrateKbps: kbps,
        sampleRateHz: sampleRate,
        bitDepth: 16,
        streamSource: chosen.hasPoToken
            ? 'YouTube Music • WebPO ${isOpus ? 'Opus' : 'AAC'}'
            : 'YT InnerTube (${chosen.profileId}) • ${isOpus ? 'Opus' : 'AAC'}',
        streamSizeBytes: best.size.totalBytes,
        streamMimeType: best.codec.mimeType,
      );

      _rememberResolved(track.id, resolved);
      return resolved;
    } on RequestLimitExceededException {
      lastWasRateLimited = true;
      lastError =
          'YouTube rate-limited this network. Sign in to YouTube Music (top-right icon) to play.';
      return null;
    } on PermanentlyUnplayableException catch (e) {
      _rememberUnplayable(track.id, e.reason);
      lastIsPermanentError = true;
      lastError = e.reason;
      return null;
    } catch (e) {
      debugPrint('StreamResolver error for ${track.id}: $e');
      lastError = 'Could not load audio stream for "${track.title}".';
      return null;
    }
  }

  void _rememberResolved(String videoId, Track resolved) {
    if (_cache.length >= _maxRemembered) {
      _cache.removeWhere((_, entry) => entry.isExpired);
      if (_cache.length >= _maxRemembered) {
        _cache.clear();
      }
    }
    _cache[videoId] = _CachedStream(
      track: resolved,
      expiresAt: DateTime.now().add(_urlTtl),
    );
  }

  Future<_ResolvedCandidate?> _walkClients(
    String videoId, {
    required bool preferOpus,
    int? maxBitrateKbps,
    required void Function(String reason)? onPermanentReason,
  }) async {
    final excluded = _excludedFor(videoId);
    final bridge = _bridge;
    final triedProfiles = <String>{};

    // Fast path for real WebViewJsBridge before ZemerCipher/BotGuard are both warm:
    // try ANDROID_VR first (~200ms, no watch HTML or JS solving) while warming in background.
    if (bridge is WebViewJsBridge &&
        (!bridge.isBotGuardReady || !bridge.isCipherReady) &&
        !excluded.contains(PlayerClient.androidVr.profileId)) {
      if (!bridge.isBotGuardReady) {
        unawaited(bridge.warmUp());
      }
      triedProfiles.add(PlayerClient.androidVr.profileId);
      final fastVr = await _resolveClientStream(
        videoId,
        client: PlayerClient.androidVr,
        preferOpus: preferOpus,
        maxBitrateKbps: maxBitrateKbps,
        onPermanentReason: onPermanentReason,
      );
      if (fastVr != null) return fastVr;
    }

    // 1. Primary authenticated/PoToken client when BotGuard WebView is ready.
    if (bridge != null && !excluded.contains(PlayerClient.webRemix.profileId)) {
      if (bridge is WebViewJsBridge && !bridge.isBotGuardReady) {
        unawaited(bridge.warmUp());
      } else {
        final resolveWebRemix = _resolveClientStream(
          videoId,
          client: PlayerClient.webRemix,
          preferOpus: preferOpus,
          maxBitrateKbps: maxBitrateKbps,
          onPermanentReason: onPermanentReason,
        );
        final candidate = bridge is WebViewJsBridge
            ? await resolveWebRemix.timeout(
                bridge.isCipherReady
                    ? _webRemixWarmBudget
                    : _webRemixColdCipherBudget,
                onTimeout: () {
                  debugPrint(
                    'StreamResolver WEB_REMIX timed out for $videoId (cipherReady=${bridge.isCipherReady})',
                  );
                  return null;
                },
              )
            : await resolveWebRemix;
        if (candidate != null) return candidate;
      }
    }

    // 2. BitChord modern InnerTube client catalog (`ANDROID_VR`, `IOS`, `TVHTML5`, `ANDROID`).
    for (final client in PlayerClient.fallbackCatalog) {
      if (excluded.contains(client.profileId) ||
          triedProfiles.contains(client.profileId)) {
        continue;
      }
      if (client.needsWatchConfig && bridge == null) continue;
      final candidate = await _resolveClientStream(
        videoId,
        client: client,
        preferOpus: preferOpus,
        maxBitrateKbps: maxBitrateKbps,
        onPermanentReason: onPermanentReason,
      );
      if (candidate != null) return candidate;
    }

    // 3. Watch-page extraction failsafe via YoutubeExplode.
    return _resolveYoutubeExplodeStream(
      videoId,
      preferOpus: preferOpus,
      maxBitrateKbps: maxBitrateKbps,
      excluded: excluded,
    );
  }

  Future<_WatchSessionConfig?> _ensureWatchConfig(
    String videoId,
    String userAgent, {
    bool forceRefresh = false,
  }) async {
    final existing = _watchConfig;
    if (!forceRefresh &&
        existing != null &&
        !existing.isExpired &&
        existing.userAgent == userAgent) {
      return existing;
    }

    final cookie = _cookieBuilder?.call().trim() ?? '';
    final effectiveCookie =
        cookie.isNotEmpty ? '$cookie; CONSENT=YES+cb' : 'CONSENT=YES+cb';
    final resp = await _dio.get<String>(
      'https://www.youtube.com/watch?v=$videoId',
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'User-Agent': userAgent,
          'Cookie': effectiveCookie,
        },
      ),
    );
    final html = resp.data ?? '';
    final stsMatch =
        RegExp(r'"STS":(\d+)', caseSensitive: false).firstMatch(html);
    final vdMatch = RegExp(r'"visitorData":"([^"]+)"').firstMatch(html);
    final jsMatch = RegExp(r'((?:\\/|/)s(?:\\/|/)player(?:\\/|/)[^"]+base\.js)')
        .firstMatch(html);

    final sts = int.tryParse(stsMatch?.group(1) ?? '') ?? 0;
    final visitorData = vdMatch?.group(1) ?? '';
    final jsPath = (jsMatch?.group(1) ?? '').replaceAll(r'\/', '/');
    if (sts <= 0 || jsPath.isEmpty) {
      return null;
    }

    final resolvedPlayerUrl = jsPath.startsWith('http')
        ? jsPath
        : 'https://www.youtube.com$jsPath';
    var effectiveSts = sts;
    final bridge = _bridge;
    if (bridge != null) {
      // Always resolve canonical player_ias STS (cached in memory after warmUp)
      // so InnerTube signs ciphers matching ZemerCipher's player_ias bundle.
      final bridgeSts = await bridge.resolvePlayerSts(resolvedPlayerUrl);
      if (bridgeSts != null && bridgeSts > 0) {
        effectiveSts = bridgeSts;
      }
      if (bridge is WebViewJsBridge) {
        unawaited(bridge.warmPlayerCipher(resolvedPlayerUrl));
      }
    }

    final config = _WatchSessionConfig(
      sts: effectiveSts,
      visitorData: visitorData,
      playerUrl: resolvedPlayerUrl,
      userAgent: userAgent,
      fetchedAt: DateTime.now(),
    );
    _watchConfig = config;
    return config;
  }

  Future<_ResolvedCandidate?> _resolveClientStream(
    String videoId, {
    required PlayerClient client,
    required bool preferOpus,
    int? maxBitrateKbps,
    required void Function(String reason)? onPermanentReason,
  }) async {
    try {
      final bridge = _bridge;
      String? effectiveUa;
      _WatchSessionConfig? config;
      String? streamingPoToken;
      String? playerPoToken;

      if (client.needsWatchConfig) {
        if (bridge != null) {
          effectiveUa = await bridge.getUserAgent();
        }
        config = await _ensureWatchConfig(
          videoId,
          effectiveUa ?? client.userAgent,
        );
        if (config == null) return null;

        if (client.requiresPoToken && bridge != null) {
          final poFuture = bridge.mintPoToken(videoId);
          final sessionFuture = config.visitorData.isNotEmpty
              ? bridge.mintSessionPoToken(config.visitorData)
              : Future<String?>.value(null);
          streamingPoToken = await poFuture;
          playerPoToken = await sessionFuture;
          if (streamingPoToken == null || streamingPoToken.isEmpty) {
            return null;
          }
        }
      }

      var playerData = await _fetchInnerTubePlayer(
        videoId: videoId,
        client: client,
        userAgentOverride: effectiveUa,
        config: config,
        playerPoToken: playerPoToken,
      );

      final playabilityReason = _extractPlayabilityReason(playerData);
      if (playabilityReason != null) {
        onPermanentReason?.call(playabilityReason);
      }

      var formats = _extractAudioFormats(playerData);
      if (formats.isEmpty && client.needsWatchConfig) {
        config = await _ensureWatchConfig(
          videoId,
          effectiveUa ?? client.userAgent,
          forceRefresh: true,
        );
        if (config == null) return null;
        if (client.requiresPoToken && bridge != null && config.visitorData.isNotEmpty) {
          playerPoToken = await bridge.mintSessionPoToken(config.visitorData);
        }
        playerData = await _fetchInnerTubePlayer(
          videoId: videoId,
          client: client,
          userAgentOverride: effectiveUa,
          config: config,
          playerPoToken: playerPoToken,
        );
        formats = _extractAudioFormats(playerData);
      }

      if (formats.isEmpty) {
        final ps = playerData['playabilityStatus'];
        final status = ps is Map ? (ps['status'] ?? 'UNKNOWN') : 'MISSING';
        final reason = ps is Map ? (ps['reason'] ?? '') : '';
        debugPrint(
          'StreamResolver ${client.profileId}: no audio formats for $videoId (status=$status${reason.toString().isNotEmpty ? ', reason=$reason' : ''})',
        );
        return null;
      }
      _sortFormats(
        formats,
        preferOpus: preferOpus,
        maxBitrateKbps: maxBitrateKbps,
      );

      // Try up to top 2 distinct formats (e.g. best Opus, then best AAC) in case
      // a codec tier is missing/refused on the edge node.
      for (final picked in formats.take(2)) {
        final built = await _buildAudioInfo(
          videoId: videoId,
          picked: picked,
          client: client,
          config: config,
          streamingPoToken: streamingPoToken,
          bridge: bridge,
        );
        if (built == null) continue;

        final mediaHeaders = client.mediaHeaders(userAgentOverride: effectiveUa);
        final verdict = await _probeStream(
          built.url,
          headers: mediaHeaders,
          totalBytes: built.size.totalBytes,
        );
        if (verdict == _ProbeVerdict.ok) {
          return (
            info: built,
            headers: mediaHeaders,
            profileId: client.profileId,
            hasPoToken: streamingPoToken != null && streamingPoToken.isNotEmpty,
          );
        }
        if (verdict == _ProbeVerdict.refused) {
          _excludeProfile(videoId, client.profileId);
          return null;
        }
      }
      return null;
    } catch (e) {
      debugPrint(
        'StreamResolver ${client.profileId} failed for $videoId: $e',
      );
      return null;
    }
  }

  Future<AudioOnlyStreamInfo?> _buildAudioInfo({
    required String videoId,
    required Map<String, dynamic> picked,
    required PlayerClient client,
    required _WatchSessionConfig? config,
    required String? streamingPoToken,
    required BotGuardBridge? bridge,
  }) async {
    final rawUrlStr = picked['url']?.toString();
    final sigCipher =
        picked['signatureCipher']?.toString() ?? picked['cipher']?.toString();

    Uri targetUri;
    String? sigParamName;
    String? encryptedSig;

    if (rawUrlStr != null && rawUrlStr.isNotEmpty) {
      targetUri = Uri.parse(rawUrlStr);
    } else if (sigCipher != null && sigCipher.isNotEmpty) {
      final parts = Uri.splitQueryString(sigCipher);
      final u = parts['url'];
      if (u == null || u.isEmpty) return null;
      targetUri = Uri.parse(u);
      sigParamName = parts['sp'] ?? 'sig';
      encryptedSig = parts['s'];
    } else {
      return null;
    }

    final nParam = targetUri.queryParameters['n'];
    final needsSolve =
        (encryptedSig != null && encryptedSig.isNotEmpty) ||
            (nParam != null && nParam.isNotEmpty && client.needsWatchConfig);

    String? solvedSig;
    String? solvedN;
    if (needsSolve) {
      if (bridge == null || config == null) {
        if (encryptedSig != null && encryptedSig.isNotEmpty) return null;
      } else {
        final solved = await bridge.solvePlayerChallenges(
          playerUrl: config.playerUrl,
          encryptedSig: encryptedSig,
          nParam: nParam,
        );
        solvedSig = solved.sig;
        solvedN = solved.n;
        if (encryptedSig != null &&
            encryptedSig.isNotEmpty &&
            (solvedSig == null || solvedSig.isEmpty)) {
          return null;
        }
      }
    }

    final updatedQuery = Map<String, String>.from(targetUri.queryParameters);
    if (sigParamName != null && solvedSig != null && solvedSig.isNotEmpty) {
      updatedQuery[sigParamName] = solvedSig;
    }
    if (nParam != null && solvedN != null && solvedN.isNotEmpty) {
      updatedQuery['n'] = solvedN;
    }
    if (streamingPoToken != null && streamingPoToken.isNotEmpty) {
      updatedQuery['pot'] = streamingPoToken;
    }

    final finalUri = targetUri.replace(queryParameters: updatedQuery);
    final mimeFull = picked['mimeType']?.toString() ?? 'audio/webm';
    final mimeBase = mimeFull.split(';').first.trim();
    final isWebm = mimeBase.contains('webm');
    final tag = (picked['itag'] as num?)?.toInt() ?? (isWebm ? 251 : 140);
    final totalBytes =
        int.tryParse(picked['contentLength']?.toString() ?? '') ??
            int.tryParse(finalUri.queryParameters['clen'] ?? '') ??
            0;
    final bitrateBps = (picked['bitrate'] as num?)?.toInt() ?? 128000;
    if (totalBytes <= 0) return null;

    return AudioOnlyStreamInfo.fromJson({
      'videoId': {'value': videoId},
      'tag': tag,
      'url': finalUri.toString(),
      'container': {'name': isWebm ? 'webm' : 'mp4'},
      'size': {'totalBytes': totalBytes},
      'bitrate': {'bitsPerSecond': bitrateBps},
      'audioCodec': isWebm ? 'opus' : 'mp4a.40.2',
      'qualityLabel': '',
      'fragments': const <dynamic>[],
      'codec': mimeBase,
    });
  }

  Future<Map<String, dynamic>> _fetchInnerTubePlayer({
    required String videoId,
    required PlayerClient client,
    String? userAgentOverride,
    _WatchSessionConfig? config,
    String? playerPoToken,
  }) async {
    final headers = client.apiHeaders(userAgentOverride: userAgentOverride);
    if (client.acceptsCookies) {
      final cookie = _cookieBuilder?.call().trim() ?? '';
      if (cookie.isNotEmpty) {
        headers['Cookie'] = '$cookie; CONSENT=YES+cb';
        final sapisid = YtmAuthNotifier.extractSapisid(cookie);
        if (sapisid.isNotEmpty && client.origin != null) {
          headers['Authorization'] = YtmAuthNotifier.buildSapisidHash(sapisid);
          headers['X-Origin'] = client.origin!;
        }
      } else {
        headers['Cookie'] = 'CONSENT=YES+cb';
      }
    }

    final body = <String, dynamic>{
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
      if (config != null)
        'playbackContext': {
          'contentPlaybackContext': {
            'signatureTimestamp': config.sts,
          },
        },
      if (playerPoToken != null && playerPoToken.isNotEmpty)
        'serviceIntegrityDimensions': {
          'poToken': playerPoToken,
        },
      'context': client.innerTubeContext(visitorData: config?.visitorData),
    };

    final resp = await _dio.post<Map<String, dynamic>>(
      client.playerUrl,
      data: body,
      options: Options(headers: headers),
    );
    return resp.data ?? const {};
  }

  String? _extractPlayabilityReason(Map<String, dynamic> data) {
    final ps = data['playabilityStatus'];
    if (ps is! Map) return null;
    final status = (ps['status'] ?? '').toString().toUpperCase();
    if (status.isEmpty || status == 'OK') return null;

    final reason = (ps['reason'] ?? '').toString();
    final lower = reason.toLowerCase();
    if (status == 'LOGIN_REQUIRED') {
      // Bot-check ("Sign in to confirm you're not a bot") is NOT age-restricted
      // and must NOT be cached as permanently unplayable.
      if (lower.contains('bot')) {
        lastWasRateLimited = true;
        return null;
      }
      if (lower.contains('age') ||
          lower.contains('inappropriate') ||
          lower.contains('confirm your age')) {
        final cookie = _cookieBuilder?.call().trim() ?? '';
        return cookie.isEmpty
            ? 'This track is age-restricted. Sign in to YouTube Music to play it.'
            : 'YouTube will not serve this age-restricted track to this session.';
      }
      return null;
    }
    if (status == 'UNPLAYABLE' || status == 'ERROR') {
      if (lower.contains('country')) {
        return 'This track is not available in your country.';
      }
      if (lower.contains('private')) {
        return 'This track is private.';
      }
      if (lower.contains('members') || lower.contains('premium')) {
        return 'This track requires YouTube Music Premium or channel membership.';
      }
      if (reason.isNotEmpty) return reason;
    }
    return null;
  }

  void _sortFormats(
    List<Map<String, dynamic>> formats, {
    required bool preferOpus,
    int? maxBitrateKbps,
  }) {
    final ceilingBps = maxBitrateKbps != null ? maxBitrateKbps * 1000 : null;
    formats.sort((a, b) {
      final aBr = (a['bitrate'] as num?)?.toInt() ?? 0;
      final bBr = (b['bitrate'] as num?)?.toInt() ?? 0;
      if (ceilingBps != null) {
        final aWithin = aBr <= ceilingBps;
        final bWithin = bBr <= ceilingBps;
        if (aWithin != bWithin) {
          return aWithin ? -1 : 1;
        }
      }
      final aMime = a['mimeType']?.toString() ?? '';
      final bMime = b['mimeType']?.toString() ?? '';
      final aIsOpus = aMime.contains('webm');
      final bIsOpus = bMime.contains('webm');
      if (preferOpus && aIsOpus != bIsOpus) {
        return aIsOpus ? -1 : 1;
      }
      return bBr.compareTo(aBr);
    });
  }

  List<Map<String, dynamic>> _extractAudioFormats(Map<String, dynamic> data) {
    final streaming = data['streamingData'];
    if (streaming is! Map) return const [];
    final adaptive = streaming['adaptiveFormats'];
    if (adaptive is! List) return const [];
    return adaptive
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) {
          final mime = e['mimeType']?.toString() ?? '';
          final hasSource = (e['url'] != null) ||
              (e['signatureCipher'] != null) ||
              (e['cipher'] != null);
          return mime.startsWith('audio/') && hasSource;
        })
        .toList();
  }

  /// BitChord's pre-playback validation:
  /// Probes past `1 MiB` (`AUTH_BOUNDARY_BYTES`) for files larger than `1 MiB + 16 KiB`
  /// using the exact bounded range window and client headers the media fetch will use,
  /// insisting on HTTP `2xx`/`audio/*` AND actually receiving `16 KiB` of audio bytes.
  Future<_ProbeVerdict> _probeStream(
    Uri url, {
    required Map<String, String> headers,
    required int totalBytes,
  }) async {
    final clen = int.tryParse(url.queryParameters['clen'] ?? '');
    final length = clen ?? (totalBytes > 0 ? totalBytes : null);
    final start =
        (length != null && length > _authBoundaryBytes + _probeReadBytes)
            ? _authBoundaryBytes
            : 0;
    final window = PlayerClient.rangeBytesFor(url);

    final String rangeHeader;
    final int expectedSpan;
    if (window != null) {
      final targetEnd =
          length != null ? math.min(start + window, length) - 1 : start + window - 1;
      rangeHeader = 'bytes=$start-$targetEnd';
      expectedSpan = (targetEnd - start + 1).clamp(1, _probeReadBytes);
    } else if (length != null) {
      final targetEnd = length - 1;
      rangeHeader = 'bytes=$start-$targetEnd';
      expectedSpan = (targetEnd - start + 1).clamp(1, _probeReadBytes);
    } else {
      rangeHeader = 'bytes=$start-';
      expectedSpan = _probeReadBytes;
    }

    final inferredClient = PlayerClient.forStreamUrl(url);
    final mergedHeaders = <String, String>{
      ...inferredClient.mediaHeaders(),
      ...headers,
    };
    if (inferredClient.origin == null) {
      mergedHeaders.removeWhere((k, _) {
        final lower = k.toLowerCase();
        return lower == 'origin' || lower == 'referer';
      });
    }
    mergedHeaders['Range'] = rangeHeader;

    final customFactory = _httpClientFactory;
    final closeAfterProbe = customFactory != null;
    final client =
        closeAfterProbe ? customFactory() : _sharedHttpClient;
    try {
      final req = http.Request('GET', url);
      req.headers.addAll(mergedHeaders);

      final resp = await client.send(req).timeout(_probeTimeout);
      final status = resp.statusCode;
      if (_refusalCodes.contains(status)) {
        debugPrint(
          'StreamResolver probe refused (${url.queryParameters['c']}): status=$status',
        );
        await resp.stream.drain<void>();
        return _ProbeVerdict.refused;
      }
      if ((status < 200 || status > 299) && status != 416) {
        await resp.stream.drain<void>();
        return _ProbeVerdict.unreachable;
      }

      final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
      if (!contentType.startsWith('audio/')) {
        debugPrint(
          'StreamResolver probe refused (${url.queryParameters['c']}): status=$status ct=$contentType',
        );
        await resp.stream.drain<void>();
        return _ProbeVerdict.refused;
      }

      var received = 0;
      await for (final chunk in resp.stream.timeout(_probeTimeout)) {
        received += chunk.length;
        if (received >= expectedSpan) {
          break;
        }
      }
      return received >= expectedSpan
          ? _ProbeVerdict.ok
          : _ProbeVerdict.unreachable;
    } catch (e) {
      debugPrint('StreamResolver probe failed (${url.queryParameters['c']}): $e');
      return _ProbeVerdict.unreachable;
    } finally {
      if (closeAfterProbe) {
        client.close();
      }
    }
  }

  Future<_ResolvedCandidate?> _resolveYoutubeExplodeStream(
    String videoId, {
    required bool preferOpus,
    int? maxBitrateKbps,
    required Set<String> excluded,
  }) async {
    final clientsToTry = <(String profileId, YoutubeApiClient apiClient)>[
      ('ANDROID_SDKLESS', YoutubeApiClient.androidSdkless),
      ('IOS', YoutubeApiClient.ios),
      ('ANDROID_VR', YoutubeApiClient.androidVr),
    ];

    for (final entry in clientsToTry) {
      if (excluded.contains(entry.$1)) continue;
      try {
        final manifest = await _yt.videos.streamsClient
            .getManifest(videoId, ytClients: [entry.$2])
            .timeout(const Duration(seconds: 6));
        final audioStreams = manifest.audioOnly.toList();
        if (audioStreams.isEmpty) continue;

        final ceilingBps = maxBitrateKbps != null ? maxBitrateKbps * 1000 : null;
        audioStreams.sort((a, b) {
          final aBr = a.bitrate.bitsPerSecond;
          final bBr = b.bitrate.bitsPerSecond;
          if (ceilingBps != null) {
            final aWithin = aBr <= ceilingBps;
            final bWithin = bBr <= ceilingBps;
            if (aWithin != bWithin) {
              return aWithin ? -1 : 1;
            }
          }
          final aIsOpus = a.codec.mimeType.contains('webm');
          final bIsOpus = b.codec.mimeType.contains('webm');
          if (preferOpus && aIsOpus != bIsOpus) {
            return aIsOpus ? -1 : 1;
          }
          return bBr.compareTo(aBr);
        });

        final best = audioStreams.first;
        final headers = PlayerClient.forStreamUrl(best.url).mediaHeaders();
        final verdict = await _probeStream(
          best.url,
          headers: headers,
          totalBytes: best.size.totalBytes,
        );
        if (verdict == _ProbeVerdict.ok) {
          return (
            info: best,
            headers: headers,
            profileId: entry.$1,
            hasPoToken: best.url.queryParameters.containsKey('pot'),
          );
        }
        if (verdict == _ProbeVerdict.refused) {
          _excludeProfile(videoId, entry.$1);
        }
      } on RequestLimitExceededException {
        rethrow;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  void invalidate(String trackId) {
    _cache.remove(trackId);
  }

  void dispose() {
    _proxyInstance?.dispose();
    _ownedHttpClient?.close();
    _ownedHttpClient = null;
    _ytInstance?.close();
  }
}
