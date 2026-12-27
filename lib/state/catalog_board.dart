import 'dart:async';

import 'package:dio/dio.dart' show Options;
import 'package:flutter/foundation.dart';

import '../data/api.dart';
import '../data/cache_store.dart';
import '../data/catalog.dart';
import '../data/catalog_choices.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/tafsir.dart';
import 'settings.dart';

/// The admin panel's changes to the catalog, `board/catalog` (see
/// [CatalogChoices]): reciters, translation voices, translations and tafseer
/// books it hides, and the recording chosen for a surah.
///
/// It is read each time the notice board is ([NoticeBoard]'s `alongside`), so
/// on the schedule of `board/live` and never more often: each read counts
/// against the free quota. The last answer is kept on the phone and is what
/// the app goes by from the start, before any request.
class CatalogBoard {
  /// [get] gives the document at an address, null when there is none (404),
  /// and throws when there is no answer.
  CatalogBoard({Future<Object?> Function(String url)? get}) : _get = get ?? _document;

  static CatalogBoard instance = CatalogBoard();

  static const _key = 'board_catalog'; // in CacheStore

  final Future<Object?> Function(String url) _get;
  Future<void>? _looking;

  /// After the choices changed: saved copies and the person's choices follow
  /// them (set in main.dart).
  void Function()? onChange;

  /// What the person is told once, as a toast: a choice of theirs gave way.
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
      debugPrint('Catalog board: $e');
    }
  }

  /// Asks for the document. Without an answer everything stays as it was.
  Future<void> look() => _looking ??= _look().whenComplete(() => _looking = null);

  Future<void> _look() async {
    try {
      final document = await _get(CatalogChoices.url);
      // Something else on the way may have answered, such as a hotel's Wi-Fi.
      if (document != null && !(document is Map && document['name'] is String)) throw const FormatException('Not a Firestore document');
      await CacheStore.instance.write(_key, document);
      _use(document);
    } catch (e) {
      debugPrint('Catalog board: $e');
    }
  }

  /// Only what the catalog has can be hidden, and never all of a kind. The
  /// translations come from alquran.cloud, so the app cannot know them all:
  /// the panel keeps one shown, and [keepShown] finds it.
  void _use(Object? document) {
    final read = CatalogChoices.fromFirestore(document);
    Set<T> some<T>(Set<T> hidden, Iterable<T> all) {
      final known = hidden.intersection(all.toSet());
      return known.length == all.length ? const {} : known;
    }

    final next = read.copyWith(
      hiddenReciters: some(read.hiddenReciters, [for (final r in reciters) r.id]),
      hiddenVoices: some(read.hiddenVoices, [for (final v in translationVoices) v.id]),
      hiddenTafsir: some(read.hiddenTafsir, [for (final b in tafsirBooks) b.id]),
    );
    if (next == CatalogChoices.current) return;
    CatalogChoices.current = next;
    onChange?.call();
  }

  /// The reciters the app offers.
  static List<Reciter> get shown => [for (final r in reciters) if (!r.hidden) r];

  /// Who recites when the chosen reciter is hidden: the app's first reciter,
  /// or the first one shown.
  static Reciter get stand => shown.first;

  /// The translation shown when [id] is hidden: the app's own one in the same
  /// language, else Saheeh International, else any one that is shown. Null
  /// when none is.
  static String? translationFor(String id, [Iterable<String> all = const []]) {
    final ours = {...defaultQuickTranslations, for (final t in knownTranslations) t.id};
    return ours.where((t) => languageOf(t) == languageOf(id) && translationShown(t)).firstOrNull ??
        (translationShown('en.sahih') ? 'en.sahih' : null) ??
        {...ours, ...all}.where(translationShown).firstOrNull;
  }

  /// A choice of the person's that the panel hid gives way, and they are told
  /// once: the reciter to [stand], the translation to [translationFor], the
  /// voice to one for that translation, the tafseer book to
  /// [Settings.tafsir]. A recitation already playing goes on (main.dart).
  /// [repo] gives the names of the translations, and all of them.
  void keepShown(Settings settings, [QuranRepository? repo]) {
    final said = <String>[];
    final was = settings.reciter;
    if (was.hidden) {
      final to = stand;
      settings.update((s) => s.reciterId = to.id);
      said.add('${was.name} is not available for now. ${to.name} recites instead.');
    }
    String name(String id) => (repo?.translationById(id) ?? knownTranslations.where((t) => t.id == id).firstOrNull)?.englishName ?? id;
    final text = settings.translationId;
    final other = translationShown(text) ? null : translationFor(text, [for (final t in repo?.translationList ?? const <TranslationEdition>[]) t.id]);
    if (other != null) {
      settings.update((s) {
        s.translationId = other;
        if (voiceFor(other) case final v?) s.translationVoiceId = v.id;
      });
      said.add('${name(text)} is not available for now. ${name(other)} is shown instead.');
    }
    final voice = settings.translationVoice;
    if (voice.hidden) {
      final to = voiceFor(settings.translationId) ?? translationVoices.where((v) => !v.hidden).firstOrNull;
      if (to != null) {
        settings.update((s) => s.translationVoiceId = to.id);
        said.add('${voice.name} is not available for now. ${to.name} reads the translation instead.');
      }
    }
    final book = settings.chosenTafsir;
    if (book.hidden && !settings.tafsir.hidden) {
      final to = settings.tafsir;
      settings.update((s) => s.tafsirId = to.id == defaultTafsirFor(s.translationId) ? 0 : to.id);
      said.add('${book.name} is not available for now. ${to.name} opens instead.');
    }
    if (said.isNotEmpty) told.value = [?told.value, ...said].join('\n');
  }
}
