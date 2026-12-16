import 'package:dio/dio.dart';

/// HTTP clients for YouTube Music InnerTube API and general media/lyrics requests.
class DioClient {
  DioClient._();

  static const String innerTubeBaseUrl = 'https://music.youtube.com/youtubei/v1';

  static const Map<String, dynamic> innerTubeContext = {
    'client': {
      'clientName': 'WEB_REMIX',
      'clientVersion': '1.20260707.12.00',
      'hl': 'en',
      'gl': 'US',
      'platform': 'DESKTOP',
    },
  };

  static Map<String, dynamic> buildInnerTubeContext({
    String hl = 'en',
    String gl = 'US',
    String? visitorData,
  }) {
    return <String, dynamic>{
      'client': <String, dynamic>{
        'clientName': 'WEB_REMIX',
        'clientVersion': '1.20260707.12.00',
        'hl': hl,
        'gl': gl,
        'platform': 'DESKTOP',
        if (visitorData != null && visitorData.isNotEmpty)
          'visitorData': visitorData,
      },
    };
  }

  static Dio createInnerTubeDio({
    Map<String, String> Function()? authHeadersBuilder,
    String Function()? visitorDataGetter,
    void Function(String visitorData)? onVisitorData,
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
          'X-YouTube-Client-Version': '1.20260707.12.00',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36',
        },
      ),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final authHeaders = authHeadersBuilder?.call() ?? const {};
          if (authHeaders.isNotEmpty) {
            options.headers.addAll(authHeaders);
          }
          final visitor = visitorDataGetter?.call() ?? '';
          if (visitor.isNotEmpty) {
            options.headers['X-Goog-Visitor-Id'] = visitor;
          }
          handler.next(options);
        },
        onResponse: (response, handler) {
          final data = response.data;
          if (data is Map<String, dynamic> && onVisitorData != null) {
            final ctx = data['responseContext'];
            if (ctx is Map<String, dynamic>) {
              final visitor = ctx['visitorData'];
              if (visitor is String && visitor.isNotEmpty) {
                onVisitorData(visitor);
              }
            }
          }
          handler.next(response);
        },
      ),
    );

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
