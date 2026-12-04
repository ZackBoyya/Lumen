import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../core/models/track.dart';
import '../../core/network/dio_client.dart';
import 'local_stream_proxy.dart';
import 'webview_js_bridge.dart';
import 'ytm_auth_service.dart';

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

/// Resolves direct audio-only streams (`opus`/`m4a`) using WebView BotGuard PO Tokens
/// (`WEB_REMIX` + EJS signature/n deciphering) with `YoutubeExplode` fallback, served
/// through [LocalStreamProxy] so ExoPlayer gets clean Range streaming.
class StreamResolver {
  StreamResolver({
    YoutubeExplode? yt,
    this._cookieBuilder,
    this._bridge,
    Dio? dio,
  })  : _ytOverride = yt,
        _dio = dio ?? DioClient.createGeneralDio();

  static const _fallbackUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  final String Function()? _cookieBuilder;
  final YoutubeExplode? _ytOverride;
  final BotGuardBridge? _bridge;
  final Dio _dio;

  YoutubeHttpClient? _httpClient;
  YoutubeExplode? _ytInstance;
  LocalStreamProxy? _proxyInstance;
  _WatchSessionConfig? _watchConfig;

  final Map<String, _CachedStream> _cache = {};
  String? lastError;
  bool lastWasRateLimited = false;

  YoutubeHttpClient get httpClient =>
      _httpClient ??= YoutubeHttpClient(_CookieHttpClient(_cookieBuilder));

  YoutubeExplode get _yt =>
      _ytInstance ??= _ytOverride ?? YoutubeExplode(httpClient: httpClient);

  LocalStreamProxy get _proxy => _proxyInstance ??= LocalStreamProxy(
        yt: _yt,
        refreshStreamWithHeaders: _refreshForProxy,
      );

  Future<({AudioOnlyStreamInfo info, Map<String, String> headers})?>
      _refreshForProxy(String videoId, int preferredTag) async {
    _cache.remove(videoId);
    _watchConfig = null;
    final bridge = _bridge;
    if (bridge != null) {
      final result = await _resolveWebRemixStream(
        videoId,
        preferOpus: preferredTag == 251 || preferredTag == 250 || preferredTag == 249,
      );
      if (result != null) return result;
    }
    return _resolveYoutubeExplodeStream(videoId, preferOpus: true);
  }

  Future<Track?> resolveTrackStream(
    Track track, {
    bool preferOpus = true,
    bool forceRefresh = false,
  }) async {
    lastError = null;
    lastWasRateLimited = false;

    if (track.localPath != null && File(track.localPath!).existsSync()) {
      return track;
    }

    if (!forceRefresh) {
      final cached = _cache[track.id];
      final cachedUrl = cached?.track.audioUrl ?? '';
      if (cached != null &&
          !cached.isExpired &&
          _proxyInstance != null &&
          cachedUrl.startsWith('http://127.0.0.1:')) {
        debugPrint('StreamResolver (cached): ${track.id} -> $cachedUrl');
        return cached.track;
      }
    } else {
      _cache.remove(track.id);
    }

    try {
      ({AudioOnlyStreamInfo info, Map<String, String> headers})? chosen;

      if (_bridge != null) {
        chosen = await _resolveWebRemixStream(
          track.id,
          preferOpus: preferOpus,
        );
      }

      chosen ??= await _resolveYoutubeExplodeStream(
        track.id,
        preferOpus: preferOpus,
      );

      if (chosen == null) {
        lastError ??=
            'No playable audio streams available for "${track.title}".';
        return null;
      }

      final best = chosen.info;
      final proxyUri = await _proxy.registerAndGetUri(
        best,
        headers: chosen.headers,
      );

      debugPrint(
        'StreamResolver: ${track.id} -> ${best.codec.mimeType} ${best.bitrate} client=${best.url.queryParameters['c']} size=${best.size.totalBytes} pot=${best.url.queryParameters.containsKey('pot')} proxy=$proxyUri',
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
        streamSource: best.url.queryParameters.containsKey('pot')
            ? 'YouTube Music • WebPO ${isOpus ? 'Opus' : 'AAC'}'
            : (isOpus
                ? 'YouTube InnerTube • WebM/Opus'
                : 'YouTube InnerTube • MP4A/AAC'),
        streamSizeBytes: best.size.totalBytes,
        streamMimeType: best.codec.mimeType,
      );

      _cache[track.id] = _CachedStream(
        track: resolved,
        expiresAt: DateTime.now().add(const Duration(hours: 5)),
      );
      return resolved;
    } on RequestLimitExceededException {
      lastWasRateLimited = true;
      lastError =
          'YouTube rate-limited this network. Sign in to YouTube Music (top-right icon) to play.';
      return null;
    } catch (e) {
      debugPrint('StreamResolver error for ${track.id}: $e');
      lastError = 'Could not load audio stream for "${track.title}".';
      return null;
    }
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
    final stsMatch = RegExp(r'"STS":(\d+)', caseSensitive: false).firstMatch(html);
    final vdMatch = RegExp(r'"visitorData":"([^"]+)"').firstMatch(html);
    final jsMatch = RegExp(r'((?:\\/|/)s(?:\\/|/)player(?:\\/|/)[^"]+base\.js)')
        .firstMatch(html);

    final sts = int.tryParse(stsMatch?.group(1) ?? '') ?? 0;
    final visitorData = vdMatch?.group(1) ?? '';
    final jsPath = (jsMatch?.group(1) ?? '').replaceAll(r'\/', '/');
    if (sts <= 0 || jsPath.isEmpty) {
      return null;
    }

    final config = _WatchSessionConfig(
      sts: sts,
      visitorData: visitorData,
      playerUrl: jsPath.startsWith('http')
          ? jsPath
          : 'https://www.youtube.com$jsPath',
      userAgent: userAgent,
      fetchedAt: DateTime.now(),
    );
    _watchConfig = config;
    return config;
  }

  Future<({AudioOnlyStreamInfo info, Map<String, String> headers})?>
      _resolveWebRemixStream(
    String videoId, {
    required bool preferOpus,
  }) async {
    final bridge = _bridge;
    if (bridge == null) return null;

    try {
      final ua = (await bridge.getUserAgent()) ?? _fallbackUserAgent;
      final poFuture = bridge.mintPoToken(videoId);
      final configFuture = _ensureWatchConfig(videoId, ua);

      final poToken = await poFuture;
      var config = await configFuture;
      if (poToken == null || poToken.isEmpty || config == null) {
        return null;
      }

      var playerData = await _fetchWebRemixPlayer(
        videoId: videoId,
        config: config,
      );

      var formats = _extractAudioFormats(playerData);
      if (formats.isEmpty) {
        // Session STS/visitorData may have rotated; refresh Watch config once.
        config = await _ensureWatchConfig(videoId, ua, forceRefresh: true);
        if (config == null) return null;
        playerData = await _fetchWebRemixPlayer(
          videoId: videoId,
          config: config,
        );
        formats = _extractAudioFormats(playerData);
      }

      if (formats.isEmpty) return null;

      formats.sort((a, b) {
        final aMime = a['mimeType']?.toString() ?? '';
        final bMime = b['mimeType']?.toString() ?? '';
        final aIsOpus = aMime.contains('webm');
        final bIsOpus = bMime.contains('webm');
        if (preferOpus && aIsOpus != bIsOpus) {
          return aIsOpus ? -1 : 1;
        }
        final aBr = (a['bitrate'] as num?)?.toInt() ?? 0;
        final bBr = (b['bitrate'] as num?)?.toInt() ?? 0;
        return bBr.compareTo(aBr);
      });

      final picked = formats.first;
      final rawUrlStr = picked['url']?.toString();
      final sigCipher = picked['signatureCipher']?.toString() ??
          picked['cipher']?.toString();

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
      final solved = await bridge.solvePlayerChallenges(
        playerUrl: config.playerUrl,
        encryptedSig: encryptedSig,
        nParam: nParam,
      );

      if (encryptedSig != null &&
          encryptedSig.isNotEmpty &&
          (solved.sig == null || solved.sig!.isEmpty)) {
        return null;
      }

      final updatedQuery = Map<String, String>.from(targetUri.queryParameters);
      if (sigParamName != null && solved.sig != null && solved.sig!.isNotEmpty) {
        updatedQuery[sigParamName] = solved.sig!;
      }
      if (nParam != null && solved.n != null && solved.n!.isNotEmpty) {
        updatedQuery['n'] = solved.n!;
      }
      updatedQuery['pot'] = poToken;

      final finalUri = targetUri.replace(queryParameters: updatedQuery);
      final mimeFull = picked['mimeType']?.toString() ?? 'audio/webm';
      final mimeBase = mimeFull.split(';').first.trim();
      final isWebm = mimeBase.contains('webm');
      final tag = (picked['itag'] as num?)?.toInt() ?? (isWebm ? 251 : 140);
      final totalBytes =
          int.tryParse(picked['contentLength']?.toString() ?? '') ?? 0;
      final bitrateBps = (picked['bitrate'] as num?)?.toInt() ?? 128000;
      if (totalBytes <= 0) return null;

      final info = AudioOnlyStreamInfo.fromJson({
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

      final headers = <String, String>{
        'User-Agent': ua,
        'Origin': 'https://music.youtube.com',
        'Referer': 'https://music.youtube.com/',
      };
      return (info: info, headers: headers);
    } catch (e) {
      debugPrint('StreamResolver WEB_REMIX failed for $videoId: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>> _fetchWebRemixPlayer({
    required String videoId,
    required _WatchSessionConfig config,
  }) async {
    final cookie = _cookieBuilder?.call().trim() ?? '';
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': config.userAgent,
      'Origin': 'https://music.youtube.com',
      'Referer': 'https://music.youtube.com/',
    };
    if (cookie.isNotEmpty) {
      headers['Cookie'] = '$cookie; CONSENT=YES+cb';
      final sapisid = YtmAuthNotifier.extractSapisid(cookie);
      if (sapisid.isNotEmpty) {
        headers['Authorization'] = YtmAuthNotifier.buildSapisidHash(sapisid);
        headers['X-Origin'] = 'https://music.youtube.com';
      }
    } else {
      headers['Cookie'] = 'CONSENT=YES+cb';
    }

    final resp = await _dio.post<Map<String, dynamic>>(
      'https://music.youtube.com/youtubei/v1/player?prettyPrint=false',
      data: {
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
        'playbackContext': {
          'contentPlaybackContext': {
            'signatureTimestamp': config.sts,
          },
        },
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20250310.01.00',
            if (config.visitorData.isNotEmpty) 'visitorData': config.visitorData,
            'hl': 'en',
            'timeZone': 'UTC',
            'utcOffsetMinutes': 0,
          },
        },
      },
      options: Options(headers: headers),
    );
    return resp.data ?? const {};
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

  Future<({AudioOnlyStreamInfo info, Map<String, String> headers})?>
      _resolveYoutubeExplodeStream(
    String videoId, {
    required bool preferOpus,
  }) async {
    final clientsToTry = <List<YoutubeApiClient>>[
      [YoutubeApiClient.androidSdkless],
      [YoutubeApiClient.androidVr],
      [YoutubeApiClient.ios],
      [YoutubeApiClient.tv],
      [YoutubeApiClient.android],
    ];

    for (final clients in clientsToTry) {
      try {
        final manifest = await _yt.videos.streamsClient.getManifest(
          videoId,
          ytClients: clients,
        );
        final audioStreams = manifest.audioOnly.toList();
        if (audioStreams.isEmpty) continue;

        audioStreams.sort((a, b) {
          final aIsOpus = a.codec.mimeType.contains('webm');
          final bIsOpus = b.codec.mimeType.contains('webm');
          if (preferOpus && aIsOpus != bIsOpus) {
            return aIsOpus ? -1 : 1;
          }
          return b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond);
        });

        return (info: audioStreams.first, headers: const <String, String>{});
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
    _ytInstance?.close();
  }
}
