import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/screens/downloads_screen.dart';
import 'package:oneverse/ui/screens/progress_screen.dart';
import 'package:oneverse/ui/widgets/common.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-test';
}

/// Downloads with no files: recitation bytes are the records' sizes, and
/// removing a reciter is only noted.
class _FakeDownloads extends Downloads {
  _FakeDownloads(super.repo) : super(net: NetworkStatus.instance);
  final removed = <String>[];

  void add(DownloadRecord r) {
    debugAddRecord(r);
    notifyListeners();
  }

  @override
  Future<int> audioBytes() async => records.fold<int>(0, (t, r) => t + r.bytes);

  @override
  Future<void> removeReciter(String reciterId) async => removed.add(reciterId);

  @override
  Future<int> streamCacheBytes() async => 0;

  /// No network in tests: the size of a whole download is not known.
  @override
  Future<int?> estimateQuranBytes(Reciter r, {Reciter? voice}) async => null;
}

DownloadRecord _rec(int surah, String reciterId) => DownloadRecord(surah, reciterId, const ['en.sahih'], null, 15 << 20, DateTime(2026));

/// Counts how often it is told to go on with the chosen reciter.
class _FakePlayback extends Fake with ChangeNotifier implements Playback {
  int reloads = 0;
  @override
  Future<void> reload() async => reloads++;
}

void main() {
  group('progress chart axis', () {
    test('the year chart counts minutes until its tallest bar reaches two hours', () {
      expect(chartInHours(yearly: true, peakMinutes: 45), isFalse);
      expect(chartInHours(yearly: true, peakMinutes: 119.9), isFalse);
      expect(chartInHours(yearly: true, peakMinutes: 120), isTrue);
      expect(chartInHours(yearly: false, peakMinutes: 600), isFalse, reason: 'day, week and month always count minutes');
    });

    test('labels', () {
      expect(chartAxisLabel(30, hours: false), '30');
      expect(chartAxisLabel(0, hours: true), '0h');
      expect(chartAxisLabel(120, hours: true), '2h');
      expect(chartAxisLabel(90, hours: true), '1.5h', reason: 'not "2h" halfway up a 3h axis');
    });
  });

  group('SectionTitle', () {
    Widget host(Widget child) => MaterialApp(theme: AppTheme.build(Brightness.dark), home: Scaffold(body: child));

    testWidgets('a section that leads to a list has a gold "See all" link', (t) async {
      var opened = 0;
      await t.pumpWidget(host(SectionTitle('Reciters', action: 'See all', onAction: () => opened++)));
      final gold = t.element(find.byType(SectionTitle)).ov.gold;
      expect(t.widget<Text>(find.text('See all')).style!.color, gold);
      expect(t.widget<Text>(find.text('Reciters')).style!.fontSize, 17);
      expect(t.getTopLeft(find.text('Reciters')).dx, 20);
      final screen = t.view.physicalSize.width / t.view.devicePixelRatio;
      expect(screen - t.getTopRight(find.text('See all')).dx, 20);
      await t.tap(find.text('See all'));
      expect(opened, 1);
    });

    testWidgets('a count without an action is not a link', (t) async {
      await t.pumpWidget(host(const SectionTitle('Downloaded', action: '12')));
      expect(find.byType(TextButton), findsNothing);
      expect(t.widget<Text>(find.text('12')).style!.color, isNot(t.element(find.byType(SectionTitle)).ov.gold));
    });
  });

  group('Downloads screen', () {
    late _FakeDownloads dl;
    late Settings settings;
    late _FakePlayback pb;
    late Widget app;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      NetworkStatus.instance.debugSet(NetKind.unmetered);
      final store = _FilesStore();
      CacheStore.instance = store;
      settings = Settings();
      await settings.load();
      final repo = QuranRepository(store: store)
        ..surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', 'Surah $i', '', 7, true)];
      dl = _FakeDownloads(repo);
      await dl.init();
      app = MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: repo),
          ChangeNotifierProvider<Downloads>.value(value: dl),
          ChangeNotifierProvider<Playback>.value(value: pb = _FakePlayback()),
          ChangeNotifierProvider.value(value: OfflineSync(repo)),
          ChangeNotifierProvider.value(value: NetworkStatus.instance),
        ],
        child: MaterialApp(theme: AppTheme.build(Brightness.dark), home: const Scaffold(body: DownloadsScreen())),
      );
    });

    void phone(WidgetTester t) {
      t.view.physicalSize = const Size(1179, 4500);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
    }

    testWidgets('a partial recording is counted as it is: all 95 recorded surahs', (t) async {
      phone(t);
      const id = 'ov.sudaisshuraimurdu';
      final r = reciterById(id);
      expect(r.surahCount, 95);
      settings.update((x) => x.reciterId = id);
      await t.pumpWidget(app);
      expect(find.text('Download all 95 recorded surahs'), findsOneWidget);

      for (var n = 1; n <= 114; n++) {
        if (r.has(n)) dl.add(_rec(n, id));
      }
      await t.pumpAndSettle();
      expect(find.text('All recorded surahs saved'), findsOneWidget);
      expect(find.textContaining('All 95 recorded surahs play without internet'), findsOneWidget);
      expect(find.textContaining('95 recorded surahs · '), findsWidgets);

      // Choosing them again from their page in the Library.
      settings.update((x) => x.reciterId = 'ar.alafasy');
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^${r.name}, ')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('More: remove all of ${r.name}, check saved files'));
      await t.pumpAndSettle();
      await t.tap(find.text('Listen with ${r.name}'));
      await t.pumpAndSettle();
      expect(settings.reciterId, id);
      expect(find.text('${r.name} chosen · all 95 recorded surahs play offline'), findsOneWidget);
      expect(pb.reloads, 1, reason: 'a surah that is playing goes on in the new voice');
    });

    testWidgets('storage used follows the download records', (t) async {
      phone(t);
      await t.pumpWidget(app);
      await t.pumpAndSettle();
      expect(find.text('One Verse uses'), findsNothing, reason: 'nothing saved yet');
      final name = reciterById('ar.alafasy').name;
      dl.add(_rec(1, 'ar.alafasy'));
      await t.pumpAndSettle();
      expect(find.text('One Verse uses'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Storage: $name 15 MB')), findsOneWidget);
      expect(find.text('1 surah · 15 MB'), findsOneWidget);
      dl.add(_rec(2, 'ar.alafasy'));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('^Storage: $name 30 MB')), findsOneWidget);
      expect(find.text('2 surahs · 30 MB'), findsOneWidget);
    });

    testWidgets('"Remove all" asks first', (t) async {
      phone(t);
      for (final n in [1, 2, 3]) {
        dl.add(_rec(n, 'ar.alafasy'));
      }
      await t.pumpWidget(app);
      await t.pumpAndSettle();
      final name = reciterById('ar.alafasy').name;
      await t.tap(find.bySemanticsLabel(RegExp('^$name, ')));
      await t.pumpAndSettle();

      final more = find.byTooltip('More: remove all of $name, check saved files');
      final removeAll = find.text('Remove all of $name');
      await t.tap(more);
      await t.pumpAndSettle();
      await t.tap(removeAll);
      await t.pumpAndSettle();
      expect(find.text('Remove all of $name?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(dl.removed, isEmpty);

      await t.tap(more);
      await t.pumpAndSettle();
      await t.tap(removeAll);
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(dl.removed, ['ar.alafasy']);
    });
  });

  group('small leftovers', () {
    test('the time left is blank until the length is known', () {
      expect(fmtLeft(Duration.zero, const Duration(seconds: 118)), '');
      expect(fmtLeft(const Duration(seconds: 60), const Duration(seconds: 118)), '');
      expect(fmtLeft(const Duration(seconds: 200), const Duration(seconds: 118)), '−1:22');
      expect(fmtLeft(const Duration(seconds: 200), Duration.zero), '−3:20');
    });

    testWidgets('a reciter monogram keeps its initials inside the avatar at any text size', (t) async {
      SharedPreferences.setMockInitialValues({});
      final store = MemoryCacheStore();
      CacheStore.instance = store;
      final repo = QuranRepository(store: store);
      // Not in the catalogue, so no photo: the monogram shows.
      const r = Reciter(id: 'ov.test.monogram', name: 'Wide Wide', initials: 'WW');
      for (final scale in [1.0, 2.0, 3.2]) {
        for (final size in [24.0, 40.0, 64.0]) {
          await t.pumpWidget(MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: repo),
              ChangeNotifierProvider.value(value: OfflineSync(repo)),
            ],
            child: MaterialApp(
              theme: AppTheme.build(Brightness.dark),
              home: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Center(child: ReciterAvatar(r, size: size)),
              ),
            ),
          ));
          expect(t.takeException(), isNull, reason: 'size $size at $scale×');
          // The text was laid out whole, not wrapped or squeezed into the box...
          final p = t.renderObject<RenderParagraph>(find.text(r.initials));
          expect(p.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(p.size.width + 0.5), reason: 'squeezed at size $size, $scale×');
          // ...and what is drawn sits inside the avatar.
          final box = t.getRect(find.byType(ReciterAvatar));
          final text = t.getRect(find.text(r.initials));
          expect(box.contains(text.topLeft) && box.contains(text.bottomRight - const Offset(0.01, 0.01)), isTrue,
              reason: 'initials $text outside $box (size $size at $scale×)');
        }
      }
    });
  });
}
