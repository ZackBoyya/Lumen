import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lumen/core/models/track.dart';
import 'package:lumen/data/innertube/stream_resolver.dart';
import 'package:lumen/data/innertube/webview_js_bridge.dart';

class _FakeBotGuardBridge implements BotGuardBridge {
  static const String _poToken = 'fake_real_po_token_86_bytes';
  static const String _sessionPoToken = 'fake_session_po_token_visitor';
  int mintCalls = 0;
  int sessionMintCalls = 0;
  int solveCalls = 0;

  @override
  Future<String?> getUserAgent() async =>
      'Mozilla/5.0 (Linux; Android 14; Pixel 8; wv) Chrome/141.0.0.0 Mobile Safari/537.36';

  @override
  Future<String?> mintPoToken(String videoId) async {
    mintCalls++;
    return _poToken;
  }

  @override
  Future<String?> mintSessionPoToken(String visitorData) async {
    sessionMintCalls++;
    return _sessionPoToken;
  }

  @override
  Future<({String? sig, String? n})> solvePlayerChallenges({
    required String playerUrl,
    String? encryptedSig,
    String? nParam,
  }) async {
    solveCalls++;
    return (
      sig: encryptedSig == null ? null : 'decoded_$encryptedSig',
      n: nParam == null ? null : 'decoded_$nParam',
    );
  }

  @override
  Future<int?> resolvePlayerSts(String playerUrl) async => null;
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

  test(
      'StreamResolver sends dual PoTokens, probes past 1 MiB, and registers local proxy',
      () async {
    const videoId = '_Wj_dAYb_eo';
    const contentLength = 3770363;
    Map<String, dynamic>? capturedPlayerBody;
    String? probedRangeHeader;
    Uri? probedUri;

    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final url = options.uri.toString();
          if (url.startsWith('https://www.youtube.com/watch')) {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data:
                    '{"STS":20788,"visitorData":"CgtfUXh2","jsUrl":"\\/s\\/player\\/05692067\\/player_es6.vflset\\/en_US\\/base.js"}',
              ),
            );
            return;
          }
          if (url.startsWith('https://music.youtube.com/youtubei/v1/player')) {
            capturedPlayerBody =
                Map<String, dynamic>.from(options.data as Map);
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'playabilityStatus': {'status': 'OK'},
                  'streamingData': {
                    'adaptiveFormats': [
                      {
                        'itag': 140,
                        'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                        'bitrate': 130000,
                        'contentLength': '3000000',
                        'url':
                            'https://rr1.googlevideo.com/videoplayback?itag=140&c=WEB_REMIX&n=rawN140',
                      },
                      {
                        'itag': 251,
                        'mimeType': 'audio/webm; codecs="opus"',
                        'bitrate': 146570,
                        'contentLength': '$contentLength',
                        'signatureCipher':
                            's=encSigXYZ&sp=sig&url=${Uri.encodeComponent('https://rr1.googlevideo.com/videoplayback?itag=251&c=WEB_REMIX&n=rawN251')}',
                      },
                    ],
                  },
                },
              ),
            );
            return;
          }
          handler.reject(DioException(requestOptions: options));
        },
      ),
    );

    final bridge = _FakeBotGuardBridge();
    final resolver = StreamResolver(
      bridge: bridge,
      dio: dio,
      cookieBuilder: () => 'SAPISID=test_sapi; PREF=hl=en',
      httpClientFactory: () => MockClient.streaming((request, bodyStream) async {
        probedUri = request.url;
        probedRangeHeader = request.headers['Range'];
        return http.StreamedResponse(
          Stream.value(Uint8List(16 * 1024)),
          206,
          contentLength: 16 * 1024,
          headers: const {'content-type': 'audio/webm'},
        );
      }),
    );
    addTearDown(resolver.dispose);

    const track = Track(
      id: videoId,
      title: 'Nona Kaka Sayang',
      artist: 'Maman Fvndy',
      album: 'Single',
      duration: Duration(minutes: 3, seconds: 49),
    );

    final resolved = await resolver.resolveTrackStream(track, preferOpus: true);
    expect(resolved, isNotNull);
    expect(resolved!.audioUrl, startsWith('http://127.0.0.1:'));
    expect(resolved.audioUrl, endsWith('/stream/$videoId'));
    expect(resolved.codec, equals('Opus'));
    expect(resolved.streamSizeBytes, equals(contentLength));
    expect(resolved.streamSource, contains('WebPO'));
    expect(bridge.mintCalls, equals(1));
    expect(bridge.sessionMintCalls, equals(1));
    expect(bridge.solveCalls, equals(1));
    expect(probedUri?.queryParameters['pot'], equals(_FakeBotGuardBridge._poToken));
    expect(probedRangeHeader, equals('bytes=1048576-2097151'));
    expect(
      jsonEncode(capturedPlayerBody),
      contains('"signatureTimestamp":20788'),
    );
    expect(
      jsonEncode(capturedPlayerBody),
      contains('"poToken":"${_FakeBotGuardBridge._sessionPoToken}"'),
    );
  });

  test(
      'StreamResolver falls back to ANDROID_VR when WEB_REMIX fails 1 MiB probe with 403',
      () async {
    const videoId = 'fallbackTrack1';
    final seenClients = <String>[];

    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final url = options.uri.toString();
          if (url.startsWith('https://www.youtube.com/watch')) {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data:
                    '{"STS":20788,"visitorData":"CgtfUXh2","jsUrl":"\\/s\\/player\\/05692067\\/player_es6.vflset\\/en_US\\/base.js"}',
              ),
            );
            return;
          }
          if (url.contains('/youtubei/v1/player')) {
            final body = Map<String, dynamic>.from(options.data as Map);
            final client =
                Map<String, dynamic>.from(body['context']['client'] as Map);
            final clientName = client['clientName'] as String;
            seenClients.add(clientName);

            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'playabilityStatus': {'status': 'OK'},
                  'streamingData': {
                    'adaptiveFormats': [
                      {
                        'itag': 251,
                        'mimeType': 'audio/webm; codecs="opus"',
                        'bitrate': 140000,
                        'contentLength': '2500000',
                        'url':
                            'https://rr1.googlevideo.com/videoplayback?itag=251&c=$clientName',
                      },
                    ],
                  },
                },
              ),
            );
            return;
          }
          handler.reject(DioException(requestOptions: options));
        },
      ),
    );

    final bridge = _FakeBotGuardBridge();
    final resolver = StreamResolver(
      bridge: bridge,
      dio: dio,
      httpClientFactory: () => MockClient.streaming((request, bodyStream) async {
        final client = request.url.queryParameters['c'];
        if (client == 'WEB_REMIX') {
          return http.StreamedResponse(const Stream.empty(), 403);
        }
        return http.StreamedResponse(
          Stream.value(Uint8List(16 * 1024)),
          206,
          contentLength: 16 * 1024,
          headers: const {'content-type': 'audio/webm'},
        );
      }),
    );
    addTearDown(resolver.dispose);

    const track = Track(
      id: videoId,
      title: 'Fallback Song',
      artist: 'Artist',
    );

    final resolved = await resolver.resolveTrackStream(track);
    expect(resolved, isNotNull);
    expect(seenClients, equals(['WEB_REMIX', 'ANDROID_VR']));
    expect(resolved!.streamSource, contains('ANDROID_VR'));
  });
}
