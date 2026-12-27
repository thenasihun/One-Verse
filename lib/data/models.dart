import 'package:flutter/foundation.dart';

import 'catalog_choices.dart';

/// A Quran script is a text field paired with the font it was encoded for.
enum QuranScript {
  hafs('Madani · KFGQPC Hafs', 'Madani', 'UthmanicHafs', 2.15, 1.0,
      'King Fahd Complex text in its own Hafs font. Same look as the printed Madinah Mushaf.'),
  indopak('IndoPak · Nastaleeq', 'IndoPak', 'IndoPakNastaleeq', 2.35, 0.98,
      'The South Asian style most readers in Pakistan and India learned from.'),
  tajweed('Tajweed colours', 'Tajweed', 'AmiriQuran', 2.2, 1.0, 'Uthmani text with colour-coded tajweed rules.'),
  uthmani('Uthmani · Amiri Quran', 'Uthmani', 'AmiriQuran', 2.2, 1.0, 'Uthmani text in the Amiri Quran font.'),
  simple('Simple · Naskh', 'Simple', 'ScheherazadeNew', 1.9, 1.06,
      'Modern spelling without Uthmani marks. Easiest for new readers.');

  final String title, short, fontFamily, note;
  final double lineHeight, scale;
  const QuranScript(this.title, this.short, this.fontFamily, this.lineHeight, this.scale, this.note);

  static QuranScript byName(String? n) => values.firstWhere((s) => s.name == n, orElse: () => hafs);
}

/// Rukus in each surah, 556 in all (Tanzil's division, as served by
/// alquran.cloud's /v1/meta).
const rukuCounts = <int>[
  1, 40, 20, 24, 16, 20, 24, 10, 16, 11, 10, 12, 6, 7, 6, 16, 12, 12, 6, 8,
  7, 10, 6, 9, 6, 11, 7, 8, 7, 6, 3, 3, 9, 6, 5, 5, 5, 5, 8, 9,
  6, 5, 7, 3, 4, 4, 4, 4, 2, 3, 3, 2, 3, 3, 3, 3, 4, 3, 3, 2,
  2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
];

@immutable
class SurahInfo {
  final int number, ayahs;
  final String nameAr, nameEn, meaning;
  final bool meccan;
  const SurahInfo(this.number, this.nameAr, this.nameEn, this.meaning, this.ayahs, this.meccan);

  String get type => meccan ? 'Meccan' : 'Medinan';

  /// Makki or Madani, as the player and the ayah list show it.
  String get place => meccan ? 'Makki' : 'Madani';

  /// Rukus (sections) in this surah.
  int get rukus => rukuCounts[number - 1];

  /// The Arabic name as a title shows it, without harakat, Quranic marks or
  /// tatweel, and with a plain alif for alif wasla: ٱلْمُلْك becomes الملك.
  /// An alif carrying a maddah sign is the letter alif madda: آل عمران.
  String get nameArPlain {
    final out = StringBuffer();
    final runes = nameAr.runes.toList();
    for (var i = 0; i < runes.length; i++) {
      final r = runes[i];
      if (r == 0x0627 && i + 1 < runes.length && runes[i + 1] == 0x0653) {
        out.writeCharCode(0x0622);
        i++;
        continue;
      }
      if ((r >= 0x064B && r <= 0x065F) || r == 0x0670 || r == 0x0640 || (r >= 0x06D6 && r <= 0x06ED)) continue;
      out.writeCharCode(r == 0x0671 ? 0x0627 : r);
    }
    return out.toString().trim();
  }

  factory SurahInfo.fromJson(Map<String, dynamic> j) => SurahInfo(
        j['number'] as int,
        (j['name'] as String).replaceAll('سُورَةُ ', '').replaceAll('سورة ', ''),
        j['englishName'] as String,
        j['englishNameTranslation'] as String,
        j['numberOfAyahs'] as int,
        j['revelationType'] == 'Meccan',
      );
}

/// One ayah's words in every script. Word lists share Quran.com word positions,
/// which are also the positions used by the word timings.
@immutable
class VerseText {
  final int ayah, page, juz;
  final Map<QuranScript, List<String>> words;
  const VerseText(this.ayah, this.page, this.juz, this.words);

  List<String> of(QuranScript s) => words[s] ?? words[QuranScript.uthmani] ?? const [];
  String plain([QuranScript s = QuranScript.uthmani]) =>
      of(s).join(' ').replaceAll(RegExp(r'<[^>]+>'), '');
  int get wordCount => of(QuranScript.hafs).length;

  Map<String, dynamic> toJson() => {
        'a': ayah,
        'p': page,
        'j': juz,
        'w': {for (final e in words.entries) e.key.name: e.value},
      };

  factory VerseText.fromJson(Map<String, dynamic> j) => VerseText(
        j['a'] as int,
        j['p'] as int? ?? 0,
        j['j'] as int? ?? 0,
        {
          for (final e in (j['w'] as Map).entries)
            QuranScript.byName(e.key as String): List<String>.from(e.value as List)
        },
      );
}

enum TimingKind { qdc, github, mp3quran, measured, ayahFiles, hosted }

/// Where a reciter's full-surah audio and timings come from.
@immutable
class TimingSource {
  final TimingKind kind;
  final int? qdcId;
  final String? slug; // baklarrrr reciter slug or 'luhaidan'
  final String? server; // mp3quran folder, files are 001.mp3 … 114.mp3; measured: the file
  final int? read; // mp3quran ayah-timing id; null = no timings published
  final List<int>? ends; // measured: where each ayah ends, in ms
  final int startMs; // measured: where the first ayah starts
  const TimingSource.qdc(int id)
      : kind = TimingKind.qdc,
        qdcId = id,
        slug = null,
        server = null,
        read = null,
        ends = null,
        startMs = 0;
  const TimingSource.github(String s)
      : kind = TimingKind.github,
        qdcId = null,
        slug = s,
        server = null,
        read = null,
        ends = null,
        startMs = 0;

  /// mp3quran.net full surahs, with ayah (not word) timings when [read] is set.
  const TimingSource.mp3quran(String folder, {this.read})
      : kind = TimingKind.mp3quran,
        qdcId = null,
        slug = null,
        server = folder,
        ends = null,
        startMs = 0;

  /// One full-surah file at [url] whose ayah times are kept in the app.
  const TimingSource.measured(String url, {required this.startMs, required List<int> this.ends})
      : kind = TimingKind.measured,
        qdcId = null,
        slug = null,
        server = url,
        read = null;

  /// No full-surah file: the reciter's ayah files are played instead.
  const TimingSource.ayahFiles()
      : kind = TimingKind.ayahFiles,
        qdcId = null,
        slug = null,
        server = null,
        read = null,
        ends = null,
        startMs = 0;

  /// Word timings on our data site, `timings/{folder}/{surah}.json` in
  /// Quran.com's shape, for the file of Quran.com recitation [id] as it is
  /// now. The file's address is in them.
  const TimingSource.hosted(String folder, int id)
      : kind = TimingKind.hosted,
        qdcId = id,
        slug = folder,
        server = null,
        read = null,
        ends = null,
        startMs = 0;
}

@immutable
class Reciter {
  final String id, name, initials, style;
  final String? ayahEdition; // alquran.cloud ayah-by-ayah edition, or a key of ayahFilePatterns
  final TimingSource? timing;
  final String? quranHubId;
  final String? language; // set for translation voices
  final String? textEdition; // translation text that matches a translation voice

  /// Surahs that play another recording than [timing], each with timings
  /// measured on that recording (see the notes in catalog.dart).
  final Map<int, TimingSource> replaced;

  /// Surahs that play Quran.com's file with the word timings on our data site
  /// (QUL's, made for the file as it is now). [replaced] plays when the site
  /// cannot be reached and they are not on the phone yet.
  final Set<int> hosted;

  /// Reciters heard together in one recording (Sudais and Shuraim): their
  /// photos stand for it. Empty for a single reciter.
  final List<String> voices;

  /// A translation read in the same recording after each passage ('Urdu').
  final String? alsoReads;

  /// Surahs the recording has; null means all 114.
  final Set<int>? surahs;
  const Reciter({
    required this.id,
    required this.name,
    required this.initials,
    this.style = 'Murattal',
    this.ayahEdition,
    this.timing,
    this.quranHubId,
    this.language,
    this.textEdition,
    this.replaced = const {},
    this.hosted = const {},
    this.voices = const [],
    this.alsoReads,
    this.surahs,
  });

  /// Whether there is a recording of surah [n].
  bool has(int n) => surahs == null || surahs!.contains(n);

  /// How many surahs were recorded: 114 unless [surahs] says fewer.
  int get surahCount => surahs?.length ?? 114;

  /// Not offered in the app: the admin panel hid it (board/catalog). A
  /// reciter and a translation voice have ids of their own kinds.
  bool get hidden => CatalogChoices.current.hiddenReciters.contains(id) || CatalogChoices.current.hiddenVoices.contains(id);

  /// Which recording plays surah [n]: the admin panel's choice where this
  /// surah can have it, else the catalog's.
  AudioUse useIn(int n) {
    final use = CatalogChoices.current.useOf(id, n);
    return use != AudioUse.catalog && offers(n, use) ? use : builtIn(n);
  }

  /// The catalog's recording of surah [n].
  AudioUse builtIn(int n) => hosted.contains(n)
      ? AudioUse.qul
      : replaced.containsKey(n)
          ? AudioUse.replacement
          : AudioUse.quranCom;

  /// Whether surah [n] can play [use]. Our own timings are for Quran.com's
  /// files only, and a replacement is only where the catalog has one.
  bool offers(int n, AudioUse use) => switch (use) {
        AudioUse.catalog => true,
        AudioUse.quranCom => timing != null,
        AudioUse.qul => timing?.kind == TimingKind.qdc,
        AudioUse.replacement => replaced.containsKey(n),
      };

  /// Where the recording [use] of surah [n] and its timings come from.
  TimingSource? sourceOf(int n, AudioUse use) => switch (use) {
        AudioUse.catalog => sourceOf(n, builtIn(n)),
        AudioUse.quranCom => timing,
        AudioUse.qul => TimingSource.hosted(id, timing!.qdcId!),
        AudioUse.replacement => replaced[n],
      };

  /// Where the recording of surah [n] and its timings come from.
  TimingSource? timingFor(int n) => sourceOf(n, useIn(n));

  /// What plays surah [n] when our own timings cannot be had: the site cannot
  /// be reached (or lacks the file) and they are not on the phone. The
  /// recording that played before them. Null for every other recording.
  AudioUse? fallbackIn(int n) => useIn(n) != AudioUse.qul
      ? null
      : replaced.containsKey(n)
          ? AudioUse.replacement
          : AudioUse.quranCom;

  /// Names the recording of surah [n] in caches and file names.
  String recordingName(int n) => nameOf(n, useIn(n));

  /// Each recording of a surah has its own name, so a copy kept on the phone
  /// is never played with the timings of another one. The plain number is
  /// Quran.com's file as it was timed by Quran.com.
  String nameOf(int n, AudioUse use) => switch (use) {
        AudioUse.catalog => nameOf(n, builtIn(n)),
        AudioUse.quranCom => '$n',
        AudioUse.qul => '${n}_q1',
        AudioUse.replacement => '${n}_r2',
      };

  bool get isTranslationVoice => language != null;

  /// Each word lights up as it is recited (Quran.com and GitHub timings), in
  /// most surahs: [wordSyncIn] says it for one.
  bool get hasWordSync => timing != null && timing!.kind != TimingKind.mp3quran;

  /// Each word of surah [n] lights up as it is recited. Not in the surahs
  /// that play a replacement: its timings are by ayah.
  bool wordSyncIn(int n) => const {TimingKind.qdc, TimingKind.github, TimingKind.hosted}.contains(timingFor(n)?.kind);

  /// [syncLabel] for surah [n].
  String syncLabelIn(int n) => wordSyncIn(n)
      ? 'Word sync'
      : hasAyahSync
          ? 'Ayah sync'
          : 'Full surah';

  /// The ayah being recited is known exactly.
  bool get hasAyahSync => ayahEdition != null || (timing != null && (timing!.kind != TimingKind.mp3quran || timing!.read != null));

  /// Shown on reciter cards and the player.
  String get syncLabel => hasWordSync
      ? 'Word sync'
      : hasAyahSync
          ? 'Ayah sync'
          : 'Full surah';
}

@immutable
class ReciterProfile {
  final String? country, bio, nameAr, imageUrl;
  const ReciterProfile({this.country, this.bio, this.nameAr, this.imageUrl});
}

@immutable
class TranslationEdition {
  final String id, name, englishName, language;
  const TranslationEdition(this.id, this.name, this.englishName, this.language);

  bool get rtl => const {'ur', 'fa', 'ar', 'ps', 'sd', 'ug', 'dv', 'ku', 'he'}.contains(language);
  bool get urdu => language == 'ur';

  /// Not offered in the app: the admin panel hid it (board/catalog).
  bool get hidden => !translationShown(id);

  factory TranslationEdition.fromJson(Map<String, dynamic> j) => TranslationEdition(
        j['identifier'] as String,
        (j['name'] as String?) ?? j['identifier'] as String,
        (j['englishName'] as String?) ?? '',
        (j['language'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => {'identifier': id, 'name': name, 'englishName': englishName, 'language': language};
}

/// Timing of one ayah inside a full-surah audio file, in milliseconds.
@immutable
class AyahTiming {
  final int from, to;
  final List<List<int>> segments; // [word position (1-based), start, end]
  const AyahTiming(this.from, this.to, this.segments);
}

@immutable
class SurahTiming {
  final String audioUrl;
  final List<AyahTiming> ayahs;

  /// The recording these timings belong to, [Reciter.recordingName]: its file
  /// on the phone has that name. Null where it is not known (made in a test).
  final String? recording;
  const SurahTiming(this.audioUrl, this.ayahs, {this.recording});

  /// Ayah boundaries estimated from the length of each ayah's text, for
  /// recordings without published timings. [introMs] covers the isti'adha
  /// and basmala before the first ayah.
  factory SurahTiming.estimated(String audioUrl, int totalMs, List<int> letters, {int introMs = 0, String? recording}) {
    final sum = letters.fold<int>(0, (a, b) => a + b).clamp(1, 1 << 31);
    final body = (totalMs - introMs).clamp(1, 1 << 31);
    var t = introMs.toDouble();
    return SurahTiming(audioUrl, recording: recording, [
      for (final l in letters)
        () {
          final from = t.round();
          t += body * l / sum;
          return AyahTiming(from, t.round(), const []);
        }(),
    ]);
  }

  /// Some ayah has the times of its words.
  bool get hasWords => ayahs.any((a) => a.segments.isNotEmpty);

  /// Index of the ayah playing at [ms], or -1 before the first ayah.
  int ayahAt(int ms) {
    for (var i = ayahs.length - 1; i >= 0; i--) {
      if (ms >= ayahs[i].from) return i;
    }
    return -1;
  }

  Map<String, dynamic> toJson() => {
        'u': audioUrl,
        'v': [
          for (final a in ayahs) [a.from, a.to, a.segments]
        ],
      };

  factory SurahTiming.fromJson(Map<String, dynamic> j, {String? recording}) => SurahTiming(
        j['u'] as String,
        recording: recording,
        [
          for (final v in j['v'] as List)
            AyahTiming((v as List)[0] as int, v[1] as int, [
              for (final s in v[2] as List) List<int>.from(s as List),
            ]),
        ],
      );
}

/// Which word is being recited at [ms] inside an ayah, mapped to a script that
/// has [wordCount] words. Returns -1 before the first word.
int wordAt(AyahTiming t, int ms, int wordCount) {
  if (t.segments.isEmpty) return wordCount; // untimed ayah: shown fully lit
  var pos = 0;
  var maxPos = 0;
  for (final s in t.segments) {
    if (s[0] > maxPos) maxPos = s[0];
    if (s[1] <= ms) pos = s[0];
  }
  if (pos == 0) return -1;
  if (maxPos == wordCount || maxPos == 0) return (pos - 1).clamp(0, wordCount - 1);
  return ((pos - 1) * wordCount / maxPos).floor().clamp(0, wordCount - 1);
}

enum ListenMode { arabic, arabicTranslation, translation }

enum ShowMode { both, arabic, translation }
