import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/catalog.dart';
import '../../data/downloads.dart';
import '../../data/models.dart';
import '../../data/network.dart';
import '../../data/repository.dart';
import '../../state/playback.dart';
import '../../state/settings.dart';
import '../shell.dart';
import '../widgets/common.dart';
import '../widgets/line_icon.dart';

// The pieces the Library tab, a reciter's page and the download settings
// share, as on the Library board.

/// Colours of the Library board that the theme has no name for: the board's
/// own in the dark theme, the nearest theme colours in the light one.
class LibColors {
  /// A card's edge.
  final Color line;

  /// Names in the storage legend, captions on dark cards.
  final Color soft;

  /// "Free on phone", "In use", ready: green text, and its fill.
  final Color mint, green;

  /// "Saving", "Paused": light gold text.
  final Color goldText;

  /// Removing: the button, and red text.
  final Color coral, coralText;

  /// A switch that is off: its track and knob.
  final Color offTrack, offKnob;

  /// A quiet pill ("Offline").
  final Color pill;

  const LibColors._(this.line, this.soft, this.mint, this.green, this.goldText, this.coral, this.coralText, this.offTrack, this.offKnob, this.pill);

  static const _dark = LibColors._(
    Color(0x1FD6ECE2),
    Color(0xFFC3D2CB),
    Color(0xFF7FE0BC),
    Color(0xFF2FBF8F),
    Color(0xFFF0D27A),
    Color(0xFFF0715F),
    Color(0xFFF59A8C),
    Color(0xFF2A3833),
    Color(0xFF9BB1A8),
    Color(0xFF16231F),
  );

  static LibColors of(BuildContext context) {
    if (context.isDark) return _dark;
    final c = context.ov;
    return LibColors._(c.line2, c.fg2, c.emerald, c.emerald, c.gold, const Color(0xFFD9503C), const Color(0xFFB8402D), c.raised2, c.fg3, c.raised);
  }
}

/// The Complete Quran card is dark in both themes, like the card art.
const quranCardColors = [Color(0xFF1E5444), Color(0xFF0B1F19)];

/// The ink of the gold buttons on the board.
const libInk = Color(0xFF060D0B);

/// A size as the Library board writes it: "1.2 GB", "95 MB", "7.7 MB",
/// "0.3 MB"; under 0.1 MB in KB.
String libSize(int bytes) {
  const mb = 1 << 20, gb = 1 << 30;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  final m = bytes / mb;
  if (m >= 9.95) return '${m.round()} MB';
  if (m >= 0.1) return '${m.toStringAsFixed(1).replaceAll('.0', '')} MB';
  return '${(bytes / 1024).round()} KB';
}

/// Two sizes for "1.7 of about 2.6 GB": the unit once when both share it.
(String, String) libSizes(int a, int b) {
  final x = libSize(a), y = libSize(b);
  final ux = x.split(' ').last, uy = y.split(' ').last;
  return (ux == uy ? x.substring(0, x.length - ux.length - 1) : x, y);
}

/// How long a recitation plays: "20 sec", "25 min", "2 h 6 min".
String libLength(Duration d) {
  final s = d.inSeconds;
  if (s < 60) return '$s sec';
  final m = (s / 60).round();
  if (m < 60) return '$m min';
  return '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}';
}

String surahCount(int n) => n == 1 ? '1 surah' : '$n surahs';

/// "All 114 surahs", or "All 95 recorded surahs" for a reciter who did not
/// record the whole Quran.
String allSurahs(Reciter r) => r.surahCount < 114 ? 'All ${r.surahCount} recorded surahs' : 'All 114 surahs';

/// "of 95 recorded surahs" / "of 114 surahs".
String ofSurahs(Reciter r) => r.surahCount < 114 ? 'of ${r.surahCount} recorded surahs' : 'of 114 surahs';

/// A reciter's name with how the recording differs: "Sudais & Shuraim ·
/// with Urdu", "Al-Husary · Mujawwad".
String reciterLine(Reciter r) {
  if (r.alsoReads != null) return '${r.name} · with ${r.alsoReads}';
  if (r.style != 'Murattal') return '${r.name} · ${r.style}';
  return r.name;
}

/// Plays a saved surah with the reciter it was saved with, so it plays
/// offline whichever reciter was chosen before.
void playSaved(BuildContext context, String reciterId, int surah) {
  if (reciterUnavailable(context, reciterId)) return;
  final s = context.read<Settings>();
  final pb = context.read<Playback>();
  if (s.reciterId != reciterId) {
    s.update((x) => x.reciterId = reciterId);
    toast(context, 'Playing with ${reciterById(reciterId).name}, saved on this phone');
  }
  pb.play(surah);
  Nav.surah(context, surah);
}

/// A reciter the admin panel hid is not chosen or saved from the Library.
/// What is saved stays listed, so it can still be removed.
bool reciterUnavailable(BuildContext context, String reciterId) {
  final r = reciterById(reciterId);
  if (!r.hidden) return false;
  toast(context, '${r.name} is not available for now. You can still remove what is saved.');
  return true;
}

/// A card of the Library: the board's surface, a 20 radius and a fine edge.
class LibCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  const LibCard({super.key, required this.child, this.padding = EdgeInsets.zero, this.radius = 20});

  @override
  Widget build(BuildContext context) => Material(
        color: context.ov.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: LibColors.of(context).line)),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      );
}

/// The board's switch: a 48 × 28 track in a 52 × 44 tap area.
class LibSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;
  const LibSwitch({super.key, required this.value, required this.onChanged, required this.label});

  @override
  Widget build(BuildContext context) {
    final l = LibColors.of(context);
    final c = context.ov;
    return Semantics(
      container: true,
      toggled: value,
      label: label,
      button: true,
      excludeSemantics: true,
      onTap: () => onChanged(!value),
      child: InkResponse(
        radius: 26,
        onTap: () => onChanged(!value),
        child: SizedBox(
          width: 52,
          height: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 48,
              height: 28,
              decoration: BoxDecoration(color: value ? c.emerald : l.offTrack, borderRadius: BorderRadius.circular(14)),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: value ? Colors.white : l.offKnob),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How much of the Quran is saved, as a ring: [done] of [total].
class QuranRing extends StatelessWidget {
  final int done, total;
  final double size, stroke;
  final Color color, track;
  final Widget child;
  const QuranRing({super.key, required this.done, required this.total, required this.size, required this.stroke, required this.color, required this.track, required this.child});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: '$done of $total surahs saved',
        excludeSemantics: true,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _Ring(total == 0 ? 0 : (done / total).clamp(0.0, 1.0), stroke, color, track),
            child: Center(child: child),
          ),
        ),
      );
}

class _Ring extends CustomPainter {
  final double value, stroke;
  final Color color, track;
  _Ring(this.value, this.stroke, this.color, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: (size.width - stroke) / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (value > 0) canvas.drawArc(r, -math.pi / 2, math.pi * 2 * value, false, p..color = color..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_Ring o) => o.value != value || o.color != color || o.track != track || o.stroke != stroke;
}

/// A board button: [path] drawn as a line icon (filled with [fill]) beside
/// [label], on [bg].
class LibButton extends StatelessWidget {
  final String label;
  final String? path;
  final bool fill;
  final double height, iconSize, fontSize, iconStroke;
  final Color bg, fg;
  final BorderSide? side;
  final VoidCallback? onTap;
  final String? semanticsLabel;
  final EdgeInsetsGeometry padding;

  /// Fills the width it is given; false where the width is not bounded (a
  /// button beside another in a row).
  final bool expand;
  const LibButton(this.label,
      {super.key,
      this.expand = true,
      this.path,
      this.fill = false,
      this.height = 48,
      this.iconSize = 20,
      this.iconStroke = 2,
      this.fontSize = 15,
      required this.bg,
      required this.fg,
      this.side,
      this.onTap,
      this.semanticsLabel,
      this.padding = const EdgeInsets.symmetric(horizontal: 18)});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        enabled: onTap != null,
        label: semanticsLabel ?? label,
        excludeSemantics: true,
        child: Material(
          color: bg,
          shape: StadiumBorder(side: side ?? BorderSide.none),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Padding(
                padding: padding,
                child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (path != null) ...[LineIcon(path!, size: iconSize, color: fg, fill: fill, stroke: iconStroke), const SizedBox(width: 8)],
                  if (expand)
                    Flexible(
                      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                          style: T.ui(fontSize, w: FontWeight.w800, color: fg)),
                    )
                  else
                    Text(label, maxLines: 1, style: T.ui(fontSize, w: FontWeight.w800, color: fg)),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// A small tag beside a reciter's name: "In use", "Saving", "Paused".
class LibTag extends StatelessWidget {
  final String text;
  final Color bg, fg;
  const LibTag(this.text, {super.key, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 20),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        alignment: Alignment.center,
        child: Text(text, maxLines: 1, style: T.ui(11, w: FontWeight.w800, color: fg, height: 1.2)),
      );
}

/// What the complete-Quran download is doing, in one line, as on the board:
/// "Saving Al-Mulk on Wi-Fi · 1.7 of about 2.6 GB". [estimate] is the size
/// of the whole download when known.
String quranStatus(BuildContext context, {required Reciter reciter, int? estimate}) {
  final dl = context.read<Downloads>();
  final net = context.read<NetworkStatus>();
  final repo = context.read<QuranRepository>();
  final plan = dl.quranPlan;
  final bytes = dl.quranBytes;
  switch (dl.quranState) {
    case QuranState.running:
      final now = dl.quranCurrent;
      if (now == null) return 'Starting…';
      final (a, b) = libSizes(bytes, estimate ?? 0);
      return 'Saving ${repo.surah(now).nameEn} ${net.unmetered ? 'on Wi-Fi' : 'on mobile data'} · '
          '${estimate != null && estimate > bytes ? '$a of about $b' : '${libSize(bytes)} saved'}';
    case QuranState.waitingForNetwork:
      return plan!.wifiOnly && net.online
          ? 'Waiting for Wi-Fi · ${libSize(bytes)} saved. It carries on by itself on Wi-Fi.'
          : 'Waiting for a connection · ${libSize(bytes)} saved. It carries on by itself when you are back online.';
    case QuranState.paused:
      if (dl.quranError != null) return dl.quranError!;
      return 'Paused · ${libSize(bytes)} saved${estimate != null && estimate > bytes ? ', about ${libSize(estimate - bytes)} to go' : ''}';
    case QuranState.done:
    case QuranState.idle:
      return reciter.surahCount < 114
          ? 'The ${reciter.surahCount} surahs ${reciter.name} recorded, to listen anywhere without internet.'
          : 'All 114 surahs with ${reciter.name}, to listen anywhere without internet.';
  }
}

/// The one big button of a complete-Quran download that is under way:
/// Pause, Resume, or "Use mobile data" while it waits for Wi-Fi; and Cancel.
class QuranControls extends StatelessWidget {
  /// Cancel's text and edge: white on the dark card.
  final Color? cancelColor;
  const QuranControls({super.key, this.cancelColor});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final dl = context.watch<Downloads>();
    final net = context.watch<NetworkStatus>();
    final state = dl.quranState;
    final wifiWait = state == QuranState.waitingForNetwork && dl.quranPlan!.wifiOnly && net.online;
    final LibButton main;
    if (state == QuranState.running) {
      main = LibButton('Pause', path: LineIcons.pause, fill: true, bg: c.gold, fg: libInk,
          semanticsLabel: 'Pause saving the Complete Quran', onTap: dl.pauseQuran);
    } else if (wifiWait) {
      main = LibButton('Use mobile data', bg: c.gold, fg: libInk,
          semanticsLabel: 'Save the Complete Quran on mobile data', onTap: () => dl.resumeQuran(allowMobileData: true));
    } else {
      main = LibButton('Resume', path: LineIcons.play, fill: true, bg: c.gold, fg: libInk,
          semanticsLabel: 'Resume saving the Complete Quran', onTap: dl.resumeQuran);
    }
    return Row(children: [
      Expanded(child: main),
      const SizedBox(width: 10),
      LibButton('Cancel',
          expand: false,
          fontSize: 14,
          bg: Colors.transparent,
          fg: cancelColor ?? Colors.white,
          side: BorderSide(color: (cancelColor ?? Colors.white).withValues(alpha: 0.28)),
          semanticsLabel: 'Cancel saving the Complete Quran',
          onTap: dl.cancelQuran),
    ]);
  }
}
