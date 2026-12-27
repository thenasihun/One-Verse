import 'dart:async';

import 'package:dio/dio.dart' show Options;
import 'package:flutter/foundation.dart';

import '../data/api.dart';
import '../data/audio_choices.dart';
import '../data/cache_store.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import 'settings.dart';

/// The admin panel's choice of recordings, `board/audio` (see [AudioChoices]).
///
/// It is read each time the notice board is ([NoticeBoard]'s `alongside`), so
/// on the schedule of `board/live` and never more often: each read counts
/// against the free quota. The last answer is kept on the phone and is what
/// the app goes by from the start, before any request.
class AudioBoard {
  /// [get] gives the document at an address, null when there is none (404),
  /// and throws when there is no answer.
  AudioBoard({Future<Object?> Function(String url)? get}) : _get = get ?? _document;

  static AudioBoard instance = AudioBoard();

  static const _key = 'board_audio'; // in CacheStore

  final Future<Object?> Function(String url) _get;
  Future<void>? _looking;

  /// After the choices changed: saved copies and the chosen reciter follow
  /// them (set in main.dart).
  void Function()? onChange;

  /// What the person is told once, as a toast: their reciter gave way.
  final told = ValueNotifier<String?>(null);

  /// One attempt, as the notice board's: the next opening is the second.
  static Future<Object?> _document(String url) async {
    final r = await Api.instance.dio.get<Object?>(
      url,
      options: Options(receiveTimeout: Api.jsonTimeout, validateStatus: (s) => s == 200 || s == 404),
    );
    return r.statusCode == 200 ? r.data : null;
  }

  /// The answer kept on the phone. Before the saved copies are looked at.
  Future<void> load() async {
    try {
      final kept = await CacheStore.instance.read(_key);
      if (kept != null) _use(kept.data);
    } catch (e) {
      debugPrint('Audio board: $e');
    }
  }

  /// Asks for the document. Without an answer everything stays as it was.
  Future<void> look() => _looking ??= _look().whenComplete(() => _looking = null);

  Future<void> _look() async {
    try {
      final document = await _get(AudioChoices.url);
      // Something else on the way may have answered, such as a hotel's Wi-Fi.
      if (document != null && !(document is Map && document['name'] is String)) throw const FormatException('Not a Firestore document');
      await CacheStore.instance.write(_key, document);
      _use(document);
    } catch (e) {
      debugPrint('Audio board: $e');
    }
  }

  /// Only the catalog's reciters can be hidden, and never all of them.
  void _use(Object? document) {
    var next = AudioChoices.fromFirestore(document);
    final hidden = next.hidden.intersection({for (final r in reciters) r.id});
    if (hidden.length != next.hidden.length || hidden.length == reciters.length) {
      next = AudioChoices(hidden: hidden.length == reciters.length ? const {} : hidden, uses: next.uses);
    }
    if (next == AudioChoices.current) return;
    AudioChoices.current = next;
    onChange?.call();
  }

  /// The reciters the app offers.
  static List<Reciter> get shown => [for (final r in reciters) if (!r.hidden) r];

  /// Who recites when the chosen reciter is hidden: the app's first reciter,
  /// or the first one shown.
  static Reciter get stand => shown.first;

  /// A hidden reciter that was chosen gives way to [stand], and the person
  /// is told once. A recitation already playing goes on (main.dart).
  void keepShown(Settings settings) {
    final was = settings.reciter;
    if (!was.hidden) return;
    final to = stand;
    settings.update((s) => s.reciterId = to.id);
    told.value = '${was.name} is not available for now. ${to.name} recites instead.';
  }
}
