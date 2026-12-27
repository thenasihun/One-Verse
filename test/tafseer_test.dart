// The Tafseer board: the books, how the commentary is read (quotes,
// references, poetry, headings), and tafseer in the Bookmarks list. The HTML
// here is cut from what Quran.com returns for Al-Mulk 67:2.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/catalog_choices.dart';
import 'package:oneverse/data/tafsir.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/state/tafsir_marks.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bayan ul Quran (159), Al-Mulk 67:2, the start and the middle.
const _bayanStart =
    '<p>آیت 2 { نِ الَّذِیْ خَلَقَ الْمَوْتَ وَالْحَیٰوۃَ لِیَبْلُوَکُمْ اَیُّکُمْ اَحْسَنُ عَمَلًا } '
    '”جس نے موت اور زندگی کو پیدا کیا تاکہ تمہیں آزمائے کہ تم میں سے کون اچھے اعمال کرنے والا ہے۔“ '
    '{ وَہُوَ الْعَزِیْزُ الْغَفُوْرُ۔ } ”اور وہ بہت زبردست بھی ہے اور بہت بخشنے والا بھی۔“ یہ ہے انسانی زندگی اور موت کی تخلیق کا اصل مقصد۔</p>';
const _bayanMiddle =
    '<p>انسان کی دنیوی زندگی ‘ موت اور بعث بعد الموت اس طویل سلسلہ ٔ حیات کے مختلف مراحل ہیں۔ جیسا کہ اس آیت میں آیا ہے : '
    '{ وَکُنْتُمْ اَمْوَاتًا فَاَحْیَاکُمْج ثُمَّ یُمِیْتُکُمْ ثُمَّ یُحْیِیْـکُمْ ثُمَّ اِلَـیْہِ تُرْجَعُوْنَ۔ } البقرۃ '
    '”اور تم مردہ تھے ‘ پھر اس نے تمہیں زندہ کیا ‘ پھر وہ تمہیں مارے گا ‘ پھر جلائے گا ‘ پھر تم اسی کی طرف لوٹا دیے جائو گے“۔ '
    'زندگی کے اس تسلسل کے اندر موت کے مرحلے کی توجیہہ میر تقی میر نے ان الفاظ میں بیان کی ہے : ؎موت اِک زندگی کا وقفہ ہے یعنی آگے چلیں گے دم لے کر !'
    'بہرحال انسان کی دنیوی زندگی ایک وقفہ امتحان ہے اور موت اس وقفے کے اختتام کی گھنٹی ہے : { نَحْنُ قَدَّرْنَا بَـیْـنَـکُمُ الْمَوْتَ وَمَا نَحْنُ بِمَسْبُوْقِیْنَ۔ } الواقعۃ۔ '
    'اس وقفہ امتحان کا انداز بالکل اسکولوں اور کالجوں کے امتحانات جیسا ہے۔ پھر اگر کسی کو بڑھاپا دیکھنا نصیب ہو تو اپنی آخری عمر میں وہ '
    '{ لِکَیْلَا یَعْلَمَ مِنْم بَعْدِ عِلْمٍ شَیْئًا } الحج : 5 کی عبرت ناک تصویر بن کر رہ جاتا ہے۔ '
    'اس نظم کے چند اشعار ملاحظہ ہوں :؎برتر از اندیشہ سود و زیاں ہے زندگی  ہے کبھی جاں اور کبھی تسلیم ِجاں ہے زندگی !'
    '؎تو اسے پیمانہ امروز و فردا سے ناپ جاوداں ‘ پیہم دواں ‘ ہر دم جواں ہے زندگی !ان اشعار میں علامہ اقبال نے دراصل قرانی آیات ہی کی ترجمانی کی ہے۔</p>';

/// Ibn Kathir (Abridged) (169), Al-Mulk 67:1–5.
const _ibnKathir =
    "<h2>Which was revealed in Makkah</h2><h2>The Virtues of Surat Al-Mulk</h2><p>Imam Ahmad recorded from Abu Hurayrah that Allah's Messenger ﷺ said,</p>"
    '<p>«إِنَّ سُورَةً فِي الْقُرْآنِ ثَلَاثِينَ آيَةً شَفَعَتْ لِصَاحِبِهَا حَتْى غُفِرَ لَهُ:</p><p>تَبَارَكَ الَّذِى بِيَدِهِ الْمُلْكُ»</p>'
    "<p>(Verily, there is a chapter in the Qur'an which contains thirty Ayat that will intercede on behalf of its reciter until he is forgiven. (It is): (Blessed be He in Whose Hand is the dominion.)) This Hadith was collected by At-Tirmidhi.</p>"
    "<p>This is similar to Allah's statement,</p><p>كَيْفَ تَكْفُرُونَ بِاللَّهِ وَكُنتُمْ أَمْوَتًا فَأَحْيَـكُمْ</p>"
    '<p>(How can you disbelieve in Allah Seeing that you were dead and He gave you life.) (2:28) In this Ayah Allah named the first stage.</p>'
    '<p>ثُمَّ يُمِيتُكُمْ ثُمَّ يُحْيِيكُمْ</p><p>(Then He will give death, then again will bring you to life ( on the Day of Resurrection)) (2:28). Concerning Allah\'s statement,</p>';

/// Real Imlaei words of Al-Baqarah 26–30 and Al-Waqi'ah 56–60, with the
/// ayahs before them empty.
List<List<String>> _surah(int count, Map<int, String> ayahs) => [for (var a = 1; a <= count; a++) (ayahs[a] ?? '').split(' ')];
final _baqarah = _surah(286, {
  26: 'إِنَّ اللَّهَ لَا يَسْتَحْيِي أَن يَضْرِبَ مَثَلًا مَّا بَعُوضَةً فَمَا فَوْقَهَا فَأَمَّا الَّذِينَ آمَنُوا فَيَعْلَمُونَ أَنَّهُ الْحَقُّ مِن رَّبِّهِمْ',
  27: 'الَّذِينَ يَنقُضُونَ عَهْدَ اللَّهِ مِن بَعْدِ مِيثَاقِهِ وَيَقْطَعُونَ مَا أَمَرَ اللَّهُ بِهِ أَن يُوصَلَ وَيُفْسِدُونَ فِي الْأَرْضِ أُولَٰئِكَ هُمُ الْخَاسِرُونَ',
  28: 'كَيْفَ تَكْفُرُونَ بِاللَّهِ وَكُنتُمْ أَمْوَاتًا فَأَحْيَاكُمْ ثُمَّ يُمِيتُكُمْ ثُمَّ يُحْيِيكُمْ ثُمَّ إِلَيْهِ تُرْجَعُونَ',
  29: 'هُوَ الَّذِي خَلَقَ لَكُم مَّا فِي الْأَرْضِ جَمِيعًا ثُمَّ اسْتَوَىٰ إِلَى السَّمَاءِ فَسَوَّاهُنَّ سَبْعَ سَمَاوَاتٍ وَهُوَ بِكُلِّ شَيْءٍ عَلِيمٌ',
  30: 'وَإِذْ قَالَ رَبُّكَ لِلْمَلَائِكَةِ إِنِّي جَاعِلٌ فِي الْأَرْضِ خَلِيفَةً',
});
final _waqiah = _surah(96, {
  57: 'نَحْنُ خَلَقْنَاكُمْ فَلَوْلَا تُصَدِّقُونَ',
  59: 'أَأَنتُمْ تَخْلُقُونَهُ أَمْ نَحْنُ الْخَالِقُونَ',
  60: 'نَحْنُ قَدَّرْنَا بَيْنَكُمُ الْمَوْتَ وَمَا نَحْنُ بِمَسْبُوقِينَ',
});

late List<String> _names;
int? _named(String n) => surahByName(_names, n);

void main() {
  setUpAll(() {
    _names = [for (final j in jsonDecode(File('assets/data/surahs.json').readAsStringSync()) as List) (j as Map)['name'] as String];
  });

  group('books', () {
    test('the picker and the first book come from the shown books', () {
      expect(shownTafsirBooks(), hasLength(9));
      expect([for (final l in tafsirLanguages.keys) shownTafsirBooksIn(l).length], [4, 3, 2]);
      expect(defaultTafsirFor('ur.jalandhry'), 160);
      expect(defaultTafsirFor('en.sahih'), 169);
      expect(defaultTafsirFor('ar.muyassar'), 16);
      expect(defaultTafsirFor('id.indonesian'), 169, reason: 'other languages read English');
      expect(tafsirFor(0, 'ur.jalandhry').id, 160);
      expect(tafsirFor(159, 'en.sahih').id, 159, reason: 'a choice sticks');
      expect(tafsirFor(12345, 'en.sahih').id, 169, reason: 'a book no longer shown falls back to the first');
      for (final b in shownTafsirBooks()) {
        expect(b.nativeName.isEmpty, b.language == 'en', reason: b.name);
      }
    });

    test('a book the admin panel hid leaves the picker, and the reader gets another', () {
      addTearDown(() => CatalogChoices.current = const CatalogChoices());
      CatalogChoices.current = const CatalogChoices(hiddenTafsir: {160, 159});
      expect(shownTafsirBooks().map((b) => b.id), isNot(contains(160)));
      expect(shownTafsirBooksIn('ur').map((b) => b.id), [818, 157]);
      expect(tafsirFor(159, 'en.sahih').id, 169, reason: 'a hidden choice gives way');
      expect(tafsirFor(0, 'ur.jalandhry').id, 818, reason: 'another Urdu book');
      CatalogChoices.current = const CatalogChoices(hiddenTafsir: {160, 159, 818, 157});
      expect(tafsirFor(0, 'ur.jalandhry').id, 169, reason: 'no Urdu book is shown');
    });

    test('a commentary on a group of ayahs knows its range', () {
      const e = TafsirEntry([], ['67:1', '67:2', '67:3', '67:4', '67:5']);
      expect(e.range(67, 2), (1, 5));
      expect(const TafsirEntry([], ['67:2']).range(67, 2), (2, 2));
      expect(const TafsirEntry([], []).range(67, 9), (9, 9), reason: 'the ayah itself when the book says nothing');
    });
  });

  group('reading the commentary', () {
    test('Bayan ul Quran: the ayah, quotes with their meaning, the surah named after a quote, poetry', () {
      final b = parseTafsirHtml(_bayanStart + _bayanMiddle, surahNamed: _named);
      expect(b.first.kind, TafsirKind.kicker);
      expect(b.first.text, 'آیت 2');
      expect(b[1].kind, TafsirKind.quote);
      expect(b[1].text, startsWith('نِ الَّذِیْ خَلَقَ الْمَوْتَ'));
      expect(b[1].meaning, startsWith('”جس نے موت اور زندگی'));
      expect(b[2].text, 'وَہُوَ الْعَزِیْزُ الْغَفُوْرُ', reason: 'the full stop inside the braces is not part of the ayah');
      expect(b[3].kind, TafsirKind.text);

      final baqarah = b.firstWhere((x) => x.text.startsWith('وَکُنْتُمْ'));
      expect(baqarah.kind, TafsirKind.quote);
      expect(baqarah.ref, const TafsirRef(2), reason: '"البقرۃ" names the surah, not the ayah');
      expect(baqarah.meaning, startsWith('”اور تم مردہ تھے'));
      expect(b.any((x) => x.text.contains('البقرۃ')), isFalse, reason: 'the name became the reference');

      final poems = [
        for (final x in b)
          if (x.kind == TafsirKind.poem) x.lines,
      ];
      expect(poems.first, ['موت اِک زندگی کا وقفہ ہے', 'یعنی آگے چلیں گے دم لے کر'], reason: 'split at the middle, the "!" dropped');
      expect(poems[1], ['برتر از اندیشہ سود و زیاں ہے زندگی', 'ہے کبھی جاں اور کبھی تسلیم ِجاں ہے زندگی'], reason: 'split where the book left two spaces');
      expect(poems[2].last, startsWith('جاوداں'), reason: 'no half-line starts with ‘');

      final waqiah = b.firstWhere((x) => x.text.startsWith('نَحْنُ قَدَّرْنَا'));
      expect(waqiah.kind, TafsirKind.quote, reason: 'alone after a colon');
      expect(waqiah.ref, const TafsirRef(56));

      // Inside a sentence the quote stays in it, with its reference as a note.
      final inline = b.firstWhere((x) => x.text.contains('لِکَیْلَا'));
      expect(inline.kind, TafsirKind.text);
      expect(
        [
          for (final r in inline.pieces)
            if (r.kind != TafsirRunKind.plain) (r.kind, r.text.trim()),
        ],
        [(TafsirRunKind.arabic, 'لِکَیْلَا یَعْلَمَ مِنْم بَعْدِ عِلْمٍ شَیْئًا'), (TafsirRunKind.note, 'الحج : 5')],
      );
      // No text is lost.
      final all = b.map((x) => '${x.text} ${x.meaning ?? ''}').join(' ');
      for (final w in ['جیسا کہ اس آیت میں آیا ہے', 'میر تقی میر', 'عبرت ناک تصویر', 'علامہ اقبال']) {
        expect(all, contains(w));
      }
    });

    test('Ibn Kathir: headings, a hadith over two lines, an ayah with its reference', () {
      final b = parseTafsirHtml(_ibnKathir);
      expect([b[0].kind, b[1].kind], [TafsirKind.kicker, TafsirKind.heading]);
      expect(b[1].text, 'The Virtues of Surat Al-Mulk');
      final hadith = b[3];
      expect(hadith.kind, TafsirKind.quote);
      expect(hadith.text, startsWith('«إِنَّ سُورَةً'));
      expect(hadith.text, endsWith('بِيَدِهِ الْمُلْكُ»'));
      expect(
        hadith.meaning,
        "(Verily, there is a chapter in the Qur'an which contains thirty Ayat that will intercede on behalf of its reciter until he is forgiven. (It is): (Blessed be He in Whose Hand is the dominion.))",
      );
      expect(hadith.ref, isNull);
      expect(b[4].text, 'This Hadith was collected by At-Tirmidhi.');
      final ayah = b.firstWhere((x) => x.text.startsWith('كَيْفَ'));
      expect(ayah.ref, const TafsirRef(2, 28));
      expect(b[b.indexOf(ayah) + 1].text, 'In this Ayah Allah named the first stage.');
      expect(b.last.text, "Concerning Allah's statement,", reason: 'the full stop after (2:28) is dropped');
    });

    test("Ma'arif al-Qur'an and Tafsir Ibn Kathir (Urdu): references inside the meaning, headings, notes", () {
      final m = parseTafsirHtml(
        '<p>The Reality of Life and Death</p><p>خَلَقَ الْمَوْتَ وَالْحَيَاةَ (...the One who created death and life...67:2) Out of the human conditions, only two.</p>'
        "<p>أَوَمَن كَانَ مَيْتًا فَأَحْيَيْنَاهُ</p><p>'Could it be that the one who was dead and We gave him life. [ 6:122] '</p>"
        '<p>Such things are called a: الاعیان الثابتہ al-Ayan.</p><p>Allah 10:96-97 says</p>',
      );
      expect(m[0].kind, TafsirKind.heading);
      expect(m[1].kind, TafsirKind.quote);
      expect(m[1].meaning, '(...the One who created death and life...)');
      expect(m[1].ref, const TafsirRef(67, 2));
      expect(m[2].text, 'Out of the human conditions, only two.');
      expect(m[3].ref, const TafsirRef(6, 122));
      expect(m[3].meaning, "'Could it be that the one who was dead and We gave him life.'");
      expect([for (final r in m[4].pieces) r.kind], [TafsirRunKind.plain, TafsirRunKind.arabic, TafsirRunKind.plain]);

      final u = parseTafsirHtml(
        '<div lang="ur" class="ur"><p class="ur">ضعیف</p></div>بہتر عمل کی آزمائش کا نام زندگی ہے ٭٭'
        '<div class="ur page-number">صفحہ نمبر890</div><div lang="ur" class="ur"><p class="ur">جیسے اور جگہ ہے <span class="arabic qpc-hafs"> «كَيْفَ تَكْفُرُوْنَ باللّٰهِ»</span> '
        '<span class="reference">[2-البقرة:28]</span> سے</p></div>',
      );
      expect(u[1].kind, TafsirKind.heading);
      expect(u[1].text, 'بہتر عمل کی آزمائش کا نام زندگی ہے');
      expect(u.any((x) => x.text.contains('صفحہ')), isFalse, reason: 'page numbers of the printed book are left out');
      final note = u[2].pieces.firstWhere((r) => r.kind == TafsirRunKind.note);
      expect(note.ref, const TafsirRef(2, 28));
      expect(u[2].pieces.firstWhere((r) => r.kind == TafsirRunKind.arabic).text, '«كَيْفَ تَكْفُرُوْنَ باللّٰهِ»');
    });

    test('the old shape still reads: paragraphs and headings', () {
      final blocks = parseTafsirHtml('<h2>The Meaning</h2><p>First &amp; <b>second</b>.</p><p> </p><div lang="ur"><p>یہ آیت</p></div>');
      expect([for (final b in blocks) b.text], ['The Meaning', 'First & second.', 'یہ آیت']);
      expect(blocks.first.heading, isTrue);
      expect(blocks[1].heading, isFalse);
    });
  });

  group('finding the quoted ayah', () {
    test('a surah named in Urdu or Arabic', () {
      expect(_named('البقرۃ'), 2);
      expect(_named('سورة البقرة'), 2);
      expect(_named('الواقعۃ'), 56);
      expect(_named('الحج'), 22);
      expect(_named('آل عمران'), 3);
      expect(_named('کا'), isNull);
      expect(_named('اور'), isNull);
    });

    test('the ayah a quote is from, in the spelling of another script', () {
      expect(findQuotedAyah(_baqarah, 'وَکُنْتُمْ اَمْوَاتًا فَاَحْیَاکُمْج ثُمَّ یُمِیْتُکُمْ ثُمَّ یُحْیِیْـکُمْ ثُمَّ اِلَـیْہِ تُرْجَعُوْنَ'), 28);
      expect(findQuotedAyah(_baqarah, 'كَيْفَ تَكْفُرُونَ بِاللَّهِ وَكُنتُمْ أَمْوَتًا فَأَحْيَـكُمْ'), 28);
      expect(findQuotedAyah(_waqiah, 'نَحْنُ قَدَّرْنَا بَـیْـنَـکُمُ الْمَوْتَ وَمَا نَحْنُ بِمَسْبُوْقِیْنَ'), 60);
      expect(findQuotedAyah(_waqiah, 'نَحْنُ'), isNull, reason: 'too short to tell');
      expect(findQuotedAyah(_baqarah, 'قُلْ هُوَ اللَّهُ أَحَدٌ اللَّهُ الصَّمَدُ'), isNull, reason: 'not in this surah');
    });
  });

  group('tafseer in Bookmarks', () {
    test('bookmarks stored before this update load as they were, and are written the same way', () async {
      final at = DateTime(2026, 3, 1, 9, 30).millisecondsSinceEpoch;
      final stored = jsonEncode([
        {'s': 2, 'a': 255, 'n': 'Ayat al-Kursi before sleep', 't': at},
        {'s': 67, 'a': 1, 'n': '', 't': at - 1000},
      ]);
      SharedPreferences.setMockInitialValues({'bookmarks': stored});
      final s = Settings();
      await s.load();
      expect(
        [for (final b in s.bookmarks) '${b.surah}:${b.ayah} ${b.note} ${b.at.millisecondsSinceEpoch} ${b.isTafsir}'],
        ['2:255 Ayat al-Kursi before sleep $at false', '67:1  ${at - 1000} false'],
      );
      expect(s.bookmarkOf(2, 255)!.note, 'Ayat al-Kursi before sleep');
      // Saving something else leaves the ayah bookmarks in the old shape.
      s.saveTafsir(159, 67, 2);
      final written = jsonDecode(s.prefs.getString('bookmarks')!) as List;
      expect(written.skip(1), jsonDecode(stored));
      expect(written.first, {'s': 67, 'a': 2, 'n': '', 't': isA<int>(), 'b': 159});
    });

    test('the whole tafseer, chosen lines and a note: one list, newest first, kept', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      s.saveBookmark(67, 2);
      s.saveTafsir(169, 2, 28);
      s.saveTafsir(159, 67, 2, lines: ' موت اِک زندگی کا وقفہ ہے \n\n یعنی آگے چلیں گے دم لے کر ', note: 'Remember this');
      expect([for (final b in s.bookmarks) '${b.book} ${b.surah}:${b.ayah}'], ['159 67:2', '169 2:28', '0 67:2']);
      expect(s.bookmarks.first.lines, 'موت اِک زندگی کا وقفہ ہے\nیعنی آگے چلیں گے دم لے کر');
      // The ayah's own bookmark is not a tafseer one, and the other way round.
      expect(s.bookmarkOf(67, 2)!.isTafsir, isFalse);
      expect(s.bookmarkOf(2, 28), isNull);
      expect(s.tafsirMarksOf(159, 67, 2), hasLength(1));
      // The same lines again: still one, the new note replaces the old.
      s.saveTafsir(159, 67, 2, lines: 'موت اِک زندگی کا وقفہ ہے\nیعنی آگے چلیں گے دم لے کر', note: 'A pause, not an end');
      expect(s.bookmarks, hasLength(3));
      expect(s.bookmarks.first.note, 'A pause, not an end');

      final again = Settings();
      await again.load();
      expect(
        [for (final b in again.bookmarks) '${b.book} ${b.surah}:${b.ayah} ${b.lines.split('\n').length} ${b.note}'],
        ['159 67:2 2 A pause, not an end', '169 2:28 1 ', '0 67:2 1 '],
      );
      again.removeBookmark(67, 2);
      expect(again.bookmarks, hasLength(2), reason: 'removing the ayah leaves its tafseer');
    });

    test('removing and putting back keeps the places', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      s.saveBookmark(1, 1);
      final a = s.saveTafsir(169, 67, 2);
      s.saveBookmark(2, 255);
      final b = s.saveTafsir(169, 67, 2, lines: 'Who created death and life');
      expect([for (final x in s.bookmarks) x.lines.isEmpty ? '${x.surah}:${x.ayah}' : 'lines'], ['lines', '2:255', '67:2', '1:1']);
      final gone = s.removeMarks([a, b]);
      expect([for (final x in s.bookmarks) '${x.surah}:${x.ayah}'], ['2:255', '1:1']);
      s.restoreMarks(gone);
      expect([for (final x in s.bookmarks) x.lines.isEmpty ? '${x.surah}:${x.ayah}' : 'lines'], ['lines', '2:255', '67:2', '1:1']);
      final noted = s.noteMark(s.bookmarks[2], '  First the ayah ');
      expect(s.bookmarks[2].note, 'First the ayah');
      expect(noted.book, 169);
    });

    test('the text size is kept, from -2 to 4', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      expect(s.tafsirZoom, 0);
      s.tafsirZoom = 9;
      expect(s.tafsirZoom, tafsirZoomMax);
      s.tafsirZoom = -1;
      final again = Settings();
      await again.load();
      expect(again.tafsirZoom, -1);
    });
  });
}
