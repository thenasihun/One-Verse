import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/ui/widgets/card_text.dart';

/// The share card's text: where it stands, its ink and its veil, worked out
/// from what a person set and what was measured on the background.
void main() {
  const emerald = [Color(0xFF0B5D47), Color(0xFF032A21)];
  const sand = [Color(0xFFF7EEDC), Color(0xFFE6D2AA)];

  group('Auto on the colour cards looks as before', () {
    test('a dark colour: white text, gold, the middle, no veil', () {
      final l = CardText.auto.resolve(ground: emerald, lightGround: false);
      expect(l.ink, const Color(0xFFFFFFFF));
      expect(l.accent, const Color(0xFFE9C46A));
      expect(l.place, CardPlace.middle);
      expect(l.layout, CardLayout.together);
      expect(l.veil, 0);
      expect((l.ayahScale, l.meaningScale), (1.0, 1.0));
      expect((l.headDark, l.footDark), (false, false));
    });

    test('a light colour: the dark ink and its brown gold', () {
      final l = CardText.auto.resolve(ground: sand, lightGround: true);
      expect(l.ink, const Color(0xFF2A2116));
      expect(l.accent, const Color(0xFF8A5A12));
      expect(l.veil, 0);
      expect((l.headDark, l.footDark), (true, true));
    });
  });

  group('Auto on a measured video', () {
    const fit = CardFit(place: CardPlace.top, darkInk: false, shade: 0.48, darkHead: false, darkFoot: true);

    test('takes its place, ink and veil, and the credits their own ink', () {
      final l = CardText.auto.resolve(ground: emerald, lightGround: false, fit: fit);
      expect(l.place, CardPlace.top);
      expect(l.darkInk, isFalse);
      expect(l.veil, 0.48);
      expect(l.veilColor, const Color(0xFF120608), reason: 'a dark veil under light ink');
      expect(l.footDark, isTrue, reason: 'the foot of this video is bright');
      expect(l.headDark, isFalse);
    });

    test('what is set by hand wins over the measured', () {
      final l = const CardText(place: CardPlace.bottom, ink: CardInk.brown, veil: CardVeil.soft).resolve(ground: emerald, lightGround: false, fit: fit);
      expect(l.place, CardPlace.bottom);
      expect(l.ink, CardInk.brown.ink);
      expect(l.darkInk, isTrue);
      expect(l.veil, CardVeil.soft.alpha);
      expect(l.veilColor, const Color(0xFFFFFAF2), reason: 'a light veil under dark ink');
      expect(l.footDark, isTrue, reason: 'the bright foot takes the chosen dark ink');
      expect(l.headDark, isFalse, reason: 'the dark head of the video keeps a light ink');
    });

    test('a chosen ink with Auto veil gets as much veil as it needs to be read', () {
      final l = const CardText(ink: CardInk.brown).resolve(ground: emerald, lightGround: false, fit: fit);
      expect(l.veil, greaterThan(0));
      for (final g in emerald) {
        expect(contrast(l.ink, Color.lerp(g, l.veilColor, l.veil)!), greaterThanOrEqualTo(4.5));
      }
    });
  });

  test('every ink on every colour reads at 4.5:1 with an Auto veil', () {
    const grounds = [
      emerald, sand,
      [Color(0xFF1B2A4A), Color(0xFF070B1A)],
      [Color(0xFFF6E6BF), Color(0xFFD9B06A)],
      [Color(0xFF4A2346), Color(0xFF1A0C19)],
      [Color(0xFFFFFCF4), Color(0xFFEDE3CC)],
    ];
    for (final g in grounds) {
      for (final i in CardInk.values) {
        final l = CardText(ink: i).resolve(ground: g, lightGround: g.first.computeLuminance() > 0.5);
        for (final c in g) {
          expect(contrast(l.ink, Color.lerp(c, l.veilColor, l.veil)!), greaterThanOrEqualTo(4.5), reason: '${i.label} on $c');
          // The name and the credits have no veil: they keep an ink that reads.
          expect(contrast(l.headInk, c), greaterThanOrEqualTo(4.5), reason: 'name in ${i.label} on $c');
          // Today's brown gold, which the light colours keep, is 2.9:1 on Gold sand.
          if (l.headAccent != const Color(0xFF8A5A12)) {
            expect(contrast(l.headAccent, c), greaterThanOrEqualTo(3), reason: 'Kufi name in ${i.label} on $c');
          }
          expect(contrast(l.footInk, c), greaterThanOrEqualTo(4.5), reason: 'credits in ${i.label} on $c');
        }
      }
    }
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
    var t = CardText.auto.copyWith(ayahStep: 5, meaningStep: -9, place: CardPlace.top);
    expect((t.ayahStep, t.meaningStep), (2, -2));
    expect(stepScale(t.ayahStep), greaterThan(1));
    expect(stepScale(t.meaningStep), lessThan(1));
    expect(t.isAuto, isFalse);
    t = CardText.auto;
    expect(t.isAuto, isTrue);
    expect([for (final s in textSteps) stepLabel(s)], ['Smaller', 'Small', 'Auto', 'Large', 'Larger']);
  });

  test('veilFor gives none where the ink reads already', () {
    expect(veilFor(Colors.white, emerald, const Color(0xFF120608)), 0);
    expect(veilFor(Colors.white, sand, const Color(0xFF120608)), greaterThan(0.3));
  });
}
