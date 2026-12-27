@Tags(['live'])
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/ui/share_studio.dart';
import 'package:oneverse/ui/widgets/card_text.dart';

/// Draws share cards with the real fonts and text into PNG files, to look at.
/// `OUT=dir flutter test --tags live test/share_card_render_test.dart`
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final out = Platform.environment['OUT'] ?? Directory.systemTemp.path;

  Future<void> font(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(rootBundle.load('assets/fonts/$f'));
    }
    await l.load();
  }

  testWidgets('cards in every style', (t) async {
    late QuranRepository repo;
    late List<VerseText> v;
    late List<String> ur, en;
    await t.runAsync(() async {
      await font('Figtree', ['Figtree-400.ttf', 'Figtree-500.ttf', 'Figtree-600.ttf', 'Figtree-700.ttf']);
      await font('Bricolage', ['BricolageGrotesque-700.ttf', 'BricolageGrotesque-800.ttf']);
      await font('ReemKufi', ['ReemKufi-500.ttf', 'ReemKufi-700.ttf']);
      await font('UthmanicHafs', ['UthmanicHafs1Ver18.ttf']);
      await font('IndoPakNastaleeq', ['IndoPakNastaleeq-v4.2.1.ttf']);
      await font('NotoNastaliqUrdu', ['NotoNastaliqUrdu-Regular.ttf']);
      repo = QuranRepository(store: MemoryCacheStore());
      await repo.init();
      v = await repo.words(94);
      ur = await repo.translation('ur.jalandhry', 94);
      en = await repo.translation('en.sahih', 94);
    });
    final cases = [
      ('story-surah-ur', CardStyle.surah, CardSize.story, [5, 6], ur, 'ur.jalandhry', QuranScript.hafs),
      ('story-sand-en', CardStyle.sand, CardSize.story, [5], en, 'en.sahih', QuranScript.hafs),
      ('story-night-indopak', CardStyle.night, CardSize.story, [5, 6, 7, 8], ur, 'ur.jalandhry', QuranScript.indopak),
      ('post-emerald-ur', CardStyle.emerald, CardSize.post, [5], ur, 'ur.jalandhry', QuranScript.hafs),
      ('square-emerald-en', CardStyle.emerald, CardSize.square, [5, 6], en, 'en.sahih', QuranScript.hafs),
      ('wide-ivory-en', CardStyle.ivory, CardSize.wide, [5], en, 'en.sahih', QuranScript.hafs),
      // A light style with the pattern: the stars are drawn in dark ink.
      ('square-goldsand-ur', CardStyle.goldSand, CardSize.square, [5], ur, 'ur.jalandhry', QuranScript.hafs),
    ];
    for (final (name, style, size, ayahs, tr, trId, script) in cases) {
      final key = GlobalKey();
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.build(Brightness.dark),
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: ShareCard(
              info: repo.surah(94),
              verses: [for (final a in ayahs) v[a - 1]],
              translations: [for (final a in ayahs) tr[a - 1]],
              edition: repo.translationById(trId),
              script: script,
              style: style,
              size: size,
              pattern: name.contains('ivory') ? CardPattern.off : CardPattern.classic,
              reciter: 'Mishary Alafasy',
              // One word lit, as in a video frame.
              highlight: ayahs.length == 1 ? 2 : -2,
            ),
          ),
        ),
      ));
      await t.runAsync(() async {
        await precacheImage(const AssetImage('assets/images/logo.png'), key.currentContext!);
      });
      await t.pump();
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 3);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        expect(img.width, 1080);
      });
    }
  });

  testWidgets('the text where it is set: place, layout, sizes, inks, shadows, box, backdrop and the lit word', (t) async {
    late QuranRepository repo;
    late List<VerseText> rad, baqarah;
    late List<String> radEn, radUr, baqarahEn;
    await t.runAsync(() async {
      await font('Figtree', ['Figtree-400.ttf', 'Figtree-500.ttf', 'Figtree-600.ttf', 'Figtree-700.ttf']);
      await font('Bricolage', ['BricolageGrotesque-700.ttf', 'BricolageGrotesque-800.ttf']);
      await font('ReemKufi', ['ReemKufi-500.ttf', 'ReemKufi-700.ttf']);
      await font('UthmanicHafs', ['UthmanicHafs1Ver18.ttf']);
      await font('NotoNastaliqUrdu', ['NotoNastaliqUrdu-Regular.ttf']);
      repo = QuranRepository(store: MemoryCacheStore());
      await repo.init();
      rad = await repo.words(13);
      radEn = await repo.translation('en.sahih', 13);
      radUr = await repo.translation('ur.jalandhry', 13);
      baqarah = await repo.words(2);
      baqarahEn = await repo.translation('en.sahih', 2);
    });
    const top = CardFit(place: CardPlace.top, darkInk: false, shade: 0.48, darkFoot: true);
    final cases = <(String, CardStyle, CardSize, int, CardText, CardFit?, int, WordStyle, bool)>[
      ('text-top-apart', CardStyle.emerald, CardSize.story, 28, const CardText(place: CardPlace.top, layout: CardLayout.apart), null, -2, WordStyle.fill, false),
      ('text-bottom-larger', CardStyle.night, CardSize.story, 28, const CardText(place: CardPlace.bottom, ayahStep: 2, meaningStep: 2), null, -2, WordStyle.fill, false),
      ('text-brown-soft', CardStyle.ivory, CardSize.story, 28, const CardText(ayahInk: CardInk.brown, meaningInk: CardInk.brown, shadow: CardShadow.soft), null, -2, WordStyle.fill, false),
      ('text-cream-on-sand-auto-shadow', CardStyle.sand, CardSize.post, 28, const CardText(ayahInk: CardInk.cream, meaningInk: CardInk.cream), null, -2, WordStyle.fill, true),
      ('text-apart-gap-70-box', CardStyle.emerald, CardSize.story, 28, const CardText(layout: CardLayout.apart, gap: 70, box: 60), null, -2, WordStyle.fill, true),
      ('text-lines-title', CardStyle.night, CardSize.story, 28, const CardText(shadow: CardShadow.lines, titleShadow: true), null, -2, WordStyle.fill, false),
      ('text-backdrop-white-20', CardStyle.plum, CardSize.story, 28, const CardText(opacity: 20, fade: CardFade.white), null, -2, WordStyle.fill, false),
      ('text-fit-top', CardStyle.plum, CardSize.story, 28, CardText.auto, top, -2, WordStyle.fill, false),
      ('word-glow', CardStyle.emerald, CardSize.story, 28, CardText.auto, null, 4, WordStyle.glow, false),
      ('word-colour', CardStyle.sand, CardSize.story, 28, CardText.auto, null, 4, WordStyle.colour, false),
      ('word-fill', CardStyle.night, CardSize.square, 28, CardText.auto, null, 4, WordStyle.fill, false),
      // The longest ayah at the largest sizes still fits: nothing is cut off.
      ('long-2-282-larger', CardStyle.teal, CardSize.story, -282, const CardText(ayahStep: 2, meaningStep: 2, layout: CardLayout.apart), null, -2, WordStyle.fill, false),
      ('long-2-282-wide-strong', CardStyle.dune, CardSize.wide, -282, const CardText(shadow: CardShadow.strong, ayahInk: CardInk.white, meaningInk: CardInk.white), null, -2, WordStyle.fill, false),
    ];
    for (final (name, style, size, ayah, text, fit, word, ws, urdu) in cases) {
      final key = GlobalKey();
      final long = ayah < 0;
      final v = long ? baqarah[-ayah - 1] : rad[ayah - 1];
      final tr = long ? baqarahEn[-ayah - 1] : (urdu ? radUr : radEn)[ayah - 1];
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.build(Brightness.dark),
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: ShareCard(
              info: repo.surah(long ? 2 : 13),
              verses: [v],
              translations: [tr],
              edition: repo.translationById(urdu ? 'ur.jalandhry' : 'en.sahih'),
              script: QuranScript.hafs,
              style: style,
              size: size,
              reciter: 'Mishary Alafasy',
              highlight: word,
              text: text,
              fit: fit,
              wordStyle: ws,
            ),
          ),
        ),
      ));
      await t.runAsync(() async {
        await precacheImage(const AssetImage('assets/images/logo.png'), key.currentContext!);
      });
      await t.pump();
      expect(t.takeException(), isNull, reason: '$name lays out without overflow');
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 3);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
    }
  });
}
