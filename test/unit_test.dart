import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/exporter.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/recommend.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/data/tafsir.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/playlists.dart';
import 'package:oneverse/state/reminders.dart';
import 'package:oneverse/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:oneverse/ui/screens/surahs_screen.dart';
import 'package:oneverse/ui/share_studio.dart';
import 'package:oneverse/ui/widgets/quran_text.dart';

void main() {
  group('Quran.com word parsing', () {
    test('keeps only words, one list per script, same positions', () {
      final verses = QuranRepository.parseQuranComVerses([
        {
          'verse_number': 2,
          'page_number': 562,
          'juz_number': 29,
          'words': [
            for (var i = 1; i <= 3; i++)
              {
                'char_type_name': 'word',
                'text_qpc_hafs': 'h$i',
                'text_indopak': 'i$i‏',
                'text_uthmani': 'u$i',
                'text_imlaei': 's$i',
                'text_uthmani_tajweed': '<rule class=ham_wasl>ٱ</rule>t$i',
              },
            {'char_type_name': 'end', 'text_qpc_hafs': '٢'},
          ],
        }
      ]);
      final v = verses.single;
      expect(v.ayah, 2);
      expect(v.page, 562);
      expect(v.wordCount, 3);
      for (final s in QuranScript.values) {
        expect(v.of(s).length, 3, reason: s.name);
      }
      expect(v.of(QuranScript.indopak).first, 'i1', reason: 'RTL mark stripped');
      final round = VerseText.fromJson(v.toJson());
      expect(round.of(QuranScript.tajweed), v.of(QuranScript.tajweed));
    });
  });

  group('timings', () {
    final t = QuranRepository.parseQdcTiming({
      'audio_url': 'https://x/67.mp3',
      'verse_timings': [
        {
          'timestamp_from': 0,
          'timestamp_to': 1000,
          'segments': [
            [1, 0, 300],
            [2, 300, 600],
            [3, 600, 1000],
            [30, 2466306], // malformed rows from the API are dropped
          ],
        },
        {'timestamp_from': 1000, 'timestamp_to': 1000, 'segments': [], 'left_out': true},
        {
          'timestamp_from': 1000,
          'timestamp_to': 2000,
          'segments': [
            [1, 1000, 1500],
            [2, 1500, 2000],
          ],
        },
      ],
    });

    test('drops malformed segments', () => expect(t.ayahs.first.segments.length, 3));

    test('finds the ayah playing at a time', () {
      expect(t.ayahAt(500), 0);
      expect(t.ayahAt(1200), 2, reason: 'zero-length (untimed) ayah is skipped');
    });

    test('maps time to the word being recited', () {
      final a = t.ayahs.first;
      expect(wordAt(a, -1, 3), -1);
      expect(wordAt(a, 0, 3), 0);
      expect(wordAt(a, 450, 3), 1);
      expect(wordAt(a, 999, 3), 2);
    });

    test('maps proportionally when a script splits words differently', () {
      expect(wordAt(t.ayahs.first, 650, 6), 4);
    });

    test('untimed ayah is shown fully lit', () => expect(wordAt(t.ayahs[1], 1000, 4), 4));

    test('json round trip', () {
      final r = SurahTiming.fromJson(t.toJson());
      expect(r.audioUrl, t.audioUrl);
      expect(r.ayahs.length, 3);
    });
  });

  group('tajweed', () {
    test('parses rule runs', () {
      final r = parseTajweed('وَ<rule class=ham_wasl>ٱ</rule>لۡحَيَ<rule class=slnt>و</rule>ةَ');
      expect(r.map((e) => e.rule).toList(), [null, 'ham_wasl', null, 'slnt', null]);
      expect(r.map((e) => e.text).join(), 'وَٱلۡحَيَوةَ');
    });
    test('splits words without breaking tags', () {
      final w = splitWords(bismillahByScript[QuranScript.tajweed]!);
      expect(w.length, 4);
      expect(w.every((x) => parseTajweed(x).every((r) => !r.text.contains('<'))), isTrue);
    });
    test('every script has a Bismillah', () {
      for (final s in QuranScript.values) {
        expect(bismillahByScript[s], isNotNull);
      }
    });
  });

  group('our streak algorithm', () {
    late ListeningLog log;
    setUp(() => log = ListeningLog(store: MemoryCacheStore()));
    final today = DateTime(2026, 10, 29, 9);

    test('counts consecutive days with a minute or more', () {
      for (var i = 0; i < 5; i++) {
        log.add(120, reciterId: 'ar.alafasy', surah: 67, at: today.subtract(Duration(days: i)));
      }
      expect(log.currentStreak(today), 5);
    });

    test('stays alive through today before the first listen', () {
      log.add(120, reciterId: 'a', surah: 1, at: DateTime(2026, 10, 28, 20));
      log.add(120, reciterId: 'a', surah: 1, at: DateTime(2026, 10, 27, 20));
      expect(log.currentStreak(today), 2);
    });

    test('a short listen does not count, a gap breaks the streak', () {
      log.add(30, reciterId: 'a', surah: 1, at: DateTime(2026, 10, 29, 8));
      log.add(120, reciterId: 'a', surah: 1, at: DateTime(2026, 10, 27, 8));
      expect(log.currentStreak(today), 0);
      log.add(120, reciterId: 'a', surah: 1, at: DateTime(2026, 10, 26, 8));
      expect(log.bestStreak(), 2);
    });

    test('series and top lists', () {
      log.add(600, reciterId: 'ar.alafasy', surah: 67, at: today);
      log.add(300, reciterId: 'ov.luhaidan', surah: 18, at: today);
      expect(log.series('day', today)[9].minutes, 15);
      expect(log.series('week', today).length, 7);
      expect(log.series('month', today).last.minutes, 15);
      expect(log.series('year', today).length, 12);
      expect(log.top('reciter', now: today).first.key, 'ar.alafasy');
      expect(log.top('surah', now: today).first.key, '67');
    });
  });

  group('special days and moments', () {
    test('finds Ramadan, the odd nights, Arafah and both Eids within a year', () {
      final days = upcomingSpecialDays(DateTime(2026, 10, 29));
      final titles = days.map((d) => d.title).toSet();
      expect(titles, containsAll(['Ramadan Mubarak', 'One of the last ten nights', 'Eid Mubarak', 'The Day of Arafah', 'Eid al-Adha Mubarak']));
      for (final d in days.where((d) => d.title == 'Ramadan Mubarak')) {
        final h = HijriCalendar.fromDate(d.date);
        expect((h.hMonth, h.hDay), (9, 1));
      }
      expect(days.where((d) => d.title == 'One of the last ten nights').length, 5);
    });

    test('Friday brings Al-Kahf; picks never repeat; they rotate by day', () {
      const r = Recommender();
      final fridayMorning = DateTime(2026, 10, 30, 7); // a Friday
      final f = r.picksFor(fridayMorning);
      expect(f.first.surah, 18);
      expect(f.map((p) => p.surah), anyOf(contains(32), contains(76)), reason: 'Friday Fajr surahs');
      for (var d = 0; d < 60; d++) {
        for (final h in [6, 13, 18, 23]) {
          final picks = r.picksFor(DateTime(2026, 11, 1 + d, h));
          expect(picks.length, 4);
          expect(picks.map((p) => p.key).toSet().length, picks.length, reason: 'no duplicate on day $d at $h');
          final whole = picks.where((p) => !p.passage).map((p) => p.surah).toList();
          expect(whole.toSet().length, whole.length);
        }
      }
      // Nights do not always show the same surah.
      final nights = {for (var d = 0; d < 14; d++) r.picksFor(DateTime(2026, 11, 1 + d, 22)).map((p) => p.key).join()};
      expect(nights.length, greaterThan(3));
      // A surah heard lately is not offered to discover.
      final recent = {for (final p in HomeLists.builtIn.verses) p.$1};
      expect(r.picksFor(DateTime(2026, 11, 3, 13), recent: recent).where((p) => p.kind == 'discover').every((p) => !recent.contains(p.surah)), isTrue);
      // Verse of the day: every ayah exists.
      for (final (n, a) in HomeLists.builtIn.verses) {
        expect(a, greaterThan(0));
        expect(n, inInclusiveRange(1, 114));
      }
    });
  });

  group('offline policy', () {
    test('Wi-Fi refreshes after 3 days, mobile data only after 30, offline never', () {
      expect(SyncPolicy.needsRefresh(const Duration(days: 2), NetKind.unmetered), isFalse);
      expect(SyncPolicy.needsRefresh(const Duration(days: 4), NetKind.unmetered), isTrue);
      expect(SyncPolicy.needsRefresh(const Duration(days: 10), NetKind.metered), isFalse);
      expect(SyncPolicy.needsRefresh(const Duration(days: 31), NetKind.metered), isTrue);
      expect(SyncPolicy.needsRefresh(const Duration(days: 90), NetKind.offline), isFalse);
    });

    test('cached data is served even when it is old and the device is offline', () async {
      final store = MemoryCacheStore();
      NetworkStatus.instance.debugSet(NetKind.offline);
      final repo = QuranRepository(store: store);
      await store.write(QuranRepository.trKey('en.sahih', 1), ['a', 'b'], fetchedAt: DateTime(2020));
      expect(await repo.translation('en.sahih', 1), ['a', 'b']);
      NetworkStatus.instance.debugSet(NetKind.unmetered);
    });
  });

  group('translation audio follows the text', () {
    test('each voice reads one translation, and that text picks that voice', () {
      expect(voiceFor('ur.jalandhry')!.id, 'ur.khan');
      expect(voiceFor('en.sahih')!.id, 'en.walk');
      expect(voiceFor('tr.vakfi')!.id, 'tr.vakfi-audio');
      expect(exactVoiceFor('ur.maududi'), isNull);
      expect(voiceFor('ur.maududi')!.id, 'ur.khan', reason: 'same language when no exact match');
      expect(voiceFor('hi.hindi'), isNull);
      expect(voiceFor('bn.bengali')!.id, 'bn.mp3quran');
      expect(voiceFor('bn.hoque')!.id, 'bn.mp3quran', reason: 'same language when no exact match');
      for (final v in translationVoices) {
        expect(exactVoiceFor(v.textEdition!), v, reason: v.id);
      }
    });
  });

  group('ayah files from mp3quran.net spoken translations', () {
    test('Bengali: one file per ayah, the two surahs the server lacks are left out', () {
      final v = reciterById('bn.mp3quran');
      expect(v.isTranslationVoice, isTrue);
      expect(v.surahCount, 112);
      expect(v.has(37), isFalse);
      expect(v.has(43), isFalse);
      final urls = QuranRepository.patternAyahUrls('bn.mp3quran', 2);
      expect(urls.length, 286);
      expect(urls.first, 'https://cdn.mp3quran.net/translation/bn/002/002-001.mp3');
      expect(urls[254], 'https://cdn.mp3quran.net/translation/bn/002/002-255.mp3');
      expect(QuranRepository.patternAyahUrls('bn.mp3quran', 37), isEmpty);
    });

    test('Hausa: Arabic and then Hausa in each ayah file, all 114 surahs, ayah sync', () {
      final r = reciterById('ov.hausa');
      expect(r.alsoReads, 'Hausa');
      expect(r.surahCount, 114);
      expect(r.hasAyahSync, isTrue);
      expect(r.syncLabel, 'Ayah sync');
      expect(r.voices, isEmpty, reason: 'the source does not name the reciter');
      final nas = QuranRepository.patternAyahUrls('ha.mp3quran', 114);
      expect(nas.length, 6);
      expect(nas.last, 'https://cdn.mp3quran.net/translation/ha/114006.mp3');
    });

    test('the repository builds them without a request, even offline and before init', () async {
      NetworkStatus.instance.debugSet(NetKind.offline);
      final repo = QuranRepository(store: MemoryCacheStore());
      final mulk = await repo.ayahAudio('ha.mp3quran', 67);
      expect(mulk.length, 30);
      expect(mulk[29], 'https://cdn.mp3quran.net/translation/ha/067030.mp3');
      expect(await repo.ayahAudio('bn.mp3quran', 43), isEmpty);
      NetworkStatus.instance.debugSet(NetKind.unmetered);
    });

    test('ayah counts match the bundled surah list', () {
      final bundled = jsonDecode(File('assets/data/surahs.json').readAsStringSync()) as List;
      expect(ayahCounts, [for (final s in bundled) s['numberOfAyahs']]);
      expect(ayahCounts.reduce((a, b) => a + b), 6236);
    });

    test('every pattern is played by a reciter or voice and has both numbers', () {
      final editions = {for (final r in [...reciters, ...translationVoices]) r.ayahEdition};
      for (final e in ayahFilePatterns.keys) {
        expect(editions, contains(e));
        expect(ayahFilePatterns[e], allOf(contains('{s}'), contains('{a}')));
      }
    });
  });

  group('mp3quran reciters', () {
    test('ayah timings: ayah 0 skipped, a missing ayah keeps its place', () {
      final t = QuranRepository.parseMp3QuranTiming('u', [
        {'ayah': 0, 'start_time': 0, 'end_time': 3000},
        {'ayah': 1, 'start_time': 3900, 'end_time': 6560},
        {'ayah': 3, 'start_time': 9000, 'end_time': 12000},
      ], 3);
      expect(t.ayahs.map((a) => (a.from, a.to)).toList(), [(3900, 6560), (6560, 6560), (9000, 12000)]);
      expect(t.ayahAt(10000), 2);
    });

    test('timings that are all zero count as none, so the ayahs are estimated', () {
      final t = QuranRepository.parseMp3QuranTiming('u', [
        {'ayah': 1, 'start_time': 0, 'end_time': 0},
        {'ayah': 2, 'start_time': 0, 'end_time': 0},
      ], 2);
      expect(t.ayahs, isEmpty);
    });

    test('estimated ayahs follow the text length and fill the recording', () {
      final t = SurahTiming.estimated('u', 100000, [10, 30, 60], introMs: 10000);
      expect(t.ayahs.first.from, 10000);
      expect(t.ayahs.last.to, 100000);
      expect(t.ayahs[1].to - t.ayahs[1].from, 27000);
    });

    test('labels say how closely each reciter is followed', () {
      expect(reciterById('ar.alafasy').syncLabel, 'Word sync');
      expect(reciterById('ov.saadghamdi').syncLabel, 'Ayah sync');
      expect(reciterById('ov.badrturki').syncLabel, 'Full surah');
      expect(reciterById('ar.husarymujawwad').hasAyahSync, isTrue);
      expect(reciters.where((r) => r.timing?.kind == TimingKind.mp3quran).length, 27);
    });

    test('Sudais and Shuraim with Urdu: a full surah with no timings, only where QuranicAudio has it', () {
      final r = reciterById('ov.sudaisshuraimurdu');
      expect(r.syncLabel, 'Full surah');
      expect(r.hasAyahSync, isFalse);
      expect(r.alsoReads, 'Urdu');
      expect(r.voices, ['ar.abdurrahmaansudais', 'ar.saoodshuraym']);
      expect(r.surahs!.length, 95);
      expect(r.has(67), isTrue);
      expect(r.has(36), isFalse);
      expect(r.has(2), isFalse);
      expect(QuranRepository.mp3quranUrl(r.timing!, 67), 'https://download.quranicaudio.com/quran/sudais_and_shuraim_with_urdu/067.mp3');
    });

    test('ruku counts add up to 556', () {
      expect(rukuCounts.length, 114);
      expect(rukuCounts.reduce((a, b) => a + b), 556);
      expect(rukuCounts[1], 40); // Al-Baqarah
      expect(rukuCounts[66], 2); // Al-Mulk
    });
  });

  group('playlists', () {
    test('order, reciter and reminder days persist', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      final p = Playlist(id: 'a', name: 'Night', reciterId: 'ov.saadghamdi', remind: true, remindAt: 22 * 60 + 15, days: {5, 7})
        ..items.addAll(const [PlaylistItem(67, 1, 30), PlaylistItem(2, 285, 286)]);
      s.savePlaylist(p);
      final again = Settings();
      await again.load();
      final q = again.playlistById('a')!;
      expect(q.name, 'Night');
      expect(q.reciterId, 'ov.saadghamdi');
      expect([for (final it in q.items) '${it.surah}:${it.from}-${it.to}'], ['67:1-30', '2:285-286']);
      expect(q.days, {5, 7});
      expect(q.daily, isFalse);
      expect(q.remindAt, 22 * 60 + 15);
      again.removePlaylist('a');
      expect(again.playlists, isEmpty);
    });
  });

  group('bookmarks', () {
    test('save, add a note, keep order, remove, persist', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      s.saveBookmark(2, 255);
      s.saveBookmark(18, 10);
      expect([for (final b in s.bookmarks) '${b.surah}:${b.ayah}'], ['18:10', '2:255']);
      s.saveBookmark(2, 255, note: 'Ayat al-Kursi before sleep');
      expect(s.bookmarks.last.note, 'Ayat al-Kursi before sleep', reason: 'a note keeps the bookmark in place');
      final again = Settings();
      await again.load();
      expect(again.bookmarkOf(2, 255)!.note, 'Ayat al-Kursi before sleep');
      again.removeBookmark(18, 10);
      expect(again.bookmarks, hasLength(1));
      expect(again.bookmarkOf(18, 10), isNull);
    });
  });

  group('tafsir', () {
    test('HTML becomes paragraphs and headings', () {
      final blocks = parseTafsirHtml('<h2>The Meaning</h2><p>First &amp; <b>second</b>.</p><p> </p><div lang="ur"><p>یہ آیت</p></div>');
      expect([for (final b in blocks) b.text], ['The Meaning', 'First & second.', 'یہ آیت']);
      expect(blocks.first.heading, isTrue);
      expect(blocks[1].heading, isFalse);
    });

    test('the first book follows the translation language, a choice sticks', () async {
      expect(defaultTafsirFor('ur.jalandhry'), 160);
      expect(defaultTafsirFor('en.sahih'), 169);
      expect(defaultTafsirFor('ar.muyassar'), 16);
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      s.setTranslation('ur.jalandhry');
      expect(s.tafsir.language, 'ur');
      s.update((x) => x.tafsirId = 168);
      expect(s.tafsir.name, "Ma'arif al-Qur'an");
    });
  });

  group('favourites', () {
    test('surahs and reciters toggle and persist', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      expect(s.toggleFavSurah(67), isTrue);
      expect(s.toggleFavReciter('ov.saadghamdi'), isTrue);
      final again = Settings();
      await again.load();
      expect(again.favSurahs, [67]);
      expect(again.isFavReciter('ov.saadghamdi'), isTrue);
      expect(again.toggleFavSurah(67), isFalse);
      expect(again.isFavSurah(67), isFalse);
    });
  });

  group('surah search', () {
    test('common spellings find the surah', () {
      expect(surahKey('Al-Ikhlaas'), surahKey('ikhlas'));
      expect(surahKey('Yaseen'), surahKey('yasin'));
      expect(surahKey('Al-Faatiha'), surahKey('fatiha'));
      expect(surahKey('Ar-Rahmaan'), surahKey('rahman'));
      expect(surahKey('Al-Kahf'), surahKey('kahf'));
      expect(surahKey('Al-Mulk').contains(surahKey('mul')), isTrue);
      expect(surahKey('Al-Kawthar'), surahKey('kausar'));
      expect(surahKey('Ar-Rahmaan'), surahKey('rehman'));
      expect(surahKey('Adh-Dhaariyat'), surahKey('zariyat'));
      expect(surahKey('At-Tawba'), surahKey('tauba'));
      expect(surahKey('Al-Waaqia'), surahKey('waqia'));
      expect(surahKey('Al-Baqara'), surahKey('baqarah'));
      expect(surahKey('Al-Baqara'), isNot(surahKey('Al-Kahf')));
    });

    test('titles show the Arabic name without harakat or marks', () {
      String plain(String ar) => SurahInfo(1, ar, '', '', 1, true).nameArPlain;
      expect(plain('ٱلْفَاتِحَةِ'), 'الفاتحة');
      expect(plain('المُلۡكِ'), 'الملك');
      expect(plain('يسٓ'), 'يس');
      expect(plain('الرَّحۡمَٰن'), 'الرحمن');
      expect(plain('الإِخۡلَاصِ'), 'الإخلاص');
      // Alif and a maddah sign, as the data writes Al-Imran.
      expect(plain('\u0627\u0653\u0644\u0650 \u0639\u0650\u0645\u06e1\u0631\u064e\u0627\u0646\u064e'), 'آل عمران');
    });
  });

  group('catalog', () {
    test('ids are unique and every reciter can play', () {
      final ids = [...reciters, ...translationVoices].map((r) => r.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final r in reciters) {
        expect(r.ayahEdition != null || r.timing != null, isTrue, reason: r.id);
      }
      for (final v in translationVoices) {
        expect(v.ayahEdition, isNotNull);
        expect(v.textEdition, isNotNull);
      }
    });
  });

  group('word-lit video frames', () {
    test('each word shows from its start, then every word stays lit', () {
      // Ayah audio starts at 10 s in the recording and lasts 6 s (translation after it).
      const t = AyahTiming(10000, 13000, [
        [1, 10400, 11000],
        [2, 11000, 12000],
        [3, 12000, 13000],
      ]);
      final f = Exporter.wordFrames(t, 10000, 6);
      expect([for (final (ms, _) in f) ms], [10399, 10400, 11000, 12000, -2]);
      expect([for (final (_, s) in f) s], [closeTo(0.4, 1e-9), closeTo(0.6, 1e-9), closeTo(1.0, 1e-9), closeTo(1.0, 1e-9), closeTo(3.0, 1e-9)]);
      expect(f.fold<double>(0, (a, x) => a + x.$2), closeTo(6, 1e-9));
    });

    test('an untimed ayah is one frame, fully lit', () {
      expect(Exporter.wordFrames(const AyahTiming(0, 5000, []), 0, 5), [(-2, 5.0)]);
    });

    test('the frame list repeats the last picture so it is held', () {
      final l = Exporter.concatList([('/a/1.png', 0.5), ("/a/it's.png", 1.25)]);
      expect(l, "ffconcat version 1.0\nfile '/a/1.png'\nduration 0.500\nfile '/a/it'\\''s.png'\nduration 1.750\nfile '/a/it'\\''s.png'\n");
    });
  });

  group('a recording by two reciters', () {
    test('a surah they did not record is recited by Sudais alone', () {
      final r = reciterById('ov.sudaisshuraimurdu');
      expect(Playback.standInFor(r, 2)?.id, 'ar.abdurrahmaansudais');
      expect(Playback.standInFor(r, 36)?.id, 'ar.abdurrahmaansudais');
      expect(Playback.standInFor(r, 67), isNull, reason: 'Al-Mulk is recorded with Urdu');
      expect(Playback.standInFor(reciterById('ar.alafasy'), 2), isNull);
    });
  });

  group('share studio', () {
    const fatiha = SurahInfo(1, 'الفاتحة', 'Al-Faatiha', 'The Opening', 7, true);
    final alafasy = reciterById('ar.alafasy');
    final urdu = reciterById('ur.khan');

    test('file names say what is in them', () {
      String name(Reciter? voice, {bool arabic = true}) =>
          Exporter.fileName(fatiha, ExportRequest(surah: 1, from: 1, to: 7, reciter: alafasy, voice: voice, arabic: arabic));
      expect(name(null), 'Surah Al-Faatiha - Mishary Alafasy');
      expect(name(urdu), 'Surah Al-Faatiha - Mishary Alafasy (with translation)');
      expect(name(urdu, arabic: false), 'Surah Al-Faatiha - Shamshad Ali Khan (translation only)');
      expect({name(null), name(urdu), name(urdu, arabic: false)}.length, 3);
    });

    test('a recording without ayah timings: whole surah only, no meaning after each ayah', () {
      final turki = reciterById('ov.badrturki');
      String? p(ListenMode hear, {bool whole = true, Reciter? r}) =>
          ShareStudio.recitationProblem(reciter: r ?? turki, voice: urdu, hear: hear, surah: fatiha, whole: whole);
      expect(p(ListenMode.arabic), isNull);
      expect(p(ListenMode.arabic, whole: false), contains('only the whole surah'));
      expect(p(ListenMode.arabicTranslation), contains('without ayah timings'));
      expect(p(ListenMode.translation, whole: false), isNull, reason: 'the reciter is not heard');
      expect(p(ListenMode.arabicTranslation, whole: false, r: alafasy), isNull);
      expect(ShareStudio.meaningBlocked(alafasy), isNull);
    });

    test('a recording with Urdu in it takes no second voice; a surah not recorded is named', () {
      final both = reciterById('ov.sudaisshuraimurdu');
      expect(ShareStudio.meaningBlocked(both), contains('already has the Urdu'));
      expect(ShareStudio.recitationProblem(reciter: both, voice: urdu, hear: ListenMode.arabicTranslation, surah: fatiha, whole: true), contains('Urdu'));
      const one = Reciter(id: 'x', name: 'Some Reciter', initials: 'SR', ayahEdition: 'x', surahs: {2});
      expect(ShareStudio.recitationProblem(reciter: one, voice: null, hear: ListenMode.arabic, surah: fatiha, whole: true), contains('did not record Al-Faatiha'));
      expect(ShareStudio.recitationProblem(reciter: alafasy, voice: null, hear: ListenMode.translation, surah: fatiha, whole: true), contains('no audio'));
    });

    test('old shares and downloads are cleared, recent ones kept', () async {
      final root = await Directory.systemTemp.createTemp('ov_share');
      addTearDown(() => root.delete(recursive: true));
      final repo = QuranRepository(store: MemoryCacheStore());
      final ex = Exporter(repo, Downloads(repo), workDir: () async => root);
      final old = DateTime.now().subtract(const Duration(days: 2));
      final hours = DateTime.now().subtract(const Duration(hours: 2));
      File f(String path, DateTime at) => File('${root.path}/$path')
        ..createSync(recursive: true)
        ..setLastModifiedSync(at);
      final oldOut = f('out/a.mp4', hours), newOut = f('out/b.mp4', DateTime.now());
      final oldCache = f('cache/a.mp3', old), dayCache = f('cache/b.mp3', hours);
      f('work_1/all.wav', hours);
      f('frames_1/card_1.png', hours);
      await ex.clearOld();
      expect(oldOut.existsSync(), isFalse);
      expect(newOut.existsSync(), isTrue);
      expect(oldCache.existsSync(), isFalse);
      expect(dayCache.existsSync(), isTrue, reason: 'downloads are kept a day');
      expect(Directory('${root.path}/work_1').existsSync(), isTrue, reason: 'a folder just made may be in use');
      // Work folders left behind go once they are old.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await ex.clearOld(outAge: const Duration(milliseconds: 10));
      expect(Directory('${root.path}/work_1').existsSync(), isFalse);
      expect(Directory('${root.path}/frames_1').existsSync(), isFalse);
      expect(dayCache.existsSync(), isTrue);
    });

    testWidgets('video words: colours can be set, gold stays the default', (t) async {
      final theme = AppTheme.build(Brightness.dark);
      final c = theme.extension<OvColors>()!;
      List<Color?> colours() {
        // Text.rich wraps the ayah's span in the default style's.
        var span = t.widget<RichText>(find.byType(RichText)).text as TextSpan;
        while (span.children!.length == 1) {
          span = span.children!.single as TextSpan;
        }
        return [for (final s in span.children!.cast<TextSpan>()) if (s.text != ' ') s.style?.color];
      }

      Future<void> show({Color? current, Color? upcoming, Color? number}) => t.pumpWidget(MaterialApp(
            theme: theme,
            home: QuranText(
                words: const ['a', 'b', 'c'],
                script: QuranScript.hafs,
                fontSize: 20,
                ayahNumber: 1,
                highlight: 1,
                active: true,
                currentColor: current,
                upcomingColor: upcoming,
                numberColor: number),
          ));
      await show();
      expect(colours(), [null, c.gold, c.fg.withValues(alpha: 0.38), c.gold]);
      const ink = Color(0xFF2A2116), accent = Color(0xFF8A5A12);
      await show(current: ink, upcoming: ink.withValues(alpha: 0.55), number: accent);
      expect(colours(), [null, ink, ink.withValues(alpha: 0.55), accent]);
    });
  });
}
