import 'dart:async';

import 'package:dio/dio.dart' show Options;
import 'package:flutter/foundation.dart';

import '../data/api.dart';
import '../data/cache_store.dart';
import '../data/recommend.dart';
import 'notice_board.dart';

/// Home's suggestions as the admin panel left them: the app's own lists, with
/// those of `board/home` in their place where they are right. See
/// [HomeLists.withBoard] for what is read.
///
/// board/home is asked for on the schedule of board/live, never more often:
/// each look is a read of the free daily quota. The last answer is kept on the
/// phone, so the lists stay the same without internet.
class HomePicks extends ChangeNotifier {
  /// [get] gives the document at an address, null when there is none (404),
  /// and throws when there is no answer. [every] is how long board/live says
  /// to wait between looks.
  HomePicks({DateTime Function()? now, Future<Object?> Function(String url)? get, Future<Duration> Function()? every})
      : _now = now ?? DateTime.now,
        _get = get ?? _document,
        _every = every ?? (() => NoticeBoard.instance.every());

  static HomePicks instance = HomePicks();

  /// Works without a key or a sign-in: the rules let anyone read this one.
  static const url = 'https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/board/home';
  static const _key = 'board_home'; // in CacheStore

  /// After a failure, not sooner than this.
  static const _retry = Duration(minutes: 1);

  final DateTime Function() _now;
  final Future<Object?> Function(String url) _get;
  final Future<Duration> Function() _every;

  /// From the last answer; null until there is one.
  HomeLists? _lists;
  DateTime? _answeredAt, _triedAt;
  Future<void>? _loading, _looking;

  /// What Home picks from now.
  HomeLists get lists => _lists ?? HomeLists.builtIn;

  /// One attempt: the next opening is the second.
  static Future<Object?> _document(String url) async {
    final r = await Api.instance.dio.get<Object?>(
      url,
      options: Options(receiveTimeout: Api.jsonTimeout, validateStatus: (s) => s == 200 || s == 404),
    );
    return r.statusCode == 200 ? r.data : null;
  }

  /// The app's own lists, and the answer kept on the phone. Before the first
  /// screen, so Home never shows the app's own first and then others.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (HomeLists.builtIn.picks.isEmpty) await _safely(HomeLists.load);
    await _safely(() async {
      final kept = await CacheStore.instance.read(_key);
      if (kept == null) return;
      _lists = HomeLists.builtIn.withBoard(kept.data);
      _answeredAt = kept.fetchedAt;
    });
  }

  /// Looks for news when it is time to: when the app opens and when it comes
  /// to the front, next to the notice board. Done when the answer is here.
  Future<void> check() async {
    await load();
    final every = await _every();
    if (_looking == null && _passed(_answeredAt, every) && _passed(_triedAt, _retry)) {
      _looking = _look().whenComplete(() => _looking = null);
    }
    await _looking;
  }

  /// Asks for board/home. Without an answer everything stays as it was.
  Future<void> _look() async {
    _triedAt = _now();
    try {
      final document = await _get(url);
      // Something else on the way may have answered, such as a hotel's Wi-Fi.
      if (document != null && !(document is Map && document['name'] is String)) throw const FormatException('Not a Firestore document');
      final at = _answeredAt = _now();
      _lists = HomeLists.builtIn.withBoard(document);
      notifyListeners();
      unawaited(_safely(() => CacheStore.instance.write(_key, document, fetchedAt: at)));
    } catch (e) {
      debugPrint('Home picks: $e');
    }
  }

  /// A clock that went backwards counts as passed.
  bool _passed(DateTime? since, Duration time) {
    if (since == null) return true;
    final d = _now().difference(since);
    return d.isNegative || d >= time;
  }

  /// No suggestion is worth an error: storage may be full, the asset odd.
  static Future<void> _safely(Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      debugPrint('Home picks: $e');
    }
  }
}
