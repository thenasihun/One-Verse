import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../state/playback.dart';
import '../../state/playlists.dart';
import '../../state/settings.dart';
import '../player_controls.dart';
import '../playlists_screen.dart';
import '../sheets.dart';
import '../study.dart';
import '../widgets/common.dart';
import '../widgets/line_icon.dart';
import '../widgets/quran_text.dart';
import 'ayah_seek.dart';

/// Reciter, Translation, Sleep and Up next, in reach of the thumb on every
/// listening view. [glass] floats it over the content with a blur.
class PlayerDock extends StatelessWidget {
  final bool glass;
  const PlayerDock({super.key, this.glass = true});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final row = Row(children: [
      _DockItem(icon: LineIcons.reciter, label: 'Reciter', onTap: () => showReciterSheet(context)),
      _DockItem(icon: LineIcons.translation, label: 'Translation', onTap: () => showTranslationQuickSheet(context)),
      const _SleepItem(),
      _DockItem(icon: LineIcons.upNext, label: 'Up next', onTap: () => showUpNextSheet(context)),
    ]);
    if (!glass) {
      return Container(
        height: 66,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
        child: row,
      );
    }
    // Tinted glass: what scrolls under it shows through, blurred.
    final radius = BorderRadius.circular(26);
    return CustomPaint(
      painter: const _OuterShadow(radius: 26),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            height: 66,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: Color.lerp(c.surface, c.raised, 0.4)!.withValues(alpha: 0.62),
              borderRadius: radius,
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            // A line of light along the inside of the top edge.
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 1 / 66, 2 / 66, 3 / 66],
                colors: [Colors.transparent, Colors.white.withValues(alpha: 0.14), Colors.white.withValues(alpha: 0.14), Colors.transparent],
              ),
            ),
            child: row,
          ),
        ),
      ),
    );
  }
}

/// A shadow around a glass box and not under it, where it would darken what
/// shows through.
class _OuterShadow extends CustomPainter {
  final double radius;
  const _OuterShadow({required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    canvas.save();
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).inflate(80))
      ..addRRect(box));
    // Blurred 16 each way, 14 down.
    canvas.drawRRect(box.shift(const Offset(0, 14)), Paint()
      ..color = const Color(0x80000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadow o) => o.radius != radius;
}

/// Sleep, or the time left on the timer, counting down each second.
class _SleepItem extends StatefulWidget {
  const _SleepItem();
  @override
  State<_SleepItem> createState() => _SleepItemState();
}

class _SleepItemState extends State<_SleepItem> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pb = context.watch<Playback>();
    final at = pb.sleepAt;
    _tick?.cancel();
    _tick = null;
    String label = pb.sleepEndOfSurah ? 'End of surah' : 'Sleep';
    if (at != null) {
      final left = at.difference(DateTime.now());
      label = fmtDur(left);
      // The next redraw lands just after the shown second changes.
      if (left > Duration.zero) {
        _tick = Timer(Duration(milliseconds: left.inMilliseconds % 1000 + 15), () {
          if (mounted) setState(() {});
        });
      }
    }
    return _DockItem(
      icon: LineIcons.sleep,
      label: label,
      lit: at != null || pb.sleepEndOfSurah,
      onTap: () => showSleepSheet(context),
    );
  }
}

class _DockItem extends StatelessWidget {
  final String icon; // line icon path data
  final String label;
  final bool lit;
  final VoidCallback onTap;
  const _DockItem({required this.icon, required this.label, this.lit = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            height: 62,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              // Lit (a sleep timer set): the icon filled, in gold.
              LineIcon(icon, size: 22, fill: lit, color: lit ? c.gold : c.fg),
              const SizedBox(height: 5),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(11.5, w: FontWeight.w700, color: lit ? c.gold : c.fg2)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The repeat, previous, play, next and speed row. [big] is the Player's.
/// Without ayah timings the buttons beside play move 15 seconds.
class TransportRow extends StatelessWidget {
  final bool big;

  /// The surah these buttons start when it is not the one loaded (the ayah
  /// list of another surah).
  final int? surah;
  const TransportRow({super.key, this.big = false, this.surah});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final s = context.watch<Settings>();
    final other = surah != null && (!pb.hasSession || pb.surah != surah);
    // Another surah plays with the chosen reciter, or its stand-in.
    final wise = other ? pb.ayahWiseWith(Playback.standInFor(s.reciter, surah!) ?? s.reciter) : pb.ayahWise;
    final repeat = wise ? s.repeat : 0;
    Widget side(Widget icon, String tip, VoidCallback? onTap) => Semantics(
          button: true,
          label: tip,
          excludeSemantics: true,
          child: Material(
            color: big ? c.fg.withValues(alpha: 0.08) : Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: big ? 54 : 48,
                height: big ? 54 : 48,
                child: IconTheme(data: IconThemeData(size: big ? 28 : 30, color: onTap == null ? c.fg3 : c.fg), child: Center(child: icon)),
              ),
            ),
          ),
        );
    final playSize = big ? 72.0 : 58.0;
    final play = Semantics(
      button: true,
      label: pb.playing && !other ? 'Pause' : 'Play',
      excludeSemantics: true,
      child: Container(
        decoration: big
            ? BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: c.gold.withValues(alpha: 0.2), spreadRadius: 6)])
            : null,
        child: Material(
          color: c.fg,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: other ? () => pb.play(surah!) : pb.toggle,
            child: SizedBox(
              width: playSize,
              height: playSize,
              child: pb.loading && !other
                  ? Padding(padding: EdgeInsets.all(playSize * 0.34), child: CircularProgressIndicator(strokeWidth: 2.4, color: c.bg))
                  : pb.playing && !other
                      ? Center(child: LineIcon(LineIcons.pause, size: playSize * 0.46, fill: true, color: c.bg))
                      : Icon(Icons.play_arrow_rounded, size: playSize * 0.52, color: c.bg),
            ),
          ),
        ),
      ),
    );
    final labelStyle = T.ui(10.5, w: FontWeight.w700, color: c.fg2);
    final repeatBtn = Semantics(
      button: true,
      label: 'Repeat ayah, ${repeatLabel(repeat)}',
      excludeSemantics: true,
      child: InkResponse(
        radius: 30,
        onTap: () => wise ? showRepeatSheet(context) : toast(context, Playback.noAyahReason(pb.reciter)),
        child: SizedBox(
          width: 52,
          height: big ? 60 : 48,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Stack(clipBehavior: Clip.none, children: [
              repeat == 0 ? LineIcon(LineIcons.repeat, size: 24, color: c.fg) : Icon(Icons.repeat_one_rounded, size: 26, color: c.gold),
              if (repeat != 0)
                Positioned(right: -12, bottom: -2, child: Text(repeat < 0 ? '∞' : '$repeat×', style: T.ui(10, w: FontWeight.w800, color: c.gold))),
            ]),
            if (big) ...[const SizedBox(height: 5), Text('Repeat', style: labelStyle)],
          ]),
        ),
      ),
    );
    final speedBtn = Semantics(
      button: true,
      label: 'Speed ${s.speed}×',
      excludeSemantics: true,
      child: InkResponse(
        radius: 30,
        onTap: () => showSpeedSheet(context),
        child: SizedBox(
          width: 52,
          height: big ? 60 : 48,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            // As wide as its label: 24 inside a 1.5 border, 7 either side.
            Container(
              height: big ? 27 : 24,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              decoration: big
                  ? BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: (s.speed == 1 ? c.fg : c.gold).withValues(alpha: 0.55), width: 1.5))
                  : null,
              child: Center(
                widthFactor: 1,
                child: Text('${s.speed == s.speed.roundToDouble() ? s.speed.toStringAsFixed(1) : s.speed}×',
                    style: T.ui(big ? 12.5 : 15, w: FontWeight.w800, color: s.speed == 1 ? c.fg : c.gold)),
              ),
            ),
            if (big) ...[const SizedBox(height: 5), Text('Speed', style: labelStyle)],
          ]),
        ),
      ),
    );
    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      repeatBtn,
      side(wise ? const _FilledIcon(LineIcons.previous) : const Skip15(forward: false), wise ? 'Previous ayah' : 'Back 15 seconds', other ? null : pb.previous),
      play,
      side(wise ? const _FilledIcon(LineIcons.next) : const Skip15(forward: true), wise ? 'Next ayah' : 'Forward 15 seconds', other ? null : pb.next),
      speedBtn,
    ]);
  }
}

/// A filled line icon, sized and coloured by the [IconTheme].
class _FilledIcon extends StatelessWidget {
  final String path;
  const _FilledIcon(this.path);
  @override
  Widget build(BuildContext context) {
    final it = IconTheme.of(context);
    return LineIcon(path, size: it.size ?? 24, fill: true, color: it.color);
  }
}

/// A circular arrow with 15 in it: back or forward 15 seconds.
class Skip15 extends StatelessWidget {
  final bool forward;
  const Skip15({super.key, required this.forward});
  @override
  Widget build(BuildContext context) {
    final it = IconTheme.of(context);
    final size = it.size ?? 24;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        Transform.flip(flipX: forward, child: Icon(Icons.replay_rounded, size: size, color: it.color)),
        Padding(
          padding: EdgeInsets.only(top: size * 0.12),
          child: Text('15', style: T.ui(size * 0.3, w: FontWeight.w800, color: it.color)),
        ),
      ]),
    );
  }
}

/// The player in short, under the ayah list and the focus view: the ayah
/// strip and the buttons, then the dock.
class CompactPlayer extends StatelessWidget {
  final int? surah; // the list's surah, when it may not be the one loaded
  const CompactPlayer({super.key, this.surah});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final other = surah != null && (!pb.hasSession || pb.surah != surah);
    return Material(
      color: c.bg,
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            decoration: BoxDecoration(color: c.surface.withValues(alpha: 0.6), border: Border(top: BorderSide(color: c.line))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!other) pb.ayahWise ? const AyahSeek(showTimes: false) : const SurahSeek(showTimes: false),
              if (pb.error != null && !other)
                Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(pb.error!, textAlign: TextAlign.center, style: T.ui(12, color: c.gold))),
              TransportRow(surah: surah),
            ]),
          ),
          const PlayerDock(glass: false),
        ]),
      ),
    );
  }
}

/// What plays next: the next ayahs, the next surah, and the playlist.
void showUpNextSheet(BuildContext context) {
  final pb = context.read<Playback>();
  showOvSheet(context, title: 'Up next', builder: (ctx) {
    final c = ctx.ov;
    final p = ctx.watch<Playback>();
    final s = ctx.watch<Settings>();
    final repo = ctx.read<QuranRepository>();
    final next = p.ayahWise ? [for (var a = p.ayah + 1; a <= p.verses.length && a <= p.ayah + 5; a++) p.verses[a - 1]] : const <VerseText>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (p.runItem != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: c.goldWash,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              child: Row(children: [
                Icon(Icons.queue_music_rounded, color: c.gold, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                      '${p.run!.name} · ${p.runIndex + 1} of ${p.run!.items.length}'
                      '${p.runIndex + 1 < p.run!.items.length ? ' · next: ${repo.surah(p.run!.items[p.runIndex + 1].surah).nameEn}' : ''}',
                      maxLines: 2,
                      style: T.ui(13, w: FontWeight.w700, color: c.fg)),
                ),
                RoundIcon(Icons.close_rounded, tooltip: 'Leave playlist', size: 34, onTap: p.stopPlaylist),
              ]),
            ),
          ),
        ),
      if (p.ayahWise) ...[
        if (next.isEmpty) Text('Last ayah of ${p.info.nameEn}.', style: T.ui(13, color: c.fg3)),
        for (final v in next)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              pb.seekToAyah(v.ayah, autoplay: true);
              Navigator.pop(ctx);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
              child: Row(children: [
                StarNumber(v.ayah, size: 34),
                const SizedBox(width: 12),
                Expanded(child: QuranText(words: v.of(s.script), script: s.script, fontSize: 18, maxLines: 1)),
              ]),
            ),
          ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: GhostButton('Go to ayah', icon: Icons.tag_rounded, expand: true, onTap: () {
              Navigator.pop(ctx);
              showJumpSheet(context, pb.surah, (a) => pb.seekToAyah(a, autoplay: true));
            }),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GhostButton(p.looping ? 'Memorising' : 'Memorise', icon: Icons.repeat_on_rounded, expand: true, color: p.looping ? c.gold : null,
                onTap: () {
              Navigator.pop(ctx);
              showLoopSheet(context);
            }),
          ),
        ]),
      ],
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: s.autoNext,
        activeTrackColor: c.gold,
        onChanged: (v) => s.update((x) => x.autoNext = v),
        title: Text('Play the next surah', style: T.ui(14, w: FontWeight.w600, color: c.fg)),
        subtitle: Text(
            p.nextSurah != null
                ? 'When ${p.info.nameEn} ends, ${repo.surah(p.nextSurah!).nameEn} starts by itself'
                : p.surah == 114
                    ? 'An-Nas is the last surah'
                    : '${s.reciter.name} recorded no surah after ${p.info.nameEn}',
            style: T.ui(12, color: c.fg3)),
      ),
      OptionRow(
        icon: Icons.playlist_add_rounded,
        title: 'Add ${p.info.nameEn} to a playlist',
        subtitle: 'The whole surah, ${p.info.ayahs} ayahs',
        trailing: Icon(Icons.chevron_right_rounded, color: c.fg3),
        onTap: () {
          Navigator.pop(ctx);
          showAddToPlaylist(context, PlaylistItem(p.surah, 1, p.info.ayahs));
        },
      ),
    ]);
  });
}
