import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/models.dart';
import 'common.dart' show arNum;

/// The top of the surah card, as a mushaf heads a surah: the name and مكية
/// or مدنية in a gold cartouche, the number of ayahs in an eight-pointed
/// star on the left and the number of rukus in the ruku sign ع on the right.
///
/// Drawn on a 310 × 76 plan and scaled to the width it is given, so it keeps
/// its proportions on every phone. Its text does not grow with the text
/// size: it is an ornament, already larger than body text.
class SurahBand extends StatelessWidget {
  final SurahInfo info;
  const SurahBand({super.key, required this.info});

  static const planWidth = 310.0, planHeight = 76.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth.isFinite ? box.maxWidth : planWidth;
      return Semantics(
        label: '${info.place}, ${info.rukus} ${info.rukus == 1 ? 'ruku' : 'rukus'}, ${info.ayahs} ayahs',
        excludeSemantics: true,
        child: SizedBox(
          width: w,
          height: w * planHeight / planWidth,
          child: CustomPaint(painter: SurahBandPainter(info)),
        ),
      );
    });
  }
}

/// The surah's name without vowel marks or Quranic signs, as a mushaf
/// header writes it: "سُورَةُ المُلۡكِ" is shown as "الملك".
String plainArabic(String s) {
  final out = StringBuffer();
  final runes = s.runes.toList();
  for (var i = 0; i < runes.length; i++) {
    final r = runes[i];
    // Alef with a maddah sign is the letter alef madda.
    if (r == 0x0627 && i + 1 < runes.length && runes[i + 1] == 0x0653) {
      out.writeCharCode(0x0622);
      i++;
      continue;
    }
    if (r == 0x0671) {
      out.writeCharCode(0x0627); // alef wasla
      continue;
    }
    final mark = (r >= 0x064B && r <= 0x065F) || r == 0x0670 || r == 0x0640 || (r >= 0x06D6 && r <= 0x06ED);
    if (!mark) out.writeCharCode(r);
  }
  return out.toString().trim();
}

/// Where the ink of each surah's plain name reaches in Reem Kufi Bold, above
/// the baseline, in thousandths of the font size: the top of its letters and
/// the foot of its lowest letter (negative below the baseline). Measured
/// from the font at 400 px; test/player_render_test.dart checks them.
const surahNameInkTop = [
  800, 800, 960, 800, 800, 1018, 1018, 1018, 800, 582, 460, 658, 800, 800, 800, 800, 800, 800, 398, 800, //
  1018, 800, 800, 800, 800, 800, 800, 800, 800, 800, 800, 800, 1018, 800, 800, 390, 800, 440, 800, 800,
  800, 800, 800, 800, 800, 1018, 460, 800, 800, 558, 800, 800, 800, 800, 800, 800, 800, 800, 800, 800,
  800, 800, 800, 800, 800, 800, 800, 800, 800, 800, 582, 800, 800, 800, 800, 800, 800, 800, 800, 390,
  800, 800, 800, 800, 800, 800, 1018, 800, 800, 800, 800, 800, 800, 800, 800, 800, 800, 800, 800, 800,
  800, 800, 800, 800, 800, 758, 800, 800, 800, 800, 800, 800, 800, 800,
];
const surahNameInkFoot = [
  -5, -210, -210, -5, -5, -220, -220, -220, -208, -208, -210, -208, -210, -218, -210, -200, -398, -210, -210, 0, //
  -220, -202, -205, -210, -210, -210, -200, -200, -208, -210, -205, -208, -220, -218, -210, -208, -5, -200, -210, -210,
  0, -210, -210, -205, -208, -220, -200, -202, -210, -215, -210, -210, -208, -210, -210, -192, -208, -208, -210, -200,
  -5, -208, -205, -208, -220, -210, -5, -5, -5, -210, -210, -208, -210, -210, -208, -398, -220, -218, -210, -208,
  -210, -220, -208, -220, -210, -215, -220, -208, -210, -208, -200, -208, -200, -210, -208, -215, -210, -208, -210, -208,
  -210, -210, -210, -210, -208, -210, -205, -210, -210, -210, -5, -398, -215, -200,
];

/// The ink of each Arabic digit in Amiri Quran, in thousandths of the font
/// size: left and right edge in its cell (each digit is 585 wide), top and
/// foot above the baseline.
const _digitInk = [
  (210, 375, 325, 118), // ٠
  (210, 378, 542, -92),
  (110, 475, 542, -92),
  (68, 518, 550, -92),
  (150, 435, 548, -98),
  (125, 462, 425, 0),
  (95, 490, 542, -92),
  (78, 507, 545, -92),
  (78, 507, 542, -92),
  (122, 462, 542, -92), // ٩
];
const _digitCell = 0.585;

/// The ink of مكية and مدنية in Amiri Quran, as above.
const _placeInkTop = {true: 0.815, false: 0.6125}, _placeInkFoot = {true: -0.205, false: -0.185};

/// How far above the baseline the eye puts the middle of a word whose ink
/// reaches [top] and [foot]: a hamza above an alef does not lift the word,
/// and a letter that hangs below the line counts half.
double opticalMiddle(double top, double foot) => (math.min(top, 0.8) + math.min(foot, 0.0) * 0.5) / 2;

class SurahBandPainter extends CustomPainter {
  final SurahInfo info;
  SurahBandPainter(this.info);

  static const gold = Color(0xFFF0D27A);

  /// The band's middle line, the centre of the cartouche and both circles.
  static const mid = 38.0;

  /// The middle of the open belly of the ع, where the ruku count sits: the
  /// centre of the room inside its bowl, as far from the bowl's inner edge
  /// above, below and on the left as from the line closing its mouth.
  static const rukuAt = Offset(246 + 29.4, 8 + 34.6);

  /// The widest the name, the diamond and مكية may run together inside the
  /// cartouche's inner line, at the height of the name.
  static const contentMax = 146.0;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / SurahBand.planWidth;
    canvas.save();
    canvas.scale(s);

    final fill = Paint()..color = const Color(0x6B14060B);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeJoin = StrokeJoin.round
      ..color = gold;
    final fine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = gold.withValues(alpha: 0.7);

    Path hexagon(double l, double r, double top, double tipL, double tipR) => Path()
      ..moveTo(l, top)
      ..lineTo(r, top)
      ..lineTo(tipR, mid)
      ..lineTo(r, 2 * mid - top)
      ..lineTo(l, 2 * mid - top)
      ..lineTo(tipL, mid)
      ..close();

    final cartouche = hexagon(84, 226, 8, 64, 246);
    const left = Offset(34, mid), right = Offset(276, mid);
    for (final p in [cartouche, Path()..addOval(Rect.fromCircle(center: left, radius: 30)), Path()..addOval(Rect.fromCircle(center: right, radius: 30))]) {
      canvas.drawPath(p, fill);
      canvas.drawPath(p, line);
    }
    canvas.drawPath(hexagon(86, 224, 12.5, 69, 241), fine);
    canvas.drawCircle(left, 25.5, fine);
    canvas.drawCircle(right, 25.5, fine);

    // The eight-pointed star behind the number of ayahs: one path, so the
    // crossings are not drawn twice.
    final square = RRect.fromRectAndRadius(Rect.fromCenter(center: left, width: 32, height: 32), const Radius.circular(1.5));
    final star = Path()
      ..addRRect(square)
      ..addPath(Path()..addRRect(square), Offset.zero, matrix4: _rotationAbout(left, math.pi / 4).storage);
    canvas.drawPath(
        star,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = gold.withValues(alpha: 0.55));

    // The ruku sign ع, its head and its bowl, in a 60 × 60 box on the
    // right circle; one layer, so the two strokes join without a seam.
    canvas.saveLayer(const Rect.fromLTWH(246, 8, 60, 60), Paint()..color = const Color.fromRGBO(0, 0, 0, 0.62));
    canvas.translate(246, 8);
    final ain = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = gold;
    canvas.drawPath(
        Path()
          ..moveTo(37.5, 12.5)
          ..cubicTo(33, 8.5, 25.5, 9.5, 25.5, 14.5)
          ..cubicTo(25.5, 18.5, 30, 20, 35.5, 18.5),
        ain..strokeWidth = 2.8);
    canvas.drawPath(
        Path()
          ..moveTo(35.5, 18.5)
          ..cubicTo(24, 19, 16.5, 26, 16.5, 34.5)
          ..cubicTo(16.5, 44, 25, 50.5, 34.5, 50.5)
          ..cubicTo(39, 50.5, 42.5, 49, 44.5, 47),
        ain..strokeWidth = 3.4);
    canvas.restore();

    // The counts: their ink centred in the star and in the belly of the ع.
    // Long numbers get smaller to stay clear of the lines around them.
    _digits(canvas, info.ayahs, left, fit: (w, h) => math.min(1, math.min(28 / w, 39.6 / (w + h))));
    _digits(canvas, info.rukus, rukuAt, fit: (w, h) => math.min(1, 15 / w));

    // The name · مكية, centred in the cartouche (right to left).
    final makki = info.meccan;
    final place = _text(makki ? 'مكية' : 'مدنية', 'AmiriQuran', 19, FontWeight.w400, gold);
    final name = plainArabic(info.nameAr);
    const gap = 10.0, diamond = 5.0;
    var nameSize = 36.0;
    var nameTp = _text(name, AppFonts.kufi, nameSize, FontWeight.w700, Colors.white);
    final room = contentMax - 2 * gap - diamond - place.width;
    if (nameTp.width > room) {
      nameSize = 36 * room / nameTp.width;
      nameTp = _text(name, AppFonts.kufi, nameSize, FontWeight.w700, Colors.white);
    }
    final total = place.width + gap + diamond + gap + nameTp.width;
    final x0 = 155 - total / 2;
    final i = (info.number - 1).clamp(0, surahNameInkTop.length - 1);
    _paintAt(canvas, place, x0, mid + opticalMiddle(_placeInkTop[makki]!, _placeInkFoot[makki]!) * 19);
    final dx = x0 + place.width + gap + diamond / 2;
    canvas.save();
    canvas.translate(dx, mid);
    canvas.rotate(math.pi / 4);
    canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: diamond, height: diamond), Paint()..color = gold);
    canvas.restore();
    final known = info.number >= 1 && info.number <= surahNameInkTop.length;
    final nameMid = known ? opticalMiddle(surahNameInkTop[i] / 1000, surahNameInkFoot[i] / 1000) : opticalMiddle(0.8, -0.005);
    _paintAt(canvas, nameTp, x0 + place.width + 2 * gap + diamond, mid + nameMid * nameSize);

    canvas.restore();
  }

  static Matrix4 _rotationAbout(Offset c, double a) => Matrix4.identity()
    ..translateByDouble(c.dx, c.dy, 0, 1)
    ..rotateZ(a)
    ..translateByDouble(-c.dx, -c.dy, 0, 1);

  static TextPainter _text(String s, String family, double size, FontWeight w, Color color) => TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: family, fontSize: size, fontWeight: w, height: 1, color: color)),
        textDirection: TextDirection.rtl,
        maxLines: 1,
      )..layout();

  /// Paints [tp] with its left edge at [x] and its baseline at [baseline].
  /// The glyphs sit on the baseline rounded to a whole unit of the text's
  /// own space, not on the one it reports.
  static void _paintAt(Canvas canvas, TextPainter tp, double x, double baseline) =>
      tp.paint(canvas, Offset(x, baseline - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic).roundToDouble()));

  /// [n] in Arabic digits, gold, with its ink centred on [at]: 21 high, or
  /// smaller by [fit] (given the ink's width and height at 21).
  static void _digits(Canvas canvas, int n, Offset at, {required double Function(double w, double h) fit}) {
    final text = arNum(n);
    final ink = [for (final ch in text.split('')) _digitInk['٠١٢٣٤٥٦٧٨٩'.indexOf(ch)]];
    // Digits run left to right, even in Arabic.
    final l = ink.first.$1 / 1000, r = (ink.length - 1) * _digitCell + ink.last.$2 / 1000;
    final top = ink.map((d) => d.$3).reduce(math.max) / 1000, foot = ink.map((d) => d.$4).reduce(math.min) / 1000;
    final size = 21 * fit((r - l) * 21, (top - foot) * 21);
    final tp = _text(text, 'AmiriQuran', size, FontWeight.w400, gold);
    _paintAt(canvas, tp, at.dx - (l + r) / 2 * size, at.dy + (top + foot) / 2 * size);
  }

  @override
  bool shouldRepaint(SurahBandPainter old) => old.info.number != info.number || old.info.nameAr != info.nameAr;
}
