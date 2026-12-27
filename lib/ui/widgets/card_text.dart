import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Where the ayah and its meaning stand on a share card, between the surah's
/// name and the credits.
enum CardPlace {
  auto('Auto'),
  top('Top'),
  middle('Middle'),
  bottom('Bottom');

  final String label;
  const CardPlace(this.label);
}

/// The ayah and its meaning together (as before), or apart: the ayah above
/// and the meaning near the foot.
enum CardLayout {
  together('Together'),
  apart('Apart');

  final String label;
  const CardLayout(this.label);
}

/// The text's colour. Auto follows the ground: light on dark, dark on light.
enum CardInk {
  auto('Auto', null, null),
  light('Light', null, null),
  dark('Dark', null, null),
  white('White', Color(0xFFFFFFFF), Color(0xFFE9C46A)),
  cream('Cream', Color(0xFFF6EBD2), Color(0xFFE9C46A)),
  gold('Gold', Color(0xFFE9C46A), Color(0xFFF6EBD2)),
  brown('Brown', Color(0xFF3A2612), Color(0xFF8A5A12)),
  green('Green', Color(0xFF0B3D2E), Color(0xFF8A5A12));

  final String label;

  /// The text, and the surah's name, the line and the ayah number with it.
  final Color? ink, accent;
  const CardInk(this.label, this.ink, this.accent);

  /// The inks that come as a swatch.
  static const swatches = [white, cream, gold, brown, green];
}

/// A soft veil behind the text only, never over the whole card.
enum CardVeil {
  auto('Auto', null),
  none('None', 0),
  soft('Soft', 0.38),
  strong('Strong', 0.62);

  final String label;
  final double? alpha;
  const CardVeil(this.label, this.alpha);
}

/// How the word being recited stands out in a video.
enum WordStyle {
  fill('Fill'),
  colour('Colour'),
  glow('Glow');

  final String label;
  const WordStyle(this.label);
}

/// The text sizes a person can step through: two smaller, two larger.
const textSteps = [-2, -1, 0, 1, 2];
String stepLabel(int step) => switch (step) { -2 => 'Smaller', -1 => 'Small', 0 => 'Auto', 1 => 'Large', _ => 'Larger' };
double stepScale(int step) => switch (step) { -2 => 0.8, -1 => 0.9, 0 => 1.0, 1 => 1.12, _ => 1.25 };

/// What was measured on a background for one card size: where the text fits
/// best, in light or dark ink, and how much veil it needs there. The surah's
/// name ([darkHead]) and the credits ([darkFoot]) have their own ink, since a
/// sky can be dark above and bright below.
class CardFit {
  final CardPlace place;
  final bool darkInk;
  final double shade;
  final bool? darkHead, darkFoot;
  const CardFit({required this.place, required this.darkInk, required this.shade, this.darkHead, this.darkFoot});

  /// From one size's entry of a video's `fit`: {place, ink, shade, head, foot}.
  /// Null when it does not read as one.
  static CardFit? fromJson(Object? j) {
    if (j is! Map) return null;
    final place = switch (j['place']) { 'top' => CardPlace.top, 'middle' => CardPlace.middle, 'bottom' => CardPlace.bottom, _ => null };
    final ink = j['ink'];
    if (place == null || (ink != 'light' && ink != 'dark')) return null;
    final shade = j['shade'];
    bool? dark(Object? v) => v == 'dark' ? true : v == 'light' ? false : null;
    return CardFit(
      place: place,
      darkInk: ink == 'dark',
      shade: shade is num ? shade.toDouble().clamp(0.0, 1.0) : 0,
      darkHead: dark(j['head']),
      darkFoot: dark(j['foot']),
    );
  }
}

/// What a person set for the card's text. Each choice left on Auto follows
/// the background; one set by hand wins over Auto, also after another
/// background is picked.
@immutable
class CardText {
  final CardPlace place;
  final CardLayout layout;
  final int ayahStep, meaningStep;
  final CardInk ink;
  final CardVeil veil;
  const CardText({
    this.place = CardPlace.auto,
    this.layout = CardLayout.together,
    this.ayahStep = 0,
    this.meaningStep = 0,
    this.ink = CardInk.auto,
    this.veil = CardVeil.auto,
  });

  static const auto = CardText();
  bool get isAuto => this == auto;

  CardText copyWith({CardPlace? place, CardLayout? layout, int? ayahStep, int? meaningStep, CardInk? ink, CardVeil? veil}) => CardText(
        place: place ?? this.place,
        layout: layout ?? this.layout,
        ayahStep: (ayahStep ?? this.ayahStep).clamp(-2, 2),
        meaningStep: (meaningStep ?? this.meaningStep).clamp(-2, 2),
        ink: ink ?? this.ink,
        veil: veil ?? this.veil,
      );

  @override
  bool operator ==(Object other) =>
      other is CardText &&
      other.place == place &&
      other.layout == layout &&
      other.ayahStep == ayahStep &&
      other.meaningStep == meaningStep &&
      other.ink == ink &&
      other.veil == veil;

  @override
  int get hashCode => Object.hash(place, layout, ayahStep, meaningStep, ink, veil);

  /// The card's look on a ground of [ground] (the colours behind the text,
  /// lightest to darkest does not matter), with what was measured on it
  /// ([fit]) when it is a video.
  CardLook resolve({required List<Color> ground, required bool lightGround, CardFit? fit}) {
    // Light or dark ink: by hand, else as measured, else by the ground.
    final darkInk = switch (ink) {
      CardInk.light || CardInk.white || CardInk.cream || CardInk.gold => false,
      CardInk.dark || CardInk.brown || CardInk.green => true,
      CardInk.auto => fit?.darkInk ?? lightGround,
    };
    final (tx, acc) = ink.ink != null ? (ink.ink!, ink.accent!) : _natural(darkInk);
    // The surah's name and the credits take the text's ink where it reads
    // there without a veil; else the ink that does (as measured on a video).
    (Color, Color) part(bool? measuredDark, double need) {
      if (fit != null) {
        final d = measuredDark ?? fit.darkInk;
        return d == darkInk ? (tx, acc) : _natural(d);
      }
      if (ink == CardInk.auto) return (tx, acc);
      final reads = ground.every((g) => contrast(tx, g) >= 4.5 && contrast(acc, g) >= need);
      return reads ? (tx, acc) : _natural(lightGround);
    }

    final head = part(fit?.darkHead, 3), foot = part(fit?.darkFoot, 3);
    bool dark(Color c) => c.computeLuminance() < 0.4;
    final veilColor = darkInk ? const Color(0xFFFFFAF2) : const Color(0xFF120608);
    // Auto: what was measured (a little more for an ink other than white or
    // the dark one it was measured for, and a strong veil for an ink of the
    // other kind); on a colour, what this ink needs to be read there (none
    // for the inks the colours were made for).
    final double a;
    if (veil.alpha != null) {
      a = veil.alpha!;
    } else if (fit == null) {
      a = veilFor(tx, ground, veilColor);
    } else if (darkInk != fit.darkInk) {
      a = CardVeil.strong.alpha!;
    } else {
      a = (fit.shade + (ink == CardInk.auto || ink == CardInk.light || ink == CardInk.dark || ink == CardInk.white ? 0 : 0.12)).clamp(0.0, 0.9);
    }
    return CardLook(
      place: place != CardPlace.auto ? place : fit?.place ?? CardPlace.middle,
      layout: layout,
      ink: tx,
      accent: acc,
      headInk: head.$1,
      headAccent: head.$2,
      footInk: foot.$1,
      darkInk: darkInk,
      headDark: dark(head.$1),
      footDark: dark(foot.$1),
      veil: a,
      veilColor: veilColor,
      ayahScale: stepScale(ayahStep),
      meaningScale: stepScale(meaningStep),
    );
  }

  static const _lightInk = Color(0xFFFFFFFF), _lightAccent = Color(0xFFE9C46A);
  static const _darkInk = Color(0xFF2A2116), _darkAccent = Color(0xFF8A5A12);
  static (Color, Color) _natural(bool dark) => dark ? (_darkInk, _darkAccent) : (_lightInk, _lightAccent);
}

/// The card's text, worked out: nothing in it is Auto.
@immutable
class CardLook {
  final CardPlace place;
  final CardLayout layout;
  final Color ink, accent, headInk, headAccent, footInk;
  final bool darkInk;

  /// The surah's name and the credits are in a dark ink.
  final bool headDark, footDark;
  final double veil;
  final Color veilColor;
  final double ayahScale, meaningScale;
  const CardLook({
    required this.place,
    required this.layout,
    required this.ink,
    required this.accent,
    required this.headInk,
    required this.headAccent,
    required this.footInk,
    required this.darkInk,
    required this.headDark,
    required this.footDark,
    required this.veil,
    required this.veilColor,
    required this.ayahScale,
    required this.meaningScale,
  });

  /// Where the passage sits in the space between the name and the credits.
  Alignment get align => switch (place) { CardPlace.top => Alignment.topCenter, CardPlace.bottom => Alignment.bottomCenter, _ => Alignment.center };
}

/// WCAG contrast of two colours, 1 to 21.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// The least veil of [veil] that gives [ink] 4.5:1 on every colour of
/// [ground], in steps of 0.02; 0 when it reads already.
double veilFor(Color ink, List<Color> ground, Color veil) {
  bool ok(double a) => ground.every((g) => contrast(ink, Color.lerp(g, veil, a)!) >= 4.5);
  if (ok(0)) return 0;
  for (var i = 1; i <= 45; i++) {
    if (ok(i * 0.02)) return i * 0.02;
  }
  return 0.9;
}
