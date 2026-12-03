import 'package:dio/dio.dart';

/// HTTP clients for YouTube Music InnerTube API and general media/lyrics requests.
class DioClient {
  DioClient._();

  static const String innerTubeBaseUrl = 'https://music.youtube.com/youtubei/v1';

  static const Map<String, dynamic> innerTubeContext = {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20241118.01.00',
      'hl': 'en',
      'gl': 'US',
      'platform': 'DESKTOP',
    },
  };

  static Dio createInnerTubeDio({
    Map<String, String> Function()? authHeadersBuilder,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: innerTubeBaseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 15),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Origin': 'https://music.youtube.com',
          'Referer': 'https://music.youtube.com/',
          'X-YouTube-Client-Name': '67',
          'X-YouTube-Client-Version': '1.20241118.01.00',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        },
      ),
    );

    if (authHeadersBuilder != null) {
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final authHeaders = authHeadersBuilder();
            if (authHeaders.isNotEmpty) {
              options.headers.addAll(authHeaders);
            }
            handler.next(options);
          },
        ),
      );
    }

    return dio;
  }

  static Dio createGeneralDio() {
    return Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 30),
        headers: const {
          'User-Agent': 'Lumen/1.0.0 (Flutter Audio Client)',
        },
      ),
    );
  }
}
