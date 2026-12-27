import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/repository.dart';

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-test';
}

/// Files in a folder of the test's own.
class _RootStore extends MemoryCacheStore {
  _RootStore(this.root);
  final String root;
  @override
  String? get filesRoot => root;
}

/// Downloads with the network replaced: every surah "downloads" at once,
/// except the ones told to fail or to wait.
class _FakeDownloads extends Downloads {
  _FakeDownloads(super.repo) : super(net: NetworkStatus.instance);
  final calls = <int>[];
  final failing = <int>{};
  int? holdAt;
  final hold = Completer<void>();
  final reached = Completer<void>();

  @override
  Future<DownloadRecord?> download({required int surah, required Reciter reciter, required List<String> translations, Reciter? voice}) async {
    calls.add(surah);
    if (failing.contains(surah)) throw Exception('server error');
    if (surah == holdAt) {
      reached.complete();
      await hold.future;
    }
    final r = DownloadRecord(surah, reciter.id, translations, voice?.id, 1000, DateTime(2026));
    debugAddRecord(r);
    return r;
  }
}

void main() {
  final net = NetworkStatus.instance;
  late _FakeDownloads dl;
  const plan = QuranPlan('ar.alafasy', ['en.sahih'], null);

  setUp(() async {
    net.debugSet(NetKind.unmetered);
    final repo = QuranRepository(store: _FilesStore())
      ..surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', 'Surah $i', '', 7, true)];
    dl = _FakeDownloads(repo)
      ..retryDelay = Duration.zero
      ..quranParallel = 1;
    await dl.init();
  });
  tearDown(() => net.debugSet(NetKind.unmetered));

  test('downloads all 114 surahs and skips the ones already saved', () async {
    for (var n = 1; n <= 50; n++) {
      dl.debugAddRecord(DownloadRecord(n, 'ar.alafasy', const [], null, 1000, DateTime(2026)));
    }
    await dl.startQuran(plan);
    await dl.quranIdle;
    expect(dl.calls.first, 51);
    expect(dl.calls.length, 64);
    expect(dl.quranDone, 114);
    expect(dl.quranState, QuranState.done);
    expect(dl.completeReciters, {'ar.alafasy'});
  });

  test('a recording of fewer surahs: only those are fetched, and it is complete', () async {
    await dl.startQuran(const QuranPlan('ov.sudaisshuraimurdu', ['ur.jalandhry'], null));
    await dl.quranIdle;
    expect(dl.calls, isNot(contains(36)), reason: 'Ya-Sin was not recorded');
    expect(dl.calls.length, 95);
    expect(dl.quranTotal, 95);
    expect(dl.quranState, QuranState.done);
    expect(dl.quranError, isNull);
    expect(dl.completeReciters, {'ov.sudaisshuraimurdu'});
  });

  test('pause keeps what is saved and resume carries on from there', () async {
    dl.holdAt = 5;
    await dl.startQuran(plan);
    await dl.reached.future;
    final paused = dl.pauseQuran();
    dl.hold.complete();
    await paused;
    expect(dl.quranState, QuranState.paused);
    expect(dl.quranDone, 5);
    await dl.resumeQuran();
    await dl.quranIdle;
    expect(dl.calls.where((n) => n <= 5).length, 5, reason: 'no surah downloaded twice');
    expect(dl.quranState, QuranState.done);
  });

  test('Wi-Fi only waits on mobile data and carries on when Wi-Fi returns', () async {
    net.debugSet(NetKind.metered);
    await dl.startQuran(plan);
    await dl.quranIdle;
    expect(dl.quranState, QuranState.waitingForNetwork);
    expect(dl.calls, isEmpty);
    net.debugSet(NetKind.unmetered);
    await Future.delayed(Duration.zero);
    await dl.quranIdle;
    expect(dl.quranState, QuranState.done);
  });

  test('losing Wi-Fi mid-way waits; "use mobile data" finishes it', () async {
    dl.holdAt = 10;
    await dl.startQuran(plan);
    await dl.reached.future;
    net.debugSet(NetKind.metered);
    dl.hold.complete();
    await dl.quranIdle;
    expect(dl.quranState, QuranState.waitingForNetwork);
    expect(dl.quranDone, 10);
    await dl.resumeQuran(allowMobileData: true);
    await dl.quranIdle;
    expect(dl.quranState, QuranState.done);
    expect(dl.quranPlan!.wifiOnly, isFalse);
  });

  test('a surah that keeps failing is retried, reported, and fetched on resume', () async {
    dl.failing.add(7);
    await dl.startQuran(plan);
    await dl.quranIdle;
    expect(dl.calls.where((n) => n == 7).length, 3);
    expect(dl.quranDone, 113);
    expect(dl.quranState, QuranState.paused);
    expect(dl.quranError, contains('1 surah could not be downloaded'));
    dl.failing.clear();
    await dl.resumeQuran();
    await dl.quranIdle;
    expect(dl.quranState, QuranState.done);
  });

  test('three surahs download at the same time', () async {
    var running = 0, most = 0;
    final par = _ParallelDownloads(dl.repo, onStart: () => most = (++running) > most ? running : most, onEnd: () => running--);
    await par.init();
    await par.startQuran(plan);
    await par.quranIdle;
    expect(most, 3);
    expect(par.quranState, QuranState.done);
  });

  test('a plan left running when the app closed is picked up again', () async {
    await dl.repo.store.write('quran_download', {...plan.toJson(), 'active': true});
    final again = _FakeDownloads(dl.repo)..retryDelay = Duration.zero;
    await again.init();
    expect(again.quranPlan!.reciterId, 'ar.alafasy');
    expect(again.quranState, QuranState.paused);
  });
  group('Library', () {
    test('Wi-Fi only can change while the download runs', () async {
      net.debugSet(NetKind.metered);
      await dl.startQuran(plan);
      await dl.quranIdle;
      expect(dl.quranState, QuranState.waitingForNetwork);
      await dl.setWifiOnly(false);
      await Future<void>.delayed(Duration.zero);
      await dl.quranIdle;
      expect(dl.quranState, QuranState.done, reason: 'carried on on mobile data');
      expect(dl.quranPlan!.wifiOnly, isFalse);
    });

    test('turning Wi-Fi only on mid-way on mobile data waits', () async {
      net.debugSet(NetKind.metered);
      dl.holdAt = 5;
      unawaited(dl.startQuran(const QuranPlan('ar.alafasy', ['en.sahih'], null, wifiOnly: false)));
      await dl.reached.future;
      await dl.setWifiOnly(true);
      dl.hold.complete();
      await dl.quranIdle;
      expect(dl.quranState, QuranState.waitingForNetwork);
      expect(dl.quranDone, lessThan(114));
      net.debugSet(NetKind.unmetered);
      await Future<void>.delayed(Duration.zero);
      await dl.quranIdle;
      expect(dl.quranState, QuranState.done);
    });

    test('the saved reciters: everyone with a saved surah, and the one being saved', () async {
      dl.debugAddRecord(DownloadRecord(1, 'ar.husary', const [], null, 3000, DateTime(2026)));
      dl.debugAddRecord(DownloadRecord(2, 'ar.husary', const [], null, 3000, DateTime(2026)));
      dl.holdAt = 1;
      unawaited(dl.startQuran(const QuranPlan('ar.mahermuaiqly', ['en.sahih'], null)));
      await dl.reached.future;
      expect({for (final r in dl.savedReciters) r.id: (r.surahs, r.bytes)}, {'ar.husary': (2, 6000), 'ar.mahermuaiqly': (0, 0)});
      expect(dl.savedReciters.first.complete, isFalse);
      dl.hold.complete();
      await dl.cancelQuran();
      expect(dl.savedReciters.map((r) => r.id), ['ar.husary', 'ar.mahermuaiqly'], reason: 'one surah of Maher was saved before Cancel');
    });

    test('Remove all downloads forgets every surah and the complete-Quran download', () async {
      dl.holdAt = 3;
      unawaited(dl.startQuran(plan));
      await dl.reached.future;
      dl.debugAddRecord(DownloadRecord(9, 'ar.husary', const [], null, 3000, DateTime(2026)));
      dl.hold.complete();
      await dl.removeAll();
      expect(dl.records, isEmpty);
      expect(dl.quranPlan, isNull);
      expect(dl.quranState, QuranState.idle);
    });

    test('Check saved files for one reciter checks only theirs', () async {
      // No files on "the phone": every surah checked is incomplete.
      dl.debugAddRecord(DownloadRecord(1, 'ar.husary', const [], null, 3000, DateTime(2026)));
      dl.debugAddRecord(DownloadRecord(1, 'ar.alafasy', const [], null, 3000, DateTime(2026)));
      expect(await dl.verify(reciterId: 'ar.husary'), 1);
      expect(dl.records.map((r) => r.reciterId), ['ar.alafasy']);
    });

    group('on the disk', () {
      late Directory root;
      late Downloads d;
      setUp(() async {
        root = Directory.systemTemp.createTempSync('ov-lib');
        final repo = QuranRepository(store: _RootStore(root.path))..surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', 'Surah $i', '', 7, true)];
        d = Downloads(repo, net: net);
      });
      tearDown(() => root.deleteSync(recursive: true));

      test('plays kept for next time: their size, and clearing them', () async {
        await d.init();
        expect(await d.streamCacheBytes(), 0);
        File('${root.path}/stream/ar.alafasy_67.mp3')
          ..createSync(recursive: true)
          ..writeAsBytesSync(List.filled(1000, 0));
        File('${root.path}/stream/ar.alafasy_1.mp3').writeAsBytesSync(List.filled(500, 0));
        File('${root.path}/stream/ar.alafasy_2.mp3.part').writeAsBytesSync(List.filled(70, 0));
        expect(await d.streamCacheBytes(), 1500, reason: 'a part still coming is not counted');
        await d.clearStreamCache();
        expect(await d.streamCacheBytes(), 0);
        expect(Directory('${root.path}/stream').listSync(), isEmpty);
      });

      test('the length of a saved surah is read from the phone, never fetched', () async {
        final r = reciterById('ar.mahermuaiqly');
        final rec = DownloadRecord(67, r.id, const [], null, 1000, DateTime(2026));
        File('${root.path}/audio/${r.id}/${r.recordingName(67)}.mp3')
          ..createSync(recursive: true)
          ..writeAsBytesSync([0]);
        await d.init();
        expect(await d.savedLength(rec), isNull, reason: 'nothing known yet');
        await d.repo.store.write('len_${r.id}_67', 312000); // as the player measured it
        expect(await d.savedLength(rec), const Duration(minutes: 5, seconds: 12));
      });
    });
  });
}

class _ParallelDownloads extends Downloads {
  _ParallelDownloads(super.repo, {required this.onStart, required this.onEnd}) : super(net: NetworkStatus.instance);
  final void Function() onStart, onEnd;

  @override
  Future<DownloadRecord?> download({required int surah, required Reciter reciter, required List<String> translations, Reciter? voice}) async {
    onStart();
    await Future.delayed(const Duration(milliseconds: 2));
    onEnd();
    final r = DownloadRecord(surah, reciter.id, translations, voice?.id, 1000, DateTime(2026));
    debugAddRecord(r);
    return r;
  }
}
