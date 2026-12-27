import 'dart:async';

import 'package:dio/dio.dart' show Options;
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api.dart';
import '../data/board.dart';
import '../data/cache_store.dart';
import '../data/network.dart';
import 'analytics.dart';
import 'catalog_board.dart';

/// The notice on Home, from the admin panel. See [Board] for what is read.
///
/// The last answer is kept on the phone, so a notice also comes and goes at
/// its hours without internet.
class NoticeBoard extends ChangeNotifier {
  /// [get] gives the document at an address, null when there is none (404),
  /// and throws when there is no answer.
  /// [alongside] is read each time the board is, so on its schedule.
  NoticeBoard({DateTime Function()? now, Future<Object?> Function(String url)? get, Future<String> Function()? version, this.alongside})
      : _now = now ?? DateTime.now,
        _get = get ?? _document,
        _appVersion = version ?? _installed;

  static NoticeBoard instance = NoticeBoard(alongside: () => CatalogBoard.instance.look());

  /// The panel's other document that the app reads: board/catalog.
  final Future<void> Function()? alongside;

  static const _boardKey = 'board', _pictureKey = 'board_picture'; // in CacheStore
  static const _closedKey = 'notice_closed', _countedKey = 'notice_counted'; // in SharedPreferences

  /// How long the stored notice waits for news, and a notice for its picture.
  static const answerWait = Duration(seconds: 3), pictureWait = Duration(seconds: 5);

  /// After a failure, not sooner than this.
  static const _retry = Duration(minutes: 1);

  final DateTime Function() _now;
  final Future<Object?> Function(String url) _get;
  final Future<String> Function() _appVersion;

  /// The last answer. [_answeredAt] outlives the app, [_triedAt] does not.
  Board? _board;
  DateTime? _answeredAt, _triedAt;

  String _version = '';
  List<String> _closed = [], _counted = [];

  Notice? _showing;
  Uint8List? _picture;

  /// What came of the last picture: no bytes when it failed or is late.
  ({String id, Uint8List? bytes})? _got;
  String? _fetching;
  DateTime? _fetchedAt;

  Future<void>? _loading, _looking;

  /// News is awaited, so a stored notice does not come up yet.
  bool _holding = false;

  /// For the next hour on which the notice comes or goes.
  Timer? _timer;
  final _gone = Completer<void>();

  /// The notice to show now; null when there is none, it is over, it was
  /// closed, or it is for other versions. Set only once its picture is here
  /// (or cannot be had), so the card never jumps.
  Notice? get showing => _showing;

  /// Its picture, ready to draw; null without one.
  Uint8List? get picture => _picture;

  /// Versions of the app older than this need the update badly, as last heard.
  /// Empty: none, or not known. Known once [check] is done.
  String get importantBelow => _board?.importantBelow ?? '';

  static Future<String> _installed() async => (await PackageInfo.fromPlatform()).version;

  /// One attempt: the next opening is the second.
  static Future<Object?> _document(String url) async {
    final r = await Api.instance.dio.get<Object?>(
      url,
      options: Options(receiveTimeout: Api.jsonTimeout, validateStatus: (s) => s == 200 || s == 404),
    );
    return r.statusCode == 200 ? r.data : null;
  }

  /// Looks for news when it is time to. Runs when the app opens and when it
  /// comes to the front. Done when the answer is here, or is taking too long.
  Future<void> check() async {
    await (_loading ??= _load());
    if (_gone.isCompleted) return;
    if (_looking == null && _passed(_answeredAt, _board?.every ?? Board.minEvery) && _passed(_triedAt, _retry)) {
      _holding = NetworkStatus.instance.online; // offline there is nothing to wait for
      _looking = _look().whenComplete(() => _looking = null);
    }
    _refresh(front: true);
    final looking = _looking;
    if (looking == null) return;
    await _atMost(looking, answerWait);
    _holding = false;
    _refresh();
  }

  /// The card is in front of the person. Counted once for each notice, and
  /// only while statistics are on: they start after the first frame.
  void seen() {
    final id = _showing?.id;
    if (id == null || _counted.contains(id)) return;
    unawaited(Analytics.instance.ready.then((_) {
      if (!Analytics.instance.on || _counted.contains(id)) return;
      _count('shown', id);
      unawaited(_remember(_countedKey, _counted, id));
    }));
  }

  /// Its button was tapped.
  void tapped() {
    final id = _showing?.id;
    if (id != null) _count('tap', id);
  }

  /// Closed: this notice does not come back.
  Future<void> close() async {
    final id = _showing?.id;
    if (id == null) return;
    _count('closed', id);
    final saved = _remember(_closedKey, _closed, id);
    _refresh();
    await saved;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _gone.complete();
    super.dispose();
  }

  // ------------------------------------------------------------------ showing

  bool _fits(Notice n) => n.isFor(_version) && !_closed.contains(n.id) && _now().isBefore(n.until);

  /// Brings [showing] in line with the last answer, the hour and what was
  /// closed. [front]: the app just came to the front. Only then does a card
  /// already on screen get a picture that was late.
  void _refresh({bool front = false}) {
    _timer?.cancel();
    if (_gone.isCompleted) return;
    final n = _board?.notice, now = _now();
    if (n == null || !_fits(n)) return _show(null, null);

    // Not too long: the phone's clock may be changed meanwhile.
    final next = (now.isBefore(n.from) ? n.from : n.until).difference(now);
    _timer = Timer(next < const Duration(hours: 1) ? next : const Duration(hours: 1), _refresh);

    // Also before its first hour: the phone may be offline by then.
    _wantPicture(n.picture, again: front);

    if (now.isBefore(n.from)) return _show(null, null);
    final before = _showing;
    if (before == null && _holding) return;
    if (n.picture.isEmpty || _got?.id == n.picture) {
      final same = before?.id == n.id && before?.picture == n.picture;
      _show(n, same && !front ? _picture : (n.picture.isEmpty ? null : _got?.bytes));
    } else if (before != null && !_fits(before)) {
      _show(null, null); // else the one before stays until the new one is ready
    }
  }

  void _show(Notice? n, Uint8List? picture) {
    if (identical(n, _showing) && identical(picture, _picture)) return;
    _showing = n;
    _picture = picture;
    notifyListeners();
  }

  // ------------------------------------------------------------------ looking

  /// Asks for the board. Without an answer everything stays as it was.
  Future<void> _look() async {
    _triedAt = _now();
    if (alongside case final also?) unawaited(also());
    try {
      final document = await _get(Board.url);
      // Something else on the way may have answered, such as a hotel's Wi-Fi.
      if (document != null && !(document is Map && document['name'] is String)) throw const FormatException('Not a Firestore document');
      _board = Board.fromFirestore(document);
      final at = _answeredAt = _now();
      unawaited(_safely(() => CacheStore.instance.write(_boardKey, document, fetchedAt: at)));
      _refresh();
    } catch (e) {
      debugPrint('Notice: $e');
    }
  }

  void _wantPicture(String id, {required bool again}) {
    if (id.isEmpty || id == _fetching) return;
    final got = _got;
    if (got == null || got.id != id || (got.bytes == null && again && _passed(_fetchedAt, _retry))) unawaited(_fetch(id));
  }

  Future<void> _fetch(String id) async {
    _fetching = id;
    _fetchedAt = _now();
    final work = _pictureOf(id).then((bytes) {
      if (_fetching != id) return; // another notice came meanwhile
      _fetching = null;
      _got = (id: id, bytes: bytes);
    });
    await _atMost(work, pictureWait);
    if (_fetching == id) _got = (id: id, bytes: null);
    _refresh();
  }

  /// From the phone, or else from the panel. Null when it cannot be had.
  Future<Uint8List?> _pictureOf(String id) async {
    Uint8List? bytes;
    await _safely(() async {
      final kept = (await CacheStore.instance.read(_pictureKey))?.data;
      if (kept is Map && kept['id'] == id) bytes = _image(kept['document']);
    });
    if (bytes != null) return bytes;
    await _safely(() async {
      final document = await _get(Board.pictureUrl(id));
      bytes = _image(document);
      // One place for all: a new picture takes that of the old one.
      if (bytes != null && _fetching == id) unawaited(_safely(() => CacheStore.instance.write(_pictureKey, {'id': id, 'document': document})));
    });
    return bytes;
  }

  /// The bytes of a picture document, if they begin like a JPEG or a WebP.
  static Uint8List? _image(Object? document) {
    final d = Board.fields(document)['data'];
    if (d is! Uint8List || d.length < 12) return null;
    final webp = String.fromCharCodes(d, 0, 4) == 'RIFF' && String.fromCharCodes(d, 8, 12) == 'WEBP';
    return webp || (d[0] == 0xFF && d[1] == 0xD8) ? d : null;
  }

  // ------------------------------------------------------------------ helpers

  Future<void> _load() async {
    await _safely(() async => _version = await _appVersion());
    await _safely(() async {
      final kept = await CacheStore.instance.read(_boardKey);
      if (kept == null) return;
      _board = Board.fromFirestore(kept.data);
      _answeredAt = kept.fetchedAt;
    });
    await _safely(() async {
      final prefs = await SharedPreferences.getInstance();
      _closed = [...?prefs.getStringList(_closedKey)];
      _counted = [...?prefs.getStringList(_countedKey)];
    });
  }

  /// Adds to a list of notices kept on the phone: the last 20.
  Future<void> _remember(String key, List<String> ids, String id) {
    ids.add(id);
    if (ids.length > 20) ids.removeAt(0);
    return _safely(() async => (await SharedPreferences.getInstance()).setStringList(key, ids));
  }

  /// A clock that went backwards counts as passed.
  bool _passed(DateTime? since, Duration time) {
    if (since == null) return true;
    final d = _now().difference(since);
    return d.isNegative || d >= time;
  }

  /// Waits for [work] this long at most. It goes on by itself after that.
  Future<void> _atMost(Future<void> work, Duration time) => Future.any([work, _gone.future]).timeout(time, onTimeout: () {});

  /// No notice is worth an error: storage may be full, the internet away.
  static Future<void> _safely(Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      debugPrint('Notice: $e');
    }
  }

  void _count(String step, String id) => Analytics.instance.event('notice_card', {'step': step, 'notice': id});
}
