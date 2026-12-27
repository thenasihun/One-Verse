import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color;

/// The light (WCAG relative luminance) of a colour from 0 to 255 for each of
/// red, green and blue, as the panel works it out: in steps of a quarter.
final _linear = Float64List.fromList([
  for (var i = 0; i <= 1020; i++)
    if (i / 1020 <= 0.04045) i / 1020 / 12.92 else math.pow((i / 1020 + 0.055) / 1.055, 2.4).toDouble(),
]);
double _lightOf(double r, double g, double b) =>
    0.2126 * _linear[(r * 4).round().clamp(0, 1020)] + 0.7152 * _linear[(g * 4).round().clamp(0, 1020)] + 0.0722 * _linear[(b * 4).round().clamp(0, 1020)];

/// What lies under one part of a share card on a video, as the phone measured
/// it: the hardest tenth of its dots for a dark ink (the darkest) and for a
/// light ink (the brightest), with the card's fade in them.
///
/// Measured as the admin panel measures each video's `fit`
/// (admin/public/pages/videos-fit.js), so that the two agree.
class GroundArea {
  /// Red, green and blue of each dot, one after another.
  final Float64List darkest, brightest;
  const GroundArea(this.darkest, this.brightest);

  /// A plain colour everywhere: a fade at 0%, or a test.
  factory GroundArea.flat(Color c) {
    final dot = Float64List.fromList([c.r * 255, c.g * 255, c.b * 255]);
    return GroundArea(dot, dot);
  }

  /// The inks the panel measures with: the cards' dark ink, and white.
  static const measureDark = Color(0xFF2A2116), measureLight = Color(0xFFFFFFFF);

  /// Their light as the panel takes it.
  static double _inkLight(Color ink) => ink == measureDark ? 0.0157 : ink == measureLight ? 1 : ink.computeLuminance();

  /// A dark ink is read against the darkest dots, under a light veil; a light
  /// ink against the brightest, under a dark one.
  static bool _dark(Color ink) => _inkLight(ink) <= 0.3;

  /// The light of the hardest dots for [ink] under [veil] of its veil, as the
  /// panel reads it: the 40th hundredth of them for a dark ink, the 60th for a
  /// light one.
  double _hard(bool dark, double veil) {
    final dots = dark ? darkest : brightest;
    final (vr, vg, vb) = dark ? (255.0, 250.0, 242.0) : (18.0, 6.0, 8.0);
    final lights = Float64List(dots.length ~/ 3);
    for (var i = 0; i < lights.length; i++) {
      final r = dots[3 * i], g = dots[3 * i + 1], b = dots[3 * i + 2];
      lights[i] = _lightOf(r * (1 - veil) + vr * veil, g * (1 - veil) + vg * veil, b * (1 - veil) + vb * veil);
    }
    lights.sort();
    if (lights.isEmpty) return 0;
    final x = (lights.length - 1) * (dark ? 0.4 : 0.6), i = x.floor();
    return lights[i] + (lights[math.min(i + 1, lights.length - 1)] - lights[i]) * (x - i);
  }

  static double _contrast(double a, double b) => (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);

  /// How well [ink] reads here without any help, 1 to 21.
  double contrastOf(Color ink) => _contrast(_inkLight(ink), _hard(_dark(ink), 0));

  /// The least veil (0 to 0.9, in steps of 0.02) that gives [ink] 4.5:1 here.
  double shade(Color ink) {
    final light = _inkLight(ink), dark = _dark(ink);
    var low = -1, high = 45;
    while (high - low > 1) {
      final middle = (low + high) >> 1;
      if (_contrast(light, _hard(dark, middle * 0.02)) >= 4.5) {
        high = middle;
      } else {
        low = middle;
      }
    }
    return high * 2 / 100;
  }

  /// Dark ink reads here: it needs little help, and a light ink would need
  /// more. The panel's rule for the surah's name and the credits.
  bool get darkInk => shade(measureDark) <= 0.14 && shade(measureLight) > 0.2;
}

/// Eight small pictures of a video, from its first moment to its last, in which
/// the parts of a card are measured: [GroundArea].
class GroundMap {
  /// The size of each picture: of the whole upright video, as the panel takes them.
  static const width = 135, height = 240;

  /// The dots this far from either side are not under the text.
  static const _side = 9;

  /// Each picture's dots, red, green, blue and alpha.
  final List<Uint8List> pictures;
  const GroundMap(this.pictures);

  /// From what ffmpeg wrote as raw RGBA; null when there is no whole picture.
  static GroundMap? fromRgba(Uint8List bytes) {
    const one = width * height * 4;
    final n = bytes.length ~/ one;
    if (n == 0) return null;
    return GroundMap([for (var i = 0; i < n; i++) Uint8List.sublistView(bytes, i * one, (i + 1) * one)]);
  }

  /// What lies between [top] and [bottom] (0 the top of the card, 1 its foot)
  /// of a card [ratio] times as high as it is wide, cut from the middle of the
  /// video as the export cuts it, at least [least] rows of the pictures high.
  /// [fade] lies over the video at [alpha].
  GroundArea area(double ratio, double top, double bottom, {Color? fade, double alpha = 0, int least = 0}) {
    final h = math.min(height.toDouble(), width * ratio), y0 = (height - h) / 2;
    final from = (y0 + top.clamp(0.0, 1.0) * h).floor().clamp(0, height - 1);
    final to = math.max((y0 + bottom.clamp(0.0, 1.0) * h).floor(), from + math.max(least, 1)).clamp(from + 1, height);
    final a = fade == null ? 0.0 : alpha.clamp(0.0, 1.0);
    final fr = (fade?.r ?? 0) * 255 * a, fg = (fade?.g ?? 0) * 255 * a, fb = (fade?.b ?? 0) * 255 * a;
    // In the order they come, the same light keeps its order, as in the panel.
    final dots = <(double, double, double, double, int)>[];
    for (final p in pictures) {
      for (var y = from; y < to; y += 2) {
        for (var x = _side; x < width - _side; x += 2) {
          final i = 4 * (y * width + x);
          final r = p[i] * (1 - a) + fr, g = p[i + 1] * (1 - a) + fg, b = p[i + 2] * (1 - a) + fb;
          dots.add((0.2126 * r + 0.7152 * g + 0.0722 * b, r, g, b, dots.length));
        }
      }
    }
    dots.sort((x, y) => x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$5.compareTo(y.$5));
    final n = (dots.length / 10).ceil();
    Float64List rgb(Iterable<(double, double, double, double, int)> d) => Float64List.fromList([for (final (_, r, g, b, _) in d) ...[r, g, b]]);
    return GroundArea(rgb(dots.take(n)), rgb(dots.skip(dots.length - n)));
  }
}
