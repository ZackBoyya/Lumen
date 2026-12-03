import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'package:lumen/data/innertube/local_stream_proxy.dart';

AudioOnlyStreamInfo _fakeStream({
  required String videoId,
  required String url,
  required int sizeBytes,
}) {
  return AudioOnlyStreamInfo.fromJson({
    'videoId': {'value': videoId},
    'tag': 251,
    'url': url,
    'container': {'name': 'webm'},
    'size': {'totalBytes': sizeBytes},
    'bitrate': {'bitsPerSecond': 144000},
    'audioCodec': 'opus',
    'qualityLabel': '',
    'fragments': const <dynamic>[],
    'codec': 'audio/webm',
  });
}

void main() {
  HttpOverrides? previousOverrides;

  setUp(() {
    previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });

  tearDown(() {
    HttpOverrides.global = previousOverrides;
  });

  test('LocalStreamProxy serves full 200 and partial 206 byte ranges for ANDROID', () async {
    final payload = Uint8List.fromList(List.generate(64, (i) => i));
    final upstreamHeaders = <String, String>{};

    final proxy = LocalStreamProxy(
      yt: YoutubeExplode(),
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        upstreamHeaders.addAll(request.headers);
        final range = request.headers['Range'] ?? '';
        final parts = range.replaceFirst('bytes=', '').split('-');
        final start = int.parse(parts[0]);
        final end = int.parse(parts[1]);
        final slice = payload.sublist(start, end + 1);
        return http.StreamedResponse(
          Stream.value(slice),
          206,
          contentLength: slice.length,
        );
      }),
    );

    final info = _fakeStream(
      videoId: 'AIhWq-jq14o',
      url: 'https://example.googlevideo.com/videoplayback?c=ANDROID',
      sizeBytes: payload.length,
    );
    final proxyUri = await proxy.registerAndGetUri(info);

    final client = http.Client();
    try {
      final fullResp = await client.get(proxyUri);
      expect(fullResp.statusCode, equals(200));
      expect(fullResp.headers['accept-ranges'], equals('bytes'));
      expect(fullResp.bodyBytes, equals(payload));
      expect(upstreamHeaders['Range'], equals('bytes=0-63'));

      final rangeResp = await client.get(
        proxyUri,
        headers: {'Range': 'bytes=10-25'},
      );
      expect(rangeResp.statusCode, equals(206));
      expect(rangeResp.headers['content-range'], equals('bytes 10-25/64'));
      expect(rangeResp.bodyBytes, equals(payload.sublist(10, 26)));
      expect(upstreamHeaders['Range'], equals('bytes=10-25'));
    } finally {
      client.close();
      await proxy.dispose();
    }
  });

  test('LocalStreamProxy refreshes stream on 403 and preserves requested range', () async {
    final payload = Uint8List.fromList(List.generate(48, (i) => i + 10));
    var refreshedCalled = false;
    Uri? retriedUri;

    final proxy = LocalStreamProxy(
      yt: YoutubeExplode(),
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        if (request.url.queryParameters['token'] == 'stale') {
          return http.StreamedResponse(const Stream.empty(), 403);
        }
        retriedUri = request.url;
        final rangeParam = request.url.queryParameters['range'] ?? '0-47';
        final parts = rangeParam.split('-');
        final start = int.parse(parts[0]);
        final end = int.parse(parts[1]);
        final slice = payload.sublist(start, end + 1);
        return http.StreamedResponse(
          Stream.value(slice),
          200,
          contentLength: slice.length,
        );
      }),
      refreshStream: (videoId, preferredTag) async {
        refreshedCalled = true;
        return _fakeStream(
          videoId: videoId,
          url: 'https://example.googlevideo.com/videoplayback?c=IOS&token=fresh',
          sizeBytes: payload.length,
        );
      },
    );

    final stale = _fakeStream(
      videoId: 'AIhWq-jq14o',
      url: 'https://example.googlevideo.com/videoplayback?c=ANDROID&token=stale',
      sizeBytes: payload.length,
    );
    final proxyUri = await proxy.registerAndGetUri(stale);

    final client = http.Client();
    try {
      final resp = await client.get(
        proxyUri,
        headers: {'Range': 'bytes=5-19'},
      );
      expect(refreshedCalled, isTrue);
      expect(retriedUri?.queryParameters['c'], equals('IOS'));
      expect(retriedUri?.queryParameters['range'], equals('5-19'));
      expect(resp.statusCode, equals(206));
      expect(resp.headers['content-range'], equals('bytes 5-19/48'));
      expect(resp.bodyBytes, equals(payload.sublist(5, 20)));
    } finally {
      client.close();
      await proxy.dispose();
    }
  });
}
