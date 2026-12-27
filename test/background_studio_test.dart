// The choice of a moving background in the share studio. The panel's list, the
// downloads and the export are played by fakes. With OUT=dir the screens are
// also drawn there, to look at; with LIST=file.json (the panel's list as plain
// JSON) and PICTURES=dir (<id>.jpg) of the real videos.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/background_pictures.dart';
import 'package:oneverse/data/backgrounds.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/exporter.dart';
import 'package:oneverse/data/ground.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/share_studio.dart';
import 'package:oneverse/ui/widgets/background_preview.dart';
import 'package:oneverse/ui/widgets/card_text.dart';
import 'package:oneverse/ui/widgets/quran_text.dart';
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

/// A small upright picture, blue above and orange below.
final _jpeg = base64Decode('/9j/4AAQSkZJRgABAgAAAQABAAD/2wBDAAgoKC8oLzc3Nzc3N0E8QUNDQ0FBQUFDQ0NISEhVVVVISEhDQ0hIUFBVVVxfXFdXVVdfX2RkZHh4c3OMjJGsrM//xABPAAEBAAAA'
    'AAAAAAAAAAAAAAAGBwEBAQEAAAAAAAAAAAAAAAAABAUBEAEBAAAAAAAAAAAAAAAAAAAAEhEBAQAAAAAAAAAAAAAAAAAAABH/wAARCAAgABIDARIAAhIAAxIA/9oADAMBAAIRAxEAPwCfySSbU+tLG5JJUKn0'
    'QsbkklQqfRCyOSSQKnUosbkklRqdRCxuSSVGp1ELf//Z');

/// The panel's list and the phone's files. [arrive] and [fail] end a download.
class _Backgrounds extends Backgrounds {
  _Backgrounds(List<BackgroundVideo> list) : this._(list, <String>[]);
  _Backgrounds._(this.list, this.asked)
      : super(get: (url) async {
          final id = url.split('/').last;
          asked.add(id);
          if (id.startsWith('none')) return null;
          final real = File('${Platform.environment['PICTURES']}/$id.jpg');
          return {
            'name': url,
            'fields': {'data': {'bytesValue': base64Encode(real.existsSync() ? real.readAsBytesSync() : _jpeg)}},
          };
        });
  List<BackgroundVideo> list;

  /// The pictures that were asked for.
  final List<String> asked;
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

  /// What the phone measures the videos as, and which it was asked for.
  GroundMap? ground;
  final measured = <String>[];
  @override
  Future<GroundMap?> groundOf(String video, {required int seconds}) async {
    measured.add('$video $seconds');
    return ground;
  }

  @override
  Future<void> clearOld({Duration outAge = Duration.zero, Duration cacheAge = Duration.zero}) async {}
  @override
  Future<Directory> newWorkDir(String prefix) async => Directory('${_dir.path}/$prefix')..createSync(recursive: true);
  @override
  Future<bool> flipBook(String video, Directory into, {bool loops = false}) async => false;

  /// With [draw], the cards the video is made of, as PNG.
  bool draw = false;
  final cards = <Uint8List>[];
  @override
  Future<File> video(ExportRequest r, Future<String> Function(int ayah) cardFor,
      {bool oneCard = false, Future<String> Function(int ayah, AyahTiming t, int ms)? wordCardFor, void Function(String note)? onNote, MovingBackground? background}) async {
    if (draw) {
      for (var a = r.from; a <= r.to; a++) {
        cards.add(File(await cardFor(a)).readAsBytesSync());
      }
    }
    made.add(background == null ? null : '${background.path} ${background.height}${background.loops ? ' loops' : ''}');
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
  Future<bool> flipBook(String video, Directory into, {bool loops = false}) async {
    asked.add('$video${loops ? ' loops' : ''}');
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

  BackgroundVideo video(String id, String name, {String group = '', String? picture, bool loops = false, Map<String, Object?> fit = const {}}) => BackgroundVideo(
      id: id, name: name, url: Uri.parse('https://x.org/$id.mp4'), seconds: 14, bytes: 4823450, picture: picture ?? id, group: group, loops: loops, fit: fit);

  /// The studio on Ar-Ra'd 28, on a phone 390 wide (or as given).
  Future<void> open(WidgetTester t, {bool list = true, List<BackgroundVideo>? videos, Size size = const Size(390, 800), double text = 1, bool light = false, GroundMap? ground}) async {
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
    ex = _Exporter(repo, downloads)..ground = ground;
    back = _Backgrounds(videos ??
        [
          if (list) ...[
            video('dunes', 'Dunes at dusk'),
            video('sea', 'Calm sea'),
            video('stars', 'Night sky'),
            video('clouds', 'Slow clouds'),
            video('mist', 'Mountains in mist'),
          ],
        ]);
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
          theme: AppTheme.build(light ? Brightness.light : Brightness.dark),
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
    // The line below the list slides in, and the list moves up for it.
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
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
    expect(find.text('Pick a video to move behind the ayah'), findsOneWidget, reason: 'nothing moves yet, and the tiles do not jump');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(card(t).overVideo, isFalse, reason: 'the card keeps its colour until then');
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    await shot(t, 'getting');

    back.arrive();
    await t.pump();
    expect(find.text('Dunes at dusk · moves behind the ayah'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    expect(find.descendant(of: find.byType(CustomScrollView), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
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
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('Pick a video to move behind the ayah', skipOffstage: false), findsOneWidget);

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
    final pictures = BackgroundPictures((_) async => null);
    Future<void> show({bool playing = true, String path = '/a.mp4', bool still = false, bool loops = false}) => t.pumpWidget(MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: BackgroundPreview(
                  background: (video: video('dunes', 'Dunes', loops: loops), path: path), pictures: pictures, exporter: player, playing: playing, child: const SizedBox(width: 90, height: 160)),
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
    await show(path: '/b.mp4', loops: true);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await pages(2);
    expect(player.asked, ['/a.mp4', '/b.mp4 loops']);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    expect(dir.listSync(), isEmpty);
  });

  /// [groups]: a name and how many videos are in it.
  List<BackgroundVideo> many(Map<String, int> groups) => [
        for (final e in groups.entries)
          for (var i = 1; i <= e.value; i++) video('${e.key.toLowerCase()}$i', '${e.key.isEmpty ? 'Other' : e.key} $i', group: e.key),
      ];

  Future<void> videosTool(WidgetTester t) async {
    await tap(t, 'Video');
    await tap(t, 'Background');
    await tap(t, 'Videos');
    await t.pumpAndSettle();
  }

  Finder button(Pattern label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.button == true && label.allMatches(w.properties.label ?? '').isNotEmpty);
  Finder tileOf(String name) => button(RegExp('^Video $name\$'));
  Finder chip(String name) => button(RegExp('^$name\$'));
  final list = find.byType(CustomScrollView);

  /// Scrolls until the tile of [name] is [below] the list's top: under the groups, or under its row's heading too.
  Future<void> bring(WidgetTester t, String name, {double below = 60}) async {
    final all = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Video $name', skipOffstage: false);
    final at = t.widget<CustomScrollView>(list).controller!;
    at.jumpTo((at.offset + t.getTopLeft(all).dy - t.getTopLeft(list).dy - below).clamp(0, at.position.maxScrollExtent));
    await t.pumpAndSettle();
  }

  /// The names on the tiles that are built, from the top left on.
  List<String> tiles(WidgetTester t) {
    final all = [
      for (final e in button(RegExp('^Video .+')).evaluate())
        ((e.widget as Semantics).properties.label!.substring(6), t.getTopLeft(find.byWidget(e.widget))),
    ]..sort((a, b) => a.$2.dy != b.$2.dy ? a.$2.dy.compareTo(b.$2.dy) : a.$2.dx.compareTo(b.$2.dx));
    return [for (final x in all) x.$1];
  }

  group('the chooser', () {
    testWidgets('All: each group with its name, See all and four tiles; then one group whole', (t) async {
      await open(t, videos: many({'Mountains': 9, 'Sky': 5, '': 2, 'Water': 2}), size: const Size(390, 1600));
      await videosTool(t);
      final chips = [for (final name in ['All', 'Mountains', 'Sky', 'Water', 'More']) t.getTopLeft(chip(name)).dx];
      expect(chips, [...chips]..sort());
      final seen = <String>{};
      for (var i = 0; i < 12; i++) {
        seen.addAll(tiles(t));
        await t.drag(list, const Offset(0, -60));
        await t.pumpAndSettle();
      }
      expect(seen, [
        for (final (name, n) in [('Mountains', 4), ('Sky', 4), ('Water', 2), ('Other', 2)])
          for (var i = 1; i <= n; i++) '$name $i',
      ], reason: 'four of each, and those without a group last');

      await t.drag(list, const Offset(0, 900));
      await t.pumpAndSettle();
      await t.tap(button('See all, Mountains'));
      await t.pumpAndSettle();
      expect(find.text('See all'), findsNothing);
      seen.clear();
      for (var i = 0; i < 6; i++) {
        seen.addAll(tiles(t));
        await t.drag(list, const Offset(0, -60));
        await t.pumpAndSettle();
      }
      expect(seen, [for (var i = 1; i <= 9; i++) 'Mountains $i']);
      expect(t.getSemantics(chip('Mountains')), isSemantics(isSelected: true, isButton: true, hasTapAction: true));

      await t.tap(chip('All'));
      await t.pumpAndSettle();
      expect(find.text('See all'), findsWidgets);
    });

    testWidgets('a chosen group starts at its first tile, with the groups still in view', (t) async {
      await open(t, videos: many({'Mountains': 30, 'Sky': 30, 'Light and stone': 30}));
      await videosTool(t);
      await t.tap(chip('Sky'));
      await t.pumpAndSettle();
      await t.drag(list, const Offset(0, -400));
      await t.pumpAndSettle();
      expect(tiles(t).first, isNot('Sky 1'));
      await t.tap(chip('Light and stone'));
      await t.pumpAndSettle();
      expect(tiles(t).first, 'Light and stone 1');
      final top = t.getTopLeft(list).dy;
      expect(t.getTopLeft(tileOf('Light and stone 1')).dy, inInclusiveRange(top + 48, top + 90));
      final now = t.getRect(chip('Light and stone'));
      expect((now.top, now.left >= 0, now.right <= 390), (top, true, true));
    });

    testWidgets('no video with a group: no chips and no headings, just the videos', (t) async {
      await open(t);
      await videosTool(t);
      expect(find.text('All'), findsNothing);
      expect(find.text('More'), findsNothing);
      expect(find.text('See all'), findsNothing);
      final seen = tiles(t).toSet();
      await t.drag(list, const Offset(0, -200));
      await t.pumpAndSettle();
      expect({...seen, ...tiles(t)}, ['Dunes at dusk', 'Calm sea', 'Night sky', 'Slow clouds', 'Mountains in mist']);
    });

    testWidgets('the chosen video is always there under All, and the row does not move under the finger', (t) async {
      await open(t, videos: many({'Mountains': 9, 'Sky': 5}));
      await videosTool(t);
      await bring(t, 'Mountains 1');
      List<String> row() => tiles(t).where((n) => n.startsWith('Mountains')).toList();
      await tile(t, 'Mountains 3');
      back.arrive();
      await t.pump();
      expect(row(), ['Mountains 1', 'Mountains 2', 'Mountains 3', 'Mountains 4'], reason: 'it is among the four already');

      await t.tap(chip('Mountains'));
      await t.pumpAndSettle();
      await bring(t, 'Mountains 7');
      await tile(t, 'Mountains 7');
      back.arrive();
      await t.pump();
      await t.tap(chip('All'));
      await t.pumpAndSettle();
      await bring(t, 'Mountains 7');
      expect(row(), ['Mountains 7', 'Mountains 1', 'Mountains 2', 'Mountains 3']);
      expect(t.getSemantics(tileOf('Mountains 7')), isSemantics(isSelected: true, isButton: true, hasTapAction: true));
      expect(t.getSemantics(tileOf('Mountains 1')), isSemantics(isSelected: false, isButton: true, hasTapAction: true));

      await tile(t, 'Mountains 2');
      expect(row(), ['Mountains 7', 'Mountains 1', 'Mountains 2', 'Mountains 3']);

      // Back from another tool it is still there.
      await t.tap(chip('Mountains'));
      await t.pumpAndSettle();
      await bring(t, 'Mountains 9');
      await tile(t, 'Mountains 9');
      back.arrive();
      await tap(t, 'Size');
      await tap(t, 'Background');
      await bring(t, 'Mountains 9');
      expect(row().first, 'Mountains 9');
    });

    testWidgets('only the pictures near the view are asked for; one that fails shows an icon', (t) async {
      final all = many({'Mountains': 20, 'Sky': 20, 'Water': 20, 'Plants': 20});
      await open(t, videos: [video('odd', 'Odd', group: 'Mountains', picture: 'none1'), ...all]);
      await videosTool(t);
      expect(back.asked.toSet(), hasLength(lessThanOrEqualTo(12)), reason: '${back.asked}');
      expect(back.asked, contains('mountains3'));
      expect(back.asked, isNot(contains('mountains4')), reason: 'not among the four');
      expect(find.descendant(of: tileOf('Odd'), matching: find.byIcon(Icons.movie_outlined)), findsOneWidget);
      await t.tap(chip('Mountains'));
      await t.pumpAndSettle();
      final before = back.asked.length;
      expect(back.asked, isNot(contains('mountains20')));
      await t.drag(list, const Offset(0, -900));
      await t.pumpAndSettle();
      expect(back.asked, contains('mountains20'));
      expect(back.asked.length, greaterThan(before));
      final once = back.asked.where((id) => id != 'none1').toList();
      expect(once.toSet(), hasLength(once.length), reason: 'none twice');

      // Scrolled away and back, the one that failed is tried again.
      expect(back.asked.where((id) => id == 'none1'), hasLength(greaterThan(1)));
    });

    testWidgets('while a video is on its way its tile is not hidden by the line that says so', (t) async {
      await open(t, videos: many({'Mountains': 9, 'Sky': 5}));
      await videosTool(t);
      await t.drag(list, const Offset(0, -80));
      await t.pumpAndSettle();
      expect(t.getRect(tileOf('Mountains 2')).bottom, greaterThan(t.getRect(list).bottom), reason: 'cut off below');
      await tile(t, 'Mountains 2');
      final view = t.getRect(list), shown = t.getRect(tileOf('Mountains 2'));
      expect(t.getTopLeft(find.text('Cancel')).dy, greaterThan(view.bottom));
      expect(shown.top, moreOrLessEquals(view.top + 48 + 8, epsilon: 1));
      expect(shown.center.dy, lessThan(view.bottom));
    });

    testWidgets('a group the panel takes away leads back to All', (t) async {
      await open(t, videos: many({'Mountains': 5, 'Sky': 5}));
      await videosTool(t);
      await t.tap(chip('Sky'));
      await t.pumpAndSettle();
      back.list = many({'Mountains': 5, 'Water': 2});
      await back.look();
      await t.pumpAndSettle();
      expect(chip('Sky'), findsNothing);
      expect(tiles(t).first, 'Mountains 1');
      expect(find.text('See all'), findsWidgets);
    });
  });

  group('Auto', () {
    Map<String, Object?> at(String place, String ink, num shade) => {'place': place, 'ink': ink, 'shade': shade, 'head': ink, 'foot': ink};
    List<BackgroundVideo> videos() => [
          video('day', 'Day', loops: true, fit: {'story': at('top', 'dark', 0), 'post': at('bottom', 'light', 0.4), 'square': 'odd'}),
          video('night', 'Night', fit: {for (final s in CardSize.values) s.name: at('bottom', 'light', 0.3)}),
          video('old', 'Old'),
        ];

    /// The passage's place on the card (0 its top, 1 its foot), its ink, and
    /// how strong the letters' shadow is (Soft 1, Strong 1.55).
    (double, Color, double) look(WidgetTester t) {
      final box = t.getRect(find.byType(ShareCard)), ayah = t.getRect(find.byType(QuranText)), text = t.widget<QuranText>(find.byType(QuranText));
      final veil = find.descendant(of: find.byType(ShareCard), matching: find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).boxShadow != null));
      expect(veil, findsNothing, reason: 'no blob behind the text');
      return ((ayah.top - box.top) / box.height, text.color!, (text.shadows?.firstOrNull?.color.a ?? 0) / 0.55);
    }

    Future<void> choose(WidgetTester t, String name) async {
      await tap(t, 'Background');
      await tile(t, name);
      back.arrive();
      await t.pump();
    }

    testWidgets('the text takes its place, ink and shadow from the video, for each size', (t) async {
      await open(t, videos: videos());
      await videosTool(t);
      await choose(t, 'Day');
      final shade = find.byType(BackgroundShade);
      final (top, dark, none) = look(t);
      expect((card(t).fit!.place, dark, none), (CardPlace.top, const Color(0xFF2A2116), 0));
      expect(shade, findsNothing, reason: 'only the text has a shadow');

      await tap(t, 'Size');
      await tap(t, 'Post');
      final (low, white, soft) = look(t);
      expect((card(t).fit!.place, white), (CardPlace.bottom, const Color(0xFFFFFFFF)));
      expect(soft, closeTo(1, 0.01), reason: 'a measured veil of 0.4 is a Soft shadow');
      expect(low, greaterThan(top + 0.1));
      expect(shade, findsNothing);

      // Nothing to read for these two sizes: as before.
      for (final size in ['Square', 'Wide']) {
        await tap(t, size);
        expect(card(t).fit, isNull);
        expect(look(t).$2, const Color(0xFFFFFFFF));
        expect(look(t).$3, 0);
        expect(shade, findsOneWidget);
      }
      await tap(t, 'Story');
      await choose(t, 'Old');
      expect(card(t).fit, isNull);
      expect(shade, findsOneWidget);

      // A colour has no fit, whatever was chosen.
      await t.drag(list, const Offset(0, 300));
      await t.pumpAndSettle();
      await tap(t, 'Colours');
      expect((card(t).fit, card(t).overVideo), (null, false));
    });

    testWidgets('what the person set wins, also on the next video', (t) async {
      await open(t, videos: videos());
      await videosTool(t);
      await choose(t, 'Day');
      final top = look(t).$1;
      await tap(t, 'Style');
      await t.tap(find.text('Middle'));
      await t.pump();
      await tap(t, 'Colour');
      await t.ensureVisible(find.text('Strong'));
      await t.pumpAndSettle();
      await t.tap(find.text('Strong'));
      await t.pump();
      void byHand(Color ink) {
        final (place, now, strong) = look(t);
        expect(place, greaterThan(top + 0.05));
        expect(now, ink);
        expect(strong, closeTo(1.55, 0.01));
      }

      byHand(const Color(0xFF2A2116));
      await choose(t, 'Night');
      byHand(const Color(0xFFFFFFFF)); // the ink was left on Auto
      expect(card(t).text.place, CardPlace.middle);
      await tap(t, 'Style');
      await t.tap(find.byTooltip('All to Auto'));
      await t.pump();
      expect(look(t).$3, closeTo(0.3 / 0.4, 0.01));
      expect(look(t).$1, greaterThan(top + 0.1));
    });

    testWidgets('the phone measures the video: Apart, the meaning takes the ink of the dark ground under it', (t) async {
      // Bright above, dark below, in all eight pictures.
      final ground = GroundMap([
        for (var i = 0; i < 8; i++)
          Uint8List.fromList([
            for (var y = 0; y < GroundMap.height; y++)
              for (var x = 0; x < GroundMap.width; x++) ...(y < GroundMap.height * 0.6 ? [236, 230, 214, 255] : [20, 24, 40, 255]),
          ]),
      ]);
      await open(t, videos: videos(), ground: ground);
      await videosTool(t);
      await choose(t, 'Day');
      await t.pump();
      expect(ex.measured, ['/videos/day.mp4 14']);
      expect(card(t).grounds?.ayah, isNotNull, reason: 'the ayah is measured where it stands');
      expect((card(t).look.ink, card(t).look.meaningInk), (const Color(0xFF2A2116), const Color(0xFF2A2116)), reason: 'Together: the ink the panel saved');

      await tap(t, 'Style');
      await t.tap(find.text('Apart'));
      await t.pump();
      await t.pump();
      final look = card(t).look;
      expect((look.ink, look.meaningInk), (const Color(0xFF2A2116), const Color(0xFFFFFFFF)));
      expect(look.hardToRead, isFalse);

      // Opened wide, then the background faded to white: dark on all of it.
      await tap(t, 'Backdrop');
      await t.tap(find.text('White'));
      await t.pump();
      final slider = find.bySemanticsLabel(RegExp('How much of the video shows'));
      expect(slider, findsOneWidget);
      await t.drag(find.byType(Slider), const Offset(-600, 0));
      await t.pump();
      await t.pump();
      expect(card(t).text.opacity, 0);
      expect(card(t).look.meaningInk, const Color(0xFF2A2116));
      expect(ex.measured, hasLength(1), reason: 'measured once for the video');
    });

    testWidgets('the finished video is told whether its background loops', (t) async {
      await open(t, videos: videos());
      await videosTool(t);
      await choose(t, 'Day');
      await tap(t, 'Save');
      await choose(t, 'Night');
      await tap(t, 'Save');
      expect(ex.made, ['/videos/day.mp4 1920 loops', '/videos/night.mp4 1920']);
    });
  });

  group('Style: what is saved is the card in the studio', () {
    /// The studio's card, drawn as the share draws it: RGBA, not premultiplied.
    Future<Uint8List> shown(WidgetTester t) async {
      late Uint8List px;
      // The logo in the credits, there before either is drawn.
      await t.runAsync(() => precacheImage(const AssetImage('assets/images/logo.png'), t.element(find.byType(ShareCard))));
      await t.pump();
      await t.runAsync(() async {
        final boundary = t.renderObject<RenderRepaintBoundary>(find.ancestor(of: find.byType(ShareCard), matching: find.byType(RepaintBoundary)).first);
        final image = await boundary.toImage(pixelRatio: 3);
        px = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
      });
      return px;
    }

    Future<Uint8List> pixels(WidgetTester t, Uint8List png) async {
      late Uint8List px;
      await t.runAsync(() async {
        final image = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
        px = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
      });
      return px;
    }

    /// Lets the share run, with real time for the drawing and the files.
    Future<void> until(WidgetTester t, bool Function() done) async {
      for (var i = 0; i < 60 && !done(); i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(done(), isTrue);
    }

    /// How many bytes of two pictures differ; where, when they do.
    int differ(Uint8List a, Uint8List b) {
      expect(a.length, b.length);
      var n = 0, x0 = 1 << 30, y0 = 1 << 30, x1 = 0, y1 = 0, most = 0;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) {
          n++;
          final x = i ~/ 4 % 1080, y = i ~/ 4 ~/ 1080;
          (x0, x1, y0, y1) = (math.min(x0, x), math.max(x1, x), math.min(y0, y), math.max(y1, y));
          most = math.max(most, (a[i] - b[i]).abs());
        }
      }
      if (n > 0) debugPrint('$n differ, in $x0,$y0 to $x1,$y1, by up to $most');
      return n;
    }

    /// Apart and further, Navy, Strong, a Cream box, faded towards black.
    Future<void> style(WidgetTester t) async {
      Future<void> press(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pump();
      }

      await tap(t, 'Style');
      await press(find.text('Apart'));
      await t.drag(find.byType(Slider), const Offset(60, 0));
      await t.pump();
      await press(find.text('Colour'));
      await press(find.bySemanticsLabel('Navy ayah'));
      await press(find.text('Strong'));
      await press(find.text('Box'));
      await press(find.bySemanticsLabel('Cream box'));
      await press(find.text('Backdrop'));
      await press(find.text('Black'));
      await t.drag(find.byType(Slider), const Offset(-40, 0));
      await t.pump();
      final text = card(t).text;
      expect((text.layout, text.ayahInk, text.shadow, text.box, text.boxInk, text.fade), (CardLayout.apart, CardInk.navy, CardShadow.strong, 60, CardInk.cream, CardFade.black));
      expect(text.gap, greaterThan(40));
      expect(text.opacity, lessThan(100));
    }

    testWidgets('a picture: every Style choice, and not the note about the colour', (t) async {
      await open(t);
      await style(t);
      expect(card(t).look.hardToRead, isTrue, reason: 'navy on emerald');
      expect(find.text('Hard to read: try another colour'), findsOneWidget);
      final want = await shown(t);
      await t.tap(find.text('Save'));
      await until(t, () => saved.isNotEmpty);
      final got = await pixels(t, File(saved.single! as String).readAsBytesSync());
      expect(differ(got, want), 0);
    });

    testWidgets('a video: each card laid on the video is the one in the studio', (t) async {
      const fit = {'place': 'middle', 'ink': 'light', 'shade': 0.3, 'head': 'light', 'foot': 'light'};
      await open(t, videos: [video('night', 'Night', fit: {for (final s in CardSize.values) s.name: fit})]);
      ex.draw = true;
      await videosTool(t);
      await tile(t, 'Night');
      back.arrive();
      await t.pump();
      // No word lit in the studio: the card the video starts each ayah with.
      await t.tap(find.text('Audio').last);
      await t.pump();
      await t.ensureVisible(find.byType(Switch));
      await t.pumpAndSettle();
      await t.tap(find.byType(Switch));
      await t.pump(const Duration(seconds: 1));
      await style(t);
      expect(card(t).highlight, -2);
      expect(card(t).overVideo, isTrue);
      final want = await shown(t);
      // See-through where the video shows, by as much as the fade lets it.
      expect(want[3], lessThan(255));
      await t.tap(find.text('Save'));
      await until(t, () => ex.made.isNotEmpty);
      expect(ex.cards, hasLength(1));
      expect(differ(await pixels(t, ex.cards.single), want), 0);
    });
  });

  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.3]) {
      for (final light in [false, true]) {
        testWidgets('the chooser fits: $width wide, text × $scale, ${light ? 'light' : 'dark'}', (t) async {
          final file = Platform.environment['LIST'];
          final real = file == null
              ? null
              : [
                  for (final v in jsonDecode(File(file).readAsStringSync()) as List)
                    if (v case {'id': final String id, 'name': final String name, 'group': final String group, 'fit': final Map<String, Object?> fit})
                      video(id, name, group: group, fit: fit, loops: true),
                ];
          final videos = real ?? [...many({'Mountains': 9, 'Sky': 5, 'A group of 20 lettrs': 6}), video('long', 'A name as long as a name can be, forty', group: 'Sky')];
          await open(t, videos: videos, size: Size(width, width == 320 ? 640 : 844), text: scale, light: light);
          final name = 'chooser-${width.round()}-$scale-${light ? 'light' : 'dark'}';
          await videosTool(t);
          await shot(t, '$name-1-first');
          for (final name in ['All', videos.first.group]) {
            expect(t.getSize(chip(name)), isA<Size>().having((s) => s.height, 'height', greaterThanOrEqualTo(48)).having((s) => s.width, 'width', greaterThanOrEqualTo(48)));
          }
          await bring(t, videos.first.name, below: 96);
          await tile(t, videos.first.name);
          await shot(t, '$name-2-getting');
          expect(t.getSize(find.widgetWithText(TextButton, 'Cancel')), isA<Size>().having((s) => s.width, 'width', greaterThanOrEqualTo(48)).having((s) => s.height, 'height', greaterThanOrEqualTo(40)));
          back.fail('Could not get “${videos.first.name}”. Check the connection and try again.');
          await t.pump();
          await t.pump(const Duration(milliseconds: 400));
          await t.pump(const Duration(milliseconds: 400));
          await shot(t, '$name-3-problem');
          await tap(t, 'Try again');
          back.arrive();
          await t.pumpAndSettle();
          await bring(t, videos.first.name, below: 96);
          await shot(t, '$name-4-chosen');
          await t.tap(chip(videos.first.group));
          await t.pumpAndSettle();
          await shot(t, '$name-5-group');
        });
      }
    }
  }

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
      expect(t.getSize(find.widgetWithText(TextButton, 'Try again')).height, greaterThanOrEqualTo(40));
    });
  }

  for (final (width, scale) in [(360.0, 1.0), (360.0, 1.3), (320.0, 1.3)]) {
    testWidgets('Style fits a small phone: $width wide, text × $scale, each part, every control 44 and named', (t) async {
      await open(t, size: Size(width, 640), text: scale);
      await tap(t, 'Style');
      final names = <String>{};

      /// Every control in the tray that shows whole: 44 points, and a name to
      /// be read out. One cut off at the edge of a scrolling row is looked at
      /// once it is scrolled to.
      void check(String part) {
        final tray = Rect.fromLTRB(0, t.getRect(find.text('Place').first).top - 8, width, t.getRect(find.text('Ayahs')).top - 8);
        // Each scrolling view, and the edges it hides something behind.
        final views = [
          for (final e in find.byType(Scrollable).evaluate())
            (
              t.getRect(find.byElementPredicate((x) => x == e)),
              (e as StatefulElement).state as ScrollableState,
            ),
        ];
        bool cut(Rect r) => r.shortestSide < 43.9 && views.any((v) {
              final (box, s) = v;
              if (!box.contains(r.center)) return false;
              final p = s.position, across = s.axisDirection == AxisDirection.right;
              final before = p.pixels > p.minScrollExtent + 0.5, after = p.pixels < p.maxScrollExtent - 0.5;
              return across
                  ? (before && r.left <= box.left + 0.5) || (after && r.right >= box.right - 0.5)
                  : (before && r.top <= box.top + 0.5) || (after && r.bottom >= box.bottom - 0.5);
            });
        var root = t.getSemantics(find.text('Place').first);
        while (root.parent != null) {
          root = root.parent!;
        }
        void walk(SemanticsNode n) {
          var r = n.rect;
          for (SemanticsNode? m = n; m != null; m = m.parent) {
            if (m.transform != null) r = MatrixUtils.transformRect(m.transform!, r);
          }
          r = Rect.fromLTRB(r.left / 3, r.top / 3, r.right / 3, r.bottom / 3);
          final d = n.getSemanticsData();
          if ((d.hasAction(SemanticsAction.tap) || d.hasAction(SemanticsAction.increase)) && !n.isMergedIntoParent && !d.flagsCollection.isHidden && tray.contains(r.center) && !cut(r)) {
            final name = d.label.isNotEmpty ? d.label : d.tooltip;
            names.add(name);
            expect(name, isNotEmpty, reason: '$part: a control without a name at $r');
            expect(r.shortestSide, greaterThanOrEqualTo(43.9), reason: '$part: $name is ${r.size}');
          }
          n.visitChildren((c) {
            walk(c);
            return true;
          });
        }

        walk(root);
      }

      for (final part in ['Place', 'Size', 'Colour', 'Box', 'Backdrop']) {
        await t.tap(find.text(part).first);
        await t.pumpAndSettle();
        final page = find.ancestor(of: find.text(switch (part) { 'Place' => 'Layout', 'Size' => 'Ayah', 'Colour' => 'Ayah', 'Box' => 'Box', _ => 'Opacity' }).last, matching: find.byType(SingleChildScrollView)).first;
        // The part, then each of its rows brought into view and swiped to its far end.
        Future<void> look() async {
          check(part);
          final rows = find.descendant(of: page, matching: find.byType(SingleChildScrollView));
          for (var i = 0; i < rows.evaluate().length; i++) {
            unawaited(Scrollable.ensureVisible(t.element(rows.at(i)), alignment: 0.5));
            await t.pumpAndSettle();
            check(part);
            await t.drag(rows.at(i), const Offset(-400, 0));
            await t.pumpAndSettle();
            check(part);
          }
          await t.drag(page, const Offset(0, -400));
          await t.pumpAndSettle();
          check(part);
        }

        if (part == 'Place') {
          await look();
          await t.tap(find.text('Apart'));
          await t.pumpAndSettle();
        }
        await shot(t, 'style-${width.round()}-$scale-${part.toLowerCase()}');
        expect(t.takeException(), isNull);
        await look();
      }
      expect(names, containsAll([
        'Place', 'Size', 'Colour', 'Box', 'Backdrop', 'All to Auto', 'Together', 'Apart', 'Top', 'Middle', 'Bottom', //
        'Auto', 'Navy ayah', 'Navy meaning', 'Strong', 'Lines', 'Navy box', 'White', 'Black',
      ]));
      expect(names.where((n) => n.contains('Shadow on the surah name too')), isNotEmpty);
      expect(names.where((n) => n.contains('How solid the box behind the meaning is')), isNotEmpty);
    });
  }
}
