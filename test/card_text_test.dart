import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/ground.dart';
import 'package:oneverse/ui/widgets/card_text.dart';

/// The share card's text: where it stands, its inks, shadow, box and fade,
/// worked out from what a person set and what was measured on the background.
void main() {
  const emerald = [Color(0xFF0B5D47), Color(0xFF032A21)];
  const sand = [Color(0xFFF7EEDC), Color(0xFFE6D2AA)];
  const dark = Color(0xFF2A2116), white = Color(0xFFFFFFFF);

  group('Auto on the colour cards looks as before', () {
    test('a dark colour: white text, gold, the middle, no shadow, no box, no fade', () {
      final l = CardText.auto.resolve(ground: emerald, lightGround: false);
      expect(l.ink, white);
      expect(l.meaningInk, white);
      expect(l.accent, const Color(0xFFE9C46A));
      expect(l.place, CardPlace.middle);
      expect(l.layout, CardLayout.together);
      expect([...l.ayahShadows, ...l.meaningShadows, ...l.titleShadows], isEmpty);
      expect((l.ayahLines, l.meaningLines, l.box, l.fade), (null, null, null, null));
      expect((l.ayahScale, l.meaningScale), (1.0, 1.0));
      expect((l.headDark, l.footDark, l.frameDark), (false, false, false));
      expect(l.hardToRead, isFalse);
    });

    test('a light colour: the dark ink and its brown gold', () {
      final l = CardText.auto.resolve(ground: sand, lightGround: true);
      expect(l.ink, dark);
      expect(l.meaningInk, dark);
      expect(l.accent, const Color(0xFF8A5A12));
      expect(l.ayahShadows, isEmpty);
      expect((l.headDark, l.footDark, l.frameDark), (true, true, true));
    });

    test('Box Off, Opacity 100% and Gap 40% at first', () {
      expect((CardText.auto.box, CardText.auto.opacity, CardText.auto.gap), (0, 100, 40));
      expect((CardText.auto.shadow, CardText.auto.titleShadow, CardText.auto.fade), (CardShadow.auto, false, CardFade.auto));
    });
  });

  group('Auto on a measured video', () {
    const fit = CardFit(place: CardPlace.top, darkInk: false, shade: 0.48, darkHead: false, darkFoot: true);

    test('takes its place and ink, the shadow its measured veil gave, and the credits their own ink', () {
      final l = CardText.auto.resolve(ground: emerald, lightGround: false, fit: fit);
      expect(l.place, CardPlace.top);
      expect(l.darkInk, isFalse);
      // A veil of 0.48 as a shadow: a little stronger than Soft (0.38).
      expect(l.ayahShadows, hasLength(4));
      expect(l.ayahShadows.first.color.a, closeTo(0.55 * 0.48 / 0.4, 0.01));
      expect(l.ayahShadows.first.color.r, lessThan(0.1), reason: 'a dark shadow under light ink');
      expect(l.footDark, isTrue, reason: 'the foot of this video is bright');
      expect(l.headDark, isFalse);
    });

    test('no measured veil: no shadow, as before', () {
      final l = CardText.auto.resolve(ground: emerald, lightGround: false, fit: const CardFit(place: CardPlace.middle, darkInk: true, shade: 0));
      expect(l.ink, dark);
      expect(l.ayahShadows, isEmpty);
    });

    test('what is set by hand wins over the measured', () {
      final l = const CardText(place: CardPlace.bottom, ayahInk: CardInk.brown, shadow: CardShadow.soft).resolve(ground: emerald, lightGround: false, fit: fit);
      expect(l.place, CardPlace.bottom);
      expect(l.ink, CardInk.brown.ink);
      expect(l.darkInk, isTrue);
      expect(l.ayahShadows.first.color.a, closeTo(0.55, 0.001));
      expect(l.ayahShadows.first.color.r, 1, reason: 'a light shadow under dark ink');
      expect(l.meaningInk, white, reason: 'the meaning keeps its own Auto ink');
      expect(l.footDark, isTrue, reason: 'the bright foot takes the chosen dark ink');
      expect(l.headDark, isFalse, reason: 'the dark head of the video keeps a light ink');
    });

    test('an ink of the other kind on Auto gets a Strong shadow', () {
      final l = const CardText(ayahInk: CardInk.navy).resolve(ground: emerald, lightGround: false, fit: fit);
      expect(l.ayahShadows.first.color.a, closeTo(0.55 * 1.55, 0.01));
    });
  });

  group('Colour: the ayah and the meaning on their own', () {
    test('eight inks, four light and four dark', () {
      expect([for (final i in CardInk.swatches) i.label], ['White', 'Cream', 'Gold', 'Mint', 'Black', 'Brown', 'Green', 'Navy']);
      expect([for (final i in CardInk.swatches) i.light], [true, true, true, true, false, false, false, false]);
    });

    test('each takes its own colour', () {
      final l = const CardText(ayahInk: CardInk.gold, meaningInk: CardInk.mint).resolve(ground: emerald, lightGround: false);
      expect((l.ink, l.meaningInk), (CardInk.gold.ink, CardInk.mint.ink));
      expect(l.accent, CardInk.gold.accent);
    });

    test('every ink on every colour gets the shadow it needs on Auto', () {
      const grounds = [
        emerald, sand,
        [Color(0xFF1B2A4A), Color(0xFF070B1A)],
        [Color(0xFFF6E6BF), Color(0xFFD9B06A)],
        [Color(0xFF4A2346), Color(0xFF1A0C19)],
        [Color(0xFFFFFCF4), Color(0xFFEDE3CC)],
      ];
      for (final g in grounds) {
        final light = g.first.computeLuminance() > 0.5;
        for (final i in CardInk.values) {
          final l = CardText(ayahInk: i).resolve(ground: g, lightGround: light);
          final reads = g.every((c) => contrast(l.ink, c) >= 4.5);
          expect(l.ayahShadows.isEmpty, reads, reason: '${i.label} on $g: a shadow only where it is needed');
          for (final c in g) {
            // The name and the credits have no shadow: they keep an ink that reads.
            expect(contrast(l.headInk, c), greaterThanOrEqualTo(4.5), reason: 'name in ${i.label} on $c');
            expect(contrast(l.footInk, c), greaterThanOrEqualTo(4.5), reason: 'credits in ${i.label} on $c');
          }
        }
      }
    });

    test('a colour that cannot be read is said', () {
      expect(const CardText(ayahInk: CardInk.navy).resolve(ground: emerald, lightGround: false).hardToRead, isTrue);
      expect(const CardText(meaningInk: CardInk.cream).resolve(ground: sand, lightGround: true).hardToRead, isTrue);
      expect(const CardText(ayahInk: CardInk.cream).resolve(ground: emerald, lightGround: false).hardToRead, isFalse);
    });

    test('on a busy video Auto with its shadow is not warned about; a chosen ink or no shadow is', () {
      const fit = CardFit(place: CardPlace.middle, darkInk: false, shade: 0.5);
      // Lit windows under the meaning: white is hard on the brightest dots.
      final busy = CardGrounds(ayah: GroundArea.flat(const Color(0xFF2A2040)), meaning: GroundArea.flat(const Color(0xFFF0D890)));
      CardLook at(CardText t) => t.resolve(ground: const [Color(0xFF120608)], lightGround: false, fit: fit, grounds: busy);
      expect(at(CardText.auto).hardToRead, isFalse);
      expect(at(const CardText(shadow: CardShadow.none)).hardToRead, isTrue);
      expect(at(const CardText(meaningInk: CardInk.cream)).hardToRead, isTrue);
      expect(at(const CardText(ayahInk: CardInk.white)).hardToRead, isFalse, reason: 'white reads on the dark sky');
    });
  });

  group('Shadow', () {
    test('None, Soft, Strong: the letters, never a blob', () {
      List<Shadow> of(CardShadow s) => CardText(shadow: s).resolve(ground: emerald, lightGround: false).ayahShadows;
      expect(of(CardShadow.none), isEmpty);
      expect([for (final s in of(CardShadow.soft)) s.color.a], [for (final a in [0.55, 0.5, 0.42, 0.34]) closeTo(a, 0.003)]);
      expect([for (final s in of(CardShadow.strong)) s.color.a], [for (final a in [0.85, 0.78, 0.65, 0.53]) closeTo(a, 0.006)]);
      expect([for (final s in of(CardShadow.soft)) s.offset.dy], [0, 1, 0, 0]);
    });

    test('Lines: a band behind each line instead, and none behind a box', () {
      final l = const CardText(shadow: CardShadow.lines).resolve(ground: emerald, lightGround: false);
      expect([...l.ayahShadows, ...l.meaningShadows], isEmpty);
      expect(l.ayahLines, const Color(0xFF100818).withValues(alpha: 0.34));
      expect(l.meaningLines, isNotNull);
      expect(l.titleLines, isNull, reason: 'the surah name only with its switch');
      expect(const CardText(shadow: CardShadow.lines, box: 30).resolve(ground: emerald, lightGround: false).meaningLines, isNull);
    });

    test('the surah name has it only with its switch, on Auto at least Soft', () {
      expect(const CardText(shadow: CardShadow.strong).resolve(ground: emerald, lightGround: false).titleShadows, isEmpty);
      final on = const CardText(titleShadow: true).resolve(ground: emerald, lightGround: false);
      expect(on.ayahShadows, isEmpty);
      expect(on.titleShadows.first.color.a, closeTo(0.55, 0.003));
      expect(const CardText(titleShadow: true, shadow: CardShadow.lines).resolve(ground: emerald, lightGround: false).titleLines, isNotNull);
      expect(const CardText(titleShadow: true, shadow: CardShadow.none).resolve(ground: emerald, lightGround: false).titleShadows, isEmpty);
    });
  });

  group('Box', () {
    test('Off to Solid behind the meaning; Auto is the opposite of its ink', () {
      expect(CardText.auto.resolve(ground: emerald, lightGround: false).box, isNull);
      final on = const CardText(box: 45).resolve(ground: emerald, lightGround: false);
      expect(on.box, const Color(0xFF0A120F).withValues(alpha: 0.45), reason: 'white meaning, a dark box');
      expect(const CardText(box: 100).resolve(ground: sand, lightGround: true).box, const Color(0xFFFFFAF2), reason: 'dark meaning, a light box');
    });

    test('a box of a chosen colour turns the meaning to the ink that reads on it', () {
      final l = const CardText(box: 90, boxInk: CardInk.cream).resolve(ground: emerald, lightGround: false);
      expect(l.meaningInk, dark);
      expect(l.ink, white, reason: 'the ayah is not in the box');
      expect(l.meaningShadows, isEmpty, reason: 'no shadow in a box');
      expect(const CardText(box: 20, boxInk: CardInk.cream).resolve(ground: emerald, lightGround: false).meaningInk, white, reason: 'a faint box does not');
    });

    test('a meaning that cannot be read on its box is said', () {
      expect(const CardText(box: 80, boxInk: CardInk.cream, meaningInk: CardInk.white).resolve(ground: emerald, lightGround: false).hardToRead, isTrue);
    });
  });

  group('Backdrop', () {
    test('100% is no fade; 0% only the fade', () {
      expect(CardText.auto.resolve(ground: emerald, lightGround: false).fade, isNull);
      expect(const CardText(opacity: 0, fade: CardFade.white).resolve(ground: emerald, lightGround: false).fade, white);
      expect(const CardText(opacity: 30, fade: CardFade.black).resolve(ground: sand, lightGround: true).fade, Colors.black.withValues(alpha: 0.7));
    });

    test('Auto fades to what helps the ink: black under light ink, white under dark', () {
      expect(const CardText(opacity: 50).resolve(ground: emerald, lightGround: false).fade, Colors.black.withValues(alpha: 0.5));
      expect(const CardText(opacity: 50).resolve(ground: sand, lightGround: true).fade, white.withValues(alpha: 0.5));
      expect(const CardText(opacity: 50, ayahInk: CardInk.navy).resolve(ground: emerald, lightGround: false).fade, white.withValues(alpha: 0.5));
    });

    test('the ink on Auto follows the fade: dark on White, white on Black', () {
      final w = const CardText(opacity: 20, fade: CardFade.white).resolve(ground: emerald, lightGround: false);
      expect((w.ink, w.meaningInk, w.frameDark), (dark, dark, true));
      expect((w.headDark, w.footDark), (true, true));
      final b = const CardText(opacity: 30, fade: CardFade.black).resolve(ground: sand, lightGround: true);
      expect((b.ink, b.meaningInk, b.frameDark), (white, white, false));
      // A little fade changes nothing.
      expect(const CardText(opacity: 90, fade: CardFade.white).resolve(ground: emerald, lightGround: false).ink, white);
    });

    test('on a video, what the phone measured under the fade', () {
      const fit = CardFit(place: CardPlace.middle, darkInk: false, shade: 0.3);
      final faded = CardGrounds(ayah: GroundArea.flat(const Color(0xFFEEEEEE)), meaning: GroundArea.flat(const Color(0xFFEEEEEE)));
      final l = const CardText(opacity: 40, fade: CardFade.white).resolve(ground: const [Color(0xFF120608)], lightGround: false, fit: fit, grounds: faded);
      expect((l.ink, l.meaningInk), (dark, dark));
      // Not measured yet: the fade decides once it is more than half.
      expect(const CardText(opacity: 40, fade: CardFade.white).resolve(ground: const [Color(0xFF120608)], lightGround: false, fit: fit).ink, dark);
      expect(const CardText(opacity: 60, fade: CardFade.white).resolve(ground: const [Color(0xFF120608)], lightGround: false, fit: fit).ink, white);
    });
  });

  group('Place: Apart opens from the middle', () {
    test('the gap from 10% to Full, 40% at first', () {
      expect(CardText.auto.copyWith(gap: 0).gap, 10);
      expect(CardText.auto.copyWith(gap: 300).gap, 100);
      expect(const CardText(layout: CardLayout.apart).resolve(ground: emerald, lightGround: false).gap, 0.4);
    });

    test('on a video the meaning takes the ink of the ground under it', () {
      const fit = CardFit(place: CardPlace.top, darkInk: true, shade: 0);
      final g = CardGrounds(ayah: GroundArea.flat(const Color(0xFFF2D6DA)), meaning: GroundArea.flat(const Color(0xFF3A2A40)));
      final apart = const CardText(layout: CardLayout.apart).resolve(ground: const [Color(0xFF120608)], lightGround: false, fit: fit, grounds: g);
      expect((apart.ink, apart.meaningInk), (dark, white));
      // Together the passage keeps the ink the panel measured for all of it.
      final together = CardText.auto.resolve(ground: const [Color(0xFF120608)], lightGround: false, fit: fit, grounds: g);
      expect((together.ink, together.meaningInk), (dark, dark));
    });
  });

  test('a video fit reads from its json, and a broken one is ignored', () {
    final f = CardFit.fromJson({'place': 'bottom', 'ink': 'dark', 'shade': 0.12, 'head': 'light', 'foot': 'dark'})!;
    expect((f.place, f.darkInk, f.shade, f.darkHead, f.darkFoot), (CardPlace.bottom, true, 0.12, false, true));
    expect(CardFit.fromJson({'place': 'side', 'ink': 'dark'}), isNull);
    expect(CardFit.fromJson({'place': 'top', 'ink': 'grey'}), isNull);
    expect(CardFit.fromJson('top'), isNull);
    expect(CardFit.fromJson({'place': 'top', 'ink': 'light'})!.shade, 0);
  });

  test('sizes step two down and two up, and All to Auto clears every choice', () {
    var t = CardText.auto.copyWith(ayahStep: 5, meaningStep: -9, place: CardPlace.top, box: 60, opacity: 30, titleShadow: true);
    expect((t.ayahStep, t.meaningStep), (2, -2));
    expect(stepScale(t.ayahStep), greaterThan(1));
    expect(stepScale(t.meaningStep), lessThan(1));
    expect(t.isAuto, isFalse);
    t = CardText.auto;
    expect(t.isAuto, isTrue);
    expect([for (final s in textSteps) stepLabel(s)], ['Smaller', 'Small', 'Auto', 'Large', 'Larger']);
  });

  test('needOn gives none where the ink reads already', () {
    expect(needOn(Colors.white, emerald, const Color(0xFF120608)), 0);
    expect(needOn(Colors.white, sand, const Color(0xFF120608)), greaterThan(0.3));
  });

  group('the phone measures a video as the panel does', () {
    // A picture dark above and bright below, eight times.
    final map = GroundMap([
      for (var i = 0; i < 8; i++)
        Uint8List.fromList([
          for (var y = 0; y < GroundMap.height; y++)
            for (var x = 0; x < GroundMap.width; x++) ...(y < GroundMap.height / 2 ? [20, 24, 40, 255] : [236, 230, 214, 255]),
        ]),
    ]);

    test('light ink above, dark below, and the veil each needs', () {
      final top = map.area(16 / 9, 0.1, 0.3), foot = map.area(16 / 9, 0.7, 0.9);
      expect((top.darkInk, foot.darkInk), (false, true));
      expect(top.shade(GroundArea.measureLight), 0);
      expect(top.shade(GroundArea.measureDark), greaterThan(0.4));
      expect(foot.contrastOf(GroundArea.measureDark), greaterThan(10));
    });

    test('a fade lies over it: white makes the top take dark ink too', () {
      expect(map.area(16 / 9, 0.1, 0.3, fade: white, alpha: 0.85).darkInk, isTrue);
      expect(map.area(16 / 9, 0.7, 0.9, fade: Colors.black, alpha: 0.85).darkInk, isFalse);
    });

    test('a wide card is cut from the middle of the video', () {
      // The middle third of the picture: its top half dark, its foot bright.
      expect(map.area(9 / 16, 0, 0.4).darkInk, isFalse);
      expect(map.area(9 / 16, 0.6, 1).darkInk, isTrue);
    });

    test('raw RGBA from ffmpeg: as many whole pictures as there are', () {
      const one = GroundMap.width * GroundMap.height * 4;
      expect(GroundMap.fromRgba(Uint8List(one * 3 + 10))!.pictures, hasLength(3));
      expect(GroundMap.fromRgba(Uint8List(one - 1)), isNull);
    });
  });
}
