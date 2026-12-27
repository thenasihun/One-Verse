import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../state/playlists.dart';
import 'line_icon.dart';

/// The Playlists board's colours. The board is drawn dark; in the light
/// theme each one has the app's nearest light colour.
class PlColors {
  final Color fg, fg2, fg3, meta, gold, goldLight, ink, card, field, edge, saved, savedEdge, remove, playingBg, offBg;
  const PlColors._(this.fg, this.fg2, this.fg3, this.meta, this.gold, this.goldLight, this.ink, this.card, this.field, this.edge, this.saved,
      this.savedEdge, this.remove, this.playingBg, this.offBg);

  static const _dark = PlColors._(
    Color(0xFFEAF2EE),
    Color(0xFF9BB1A8),
    Color(0xFF7F958C),
    Color(0xFFC3D2CB),
    Color(0xFFE2BE4F),
    Color(0xFFF0D27A),
    Color(0xFF060D0B),
    Color(0xFF0D1915),
    Color(0xFF16231F),
    Color(0x1FD6ECE2),
    Color(0xFF2FBF8F),
    Color(0xFF22A87D),
    Color(0xFFB8402F),
    Color(0xFF272D1C),
    Color(0xFF2A3833),
  );

  static PlColors of(BuildContext context) {
    if (context.isDark) return _dark;
    final c = context.ov;
    return PlColors._(c.fg, c.fg2, c.fg3, c.fg2, c.gold, c.gold, c.goldInk, c.surface, c.raised, c.line2, c.emerald, c.emerald,
        const Color(0xFFB8402F), c.goldWash, c.raised2);
  }
}

/// The board's cover colours, by name. Ready lists have their own; a list
/// of the listener's own takes the one of the ready list it was saved from,
/// or one picked from its id.
const coverPalettes = <String, List<Color>>{
  'friday': [Color(0xFF245C6B), Color(0xFF0C2128)],
  'sleep': [Color(0xFF3B3A78), Color(0xFF141530)],
  'morning': [Color(0xFF6E3B22), Color(0xFF26130A)],
  'protection': [Color(0xFF2D5B3A), Color(0xFF0E2014)],
  'juzamma': [Color(0xFF4B2C6E), Color(0xFF1B1029)],
  'rose': [Color(0xFF6B2E43), Color(0xFF2A111B)],
  'amber': [Color(0xFF7A5A1E), Color(0xFF2A1E08)],
};

const _ownPalettes = ['rose', 'amber', 'friday', 'sleep', 'morning', 'protection', 'juzamma'];

/// The cover of [p]: its two colours, and the small icon in its corner (the
/// moon for a list for the night, the repeat sign for one that repeats its
/// parts), or none.
({List<Color> colors, String? icon}) coverOf(Playlist p) {
  final ready = p.isReady ? p.id.substring(ReadyList.idPrefix.length) : p.ready;
  var key = coverPalettes.containsKey(ready) ? ready! : null;
  if (key == null) {
    var h = 7;
    for (final c in p.id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    key = _ownPalettes[h % _ownPalettes.length];
  }
  final icon = ready == 'sleep'
      ? LineIcons.sleep
      : p.items.any((it) => it.reps > 1)
          ? LineIcons.loop
          : null;
  return (colors: coverPalettes[key]!, icon: icon);
}

/// The Arabic names a cover shows: the first surah's, then the next one's.
List<String> coverTitles(QuranRepository repo, Playlist p) {
  final r = p.isReady ? readyListById(p.id.substring(ReadyList.idPrefix.length)) : null;
  if (r?.arabic != null) return [r!.arabic!];
  final out = <String>[];
  for (final it in p.items) {
    final name = repo.surah(it.surah).nameArPlain;
    if (!out.contains(name)) out.add(name);
    if (out.length == 2) break;
  }
  return out;
}

/// The board's cover: a gradient at 150° and a faint lattice of stars, one
/// every 44 px, under [child].
class CoverArt extends StatelessWidget {
  final List<Color> colors;
  final double radius;
  final Color border;
  final double borderWidth;
  final List<BoxShadow>? shadow;
  final Widget? child;
  const CoverArt({
    super.key,
    required this.colors,
    required this.radius,
    this.border = const Color(0x1AFFFFFF),
    this.borderWidth = 1,
    this.shadow,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: shadow),
      child: ClipRRect(
        borderRadius: r,
        child: CustomPaint(
          painter: _CoverPainter(colors),
          foregroundPainter: _EdgePainter(border, borderWidth, radius),
          child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: child ?? const SizedBox.expand()),
        ),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  final List<Color> colors;
  _CoverPainter(this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..shader = cssGradient(150, size, colors));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = const Color(0x12FFFFFF); // white at 7%
    for (var y = 22.0; y < size.height + 22; y += 44) {
      for (var x = 22.0; x < size.width + 22; x += 44) {
        final sq = Rect.fromCenter(center: Offset(x, y), width: 22, height: 22);
        canvas.drawRect(sq, p);
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(math.pi / 4);
        canvas.drawRect(const Rect.fromLTWH(-11, -11, 22, 22), p);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.colors != colors;
}

/// A CSS `linear-gradient(<deg>deg, …)` over a box of [size]: the line runs
/// at [deg] (0 is up, 90 is right), long enough that the corners take the
/// first and last colours.
ui.Gradient cssGradient(double deg, Size size, List<Color> colors) {
  final a = deg * math.pi / 180;
  final dir = Offset(math.sin(a), -math.cos(a));
  final half = (size.width * math.sin(a).abs() + size.height * math.cos(a).abs()) / 2;
  final c = size.center(Offset.zero);
  return ui.Gradient.linear(c - dir * half, c + dir * half, colors);
}

/// A border drawn inside the edge, as CSS draws one with border-box.
class _EdgePainter extends CustomPainter {
  final Color color;
  final double width, radius;
  _EdgePainter(this.color, this.width, this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    if (width <= 0 || color.a == 0) return;
    final rect = (Offset.zero & size).deflate(width / 2);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(math.max(0, radius - width / 2))),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color);
  }

  @override
  bool shouldRepaint(_EdgePainter old) => old.color != color || old.width != width || old.radius != radius;
}

/// A playlist's cover at [size]: the colours, the corner icon and the first
/// one or two surah names in Kufi, as the board draws it at 68 and 108 px.
class PlaylistCover extends StatelessWidget {
  final Playlist list;
  final double size;
  final List<BoxShadow>? shadow;
  const PlaylistCover(this.list, {super.key, required this.size, this.shadow, required this.titles});
  final List<String> titles;

  @override
  Widget build(BuildContext context) {
    final look = coverOf(list);
    final big = size >= 100;
    final pad = big ? 10.0 : 7.0;
    return SizedBox(
      width: size,
      height: size,
      child: CoverArt(
        colors: look.colors,
        radius: big ? 20 : 14,
        border: Color(big ? 0x24FFFFFF : 0x1AFFFFFF),
        shadow: shadow,
        child: Stack(children: [
          if (look.icon != null)
            Positioned(top: pad, left: pad, child: LineIcon(look.icon!, size: big ? 20 : 15, color: const Color(0xFFF0D27A))),
          if (titles.isNotEmpty)
            Positioned(
              right: pad,
              left: pad,
              bottom: big ? (titles.length > 1 ? 32 : 14) : 8,
              child: _Kufi(titles.first, size: big ? 26 : 17),
            ),
          if (big && titles.length > 1)
            Positioned(right: pad, left: pad, bottom: 11, child: _Kufi(titles[1], size: 14, color: const Color(0xB3FFFFFF))),
        ]),
      ),
    );
  }
}

/// A surah name on a cover, kept on one line: scaled down rather than cut.
class _Kufi extends StatelessWidget {
  final String text;
  final double size;
  final Color color;
  const _Kufi(this.text, {required this.size, this.color = Colors.white});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerRight,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(text,
              textDirection: TextDirection.rtl,
              maxLines: 1,
              textScaler: TextScaler.noScaling, // art, not text to read: it keeps its size
              style: T.kufi(size, color: color).copyWith(height: 1)),
        ),
      );
}

/// The empty cover of a list with nothing in it yet: a dashed square with the
/// playlist sign.
class EmptyCover extends StatelessWidget {
  final double size;
  const EmptyCover({super.key, this.size = 108});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return CustomPaint(
      painter: DashedEdge(color: pl.fg.withValues(alpha: 0.3), radius: 20, width: 1.5),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: pl.fg.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(20)),
        alignment: Alignment.center,
        child: PlaylistMark(size: 30, color: pl.fg3),
      ),
    );
  }
}

/// The board's playlist sign: three lines and a small play mark.
class PlaylistMark extends StatelessWidget {
  final double size;
  final Color color;
  const PlaylistMark({super.key, required this.size, required this.color});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(children: [
          LineIcon(LineIcons.playlist, size: size, color: color),
          LineIcon(LineIcons.playlistMark, size: size, color: color, fill: true),
          LineIcon(LineIcons.playlistMark, size: size, color: color),
        ]),
      );
}

/// A rounded edge drawn in dashes, as CSS draws `border: dashed`.
class DashedEdge extends CustomPainter {
  final Color color;
  final double radius, width;
  const DashedEdge({required this.color, required this.radius, this.width = 1.5});

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius((Offset.zero & size).deflate(width / 2), Radius.circular(radius - width / 2));
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    final dash = width * 3, gap = width * 2.4;
    for (final m in (Path()..addRRect(rrect)).computeMetrics()) {
      for (var d = 0.0; d < m.length; d += dash + gap) {
        canvas.drawPath(m.extractPath(d, math.min(d + dash, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(DashedEdge old) => old.color != color || old.radius != radius || old.width != width;
}

/// A number in the board's eight-pointed star: two 13 px squares on a 24
/// grid, drawn 1.3 wide in gold.
class BoardStar extends StatelessWidget {
  final int n;
  final double size;
  const BoardStar(this.n, {super.key, this.size = 30});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _StarPainter(pl.gold),
        child: Center(
          child: Text('$n',
              maxLines: 1,
              textScaler: TextScaler.noScaling, // it must stay inside the star
              style: T.ui(n > 99 ? 9.5 : 11, w: FontWeight.w800, color: pl.fg).copyWith(height: 1, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ),
    );
  }
}

class _StarPainter extends CustomPainter {
  final Color color;
  _StarPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = color;
    final sq = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 13 * s, height: 13 * s), Radius.circular(s));
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.drawRRect(sq, p);
    canvas.rotate(math.pi / 4);
    canvas.drawRRect(sq, p);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StarPainter old) => old.color != color;
}

/// The board's round gold Play (or Pause) button.
class GoldPlay extends StatelessWidget {
  final bool playing;
  final double size, icon;
  final String label;
  final VoidCallback? onTap;
  final List<BoxShadow>? shadow;
  const GoldPlay({super.key, required this.playing, required this.size, required this.icon, required this.label, this.onTap, this.shadow});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: shadow),
          child: Material(
            color: pl.gold,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: size,
                height: size,
                child: Center(child: LineIcon(playing ? LineIcons.pause : LineIcons.play, size: icon, color: pl.ink, fill: true)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Words for a passage, as the board writes them: "Al-Baqara 285–286", and
/// Ayat al-Kursi by its name.
String passageName(SurahInfo s, PlaylistItem it) {
  if (it.surah == 2 && it.from == 255 && it.to == 255) return 'Ayat al-Kursi';
  if (it.from <= 1 && it.to >= s.ayahs) return s.nameEn;
  return it.from == it.to ? '${s.nameEn} ${it.from}' : '${s.nameEn} ${it.from}–${it.to}';
}
