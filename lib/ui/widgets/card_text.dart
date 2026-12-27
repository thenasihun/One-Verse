import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/ground.dart';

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

/// The ayah and its meaning together (as before), or apart: they open out
/// from the middle of the card, as far as [CardText.gap] says.
enum CardLayout {
  together('Together'),
  apart('Apart');

  final String label;
  const CardLayout(this.label);
}

/// A colour for the ayah, the meaning or the box. Auto follows the ground:
/// light on dark, dark on light. Then four light inks and four dark.
enum CardInk {
  auto('Auto', null, null),
  white('White', Color(0xFFFFFFFF), Color(0xFFE9C46A)),
  cream('Cream', Color(0xFFF6EBD2), Color(0xFFE9C46A)),
  gold('Gold', Color(0xFFE9C46A), Color(0xFFF6EBD2)),
  mint('Mint', Color(0xFFBFE8D4), Color(0xFFE9C46A)),
  black('Black', Color(0xFF0A120F), Color(0xFF8A5A12)),
  brown('Brown', Color(0xFF4A2C14), Color(0xFF8A5A12)),
  green('Green', Color(0xFF0B3D2E), Color(0xFF8A5A12)),
  navy('Navy', Color(0xFF16264A), Color(0xFF8A5A12));

  final String label;

  /// The colour, and for the ayah the surah's name, its diamonds and the ayah
  /// number with it.
  final Color? ink, accent;
  const CardInk(this.label, this.ink, this.accent);

  /// One of the four light inks, which go on a dark ground.
  bool get light => ink != null && ink!.computeLuminance() > 0.3;

  /// The inks that come as a swatch: the light ones, then the dark.
  static const swatches = [white, cream, gold, mint, black, brown, green, navy];
}

/// The letters' own shadow, or a soft band behind each line. Auto gives as
/// much as the ink needs to be read on its ground.
enum CardShadow {
  auto('Auto', null),
  none('None', 0),
  soft('Soft', 1),
  strong('Strong', 1.55),
  lines('Lines', 0);

  final String label;

  /// How strong the letters' shadow is; null for Auto.
  final double? strength;
  const CardShadow(this.label, this.strength);
}

/// What the background fades to as its opacity goes down. Auto: the one that
/// helps the ayah's ink.
enum CardFade {
  auto('Auto'),
  white('White'),
  black('Black');

  final String label;
  const CardFade(this.label);
}

/// How the word being recited stands out in a video.
enum WordStyle {
  fill('Fill'),
  colour('Colour'),
  glow('Glow');

  final String label;
  const WordStyle(this.label);
}

/// The parts of a card whose ground is measured on a video.
enum CardPart { ayah, meaning }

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

/// What the phone measured on a video under each part of the card, with the
/// card's fade in it: the ayah and the meaning where they stand now, the
/// surah's name and the credits.
@immutable
class CardGrounds {
  final GroundArea? ayah, meaning, head, foot;
  const CardGrounds({this.ayah, this.meaning, this.head, this.foot});
}

/// What a person set for the card's text and its background. Each choice left
/// on Auto follows the background; one set by hand wins over Auto, also after
/// another background is picked.
@immutable
class CardText {
  final CardPlace place;
  final CardLayout layout;

  /// Apart: how far the ayah and the meaning open out from the middle, 10 to
  /// 100 (Full: the ayah at the top, the meaning at the foot).
  final int gap;
  final int ayahStep, meaningStep;
  final CardInk ayahInk, meaningInk;
  final CardShadow shadow;

  /// The surah's name has the shadow too.
  final bool titleShadow;

  /// The box behind the meaning: 0 (Off) to 100 (Solid), and its colour.
  final int box;
  final CardInk boxInk;

  /// How much of the video or the colour shows: 100 all of it, 0 none, only
  /// what it fades to.
  final int opacity;
  final CardFade fade;
  const CardText({
    this.place = CardPlace.auto,
    this.layout = CardLayout.together,
    this.gap = 40,
    this.ayahStep = 0,
    this.meaningStep = 0,
    this.ayahInk = CardInk.auto,
    this.meaningInk = CardInk.auto,
    this.shadow = CardShadow.auto,
    this.titleShadow = false,
    this.box = 0,
    this.boxInk = CardInk.auto,
    this.opacity = 100,
    this.fade = CardFade.auto,
  });

  static const auto = CardText();
  bool get isAuto => this == auto;

  CardText copyWith({
    CardPlace? place,
    CardLayout? layout,
    int? gap,
    int? ayahStep,
    int? meaningStep,
    CardInk? ayahInk,
    CardInk? meaningInk,
    CardShadow? shadow,
    bool? titleShadow,
    int? box,
    CardInk? boxInk,
    int? opacity,
    CardFade? fade,
  }) =>
      CardText(
        place: place ?? this.place,
        layout: layout ?? this.layout,
        gap: (gap ?? this.gap).clamp(10, 100),
        ayahStep: (ayahStep ?? this.ayahStep).clamp(-2, 2),
        meaningStep: (meaningStep ?? this.meaningStep).clamp(-2, 2),
        ayahInk: ayahInk ?? this.ayahInk,
        meaningInk: meaningInk ?? this.meaningInk,
        shadow: shadow ?? this.shadow,
        titleShadow: titleShadow ?? this.titleShadow,
        box: (box ?? this.box).clamp(0, 100),
        boxInk: boxInk ?? this.boxInk,
        opacity: (opacity ?? this.opacity).clamp(0, 100),
        fade: fade ?? this.fade,
      );

  @override
  bool operator ==(Object other) =>
      other is CardText &&
      other.place == place &&
      other.layout == layout &&
      other.gap == gap &&
      other.ayahStep == ayahStep &&
      other.meaningStep == meaningStep &&
      other.ayahInk == ayahInk &&
      other.meaningInk == meaningInk &&
      other.shadow == shadow &&
      other.titleShadow == titleShadow &&
      other.box == box &&
      other.boxInk == boxInk &&
      other.opacity == opacity &&
      other.fade == fade;

  @override
  int get hashCode => Object.hash(place, layout, gap, ayahStep, meaningStep, ayahInk, meaningInk, shadow, titleShadow, box, boxInk, opacity, fade);

  static const white = Color(0xFFFFFFFF), black = Color(0xFF000000);

  /// How much of the fade lies over the background, 0 to 1.
  double get fadeAlpha => (100 - opacity) / 100;

  /// What the background fades to: as chosen, or for Auto the one that helps
  /// the ayah's ink, black under a light ink and white under a dark one.
  /// [naturalDark]: the ground takes a dark ink.
  Color fadeColour({required bool naturalDark}) => switch (fade) {
        CardFade.white => white,
        CardFade.black => black,
        CardFade.auto => (ayahInk.ink != null ? !ayahInk.light : naturalDark) ? white : black,
      };

  /// The card's look on a ground of [ground] (the colours behind the text),
  /// with what was measured on it ([fit]) when it is a video, and what the
  /// phone measured under each part of the card ([grounds]).
  CardLook resolve({required List<Color> ground, required bool lightGround, CardFit? fit, CardGrounds? grounds}) {
    final fadeA = fadeAlpha;
    final fadeC = fadeColour(naturalDark: fit?.darkInk ?? lightGround);
    // The colours behind the text, faded: on a colour (or a video without a
    // fit, under its shade) they are the same everywhere.
    final flat = [for (final g in ground) fadeA == 0 ? g : Color.lerp(g, fadeC, fadeA)!];
    final darkOnFlat = fadeA == 0 ? lightGround : _darkReads(flat);
    // On a measured video: what the phone measured there, else, with most of
    // it faded, the fade's own ink.
    bool darkOn(GroundArea? area, bool measured) => area?.darkInk ?? (fadeA >= 0.5 ? fadeC == white : measured);

    // The ayah: as set, else as measured (the passage as the panel measured
    // it, or under the fade what the phone measured), else by the ground.
    final ayahAuto = fit == null ? darkOnFlat : fadeA == 0 ? fit.darkInk : darkOn(grounds?.ayah, fit.darkInk);
    final darkInk = ayahInk.ink != null ? !ayahInk.light : ayahAuto;
    final (tx, acc) = ayahInk.ink != null ? (ayahInk.ink!, ayahInk.accent!) : _natural(darkInk);

    // The meaning: on its own ground when it stands apart or the video is
    // faded, else in the passage with the ayah. A box set to a colour makes it
    // the opposite of the box.
    final bool meaningAuto;
    if (box >= 25 && boxInk.ink != null) {
      meaningAuto = boxInk.light;
    } else if (fit != null && (layout == CardLayout.apart || fadeA > 0)) {
      meaningAuto = grounds?.meaning?.darkInk ?? ayahAuto;
    } else {
      meaningAuto = ayahAuto;
    }
    final meaningDark = meaningInk.ink != null ? !meaningInk.light : meaningAuto;
    final mx = meaningInk.ink ?? _natural(meaningDark).$1;
    final boxColour = box == 0 ? null : (boxInk.ink ?? (meaningDark ? _paper : _night)).withValues(alpha: box / 100);

    // The surah's name and the credits take the ayah's ink where it reads
    // there without help; else the ink that does (as measured on a video).
    (Color, Color) part(bool? measuredDark, GroundArea? area) {
      if (fit != null) {
        final d = fadeA == 0 ? measuredDark ?? fit.darkInk : darkOn(area, measuredDark ?? fit.darkInk);
        return d == darkInk ? (tx, acc) : _natural(d);
      }
      if (ayahInk == CardInk.auto) return (tx, acc);
      final reads = flat.every((g) => contrast(tx, g) >= 4.5 && contrast(acc, g) >= 3);
      return reads ? (tx, acc) : _natural(darkOnFlat);
    }

    final head = part(fit?.darkHead, grounds?.head), foot = part(fit?.darkFoot, grounds?.foot);
    bool dark(Color c) => c.computeLuminance() < 0.4;
    // The frame over the background: the light styles' brown gold where the
    // ground is light.
    final frameDark = fadeA == 0 ? lightGround : fit == null ? darkOnFlat : darkOn(grounds?.ayah, fit.darkInk);

    // How much help each ink needs: what the panel measured (more for an ink
    // it was not measured for), what the phone measured under it, or what the
    // colours give. As a veil once was: Soft's 0.38 is a soft shadow.
    double need(Color ink, bool inkDark, GroundArea? area, {required bool own, List<Color>? under}) {
      if (fit != null) {
        if (own && area != null) return area.shade(ink);
        if (inkDark != fit.darkInk) return 0.62;
        return (fit.shade + (ink == _lightInk || ink == _darkInk || ink == CardInk.black.ink ? 0 : 0.12)).clamp(0.0, 0.9);
      }
      return needOn(ink, under ?? flat, inkDark ? _paper : _veilDark);
    }

    double strength(double need) => shadow.strength ?? math.min(1.55, need / 0.4);
    final ayahStrength = strength(need(tx, darkInk, grounds?.ayah, own: fadeA > 0));
    final meaningStrength = box >= 25
        ? 0.0
        : strength(need(mx, meaningDark, grounds?.meaning,
            own: layout == CardLayout.apart || fadeA > 0, under: boxColour == null ? null : [for (final g in flat) Color.alphaBlend(boxColour, g)]));
    final lines = shadow == CardShadow.lines;
    final headDark = dark(head.$1);

    // Hard to read: a colour too close to what lies under it. An ink left on
    // Auto with a shadow under it is the best the card can do on a busy
    // video, so only a chosen ink, or no shadow, is warned about.
    bool hard(Color ink, GroundArea? area, List<Color> under, double least) =>
        area != null ? area.contrastOf(ink) < least : fit == null && under.any((g) => contrast(ink, g) < least);
    final helped = shadow != CardShadow.none;
    final boxed = box >= 40 && boxColour != null;
    final warn = (!(ayahInk == CardInk.auto && helped) && hard(tx, grounds?.ayah, flat, 2)) ||
        (boxed
            ? contrast(mx, boxColour.withValues(alpha: 1)) < 3
            : !(meaningInk == CardInk.auto && helped && box < 25) &&
                hard(mx, grounds?.meaning, boxColour == null ? flat : [for (final g in flat) Color.alphaBlend(boxColour, g)], 2));

    return CardLook(
      place: place != CardPlace.auto ? place : fit?.place ?? CardPlace.middle,
      layout: layout,
      gap: gap / 100,
      ink: tx,
      accent: acc,
      darkInk: darkInk,
      meaningInk: mx,
      meaningDark: meaningDark,
      headInk: head.$1,
      headAccent: head.$2,
      footInk: foot.$1,
      headDark: headDark,
      footDark: dark(foot.$1),
      ayahShadows: lines ? const [] : glyphShadows(ayahStrength, light: !darkInk),
      meaningShadows: lines ? const [] : glyphShadows(meaningStrength, light: !meaningDark),
      titleShadows: !titleShadow || lines ? const [] : glyphShadows(shadow == CardShadow.auto ? math.max(1, ayahStrength) : ayahStrength, light: !headDark),
      ayahLines: lines ? _tint(!darkInk).withValues(alpha: 0.34) : null,
      meaningLines: lines && box == 0 ? _tint(!meaningDark).withValues(alpha: 0.34) : null,
      titleLines: lines && titleShadow ? _tint(!headDark).withValues(alpha: 0.34) : null,
      box: boxColour,
      fade: fadeA == 0 ? null : fadeC.withValues(alpha: fadeA),
      frameDark: frameDark,
      ayahScale: stepScale(ayahStep),
      meaningScale: stepScale(meaningStep),
      hardToRead: warn,
    );
  }

  static const _lightInk = Color(0xFFFFFFFF), _lightAccent = Color(0xFFE9C46A);
  static const _darkInk = Color(0xFF2A2116), _darkAccent = Color(0xFF8A5A12);
  static const _paper = Color(0xFFFFFAF2), _night = Color(0xFF0A120F), _veilDark = Color(0xFF120608);
  static (Color, Color) _natural(bool dark) => dark ? (_darkInk, _darkAccent) : (_lightInk, _lightAccent);

  /// The dark ink reads better on [ground] than the light one.
  static bool _darkReads(List<Color> ground) =>
      ground.map((g) => contrast(_darkInk, g)).reduce(math.min) >= ground.map((g) => contrast(_lightInk, g)).reduce(math.min);

  /// The shadow under a light ink, and under a dark one.
  static Color _tint(bool lightInk) => lightInk ? const Color(0xFF100818) : const Color(0xFFFFFFFF);

  /// The letters' own shadow at [strength] (Soft is 1), in four layers from
  /// close and sharp to wide and faint, for a [light] ink or a dark one.
  static List<Shadow> glyphShadows(double strength, {required bool light}) {
    if (strength <= 0) return const [];
    final tint = _tint(light);
    // The boards' CSS blur is twice the blur's sigma; Flutter's radius is not.
    double radius(double css) => math.max(0, (css / 2 - 0.5) / 0.57735);
    return [
      for (final (y, blur, alpha) in const [(0.0, 1.5, 0.55), (1.0, 4.0, 0.5), (0.0, 12.0, 0.42), (0.0, 24.0, 0.34)])
        Shadow(color: tint.withValues(alpha: math.min(1, alpha * strength)), offset: Offset(0, y), blurRadius: radius(blur)),
    ];
  }
}

/// The card's text, worked out: nothing in it is Auto.
@immutable
class CardLook {
  final CardPlace place;
  final CardLayout layout;

  /// Apart: how far the two open out, 0.1 to 1.
  final double gap;

  /// The ayah's ink and its accent (the ayah number, the line), and the
  /// meaning's ink.
  final Color ink, accent, meaningInk;
  final bool darkInk, meaningDark;
  final Color headInk, headAccent, footInk;

  /// The surah's name and the credits are in a dark ink.
  final bool headDark, footDark;

  /// The letters' shadows; empty for none.
  final List<Shadow> ayahShadows, meaningShadows, titleShadows;

  /// A soft band behind each line, in this colour; null for none.
  final Color? ayahLines, meaningLines, titleLines;

  /// The box behind the meaning with its alpha; null when it is Off.
  final Color? box;

  /// What lies over the whole background, with its alpha; null at 100%.
  final Color? fade;

  /// The frame is drawn for a light ground.
  final bool frameDark;
  final double ayahScale, meaningScale;

  /// A colour is too close to what lies under it.
  final bool hardToRead;
  const CardLook({
    required this.place,
    required this.layout,
    required this.gap,
    required this.ink,
    required this.accent,
    required this.darkInk,
    required this.meaningInk,
    required this.meaningDark,
    required this.headInk,
    required this.headAccent,
    required this.footInk,
    required this.headDark,
    required this.footDark,
    required this.ayahShadows,
    required this.meaningShadows,
    required this.titleShadows,
    required this.ayahLines,
    required this.meaningLines,
    required this.titleLines,
    required this.box,
    required this.fade,
    required this.frameDark,
    required this.ayahScale,
    required this.meaningScale,
    required this.hardToRead,
  });

  /// Where the passage sits in the space between the name and the credits.
  Alignment get align => switch (place) { CardPlace.top => Alignment.topCenter, CardPlace.bottom => Alignment.bottomCenter, _ => Alignment.center };
}

/// WCAG contrast of two colours, 1 to 21.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// How much help [ink] needs on every colour of [ground]: the least veil of
/// [veil] that would give it 4.5:1, in steps of 0.02; 0 when it reads already.
double needOn(Color ink, List<Color> ground, Color veil) {
  bool ok(double a) => ground.every((g) => contrast(ink, Color.lerp(g, veil, a)!) >= 4.5);
  if (ok(0)) return 0;
  for (var i = 1; i <= 45; i++) {
    if (ok(i * 0.02)) return i * 0.02;
  }
  return 0.9;
}
