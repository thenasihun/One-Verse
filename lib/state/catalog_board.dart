import 'package:flutter/foundation.dart';

import '../data/board.dart';
import '../data/catalog.dart';
import '../data/catalog_choices.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/tafsir.dart';
import 'settings.dart';
import 'stamped_document.dart';

/// The admin panel's changes to the catalog, `board/catalog` (see
/// [CatalogChoices]): reciters, translation voices, translations and tafseer
/// books it hides, and the recording chosen for a surah.
///
/// It is read only after board/live (the notice board's `alongside`), and only
/// when its stamp there says it changed (see [StampedDocument]): each read
/// counts against the free quota. The last answer is kept on the phone and is
/// what the app goes by from the start, before any request.
class CatalogBoard {
  /// [get] gives the document at an address, null when there is none (404),
  /// and throws when there is no answer.
  CatalogBoard({DateTime Function()? now, Future<Object?> Function(String url)? get}) {
    _board = StampedDocument(stamp: stamp, url: CatalogChoices.url, key: 'board_catalog', label: 'Catalog board', now: now, get: get, use: _use);
  }

  static CatalogBoard instance = CatalogBoard();

  /// Its name in board/live's `stamps`.
  static const stamp = 'catalog';

  late final StampedDocument _board;

  /// After the choices changed: saved copies and the person's choices follow
  /// them (set in main.dart).
  void Function()? onChange;

  /// What the person is told once, as a toast: a choice of theirs gave way.
  final told = ValueNotifier<String?>(null);

  /// The answer kept on the phone. Before the saved copies are looked at.
  Future<void> load() => _board.load();

  /// After each answer of board/live: reads board/catalog if its stamp says
  /// so. Without an answer everything stays as it was.
  Future<void> follow(Board board) => _board.follow(board);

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
