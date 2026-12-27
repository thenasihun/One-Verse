import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The player's own line icons, drawn as on the design boards: SVG path
/// data on a 24 × 24 grid, stroked 2 wide with round ends (or filled).
class LineIcons {
  static const chevronDown = 'M6 9l6 6 6-6';
  static const player = 'M21 12a9 9 0 1 1-18 0a9 9 0 1 1 18 0zM10 8.5l5.5 3.5-5.5 3.5z';
  static const list = 'M9 6h11M9 12h11M9 18h11M4.5 6h.5M4.5 12h.5M4.5 18h.5';
  static const focus = 'M4 8V6a2 2 0 012-2h2M16 4h2a2 2 0 012 2v2M20 16v2a2 2 0 01-2 2h-2M8 20H6a2 2 0 01-2-2v-2M9 10h6M9 14h6';
  static const repeat = 'M17 2l3 3-3 3M4 11V9a4 4 0 0 1 4-4h12M7 22l-3-3 3-3M20 13v2a4 4 0 0 1-4 4H4';
  static const bookmark = 'M6.5 3.5h11v17l-5.5-3.8-5.5 3.8z';
  static const tafseer = 'M5 4h10l4 4v12H5zM9 12h6M9 16h4';
  static const share = 'M12 3v12m-4-8l4-4 4 4M5 13v6h14v-6';
  static const memorise = 'M17 2l3 3-3 3M4 12V9a4 4 0 014-4h12M15 15a3 3 0 1 1-6 0a3 3 0 1 1 6 0z';
  static const reciter = 'M16 8a4 4 0 1 1-8 0a4 4 0 1 1 8 0zM4 21a8 8 0 0116 0';
  static const translation = 'M4 5h8M8 3v2m3 0c-1 5-4 8-7 9m2-5c1 2 3 4 6 5M13 21l4-9 4 9m-7-3h6';
  static const sleep = 'M20 14A8 8 0 1110 4a7 7 0 0010 10z';
  static const upNext = 'M4 6h16M4 12h10M4 18h7M17 15l4 3-4 3z';
  // The Playlists board.
  static const back = 'M19 12H5M11 6l-6 6 6 6';
  static const shuffle = 'M3 7h3.2c2 0 3.2.9 4.3 2.6l3 4.8c1.1 1.7 2.3 2.6 4.3 2.6H21M18 14l3 3-3 3M3 17h3.2c1.2 0 2.1-.3 2.9-1'
      'M14.6 8c.8-.7 1.7-1 2.9-1H21M18 4l3 3-3 3';
  static const loop = 'M17 3l3 3-3 3M4 12v-1.5A4.5 4.5 0 018.5 6H20M7 21l-3-3 3-3M20 12v1.5A4.5 4.5 0 0115.5 18H4';
  static const download = 'M12 4v11M7.5 10.5L12 15l4.5-4.5M5 19.5h14';
  static const plus = 'M12 5v14M5 12h14';
  static const checkCircle = 'M20.5 12a8.5 8.5 0 1 1-17 0a8.5 8.5 0 1 1 17 0zM8.5 12.2l2.4 2.4 4.6-4.8';
  static const trash = 'M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13';
  static const close = 'M6 6l12 12M18 6L6 18';
  static const pencil = 'M4 20l1-4L16 5l3 3L8 19z';
  static const playlist = 'M4 6.5h11M4 11.5h11M4 16.5h6';

  // Filled, on the Playlists board.
  static const play = 'M8 5l11 7-11 7z';
  static const playlistMark = 'M15.5 14.5l5 3-5 3z';
  static const dots = 'M7.3 12a1.8 1.8 0 1 1-3.6 0a1.8 1.8 0 1 1 3.6 0zM13.8 12a1.8 1.8 0 1 1-3.6 0a1.8 1.8 0 1 1 3.6 0z'
      'M20.3 12a1.8 1.8 0 1 1-3.6 0a1.8 1.8 0 1 1 3.6 0z';
  static const handle = 'M10.5 7a1.5 1.5 0 1 1-3 0a1.5 1.5 0 1 1 3 0zM16.5 7a1.5 1.5 0 1 1-3 0a1.5 1.5 0 1 1 3 0z'
      'M10.5 12a1.5 1.5 0 1 1-3 0a1.5 1.5 0 1 1 3 0zM16.5 12a1.5 1.5 0 1 1-3 0a1.5 1.5 0 1 1 3 0z'
      'M10.5 17a1.5 1.5 0 1 1-3 0a1.5 1.5 0 1 1 3 0zM16.5 17a1.5 1.5 0 1 1-3 0a1.5 1.5 0 1 1 3 0z';
  static const bars = 'M5.5 9h1.2a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1H5.5a1 1 0 0 1-1-1v-8a1 1 0 0 1 1-1z'
      'M11.4 5h1.2a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1h-1.2a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z'
      'M17.3 11h1.2a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-1.2a1 1 0 0 1-1-1v-6a1 1 0 0 1 1-1z';
  /// Home's header, as on its board: a thin glass and two sliders.
  static const search = 'M17.5 11a6.5 6.5 0 1 1-13 0a6.5 6.5 0 1 1 13 0zM16 16l4.5 4.5';
  static const sliders = 'M4 7h10M18 7h2M4 17h2M10 17h10M18 7a2 2 0 1 1-4 0a2 2 0 1 1 4 0zM10 17a2 2 0 1 1-4 0a2 2 0 1 1 4 0z';
  /// The share studio's Style tool: a large A and a small a.
  static const textStyle = 'M3 19L8.5 5 14 19M5.2 14h6.6M15.6 15.6a2.7 2.7 0 1 0 5.4 0a2.7 2.7 0 1 0-5.4 0M21 12.6V19';
  /// A status ring: the board's dashed circle (dash 4.2, gap 2.6) as eight
  /// arcs, around a play mark.
  static const status = 'M13.18 3.58A8.5 8.5 0 0 1 16.97 5.11M18.79 6.88A8.5 8.5 0 0 1 20.39 10.64'
      'M20.42 13.18A8.5 8.5 0 0 1 18.89 16.97M17.12 18.79A8.5 8.5 0 0 1 13.36 20.39'
      'M10.82 20.42A8.5 8.5 0 0 1 7.03 18.89M5.21 17.12A8.5 8.5 0 0 1 3.61 13.36'
      'M3.58 10.82A8.5 8.5 0 0 1 5.11 7.03M6.88 5.21A8.5 8.5 0 0 1 10.64 3.61M10 9l5 3-5 3z';

  /// The Library board's icons.
  static const gear = 'M15 12a3 3 0 1 1-6 0a3 3 0 1 1 6 0z'
      'M19.4 13.5a7.6 7.6 0 000-3l2-1.6-2-3.4-2.4.9a7.6 7.6 0 00-2.6-1.5L14 2.5h-4l-.4 2.4A7.6 7.6 0 007 6.4l-2.4-.9-2 3.4 2 1.6'
      'a7.6 7.6 0 000 3l-2 1.6 2 3.4 2.4-.9a7.6 7.6 0 002.6 1.5l.4 2.4h4l.4-2.4a7.6 7.6 0 002.6-1.5l2.4.9 2-3.4z';
  static const playlistLines = 'M4 6.5h11M4 11.5h11M4 16.5h6';
  static const playlistMark = 'M15.5 14.5l5 3-5 3z';
  static const download = 'M12 4v11M7.5 10.5L12 15l4.5-4.5M5 19.5h14';
  static const trash = 'M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13';
  static const shieldCheck = 'M9 11.5l2.2 2.2 4.3-4.4M12 3l7.5 3v5.5c0 4.6-3.2 8.2-7.5 9.5-4.3-1.3-7.5-4.9-7.5-9.5V6z';
  static const checkCircle = 'M20.5 12a8.5 8.5 0 1 1-17 0a8.5 8.5 0 1 1 17 0zM8.5 12.2l2.4 2.4 4.6-4.8';
  static const cloudOff = 'M7 18a4.5 4.5 0 01-.6-8.96 6 6 0 014.4-4.4M15.6 6.1A6 6 0 0118 9.5a4.25 4.25 0 01.9 8.3M3.5 3.5l17 17';
  static const chevronRight = 'M9 6l6 6-6 6';
  static const back = 'M19 12H5M11 6l-6 6 6 6';
  static const close = 'M6 6l12 12M18 6L6 18';
  static const check = 'M5.5 12.5l4 4L18.5 7.5';

  /// The Progress board's: the week's marks, the month arrows and the
  /// reminders. [flame] and [playMark] are drawn filled.
  static const flame = 'M12 2.5c.6 3-1.6 4.6-3 6.4C7.6 10.7 6.5 12.4 6.5 15a5.5 5.5 0 0011 0c0-2.2-1-4-2.3-5.4-.2 1.4-.9 2.5-2 3 .5-3.3-.4-6.9-1.2-10.1z';
  static const playMark = 'M8 5l11 7-11 7z';
  static const minus = 'M7 12h10';
  static const chevronLeft = 'M15 6l-6 6 6 6';
  static const bell = 'M6 16v-5a6 6 0 0112 0v5l1.5 2h-15zM10 20.5a2 2 0 004 0';
  static const bellOff = 'M6 16v-5a6 6 0 0112 0v5l1.5 2h-15zM10 20.5a2 2 0 004 0M3.5 3.5l17 17';
  static const star = 'M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8-5.2-2.7-5.2 2.7 1-5.8-4.3-4.1 5.9-.9z';
  static const sparkles = 'M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8zM18.5 16.5l.7 1.8 1.8.7-1.8.7-.7 1.8-.7-1.8-1.8-.7 1.8-.7z';
  static const clock = 'M20.5 12a8.5 8.5 0 1 1-17 0a8.5 8.5 0 1 1 17 0zM12 7.5V12l3 2';
  /// Not on the board (news has no row there): a megaphone in the same line.
  static const news = 'M4 10v4a1 1 0 001 1h2l7 4V5L7 9H5a1 1 0 00-1 1zM17.5 9.5a3.5 3.5 0 010 5';

  // Filled.
  static const play = 'M8 5l11 7-11 7z';
  static const more = 'M7.3 12a1.8 1.8 0 1 1-3.6 0a1.8 1.8 0 1 1 3.6 0zM13.8 12a1.8 1.8 0 1 1-3.6 0a1.8 1.8 0 1 1 3.6 0z'
      'M20.3 12a1.8 1.8 0 1 1-3.6 0a1.8 1.8 0 1 1 3.6 0z';
  static const previous = 'M18.5 19.5L9 12l9.5-7.5zM6 5h.6a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z';
  static const next = 'M5.5 4.5L15 12l-9.5 7.5zM17.4 5h.6a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1h-.6a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z';
  static const pause = 'M7.7 5h1.6a1.2 1.2 0 0 1 1.2 1.2v11.6a1.2 1.2 0 0 1-1.2 1.2H7.7a1.2 1.2 0 0 1-1.2-1.2V6.2A1.2 1.2 0 0 1 7.7 5z'
      'M14.7 5h1.6a1.2 1.2 0 0 1 1.2 1.2v11.6a1.2 1.2 0 0 1-1.2 1.2h-1.6a1.2 1.2 0 0 1-1.2-1.2V6.2a1.2 1.2 0 0 1 1.2-1.2z';
}

class LineIcon extends StatelessWidget {
  final String path;
  final double size;
  final Color? color;
  final bool fill;
  final double stroke;
  const LineIcon(this.path, {super.key, this.size = 24, this.color, this.fill = false, this.stroke = 2});

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? DefaultTextStyle.of(context).style.color ?? Colors.white;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _LinePainter(path, c, fill, stroke)),
    );
  }
}

class _LinePainter extends CustomPainter {
  final String data;
  final Color color;
  final bool fill;
  final double stroke;
  _LinePainter(this.data, this.color, this.fill, this.stroke);

  static final _cache = <String, Path>{};

  @override
  void paint(Canvas canvas, Size size) {
    final path = _cache.putIfAbsent(data, () => parseSvgPath(data));
    canvas.save();
    canvas.scale(size.width / 24);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..isAntiAlias = true
        ..style = fill ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.data != data || o.color != color || o.fill != fill || o.stroke != stroke;
}

/// The SVG path commands M L H V C A Z (and their relative forms), enough
/// for the icons above.
Path parseSvgPath(String d) {
  final path = Path();
  final tokens = RegExp(r'[MmLlHhVvCcAaZz]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?').allMatches(d).map((m) => m[0]!).toList();
  var i = 0;
  var cmd = '';
  var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0;
  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (isCmd(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'M':
        x = n() + (rel ? x : 0);
        y = n() + (rel ? y : 0);
        path.moveTo(x, y);
        sx = x;
        sy = y;
        // Further pairs are lines.
        cmd = rel ? 'l' : 'L';
      case 'L':
        x = n() + (rel ? x : 0);
        y = n() + (rel ? y : 0);
        path.lineTo(x, y);
      case 'H':
        x = n() + (rel ? x : 0);
        path.lineTo(x, y);
      case 'V':
        y = n() + (rel ? y : 0);
        path.lineTo(x, y);
      case 'C':
        final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
        final x1 = n() + ox, y1 = n() + oy, x2 = n() + ox, y2 = n() + oy;
        x = n() + ox;
        y = n() + oy;
        path.cubicTo(x1, y1, x2, y2, x, y);
      case 'A':
        final rx = n(), ry = n(), rot = n();
        // Flags may be written without separators ("011").
        final large = _flag(tokens, i);
        i = large.$2;
        final sweep = _flag(tokens, i);
        i = sweep.$2;
        x = n() + (rel ? x : 0);
        y = n() + (rel ? y : 0);
        path.arcToPoint(Offset(x, y), radius: Radius.elliptical(rx, ry), rotation: rot * math.pi / 180, largeArc: large.$1, clockwise: sweep.$1);
      case 'Z':
        path.close();
        x = sx;
        y = sy;
      default:
        i++;
    }
  }
  return path;
}

/// Reads an arc flag, which may share a token with the next number.
(bool, int) _flag(List<String> tokens, int i) {
  final t = tokens[i];
  if (t.length > 1 && (t.startsWith('0') || t.startsWith('1')) && !t.startsWith('0.')) {
    // "011" or "01.5": the first digit is the flag, the rest the next token.
    tokens[i] = t.substring(1);
    return (t[0] == '1', i);
  }
  return (t == '1', i + 1);
}
