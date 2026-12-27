import 'dart:async';

import 'package:dio/dio.dart' show Options;
import 'package:flutter/foundation.dart';

import '../data/api.dart';
import '../data/board.dart';
import '../data/cache_store.dart';

/// One of the panel's documents that board/live keeps a stamp of: board/home
/// and board/catalog. The panel sets the stamp in board/live in the same step
/// as it publishes the document, so a look of the app is one read, of
/// board/live, unless something changed. [follow] reads the document:
///
/// - when board/live's stamp for it is not the one it was last read with;
/// - when it was never read on this phone;
/// - without a stamp for it (board/live without `stamps`, as an older panel
///   writes it, or with an odd one), at most once in [unstamped].
///
/// Without an answer, what was there stays, and the next look tries again.
/// The last answer is kept on the phone with its stamp, so this holds across
/// starts of the app.
class StampedDocument {
  /// [get] gives the document at an address, null when there is none (404),
  /// and throws when there is no answer.
  StampedDocument({
    required this.stamp,
    required this.url,
    required this.key,
    required this.use,
    required this.label,
    DateTime Function()? now,
    Future<Object?> Function(String url)? get,
  })  : _now = now ?? DateTime.now,
        _get = get ?? _document;

  /// Its name in board/live's `stamps`.
  final String stamp;
  final String url;

  /// Where the last answer is kept, in CacheStore.
  final String key;

  /// Takes each answer, the one kept on the phone and each new one: the
  /// document, or null when there is none (404).
  final void Function(Object? document) use;

  /// For the log.
  final String label;

  /// How often it is read when board/live has no stamp for it.
  static const unstamped = Duration(hours: 6);

  final DateTime Function() _now;
  final Future<Object?> Function(String url) _get;

  /// Whether there is an answer, kept or new; its stamp (null: there was
  /// none) and when it came.
  bool _had = false;
  int? _stamp;
  DateTime? _readAt;
  Future<void>? _loading, _reading;

  /// One attempt, as the notice board's: the next look is the second.
  static Future<Object?> _document(String url) async {
    final r = await Api.instance.dio.get<Object?>(
      url,
      options: Options(receiveTimeout: Api.jsonTimeout, validateStatus: (s) => s == 200 || s == 404),
    );
    return r.statusCode == 200 ? r.data : null;
  }

  /// The answer kept on the phone, once.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final kept = await CacheStore.instance.read(key);
      if (kept == null) return;
      final data = kept.data;
      // A version before the stamps kept the document alone.
      final withStamp = data is Map && data.containsKey('document') && !data.containsKey('name');
      use(withStamp ? data['document'] : data);
      _had = true;
      _stamp = withStamp && data['stamp'] is int ? data['stamp'] as int : null;
      _readAt = kept.fetchedAt;
    } catch (e) {
      debugPrint('$label: $e');
    }
  }

  /// Whether [follow] would read it now, after this answer of board/live.
  bool due(Board board) {
    final stamp = board.stamps[this.stamp];
    if (!_had) return true;
    return stamp == null ? _passed(_readAt, unstamped) : stamp != _stamp;
  }

  /// After each answer of board/live: reads the document if [due]. Done when
  /// the answer is here.
  Future<void> follow(Board board) async {
    await load();
    if (_reading case final reading?) return reading;
    if (!due(board)) return;
    await (_reading = _read(board.stamps[stamp]).whenComplete(() => _reading = null));
  }

  /// Without an answer everything stays as it was.
  Future<void> _read(int? stamp) async {
    try {
      final document = await _get(url);
      // Something else on the way may have answered, such as a hotel's Wi-Fi.
      if (document != null && !(document is Map && document['name'] is String)) throw const FormatException('Not a Firestore document');
      use(document);
      final at = _readAt = _now();
      _had = true;
      _stamp = stamp;
      try {
        await CacheStore.instance.write(key, {'stamp': stamp, 'document': document}, fetchedAt: at);
      } catch (e) {
        debugPrint('$label: $e'); // storage may be full: it is read again at the next start
      }
    } catch (e) {
      debugPrint('$label: $e');
    }
  }

  /// A clock that went backwards counts as passed.
  bool _passed(DateTime? since, Duration time) {
    if (since == null) return true;
    final d = _now().difference(since);
    return d.isNegative || d >= time;
  }
}
