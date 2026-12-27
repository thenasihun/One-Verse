// The 8 surahs that play Quran.com's file with QUL's word timings from our data
// site, the recording that plays when the site is away, and the admin panel's
// choices in board/audio. The servers are played by fakes here.

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/audio_choices.dart';
import 'package:oneverse/data/board.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/audio_board.dart';
import 'package:oneverse/state/notice_board.dart';
import 'package:oneverse/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers getJson from a function; records the addresses asked for.
class _Api implements Api {
  _Api(this.answer);
  final Future<dynamic> Function(String url) answer;
  final asked = <String>[];

  @override
  Dio get dio => Api.instance.dio;

  @override
  Future<dynamic> getJson(String url, {Map<String, dynamic>? query}) {
    asked.add(url);
    return answer(url);
  }
}

class _FilesStore extends MemoryCacheStore {
  _FilesStore(this.root);
  final String root;
  @override
  String? get filesRoot => root;
}

/// A value as Firestore's REST API writes it.
Map<String, Object?> _fs(Object? v) => switch (v) {
      String() => {'stringValue': v},
      bool() => {'booleanValue': v},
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

Map<String, Object?> _audio(Map<String, Object?> m) => {
      'name': 'projects/nasihun-one-verse/databases/(default)/documents/board/audio',
      ..._fs(m)['mapValue'] as Map<String, Object?>,
    };

/// Our real timings of Sudais' Al-Qasas, as tool/qul/site.mjs makes them.
final _qasas = jsonDecode(File('test/fixtures/qul-sudais-28.json').readAsStringSync()) as Map<String, dynamic>;

/// mp3quran.net's ayah timings for any surah: ayah a starts at a * 5 s.
List<Map<String, int>> _mp3quran(int ayahs) => [
      for (var a = 1; a <= ayahs; a++) {'ayah': a, 'start_time': a * 5000, 'end_time': a * 5000 + 5000},
    ];

const _offline = NetworkException('No internet connection', offline: true);

final _surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', 'Surah $i', '', ayahCounts[i - 1], true)];

void main() {
  final sudais = reciterById('ar.abdurrahmaansudais');
  final basit = reciterById('ar.abdulbasitmurattal');

  setUp(() => AudioChoices.current = const AudioChoices());
  tearDown(() => AudioChoices.current = const AudioChoices());

  group('our timings', () {
    test('the 8 surahs, each with the recording that played before as its fallback', () {
      expect({for (final r in reciters) if (r.hosted.isNotEmpty) r.id: r.hosted}, {
        'ar.abdurrahmaansudais': {3, 5, 28},
        'ar.shaatree': {10, 17, 59},
        'ov.tunaiji': {72},
        'ar.abdulbasitmurattal': {2},
      });
      for (final r in reciters) {
        for (final n in r.hosted) {
          expect(r.timing!.kind, TimingKind.qdc, reason: 'our timings are for Quran.com files');
          expect(r.replaced, contains(n), reason: '${r.id} $n has a fallback');
          expect((r.useIn(n), r.fallbackIn(n)), (AudioUse.qul, AudioUse.replacement));
        }
      }
      expect(sudais.fallbackIn(4), isNull, reason: 'Al-Nisa keeps its replacement');
      expect(sudais.fallbackIn(1), isNull);
    });

    test("the file on our site is read in Quran.com's shape, with the hand fixes", () {
      final t = QuranRepository.parseHostedTiming(_qasas, 88);
      expect(t.audioUrl, 'https://download.quranicaudio.com/qdc/abdurrahmaan_as_sudais/murattal/28.mp3');
      expect(t.ayahs, hasLength(88));
      expect(t.ayahs[0].to, 6900, reason: 'ta sin mim, measured by hand');
      expect(t.ayahs[0].segments, [[1, 700, 6700]]);
      expect(t.ayahs[1].from, 6900);
      expect(t.hasWords, isTrue);
      for (var i = 1; i < 88; i++) {
        expect(t.ayahs[i].from, greaterThanOrEqualTo(t.ayahs[i - 1].from));
      }
      expect(() => QuranRepository.parseHostedTiming(_qasas, 87), throwsFormatException, reason: 'a surah of another length');
      expect(() => QuranRepository.parseHostedTiming('<html>Sign in to the Wi-Fi</html>', 88), throwsFormatException);
      expect(() => QuranRepository.parseHostedTiming({..._qasas, 'audio_url': 'http://x/28.mp3'}, 88), throwsFormatException);
    });

    test("Sudais' Al-Qasas plays Quran.com's file word by word, with the timings from our site", () async {
      final api = _Api((url) async => url.startsWith(Endpoints.data) ? _qasas : fail('asked $url'));
      final repo = QuranRepository(store: MemoryCacheStore(), api: api)..surahs = _surahs;
      final t = (await repo.timing(sudais, 28))!;
      expect(api.asked, ['https://nasihun-one-verse-data.web.app/timings/ar.abdurrahmaansudais/28.json']);
      expect((t.audioUrl, t.recording, t.hasWords), ('https://download.quranicaudio.com/qdc/abdurrahmaan_as_sudais/murattal/28.mp3', '28_q1', true));
      expect(await repo.isCached('timing_ar.abdurrahmaansudais_28_q1'), isTrue);
    });

    test('word sync is told for each surah', () {
      expect([for (final n in [1, 3, 4, 28]) sudais.syncLabelIn(n)], ['Word sync', 'Word sync', 'Ayah sync', 'Word sync']);
      expect(basit.syncLabelIn(2), 'Word sync');
      expect(reciterById('ov.tunaiji').syncLabelIn(10), 'Ayah sync', reason: 'Yunus keeps its replacement');
      expect(reciterById('ov.idreesabkar').syncLabelIn(63), 'Ayah sync');
      expect(sudais.hasWordSync, isTrue, reason: 'the reciter as a whole is still word sync');
    });
  });

  group('when our site cannot be reached', () {
    test('and nothing is kept: the recording that played before, with its own timings and name', () async {
      final api = _Api((url) async => url.startsWith(Endpoints.data) ? throw _offline : _mp3quran(200));
      final repo = QuranRepository(store: MemoryCacheStore(), api: api)..surahs = _surahs;
      final t = (await repo.timing(sudais, 3))!;
      expect((t.audioUrl, t.recording, t.hasWords), ('https://cdn.mp3quran.net/audio/abdulrahman-sudais/r1/003.mp3', '3_r2', false));
      expect(t.ayahs, hasLength(200));
      expect(await repo.timing(basit, 2), isNull, reason: "Abdul Basit's Al-Baqarah: his ayah files");
    });

    test('and they are kept on the phone: ours, also offline', () async {
      var down = false;
      final api = _Api((url) async => down ? throw _offline : _qasas);
      final repo = QuranRepository(store: MemoryCacheStore(), api: api)..surahs = _surahs;
      await repo.timing(sudais, 28);
      down = true;
      final t = (await repo.timing(sudais, 28))!;
      expect((t.recording, t.hasWords), ('28_q1', true));
    });

    for (final (what, answer) in [
      ('the site has no such file (404)', () => throw const NetworkException('Server answered 404', status: 404)),
      ('it answers with an error (503)', () => throw const NetworkException('Server answered 503', status: 503)),
      ('something else answers, as a hotel Wi-Fi does', () => '<html>Sign in</html>'),
      ('the file is cut short', () => {..._qasas, 'verse_timings': (_qasas['verse_timings'] as List).take(40).toList()}),
    ]) {
      test('or $what: the fallback, and nothing wrong is kept', () async {
        final store = MemoryCacheStore();
        final api = _Api((url) async => url.startsWith(Endpoints.data) ? answer() : _mp3quran(88));
        final repo = QuranRepository(store: store, api: api)..surahs = _surahs;
        expect((await repo.timing(sudais, 28))!.recording, '28_r2');
        expect(await store.read('timing_ar.abdurrahmaansudais_28_q1'), isNull);
      });
    }

    test('a fallback that cannot be had either is an error the player shows', () async {
      final repo = QuranRepository(store: MemoryCacheStore(), api: _Api((_) async => throw _offline))..surahs = _surahs;
      await expectLater(repo.timing(sudais, 3), throwsA(isA<NetworkException>()));
    });
  });

  group('recording names and saved copies', () {
    late Directory dir;
    late _FilesStore store;
    late String audio;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('ov_qul');
      store = _FilesStore('${dir.path}/files');
      audio = '${dir.path}/files/audio';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    File put(String path) => File('$audio/$path')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(10, 1));
    Future<void> saved(Reciter r, List<int> surahs) =>
        store.write('downloads_index', {for (final n in surahs) '${n}_${r.id}': DownloadRecord(n, r.id, const [], null, 10, DateTime(2026)).toJson()});

    test('each recording of a surah has its own name in caches and files', () {
      final dl = Downloads(QuranRepository(store: store));
      expect([for (final n in [1, 3, 4]) sudais.recordingName(n)], ['1', '3_q1', '4_r2']);
      expect(QuranRepository.timingKey(sudais, 3), 'timing_ar.abdurrahmaansudais_3_q1');
      expect(dl.streamCacheFile(sudais.id, 3), '${dir.path}/files/stream/ar.abdurrahmaansudais_3_q1.mp3');
      expect(dl.streamCacheFile(sudais.id, 3, recording: '3_r2'), endsWith('ar.abdurrahmaansudais_3_r2.mp3'));
      put('${sudais.id}/3_r2.mp3');
      expect(dl.chapterFile(sudais.id, 3), isNull);
      expect(dl.chapterFile(sudais.id, 3, recording: '3_r2'), isNotNull);
    });

    test('copies of other recordings are no longer saved: a full file goes to the stream cache, ayah files go', () async {
      put('${sudais.id}/3_r2.mp3'); // mp3quran.net's, saved before our timings
      put('${sudais.id}/5.mp3'); // Quran.com's, saved before it was replaced
      put('${sudais.id}/4_r2.mp3'); // still the one chosen
      put('${sudais.id}/1.mp3');
      for (var a = 1; a <= 3; a++) {
        put('${basit.ayahEdition}/2/$a.mp3'); // Abdul Basit's Al-Baqarah as ayah files
      }
      await saved(sudais, [1, 3, 4, 5]);
      final index = Map<String, dynamic>.from((await store.read('downloads_index'))!.data as Map)
        ..addAll({'2_${basit.id}': DownloadRecord(2, basit.id, const [], null, 10, DateTime(2026)).toJson()});
      await store.write('downloads_index', index);

      final dl = Downloads(QuranRepository(store: store))..useNativeDownloader = false;
      await dl.init();
      expect([for (final n in [1, 3, 4, 5]) dl.recordFor(n, sudais.id) != null], [true, false, true, false]);
      expect(dl.recordFor(2, basit.id), isNull);
      expect(Directory('$audio/${basit.ayahEdition}/2').existsSync(), isFalse);
      expect(File('$audio/${sudais.id}/3_r2.mp3').existsSync(), isFalse);
      expect(dl.cachedStream(sudais.id, 3, recording: '3_r2'), isNotNull, reason: 'it still plays offline as the fallback');
      expect(dl.cachedStream(sudais.id, 5, recording: '5'), isNotNull);
      expect(dl.chapterFile(sudais.id, 4), isNotNull);

      // Saved again, now with our timings: it stays after a restart.
      put('${sudais.id}/3_q1.mp3');
      await saved(sudais, [1, 3, 4]);
      final again = Downloads(QuranRepository(store: store))..useNativeDownloader = false;
      await again.init();
      expect(again.recordFor(3, sudais.id), isNotNull);
      expect(again.chapterFile(sudais.id, 3), isNotNull);
    });

    test('they follow the admin panel: a new choice drops the copy of the one before', () async {
      put('${sudais.id}/3_q1.mp3');
      await saved(sudais, [3]);
      final dl = Downloads(QuranRepository(store: store))..useNativeDownloader = false;
      await dl.init();
      expect(dl.recordFor(3, sudais.id), isNotNull);

      AudioChoices.current = const AudioChoices(uses: {'ar.abdurrahmaansudais': {3: AudioUse.replacement}});
      await dl.dropUnchosen();
      expect(dl.recordFor(3, sudais.id), isNull);
      expect(dl.cachedStream(sudais.id, 3, recording: '3_q1'), isNotNull);
      expect(sudais.recordingName(3), '3_r2');

      // A choice for a surah the catalog does not replace.
      put('${sudais.id}/1.mp3');
      dl.debugAddRecord(DownloadRecord(1, sudais.id, const [], null, 10, DateTime(2026)));
      AudioChoices.current = const AudioChoices(uses: {'ar.abdurrahmaansudais': {1: AudioUse.qul}});
      await dl.dropUnchosen();
      expect((sudais.recordingName(1), dl.recordFor(1, sudais.id)), ('1_q1', null));
    });

    test('what plays when our site is away is never saved', () async {
      final repo = QuranRepository(store: store, api: _Api((url) async => url.startsWith(Endpoints.data) ? throw _offline : _mp3quran(200)))..surahs = _surahs;
      // The text and ayah list are kept already: only the timings are missing.
      for (final (r, n) in [(basit, 2), (sudais, 3)]) {
        await store.write(QuranRepository.wordsKey(n), const []);
        await store.write(QuranRepository.ayahAudioKey(r.ayahEdition!, n), ['https://cdn.example/$n/1.mp3']);
      }
      final dl = Downloads(repo)..useNativeDownloader = false;
      await dl.init();
      await expectLater(dl.download(surah: 3, reciter: sudais, translations: const []), throwsA(isA<NetworkException>()));
      await expectLater(dl.download(surah: 2, reciter: basit, translations: const []), throwsA(isA<NetworkException>()));
      expect(dl.records, isEmpty);
      expect(Directory(audio).existsSync() ? Directory(audio).listSync(recursive: true).whereType<File>() : const [], isEmpty);
    });
  });

  group('board/audio', () {
    test('what the panel writes is what the app reads', () {
      final c = AudioChoices.fromFirestore(_audio({
        'hidden': ['ov.islamsobhi'],
        'recordings': [
          {'reciter': 'ar.abdurrahmaansudais', 'surah': 3, 'use': 'replacement'},
          {'reciter': 'ar.abdurrahmaansudais', 'surah': 4, 'use': 'quran.com'},
          {'reciter': 'ar.shaatree', 'surah': 10, 'use': 'qul'},
        ],
      }));
      expect(c.hidden, {'ov.islamsobhi'});
      expect(c.uses, {
        'ar.abdurrahmaansudais': {3: AudioUse.replacement, 4: AudioUse.quranCom},
        'ar.shaatree': {10: AudioUse.qul},
      });
      AudioChoices.current = c;
      expect([for (final n in [3, 4, 5]) (sudais.useIn(n), sudais.recordingName(n))],
          [(AudioUse.replacement, '3_r2'), (AudioUse.quranCom, '4'), (AudioUse.qul, '5_q1')]);
      expect(sudais.timingFor(4)!.kind, TimingKind.qdc);
      expect(sudais.syncLabelIn(3), 'Ayah sync');
      expect(sudais.fallbackIn(3), isNull, reason: 'only our timings have a fallback');
      expect(reciterById('ov.islamsobhi').hidden, isTrue);
    });

    test('odd or missing data is the catalog as built', () {
      for (final odd in <Object?>[
        null,
        'x',
        {'fields': 'x'},
        _audio({}),
        _audio({'hidden': 'ov.islamsobhi', 'recordings': {'a': 1}}),
        _audio({
          'hidden': [5, '', 'A/B', 'x' * 65],
          'recordings': [
            'x',
            {'reciter': 'ar.abdurrahmaansudais', 'surah': 0, 'use': 'qul'},
            {'reciter': 'ar.abdurrahmaansudais', 'surah': 115, 'use': 'qul'},
            {'reciter': 'ar.abdurrahmaansudais', 'surah': '3', 'use': 'qul'},
            {'reciter': 'ar.abdurrahmaansudais', 'surah': 3, 'use': 'QUL'},
            {'reciter': 'ar.abdurrahmaansudais', 'surah': 3, 'use': 'default'},
            {'reciter': 'ar.abdurrahmaansudais', 'surah': 3},
            {'surah': 3, 'use': 'replacement'},
          ],
        }),
      ]) {
        expect(AudioChoices.fromFirestore(odd).isEmpty, isTrue, reason: '$odd');
      }
    });

    test('a choice a surah cannot have is the catalog\'s', () {
      AudioChoices.current = const AudioChoices(uses: {
        'ov.idreesabkar': {63: AudioUse.qul}, // not a Quran.com recording
        'ar.alafasy': {1: AudioUse.replacement}, // nothing replaces it
        'ov.hausa': {1: AudioUse.quranCom}, // ayah files only
        'ar.nobody': {1: AudioUse.qul},
      });
      expect(reciterById('ov.idreesabkar').useIn(63), AudioUse.replacement);
      expect(reciterById('ar.alafasy').useIn(1), AudioUse.quranCom);
      expect(reciterById('ov.hausa').timingFor(1), isNull);
    });

    test('only reciters can be hidden, and never all of them', () async {
      CacheStore.instance = MemoryCacheStore();
      Future<AudioChoices> heard(List<String> hidden) async {
        await AudioBoard(get: (_) async => _audio({'hidden': hidden})).look();
        return AudioChoices.current;
      }

      expect((await heard(['ov.islamsobhi', 'en.walk', 'ar.nobody'])).hidden, {'ov.islamsobhi'});
      expect((await heard([for (final r in reciters) r.id])).hidden, isEmpty);
    });

    test('a hidden reciter is not offered; the one chosen gives way to the first, and the person is told once', () async {
      SharedPreferences.setMockInitialValues({'reciter': 'ar.abdurrahmaansudais'});
      final settings = Settings();
      await settings.load();
      final board = AudioBoard();
      final told = <String>[];
      board.told.addListener(() => told.add(board.told.value ?? ''));

      AudioChoices.current = const AudioChoices(hidden: {'ar.abdurrahmaansudais', 'ar.alafasy'});
      expect(AudioBoard.shown.map((r) => r.id), isNot(contains('ar.abdurrahmaansudais')));
      board.keepShown(settings);
      expect(settings.reciterId, 'ar.mahermuaiqly', reason: 'Alafasy, the first, is hidden too');
      expect(told, ['Abdur-Rahman As-Sudais is not available for now. Maher Al-Muaiqly recites instead.']);
      board.keepShown(settings);
      expect(told, hasLength(1));
      expect(settings.prefs.getString('reciter'), 'ar.mahermuaiqly');
    });

    test('kept on the phone, used from the start, and changes are passed on', () async {
      CacheStore.instance = MemoryCacheStore();
      final doc = _audio({
        'recordings': [
          {'reciter': 'ar.abdurrahmaansudais', 'surah': 3, 'use': 'replacement'},
        ],
      });
      var changes = 0;
      final first = AudioBoard(get: (_) async => doc)..onChange = () => changes++;
      await first.look();
      await first.look();
      expect(changes, 1, reason: 'the same answer again changes nothing');

      AudioChoices.current = const AudioChoices();
      final next = AudioBoard(get: (_) async => throw _offline);
      await next.load(); // the app opens offline
      expect(sudais.recordingName(3), '3_r2');
      await next.look();
      expect(sudais.recordingName(3), '3_r2', reason: 'no answer changes nothing');

      await AudioBoard(get: (_) async => '<html>Sign in</html>').look();
      expect(sudais.recordingName(3), '3_r2', reason: 'a page that is not the document is no answer');
      await AudioBoard(get: (_) async => null).look(); // the panel never wrote it (404)
      expect(sudais.recordingName(3), '3_q1');
    });

    testWidgets("it is read when board/live is, on that one's schedule", (t) async {
      CacheStore.instance = MemoryCacheStore();
      NetworkStatus.instance.debugSet(NetKind.unmetered);
      SharedPreferences.setMockInitialValues({});
      var lives = 0, audios = 0;
      final notice = NoticeBoard(
        now: () => t.binding.clock.now(),
        get: (url) async {
          if (url == Board.url) lives++;
          return null;
        },
        version: () async => '2.3.0',
        alongside: () async => audios++,
      );
      addTearDown(notice.dispose);
      await notice.check();
      await t.pump(const Duration(minutes: 10));
      await notice.check();
      expect((lives, audios), (1, 1));
      await t.pump(const Duration(minutes: 5));
      await notice.check();
      expect((lives, audios), (2, 2));
    });
  });
}
