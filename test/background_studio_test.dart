// The choice of a moving background in the share studio. The panel's list, the
// downloads and the export are played by fakes. With OUT=dir the screens are
// also drawn there, to look at.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/backgrounds.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/exporter.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/share_studio.dart';
import 'package:oneverse/ui/widgets/background_preview.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends QuranRepository {
  _Repo() : super(store: MemoryCacheStore()) {
    surahs = [for (var n = 1; n <= 114; n++) n == 13 ? const SurahInfo(13, 'الرعد', "Ar-Ra'd", 'The Thunder', 43, true) : SurahInfo(n, 'x', 'S$n', '', 7, true)];
  }
  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async => [
        for (var a = 1; a <= 43; a++)
          VerseText(a, 1, 1, {for (final s in QuranScript.values) s: 'ٱلَّذِينَ ءَامَنُواْ وَتَطۡمَئِنُّ قُلُوبُهُم بِذِكۡرِ ٱللَّهِۗ أَلَا بِذِكۡرِ ٱللَّهِ تَطۡمَئِنُّ ٱلۡقُلُوبُ'.split(' ')}),
      ];
  @override
  Future<List<String>> translation(String edition, int n, {bool force = false}) async =>
      List.filled(43, 'Those who have believed and whose hearts are assured by the remembrance of Allāh. Unquestionably, by the remembrance of Allāh hearts are assured."');
}

/// The panel's list and the phone's files. [arrive] and [fail] end a download.
class _Backgrounds extends Backgrounds {
  _Backgrounds(this.list) : super(get: (_) async => null);
  List<BackgroundVideo> list;
  List<BackgroundVideo> _on = const [];
  int looks = 0;
  bool left = false;
  BackgroundVideo? _picked;
  ({BackgroundVideo video, String path})? _shown;
  bool _getting = false;
  String? _problem;

  @override
  List<BackgroundVideo> get videos => _on;
  @override
  BackgroundVideo? get picked => _picked;
  @override
  ({BackgroundVideo video, String path})? get shown => _shown;
  @override
  bool get getting => _getting;
  @override
  String? get problem => _problem;

  @override
  Future<void> look() async {
    looks++;
    await null;
    _on = list;
    notifyListeners();
  }

  @override
  Future<void> pick(BackgroundVideo v) async {
    _picked = v;
    _getting = true;
    _problem = null;
    progress.value = 0.62;
    notifyListeners();
  }

  void arrive() {
    _shown = (video: _picked!, path: '/videos/${_picked!.id}.mp4');
    _getting = false;
    notifyListeners();
  }

  void fail(String why) {
    _problem = why;
    _getting = false;
    notifyListeners();
  }

  @override
  void cancel() {
    _picked = _shown?.video;
    _getting = false;
    notifyListeners();
  }

  @override
  void dispose() {
    left = true;
    super.dispose();
  }
}

/// Makes no file, but notes with which background it was asked to.
class _Exporter extends Exporter {
  _Exporter(super.repo, super.downloads) : super(run: (_) async => false, workDir: () async => _dir);
  static final _dir = Directory.systemTemp.createTempSync('ov_studio');
  final made = <String?>[];
  bool broken = false;

  @override
  Future<void> clearOld({Duration outAge = Duration.zero, Duration cacheAge = Duration.zero}) async {}
  @override
  Future<Directory> newWorkDir(String prefix) async => Directory('${_dir.path}/$prefix');
  @override
  Future<bool> flipBook(String video, Directory into) async => false;
  @override
  Future<File> video(ExportRequest r, Future<String> Function(int ayah) cardFor,
      {bool oneCard = false, Future<String> Function(int ayah, AyahTiming t, int ms)? wordCardFor, void Function(String note)? onNote, MovingBackground? background}) async {
    made.add(background == null ? null : '${background.path} ${background.height}');
    if (broken && background != null) throw const BackgroundException();
    return File('/out/x.mp4');
  }
}

/// Draws the [pages] it was given.
class _Player extends Exporter {
  _Player(super.repo, super.downloads, Directory dir) : super(workDir: () async => dir);
  final pages = <Uint8List>[];
  final asked = <String>[];
  @override
  Future<bool> flipBook(String video, Directory into) async {
    asked.add(video);
    for (final (i, p) in pages.indexed) {
      File('${into.path}/000${i + 1}.jpg').writeAsBytesSync(p);
    }
    return true;
  }
}

void main() {
  late _Backgrounds back;
  late _Exporter ex;
  late List<Object?> saved;
  final screen = GlobalKey();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final f in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List) {
      final loader = FontLoader(f['family'] as String);
      for (final font in f['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });
  tearDownAll(() => _Exporter._dir.deleteSync(recursive: true));

  Future<BackgroundVideo> video(WidgetTester t, String id, String name, List<Color> colours) async {
    late Uint8List picture;
    await t.runAsync(() async {
      final r = ui.PictureRecorder();
      Canvas(r).drawRect(const Rect.fromLTWH(0, 0, 90, 160), Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(0, 160), colours));
      picture = (await (await r.endRecording().toImage(90, 160)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    });
    return BackgroundVideo(id: id, name: name, url: Uri.parse('https://x.org/$id.mp4'), seconds: 14, bytes: 4823450, thumb: picture);
  }

  /// The studio on Ar-Ra'd 28, on a phone 390 wide (or as given).
  Future<void> open(WidgetTester t, {bool list = true, Size size = const Size(390, 800), double text = 1}) async {
    t.view.physicalSize = size * 3;
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    CacheStore.instance = MemoryCacheStore();
    saved = [];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flutter_file_dialog'), (c) async {
      saved.add((c.arguments as Map)['sourceFilePath']);
      return null;
    });
    final settings = Settings();
    await settings.load();
    settings.update((s) => s.reciterId = 'ar.alafasy');
    final repo = _Repo();
    final downloads = Downloads(repo);
    ex = _Exporter(repo, downloads);
    back = _Backgrounds(list
        ? [
            await video(t, 'dunes', 'Dunes at dusk', const [Color(0xFF2C2B55), Color(0xFFEFAE72)]),
            await video(t, 'sea', 'Calm sea', const [Color(0xFF16324A), Color(0xFFF0BE8F)]),
            await video(t, 'stars', 'Night sky', const [Color(0xFF050918), Color(0xFF4A4C7C)]),
            await video(t, 'clouds', 'Slow clouds', const [Color(0xFF2F6090), Color(0xFFFFFFFF)]),
            await video(t, 'mist', 'Mountains in mist', const [Color(0xFFB9C9CC), Color(0xFF2C4A4E)]),
          ]
        : []);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider<QuranRepository>.value(value: repo),
        ChangeNotifierProvider.value(value: downloads),
        ChangeNotifierProvider(create: (_) => OfflineSync(repo)),
      ],
      child: RepaintBoundary(
        key: screen,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(Brightness.dark),
          home: ShareStudio(surah: 13, ayah: 28, backgrounds: back, exporter: ex),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.text(label));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  Future<void> tile(WidgetTester t, String name) async {
    await t.tap(find.bySemanticsLabel('Video $name'));
    await t.pump();
  }

  Future<void> shot(WidgetTester t, String name) async {
    final out = Platform.environment['OUT'];
    if (out == null) return;
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await t.pump();
    await t.runAsync(() async {
      final image = await (screen.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      File('$out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync((await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
    });
  }

  ShareCard card(WidgetTester t) => t.widget(find.byType(ShareCard));

  testWidgets('without a list the screen is as it was, and the list is asked for only there', (t) async {
    await open(t, list: false);
    await tap(t, 'Background');
    await tap(t, 'Video');
    await t.tap(find.text('Audio').first);
    await t.pump();
    expect(back.looks, 0);
    await tap(t, 'Video');
    await tap(t, 'Background');
    expect(back.looks, 1);
    expect(find.text('Colours'), findsNothing);
    expect(find.text('Videos'), findsNothing);
    expect(find.text('Colour · 11 styles, or swipe the card'), findsOneWidget);
    expect(find.text('Classic'), findsOneWidget);
    expect(card(t).overVideo, isFalse);
    expect(find.byType(BackgroundPreview), findsNothing);
    await shot(t, 'no-list');
  });

  testWidgets('a list: Videos next to Colours, and the video goes behind the ayah once it is here', (t) async {
    await open(t);
    await tap(t, 'Video');
    await tap(t, 'Background');
    expect(find.text('Colours'), findsOneWidget);
    expect(find.text('Classic'), findsOneWidget, reason: 'colours until someone chooses');
    await shot(t, 'colours');
    await tap(t, 'Videos');
    expect(find.text('Classic'), findsNothing);
    expect(find.text('Pick a video to move behind the ayah'), findsOneWidget);
    expect(card(t).overVideo, isFalse);
    await shot(t, 'videos');

    await tile(t, 'Dunes at dusk');
    expect(find.text('Getting “Dunes at dusk” · 4.6 MB, once'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(card(t).overVideo, isFalse, reason: 'the card keeps its colour until then');
    await shot(t, 'getting');

    back.arrive();
    await t.pump();
    expect(find.text('Dunes at dusk · moves behind the ayah'), findsOneWidget);
    expect(card(t).overVideo, isTrue);
    expect(t.widget<BackgroundPreview>(find.byType(BackgroundPreview)).background.path, '/videos/dunes.mp4');
    await shot(t, 'dunes');

    // Swiping the card changes nothing: there is no colour to see.
    await t.fling(find.byType(ShareCard), const Offset(-200, 0), 1000);
    await t.pump();
    expect(card(t).style, CardStyle.emerald);

    // Any size.
    await tap(t, 'Size');
    await tap(t, 'Square');
    expect(card(t).overVideo, isTrue);
    await shot(t, 'square');

    // An image has its colour, and coming back the video is still there.
    await tap(t, 'Image');
    expect(card(t).overVideo, isFalse);
    await tap(t, 'Background');
    expect(find.text('Videos'), findsNothing);
    await tap(t, 'Video');
    expect(card(t).overVideo, isTrue);
    await tap(t, 'Background');
    await tap(t, 'Colours');
    expect(card(t).overVideo, isFalse);
    expect(find.byType(BackgroundPreview), findsNothing);
    await tap(t, 'Videos');
    expect(card(t).overVideo, isTrue);
  });

  testWidgets('cancelled, offline, and tried again', (t) async {
    await open(t);
    await tap(t, 'Video');
    await tap(t, 'Background');
    await tap(t, 'Videos');
    await tile(t, 'Calm sea');
    await tap(t, 'Cancel');
    expect(find.text('Pick a video to move behind the ayah'), findsOneWidget);

    await tile(t, 'Calm sea');
    back.fail('Could not get “Calm sea”. Check the connection and try again.');
    await t.pump();
    expect(find.textContaining('Check the connection'), findsOneWidget);
    expect(card(t).overVideo, isFalse);
    await shot(t, 'offline');
    await tap(t, 'Try again');
    expect(find.textContaining('Getting “Calm sea”'), findsOneWidget);
    back.arrive();
    await t.pump();
    expect(card(t).overVideo, isTrue);

    // Leaving stops what is on its way.
    await t.pumpWidget(const SizedBox());
    expect(back.left, isTrue);
  });

  testWidgets('sharing waits for the video, then makes the file with it', (t) async {
    await open(t);
    await tap(t, 'Video');
    await tap(t, 'Background');
    await tap(t, 'Videos');
    await tile(t, 'Dunes at dusk');
    await tap(t, 'Save');
    expect(find.textContaining('is still coming'), findsOneWidget);
    expect(ex.made, isEmpty);
    await t.pumpAndSettle(const Duration(seconds: 3)); // the message covers the tools

    back.arrive();
    await tap(t, 'Save');
    expect(ex.made, ['/videos/dunes.mp4 1920']);
    expect(saved, ['/out/x.mp4']);

    await tap(t, 'Size');
    await tap(t, 'Wide');
    await tap(t, 'Save');
    expect(ex.made.last, '/videos/dunes.mp4 608');

    await tap(t, 'Background');
    await tap(t, 'Colours');
    await tap(t, 'Save');
    expect(ex.made.last, isNull);
  });

  testWidgets('a phone that cannot make it is offered the colour', (t) async {
    await open(t);
    await tap(t, 'Video');
    await tap(t, 'Background');
    await tap(t, 'Videos');
    await tile(t, 'Dunes at dusk');
    back.arrive();
    ex.broken = true;
    await tap(t, 'Save');
    await t.pumpAndSettle();
    expect(find.text('Use a colour instead?'), findsOneWidget);
    expect(find.textContaining('could not make the video with the moving background'), findsOneWidget);
    await shot(t, 'failed');
    await tap(t, 'Not now');
    await t.pumpAndSettle();
    expect((ex.made.length, saved.length, card(t).overVideo), (1, 0, true));

    await tap(t, 'Save');
    await t.pumpAndSettle();
    await tap(t, 'Use the colour');
    await t.pumpAndSettle();
    expect(ex.made, ['/videos/dunes.mp4 1920', '/videos/dunes.mp4 1920', null]);
    expect(saved, ['/out/x.mp4']);
    expect(card(t).overVideo, isFalse);
  });

  testWidgets('the preview plays its pictures round and round, and leaves nothing behind', (t) async {
    final dir = Directory.systemTemp.createTempSync('ov_flip');
    addTearDown(() => dir.deleteSync(recursive: true));
    final repo = _Repo();
    final player = _Player(repo, Downloads(repo), dir);
    final v = await video(t, 'dunes', 'Dunes', const [Color(0xFF000000), Color(0xFFFFFFFF)]);
    Future<void> show({bool playing = true, String path = '/a.mp4', bool still = false}) => t.pumpWidget(MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: BackgroundPreview(background: (video: v, path: path), exporter: player, playing: playing, child: const SizedBox(width: 90, height: 160)),
            ),
          ),
        ));

    /// What shows in each of the next [n] twelfths of a second: 0 is the still.
    Future<List<int>> pages(int n) async {
      final seen = <int>[];
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 84));
        // Reading and opening a picture is a chain of real work.
        for (var step = 0; step < 12; step++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          await t.pump();
        }
        seen.add(find.byType(RawImage).evaluate().isEmpty ? 0 : (t.widget<RawImage>(find.byType(RawImage).last).image?.width ?? 0) % 90);
      }
      return seen;
    }

    await t.runAsync(() async {
      for (final n in [1, 2, 3]) {
        final r = ui.PictureRecorder();
        Canvas(r).drawPaint(Paint());
        player.pages.add((await (await r.endRecording().toImage(n, 4)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      }
    });
    await show();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    final seen = await pages(12);
    final order = [for (final (i, x) in seen.indexed) if (x != 0 && (i == 0 || seen[i - 1] != x)) x];
    expect(order.length, greaterThan(4), reason: '$seen');
    for (var i = 1; i < order.length; i++) {
      expect(order[i], order[i - 1] % 3 + 1, reason: '$seen');
    }

    // Still while the video is made, and for people who want less motion.
    await show(playing: false);
    await pages(1);
    expect((await pages(4)).toSet(), hasLength(1));
    await show(still: true);
    await pages(1);
    expect((await pages(4)).toSet(), hasLength(1));

    // Another video, then gone: no folder stays.
    await show(path: '/b.mp4');
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await pages(2);
    expect(player.asked, ['/a.mp4', '/b.mp4']);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    expect(dir.listSync(), isEmpty);
  });

  for (final (width, scale) in [(360.0, 1.0), (360.0, 1.3), (320.0, 1.0)]) {
    testWidgets('fits a small phone: $width wide, text × $scale', (t) async {
      await open(t, size: Size(width, 640), text: scale);
      await tap(t, 'Video');
      await tap(t, 'Background');
      await tap(t, 'Videos');
      await tile(t, 'Dunes at dusk');
      await shot(t, 'small-${width.round()}-$scale');
      back.fail('Could not get “Dunes at dusk”. Check the connection and try again.');
      await t.pump();
      await shot(t, 'small-${width.round()}-$scale-offline');
      for (final button in ['Videos', 'Try again']) {
        expect(t.getSize(find.ancestor(of: find.text(button), matching: find.byType(InkWell)).first).height, greaterThanOrEqualTo(32));
      }
    });
  }
}
