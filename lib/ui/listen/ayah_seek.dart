import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../state/playback.dart';
import '../sheets.dart';
import '../widgets/common.dart';

/// The surah as a strip of ayahs, each as long as its recitation. Played
/// ayahs are light, the current one is gold with the thumb at its progress.
/// Sliding across it names the ayah under the finger in a bubble, with a
/// light tick at each ayah, and a larger thumb; the ayah playing stays a
/// light gold. Letting go plays from there.
class AyahSeek extends StatefulWidget {
  /// The time under the strip and "Ayah 2 of 30", which opens Go to ayah.
  final bool showTimes;
  const AyahSeek({super.key, this.showTimes = true});

  @override
  State<AyahSeek> createState() => _AyahSeekState();
}

class _AyahSeekState extends State<AyahSeek> {
  int? _drag; // the ayah under the finger
  double _dragX = 0;

  int _ayahAt(double x, double width, List<int> spans) {
    final total = spans.fold<int>(0, (a, b) => a + b);
    if (total <= 0 || width <= 0) return 1;
    final at = (x / width).clamp(0.0, 0.9999) * total;
    var t = 0;
    for (var i = 0; i < spans.length; i++) {
      t += spans[i];
      if (at < t) return i + 1;
    }
    return spans.length;
  }

  void _move(double x, double width, List<int> spans) {
    final a = _ayahAt(x, width, spans);
    if (a != _drag) HapticFeedback.selectionClick();
    setState(() {
      _drag = a;
      _dragX = x.clamp(0.0, width);
    });
  }

  Future<void> _end(Playback pb) async {
    final a = _drag;
    setState(() => _drag = null);
    if (a != null && a != pb.ayah) await pb.seekToAyah(a, autoplay: pb.playing);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    return ValueListenableBuilder<Duration>(
      valueListenable: pb.surahLength,
      builder: (_, len, _) {
        final spans = pb.ayahSpans;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) => _move(d.localPosition.dx, w, spans),
              onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, w, spans),
              onHorizontalDragEnd: (_) => _end(pb),
              onHorizontalDragCancel: () => setState(() => _drag = null),
              onTapUp: (d) {
                final a = _ayahAt(d.localPosition.dx, w, spans);
                HapticFeedback.selectionClick();
                pb.seekToAyah(a, autoplay: pb.playing);
              },
              child: Semantics(
                slider: true,
                label: 'Position in surah, by ayah',
                value: 'Ayah ${pb.ayah} of ${spans.length}',
                child: SizedBox(
                  height: 30,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned.fill(
                      child: ValueListenableBuilder<double>(
                        valueListenable: pb.ayahProgress,
                        builder: (_, p, _) => CustomPaint(
                          painter: _StripPainter(
                            spans: spans,
                            current: pb.ayah,
                            progress: p,
                            drag: _drag,
                            dragX: _dragX,
                            played: c.fg.withValues(alpha: 0.62),
                            rest: c.fg.withValues(alpha: 0.2),
                            gold: c.gold,
                            thumb: c.fg,
                          ),
                        ),
                      ),
                    ),
                    if (_drag != null)
                      // Centred over the finger, its point just above the
                      // thumb, kept on the screen at the ends.
                      Positioned(
                        left: (_dragX - 50).clamp(-20.0, w - 80),
                        bottom: 39,
                        width: 100,
                        child: IgnorePointer(child: Center(child: _Bubble('Ayah $_drag'))),
                      ),
                  ]),
                ),
              ),
            );
          }),
          if (widget.showTimes)
            ValueListenableBuilder<Duration>(
              valueListenable: pb.surahPosition,
              // 24 high at least, the times centred on the "Ayah N of M" button.
              builder: (_, pos, _) => ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 24),
                child: Row(children: [
                  SizedBox(width: 64, child: Text(fmtDur(pos), style: T.ui(12, w: FontWeight.w600, color: c.fg3))),
                  Expanded(
                    child: Center(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => showJumpSheet(context, pb.surah, (a) => pb.seekToAyah(a, autoplay: true)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          child: Text('Ayah ${_drag ?? pb.ayah} of ${spans.length}',
                              style: T.ui(12.5, w: FontWeight.w700, color: _drag != null ? c.gold : c.fg)),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 64,
                    child: Text('−${fmtDur(len - pos)}', textAlign: TextAlign.right, style: T.ui(12, w: FontWeight.w600, color: c.fg3)),
                  ),
                ]),
              ),
            ),
        ]);
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  final String text;
  const _Bubble(this.text);
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: c.gold,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: Text(text, maxLines: 1, style: T.ui(13.5, w: FontWeight.w800, color: c.bg)),
      ),
      // The point, centred on the bottom edge.
      Positioned(bottom: -5, child: Transform.rotate(angle: math.pi / 4, child: Container(width: 10, height: 10, color: c.gold))),
    ]);
  }
}

class _StripPainter extends CustomPainter {
  final List<int> spans;
  final int current;
  final double progress;
  final int? drag;
  final double dragX; // where the finger is, while [drag] is set
  final Color played, rest, gold, thumb;
  _StripPainter({
    required this.spans,
    required this.current,
    required this.progress,
    required this.drag,
    required this.dragX,
    required this.played,
    required this.rest,
    required this.gold,
    required this.thumb,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final total = spans.fold<int>(0, (a, b) => a + b);
    if (total <= 0) return;
    final mid = size.height / 2;
    if (size.width / spans.length < 6) return _paintDense(canvas, size, total, mid);
    // Fine gaps between ayahs.
    final gap = math.min(2.0, size.width / spans.length * 0.3);
    var x = 0.0;
    Offset? thumbAt;
    for (var i = 0; i < spans.length; i++) {
      final a = i + 1;
      final w = size.width * spans[i] / total;
      final left = x + (i == 0 ? 0 : gap / 2), right = x + w - (i == spans.length - 1 ? 0 : gap / 2);
      x += w;
      if (right <= left) continue;
      final isCur = a == current, isDrag = a == drag;
      // While sliding, the strip fills up to the finger and the ayah playing
      // stays a thin light gold.
      final big = drag != null ? isDrag : isCur;
      final h = big ? 12.0 : 6.0;
      final color = big
          ? gold
          : isCur
              ? gold.withValues(alpha: 0.6)
              : a < (drag ?? current)
                  ? played
                  : rest;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(left, mid - h / 2, right, mid + h / 2), Radius.circular(h >= 12 ? 4 : 3)),
        Paint()..color = color,
      );
      if (big) thumbAt = Offset(drag != null ? dragX.clamp(left, right) : left + (right - left) * progress.clamp(0.0, 1.0), mid);
    }
    if (thumbAt != null) _thumb(canvas, thumbAt);
  }

  /// The thumb with a gold ring; larger while it is held.
  void _thumb(Canvas canvas, Offset at) {
    final r = drag != null ? 12.0 : 9.0;
    canvas.drawCircle(at, r + 4, Paint()..color = gold.withValues(alpha: 0.35));
    canvas.drawCircle(at, r, Paint()..color = thumb);
  }

  /// Too many ayahs to tell apart: played and coming as two bars, the
  /// current ayah (and the one dragged to) as a gold mark at least 6 wide.
  void _paintDense(Canvas canvas, Size size, int total, double mid) {
    (double, double) at(int a) {
      var x = 0.0;
      for (var i = 0; i < a - 1 && i < spans.length; i++) {
        x += size.width * spans[i] / total;
      }
      final w = a - 1 < spans.length ? size.width * spans[a - 1] / total : 0.0;
      final c = x + w / 2, half = math.max(w, 6.0) / 2;
      return ((c - half).clamp(0.0, size.width - 6), (c + half).clamp(6.0, size.width));
    }

    void bar(double l, double r, double h, Color color) {
      if (r - l < 1) return;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(l, mid - h / 2, r, mid + h / 2), Radius.circular(h >= 12 ? 4 : 3)), Paint()..color = color);
    }

    if (drag != null) {
      final (cl, cr) = at(current);
      final (dl, dr) = at(drag!);
      bar(0, dl - 2, 6, played);
      bar(dr + 2, size.width, 6, rest);
      if (current != drag) bar(cl, cr, 6, gold.withValues(alpha: 0.6));
      bar(dl, dr, 12, gold);
      _thumb(canvas, Offset(dragX.clamp(dl, dr), mid));
    } else {
      final (cl, cr) = at(current);
      bar(0, cl - 2, 6, played);
      bar(cr + 2, size.width, 6, rest);
      bar(cl, cr, 12, gold);
      _thumb(canvas, Offset(cl + (cr - cl) * progress.clamp(0.0, 1.0), mid));
    }
  }

  @override
  bool shouldRepaint(_StripPainter o) =>
      o.current != current || o.progress != progress || o.drag != drag || o.dragX != dragX || o.spans != spans || o.played != played || o.gold != gold;
}

/// For a recording without ayah timings: one bar across the whole surah.
class SurahSeek extends StatefulWidget {
  final bool showTimes;
  const SurahSeek({super.key, this.showTimes = true});
  @override
  State<SurahSeek> createState() => _SurahSeekState();
}

class _SurahSeekState extends State<SurahSeek> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.read<Playback>();
    return ValueListenableBuilder<Duration>(
      valueListenable: pb.surahLength,
      builder: (_, len, _) => ValueListenableBuilder<Duration>(
        valueListenable: pb.surahPosition,
        builder: (_, pos, _) {
          final total = len.inMilliseconds;
          final v = _drag ?? (total > 0 ? pos.inMilliseconds / total : 0.0);
          final shown = _drag != null ? Duration(milliseconds: (_drag! * total).round()) : pos;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 30,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 5,
                  activeTrackColor: c.fg,
                  thumbColor: c.fg,
                  inactiveTrackColor: c.fg.withValues(alpha: 0.16),
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7, elevation: 0, pressedElevation: 0),
                  overlayShape: SliderComponentShape.noOverlay,
                  trackShape: const RoundedRectSliderTrackShape(),
                  // Full width, so the track lines up with the text above.
                  padding: EdgeInsets.zero,
                ),
                child: Slider(
                  value: v.clamp(0.0, 1.0),
                  onChanged: total == 0 ? null : (x) => setState(() => _drag = x),
                  onChangeEnd: (x) async {
                    await pb.seekInSurah(Duration(milliseconds: (x * total).round()));
                    if (mounted) setState(() => _drag = null);
                  },
                ),
              ),
            ),
            if (widget.showTimes)
              Row(children: [
                SizedBox(width: 64, child: Text(fmtDur(shown), style: T.ui(12, w: FontWeight.w600, color: c.fg3))),
                Expanded(
                  child: Text(pb.estimated ? 'About ayah ${pb.ayah} of ${pb.info.ayahs}' : 'Audio only',
                      textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, w: FontWeight.w700, color: c.fg2)),
                ),
                SizedBox(
                  width: 64,
                  child: Text('−${fmtDur(len - shown)}', textAlign: TextAlign.right, style: T.ui(12, w: FontWeight.w600, color: c.fg3)),
                ),
              ]),
          ]);
        },
      ),
    );
  }
}
