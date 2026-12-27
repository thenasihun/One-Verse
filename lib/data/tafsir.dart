import 'catalog.dart' show ayahCounts;
import 'catalog_choices.dart';

/// Tafsir (commentary) books served by Quran.com, one ayah at a time.
class TafsirBook {
  final int id;
  final String name, author, language; // language: ur, en, ar

  /// The book's name in its own script, for Urdu and Arabic books.
  final String nativeName;
  const TafsirBook(this.id, this.name, this.author, this.language, [this.nativeName = '']);

  bool get rtl => language != 'en';
  bool get urdu => language == 'ur';
  String get languageName => tafsirLanguages[language] ?? language;

  /// Not offered in the app: the admin panel hid it (board/catalog).
  bool get hidden => CatalogChoices.current.hiddenTafsir.contains(id);
}

/// The languages of the books, in the order the picker shows them.
const tafsirLanguages = {'ur': 'Urdu', 'en': 'English', 'ar': 'Arabic'};

const tafsirBooks = [
  TafsirBook(160, 'Tafsir Ibn Kathir', 'Hafiz Ibn Kathir', 'ur', 'تفسیر ابنِ کثیر'),
  TafsirBook(159, 'Bayan ul Quran', 'Dr. Israr Ahmad', 'ur', 'بیان القرآن'),
  TafsirBook(818, 'Tazkir ul Quran', 'Maulana Wahiduddin Khan', 'ur', 'تذکیر القرآن'),
  TafsirBook(157, 'Fi Zilal al-Quran', 'Sayyid Qutb', 'ur', 'فی ظلال القرآن'),
  TafsirBook(169, 'Ibn Kathir (Abridged)', 'Hafiz Ibn Kathir', 'en'),
  TafsirBook(168, "Ma'arif al-Qur'an", 'Mufti Muhammad Shafi', 'en'),
  TafsirBook(817, 'Tazkirul Quran', 'Maulana Wahiduddin Khan', 'en'),
  TafsirBook(16, 'Tafsir al-Muyassar', 'King Fahd Complex', 'ar', 'التفسير الميسر'),
  TafsirBook(91, "Tafsir al-Sa'di", "Abdur-Rahman al-Sa'di", 'ar', 'تفسير السعدي'),
];

/// The books the app offers, in the picker's order: all but those the admin
/// panel hid (board/catalog). The picker, the first book and the reader's own
/// choice all come from here.
List<TafsirBook> shownTafsirBooks() => [
  for (final b in tafsirBooks)
    if (!b.hidden) b,
];

/// The shown books in [language], in order.
List<TafsirBook> shownTafsirBooksIn(String language) => [
  for (final b in shownTafsirBooks())
    if (b.language == language) b,
];

TafsirBook tafsirById(int id) => tafsirBooks.firstWhere((b) => b.id == id, orElse: () => tafsirBooks.first);

/// The book for a translation's language: Urdu for Urdu readers, Arabic for
/// Arabic, English otherwise. The admin panel may have hidden it; [tafsirFor]
/// then opens another.
int defaultTafsirFor(String translationId) {
  final lang = translationId.split('.').first;
  final want = lang == 'ur' || lang == 'ar' ? lang : 'en';
  return tafsirBooks.firstWhere((b) => b.language == want).id;
}

/// The book to open: the reader's choice ([chosen], 0 for none) while it is
/// shown, otherwise the book for their translation's language, another shown
/// book in that language, or the first shown book.
TafsirBook tafsirFor(int chosen, String translationId) {
  final shown = shownTafsirBooks();
  final lang = tafsirById(defaultTafsirFor(translationId));
  for (final b in shown) {
    if (b.id == chosen) return b;
  }
  if (!lang.hidden) return lang;
  return shown.firstWhere((b) => b.language == lang.language, orElse: () => shown.isEmpty ? lang : shown.first);
}

// ---------------------------------------------------------------- blocks

enum TafsirKind {
  /// A paragraph.
  text,

  /// A heading.
  heading,

  /// A short line over a heading or an ayah ("Which was revealed in
  /// Makkah", "آیت 2").
  kicker,

  /// Arabic quoted on its own: an ayah or a hadith, with its meaning and,
  /// when the book names it, the ayah it is from.
  quote,

  /// Lines of poetry, one per line.
  poem,
}

/// How a piece of a paragraph reads.
enum TafsirRunKind {
  plain,

  /// Arabic quoted inside the sentence: an ayah, a hadith or a word.
  arabic,

  /// The source of a hadith or a reference, set smaller.
  note,
}

class TafsirRun {
  final String text;
  final TafsirRunKind kind;

  /// The ayah a note names, such as [2-البقرة:28].
  final TafsirRef? ref;
  const TafsirRun(this.text, [this.kind = TafsirRunKind.plain, this.ref]);
}

/// The ayah a quote is from. [ayah] is null when the book names only the
/// surah; it is then looked up in the surah's text ([findQuotedAyah]).
class TafsirRef {
  final int surah;
  final int? ayah;

  /// The last ayah, when the book names a range (10:96-97).
  final int? to;
  const TafsirRef(this.surah, [this.ayah, this.to]);
  @override
  bool operator ==(Object other) => other is TafsirRef && other.surah == surah && other.ayah == ayah && other.to == to;
  @override
  int get hashCode => Object.hash(surah, ayah, to);

  /// "2:28", "10:96–97", or "2" for a surah alone.
  @override
  String toString() => ayah == null
      ? '$surah'
      : to == null
      ? '$surah:$ayah'
      : '$surah:$ayah–$to';
}

/// One block of commentary.
class TafsirBlock {
  final TafsirKind kind;

  /// The block's text: a paragraph, a heading, a quote's Arabic, or a
  /// poem's lines (one per line).
  final String text;

  /// A paragraph's pieces; one plain run when null.
  final List<TafsirRun>? runs;

  /// A quote's meaning, as the book gives it.
  final String? meaning;

  /// The ayah a quote is from, when the book says.
  final TafsirRef? ref;

  /// A reference the book gives that is not a surah name the app knows: shown
  /// as written.
  final String? source;

  const TafsirBlock(this.kind, this.text, {this.runs, this.meaning, this.ref, this.source});

  bool get heading => kind == TafsirKind.heading;
  List<String> get lines => text.split('\n');
  List<TafsirRun> get pieces => runs ?? [TafsirRun(text)];
}

/// The commentary for one ayah. [verses] are the ayah keys it explains
/// together (some books explain a group of ayahs at once).
class TafsirEntry {
  final List<TafsirBlock> blocks;
  final List<String> verses;
  const TafsirEntry(this.blocks, this.verses);

  bool get isEmpty => blocks.isEmpty;

  /// The first and last ayah of surah [surah] this commentary explains,
  /// with [ayah] in the range in any case.
  (int, int) range(int surah, int ayah) {
    var from = ayah, to = ayah;
    for (final k in verses) {
      final p = k.split(':');
      if (p.length != 2 || p.first != '$surah') continue;
      final a = int.tryParse(p.last);
      if (a == null) continue;
      if (a < from) from = a;
      if (a > to) to = a;
    }
    return (from, to);
  }
}

// ---------------------------------------------------------------- parsing

const _hOpen = '\u0001', _hClose = '\u0002', _arOpen = '\u0003', _arClose = '\u0004', _noteOpen = '\u0005', _noteClose = '\u0006';

/// Where the book left two spaces: between the half-lines of a couplet.
const _gap = '\u0007';

/// Turns the HTML the API returns into blocks: paragraphs, headings, quoted
/// ayahs with their meaning and reference, and poetry. [surahNamed] finds a
/// surah by its Arabic or Urdu name, so a reference such as "البقرۃ" after a
/// quote becomes a link; without it such names stay text.
List<TafsirBlock> parseTafsirHtml(String html, {int? Function(String name)? surahNamed}) {
  // Mark block boundaries, keeping whether the block was a heading, and the
  // spans the books mark as Arabic or as a reference.
  var s = html
      .replaceAll(RegExp(r'<div[^>]*page-number[^>]*>.*?</div>', caseSensitive: false, dotAll: true), '\n')
      .replaceAllMapped(
        RegExp(r'<span[^>]*class="[^"]*\barabic\b[^"]*"[^>]*>(.*?)</span>', caseSensitive: false, dotAll: true),
        (m) => '$_arOpen${m[1]}$_arClose',
      )
      .replaceAllMapped(
        RegExp(r'<span[^>]*class="[^"]*\breference\b[^"]*"[^>]*>(.*?)</span>', caseSensitive: false, dotAll: true),
        (m) => '$_noteOpen${m[1]}$_noteClose',
      )
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAllMapped(RegExp(r'<h[1-6][^>]*>', caseSensitive: false), (_) => '\n$_hOpen')
      .replaceAll(RegExp(r'</h[1-6]>', caseSensitive: false), '$_hClose\n')
      .replaceAll(RegExp(r'</?(p|div|li|ul|ol|blockquote)[^>]*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '');
  s = _decodeEntities(s);
  final raw = <(String, bool)>[];
  for (final line in s.split('\n')) {
    final heading = line.contains(_hOpen) || line.contains(_hClose);
    final text = line
        .replaceAll(RegExp('[$_hOpen$_hClose]'), '')
        .replaceAll(RegExp(r'[ \t\u00A0\u200F\u200E]{2,}'), _gap)
        .replaceAll(RegExp(r'[ \t\u00A0\u200F\u200E]'), ' ')
        .trim();
    if (_visible(text).isEmpty) continue;
    raw.add((text, heading && _visible(text).length < 160));
  }
  final latin = _isLatinBook(raw);
  final out = <TafsirBlock>[];
  for (var i = 0; i < raw.length; i++) {
    final (text, heading) = raw[i];
    if (heading) {
      out.add(TafsirBlock(TafsirKind.heading, _visible(text)));
      continue;
    }
    if (latin && _mostlyArabic(_visible(text))) {
      // Arabic on its own line in an English book: a quote. Lines in a row
      // are one quote (a hadith is often split); the line after it starts
      // with its meaning in brackets, and may give the ayah.
      final arabic = [_visible(text)];
      while (i + 1 < raw.length && !raw[i + 1].$2 && _mostlyArabic(_visible(raw[i + 1].$1))) {
        arabic.add(_visible(raw[++i].$1));
      }
      String? meaning;
      TafsirRef? ref;
      if (i + 1 < raw.length && !raw[i + 1].$2) {
        final next = _visible(raw[i + 1].$1);
        final m = _leadingMeaning(next);
        if (m != null) {
          i++;
          (meaning, ref) = _meaningRef(next.substring(0, m));
          var rest = next.substring(m);
          if (ref == null) {
            final r = RegExp(r'^\s*\(?\s*(\d{1,3})\s*:\s*(\d{1,3})(?:\s*-\s*(\d{1,3}))?\s*\)?').firstMatch(rest);
            if (r != null) {
              ref = _ref(int.parse(r[1]!), int.parse(r[2]!), r[3] == null ? null : int.parse(r[3]!));
              if (ref != null) rest = rest.substring(r.end);
            }
          }
          out.add(TafsirBlock(TafsirKind.quote, arabic.join(' '), meaning: meaning, ref: ref));
          rest = rest.replaceFirst(RegExp(r'^[\s.,;]+'), '');
          if (rest.isNotEmpty) out.addAll(_paragraph(rest, latin: true, surahNamed: surahNamed));
          continue;
        }
      }
      out.add(TafsirBlock(TafsirKind.quote, arabic.join(' ')));
      continue;
    }
    if (latin) {
      // An English paragraph that opens with an ayah and its meaning in
      // brackets: خَلَقَ الْمَوْتَ (…who created death and life…67:2) Out of…
      final lead = RegExp(r'^([\u0600-\u06FF][\u0600-\u06FF\s]*[\u0600-\u06FF])\s*(?=\()').firstMatch(_visible(text));
      if (lead != null && lead[1]!.trim().split(RegExp(r'\s+')).length >= 2) {
        final after = _visible(text).substring(lead.end);
        final m = _leadingBrackets(after);
        if (m != null) {
          final (meaning, ref) = _meaningRef(after.substring(0, m));
          out.add(TafsirBlock(TafsirKind.quote, lead[1]!.trim(), meaning: meaning, ref: ref));
          final rest = after.substring(m).replaceFirst(RegExp(r'^[\s.,;]+'), '');
          if (rest.isNotEmpty) out.addAll(_paragraph(rest, latin: true, surahNamed: surahNamed));
          continue;
        }
      }
    }
    out.addAll(_paragraph(text, latin: latin, surahNamed: surahNamed));
  }
  // A heading right before another is the line over it.
  for (var i = 0; i + 1 < out.length; i++) {
    if (out[i].kind == TafsirKind.heading && out[i + 1].kind == TafsirKind.heading) {
      out[i] = TafsirBlock(TafsirKind.kicker, out[i].text);
    }
  }
  return out;
}

/// The text without the marks the parser added.
String _visible(String s) => s.replaceAll(RegExp('[$_arOpen$_arClose$_noteOpen$_noteClose]'), '').replaceAll(_gap, ' ').trim();

final _arabicLetter = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');
final _latinLetter = RegExp(r'[A-Za-z]');

bool _mostlyArabic(String s) {
  final ar = _arabicLetter.allMatches(s).length, la = _latinLetter.allMatches(s).length;
  return ar > 0 && ar >= 4 * la;
}

/// Whether the book is written in a Latin script (English): its paragraphs
/// have more Latin letters than Arabic ones overall.
bool _isLatinBook(List<(String, bool)> raw) {
  var ar = 0, la = 0;
  for (final (t, _) in raw) {
    ar += _arabicLetter.allMatches(t).length;
    la += _latinLetter.allMatches(t).length;
  }
  return la > ar;
}

/// The length of the meaning [s] starts with: bracketed "(…(…)…)", or a
/// short line in quotes ('…' as Ma'arif al-Qur'an writes it); or null.
int? _leadingMeaning(String s) {
  final b = _leadingBrackets(s);
  if (b != null) return b;
  if (s.length < 400 && RegExp(r'''^['‘“"].*['’”"]$''', dotAll: true).hasMatch(s)) return s.length;
  return null;
}

/// A meaning and the ayah it names at its end ("…life...67:2)", "[ 6:122]").
(String, TafsirRef?) _meaningRef(String m) {
  for (final re in [
    RegExp(r'\s*\[\s*(\d{1,3})\s*:\s*(\d{1,3})(?:\s*-\s*(\d{1,3}))?\s*\]\s*'),
    RegExp(r'(?<=\.\.\.|\s)(\d{1,3})\s*:\s*(\d{1,3})(?:\s*-\s*(\d{1,3}))?(?=\)$)'),
  ]) {
    final r = re.allMatches(m).lastOrNull;
    if (r == null) continue;
    final ref = _ref(int.parse(r[1]!), int.parse(r[2]!), r[3] == null ? null : int.parse(r[3]!));
    if (ref == null) continue;
    final rest = (m.substring(0, r.start) + m.substring(r.end)).replaceAll(RegExp(r'''\s+(?=[)'’”"]$)'''), '');
    return (rest, ref);
  }
  return (m, null);
}

/// The length of the bracketed text [s] starts with, "(…(…)…)", or null.
int? _leadingBrackets(String s) {
  if (!s.startsWith('(')) return null;
  var depth = 0;
  for (var i = 0; i < s.length; i++) {
    if (s[i] == '(') depth++;
    if (s[i] == ')' && --depth == 0) return i + 1;
  }
  return null;
}

TafsirRef? _ref(int surah, int? ayah, [int? to]) {
  if (surah < 1 || surah > 114) return null;
  final n = ayahCounts[surah - 1];
  if (ayah != null && (ayah < 1 || ayah > n)) return null;
  return TafsirRef(surah, ayah, to != null && ayah != null && to > ayah && to <= n ? to : null);
}

const _poemMark = '[\u060E\u0602]'; // ؎ and ؂, which Urdu books put before a couplet

/// One paragraph of text, split where it quotes an ayah on its own ({…}
/// with its meaning, or after a colon), and where it quotes poetry (؎).
List<TafsirBlock> _paragraph(String text, {required bool latin, int? Function(String name)? surahNamed}) {
  final out = <TafsirBlock>[];
  var runs = <TafsirRun>[];
  void flush() {
    runs = _tidy(runs);
    if (runs.isEmpty) return;
    var t = runs.map((r) => r.text).join().trim();
    // "آیت 2" alone, before the ayah it names; a short line ending ٭٭ is a
    // heading in Tafsir Ibn Kathir (Urdu).
    final stars = RegExp(r'\s*٭٭\s*$');
    final kind = RegExp(r'^آیت\s*\d+$').hasMatch(t)
        ? TafsirKind.kicker
        : (stars.hasMatch(t) && t.length < 120) || (latin && _looksLikeTitle(t) && runs.length == 1)
        ? TafsirKind.heading
        : TafsirKind.text;
    if (kind == TafsirKind.heading) t = t.replaceFirst(stars, '');
    out.add(TafsirBlock(kind, t, runs: kind == TafsirKind.text && runs.any((r) => r.kind != TafsirRunKind.plain) ? runs : null));
    runs = [];
  }

  void plain(String t) {
    if (t.isEmpty) return;
    // Poetry: from the mark to the "!" that ends the couplet, or the next mark.
    final parts = t.split(RegExp(_poemMark));
    for (var i = 0; i < parts.length; i++) {
      var p = parts[i];
      if (i > 0) {
        final end = p.indexOf('!');
        final verse = (end < 0 ? p : p.substring(0, end)).trim();
        p = end < 0 ? '' : p.substring(end + 1);
        if (verse.isNotEmpty) {
          flush();
          out.add(TafsirBlock(TafsirKind.poem, _couplet(verse)));
        }
      }
      p = p.replaceAll(_gap, ' ');
      if (p.isNotEmpty) runs.addAll(latin ? _arabicRuns(p) : [TafsirRun(p)]);
    }
  }

  // The books' own marks first: Arabic spans and references.
  final marked = RegExp('$_arOpen(.*?)$_arClose|$_noteOpen(.*?)$_noteClose', dotAll: true);
  var at = 0;
  for (final m in marked.allMatches(text)) {
    _braces(text.substring(at, m.start), (r) => runs.add(r), out, flush, plain, surahNamed);
    if (m[1] != null) {
      runs.add(TafsirRun(m[1]!.trim().replaceAll(RegExp(r'^\{\s*|\s*\}$'), ''), TafsirRunKind.arabic));
    } else {
      final note = m[2]!.trim();
      // [2-البقرة:28], [ 112-الاخلاص: 1 ]
      final r = RegExp(r'^\[\s*(\d{1,3})\s*-\s*[^:\]]+:\s*(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?\s*\]$').firstMatch(note);
      runs.add(TafsirRun(note, TafsirRunKind.note, r == null ? null : _ref(int.parse(r[1]!), int.parse(r[2]!), r[3] == null ? null : int.parse(r[3]!))));
    }
    at = m.end;
  }
  _braces(text.substring(at), (r) => runs.add(r), out, flush, plain, surahNamed);
  flush();
  return out;
}

/// Splits [t] at its {…} quotes. A quote followed by its meaning (”…“), or
/// standing alone after a colon, becomes a quote block; one inside a
/// sentence stays in it, set as Arabic. A surah name after a quote is its
/// reference.
void _braces(
  String t,
  void Function(TafsirRun) add,
  List<TafsirBlock> out,
  void Function() flush,
  void Function(String) plain,
  int? Function(String name)? surahNamed,
) {
  final re = RegExp(r'\{([^{}]*)\}');
  while (true) {
    final m = re.firstMatch(t);
    if (m == null) return plain(t);
    final before = t.substring(0, m.start);
    final arabic = m[1]!.trim().replaceAll(RegExp(r'[۔.]+$'), '').trim();
    var after = t.substring(m.end);
    TafsirRef? ref;
    String? refText;
    // A surah name, maybe with ": 5", right after the quote.
    final words = RegExp(r'^\s*((?:[^\s۔،؛؟:：”“!.,\d(){}]+\s?){1,3})').firstMatch(after);
    if (words != null && surahNamed != null) {
      final ws = words[1]!.trim().split(RegExp(r'\s+'));
      for (var n = ws.length; n >= 1 && ref == null; n--) {
        final s = surahNamed(ws.take(n).join(' '));
        if (s == null) continue;
        var take = after.indexOf(ws[n - 1]) + ws[n - 1].length;
        int? ayah;
        final num = RegExp(r'^\s*[:：]\s*(\d{1,3})').firstMatch(after.substring(take));
        if (num != null) {
          ayah = int.parse(num[1]!);
          take += num.end;
        }
        ref = _ref(s, ayah);
        if (ref != null) {
          refText = after.substring(0, take).trim();
          after = after.substring(take);
        }
      }
    }
    var endsSentence = false;
    final stop = RegExp(r'^\s*۔').firstMatch(after);
    if (stop != null) {
      endsSentence = true;
      after = after.substring(stop.end);
    }
    String? meaning;
    final mm = RegExp(r'^\s*(”[^“”]*“)').firstMatch(after);
    if (mm != null) {
      meaning = mm[1]!.trim();
      after = after.substring(mm.end);
    }
    final atStart = before.trim().isEmpty || RegExp(r'[:：۔!؟]\s*$').hasMatch(before);
    plain(before);
    if (arabic.isNotEmpty && (meaning != null || atStart && (endsSentence || after.trim().isEmpty))) {
      flush();
      out.add(TafsirBlock(TafsirKind.quote, arabic, meaning: meaning, ref: ref));
      // A full stop after the meaning belongs to it.
      after = after.replaceFirst(RegExp(r'^\s*[۔.]'), '');
    } else {
      if (arabic.isNotEmpty) add(TafsirRun(' $arabic ', TafsirRunKind.arabic));
      if (refText != null) add(TafsirRun(' $refText', TafsirRunKind.note));
      after = '${endsSentence ? '۔' : ''}${meaning != null ? ' $meaning' : ''}$after';
    }
    t = after;
  }
}

/// Two half-lines of a couplet: split where the book left two spaces, else
/// at the space nearest the middle.
String _couplet(String verse) {
  final two = verse.indexOf(_gap);
  if (two > 0) return '${verse.substring(0, two).trim()}\n${verse.substring(two + 1).replaceAll(_gap, ' ').trim()}';
  final words = verse.split(RegExp(r'\s+'));
  if (words.length < 4) return verse;
  final half = verse.length / 2;
  // No half-line starts or ends with a mark such as ‘.
  bool word(String w) => RegExp(r'[\u0621-\u064A\u066E-\u06D3\u06D5-\u06FF]').hasMatch(w);
  var best = -1, bestGap = double.infinity;
  var pos = 0;
  for (var i = 0; i < words.length - 1; i++) {
    pos += words[i].length + (i > 0 ? 1 : 0);
    if (!word(words[i]) || !word(words[i + 1])) continue;
    final gap = (pos - half).abs();
    if (gap < bestGap) {
      bestGap = gap;
      best = i;
    }
  }
  if (best < 0) return verse;
  return '${words.take(best + 1).join(' ')}\n${words.skip(best + 1).join(' ')}';
}

/// Arabic words inside an English sentence, as Arabic runs.
List<TafsirRun> _arabicRuns(String t) {
  final re = RegExp(
    r'[\u0600-\u06FF\uFB50-\uFDFF\uFE70-\uFEFF][\u0600-\u06FF\uFB50-\uFDFF\uFE70-\uFEFF\u200C\u200D ]*[\u0600-\u06FF\uFB50-\uFDFF\uFE70-\uFEFF]|[\u0600-\u06FF]',
  );
  final out = <TafsirRun>[];
  var at = 0;
  for (final m in re.allMatches(t)) {
    // ﷺ and ؓ alone are honourifics in the sentence, not quotes.
    if (_arabicLetter.allMatches(m[0]!).length < 2) continue;
    if (m.start > at) out.add(TafsirRun(t.substring(at, m.start)));
    out.add(TafsirRun(m[0]!, TafsirRunKind.arabic));
    at = m.end;
  }
  if (at < t.length) out.add(TafsirRun(t.substring(at)));
  return out;
}

/// Joins runs of one kind and trims the ends.
List<TafsirRun> _tidy(List<TafsirRun> runs) {
  final out = <TafsirRun>[];
  for (final r in runs) {
    if (r.text.isEmpty) continue;
    if (out.isNotEmpty && out.last.kind == r.kind && out.last.ref == null && r.ref == null) {
      out[out.length - 1] = TafsirRun(out.last.text + r.text, r.kind);
    } else {
      out.add(r);
    }
  }
  while (out.isNotEmpty && out.first.text.trim().isEmpty) {
    out.removeAt(0);
  }
  while (out.isNotEmpty && out.last.text.trim().isEmpty) {
    out.removeLast();
  }
  TafsirRun edit(TafsirRun r, String t) => TafsirRun(t, r.kind, r.ref);
  if (out.isEmpty) return out;
  out[0] = edit(out.first, out.first.text.trimLeft());
  out[out.length - 1] = edit(out.last, out.last.text.trimRight());
  return [for (final r in out) edit(r, r.text.replaceAll(RegExp(r' {2,}'), ' '))];
}

/// A short English line with no full stop, such as "The Reality of Life and
/// Death": a heading the book wrote as a paragraph.
bool _looksLikeTitle(String t) {
  if (t.length > 70 || !RegExp(r'^[A-Z]').hasMatch(t)) return false;
  if (RegExp(r'''[.:;,?!)"'”’]$''').hasMatch(t)) return false;
  final words = t.split(RegExp(r'\s+'));
  return words.length >= 2 && words.length <= 9 && !_arabicLetter.hasMatch(t);
}

String _decodeEntities(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m[1]!)))
    .replaceAll('&amp;', '&');

// ---------------------------------------------------------------- finding a quoted ayah

/// Arabic reduced to its letters, one form each: no harakat or Quranic
/// marks, hamza seats, taa marbuta, Urdu kaf, yaa and haa as the Arabic
/// ones. Words stay apart.
String bareArabic(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    if ((r >= 0x0610 && r <= 0x061A) || (r >= 0x064B && r <= 0x065F) || r == 0x0670 || r == 0x0640 || (r >= 0x06D6 && r <= 0x06ED)) continue;
    final c = switch (r) {
      0x0671 || 0x0623 || 0x0625 || 0x0622 || 0x0672 || 0x0673 => 0x0627, // alifs
      0x0649 || 0x06CC || 0x06D2 || 0x0626 || 0x06D3 => 0x064A, // yaa
      0x06A9 => 0x0643, // kaf
      0x06C1 || 0x06C3 || 0x0629 || 0x06BE || 0x06D5 => 0x0647, // haa, taa marbuta
      0x0624 => 0x0648, // waw
      _ => r,
    };
    if ((c >= 0x0621 && c <= 0x064A) || c == 0x0679 || c == 0x0688 || c == 0x0691 || c == 0x06BA) {
      out.writeCharCode(c);
    } else {
      out.write(' ');
    }
  }
  return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// A word as compared: its bare letters without alif, which the scripts
/// write or leave out (السموت, السماوات).
String _key(String w) => bareArabic(w).replaceAll('\u0627', '');

/// The surah called [name] (Arabic or Urdu spelling, with or without
/// "سورة"), from [arabicNames] in surah order.
int? surahByName(List<String> arabicNames, String name) {
  String norm(String s) {
    var b = bareArabic(s).replaceFirst(RegExp(r'^سوره\s*'), '');
    b = b.replaceAll(' ', '');
    return b.startsWith('ال') ? b.substring(2) : b;
  }

  final want = norm(name);
  if (want.length < 2) return null;
  for (var i = 0; i < arabicNames.length; i++) {
    if (norm(arabicNames[i]) == want) return i + 1;
  }
  return null;
}

/// The ayah of a surah ([ayahWords], one word list per ayah) that [quote]
/// is taken from, or null when it is too short to tell or no one ayah
/// matches clearly. Up to one letter more on a word is allowed (some books
/// write the pause sign as a letter: فاحیاکمج).
int? findQuotedAyah(List<List<String>> ayahWords, String quote) {
  final q = [
    for (final w in bareArabic(quote).split(' '))
      if (_key(w).length >= 2) _key(w),
  ];
  if (q.length < 3) return null;
  bool same(String a, String b) =>
      a == b || (a.length >= 3 && b.length >= 3 && ((a.startsWith(b) && a.length - b.length == 1) || (b.startsWith(a) && b.length - a.length == 1)));
  int score(Set<String> words) => q.where((w) => words.any((x) => same(w, x))).length;
  final need = (q.length * 0.7).ceil();
  for (final span in [1, 2]) {
    int? best;
    var bestScore = 0, ties = 0;
    for (var i = 0; i + span <= ayahWords.length; i++) {
      final words = {
        for (var j = i; j < i + span; j++)
          for (final w in ayahWords[j]) _key(w),
      };
      final s = score(words);
      if (s > bestScore) {
        bestScore = s;
        best = i + 1;
        ties = 0;
      } else if (s == bestScore && s > 0) {
        ties++;
      }
    }
    if (best != null && bestScore >= need) return ties == 0 ? best : null;
  }
  return null;
}
