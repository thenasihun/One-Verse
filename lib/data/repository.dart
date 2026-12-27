import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'catalog_choices.dart';
import 'cache_store.dart';
import 'catalog.dart';
import 'models.dart';
import 'network.dart';
import 'tafsir.dart';

/// How long data stays usable offline, and when it is refreshed.
class SyncPolicy {
  /// Everything downloaded stays usable offline for at least this long.
  static const keep = Duration(days: 30);

  /// On Wi-Fi, anything older than this is refreshed in the background, so the
  /// 30-day window keeps moving forward.
  static const wifiRefresh = Duration(days: 3);

  static bool needsRefresh(Duration age, NetKind net) => switch (net) {
        NetKind.unmetered => age > wifiRefresh,
        NetKind.metered => age > keep,
        NetKind.offline => false,
      };
}

/// All Quran data, offline first: every read comes from [CacheStore]; the
/// network only fills or refreshes it.
class QuranRepository extends ChangeNotifier {
  QuranRepository({CacheStore? store, Api? api, NetworkStatus? net})
      : store = store ?? CacheStore.instance,
        api = api ?? Api.instance,
        net = net ?? NetworkStatus.instance;

  final CacheStore store;
  final Api api;
  final NetworkStatus net;

  List<SurahInfo> surahs = const [];
  Map<String, ReciterProfile> profiles = const {};
  List<TranslationEdition> translationList = knownTranslations;
  final Map<String, Set<int>> _githubChapters = {};
  final Map<String, Future> _inflight = {};

  SurahInfo surah(int n) => surahs[n - 1];

  Future<void> init() async {
    final raw = await rootBundle.loadString('assets/data/surahs.json');
    surahs = [for (final j in jsonDecode(raw) as List) SurahInfo.fromJson(j as Map<String, dynamic>)];
    unawaited(loadProfiles());
    unawaited(loadTranslationList());
  }

  // ---------------------------------------------------------------- generic

  /// Returns cached data at once when present (refreshing it in the background
  /// when the policy says so); otherwise fetches it.
  Future<T> _cached<T>(String key, Future<Object?> Function() fetch, T Function(Object? json) parse,
      {bool force = false}) async {
    final entry = await store.read(key);
    if (entry != null && !force) {
      if (SyncPolicy.needsRefresh(entry.age, net.kind)) {
        unawaited(_refresh(key, fetch).catchError((_) => null));
      }
      return parse(entry.data);
    }
    try {
      final data = await _refresh(key, fetch);
      return parse(data);
    } catch (e) {
      if (entry != null) return parse(entry.data);
      rethrow;
    }
  }

  Future<Object?> _refresh(String key, Future<Object?> Function() fetch) {
    return (_inflight[key] ??= () async {
      try {
        final data = await fetch();
        await store.write(key, data);
        return data;
      } finally {
        _inflight.remove(key);
      }
    }());
  }

  Future<bool> isCached(String key) async => await store.read(key) != null;

  // ---------------------------------------------------------------- words

  static String wordsKey(int n) => 'words_$n';

  /// Every ayah of surah [n] in all five scripts (Quran.com word data).
  Future<List<VerseText>> words(int n, {bool force = false}) => _cached(
        wordsKey(n),
        () => fetchWords(n),
        (j) => [for (final v in j as List) VerseText.fromJson(Map<String, dynamic>.from(v as Map))],
        force: force,
      );

  /// The first page says how many there are; the rest are fetched together,
  /// so a long surah costs two round trips instead of six.
  Future<Object?> fetchWords(int n) async {
    const fields = 'text_qpc_hafs,text_indopak,text_uthmani,text_imlaei,text_uthmani_tajweed';
    Future<dynamic> page(int p) => api.getJson('${Endpoints.quranCom}/verses/by_chapter/$n',
        query: {'words': 'true', 'word_fields': fields, 'per_page': 50, 'page': p});
    final first = await page(1);
    final verses = <dynamic>[...first['verses'] as List];
    final pagination = first['pagination'] as Map?;
    var pages = (pagination?['total_pages'] as num?)?.toInt() ?? 1;
    if (pages <= 1 && pagination?['next_page'] != null) {
      // No page count given: work it out from the surah's length.
      pages = surahs.isEmpty ? 1 : (surah(n).ayahs / 50).ceil();
    }
    if (pages > 1) {
      final rest = await Future.wait([for (var p = 2; p <= pages; p++) page(p)]);
      for (final d in rest) {
        verses.addAll(d['verses'] as List);
      }
    }
    return [for (final v in parseQuranComVerses(verses)) v.toJson()];
  }

  static List<VerseText> parseQuranComVerses(List verses) {
    return [
      for (final v in verses)
        () {
          final ws = [for (final w in v['words'] as List) if (w['char_type_name'] == 'word') w];
          String clean(Object? s) => (s as String? ?? '').replaceAll('‏', '').trim();
          return VerseText(
            v['verse_number'] as int,
            v['page_number'] as int? ?? 0,
            v['juz_number'] as int? ?? 0,
            {
              QuranScript.hafs: [for (final w in ws) clean(w['text_qpc_hafs'])],
              QuranScript.indopak: [for (final w in ws) clean(w['text_indopak'])],
              QuranScript.uthmani: [for (final w in ws) clean(w['text_uthmani'])],
              QuranScript.simple: [for (final w in ws) clean(w['text_imlaei'])],
              QuranScript.tajweed: [for (final w in ws) clean(w['text_uthmani_tajweed'])],
            },
          );
        }(),
    ];
  }

  // ---------------------------------------------------------------- translations

  static String trKey(String ed, int n) => 'tr_${ed}_$n';

  Future<List<String>> translation(String edition, int n, {bool force = false}) => _cached(
        trKey(edition, n),
        () async {
          final d = await api.getJson('${Endpoints.alquran}/surah/$n/$edition');
          return [for (final a in d['data']['ayahs'] as List) (a['text'] as String).trim()];
        },
        (j) => List<String>.from(j as List),
        force: force,
      );

  // ---------------------------------------------------------------- tafsir

  static String tafsirKey(int book, int n, int a) => 'tafsir_${book}_${n}_$a';

  /// The commentary on one ayah from [book] (see tafsir.dart), cached like the
  /// rest of the text.
  Future<TafsirEntry> tafsir(int book, int n, int a) => _cached(
        tafsirKey(book, n, a),
        () async {
          final d = await api.getJson('${Endpoints.qdc}/tafsirs/$book/by_ayah/$n:$a');
          final t = d['tafsir'] as Map;
          return {
            'text': (t['text'] as String?) ?? '',
            'verses': [for (final k in ((t['verses'] as Map?) ?? const {}).keys) '$k'],
          };
        },
        (j) {
          final m = Map<String, dynamic>.from(j as Map);
          return TafsirEntry(parseTafsirHtml(m['text'] as String, surahNamed: surahNamed), List<String>.from(m['verses'] as List));
        },
      );

  List<String>? _arabicNames;

  /// The surah a tafseer names in Arabic or Urdu ("البقرۃ"), or null.
  int? surahNamed(String name) {
    if (surahs.isEmpty) return null;
    return surahByName(_arabicNames ??= [for (final s in surahs) s.nameAr], name);
  }

  Future<void> loadTranslationList() async {
    try {
      translationList = await _cached(
        'translation_list',
        () async {
          final d = await api.getJson('${Endpoints.alquran}/edition', query: {'format': 'text', 'type': 'translation'});
          return [for (final e in d['data'] as List) TranslationEdition.fromJson(e as Map<String, dynamic>).toJson()];
        },
        (j) => [for (final e in j as List) TranslationEdition.fromJson(Map<String, dynamic>.from(e as Map))],
      );
      notifyListeners();
    } catch (e) {
      debugPrint('Translation list: $e');
    }
  }

  TranslationEdition translationById(String id) => translationList.firstWhere((t) => t.id == id,
      orElse: () => knownTranslations.firstWhere((t) => t.id == id,
          orElse: () => TranslationEdition(id, id, id, id.split('.').first)));

  // ---------------------------------------------------------------- audio

  static String ayahAudioKey(String ed, int n) => 'audio_${ed}_$n';

  /// Ayah-by-ayah audio URLs for an edition: from alquran.cloud, or built from
  /// the edition's pattern in [ayahFilePatterns] with no request.
  Future<List<String>> ayahAudio(String edition, int n) async {
    if (ayahFilePatterns.containsKey(edition)) return patternAyahUrls(edition, n);
    return _cached(
      ayahAudioKey(edition, n),
      () async {
        final d = await api.getJson('${Endpoints.alquran}/surah/$n/$edition');
        return [for (final a in d['data']['ayahs'] as List) a['audio'] as String];
      },
      (j) => List<String>.from(j as List),
    );
  }

  /// The file of every ayah of surah [n] for an edition in
  /// [ayahFilePatterns]. Empty when the recording that plays it lacks surah
  /// [n] ([Reciter.surahs]), so no ayah is asked for that is not there.
  static List<String> patternAyahUrls(String edition, int n) {
    final pattern = ayahFilePatterns[edition]!;
    for (final r in [...reciters, ...translationVoices]) {
      if (r.ayahEdition == edition && !r.has(n)) return const [];
    }
    String pad(int x) => x.toString().padLeft(3, '0');
    final s = pattern.replaceAll('{s}', pad(n));
    return [for (var a = 1; a <= ayahCounts[n - 1]; a++) s.replaceAll('{a}', pad(a))];
  }

  static String timingKey(Reciter r, int n) => _timingKey(r, r.recordingName(n));
  static String _timingKey(Reciter r, String recording) => 'timing_${r.id}_$recording';

  /// Full-surah audio with word timings, or null when this reciter has none
  /// for surah [n]. A server that times out or fails (5xx) is not "none": the
  /// [NetworkException] is passed on so the player can say what happened.
  ///
  /// Our own timings ([Reciter.hosted]) that cannot be had give the recording
  /// that played before them ([Reciter.fallbackIn]), so a surah that played
  /// does not fail when our site is away. Its [SurahTiming.recording] says so.
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async {
    final use = r.useIn(n), instead = r.fallbackIn(n);
    if (instead == null) return _timingOf(r, n, use, force: force);
    try {
      final t = await _timingOf(r, n, use, force: force);
      if (t != null) return t;
    } catch (e) {
      debugPrint('Our timings of ${r.id} $n: $e');
    }
    return _timingOf(r, n, instead);
  }

  Future<SurahTiming?> _timingOf(Reciter r, int n, AudioUse use, {bool force = false}) async {
    final t = r.sourceOf(n, use), name = r.nameOf(n, use);
    if (t == null || t.kind == TimingKind.ayahFiles || !r.has(n)) return null;
    if (t.kind == TimingKind.measured) {
      final ends = t.ends!;
      return SurahTiming(t.server!, recording: name, [
        for (var i = 0; i < ends.length; i++) AyahTiming(i == 0 ? t.startMs : ends[i - 1], ends[i], const []),
      ]);
    }
    if (t.kind == TimingKind.mp3quran && t.read == null) {
      // No timings published: the player estimates them once it knows the length.
      return SurahTiming(mp3quranUrl(t, n), const [], recording: name);
    }
    if (t.kind == TimingKind.github && t.slug != 'luhaidan') {
      final chapters = await githubChapters(t.slug!);
      if (chapters != null && !chapters.contains(n)) return null;
    }
    try {
      return await _cached(_timingKey(r, name), () => fetchTiming(t, n),
          (j) => SurahTiming.fromJson(Map<String, dynamic>.from(j as Map), recording: name),
          force: force);
    } on NetworkException catch (e) {
      if (e.missing) return null;
      rethrow;
    }
  }

  static String mp3quranUrl(TimingSource t, int n) => '${t.server}${n.toString().padLeft(3, '0')}.mp3';

  Future<Object?> fetchTiming(TimingSource t, int n) async {
    if (t.kind == TimingKind.mp3quran) {
      final d = await api.getJson(Endpoints.mp3quranTiming, query: {'surah': n, 'read': t.read});
      return parseMp3QuranTiming(mp3quranUrl(t, n), d as List, surahs.isEmpty ? null : surah(n).ayahs).toJson();
    }
    if (t.kind == TimingKind.qdc) {
      final d = await api.getJson('${Endpoints.qdc}/audio/reciters/${t.qdcId}/audio_files', query: {'chapter': n, 'segments': 'true'});
      return parseQdcTiming((d['audio_files'] as List).first as Map).toJson();
    }
    if (t.kind == TimingKind.hosted) {
      final d = await api.getJson('${Endpoints.data}/timings/${t.slug}/$n.json');
      return parseHostedTiming(d, surahs.isEmpty ? null : surah(n).ayahs).toJson();
    }
    if (t.slug == 'luhaidan') {
      final d = await api.getJson('${Endpoints.luhaidan}/${n.toString().padLeft(3, '0')}.json');
      return parseQdcTiming(d as Map).toJson();
    }
    final d = await api.getJson('${Endpoints.baklarrrr}/timings/${t.slug}/$n.json');
    return parseQdcTiming(d['audio_file'] as Map).toJson();
  }

  /// Parses Quran.com's chapter-recitation shape (also used by the GitHub
  /// timing projects). Malformed segments are dropped.
  static SurahTiming parseQdcTiming(Map j) {
    final list = (j['verse_timings'] ?? j['timestamps']) as List;
    return SurahTiming(j['audio_url'] as String, [
      for (final v in list)
        AyahTiming(
          (v['timestamp_from'] as num).toInt(),
          (v['timestamp_to'] as num).toInt(),
          [
            for (final s in (v['segments'] as List? ?? const []))
              if (s is List && s.length == 3 && s.every((x) => x is num)) [for (final x in s) (x as num).toInt()]
          ],
        ),
    ]);
  }

  /// Our own timings, in Quran.com's shape. They are checked before they are
  /// kept: a file that is cut short, or a page that is not the file (a hotel's
  /// Wi-Fi), is an error, and the recording before them plays instead.
  static SurahTiming parseHostedTiming(Object? j, int? ayahCount) {
    if (j is! Map) throw const FormatException('Not our timings');
    final t = parseQdcTiming(j);
    if (!t.audioUrl.startsWith('https://')) throw FormatException('No file', t.audioUrl);
    if (t.ayahs.isEmpty || (ayahCount != null && t.ayahs.length != ayahCount)) throw FormatException('${t.ayahs.length} ayahs');
    return t;
  }

  /// mp3quran ayah timings: `[{ayah, start_time, end_time}, …]` in ms. Ayahs
  /// missing from the list get a zero-length slot so positions stay aligned.
  static SurahTiming parseMp3QuranTiming(String url, List rows, int? ayahCount) {
    final byAyah = <int, (int, int)>{
      for (final r in rows)
        if (r is Map && (r['ayah'] as num? ?? 0) > 0) (r['ayah'] as num).toInt(): ((r['start_time'] as num).toInt(), (r['end_time'] as num).toInt()),
    };
    // A list of zeros (published for some surahs) is no timing at all: the
    // boundaries are then estimated from the file's length.
    if (!byAyah.values.any((t) => t.$2 > t.$1)) return SurahTiming(url, const []);
    final count = ayahCount ?? (byAyah.keys.isEmpty ? 0 : byAyah.keys.reduce((a, b) => a > b ? a : b));
    var last = 0;
    return SurahTiming(url, [
      for (var a = 1; a <= count; a++)
        () {
          final t = byAyah[a];
          if (t == null) return AyahTiming(last, last, const []);
          last = t.$2;
          return AyahTiming(t.$1, t.$2, const []);
        }(),
    ]);
  }

  Future<Set<int>?> githubChapters(String slug) async {
    final c = _githubChapters[slug];
    if (c != null) return c;
    try {
      final all = await _cached('baklarrrr_reciters', () => api.getJson('${Endpoints.baklarrrr}/reciters.json'), (j) => j);
      for (final r in (all as Map)['reciters'] as List) {
        _githubChapters[r['id'] as String] = {for (final c in r['chapters'] as List) c as int};
      }
    } catch (_) {
      return null;
    }
    return _githubChapters[slug];
  }

  // ---------------------------------------------------------------- reciter profiles

  Future<void> loadProfiles() async {
    try {
      profiles = await _cached('quranhub_profiles', () async {
        final d = await api.getJson('${Endpoints.quranHub}/edition/format/audio');
        return parseQuranHub(d['data'] as List);
      }, (j) => {
            for (final e in (j as Map).entries)
              e.key as String: ReciterProfile(
                country: e.value['country'] as String?,
                bio: e.value['bio'] as String?,
                nameAr: e.value['nameAr'] as String?,
                imageUrl: e.value['image'] as String?,
              ),
          });
      notifyListeners();
    } catch (e) {
      debugPrint('Reciter profiles: $e');
    }
  }

  static Map<String, dynamic> parseQuranHub(List editions) => {
        for (final e in editions)
          if (e is Map && e['identifier'] != null)
            e['identifier'] as String: {
              'country': (e['nationality'] as Map?)?['en'],
              'bio': (e['shortDescription'] as Map?)?['en'],
              'nameAr': e['name'],
              'image': e['imageUrl'],
            },
      };

  ReciterProfile? profileOf(Reciter r) => r.quranHubId == null ? null : profiles[r.quranHubId];
}
