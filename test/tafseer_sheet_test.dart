// The Tafseer board on screen: the sheet half open and at full height, the
// book picker, text size, a commentary on a group of ayahs, the bookmark
// button, Copy / Save / Note on selected lines, the loading, offline and
// error states, and tafseer in the Bookmarks list.
//
// No network: the repository below answers from the HTML here (cut from what
// Quran.com returns), or fails as told.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/data/tafsir.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/state/tafsir_marks.dart';
import 'package:oneverse/ui/study.dart';
import 'package:oneverse/ui/tafseer_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bayan ul Quran (159) on Al-Mulk 67:2: a quoted ayah with its meaning, a
/// quote from Al-Baqarah, and a couplet.
const _bayan =
    '<p>آیت 2 { نِ الَّذِیْ خَلَقَ الْمَوْتَ وَالْحَیٰوۃَ لِیَبْلُوَکُمْ اَیُّکُمْ اَحْسَنُ عَمَلًا } '
    '”جس نے موت اور زندگی کو پیدا کیا تاکہ تمہیں آزمائے کہ تم میں سے کون اچھے اعمال کرنے والا ہے۔“ یہ ہے انسانی زندگی اور موت کی تخلیق کا اصل مقصد۔</p>'
    '<p>جیسا کہ اس آیت میں آیا ہے : { وَکُنْتُمْ اَمْوَاتًا فَاَحْیَاکُمْج ثُمَّ یُمِیْتُکُمْ ثُمَّ یُحْیِیْـکُمْ ثُمَّ اِلَـیْہِ تُرْجَعُوْنَ۔ } البقرۃ '
    '”اور تم مردہ تھے ‘ پھر اس نے تمہیں زندہ کیا“۔ '
    'میر تقی میر نے ان الفاظ میں بیان کی ہے : ؎موت اِک زندگی کا وقفہ ہے یعنی آگے چلیں گے دم لے کر !'
    'بہرحال انسان کی دنیوی زندگی ایک وقفہ امتحان ہے۔</p>';

/// Ibn Kathir (Abridged) (169) on Al-Mulk 67:1–5.
const _ibnKathir =
    '<h2>The Virtues of Surat Al-Mulk</h2>'
    "<p>This is similar to Allah's statement,</p><p>كَيْفَ تَكْفُرُونَ بِاللَّهِ وَكُنتُمْ أَمْوَتًا فَأَحْيَـكُمْ</p>"
    '<p>(How can you disbelieve in Allah Seeing that you were dead and He gave you life.) (2:28) In this Ayah Allah named the first stage.</p>'
    '<p>Death is a pause between two lives. Allah created it to test which of you is best in deed.</p>';

late List<SurahInfo> _surahs;

/// Quran data without the network. [tafsirs] by "book s:a"; [fail] makes
/// the commentary fail (offline or a server error) until cleared.
class _Repo extends QuranRepository {
  _Repo() : super(store: MemoryCacheStore()) {
    surahs = _surahs;
  }

  final asked = <String>[];
  NetworkException? fail;
  Completer<void>? hold;

  @override
  Future<void> init() async {}

  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async => [
    for (var a = 1; a <= surah(n).ayahs; a++)
      VerseText(a, 1, 1, {
        for (final s in QuranScript.values) s: ['ٱلَّذِي', 'خَلَقَ', 'ٱلۡمَوۡتَ', 'وَٱلۡحَيَوٰةَ', 'لِيَبۡلُوَكُمۡ', 'أَيُّكُمۡ', 'أَحۡسَنُ', 'عَمَلٗاۚ'],
      }),
  ];

  @override
  Future<List<String>> translation(String edition, int n, {bool force = false}) async => [
    for (var a = 1; a <= surah(n).ayahs; a++) 'Who created death and life to test you, ayah $a',
  ];

  @override
  Future<TafsirEntry> tafsir(int book, int n, int a) async {
    asked.add('$book $n:$a');
    if (hold != null) await hold!.future;
    if (fail != null) throw fail!;
    if (book == 169 && a <= 5) return TafsirEntry(parseTafsirHtml(_ibnKathir, surahNamed: surahNamed), [for (var i = 1; i <= 5; i++) '67:$i']);
    if (book == 159 && a == 2) return TafsirEntry(parseTafsirHtml(_bayan, surahNamed: surahNamed), const ['67:2']);
    return TafsirEntry(parseTafsirHtml('<p>Commentary on $n:$a from book $book.</p>'), ['$n:$a']);
  }
}

Future<(Settings, _Repo)> _world({List<Bookmark> bookmarks = const [], int book = 159}) async {
  SharedPreferences.setMockInitialValues({});
  NetworkStatus.instance.debugSet(NetKind.unmetered);
  final s = Settings();
  await s.load();
  s.update((x) {
    x.tafsirId = book;
    x.bookmarks = List.of(bookmarks);
  });
  return (s, _Repo());
}

Widget _app(Settings s, _Repo repo, Widget home) => MultiProvider(
  providers: [
    ChangeNotifierProvider.value(value: s),
    ChangeNotifierProvider<QuranRepository>.value(value: repo),
    ChangeNotifierProvider.value(value: NetworkStatus.instance),
  ],
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: AppTheme.build(Brightness.dark), home: home),
);

/// A screen with a button that opens the tafseer of Al-Mulk 67:2.
Widget _opener({int ayah = 2, int? book}) => Scaffold(
  body: Builder(
    builder: (c) => Center(
      child: TextButton(
        onPressed: () => showTafsirSheet(c, 67, ayah, book: book),
        child: const Text('open'),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester t, Settings s, _Repo repo, {int ayah = 2, int? book}) async {
  await t.pumpWidget(_app(s, repo, _opener(ayah: ayah, book: book)));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void _phone(WidgetTester t, {double scale = 1}) {
  t.view.physicalSize = const Size(1170, 2532);
  t.view.devicePixelRatio = 3;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifest) {
    final loader = FontLoader(f['family'] as String);
    for (final font in f['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

Finder _label(Pattern p) => find.bySemanticsLabel(p);

void main() {
  setUpAll(() async {
    await _loadFonts();
    _surahs = [for (final j in jsonDecode(await rootBundle.loadString('assets/data/surahs.json')) as List) SurahInfo.fromJson(j as Map<String, dynamic>)];
  });

  testWidgets('opens half way with the ayah on top; full height turns the ayah into a strip', (t) async {
    _phone(t);
    final (s, repo) = await _world();
    await _open(t, s, repo);
    expect(find.text('Tafseer'), findsOneWidget);
    expect(find.text('Al-Mulk 67:2'), findsOneWidget, reason: 'the small ayah card at the top');
    expect(find.text('Who created death and life to test you, ayah 2'), findsOneWidget);
    expect(find.text('Dr. Israr Ahmad'), findsNothing, reason: 'the author shows at full height');
    final half = t.getSize(find.byType(TafsirSheet)).height;

    await t.tap(find.byTooltip('Open full height'));
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(TafsirSheet)).height, greaterThan(half));
    expect(_label('Al-Mulk 67:2. Show the whole ayah'), findsOneWidget);
    expect(find.text('67:2'), findsOneWidget);
    expect(find.text('Dr. Israr Ahmad'), findsOneWidget);

    await t.tap(_label('Al-Mulk 67:2. Show the whole ayah'));
    await t.pumpAndSettle();
    expect(find.text('Al-Mulk 67:2'), findsOneWidget, reason: 'the whole ayah again');

    await t.tap(find.byTooltip('Make it half height'));
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(TafsirSheet)).height, half);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.byType(TafsirSheet), findsNothing);
  });

  testWidgets('the commentary reads as the book wrote it: quotes in a box with their reference, poetry centred', (t) async {
    _phone(t);
    final (s, repo) = await _world();
    await _open(t, s, repo);
    expect(find.byType(TafsirQuote), findsNWidgets(2));
    expect(find.text('آیت 2'), findsOneWidget, reason: 'the ayah number as a small line above');
    // The second quote names its surah only ("البقرۃ"): the button says it.
    expect(_label('Open ${repo.surah(2).nameEn}'), findsOneWidget);
    final poem = find.text('موت اِک زندگی کا وقفہ ہے');
    expect(poem, findsOneWidget);
    expect(t.widget<Text>(poem).textAlign, TextAlign.center);
    expect(t.widget<Text>(poem).style?.fontFamily, AppFonts.urdu);
  });

  testWidgets('a commentary on ayahs 1–5 says so; Next goes to ayah 6, Previous is off', (t) async {
    _phone(t);
    final (s, repo) = await _world(book: 169);
    await _open(t, s, repo);
    expect(find.text('Covers ayahs 1–5 together'), findsOneWidget);
    expect(find.text('The Virtues of Surat Al-Mulk'), findsOneWidget);
    expect(_label('Open ${repo.surah(2).nameEn} 2:28'), findsOneWidget);
    expect(_label('Previous ayah: this commentary starts at ayah 1'), findsOneWidget);
    expect(find.text('Next · ayah 6'), findsOneWidget);
    await t.tap(find.text('Next · ayah 6'));
    await t.pumpAndSettle();
    expect(repo.asked.last, '169 67:6');
    expect(find.text('Al-Mulk 67:6'), findsOneWidget);
    expect(find.text('Previous · ayah 5'), findsOneWidget);
    await t.tap(find.text('Previous · ayah 5'));
    await t.pumpAndSettle();
    expect(repo.asked.last, '169 67:5');
  });

  testWidgets('the book picker lists the books by language, and the pick stays', (t) async {
    _phone(t);
    final (s, repo) = await _world();
    await _open(t, s, repo);
    await t.tap(_label(RegExp('^Tafseer book: Bayan ul Quran, Urdu')));
    await t.pumpAndSettle();
    expect(find.text('Choose a tafseer'), findsOneWidget);
    expect(find.text('${shownTafsirBooks().length} books from Quran.com. Your pick stays for every ayah.'), findsOneWidget);
    Finder inPicker(Finder f) => find.descendant(of: find.byType(TafsirPicker), matching: f);
    for (final (lang, n) in [('Urdu', 4), ('English', 3), ('Arabic', 2)]) {
      expect(inPicker(find.text(lang)), findsOneWidget);
      expect(shownTafsirBooksIn(tafsirLanguages.entries.firstWhere((e) => e.value == lang).key), hasLength(n));
    }
    expect(inPicker(find.text('4 books')), findsOneWidget);
    expect(inPicker(find.text('3 books')), findsOneWidget);
    expect(inPicker(find.text('بیان القرآن')), findsOneWidget, reason: 'the name as the book writes it');
    expect(t.getSemantics(_label('Bayan ul Quran, Dr. Israr Ahmad')), isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true));
    expect(t.getSemantics(_label('Tafsir Ibn Kathir, Hafiz Ibn Kathir')), isSemantics(isChecked: false));

    await t.tap(find.text('Ibn Kathir (Abridged)'));
    await t.pumpAndSettle();
    expect(find.text('Choose a tafseer'), findsNothing);
    expect(s.tafsirId, 169);
    expect(repo.asked.last, '169 67:2');
    expect(find.text('Covers ayahs 1–5 together'), findsOneWidget);
  });

  testWidgets('A− and A+ change the text size and keep it', (t) async {
    _phone(t);
    final (s, repo) = await _world(book: 169);
    await _open(t, s, repo);
    double size() => t.widget<Text>(find.textContaining('Death is a pause')).style!.fontSize!;
    final at = size();
    await t.tap(_label('Bigger text'));
    await t.pump();
    expect(size(), at + 1);
    expect(s.tafsirZoom, 1);
    for (var i = 0; i < 6; i++) {
      await t.tap(_label('Smaller text'));
      await t.pump();
    }
    expect(s.tafsirZoom, tafsirZoomMin);
    expect(t.getSemantics(_label('Smaller text')), isSemantics(isEnabled: false, hasEnabledState: true));
  });

  testWidgets('the bookmark button keeps this tafseer in Bookmarks, and removes it with Undo', (t) async {
    _phone(t);
    final (s, repo) = await _world(
      bookmarks: [Bookmark(67, 2, note: 'my ayah', at: DateTime(2026))],
    );
    await _open(t, s, repo);
    await t.tap(find.byTooltip('Save this tafseer to Bookmarks'));
    await t.pump();
    expect(s.bookmarks.first.book, 159);
    expect(s.bookmarks.first.lines, '');
    expect(s.bookmarks, hasLength(2));
    expect(find.text('Saved to Bookmarks'), findsOneWidget);
    expect(find.text('Al-Mulk 67:2 · Bayan ul Quran'), findsOneWidget);
    expect(find.byTooltip('Saved in Bookmarks. Remove'), findsOneWidget);

    await t.tap(find.byTooltip('Saved in Bookmarks. Remove'));
    await t.pump();
    expect(s.bookmarks, hasLength(1));
    expect(s.bookmarkOf(67, 2)?.note, 'my ayah', reason: 'the ayah bookmark stays');
    expect(find.text('Removed from Bookmarks'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pump();
    expect(s.bookmarks, hasLength(2));
    expect(s.bookmarks.first.isTafsir, isTrue);
    await t.pump(const Duration(seconds: 5)); // the toast goes
    expect(find.text('Saved to Bookmarks'), findsNothing);
  });

  testWidgets('selected lines: Copy carries the book and ayah; Save and Note keep them in Bookmarks', (t) async {
    _phone(t);
    final (s, repo) = await _world(book: 169);
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _open(t, s, repo);
    final line = find.textContaining('Death is a pause');

    Future<void> select() async {
      await t.ensureVisible(line);
      await t.pumpAndSettle();
      await t.longPress(line);
      await t.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
    }

    await select();
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, endsWith('\n\n— Ibn Kathir (Abridged) · Al-Mulk 67:1–5'));
    final word = copied!.split('\n').first;
    expect(word, isNotEmpty);

    await select();
    await t.tap(find.text('Save'));
    await t.pump();
    expect(s.bookmarks.single.lines, word);
    expect(s.bookmarks.single.book, 169);
    expect(find.text('Saved to Bookmarks'), findsOneWidget);

    await select();
    await t.tap(find.text('Note'));
    await t.pumpAndSettle();
    expect(find.text('Your note'), findsOneWidget);
    expect(find.text('Al-Mulk 67:2 · Ibn Kathir (Abridged)'), findsWidgets);
    expect(find.text('Saved with the lines in Bookmarks. Only on this phone.'), findsOneWidget);
    await t.enterText(find.byType(TextField), '  A pause, not an end ');
    await t.tap(find.text('Save note'));
    await t.pumpAndSettle();
    expect(s.bookmarks, hasLength(1), reason: 'the same lines, now with a note');
    expect(s.bookmarks.single.note, 'A pause, not an end');
    expect(find.text('Note saved to Bookmarks'), findsOneWidget);
  });

  testWidgets('lines chosen across paragraphs are kept one per line', (t) async {
    _phone(t);
    final (s, repo) = await _world(book: 169);
    await _open(t, s, repo);
    await t.tap(find.byTooltip('Open full height'));
    await t.pumpAndSettle();
    final from = find.textContaining('In this Ayah Allah named');
    final to = find.textContaining('Death is a pause');
    await t.ensureVisible(to);
    await t.pumpAndSettle();
    final g = await t.startGesture(t.getTopLeft(from) + const Offset(12, 10));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveTo(t.getBottomRight(to) - const Offset(12, 10));
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pump();
    final lines = s.bookmarks.single.lines.split('\n');
    expect(lines.length, greaterThanOrEqualTo(2), reason: s.bookmarks.single.lines);
    expect(lines.first, startsWith('In this Ayah'));
    expect(lines.last, startsWith('Death is a pause'));
    expect(find.text('Al-Mulk 67:2 · Ibn Kathir (Abridged) · ${lines.length} lines'), findsOneWidget);
  });

  testWidgets('loading, offline and error, each with a way on', (t) async {
    _phone(t);
    final (s, repo) = await _world();
    repo.hold = Completer();
    await t.pumpWidget(_app(s, repo, _opener()));
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(TafsirSkeleton), findsOneWidget);
    expect(_label('Loading Bayan ul Quran'), findsOneWidget);
    repo.fail = const NetworkException('no internet', offline: true);
    repo.hold!.complete();
    repo.hold = null;
    await t.pumpAndSettle();
    expect(find.text("You're offline"), findsOneWidget);
    expect(find.text('This book needs the internet the first time. After that it stays on your phone.'), findsOneWidget);

    repo.fail = const NetworkException('server', status: 503);
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text("This commentary didn't load"), findsOneWidget);
    expect(find.text("Quran.com didn't answer. Try again, or read it in another book."), findsOneWidget);
    await t.tap(find.text('Other books'));
    await t.pumpAndSettle();
    expect(find.text('Choose a tafseer'), findsOneWidget);
    repo.fail = null;
    await t.tap(find.text('Tazkirul Quran'));
    await t.pumpAndSettle();
    expect(find.text('Commentary on 67:2 from book 817.'), findsOneWidget);
  });

  testWidgets('Bookmarks: ayahs and tafseer in one list; a tafseer card opens the same book at the same ayah', (t) async {
    _phone(t);
    final now = DateTime.now();
    final (s, repo) = await _world(
      book: 160,
      bookmarks: [
        Bookmark(67, 2, book: 159, lines: 'موت اِک زندگی کا وقفہ ہے\nیعنی آگے چلیں گے دم لے کر', note: 'Remember this', at: now),
        Bookmark(67, 2, at: now.subtract(const Duration(hours: 1))),
        Bookmark(2, 28, book: 169, at: now.subtract(const Duration(days: 1))),
        Bookmark(13, 28, note: 'Before sleep', at: now.subtract(const Duration(days: 2))),
      ],
    );
    await t.pumpWidget(
      _app(
        s,
        repo,
        Scaffold(
          body: Builder(
            builder: (c) => TextButton(onPressed: () => BookmarksScreen.open(c), child: const Text('go')),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Bookmarks'), findsOneWidget);
    expect(find.text('4 saved'), findsOneWidget);
    expect(find.text('Tafseer'), findsNWidgets(2));
    expect(find.text('Ayah'), findsNWidgets(2));
    expect(find.text('موت اِک زندگی کا وقفہ ہے · یعنی آگے چلیں گے دم لے کر'), findsOneWidget);
    expect(find.text('Remember this'), findsOneWidget);
    expect(find.text('Before sleep'), findsOneWidget, reason: 'an ayah keeps its note');
    expect(find.text('The whole tafseer of this ayah'), findsOneWidget);
    expect(find.text(' · now'), findsOneWidget);
    expect(find.text(' · yesterday'), findsOneWidget);
    expect(find.text(' · 2 days'), findsOneWidget);
    expect(find.textContaining('Press and hold a card'), findsOneWidget);

    await t.tap(_label(RegExp('^Tafseer, Ibn Kathir \\(Abridged\\), ${repo.surah(2).nameEn} 2:28')));
    await t.pumpAndSettle();
    expect(find.byType(TafsirSheet), findsOneWidget);
    expect(repo.asked.last, '169 2:28');
    expect(s.tafsirId, 160, reason: "a bookmark's book does not change the reader's own");
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();

    // Press and hold: change the note, then remove with Undo.
    await t.longPress(find.text('Remember this'));
    await t.pumpAndSettle();
    await t.tap(find.text('Change the note'));
    await t.pumpAndSettle();
    expect(find.text('Your note'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Remember this, always');
    await t.tap(find.text('Save note'));
    await t.pumpAndSettle();
    expect(s.bookmarks.first.note, 'Remember this, always');
    expect(find.text('Remember this, always'), findsOneWidget);

    await t.longPress(find.text('Before sleep'));
    await t.pumpAndSettle();
    expect(find.text('Play from this ayah'), findsOneWidget, reason: "an ayah's Play is still there");
    await t.tap(find.text('Remove from Bookmarks'));
    await t.pumpAndSettle();
    expect(s.bookmarks, hasLength(3));
    expect(find.text('3 saved'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(s.bookmarks.last.note, 'Before sleep', reason: 'back in its place');
  });

  testWidgets('the sheet, the picker and Bookmarks fit at text size 1.3', (t) async {
    _phone(t, scale: 1.3);
    t.view.physicalSize = const Size(1080, 1920);
    final (s, repo) = await _world(
      book: 169,
      bookmarks: [
        Bookmark(67, 2, book: 159, lines: 'موت اِک زندگی کا وقفہ ہے', note: 'Remember this when someone we love passes away.', at: DateTime.now()),
        Bookmark(2, 255, at: DateTime.now()),
      ],
    );
    await _open(t, s, repo);
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Open full height'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(_label(RegExp('^Tafseer book:')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Close').last);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    await t.pumpWidget(_app(s, repo, const BookmarksScreen()));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
