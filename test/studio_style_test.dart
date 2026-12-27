// The share card's Style, drawn: each part shows in the pixels of the card,
// the long ayahs still fit, and over a video FFmpeg gives the same picture
// as the card laid on it. The saved picture is the studio's own card
// (background_studio_test.dart). With OUT=dir the cards are kept to look at:
//   OUT=dir flutter test test/studio_style_test.dart

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/exporter.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/ui/share_studio.dart';
import 'package:oneverse/ui/widgets/card_text.dart';

/// A card as drawn: its pixels (RGBA, not premultiplied), where its parts
/// stand (fractions of its height), and the PNG.
class _Drawn {
  _Drawn(this.px, this.w, this.h, this.areas, this.png);
  final Uint8List px;
  final int w, h;
  final Map<CardPart, (double, double)> areas;
  final Uint8List png;

  List<int> at(double x, double y) {
    final i = ((y * h).floor().clamp(0, h - 1) * w + (x * w).floor().clamp(0, w - 1)) * 4;
    return px.sublist(i, i + 4);
  }

  /// The mean brightness (0 to 255) from [top] to [bottom], [left] to [right].
  double mean(double top, double bottom, {double left = 0, double right = 1}) {
    var sum = 0.0, n = 0;
    for (var y = (top * h).floor(); y < (bottom * h).ceil(); y++) {
      for (var x = (left * w).floor(); x < (right * w).ceil(); x++) {
        final i = (y * w + x) * 4;
        sum += 0.2126 * px[i] + 0.7152 * px[i + 1] + 0.0722 * px[i + 2];
        n++;
      }
    }
    return sum / n;
  }

  /// How many pixels from [top] to [bottom] are within [near] of [c].
  int near(Color c, double top, double bottom, {int near = 24}) {
    final r = (c.r * 255).round(), g = (c.g * 255).round(), b = (c.b * 255).round();
    var n = 0;
    for (var y = (top * h).floor(); y < (bottom * h).ceil(); y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        if ((px[i] - r).abs() <= near && (px[i + 1] - g).abs() <= near && (px[i + 2] - b).abs() <= near) n++;
      }
    }
    return n;
  }
}

List<int> _rgb(Color c) => [(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round()];

void main() {
  final out = Platform.environment['OUT'];
  final p = jsonDecode(File('test/share_passages.json').readAsStringSync()) as Map;
  VerseText verse(String k) => VerseText(int.parse(k.split(':').last), 1, 1, {for (final e in (p[k]['w'] as Map).entries) QuranScript.byName(e.key as String): List<String>.from(e.value as List)});
  const en = TranslationEdition('en.sahih', 'Saheeh International', 'Saheeh International', 'en');
  const ur = TranslationEdition('ur.jalandhry', 'Fateh Muhammad Jalandhry', 'Jalandhry', 'ur');
  const rad = SurahInfo(13, 'الرعد', "Ar-Ra'd", 'The Thunder', 43, true);
  const baqarah = SurahInfo(2, 'البقرة', 'Al-Baqarah', 'The Cow', 286, false);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final f in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List) {
      final loader = FontLoader(f['family'] as String);
      for (final font in f['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
    if (out != null) Directory(out).createSync(recursive: true);
  });

  /// Draws Ar-Ra'd 28 (or Al-Baqarah 282) with [text], as the studio and the
  /// share do: real, blurred shadows, [ratio] pixels to a point.
  Future<_Drawn> draw(
    WidgetTester t,
    String name, {
    CardText text = CardText.auto,
    CardStyle style = CardStyle.emerald,
    CardSize size = CardSize.story,
    CardPattern pattern = CardPattern.classic,
    bool overVideo = false,
    bool urdu = false,
    bool long = false,
    double scale = 1,
    double ratio = 1,
  }) async {
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final areas = <CardPart, (double, double)>{};
    final key = GlobalKey();
    debugDisableShadows = false;
    try {
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(Brightness.dark),
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: ShareCard(
                info: long ? baqarah : rad,
                verses: [verse(long ? '2:282' : '13:28')],
                translations: [p[long ? '2:282' : '13:28'][urdu ? 'ur' : 'en'] as String],
                edition: urdu ? ur : en,
                script: QuranScript.hafs,
                style: style,
                size: size,
                pattern: pattern,
                overVideo: overVideo,
                reciter: 'Mishary Alafasy',
                text: text,
                onArea: (part, top, bottom) => areas[part] = (top, bottom),
              ),
            ),
          ),
        ),
      );
      await t.runAsync(() => precacheImage(const AssetImage('assets/images/logo.png'), key.currentContext!));
      await t.pump();
      expect(t.takeException(), isNull, reason: '$name lays out without overflow');
      late _Drawn d;
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: ratio);
        final raw = (await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
        final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        d = _Drawn(raw, img.width, img.height, Map.of(areas), png);
        if (out != null) File('$out/$name.png').writeAsBytesSync(png);
      });
      return d;
    } finally {
      debugDisableShadows = true;
    }
  }

  // Points on the card's ground, clear of the text, the frame and its corners.
  const clear = [(0.012, 0.3), (0.988, 0.62), (0.5, 0.006), (0.3, 0.994)];

  group('Backdrop', () {
    testWidgets('at 0% the card is all white, or all black', (t) async {
      for (final (fade, colour) in [(CardFade.white, 255), (CardFade.black, 0)]) {
        final d = await draw(t, 'backdrop-${fade.name}-0', text: CardText(opacity: 0, fade: fade));
        for (final (x, y) in clear) {
          expect(d.at(x, y), [colour, colour, colour, 255], reason: '${fade.name} at $x, $y');
        }
      }
    });

    testWidgets('in between, the fade lies over the colour by as much as it is set', (t) async {
      final full = await draw(t, 'backdrop-100');
      final faded = await draw(t, 'backdrop-white-40', text: const CardText(opacity: 40, fade: CardFade.white));
      for (final (x, y) in clear) {
        final was = full.at(x, y), now = faded.at(x, y);
        for (var c = 0; c < 3; c++) {
          expect(now[c], closeTo(0.4 * was[c] + 0.6 * 255, 1.5), reason: 'channel $c at $x, $y');
        }
      }
    });

    testWidgets('over a video the card lets the video show by as much as it is set', (t) async {
      final none = await draw(t, 'backdrop-video-100', overVideo: true);
      final d = await draw(t, 'backdrop-video-black-30', overVideo: true, text: const CardText(opacity: 30, fade: CardFade.black));
      final white = await draw(t, 'backdrop-video-white-0', overVideo: true, text: const CardText(opacity: 0, fade: CardFade.white));
      for (final (x, y) in clear) {
        // Black at 70% over what was there: the shade a video has without
        // a measured fit.
        final was = none.at(x, y), now = d.at(x, y);
        final a = 0.7 + was[3] / 255 * 0.3;
        expect(now[3], closeTo(a * 255, 1.5), reason: 'at $x, $y');
        for (var c = 0; c < 3; c++) {
          expect(now[c], closeTo(was[c] * was[3] / 255 * 0.3 / a, 1.5), reason: 'channel $c at $x, $y');
        }
        expect(white.at(x, y), [255, 255, 255, 255], reason: 'at 0% white the video does not show at $x, $y');
      }
    });
  });

  group('Box', () {
    Rect boxOf(WidgetTester t) {
      final card = t.getRect(find.byType(ShareCard));
      final box = t.getRect(
        find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color != null && (w.decoration as BoxDecoration).borderRadius != null).last,
      );
      return Rect.fromLTRB((box.left - card.left) / card.width, (box.top - card.top) / card.height, (box.right - card.left) / card.width, (box.bottom - card.top) / card.height);
    }

    testWidgets('Solid is the chosen colour behind the meaning, and only there', (t) async {
      final d = await draw(
        t,
        'box-solid-cream',
        text: const CardText(box: 100, boxInk: CardInk.cream),
        pattern: CardPattern.off,
      );
      final box = boxOf(t);
      expect(d.areas[CardPart.meaning]!.$1, closeTo(box.top, 0.002), reason: 'the meaning is what is boxed');
      expect(d.at(box.left + 0.012, box.center.dy).sublist(0, 3), _rgb(CardInk.cream.ink!));
      expect(d.at(0.5, d.areas[CardPart.ayah]!.$1 - 0.01).sublist(0, 3), isNot(_rgb(CardInk.cream.ink!)), reason: 'not behind the ayah');
    });

    testWidgets('in between, the box is as see-through as it is set; on Auto the opposite of the ink', (t) async {
      final d = await draw(t, 'box-60-auto', text: const CardText(box: 60), pattern: CardPattern.off);
      final box = boxOf(t);
      // White ink on emerald: a dark box.
      final inside = d.at(box.left + 0.012, box.center.dy), outside = d.at(box.left - 0.008, box.center.dy);
      final ink = _rgb(const Color(0xFF0A120F));
      for (var c = 0; c < 3; c++) {
        expect(inside[c], closeTo(0.6 * ink[c] + 0.4 * outside[c], 3), reason: 'channel $c');
      }
    });
  });

  group('Colour', () {
    testWidgets('the ayah and the meaning take their own inks', (t) async {
      final d = await draw(
        t,
        'inks-gold-mint',
        text: const CardText(ayahInk: CardInk.gold, meaningInk: CardInk.mint, shadow: CardShadow.none),
        style: CardStyle.night,
      );
      final (aTop, aBottom) = d.areas[CardPart.ayah]!;
      final (mTop, mBottom) = d.areas[CardPart.meaning]!;
      expect(d.near(CardInk.gold.ink!, aTop, aBottom, near: 10), greaterThan(400));
      expect(d.near(CardInk.mint.ink!, aTop, aBottom, near: 10), lessThan(20));
      // The meaning is drawn at 90%: mint, a little of the night under it.
      expect(d.near(CardInk.mint.ink!, mTop, mBottom, near: 30), greaterThan(150));
      expect(d.near(CardInk.gold.ink!, mTop, mBottom, near: 10), lessThan(20));
    });

    testWidgets('the letters\' own shadow: stronger from None to Soft to Strong, and nowhere else', (t) async {
      const white = CardInk.white;
      final none = await draw(
        t,
        'shadow-none',
        style: CardStyle.sand,
        text: const CardText(ayahInk: white, meaningInk: white, shadow: CardShadow.none),
      );
      final soft = await draw(
        t,
        'shadow-soft',
        style: CardStyle.sand,
        text: const CardText(ayahInk: white, meaningInk: white, shadow: CardShadow.soft),
      );
      final strong = await draw(
        t,
        'shadow-strong',
        style: CardStyle.sand,
        text: const CardText(ayahInk: white, meaningInk: white, shadow: CardShadow.strong),
      );
      final (top, bottom) = none.areas[CardPart.ayah]!;
      final n = none.mean(top, bottom), s = soft.mean(top, bottom), x = strong.mean(top, bottom);
      expect(s, lessThan(n - 4), reason: 'a dark shadow under white letters');
      expect(x, lessThan(s - 2));
      final (mt, mb) = none.areas[CardPart.meaning]!;
      expect(soft.mean(mt, mb), lessThan(none.mean(mt, mb) - 2), reason: 'the meaning too');
      for (final (x, y) in clear) {
        expect(strong.at(x, y), none.at(x, y), reason: 'no blob over the ground at $x, $y');
      }
    });

    testWidgets('Lines: a band behind each line of the ayah', (t) async {
      const white = CardInk.white;
      final none = await draw(
        t,
        'lines-none',
        style: CardStyle.sand,
        text: const CardText(ayahInk: white, meaningInk: white, shadow: CardShadow.none),
      );
      final lines = await draw(
        t,
        'lines',
        style: CardStyle.sand,
        text: const CardText(ayahInk: white, meaningInk: white, shadow: CardShadow.lines),
      );
      final (top, bottom) = none.areas[CardPart.ayah]!;
      expect(lines.mean(top, bottom), lessThan(none.mean(top, bottom) - 4));
      // Darker in rows: the middle of each line, not the space between lines.
      final rows = [for (var y = (top * none.h).floor(); y < (bottom * none.h).ceil(); y++) none.mean(y / none.h, (y + 1) / none.h) - lines.mean(y / none.h, (y + 1) / none.h)];
      final darker = rows.where((d) => d > 12).length;
      expect(darker, greaterThan(rows.length ~/ 4));
      expect(rows.where((d) => d < 3).length, greaterThan(rows.length ~/ 10), reason: 'between the lines it is as it was');
    });

    testWidgets('the surah name has a shadow only with its switch', (t) async {
      final off = await draw(t, 'title-off', text: const CardText(shadow: CardShadow.strong));
      final on = await draw(t, 'title-on', text: const CardText(shadow: CardShadow.strong, titleShadow: true));
      final plain = await draw(t, 'title-plain', text: const CardText(shadow: CardShadow.none));
      const name = (0.07, 0.15);
      expect(off.mean(name.$1, name.$2, left: 0.25, right: 0.75), closeTo(plain.mean(name.$1, name.$2, left: 0.25, right: 0.75), 0.01));
      expect(on.mean(name.$1, name.$2, left: 0.25, right: 0.75), lessThan(off.mean(name.$1, name.$2, left: 0.25, right: 0.75) - 1));
    });
  });

  group('Place: Apart', () {
    testWidgets('the gap opens the ayah and the meaning from the middle, the same each way', (t) async {
      final at = <int, Map<CardPart, (double, double)>>{};
      for (final gap in [10, 40, 70, 100]) {
        at[gap] = (await draw(
          t,
          'apart-$gap',
          text: CardText(layout: CardLayout.apart, gap: gap),
        )).areas;
      }
      for (final (a, b) in [(10, 40), (40, 70), (70, 100)]) {
        final up = at[a]![CardPart.ayah]!.$1 - at[b]![CardPart.ayah]!.$1, down = at[b]![CardPart.meaning]!.$2 - at[a]![CardPart.meaning]!.$2;
        expect(up, greaterThan(0.02), reason: 'the ayah goes up from $a% to $b%');
        expect(down, closeTo(up, 0.004), reason: 'the meaning goes down as much');
      }
      final together = await draw(t, 'together');
      expect(at[100]![CardPart.ayah]!.$1, lessThan(together.areas[CardPart.ayah]!.$1));
    });
  });

  group('the longest ayah still fits', () {
    for (final scale in [1.0, 1.3]) {
      testWidgets('Al-Baqarah 282 at the largest sizes, Apart and boxed, in every size, text × $scale', (t) async {
        for (final size in CardSize.values) {
          for (final text in [
            const CardText(ayahStep: 2, meaningStep: 2, layout: CardLayout.apart, gap: 100, box: 100),
            const CardText(ayahStep: 2, meaningStep: 2, shadow: CardShadow.lines, opacity: 0, fade: CardFade.black),
          ]) {
            final d = await draw(t, 'long-${size.name}-${text.layout.name}-$scale', long: true, size: size, scale: scale, text: text);
            final (aTop, aBottom) = d.areas[CardPart.ayah]!;
            final (mTop, mBottom) = d.areas[CardPart.meaning]!;
            expect(aTop, greaterThan(0), reason: '${size.name}: the ayah is all on the card');
            expect(aBottom, lessThanOrEqualTo(mTop + 0.001), reason: '${size.name}: the ayah and the meaning do not overlap');
            expect(mBottom, lessThan(1), reason: '${size.name}: the meaning is all on the card');
            for (final p in t.renderObjectList<RenderParagraph>(find.descendant(of: find.byType(ShareCard), matching: find.byType(RichText)))) {
              expect(p.didExceedMaxLines, isFalse, reason: '${size.name}: no text is cut');
            }
          }
        }
      });
    }
  });

  group('over a video, FFmpeg gives the card as drawn', () {
    final ffmpeg = Process.runSync('which', ['ffmpeg']).exitCode == 0;
    final skip = ffmpeg ? null : 'needs ffmpeg';
    Future<bool> run(List<String> args) async {
      final r = await Process.run('ffmpeg', args);
      if (r.exitCode != 0) debugPrint('${r.stderr}');
      return r.exitCode == 0;
    }

    Future<(Uint8List, int, int)> decode(Uint8List png) async {
      final image = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
      return ((await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List(), image.width, image.height);
    }

    testWidgets('fade, box, shadow and gap, laid on a moving picture', skip: skip != null, (t) async {
      final card = await draw(
        t,
        'video-card',
        overVideo: true,
        ratio: 3,
        text: const CardText(layout: CardLayout.apart, gap: 70, box: 60, shadow: CardShadow.strong, opacity: 55, fade: CardFade.black, titleShadow: true),
      );
      expect((card.w, card.h), (1080, ShareCard.pixelHeight(CardSize.story)));
      final dir = Directory.systemTemp.createTempSync('ov_style_video');
      addTearDown(() => dir.deleteSync(recursive: true));
      late Uint8List back, frame;
      await t.runAsync(() async {
        File('${dir.path}/card.png').writeAsBytesSync(card.png);
        await File('${dir.path}/cards.txt').writeAsString(Exporter.concatList([('${dir.path}/card.png', 1.0)]));
        // A picture of smooth colours, as a video is.
        expect(
          await run([
            '-y',
            '-loglevel',
            'error',
            '-f',
            'lavfi',
            '-i',
            "color=s=1080x1920:c=black,format=rgb24,geq=r='40+150*Y/H':g='90+80*X/W':b='170-110*Y/H'",
            '-frames:v',
            '1',
            '${dir.path}/back.png',
          ]),
          isTrue,
        );
        expect(await run(['-y', '-loglevel', 'error', '-f', 'lavfi', '-i', 'sine=f=440:r=44100', '-t', '1.2', '-ac', '2', '${dir.path}/a.wav']), isTrue);
        final args = Exporter.backgroundArgs(
          '${dir.path}/back.png',
          '${dir.path}/cards.txt',
          '${dir.path}/a.wav',
          '${dir.path}/out.mp4',
          seconds: 1,
          height: ShareCard.pixelHeight(CardSize.story),
          codec: 'libx264',
        );
        // Without loss, so that only what is laid on what shows.
        args[args.indexOf('-crf') + 1] = '0';
        expect(await run(args), isTrue);
        expect(
          await run(['-y', '-loglevel', 'error', '-i', '${dir.path}/out.mp4', '-frames:v', '1', '-vf', 'scale=in_color_matrix=bt709:in_range=tv:out_range=pc,format=rgb24', '${dir.path}/frame.png']),
          isTrue,
        );
        back = File('${dir.path}/back.png').readAsBytesSync();
        frame = File('${dir.path}/frame.png').readAsBytesSync();
        if (out != null) {
          for (final name in ['back', 'frame']) {
            File('${dir.path}/$name.png').copySync('$out/video-$name.png');
          }
        }
      });
      late (Uint8List, int, int) b, f;
      await t.runAsync(() async {
        b = await decode(back);
        f = await decode(frame);
      });
      expect((f.$2, f.$3), (card.w, card.h));
      // The card laid on the picture, by its own see-through, block by block
      // (video keeps colour at a quarter of the pixels).
      // Light and dark, pixel block by pixel block; colour over larger
      // blocks, as video keeps it for every four pixels.
      double worst(int block, double Function(List<double> want, List<double> got) by) {
        var most = 0.0;
        for (var y0 = 0; y0 + block <= card.h; y0 += block) {
          for (var x0 = 0; x0 + block <= card.w; x0 += block) {
            final want = [0.0, 0.0, 0.0], got = [0.0, 0.0, 0.0];
            for (var y = y0; y < y0 + block; y++) {
              for (var x = x0; x < x0 + block; x++) {
                final i = (y * card.w + x) * 4;
                final a = card.px[i + 3] / 255;
                for (var c = 0; c < 3; c++) {
                  want[c] += (card.px[i + c] * a + b.$1[i + c] * (1 - a)) / (block * block);
                  got[c] += f.$1[i + c] / (block * block);
                }
              }
            }
            most = math.max(most, by(want, got));
          }
        }
        return most;
      }

      double luma(List<double> c) => 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
      expect(worst(8, (w, g) => (luma(w) - luma(g)).abs()), lessThan(5));
      expect(worst(16, (w, g) => [for (var c = 0; c < 3; c++) (w[c] - g[c]).abs()].reduce(math.max)), lessThan(8));
      // Where only the fade lies, as it is, pixel by pixel.
      for (final (x, y) in clear) {
        final i = (((y * card.h).floor().clamp(0, card.h - 1)) * card.w + (x * card.w).floor().clamp(0, card.w - 1)) * 4;
        final a = card.px[i + 3] / 255;
        expect(a, greaterThan(0.45 - 0.01), reason: 'faded by at least 45% at $x, $y');
        for (var c = 0; c < 3; c++) {
          expect(f.$1[i + c], closeTo(card.px[i + c] * a + b.$1[i + c] * (1 - a), 3), reason: 'channel $c at $x, $y');
        }
      }
    });
  });

  group('the phone measures a real video', () {
    final ffmpeg = Process.runSync('which', ['ffmpeg']).exitCode == 0;
    test('dark above, bright below: light ink at the top, dark at the foot', () async {
      final dir = Directory.systemTemp.createTempSync('ov_ground');
      addTearDown(() => dir.deleteSync(recursive: true));
      final video = '${dir.path}/v.mp4';
      Future<bool> run(List<String> args) async => (await Process.run('ffmpeg', args)).exitCode == 0;
      expect(
        await run([
          '-y',
          '-loglevel',
          'error',
          '-f',
          'lavfi',
          '-i',
          "color=s=360x640:r=24:d=3,format=rgb24,geq=r='if(lt(Y,H/2),20,236)':g='if(lt(Y,H/2),24,230)':b='if(lt(Y,H/2),40,214)'",
          '-c:v',
          'libx264',
          '-pix_fmt',
          'yuv420p',
          video,
        ]),
        isTrue,
      );
      final repo = QuranRepository(store: MemoryCacheStore());
      final ex = Exporter(repo, Downloads(repo), run: run, workDir: () async => dir);
      final map = await ex.groundOf(video, seconds: 3);
      expect(map, isNotNull);
      expect(map!.pictures, hasLength(8));
      expect(map.area(16 / 9, 0.05, 0.4).darkInk, isFalse);
      expect(map.area(16 / 9, 0.6, 0.95).darkInk, isTrue);
      expect(await ex.groundOf('${dir.path}/none.mp4', seconds: 3), isNull, reason: 'a video it cannot read');
    }, skip: ffmpeg ? null : 'needs ffmpeg');
  });
}
