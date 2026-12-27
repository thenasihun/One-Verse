import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/catalog_choices.dart';
import 'package:oneverse/data/device_storage.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/playlists.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/playlists_screen.dart';
import 'package:oneverse/ui/screens/download_settings_screen.dart';
import 'package:oneverse/ui/screens/downloads_screen.dart';
import 'package:oneverse/ui/screens/library_parts.dart';
import 'package:oneverse/ui/screens/library_reciter_screen.dart';
import 'package:oneverse/ui/sheets.dart';
import 'package:oneverse/ui/study.dart';
import 'package:oneverse/ui/widgets/common.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-test';
}

/// Downloads without the network or the disk: every surah "downloads" at
/// once (or waits at [holdAt]); removing is noted; the stream cache is a
/// number.
class _FakeDownloads extends Downloads {
  _FakeDownloads(super.repo) : super(net: NetworkStatus.instance);
  int? holdAt;

  /// Made inside each test, so it completes in the test's fake-async zone.
  late Completer<void> hold;
  final removed = <String>[];
  final removedReciters = <String>[];
  bool removedAll = false;
  int kept = 0, keptCleared = 0;
  final verified = <String?>[];

  @override
  Future<DownloadRecord?> download({required int surah, required Reciter reciter, required List<String> translations, Reciter? voice}) async {
    if (surah == holdAt) await hold.future;
    final r = DownloadRecord(surah, reciter.id, translations, voice?.id, 15 << 20, DateTime(2026));
    debugAddRecord(r);
    return r;
  }

  void add(DownloadRecord r) {
    debugAddRecord(r);
    notifyListeners();
  }

  @override
  Future<void> remove(DownloadRecord r) async => removed.add('${r.surah}_${r.reciterId}');
  @override
  Future<void> removeReciter(String reciterId) async => removedReciters.add(reciterId);
  @override
  Future<void> removeAll() async => removedAll = true;
  @override
  Future<int> streamCacheBytes() async => kept;
  @override
  Future<void> clearStreamCache() async {
    keptCleared++;
    kept = 0;
  }

  @override
  Future<int> audioBytes() async => records.fold<int>(0, (t, r) => t + r.bytes);
  /// The size of a whole download, without asking the network.
  @override
  Future<int?> estimateQuranBytes(Reciter r, {Reciter? voice}) async => 1700 << 20;
  @override
  Future<int> verify({String? reciterId}) async {
    verified.add(reciterId);
    return 0;
  }
}

/// Counts how often it is told to go on with the chosen reciter.
class _FakePlayback extends Fake with ChangeNotifier implements Playback {
  int reloads = 0;
  @override
  Future<void> reload() async => reloads++;
  @override
  Playlist? run;
  @override
  bool ayahWiseWith(Reciter r) => r.hasAyahSync;
}

DownloadRecord _rec(int surah, String reciterId, {int mb = 15, String? voice}) =>
    DownloadRecord(surah, reciterId, const ['en.sahih'], voice, mb << 20, DateTime(2026));

void main() {
  late _FakeDownloads dl;
  late Settings settings;
  late _FakePlayback pb;
  late List<String> pushed;
  Widget app0(Widget home) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: dl.repo),
          ChangeNotifierProvider<Downloads>.value(value: dl),
          ChangeNotifierProvider<Playback>.value(value: pb),
          ChangeNotifierProvider.value(value: OfflineSync(dl.repo)),
          ChangeNotifierProvider.value(value: NetworkStatus.instance),
        ],
        child: MaterialApp(
          theme: AppTheme.build(Brightness.dark),
          navigatorObservers: [_Pushed(pushed)],
          home: home,
        ),
      );
  Widget app() => app0(const Scaffold(body: DownloadsScreen()));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final store = _FilesStore();
    CacheStore.instance = store;
    settings = Settings();
    await settings.load();
    final repo = QuranRepository(store: store)
      ..surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', 'Surah $i', '', 7, true)];
    dl = _FakeDownloads(repo)
      ..retryDelay = Duration.zero
      ..quranParallel = 1;
    await dl.init();
    pb = _FakePlayback();
    pushed = [];
  });
  tearDown(() {
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    DeviceStorage.freeBytes = () async => null;
  });

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(1179, 4500);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  group('Library tab', () {
    testWidgets('nothing saved: one button for the whole Quran', (t) async {
      phone(t);
      await t.pumpWidget(app());
      expect(find.text('Nothing saved yet'), findsOneWidget);
      expect(find.text('Download complete Quran'), findsOneWidget);
      expect(find.text('One Verse uses'), findsNothing, reason: 'no storage card before anything is saved');
      expect(find.text('Bookmarks'), findsOneWidget, reason: 'Bookmarks and Playlists stay reachable');
      expect(find.text('Playlists'), findsOneWidget);
    });

    testWidgets('complete Quran: start, pause, resume, saved', (t) async {
      phone(t);
      await t.pumpWidget(app());
      dl
        ..holdAt = 40
        ..hold = Completer();
      unawaited(dl.startQuran(const QuranPlan('ar.alafasy', ['en.sahih'], null)));
      await t.pump();
      await t.pump();
      expect(find.text('Complete Quran'), findsOneWidget);
      expect(find.bySemanticsLabel('39 of 114 surahs saved'), findsOneWidget, reason: 'the ring');
      expect(find.text('of 114'), findsOneWidget);
      expect(find.textContaining('Saving Surah 40 on Wi-Fi · '), findsOneWidget);
      expect(find.text('Saving'), findsOneWidget, reason: 'the tag on the reciter being saved');

      await t.tap(find.text('Pause'));
      dl.hold.complete();
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('40 of 114 surahs saved'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);
      expect(find.textContaining('Paused · 600 MB saved'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget, reason: 'the tag');

      await t.tap(find.text('Resume'));
      await t.pumpAndSettle();
      await t.runAsync(() => dl.quranIdle);
      await t.pumpAndSettle();
      expect(find.text('Complete Quran saved'), findsOneWidget);
      expect(find.text('All 114 surahs play without internet · 1.7 GB'), findsOneWidget);
      expect(find.text('All 114 surahs · 1.7 GB'), findsOneWidget, reason: 'one row for the whole Quran, not 114');
      expect(find.text('In use'), findsOneWidget);
      expect(find.text('Download for another reciter'), findsOneWidget);
    });

    testWidgets('Cancel stops the download; what is saved stays', (t) async {
      phone(t);
      await t.pumpWidget(app());
      dl
        ..holdAt = 3
        ..hold = Completer();
      unawaited(dl.startQuran(const QuranPlan('ar.alafasy', ['en.sahih'], null)));
      await t.pump();
      await t.pump();
      await t.tap(find.text('Cancel'));
      dl.hold.complete();
      await t.pumpAndSettle();
      expect(dl.quranPlan, isNull);
      expect(dl.records.length, 3);
      expect(find.text('Download complete Quran'), findsOneWidget);
    });

    testWidgets('waiting for Wi-Fi offers mobile data', (t) async {
      phone(t);
      NetworkStatus.instance.debugSet(NetKind.metered);
      await t.pumpWidget(app());
      await dl.startQuran(const QuranPlan('ar.alafasy', ['en.sahih'], null));
      await t.runAsync(() => dl.quranIdle);
      await t.pump();
      expect(find.textContaining('Waiting for Wi-Fi'), findsOneWidget);
      await t.tap(find.text('Use mobile data'));
      await t.runAsync(() => dl.quranIdle);
      await t.pumpAndSettle();
      expect(find.text('Complete Quran saved'), findsOneWidget);
    });

    testWidgets('the sheet starts the complete Quran with the chosen options', (t) async {
      phone(t);
      await t.pumpWidget(app());
      await t.tap(find.text('Download complete Quran'));
      await t.pumpAndSettle();
      expect(find.text('114 surahs · 6,236 ayahs'), findsOneWidget);
      expect(find.text('Wi-Fi only'), findsOneWidget);
      expect(find.text('Quran text'), findsOneWidget);

      await t.tap(find.text('Wi-Fi only'));
      await t.pump();
      final start = find.widgetWithIcon(GoldButton, Icons.download_for_offline_rounded);
      await t.ensureVisible(start);
      await t.pumpAndSettle();
      await t.tap(start);
      await t.pumpAndSettle();
      await t.runAsync(() => dl.quranIdle);
      await t.pumpAndSettle();
      expect(dl.quranPlan!.reciterId, 'ar.alafasy');
      expect(dl.quranPlan!.wifiOnly, isFalse);
      expect(dl.quranPlan!.translations, ['en.sahih']);
      expect(find.text('Complete Quran saved'), findsOneWidget);
    });

    testWidgets('storage: a piece for each reciter and for the text, and the free space', (t) async {
      phone(t);
      DeviceStorage.freeBytes = () async => (41.2 * (1 << 30)).round();
      for (final n in [1, 2, 3]) {
        dl.add(_rec(n, 'ar.alafasy', mb: 20));
      }
      dl.add(_rec(36, 'ar.mahermuaiqly', mb: 14));
      await dl.repo.store.write('words_1', List.filled(4000, 'x'));
      final text = await CacheStore.instance.sizeOf('');
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      expect(find.text('41.2 GB free on phone'), findsOneWidget);
      expect(find.text(libSize((74 << 20) + text)), findsOneWidget, reason: 'One Verse uses: the reciters and the text');
      expect(find.text('60 MB'), findsOneWidget);
      expect(find.text('14 MB'), findsOneWidget);
      expect(find.text('Text and timings'), findsOneWidget);
      expect(find.text(libSize(text)), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Storage: Mishary Alafasy 60 MB, Maher Al-Muaiqly 14 MB, Text and timings')), findsOneWidget);

      // A phone that cannot say: no pill, rather than a made-up number.
      DeviceStorage.freeBytes = () async => null;
      dl.add(_rec(4, 'ar.alafasy'));
      await t.pumpAndSettle();
      expect(find.textContaining('free on phone'), findsNothing);
    });

    testWidgets('streams kept for next time count too', (t) async {
      phone(t);
      dl
        ..add(_rec(1, 'ar.alafasy', mb: 20))
        ..kept = 212 << 20;
      await t.pumpWidget(app());
      await t.pumpAndSettle();
      expect(find.text('Auto-saved plays'), findsOneWidget);
      expect(find.text('212 MB'), findsOneWidget);
    });

    testWidgets('the reciter list: in use first, then the one being saved, then by size', (t) async {
      phone(t);
      for (final n in [1, 2, 3, 4]) {
        dl.add(_rec(n, 'ar.husary', mb: 30));
      }
      dl.add(_rec(1, 'ar.alafasy', mb: 5));
      dl.add(_rec(2, 'ov.idreesabkar', mb: 2));
      dl
        ..holdAt = 1
        ..hold = Completer();
      unawaited(dl.startQuran(const QuranPlan('ar.mahermuaiqly', ['en.sahih'], null)));
      await t.pumpWidget(app());
      await t.pump();
      final names = [for (final r in ['ar.alafasy', 'ar.mahermuaiqly', 'ar.husary', 'ov.idreesabkar']) reciterById(r).name];
      final ys = [for (final n in names) t.getTopLeft(find.bySemanticsLabel(RegExp('^$n, '))).dy];
      expect(ys, orderedEquals([...ys]..sort()), reason: '$names');
      expect(find.text('0 of 114 surahs'), findsOneWidget, reason: 'the reciter being saved, before the first surah is in');
      expect(find.text('4 surahs · 120 MB'), findsOneWidget);
      dl.hold.complete();
      await t.runAsync(dl.cancelQuran);
    });

    testWidgets('offline: what still plays, and the download waits for a connection', (t) async {
      phone(t);
      for (final n in [1, 2]) {
        dl.add(_rec(n, 'ar.alafasy'));
      }
      dl.add(_rec(3, 'ar.husary'));
      NetworkStatus.instance.debugSet(NetKind.offline);
      await dl.startQuran(const QuranPlan('ar.alafasy', ['en.sahih'], null));
      await t.runAsync(() => dl.quranIdle);
      await t.pumpWidget(app());
      await t.pump();
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('No internet, and that is fine: all 2 saved reciters still play.'), findsOneWidget);
      expect(find.text('Waiting for a connection'), findsOneWidget);
      expect(find.text('2 of 114 saved. It carries on by itself when you are back online.'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
      expect(find.byTooltip('Download settings'), findsOneWidget, reason: 'the settings stay reachable offline');

      NetworkStatus.instance.debugSet(NetKind.unmetered);
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pumpAndSettle();
      await t.runAsync(() => dl.quranIdle);
      await t.pumpAndSettle();
      expect(find.text('Offline'), findsNothing);
    });

    testWidgets('Bookmarks and Playlists open their screens', (t) async {
      phone(t);
      settings.update((s) {
        s.bookmarks = [Bookmark(67, 1, at: DateTime(2026)), Bookmark(2, 255, at: DateTime(2026))];
        s.playlists = [Playlist(id: 'a', name: 'Morning', items: [PlaylistItem(67, 1, 30)])];
      });
      await t.pumpWidget(app());
      expect(find.bySemanticsLabel('Bookmarks, 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Playlists, 1'), findsOneWidget);
      await t.tap(find.text('Bookmarks'));
      await t.pumpAndSettle();
      expect(find.byType(BookmarksScreen), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('Playlists'));
      await t.pumpAndSettle();
      expect(find.byType(PlaylistsScreen), findsOneWidget);
    });

    testWidgets('a reciter opens their page; the gear opens the download settings', (t) async {
      phone(t);
      dl.add(_rec(36, 'ar.mahermuaiqly'));
      await t.pumpWidget(app());
      await t.tap(find.bySemanticsLabel(RegExp('^Maher Al-Muaiqly, ')));
      await t.pumpAndSettle();
      expect(find.byType(LibraryReciterScreen), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Download settings'));
      await t.pumpAndSettle();
      expect(find.byType(DownloadSettingsScreen), findsOneWidget);
      expect(pushed, containsAllInOrder(['library_reciter', 'download_settings']));
    });

    testWidgets('a reciter with saved files stays listed when the catalog would not offer them', (t) async {
      // Saved files are listed from the records, not from the reciters on offer.
      phone(t);
      dl.add(_rec(36, 'ov.hausa'));
      await t.pumpWidget(app());
      expect(dl.savedReciters.map((r) => r.id), ['ov.hausa']);
      expect(find.bySemanticsLabel(RegExp('^${reciterById('ov.hausa').name}, 1 surah')), findsOneWidget);
    });
  });

  testWidgets('a reciter the admin panel hid: what is saved stays and can be removed, but is not chosen or saved', (t) async {
    phone(t);
    dl.add(_rec(36, 'ov.islamsobhi', mb: 5));
    CatalogChoices.current = const CatalogChoices(hiddenReciters: {'ov.islamsobhi'});
    addTearDown(() => CatalogChoices.current = const CatalogChoices());
    await t.pumpWidget(app());
    expect(find.bySemanticsLabel(RegExp('^Islam Sobhi, 1 surah')), findsOneWidget, reason: 'still listed, so it can be removed');
    await t.tap(find.bySemanticsLabel(RegExp('^Islam Sobhi, ')));
    await t.pumpAndSettle();
    expect(find.text('Islam Sobhi is not available for now. You can still remove what is saved.'), findsOneWidget);
    expect(find.textContaining('Save the other'), findsNothing);

    await t.tap(find.bySemanticsLabel('Play Surah 36, 5 MB'));
    await t.pump();
    expect(settings.reciterId, 'ar.alafasy', reason: 'not chosen');
    await t.pump(const Duration(seconds: 5)); // the message goes

    await t.tap(find.byTooltip('More: remove all of Islam Sobhi, check saved files'));
    await t.pumpAndSettle();
    expect(find.text('Listen with Islam Sobhi'), findsNothing);
    await t.tap(find.text('Remove all of Islam Sobhi'));
    await t.pumpAndSettle();
    await t.tap(find.text('Remove'));
    await t.pumpAndSettle();
    expect(dl.removedReciters, ['ov.islamsobhi']);
  });

  group('Reciter page', () {
    Widget page(String id) => app0(LibraryReciterScreen(id));
    const maher = 'ar.mahermuaiqly';

    testWidgets('saved surahs, and "Save the other N surahs" saves the rest with the settings', (t) async {
      phone(t);
      for (final n in [1, 18, 36]) {
        dl.add(_rec(n, maher, mb: 8));
      }
      settings.update((s) => s.downloadWifiOnly = false);
      await t.pumpWidget(page(maher));
      await t.pump();
      expect(find.text('Maher Al-Muaiqly'), findsOneWidget);
      expect(find.text('3 of 114 surahs saved'), findsOneWidget);
      expect(find.text('24 MB on this phone'), findsOneWidget);
      expect(find.text('Saved surahs'), findsOneWidget);
      expect(find.bySemanticsLabel('Play Surah 18, 8 MB'), findsOneWidget);
      expect(find.text('Save the other 111 surahs'), findsOneWidget);
      expect(find.textContaining('waits for Wi-Fi'), findsNothing, reason: 'Wi-Fi only is off');

      await t.tap(find.text('Save the other 111 surahs'));
      await t.pump();
      await t.runAsync(() => dl.quranIdle);
      await t.pumpAndSettle();
      expect(dl.quranPlan!.reciterId, maher);
      expect(dl.quranPlan!.wifiOnly, isFalse);
      expect(dl.quranPlan!.voiceId, isNull, reason: 'as the surahs saved already');
      expect(dl.records.where((r) => r.reciterId == maher).length, 114);
      expect(find.text('All 114 surahs saved'), findsOneWidget);
      expect(find.textContaining('Save the other'), findsNothing);
    });

    testWidgets('"Save the other N" with another reciter being saved asks first', (t) async {
      phone(t);
      dl.add(_rec(1, maher));
      dl
        ..holdAt = 2
        ..hold = Completer();
      unawaited(dl.startQuran(const QuranPlan('ar.alafasy', ['en.sahih'], null)));
      await t.pumpWidget(page(maher));
      await t.pump();
      await t.tap(find.text('Save the other 113 surahs'));
      await t.pumpAndSettle();
      expect(find.text('Stop saving Mishary Alafasy?'), findsOneWidget);
      await t.tap(find.text('Keep'));
      await t.pumpAndSettle();
      expect(dl.quranPlan!.reciterId, 'ar.alafasy');
      dl.hold.complete();
      await t.runAsync(dl.cancelQuran);
    });

    testWidgets('while this reciter is being saved, the page has Pause and Cancel', (t) async {
      phone(t);
      dl
        ..holdAt = 5
        ..hold = Completer();
      unawaited(dl.startQuran(const QuranPlan(maher, ['en.sahih'], null)));
      await t.pumpWidget(page(maher));
      await t.pump();
      expect(find.text('4 of 114 surahs saved'), findsOneWidget);
      expect(find.textContaining('Saving Surah 5'), findsOneWidget);
      await t.tap(find.text('Pause'));
      dl.hold.complete();
      await t.pumpAndSettle();
      expect(dl.quranState, QuranState.paused);
      expect(find.text('Resume'), findsOneWidget);
    });

    testWidgets('Select, then remove the ones picked', (t) async {
      phone(t);
      for (final n in [1, 18, 32, 36]) {
        dl.add(_rec(n, maher, mb: n == 18 ? 24 : 8));
      }
      await t.pumpWidget(page(maher));
      await t.pump();
      await t.tap(find.bySemanticsLabel('Select surahs to remove'));
      await t.pump();
      expect(find.text('Select surahs'), findsOneWidget);
      expect(find.text('Pick surahs to remove'), findsOneWidget);
      expect(find.text('The Quran text, bookmarks and notes stay.'), findsOneWidget);

      await t.tap(find.text('Surah 18'));
      await t.tap(find.text('Surah 32'));
      await t.pump();
      expect(find.text('2 selected'), findsOneWidget);
      expect(find.text('Remove 2 surahs · 32 MB'), findsOneWidget);
      expect(t.getSemantics(find.bySemanticsLabel('Surah 18, 24 MB')), matchesSemantics(isChecked: true, hasCheckedState: true, hasTapAction: true, label: 'Surah 18, 24 MB'));

      await t.tap(find.text('Select all'));
      await t.pump();
      expect(find.text('4 selected'), findsOneWidget);
      await t.tap(find.text('Clear'));
      await t.pump();
      expect(find.text('Select surahs'), findsOneWidget);

      await t.tap(find.text('Surah 18'));
      await t.tap(find.text('Surah 32'));
      await t.pump();
      await t.tap(find.text('Remove 2 surahs · 32 MB'));
      await t.pumpAndSettle();
      expect(dl.removed, ['18_$maher', '32_$maher']);
      expect(find.text('Removed 2 surahs · 32 MB freed'), findsOneWidget);
      expect(find.text('Saved surahs'), findsOneWidget, reason: 'back from selecting');
    });

    testWidgets('back while selecting stops selecting, not the page', (t) async {
      phone(t);
      dl.add(_rec(1, maher));
      await t.pumpWidget(app0(Builder(builder: (c) => TextButton(onPressed: () => LibraryReciterScreen.open(c, maher), child: const Text('open')))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Select surahs to remove'));
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(LibraryReciterScreen), findsOneWidget);
      expect(find.text('Saved surahs'), findsOneWidget);
    });

    testWidgets('More: listen with this reciter, remove all (asked first), check the files', (t) async {
      phone(t);
      for (final n in [1, 2]) {
        dl.add(_rec(n, maher));
      }
      await t.pumpWidget(page(maher));
      await t.pump();
      final more = find.byTooltip('More: remove all of Maher Al-Muaiqly, check saved files');

      await t.tap(more);
      await t.pumpAndSettle();
      await t.tap(find.text('Listen with Maher Al-Muaiqly'));
      await t.pumpAndSettle();
      expect(settings.reciterId, maher);
      expect(pb.reloads, 1, reason: 'a surah that is playing goes on in the new voice');
      expect(find.text('Maher Al-Muaiqly chosen · 2 surahs saved play offline'), findsOneWidget);

      await t.tap(more);
      await t.pumpAndSettle();
      expect(find.text('Listen with Maher Al-Muaiqly'), findsNothing, reason: 'in use now');
      await t.tap(find.text('Remove all of Maher Al-Muaiqly'));
      await t.pumpAndSettle();
      expect(find.text('Remove all of Maher Al-Muaiqly?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(dl.removedReciters, isEmpty);
      await t.tap(more);
      await t.pumpAndSettle();
      await t.tap(find.text('Remove all of Maher Al-Muaiqly'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(dl.removedReciters, [maher]);

      await t.tap(more);
      await t.pumpAndSettle();
      await t.tap(find.text('Check saved files'));
      await t.pumpAndSettle();
      expect(dl.verified, [maher], reason: 'only this reciter\'s files');
      expect(find.text('All saved files are complete'), findsOneWidget);
    });
  });

  group('Download settings', () {
    Widget page() => app0(const DownloadSettingsScreen());

    testWidgets('the rows of the board, without Quality', (t) async {
      phone(t);
      await t.pumpWidget(page());
      await t.pump();
      for (final x in ['Wi-Fi only', 'Translation audio too', 'Auto-save what you play', 'Keep in sync on Wi-Fi', 'Check saved files', 'Remove all downloads']) {
        expect(find.text(x), findsOneWidget, reason: x);
      }
      expect(find.text('Quality'), findsNothing, reason: 'one quality for nearly every recitation: left out');
      expect(find.text('For Arabic + meaning: the English reading is saved with each surah'), findsOneWidget);
    });

    testWidgets('Wi-Fi only: the setting, and a download under way follows it', (t) async {
      phone(t);
      NetworkStatus.instance.debugSet(NetKind.metered);
      await dl.startQuran(const QuranPlan('ar.alafasy', ['en.sahih'], null));
      await t.runAsync(() => dl.quranIdle);
      expect(dl.quranState, QuranState.waitingForNetwork);
      await t.pumpWidget(page());
      await t.tap(find.bySemanticsLabel(RegExp('^Wi-Fi only')));
      await t.pump();
      expect(settings.downloadWifiOnly, isFalse);
      expect(dl.quranPlan!.wifiOnly, isFalse);
      await t.runAsync(() => dl.quranIdle);
      expect(dl.quranState, QuranState.done, reason: 'it carried on on mobile data');
    });

    testWidgets('Translation audio too: the default of the download sheets', (t) async {
      phone(t);
      settings.update((s) => s.listenMode = ListenMode.arabicTranslation);
      expect(saveVoiceByDefault(settings), isTrue);
      await t.pumpWidget(page());
      await t.tap(find.bySemanticsLabel(RegExp('^Translation audio too')));
      await t.pump();
      expect(settings.downloadVoice, isFalse);
      expect(saveVoiceByDefault(settings), isFalse);
      settings.update((s) {
        s.downloadVoice = true;
        s.listenMode = ListenMode.arabic;
      });
      expect(saveVoiceByDefault(settings), isFalse, reason: 'Arabic alone needs no translation audio');
    });

    testWidgets('Auto-save what you play: its use, off, and clearing what was kept', (t) async {
      phone(t);
      dl.kept = 212 << 20;
      await t.pumpWidget(page());
      await t.pump();
      expect(find.text('212 of 400 MB'), findsOneWidget);
      expect(find.bySemanticsLabel('212 MB of 400 MB used'), findsOneWidget);

      await t.tap(find.bySemanticsLabel(RegExp('^Auto-save what you play')));
      await t.pump();
      await t.pump();
      expect(settings.keepPlays, isFalse);
      expect(find.text('212 of 400 MB'), findsNothing);
      expect(find.text('212 MB kept from earlier plays'), findsOneWidget);
      await t.tap(find.text('Clear'));
      await t.pumpAndSettle();
      expect(dl.keptCleared, 1);
      expect(find.text('212 MB kept from earlier plays'), findsNothing);
    });

    testWidgets('Keep in sync on Wi-Fi is the text sync setting', (t) async {
      phone(t);
      await t.pumpWidget(page());
      expect(find.text('0 of 114 surahs ready'), findsOneWidget);
      await t.tap(find.bySemanticsLabel(RegExp('^Keep Quran text in sync on Wi-Fi')));
      await t.pump();
      expect(settings.wifiPrefetch, isFalse);
      expect(find.text('Sync now'), findsOneWidget);
    });

    testWidgets('Remove all downloads asks first; Check saved files checks them all', (t) async {
      phone(t);
      await t.pumpWidget(page());
      await t.pump();
      expect(find.text('Nothing is saved'), findsOneWidget);
      dl.add(_rec(1, 'ar.alafasy', mb: 300));
      await t.pumpAndSettle();
      expect(find.text('Frees 300 MB. Text and bookmarks stay.'), findsOneWidget);
      await t.tap(find.text('Remove all downloads'));
      await t.pumpAndSettle();
      expect(find.text('Remove all downloads?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(dl.removedAll, isFalse);
      await t.tap(find.text('Remove all downloads'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove all'));
      await t.pumpAndSettle();
      expect(dl.removedAll, isTrue);

      await t.tap(find.text('Check saved files'));
      await t.pumpAndSettle();
      expect(dl.verified, [null]);
    });
  });

  group('sizes as the board writes them', () {
    test('libSize', () {
      expect(libSize((1.7 * (1 << 30)).round()), '1.7 GB');
      expect(libSize(95 << 20), '95 MB');
      expect(libSize((7.7 * (1 << 20)).round()), '7.7 MB');
      expect(libSize((0.3 * (1 << 20)).round()), '0.3 MB');
      expect(libSize(8 << 20), '8 MB');
      expect(libSize(20 * 1024), '20 KB');
      expect(libSizes((1.7 * (1 << 30)).round(), (2.6 * (1 << 30)).round()), ('1.7', '2.6 GB'));
      expect(libSizes(600 << 20, (2.6 * (1 << 30)).round()), ('600 MB', '2.6 GB'));
    });

    test('libLength', () {
      expect(libLength(const Duration(seconds: 20)), '20 sec');
      expect(libLength(const Duration(minutes: 25, seconds: 10)), '25 min');
      expect(libLength(const Duration(hours: 2, minutes: 6)), '2 h 6 min');
    });
  });
}

class _Pushed extends NavigatorObserver {
  _Pushed(this.names);
  final List<String> names;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final n = route.settings.name;
    if (n != null) names.add(n);
  }
}
