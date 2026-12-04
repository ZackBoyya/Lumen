import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

class _ProxyEntry {
  const _ProxyEntry({required this.info, required this.headers});

  final AudioOnlyStreamInfo info;
  final Map<String, String> headers;
}

typedef ProxyStreamRefresh = Future<({AudioOnlyStreamInfo info, Map<String, String> headers})?>
    Function(String videoId, int preferredTag);

/// Local loopback HTTP proxy that streams YouTube audio chunks to ExoPlayer
/// with proper Range support, matching headers, and automatic stream refresh on 403/410.
class LocalStreamProxy {
  LocalStreamProxy({
    required this._yt,
    http.Client Function()? clientFactory,
    this._refreshStream,
    this._refreshStreamWithHeaders,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  static const int _maxUpstreamChunkBytes = 9 * 1024 * 1024;

  final YoutubeExplode _yt;
  final http.Client Function() _clientFactory;
  final Future<AudioOnlyStreamInfo?> Function(String videoId, int preferredTag)?
      _refreshStream;
  final ProxyStreamRefresh? _refreshStreamWithHeaders;
  final Map<String, _ProxyEntry> _streams = {};
  HttpServer? _server;

  int? get port => _server?.port;

  Future<Uri> registerAndGetUri(
    AudioOnlyStreamInfo info, {
    Map<String, String> headers = const {},
  }) async {
    _streams[info.videoId.value] = _ProxyEntry(
      info: info,
      headers: Map.unmodifiable(headers),
    );
    final server = await _ensureServer();
    return Uri.parse(
      'http://127.0.0.1:${server.port}/stream/${info.videoId.value}',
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
    if (segments.length < 2 || segments[0] != 'stream') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final videoId = segments[1];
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
        activeEntry,
        firstChunkEnd: opened.firstChunkEnd,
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
        int firstChunkEnd,
      })> _openWithRefresh(
    _ProxyEntry entry, {
    required int start,
    required int end,
  }) async {
    final info = entry.info;
    final firstEnd = math.min(end, start + _maxUpstreamChunkBytes - 1);
    final primaryClient = _clientFactory();
    final primaryResp = await _sendRange(
      primaryClient,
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
        firstClient: primaryClient,
        firstChunkEnd: firstEnd,
      );
    }

    await primaryResp.stream.drain<void>();
    primaryClient.close();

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
    final freshEnd = math.min(
      freshTargetEnd,
      freshStart + _maxUpstreamChunkBytes - 1,
    );

    final retryClient = _clientFactory();
    final retryResp = await _sendRange(
      retryClient,
      fresh.url,
      start: freshStart,
      end: freshEnd,
      headers: freshEntry.headers,
    );
    debugPrint(
      'LocalStreamProxy retry: ${fresh.videoId} c=${fresh.url.queryParameters['c']} status=${retryResp.statusCode} range=$freshStart-$freshEnd',
    );
    if (retryResp.statusCode >= 400) {
      await retryResp.stream.drain<void>();
      retryClient.close();
      throw HttpException(
        'Refreshed upstream stream returned HTTP ${retryResp.statusCode}',
      );
    }

    return (
      entry: freshEntry,
      firstChunk: retryResp,
      firstClient: retryClient,
      firstChunkEnd: freshEnd,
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
        return _ProxyEntry(info: refreshed.info, headers: refreshed.headers);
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
    _ProxyEntry entry, {
    required int firstChunkEnd,
    required int targetEnd,
  }) async* {
    try {
      yield* firstResponse.stream;
    } finally {
      firstClient.close();
    }

    final info = entry.info;
    var cursor = firstChunkEnd + 1;
    while (cursor <= targetEnd) {
      final chunkEnd = math.min(targetEnd, cursor + _maxUpstreamChunkBytes - 1);
      final client = _clientFactory();
      try {
        final resp = await _sendRange(
          client,
          info.url,
          start: cursor,
          end: chunkEnd,
          headers: entry.headers,
        );
        if (resp.statusCode >= 400) {
          await resp.stream.drain<void>();
          throw HttpException('Upstream chunk HTTP ${resp.statusCode}');
        }
        yield* resp.stream;
      } finally {
        client.close();
      }
      cursor = chunkEnd + 1;
    }
  }

  Future<http.StreamedResponse> _sendRange(
    http.Client client,
    Uri targetUrl, {
    required int start,
    required int end,
    Map<String, String> headers = const {},
  }) {
    final c = (targetUrl.queryParameters['c'] ?? '').toUpperCase();
    final isAndroid = c == 'ANDROID';
    final reqUri = isAndroid
        ? targetUrl
        : targetUrl.replace(
            queryParameters: {
              ...targetUrl.queryParameters,
              'range': '$start-$end',
            },
          );
    final req = http.Request('GET', reqUri);
    for (final e in headers.entries) {
      req.headers[e.key] = e.value;
    }
    final hasUa = req.headers.keys.any((k) => k.toLowerCase() == 'user-agent');
    if (!hasUa) {
      req.headers['User-Agent'] = switch (c) {
        'IOS' =>
          'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
        'ANDROID_VR' =>
          'com.google.android.apps.youtube.vr.oculus/1.56.21 (Linux; U; Android 12; en_US; Quest 3) gzip',
        'ANDROID' || 'ANDROID_MUSIC' =>
          'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
        _ =>
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      };
    }
    if (isAndroid) {
      req.headers['Range'] = 'bytes=$start-$end';
    }
    return client.send(req);
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
  }
}
