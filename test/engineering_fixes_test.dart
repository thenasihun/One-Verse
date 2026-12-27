import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_io.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/exporter.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers getJson from a function; records the URLs asked for.
class _FakeApi implements Api {
  _FakeApi(this.answer);
  final Future<dynamic> Function(String url, Map<String, dynamic>? query) answer;
  final asked = <String>[];

  @override
  Dio get dio => Api.instance.dio;

  @override
  Future<dynamic> getJson(String url, {Map<String, dynamic>? query}) {
    asked.add('$url ${query?['page'] ?? ''}');
    return answer(url, query);
  }
}

class _FilesStore extends MemoryCacheStore {
  _FilesStore(this.root);
  final String root;
  @override
  String? get filesRoot => root;
}

/// Quran data without the network, for download tests.
class _Repo extends QuranRepository {
  _Repo(CacheStore store, this.audioUrl) : super(store: store);
  final String Function(int ayah) audioUrl;

  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async => const [];
  @override
  Future<List<String>> translation(String edition, int n, {bool force = false}) async => const [];
  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async => null;
  @override
  Future<List<String>> ayahAudio(String edition, int n) async => [for (var a = 1; a <= surah(n).ayahs; a++) audioUrl(a)];
}

void main() {
  group('network errors', () {
    test('only a 4xx answer means "missing"; timeouts and 5xx do not', () {
      expect(const NetworkException('x', status: 404).missing, isTrue);
      expect(const NetworkException('x', status: 503).missing, isFalse);
      expect(const NetworkException('x', status: 429).missing, isFalse);
      expect(const NetworkException('x', status: 408).missing, isFalse);
      expect(const NetworkException('x').missing, isFalse);
    });

    test('a timing server error is passed on; a 404 means no recording', () async {
      var status = 503;
      final repo = QuranRepository(
          store: MemoryCacheStore(), api: _FakeApi((_, _) async => throw NetworkException('Server answered $status', status: status)));
      final alafasy = reciterById('ar.alafasy');
      await expectLater(repo.timing(alafasy, 1), throwsA(isA<NetworkException>()));
      status = 404;
      expect(await repo.timing(alafasy, 1), isNull);
    });

    test('word pages after the first are fetched together, in order', () async {
      final api = _FakeApi((url, q) async {
        final page = q!['page'] as int;
        return {
          'verses': [
            {'verse_number': page, 'page_number': 1, 'juz_number': 1, 'words': const []},
          ],
          'pagination': {'total_pages': 3, 'next_page': page < 3 ? page + 1 : null},
        };
      });
      final repo = QuranRepository(store: MemoryCacheStore(), api: api)..surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', '', '', 150, true)];
      final v = await repo.words(2);
      expect([for (final x in v) x.ayah], [1, 2, 3]);
      expect(api.asked.length, 3);
    });
  });

  group('replaced recordings', () {
    final sudais = reciterById('ar.abdurrahmaansudais');

    test('a surah whose Quran.com file changed plays the recording its timings belong to', () async {
      final api = _FakeApi((url, _) async => url.contains('mp3quran')
          ? [
              {'ayah': 0, 'start_time': 0, 'end_time': 5000},
              for (var a = 1; a <= 200; a++) {'ayah': a, 'start_time': a * 5000, 'end_time': a * 5000 + 5000},
            ]
          : {
              'audio_files': [
                {
                  'audio_url': 'https://download.quranicaudio.com/2.mp3',
                  'verse_timings': [
                    {'timestamp_from': 0, 'timestamp_to': 900, 'segments': const []},
                  ],
                },
              ],
            });
      final repo = QuranRepository(store: MemoryCacheStore(), api: api);
      final t = (await repo.timing(sudais, 4))!;
      expect(t.audioUrl, 'https://cdn.mp3quran.net/audio/abdulrahman-sudais/r1/004.mp3');
      expect(t.ayahs[143].from, 720000, reason: 'each ayah starts where that recording has it');
      expect((await repo.timing(sudais, 2))!.audioUrl, contains('quranicaudio'), reason: 'other surahs are unchanged');
    });

    test('Al-Baqarah by Abdul Basit plays from ayah files when our timings cannot be had', () async {
      final basit = reciterById('ar.abdulbasitmurattal');
      final repo = QuranRepository(store: MemoryCacheStore(), api: _FakeApi((_, _) async => throw const NetworkException('No internet connection', offline: true)));
      expect(await repo.timing(basit, 2), isNull);
      expect(basit.ayahEdition, isNotNull);
    });

    test('ayah times kept in the app follow each other and cover the surah', () async {
      final repo = QuranRepository(store: MemoryCacheStore(), api: _FakeApi((_, _) async => fail('no request is needed')));
      for (final (surah, ayahs) in [(63, 11), (65, 12)]) {
        final t = (await repo.timing(reciterById('ov.idreesabkar'), surah))!;
        expect(t.audioUrl, contains('quranicaudio.com'));
        expect(t.ayahs, hasLength(ayahs));
        for (var i = 0; i < ayahs; i++) {
          expect(t.ayahs[i].to, greaterThan(t.ayahs[i].from));
          if (i > 0) expect(t.ayahs[i].from, t.ayahs[i - 1].to);
        }
      }
    });

    test('a surah played from a replacement has no word sync, the others keep theirs', () {
      for (final r in reciters) {
        for (var n = 1; n <= 114; n++) {
          final t = r.timingFor(n);
          expect(r.wordSyncIn(n), r.hasWordSync && (t == r.timing || t?.kind == TimingKind.hosted), reason: '${r.id} $n');
        }
      }
    });

    test('every replaced surah can be played', () {
      for (final r in reciters) {
        for (final e in r.replaced.entries) {
          expect(e.key, inInclusiveRange(1, 114));
          if (e.value.kind == TimingKind.ayahFiles) expect(r.ayahEdition, isNotNull, reason: '${r.id} ${e.key}');
          if (e.value.kind == TimingKind.mp3quran) expect(e.value.read, isNotNull, reason: '${r.id} ${e.key}');
        }
      }
    });

    test('timings saved for the old recording are not reused', () async {
      final store = MemoryCacheStore();
      await store.write('timing_${sudais.id}_4', SurahTiming('https://old/4.mp3', const [AyahTiming(0, 1, [])]).toJson());
      final repo = QuranRepository(
          store: store,
          api: _FakeApi((_, _) async => [
                {'ayah': 1, 'start_time': 10, 'end_time': 20},
              ]));
      expect((await repo.timing(sudais, 4))!.audioUrl, startsWith('https://cdn.mp3quran.net/'));
    });

    test('a saved copy of the old recording is removed, everything else is kept', () async {
      final dir = Directory.systemTemp.createTempSync('ov_old');
      addTearDown(() => dir.deleteSync(recursive: true));
      final audio = Directory('${dir.path}/audio/${sudais.id}')..createSync(recursive: true);
      for (final n in [2, 3]) {
        File('${audio.path}/$n.mp3').writeAsBytesSync(List.filled(10, 1));
      }
      final store = _FilesStore(dir.path);
      await store.write('downloads_index', {
        for (final n in [2, 3]) '${n}_${sudais.id}': DownloadRecord(n, sudais.id, const [], null, 10, DateTime(2026)).toJson(),
      });
      final dl = Downloads(QuranRepository(store: store))..useNativeDownloader = false;
      await dl.init();
      expect(dl.recordFor(2, sudais.id), isNotNull);
      expect(dl.chapterFile(sudais.id, 2), isNotNull);
      expect(dl.recordFor(3, sudais.id), isNull);
      expect(dl.chapterFile(sudais.id, 3), isNull);
      expect(File('${audio.path}/3.mp3').existsSync(), isFalse);

      // The new recording is saved under its own name and survives a restart.
      File('${audio.path}/3_q1.mp3').writeAsBytesSync(List.filled(10, 1));
      dl.debugAddRecord(DownloadRecord(3, sudais.id, const [], null, 10, DateTime(2026)));
      final again = Downloads(QuranRepository(store: store))..useNativeDownloader = false;
      await again.init();
      expect(again.chapterFile(sudais.id, 3), isNotNull);
    });
  });

  group('settings', () {
    test('a bad stored value falls back to its default instead of stopping the app', () async {
      SharedPreferences.setMockInitialValues({'listenMode': 9, 'theme': -3, 'reminders': '{broken', 'dailyTime': 99999, 'bookmarks': 'nope'});
      final s = Settings();
      await s.load();
      expect(s.listenMode, ListenMode.arabic);
      expect(s.reminders['daily'], isTrue);
      expect(s.dailyTime.hour, 21);
      expect(s.bookmarks, isEmpty);
    });

    test('a change writes only its own key', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      s.saveBookmark(1, 1);
      // Something else writes this key; a speed change must not overwrite it.
      await s.prefs.setString('bookmarks', 'marker');
      s.update((x) => x.speed = 1.25);
      expect(s.prefs.getDouble('speed'), 1.25);
      expect(s.prefs.getString('bookmarks'), 'marker');
    });
  });

  group('cache', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('ov_cache'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps only the most recently used documents in memory', () async {
      Directory('${dir.path}/cache').createSync();
      final store = IoCacheStore(dir);
      for (var i = 0; i < 60; i++) {
        await store.write('words_$i', [i]);
      }
      expect(store.memoLength, IoCacheStore.memoLimit);
      expect((await store.read('words_0'))!.data, [0], reason: 'read back from the file');
      expect(await store.fetchedAt('words_59'), isNotNull);
      expect(await store.fetchedAt('missing'), isNull);
    });
  });

  group('listening log', () {
    test('tells listeners once a minute, not every second', () {
      final log = ListeningLog(store: MemoryCacheStore());
      var calls = 0;
      log.addListener(() => calls++);
      for (var i = 0; i < 125; i++) {
        log.add(1, reciterId: 'a', surah: 1, at: DateTime(2026, 12, 13, 10));
      }
      expect(calls, 2);
    });

    test('older single-document history is split by month', () async {
      final store = MemoryCacheStore();
      await store.write('listen_log', {
        '2026-11-30': DayStats(120).toJson(),
        '2026-12-01': DayStats(300).toJson(),
      });
      final log = ListeningLog(store: store);
      await log.init();
      expect(log.secondsOn(DateTime(2026, 12, 1)), 300);
      expect(await store.read('listen_log'), isNull);
      expect((await store.read('listen_log_2026-11'))!.data, contains('2026-11-30'));
      final again = ListeningLog(store: store);
      await again.init();
      expect(again.secondsOn(DateTime(2026, 11, 30)), 120);
    });
  });

  group('offline sync', () {
    setUp(() => NetworkStatus.instance.debugSet(NetKind.unmetered));

    test('does not start on its own when "Download on Wi-Fi" is off', () async {
      final sync = OfflineSync(QuranRepository(store: MemoryCacheStore()), enabled: () => false);
      await sync.run();
      expect(sync.total, 0);
    });

    test('runs on its own at most every six hours', () async {
      final store = MemoryCacheStore();
      await store.write('sync_state', {'last': DateTime.now().subtract(const Duration(hours: 1)).millisecondsSinceEpoch});
      final sync = OfflineSync(QuranRepository(store: store));
      await sync.init();
      await sync.run();
      expect(sync.total, 0);
      sync.dispose();
    });
  });

  group('downloads', () {
    late Directory dir;
    late HttpServer server;
    setUp(() async {
      NetworkStatus.instance.debugSet(NetKind.unmetered);
      dir = Directory.systemTemp.createTempSync('ov_dl');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        // /empty/… answers with nothing; /full/… with some bytes.
        if (req.uri.path.startsWith('/full/')) req.response.add(List.filled(2048, 7));
        await req.response.close();
      });
    });
    tearDown(() async {
      await server.close(force: true);
      dir.deleteSync(recursive: true);
    });

    _Repo repoFor(String kind) => _Repo(_FilesStore(dir.path), (a) => 'http://127.0.0.1:${server.port}/$kind/$a.mp3')
      ..surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', 'Surah $i', '', 3, true)];

    test('a surah whose audio comes back empty is not saved', () async {
      final dl = Downloads(repoFor('empty'))..useNativeDownloader = false;
      await expectLater(dl.download(surah: 1, reciter: reciterById('ar.husarymujawwad'), translations: const []), throwsA(anything));
      expect(dl.recordFor(1), isNull);
    });

    test('a reciter with no recording to save is refused, not saved empty', () async {
      final dl = Downloads(repoFor('full'))..useNativeDownloader = false;
      const silent = Reciter(id: 'x.none', name: 'Nobody', initials: 'NO');
      await expectLater(dl.download(surah: 1, reciter: silent, translations: const []), throwsA(isA<NoAudioToSave>()));
      expect(dl.recordFor(1), isNull);
    });

    test('one surah downloads with two reciters at once, and is counted', () async {
      final dl = Downloads(repoFor('full'))..useNativeDownloader = false;
      final a = dl.download(surah: 2, reciter: reciterById('ar.husarymujawwad'), translations: const []);
      final b = dl.download(surah: 2, reciter: reciterById('ar.hudhaify'), translations: const []);
      expect(dl.jobs.length, 2);
      final ra = await a, rb = await b;
      expect(ra!.bytes, 3 * 2048);
      expect(rb!.reciterId, 'ar.hudhaify');
      expect(dl.ayahFile('ar.hudhaify', 2, 3), isNotNull);
    });
  });

  group('video export', () {
    test('a tiny file or one whose video does not decode fails the check', () async {
      final dir = Directory.systemTemp.createTempSync('ov_vid');
      addTearDown(() => dir.deleteSync(recursive: true));
      var decodes = true;
      final ex = Exporter(QuranRepository(store: MemoryCacheStore()), Downloads(QuranRepository(store: MemoryCacheStore())),
          run: (_) async => decodes, workDir: () async => dir);
      final tiny = File('${dir.path}/tiny.mp4')..writeAsBytesSync(List.filled(2600, 0));
      expect(await ex.videoLooksRight(tiny.path, 6), isFalse);
      final big = File('${dir.path}/big.mp4')..writeAsBytesSync(List.filled(Exporter.minVideoBytes(6) + 1, 0));
      expect(await ex.videoLooksRight(big.path, 6), isTrue);
      decodes = false;
      expect(await ex.videoLooksRight(big.path, 6), isFalse);
    });
  });
}
