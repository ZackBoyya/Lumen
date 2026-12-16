import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'package:lumen/data/innertube/local_stream_proxy.dart';
import 'package:lumen/data/innertube/player_client.dart';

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

  test('LocalStreamProxy serves full 200 and partial 206 byte ranges with client headers',
      () async {
    final payload = Uint8List.fromList(List.generate(64, (i) => i));
    final upstreamHeaders = <String, String>{};

    final proxy = LocalStreamProxy(
      yt: YoutubeExplode(),
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        upstreamHeaders
          ..clear()
          ..addAll(request.headers);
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
      url: 'https://rr1.googlevideo.com/videoplayback?c=ANDROID',
      sizeBytes: payload.length,
    );
    final proxyUri = await proxy.registerAndGetUri(
      info,
      headers: {
        'User-Agent': PlayerClient.android.userAgent,
        'Origin': 'https://music.youtube.com', // Must be stripped for ANDROID
      },
      profileId: 'ANDROID',
    );

    final client = http.Client();
    try {
      final fullResp = await client.get(proxyUri);
      expect(fullResp.statusCode, equals(200));
      expect(fullResp.headers['accept-ranges'], equals('bytes'));
      expect(fullResp.bodyBytes, equals(payload));
      expect(upstreamHeaders['Range'], equals('bytes=0-63'));
      expect(upstreamHeaders.containsKey('Origin'), isFalse);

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

  test('LocalStreamProxy chunks ANDROID_VR upstream requests at 512 KiB boundary',
      () async {
    const totalBytes = 1200 * 1024;
    final payload = Uint8List.fromList(
      List.generate(totalBytes, (i) => i % 251),
    );
    final requestedRanges = <String>[];

    final proxy = LocalStreamProxy(
      yt: YoutubeExplode(),
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        final range = request.headers['Range'] ?? '';
        requestedRanges.add(range);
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
      videoId: 'vrChunkTrack',
      url: 'https://rr1.googlevideo.com/videoplayback?c=ANDROID_VR',
      sizeBytes: payload.length,
    );
    final proxyUri = await proxy.registerAndGetUri(info, profileId: 'ANDROID_VR');

    final client = http.Client();
    try {
      final resp = await client.get(proxyUri);
      expect(resp.statusCode, equals(200));
      expect(resp.bodyBytes, equals(payload));
      expect(requestedRanges.length, equals(3));
      expect(requestedRanges[0], equals('bytes=0-${512 * 1024 - 1}'));
      expect(
        requestedRanges[1],
        equals('bytes=${512 * 1024}-${1024 * 1024 - 1}'),
      );
      expect(
        requestedRanges[2],
        equals('bytes=${1024 * 1024}-${totalBytes - 1}'),
      );
    } finally {
      client.close();
      await proxy.dispose();
    }
  });

  test('LocalStreamProxy reports 403 refusal, refreshes stream, and preserves range',
      () async {
    final payload = Uint8List.fromList(List.generate(48, (i) => i + 10));
    var refreshedCalled = false;
    int? refusedCode;
    String? refusedProfile;
    Uri? retriedUri;
    String? retriedRange;

    final proxy = LocalStreamProxy(
      yt: YoutubeExplode(),
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        if (request.url.queryParameters['token'] == 'stale') {
          return http.StreamedResponse(const Stream.empty(), 403);
        }
        retriedUri = request.url;
        retriedRange = request.headers['Range'];
        final parts = (retriedRange ?? 'bytes=0-47')
            .replaceFirst('bytes=', '')
            .split('-');
        final start = int.parse(parts[0]);
        final end = int.parse(parts[1]);
        final slice = payload.sublist(start, end + 1);
        return http.StreamedResponse(
          Stream.value(slice),
          206,
          contentLength: slice.length,
        );
      }),
      onPlaybackRefused: (url, code, profileId) {
        refusedCode = code;
        refusedProfile = profileId;
      },
      refreshStreamWithHeaders: (videoId, preferredTag) async {
        refreshedCalled = true;
        return (
          info: _fakeStream(
            videoId: videoId,
            url: 'https://rr1.googlevideo.com/videoplayback?c=IOS&token=fresh',
            sizeBytes: payload.length,
          ),
          headers: {'User-Agent': PlayerClient.ios.userAgent},
          profileId: 'IOS',
        );
      },
    );

    final stale = _fakeStream(
      videoId: 'AIhWq-jq14o',
      url: 'https://rr1.googlevideo.com/videoplayback?c=ANDROID&token=stale',
      sizeBytes: payload.length,
    );
    final proxyUri = await proxy.registerAndGetUri(stale, profileId: 'ANDROID');

    final client = http.Client();
    try {
      final resp = await client.get(
        proxyUri,
        headers: {'Range': 'bytes=5-19'},
      );
      expect(refusedCode, equals(403));
      expect(refusedProfile, equals('ANDROID'));
      expect(refreshedCalled, isTrue);
      expect(retriedUri?.queryParameters['c'], equals('IOS'));
      expect(retriedRange, equals('bytes=5-19'));
      expect(resp.statusCode, equals(206));
      expect(resp.headers['content-range'], equals('bytes 5-19/48'));
      expect(resp.bodyBytes, equals(payload.sublist(5, 20)));
    } finally {
      client.close();
      await proxy.dispose();
    }
  });

  test('LocalStreamProxy rejects requests missing valid per-session token',
      () async {
    final payload = Uint8List.fromList(List.generate(32, (i) => i));
    final proxy = LocalStreamProxy(
      yt: YoutubeExplode(),
      clientFactory: () => MockClient.streaming((request, bodyStream) async {
        return http.StreamedResponse(
          Stream.value(payload),
          206,
          contentLength: payload.length,
        );
      }),
    );

    final info = _fakeStream(
      videoId: 'tokenTest123',
      url: 'https://rr1.googlevideo.com/videoplayback?c=ANDROID',
      sizeBytes: payload.length,
    );
    final validUri = await proxy.registerAndGetUri(info);

    final client = http.Client();
    try {
      final legacyResp = await client.get(
        Uri.parse('http://127.0.0.1:${validUri.port}/stream/tokenTest123'),
      );
      expect(legacyResp.statusCode, equals(404));

      final wrongTokenResp = await client.get(
        Uri.parse(
          'http://127.0.0.1:${validUri.port}/proxy/wrongtoken/stream/tokenTest123',
        ),
      );
      expect(wrongTokenResp.statusCode, equals(404));

      final okResp = await client.get(validUri);
      expect(okResp.statusCode, equals(200));
      expect(okResp.bodyBytes, equals(payload));
    } finally {
      client.close();
      await proxy.dispose();
    }
  });

  test('LocalStreamProxy reuses sharedClient without closing it across chunks',
      () async {
    const totalBytes = 1200 * 1024;
    final payload = Uint8List.fromList(
      List.generate(totalBytes, (i) => i % 241),
    );
    var closeCount = 0;
    final shared = _TrackingMockClient((request, _) async {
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
    }, onClose: () => closeCount++);

    final proxy = LocalStreamProxy(
      yt: YoutubeExplode(),
      sharedClient: shared,
    );
    final info = _fakeStream(
      videoId: 'sharedPool1',
      url: 'https://rr1.googlevideo.com/videoplayback?c=ANDROID_VR',
      sizeBytes: payload.length,
    );
    final proxyUri = await proxy.registerAndGetUri(info, profileId: 'ANDROID_VR');

    final client = http.Client();
    try {
      final resp = await client.get(proxyUri);
      expect(resp.statusCode, equals(200));
      expect(resp.bodyBytes, equals(payload));
      expect(closeCount, equals(0));
    } finally {
      client.close();
      await proxy.dispose();
      shared.close();
    }
  });
}

class _TrackingMockClient extends MockClient {
  _TrackingMockClient(
    super.fn, {
    required this.onClose,
  }) : super.streaming();

  final void Function() onClose;

  @override
  void close() {
    onClose();
    super.close();
  }
}
