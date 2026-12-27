// What the admin panel hides in board/catalog: reciters, translation voices,
// text translations and tafseer books. Each choice of the person's that is
// hidden gives way, and they are told once. The servers are played by fakes.

import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/board.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/catalog_choices.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/data/tafsir.dart';
import 'package:oneverse/state/catalog_board.dart';
import 'package:oneverse/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A value as Firestore's REST API writes it.
Map<String, Object?> _fs(Object? v) => switch (v) {
      String() => {'stringValue': v},
      int() => {'integerValue': '$v'},
      List() => {
          'arrayValue': {if (v.isNotEmpty) 'values': [for (final x in v) _fs(x)]},
        },
      Map() => {
          'mapValue': {
            if (v.isNotEmpty) 'fields': {for (final e in v.entries) '${e.key}': _fs(e.value)},
          },
        },
      _ => {'nullValue': null},
    };

Map<String, Object?> _catalog(Map<String, Object?> m) => {
      'name': 'projects/nasihun-one-verse/databases/(default)/documents/board/catalog',
      ..._fs(m)['mapValue'] as Map<String, Object?>,
    };

/// alquran.cloud's list, as the app keeps it: a few of its translations.
final _list = [
  for (final (id, english, lang) in [
    ('en.sahih', 'Saheeh International', 'en'),
    ('en.asad', 'Muhammad Asad', 'en'),
    ('en.pickthall', 'Mohammed Marmaduke William Pickthall', 'en'),
    ('ur.jalandhry', 'Fateh Muhammad Jalandhry', 'ur'),
    ('ur.maududi', 'Abul A\'ala Maududi', 'ur'),
    ('fr.hamidullah', 'Muhammad Hamidullah', 'fr'),
  ])
    TranslationEdition(id, english, english, lang),
];

void main() {
  late QuranRepository repo;
  late CatalogBoard board;
  late List<String> told;

  Future<Settings> settingsWith(Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    final s = Settings();
    await s.load();
    return s;
  }

  void hide({Set<String> reciters = const {}, Set<String> voices = const {}, Set<String> translations = const {}, Set<int> tafsir = const {}}) =>
      CatalogChoices.current = CatalogChoices(hiddenReciters: reciters, hiddenVoices: voices, hiddenTranslations: translations, hiddenTafsir: tafsir);

  setUp(() {
    CatalogChoices.current = const CatalogChoices();
    CacheStore.instance = MemoryCacheStore();
    repo = QuranRepository(store: MemoryCacheStore())..translationList = _list;
    board = CatalogBoard();
    told = [];
    board.told.addListener(() {
      if (board.told.value case final t?) told.add(t);
    });
  });
  tearDown(() => CatalogChoices.current = const CatalogChoices());

  group('what is read', () {
    test('every list the panel writes', () {
      final c = CatalogChoices.fromFirestore(_catalog({
        'hiddenReciters': ['ov.islamsobhi'],
        'hiddenVoices': ['ur.khan'],
        'hiddenTranslations': ['ur.maududi', 'en.asad'],
        'hiddenTafsir': [160, 818],
        'recordings': [
          {'reciter': 'ar.shaatree', 'surah': 10, 'use': 'replacement'},
        ],
      }));
      expect([c.hiddenReciters, c.hiddenVoices, c.hiddenTranslations, c.hiddenTafsir], [
        {'ov.islamsobhi'},
        {'ur.khan'},
        {'ur.maududi', 'en.asad'},
        {160, 818},
      ]);
      CatalogChoices.current = c;
      expect([reciterById('ov.islamsobhi').hidden, reciterById('ur.khan').hidden, tafsirById(160).hidden, tafsirById(169).hidden], [true, true, true, false]);
      expect([translationShown('en.asad'), translationShown('en.sahih'), repo.translationById('ur.maududi').hidden], [false, true, true]);
    });

    test('only what the catalog has, each in its own list, and never all of a kind', () async {
      var published = 0;
      Future<CatalogChoices> heard(Map<String, Object?> m) async {
        await CatalogBoard(get: (_) async => _catalog(m)).follow(Board(stamps: {CatalogBoard.stamp: ++published}));
        return CatalogChoices.current;
      }

      final c = await heard({
        'hiddenReciters': ['ov.islamsobhi', 'en.walk', 'ar.nobody'],
        'hiddenVoices': ['ur.khan', 'ar.alafasy'],
        'hiddenTafsir': [160, 1],
        'hiddenTranslations': ['ur.maududi', 'xx.unknown'],
      });
      expect([c.hiddenReciters, c.hiddenVoices, c.hiddenTafsir, c.hiddenTranslations], [
        {'ov.islamsobhi'},
        {'ur.khan'},
        {160},
        {'ur.maududi', 'xx.unknown'}, // alquran.cloud's list is not the app's to know
      ]);
      final all = await heard({
        'hiddenReciters': [for (final r in reciters) r.id],
        'hiddenVoices': [for (final v in translationVoices) v.id],
        'hiddenTafsir': [for (final b in tafsirBooks) b.id],
      });
      expect([all.hiddenReciters, all.hiddenVoices, all.hiddenTafsir], [isEmpty, isEmpty, isEmpty]);
    });
  });

  group('a reciter', () {
    test('is not offered; the one chosen gives way to the first shown, and the person is told once', () async {
      final settings = await settingsWith({'reciter': 'ar.abdurrahmaansudais'});
      hide(reciters: {'ar.abdurrahmaansudais', 'ar.alafasy'});
      expect(CatalogBoard.shown.map((r) => r.id), isNot(contains('ar.abdurrahmaansudais')));
      board.keepShown(settings, repo);
      expect(settings.reciterId, 'ar.mahermuaiqly', reason: 'Alafasy, the first, is hidden too');
      expect(told, ['Abdur-Rahman As-Sudais is not available for now. Maher Al-Muaiqly recites instead.']);
      board.keepShown(settings, repo);
      expect(told, hasLength(1));
      expect(settings.prefs.getString('reciter'), 'ar.mahermuaiqly');
    });
  });

  group('a translation', () {
    test("gives way to the app's own one in its language, and its voice comes along", () async {
      final settings = await settingsWith({'translation': 'ur.maududi', 'trVoice': 'en.walk'});
      hide(translations: {'ur.maududi'});
      board.keepShown(settings, repo);
      expect((settings.translationId, settings.translationVoiceId), ('ur.jalandhry', 'ur.khan'));
      expect(told, ["Abul A'ala Maududi is not available for now. Fateh Muhammad Jalandhry is shown instead."]);
      expect(settings.prefs.getString('translation'), 'ur.jalandhry');
    });

    test('else Saheeh International', () async {
      final settings = await settingsWith({'translation': 'ur.jalandhry'});
      hide(translations: {'ur.jalandhry'});
      board.keepShown(settings, repo);
      expect(settings.translationId, 'en.sahih');
      final english = await settingsWith({'translation': 'en.sahih'});
      hide(translations: {'en.sahih'});
      board.keepShown(english, repo);
      expect(english.translationId, 'en.asad', reason: 'the app has another one in English');
    });

    test('else any one that is shown, and if none is, it stays', () async {
      final settings = await settingsWith({'translation': 'fr.hamidullah'});
      hide(translations: {'fr.hamidullah', 'en.sahih', 'en.asad'});
      board.keepShown(settings, repo);
      expect(settings.translationId, 'ur.jalandhry');
      final last = await settingsWith({'translation': 'fr.hamidullah'});
      hide(translations: {'fr.hamidullah', 'en.sahih', 'en.asad', 'ur.jalandhry'});
      board.keepShown(last, repo);
      expect(last.translationId, 'en.pickthall', reason: 'from the list the app keeps');
      hide(translations: {for (final t in _list) t.id});
      final none = await settingsWith({'translation': 'fr.hamidullah'});
      told.clear();
      board.keepShown(none, repo);
      expect(none.translationId, 'fr.hamidullah');
      expect(told, isEmpty);
    });

    test('is left out of the chips, and a voice no longer brings it', () async {
      final settings = await settingsWith({'translation': 'en.sahih', 'quickTr': ['en.sahih', 'ur.jalandhry', 'en.asad']});
      hide(translations: {'ur.jalandhry'});
      expect(settings.quickTranslations.where(translationShown), ['en.sahih', 'en.asad']);
      expect(settings.quickTranslations, hasLength(3), reason: 'shown again when the panel shows it');
      expect([for (final t in repo.translationList) if (!t.hidden) t.id], isNot(contains('ur.jalandhry')));
    });
  });

  group('a translation voice', () {
    test('is not chosen for a translation; the one chosen gives way to another', () async {
      hide(voices: {'ur.khan'});
      expect([exactVoiceFor('ur.jalandhry'), voiceFor('ur.jalandhry'), voiceFor('en.sahih')?.id], [null, null, 'en.walk']);
      final settings = await settingsWith({'translation': 'ur.jalandhry', 'trVoice': 'ur.khan'});
      board.keepShown(settings, repo);
      expect(settings.translationVoiceId, 'en.walk', reason: 'no other voice reads Urdu');
      expect(told, ['Shamshad Ali Khan is not available for now. Ibrahim Walk reads the translation instead.']);
    });

    test('in the same language when there is one', () async {
      hide(voices: {'en.walk'});
      final settings = await settingsWith({'translation': 'ur.jalandhry', 'trVoice': 'en.walk'});
      board.keepShown(settings, repo);
      expect(settings.translationVoiceId, 'ur.khan');
    });
  });

  group('a tafseer book', () {
    test("the one chosen gives way to the one for the translation's language", () async {
      final settings = await settingsWith({'translation': 'ur.jalandhry', 'tafsir': 159});
      hide(tafsir: {159});
      expect(settings.tafsir.id, 160, reason: 'it opens at once, before the person is told');
      board.keepShown(settings, repo);
      expect((settings.tafsirId, settings.tafsir.id), (0, 160));
      expect(told, ['Bayan ul Quran is not available for now. Tafsir Ibn Kathir opens instead.']);
    });

    test('else another in that language, else the first one shown', () async {
      final settings = await settingsWith({'translation': 'ur.jalandhry'});
      hide(tafsir: {160});
      board.keepShown(settings, repo);
      expect((settings.tafsirId, settings.tafsir.name), (159, 'Bayan ul Quran'));
      hide(tafsir: {160, 159, 818, 157});
      expect(settings.tafsir.id, 169, reason: 'no Urdu book is shown');
      expect(tafsirBooks.where((b) => !b.hidden).map((b) => b.language).toSet(), {'en', 'ar'});
    });
  });

  test('several at once are told together, once', () async {
    final settings = await settingsWith({'reciter': 'ov.islamsobhi', 'translation': 'ur.maududi', 'trVoice': 'ur.khan', 'tafsir': 157});
    hide(reciters: {'ov.islamsobhi'}, voices: {'ur.khan'}, translations: {'ur.maududi'}, tafsir: {157});
    board.keepShown(settings, repo);
    expect(told, hasLength(1));
    expect(told.single.split('\n'), [
      'Islam Sobhi is not available for now. Mishary Alafasy recites instead.',
      "Abul A'ala Maududi is not available for now. Fateh Muhammad Jalandhry is shown instead.",
      'Shamshad Ali Khan is not available for now. Ibrahim Walk reads the translation instead.',
      'Fi Zilal al-Quran is not available for now. Tafsir Ibn Kathir opens instead.',
    ]);
    expect((settings.reciterId, settings.translationId, settings.translationVoiceId, settings.tafsir.id), ('ar.alafasy', 'ur.jalandhry', 'en.walk', 160));
  });

  test('read only when its stamp in board/live is new, and once in 6 hours without one', () async {
    var now = DateTime(2026, 12, 27, 9), reads = 0;
    var doc = _catalog({'hiddenReciters': ['ov.islamsobhi']});
    CatalogBoard app() => CatalogBoard(
          now: () => now,
          get: (url) async {
            expect(url, CatalogChoices.url);
            reads++;
            return doc;
          },
        );
    Board live([int? catalog]) => Board(stamps: {'catalog': ?catalog, 'home': 7});
    bool hidden(String id) => reciterById(id).hidden;

    final c = app();
    await c.follow(live(1));
    expect((reads, hidden('ov.islamsobhi')), (1, true));
    now = now.add(const Duration(days: 3));
    await c.follow(live(1));
    expect(reads, 1, reason: 'the same stamp, days later');
    doc = _catalog({'hiddenReciters': ['ar.alafasy']});
    await c.follow(live(2));
    expect((reads, hidden('ov.islamsobhi'), hidden('ar.alafasy')), (2, false, true));
    now = now.add(const Duration(hours: 5));
    await c.follow(live());
    expect(reads, 2, reason: 'no stamp: not yet 6 hours since the last read');
    now = now.add(const Duration(hours: 1));
    await c.follow(live());
    expect(reads, 3);

    // The next start: kept on the phone, with the stamp it was read with (none).
    CatalogChoices.current = const CatalogChoices();
    final next = app();
    await next.load();
    expect(hidden('ar.alafasy'), isTrue, reason: 'from the start, before any read');
    now = now.add(const Duration(hours: 1));
    await next.follow(live());
    expect(reads, 3);
    await next.follow(live(2));
    expect(reads, 4, reason: 'a stamp again');
    await app().follow(live(2));
    expect(reads, 4, reason: 'and after that only a new one');
  });
}
