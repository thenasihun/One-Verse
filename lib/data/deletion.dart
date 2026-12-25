import 'package:dio/dio.dart' show DioException, Options;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// "Delete my data": puts the codes of this install on our list of deletion
/// requests, in Firestore, with a plain request and without a sign-in. The
/// admin panel (admin/public/pages/deletion.js) asks Google from there.
///
/// A request is an empty document with the code as its name; the server adds
/// the time. Nothing else is sent, and nobody but us can read the list.
/// firestore.rules checks the same shape.
abstract final class Deletion {
  static const _database = 'projects/nasihun-one-verse/databases/(default)/documents';
  static const url = 'https://firestore.googleapis.com/v1/$_database:commit';

  /// In SharedPreferences: the codes we have a request for.
  static const _askedKey = 'stats_codes_asked';

  /// Google's code for an install on Android.
  static bool isCode(String s) => RegExp(r'^[0-9a-f]{32}$').hasMatch(s);

  /// Asks for each of [codes], and returns those we did not get: they have to
  /// reach us another way.
  ///
  /// One request for each, because one that is there already would take the
  /// others down with it.
  static Future<List<String>> ask(Iterable<String> codes) async {
    final prefs = await SharedPreferences.getInstance();
    final asked = [...?prefs.getStringList(_askedKey)], left = <String>[];
    var answers = true;
    for (final code in codes) {
      if (asked.contains(code)) continue;
      if (answers && isCode(code)) {
        final status = await _send(code);
        // 409: it is on the list. The rules may answer 403 to that as well, but
        // also to a request that is really refused, so 403 is not taken for a
        // yes: the codes that got through are remembered instead.
        if (status == 200 || status == 409) {
          await prefs.setStringList(_askedKey, asked..add(code));
          continue;
        }
        answers = status != null; // the next one would wait in vain too
      }
      left.add(code);
    }
    return left;
  }

  /// The HTTP status, or null when there was no answer.
  static Future<int?> _send(String code) async {
    try {
      final r = await Api.instance.dio.post<Object?>(
        url,
        data: {
          'writes': [
            {
              'update': {'name': '$_database/deletions/$code', 'fields': <String, Object?>{}},
              'currentDocument': {'exists': false},
              'updateTransforms': [
                {'fieldPath': 'at', 'setToServerValue': 'REQUEST_TIME'},
              ],
            },
          ],
        },
        options: Options(sendTimeout: Api.jsonTimeout, receiveTimeout: Api.jsonTimeout, validateStatus: (_) => true),
      );
      return r.statusCode;
    } on DioException {
      return null;
    }
  }
}
