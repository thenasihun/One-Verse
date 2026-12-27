import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Endpoints. All public, no keys.
class Endpoints {
  static const alquran = 'https://api.alquran.cloud/v1';
  static const quranCom = 'https://api.quran.com/api/v4';
  static const qdc = 'https://api.qurancdn.com/api/qdc';
  static const wordAudio = 'https://audio.qurancdn.com/';
  static const quranHub = 'https://api.quranhub.com/v1';
  static const baklarrrr = 'https://baklarrrr.github.io/quran-timings';
  static const mp3quranTiming = 'https://www.mp3quran.net/api/v3/ayat_timing';
  static const luhaidan = 'https://its3li.github.io/quran-word-timings/data/muhammad-al-luhaidan/quran-com';

  /// Our own data site (tool/qul/site.mjs): word timings checked against the
  /// recordings, among other things.
  static const data = 'https://nasihun-one-verse-data.web.app';
}

class NetworkException implements Exception {
  final String message;
  final bool offline;

  /// The server's HTTP status, when it answered at all.
  final int? status;
  const NetworkException(this.message, {this.offline = false, this.status});

  /// The server answered that the thing does not exist (a 4xx other than
  /// 408 and 429). A timeout, a 5xx or no answer is not "missing".
  bool get missing => status != null && status! >= 400 && status! < 500 && status != 408 && status != 429;

  @override
  String toString() => message;
}

/// Thin Dio wrapper with a real User-Agent (some CDNs block default ones),
/// timeouts and one retry for flaky mobile networks.
class Api {
  Api._();
  static final Api instance = Api._();

  /// The connect limit also covers the address lookup. Some Wi-Fi networks
  /// make Android wait 30 s for its private DNS before it falls back to
  /// plain DNS, so a shorter limit fails the first request every time.
  final Dio dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 35),
    receiveTimeout: const Duration(seconds: 40),
    headers: kIsWeb ? null : {'User-Agent': 'OneVerse/2.0 (Flutter)'},
    responseType: ResponseType.json,
  ));

  /// JSON requests wait 15 s for the answer once connected, two attempts
  /// (downloads keep the longer receive limit of [dio]). A server that
  /// cannot be reached at all is reported after about a minute.
  static const jsonTimeout = Duration(seconds: 15);
  static const jsonAttempts = 2;

  Future<dynamic> getJson(String url, {Map<String, dynamic>? query}) async {
    DioException? last;
    int? status;
    for (var attempt = 0; attempt < jsonAttempts; attempt++) {
      try {
        final r = await dio.get(url,
            queryParameters: query, options: Options(receiveTimeout: jsonTimeout));
        if (r.statusCode == 200) return r.data;
        status = r.statusCode;
        break;
      } on DioException catch (e) {
        last = e;
        status = e.response?.statusCode;
        if (NetworkException(' ', status: status).missing) break;
        if (attempt + 1 < jsonAttempts) await Future.delayed(const Duration(milliseconds: 600));
      }
    }
    final offline = status == null && _isOffline(last);
    throw NetworkException(
      offline ? 'No internet connection' : status != null ? 'Server answered $status' : 'Could not reach the server',
      offline: offline,
      status: status,
    );
  }

  static bool _isOffline(DioException? e) =>
      e != null &&
      (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          (e.type == DioExceptionType.unknown && e.error != null));
}
