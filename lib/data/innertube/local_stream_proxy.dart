import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'player_client.dart';

class _ProxyEntry {
  const _ProxyEntry({
    required this.info,
    required this.headers,
    this.profileId,
  });

  final AudioOnlyStreamInfo info;
  final Map<String, String> headers;
  final String? profileId;
}

typedef ProxyStreamRefresh = Future<
        ({
          AudioOnlyStreamInfo info,
          Map<String, String> headers,
          String? profileId,
        })?>
    Function(String videoId, int preferredTag);

typedef PlaybackRefusedCallback = void Function(
  Uri upstreamUrl,
  int statusCode,
  String? profileId,
);

/// Local loopback HTTP proxy that streams YouTube audio to ExoPlayer in
/// BitChord-style bounded HTTP ranges (`1 MiB` general, `512 KiB` for
/// `ANDROID_VR`/`TVHTML5_SIMPLY`) so googlevideo cannot throttle reads to
/// playback speed, using matching per-client headers and refresh on refusal.
class LocalStreamProxy {
  LocalStreamProxy({
    required this._yt,
    this._clientFactory,
    this._sharedClient,
    this._refreshStream,
    this._refreshStreamWithHeaders,
    this._onPlaybackRefused,
  });

  static const Set<int> _refusalCodes = {403, 404, 410};
  static const int _maxEmptyRanges = 3;

  final YoutubeExplode _yt;
  final http.Client Function()? _clientFactory;
  final http.Client? _sharedClient;
  http.Client? _ownedSharedClient;
  final Future<AudioOnlyStreamInfo?> Function(String videoId, int preferredTag)?
      _refreshStream;
  final ProxyStreamRefresh? _refreshStreamWithHeaders;
  final PlaybackRefusedCallback? _onPlaybackRefused;
  final Map<String, _ProxyEntry> _streams = {};
  final String _sessionToken = _generateSessionToken();
  HttpServer? _server;

  ({http.Client client, bool closeOnDone}) _acquireClient() {
    if (_clientFactory != null) {
      return (client: _clientFactory(), closeOnDone: true);
    }
    if (_sharedClient != null) {
      return (client: _sharedClient, closeOnDone: false);
    }
    _ownedSharedClient ??= _createKeepAliveClient();
    return (client: _ownedSharedClient!, closeOnDone: false);
  }

  static http.Client _createKeepAliveClient() {
    final io = HttpClient()
      ..maxConnectionsPerHost = 6
      ..idleTimeout = const Duration(seconds: 30)
      ..connectionTimeout = const Duration(seconds: 6);
    return IOClient(io);
  }

  static String _generateSessionToken() {
    final rng = math.Random.secure();
    return List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  int? get port => _server?.port;

  int _chunkBytesFor(Uri url) =>
      PlayerClient.rangeBytesFor(url) ?? PlayerClient.defaultRangeBytes;

  Future<Uri> registerAndGetUri(
    AudioOnlyStreamInfo info, {
    Map<String, String> headers = const {},
    String? profileId,
  }) async {
    _streams[info.videoId.value] = _ProxyEntry(
      info: info,
      headers: Map.unmodifiable(headers),
      profileId: profileId,
    );
    final server = await _ensureServer();
    return Uri.parse(
      'http://127.0.0.1:${server.port}/proxy/$_sessionToken/stream/${info.videoId.value}',
    );
  }

  Future<HttpServer> _ensureServer() async {
    if (_server != null) return _server!;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handleRequest);
    _server = server;
    return server;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final segments = request.uri.pathSegments;
    if (segments.length != 4 ||
        segments[0] != 'proxy' ||
        segments[1] != _sessionToken ||
        segments[2] != 'stream') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final videoId = segments[3];
    final entry = _streams[videoId];
    if (entry == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final info = entry.info;
    final totalBytes = info.size.totalBytes;
    if (totalBytes <= 0) {
      request.response.statusCode = HttpStatus.badGateway;
      await request.response.close();
      return;
    }

    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    var start = 0;
    var end = totalBytes - 1;
    var isRange = false;

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      isRange = true;
      final spec = rangeHeader.substring(6).split('-');
      start = (int.tryParse(spec[0]) ?? 0).clamp(0, totalBytes - 1);
      if (spec.length > 1 && spec[1].isNotEmpty) {
        end = (int.tryParse(spec[1]) ?? (totalBytes - 1))
            .clamp(start, totalBytes - 1);
      }
    }

    final resp = request.response;
    resp.bufferOutput = false;
    if (request.method == 'HEAD') {
      final contentLength = (end - start + 1).clamp(0, totalBytes);
      _writeResponseHeaders(
        resp,
        mimeType: info.codec.mimeType,
        start: start,
        end: end,
        totalBytes: totalBytes,
        contentLength: contentLength,
        isRange: isRange,
      );
      await resp.close();
      return;
    }

    try {
      final opened = await _openWithRefresh(
        entry,
        start: start,
        end: end,
      );
      final activeEntry = opened.entry;
      final activeInfo = activeEntry.info;
      final activeTotal = activeInfo.size.totalBytes > 0
          ? activeInfo.size.totalBytes
          : totalBytes;
      final clampedStart = start.clamp(0, activeTotal - 1);
      final clampedEnd = end.clamp(clampedStart, activeTotal - 1);
      final contentLength = (clampedEnd - clampedStart + 1).clamp(0, activeTotal);

      _writeResponseHeaders(
        resp,
        mimeType: activeInfo.codec.mimeType,
        start: clampedStart,
        end: clampedEnd,
        totalBytes: activeTotal,
        contentLength: contentLength,
        isRange: isRange,
      );

      final upstreamStream = _streamRemainingChunks(
        opened.firstChunk,
        opened.firstClient,
        opened.closeFirstClient,
        activeEntry,
        start: clampedStart,
        targetEnd: clampedEnd,
      );
      await resp.addStream(upstreamStream);
    } catch (e) {
      debugPrint('LocalStreamProxy error for $videoId: $e');
      try {
        resp.statusCode = HttpStatus.badGateway;
      } catch (_) {}
    } finally {
      await resp.close();
    }
  }

  void _writeResponseHeaders(
    HttpResponse resp, {
    required String mimeType,
    required int start,
    required int end,
    required int totalBytes,
    required int contentLength,
    required bool isRange,
  }) {
    resp.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    resp.headers.set(HttpHeaders.contentTypeHeader, mimeType);
    resp.headers.contentLength = contentLength;
    if (isRange) {
      resp.statusCode = HttpStatus.partialContent;
      resp.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$totalBytes',
      );
    } else {
      resp.statusCode = HttpStatus.ok;
    }
  }

  Future<
      ({
        _ProxyEntry entry,
        http.StreamedResponse firstChunk,
        http.Client firstClient,
        bool closeFirstClient,
      })> _openWithRefresh(
    _ProxyEntry entry, {
    required int start,
    required int end,
  }) async {
    final info = entry.info;
    final chunkBytes = _chunkBytesFor(info.url);
    final firstEnd = math.min(end, start + chunkBytes - 1);
    final primaryHandle = _acquireClient();
    final primaryResp = await _sendRange(
      primaryHandle.client,
      info.url,
      start: start,
      end: firstEnd,
      headers: entry.headers,
    );
    debugPrint(
      'LocalStreamProxy upstream: ${info.videoId} c=${info.url.queryParameters['c']} status=${primaryResp.statusCode} range=$start-$firstEnd',
    );
    if (primaryResp.statusCode < 400) {
      return (
        entry: entry,
        firstChunk: primaryResp,
        firstClient: primaryHandle.client,
        closeFirstClient: primaryHandle.closeOnDone,
      );
    }

    if (_refusalCodes.contains(primaryResp.statusCode)) {
      _onPlaybackRefused?.call(
        info.url,
        primaryResp.statusCode,
        entry.profileId,
      );
    }
    await primaryResp.stream.drain<void>();
    if (primaryHandle.closeOnDone) {
      primaryHandle.client.close();
    }

    final freshEntry = await _resolveFallbackEntry(info);
    if (freshEntry == null) {
      throw HttpException(
        'Upstream stream returned HTTP ${primaryResp.statusCode} and refresh failed',
      );
    }

    _streams[info.videoId.value] = freshEntry;
    final fresh = freshEntry.info;
    final freshTotal = fresh.size.totalBytes;
    final freshStart = start.clamp(0, freshTotal - 1);
    final freshTargetEnd = end.clamp(freshStart, freshTotal - 1);
    final freshChunkBytes = _chunkBytesFor(fresh.url);
    final freshEnd = math.min(
      freshTargetEnd,
      freshStart + freshChunkBytes - 1,
    );

    final retryHandle = _acquireClient();
    final retryResp = await _sendRange(
      retryHandle.client,
      fresh.url,
      start: freshStart,
      end: freshEnd,
      headers: freshEntry.headers,
    );
    debugPrint(
      'LocalStreamProxy retry: ${fresh.videoId} c=${fresh.url.queryParameters['c']} status=${retryResp.statusCode} range=$freshStart-$freshEnd',
    );
    if (retryResp.statusCode >= 400) {
      if (_refusalCodes.contains(retryResp.statusCode)) {
        _onPlaybackRefused?.call(
          fresh.url,
          retryResp.statusCode,
          freshEntry.profileId,
        );
      }
      await retryResp.stream.drain<void>();
      if (retryHandle.closeOnDone) {
        retryHandle.client.close();
      }
      throw HttpException(
        'Refreshed upstream stream returned HTTP ${retryResp.statusCode}',
      );
    }

    return (
      entry: freshEntry,
      firstChunk: retryResp,
      firstClient: retryHandle.client,
      closeFirstClient: retryHandle.closeOnDone,
    );
  }

  Future<_ProxyEntry?> _resolveFallbackEntry(
    AudioOnlyStreamInfo original,
  ) async {
    if (_refreshStreamWithHeaders != null) {
      final refreshed = await _refreshStreamWithHeaders(
        original.videoId.value,
        original.tag,
      );
      if (refreshed != null) {
        return _ProxyEntry(
          info: refreshed.info,
          headers: refreshed.headers,
          profileId: refreshed.profileId,
        );
      }
    }
    if (_refreshStream != null) {
      final refreshed = await _refreshStream(
        original.videoId.value,
        original.tag,
      );
      if (refreshed != null) {
        return _ProxyEntry(info: refreshed, headers: const {});
      }
      return null;
    }

    final fallbackClients = <YoutubeApiClient>[
      YoutubeApiClient.androidVr,
      YoutubeApiClient.ios,
      YoutubeApiClient.androidSdkless,
    ];
    for (final client in fallbackClients) {
      try {
        final manifest = await _yt.videos.streamsClient
            .getManifest(original.videoId, ytClients: [client])
            .timeout(const Duration(seconds: 6));
        final audio = manifest.audioOnly.toList();
        if (audio.isEmpty) continue;
        final picked = audio.firstWhere(
          (s) => s.tag == original.tag,
          orElse: () {
            audio.sort(
              (a, b) =>
                  b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond),
            );
            return audio.first;
          },
        );
        return _ProxyEntry(info: picked, headers: const {});
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Stream<List<int>> _streamRemainingChunks(
    http.StreamedResponse firstResponse,
    http.Client firstClient,
    bool closeFirstClient,
    _ProxyEntry entry, {
    required int start,
    required int targetEnd,
  }) async* {
    final info = entry.info;
    final chunkBytes = _chunkBytesFor(info.url);

    Future<({http.StreamedResponse resp, http.Client client, bool closeOnDone})>?
        startChunkFetch(int chunkStart) {
      if (chunkStart > targetEnd) return null;
      final chunkEnd = math.min(targetEnd, chunkStart + chunkBytes - 1);
      final handle = _acquireClient();
      return _sendRange(
        handle.client,
        info.url,
        start: chunkStart,
        end: chunkEnd,
        headers: entry.headers,
      ).then((resp) => (
            resp: resp,
            client: handle.client,
            closeOnDone: handle.closeOnDone,
          ));
    }

    // Pipeline chunk 1 while streaming chunk 0 so keep-alive connections don't
    // stall between bounded 512 KiB / 1 MiB windows.
    var nextStart = start + chunkBytes;
    var lookaheadFuture = startChunkFetch(nextStart);

    var cursor = start;
    try {
      await for (final chunk in firstResponse.stream) {
        if (chunk.isNotEmpty) {
          final remainingNeeded = (targetEnd - cursor + 1).clamp(0, chunk.length);
          if (remainingNeeded > 0) {
            final slice = remainingNeeded == chunk.length
                ? chunk
                : chunk.sublist(0, remainingNeeded);
            cursor += slice.length;
            yield slice;
          }
          if (cursor > targetEnd) break;
        }
      }
    } catch (_) {
      await _cleanupLookahead(lookaheadFuture);
      lookaheadFuture = null;
      rethrow;
    } finally {
      if (closeFirstClient) {
        firstClient.close();
      }
    }

    var emptyChunks = 0;

    try {
      while (cursor <= targetEnd) {
        final Future<
            ({
              http.StreamedResponse resp,
              http.Client client,
              bool closeOnDone,
            })> pending;
        if (lookaheadFuture != null && cursor == nextStart) {
          pending = lookaheadFuture;
          lookaheadFuture = null;
        } else {
          await _cleanupLookahead(lookaheadFuture);
          lookaheadFuture = null;
          pending = startChunkFetch(cursor)!;
        }
        final fetched = await pending;
        final resp = fetched.resp;
        var receivedForChunk = 0;

        try {
          if (resp.statusCode >= 400) {
            if (_refusalCodes.contains(resp.statusCode)) {
              _onPlaybackRefused?.call(info.url, resp.statusCode, entry.profileId);
            }
            await resp.stream.drain<void>();
            throw HttpException('Upstream chunk HTTP ${resp.statusCode}');
          }

          // Start prefetching the subsequent chunk only once this chunk is healthy.
          nextStart = cursor + chunkBytes;
          if (nextStart <= targetEnd) {
            lookaheadFuture = startChunkFetch(nextStart);
          }

          await for (final piece in resp.stream) {
            if (piece.isEmpty) continue;
            final remainingNeeded = (targetEnd - cursor + 1).clamp(0, piece.length);
            if (remainingNeeded <= 0) break;
            final slice = remainingNeeded == piece.length
                ? piece
                : piece.sublist(0, remainingNeeded);
            cursor += slice.length;
            receivedForChunk += slice.length;
            yield slice;
            if (cursor > targetEnd) break;
          }
        } finally {
          if (fetched.closeOnDone) {
            fetched.client.close();
          }
        }

        if (receivedForChunk == 0) {
          emptyChunks++;
          if (emptyChunks >= _maxEmptyRanges) {
            throw HttpException(
              'Upstream chunk truncated cleanly before byte $cursor',
            );
          }
        } else {
          emptyChunks = 0;
        }
      }
    } finally {
      await _cleanupLookahead(lookaheadFuture);
    }
  }

  Future<void> _cleanupLookahead(
    Future<({http.StreamedResponse resp, http.Client client, bool closeOnDone})>?
        future,
  ) async {
    if (future == null) return;
    try {
      final fetched = await future;
      await fetched.resp.stream.drain<void>();
      if (fetched.closeOnDone) {
        fetched.client.close();
      }
    } catch (_) {}
  }

  Future<http.StreamedResponse> _sendRange(
    http.Client client,
    Uri targetUrl, {
    required int start,
    required int end,
    Map<String, String> headers = const {},
  }) {
    final inferredClient = PlayerClient.forStreamUrl(targetUrl);
    final mergedHeaders = <String, String>{
      ...inferredClient.mediaHeaders(),
      ...headers,
    };
    // Ensure Origin/Referer are strictly omitted for native clients even if
    // upstream headers accidentally included browser defaults.
    if (inferredClient.origin == null) {
      mergedHeaders.removeWhere((key, _) {
        final lower = key.toLowerCase();
        return lower == 'origin' || lower == 'referer';
      });
    }
    mergedHeaders['Range'] = 'bytes=$start-$end';

    final req = http.Request('GET', targetUrl);
    req.headers.addAll(mergedHeaders);
    return client.send(req);
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
    _ownedSharedClient?.close();
    _ownedSharedClient = null;
  }
}
