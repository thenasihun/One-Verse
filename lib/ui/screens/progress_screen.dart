import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/catalog.dart';
import '../../data/repository.dart';
import '../../state/listening_log.dart';
import '../../state/news.dart';
import '../../state/playback.dart';
import '../../state/reminders.dart';
import '../../state/settings.dart';
import '../shell.dart' show Nav, goToTab;
import '../widgets/common.dart';
import '../widgets/line_icon.dart';

/// The Progress tab, as on the Progress board: the week's streak, the daily
/// goal, all-time totals, the most listened reciters and surahs, when you
/// listen, a calendar that goes back month by month, and the reminders.
class ProgressScreen extends StatefulWidget {
  /// The clock. Tests set their own day.
  final DateTime Function() now;
  const ProgressScreen({super.key, this.now = DateTime.now});
  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> with WidgetsBindingObserver {
  /// The calendar's month: 0 is this month, 1 the one before.
  int _back = 0;

  /// Whether the phone shows One Verse's notifications; null while unknown.
  bool? _allowed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_checkNotifications());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the phone's settings, or on another day.
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(_checkNotifications());
      setState(() {});
    }
  }

  Future<void> _checkNotifications() async {
    final v = await Reminders.instance.notificationsAllowed();
    if (mounted && v != _allowed) setState(() => _allowed = v);
  }

  Future<void> _allow() async {
    if (await Reminders.instance.allowNotifications()) Reminders.instance.requestReschedule?.call();
    await _checkNotifications();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final log = context.watch<ListeningLog>();
    final s = context.watch<Settings>();
    final now = widget.now();
    final top = MediaQuery.paddingOf(context).top;
    final topTint = context.isDark ? const Color(0xFF12302A) : Color.lerp(c.bg, c.emerald, 0.1)!;
    final anyOn = s.reminders.values.any((v) => v) || s.playlists.any((p) => p.remind && p.items.isNotEmpty);
    Widget side(Widget w) => Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: w);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.46], colors: [topTint, c.bg]),
      ),
      child: Column(children: [
        Container(
          // The board's 64-high bar: 10 above, the date and title centred in
          // the 54 below.
          height: top + 64,
          padding: EdgeInsets.fromLTRB(20, top + 10, 20, 0),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('${_weekdays[now.weekday - 1]}, ${now.day} ${_months[now.month - 1]}', style: T.ui(12, w: FontWeight.w600, color: c.fg2)),
                Text('Progress', style: T.display(23, color: c.fg)),
              ]),
            ),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(top: 10, bottom: 24), children: [
            side(_StreakCard(log: log, now: now, goal: s.goalMinutes)),
            const SizedBox(height: 14),
            side(_GoalCard(log: log, now: now, goal: s.goalMinutes, onChange: () => _pickGoal(context, s))),
            const SectionTitle('All time'),
            side(_AllTime(log: log)),
            const SectionTitle('Most listened', action: 'Last 30 days'),
            side(_MostListened(log: log, now: now)),
            const SizedBox(height: 14),
            side(_WhenYouListen(log: log, now: now)),
            const SizedBox(height: 14),
            side(_Calendar(log: log, now: now, goal: s.goalMinutes, back: _back, onBack: (b) => setState(() => _back = b))),
            const SectionTitle('Reminders'),
            side(_RemindersCard(
              settings: s,
              log: log,
              now: now,
              blocked: _allowed == false && anyOn,
              onAllow: _allow,
              onAsked: _checkNotifications,
              onPickTime: () => _pickTime(context, s),
            )),
          ]),
        ),
      ]),
    );
  }

  void _pickGoal(BuildContext context, Settings s) {
    showOvSheet(context, title: 'Daily goal', builder: (ctx) {
      final c = ctx.ov;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in [5, 10, 15, 20, 30, 45, 60, 90])
          OvChip('$m min', selected: s.goalMinutes == m, onTap: () {
            s.update((x) => x.goalMinutes = m);
            Reminders.instance.requestReschedule?.call();
            Navigator.pop(ctx);
          }),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('Your streak counts any day with at least one minute of listening. The goal is just for you.',
              style: T.ui(12.5, color: c.fg3, height: 1.45)),
        ),
      ]);
    });
  }

  Future<void> _pickTime(BuildContext context, Settings s) async {
    final t = await showTimePicker(context: context, initialTime: s.dailyTime);
    if (t == null) return;
    s.update((x) => x.dailyTime = t);
    Reminders.instance.requestReschedule?.call();
  }
}

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// The board's colours for the dark theme, and their light counterparts.
class _Ink {
  final Color edge, hair, divider, track, ring, softGold, dash, outside, disabled, tile, knobOff, trackOff;
  final List<Color> heat, onHeat;
  const _Ink({
    required this.edge,
    required this.hair,
    required this.divider,
    required this.track,
    required this.ring,
    required this.softGold,
    required this.dash,
    required this.outside,
    required this.disabled,
    required this.tile,
    required this.knobOff,
    required this.trackOff,
    required this.heat,
    required this.onHeat,
  });

  static _Ink of(BuildContext context) {
    final c = context.ov;
    if (context.isDark) {
      return const _Ink(
        edge: Color(0x1FD6ECE2), // rgba(214,236,226,.12)
        hair: Color(0x14D6ECE2), // .08
        divider: Color(0x1AD6ECE2), // .1
        track: Color(0x1FD6ECE2),
        ring: Color(0x24D6ECE2), // .14
        softGold: Color(0xFFF0D27A),
        dash: Color(0x33D6ECE2), // .2
        outside: Color(0xFF73887F),
        disabled: Color(0xFF4A5C55),
        tile: Color(0xFF16231F),
        knobOff: Color(0xFF9BB1A8),
        trackOff: Color(0xFF2A3833),
        heat: [Color(0xFF16231F), Color(0xFF1B4A3B), Color(0xFF1D7A5C), Color(0xFF2FBF8F)],
        onHeat: [Color(0xFF9BB1A8), Color(0xFFEAF2EE), Color(0xFFFFFFFF), Color(0xFF06140F)],
      );
    }
    return _Ink(
      edge: const Color(0x1F06281E),
      hair: const Color(0x1406281E),
      divider: const Color(0x1A06281E),
      track: const Color(0x1F06281E),
      ring: const Color(0x2406281E),
      softGold: c.gold,
      dash: const Color(0x3306281E),
      outside: c.fg3.withValues(alpha: 0.75),
      disabled: c.fg3.withValues(alpha: 0.45),
      tile: c.raised2,
      knobOff: c.fg3,
      trackOff: c.raised2,
      heat: [c.raised2, Color.lerp(c.raised2, c.emerald, 0.3)!, Color.lerp(c.raised2, c.emerald, 0.62)!, c.emerald],
      onHeat: [c.fg2, c.fg, Colors.white, Colors.white],
    );
  }
}

/// A card: the surface colour with the board's hairline edge.
class _Box extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  const _Box({required this.child, this.padding = const EdgeInsets.all(16), this.radius = 20});
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(color: context.ov.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: _Ink.of(context).edge)),
        child: child,
      );
}

/// "6.0 hours" for a screen reader, where the screen shows "6.0 h".
String _spoken(double minutes) => fmtMinutes(minutes).replaceAll(' h', ' hours').replaceAll(' min', ' minutes');

String _time(BuildContext context, int hour, int minute) =>
    MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay(hour: hour, minute: minute), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));

// ---------------------------------------------------------------- streak

/// The line under the week: how much is left to hear today.
@visibleForTesting
String streakLine({required int streak, required int heardSeconds, required int goalMinutes}) {
  const need = ListeningLog.minSecondsForStreak;
  if (heardSeconds < need) {
    final left = need - heardSeconds;
    final more = heardSeconds == 0 ? '1 minute' : left == 1 ? '1 more second' : '$left more seconds';
    return streak > 0 ? 'Listen $more today to keep your $streak-day streak.' : 'Listen $more today to start a streak.';
  }
  final goalLeft = (goalMinutes - heardSeconds / 60).ceil();
  if (goalLeft <= 0) return 'Today counts, and your daily goal is met.';
  return 'Today counts for your streak. ${goalLeft == 1 ? '1 more minute' : '$goalLeft more minutes'} for your daily goal.';
}

enum _Mark { counted, missed, open, ahead }

class _StreakCard extends StatelessWidget {
  final ListeningLog log;
  final DateTime now;
  final int goal;
  const _StreakCard({required this.log, required this.now, required this.goal});

  static const _gold = Color(0xFFE2BE4F), _light = Color(0xFFF0D27A), _ink = Color(0xFF060D0B);
  static const _short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final streak = log.currentStreak(now);
    final best = math.max(streak, log.bestStreak());
    final today = DateTime(now.year, now.month, now.day);
    final first = log.firstDay;
    return Art(
      seed: 'streak',
      colors: const [Color(0xFF1E5444), Color(0xFF0B1F19)],
      radius: BorderRadius.circular(24),
      pattern: 0.06,
      star: 14,
      stroke: 1.2,
      border: const Color(0x4DE2BE4F),
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const LineIcon(LineIcons.flame, size: 44, color: _gold, fill: true),
          const SizedBox(width: 10),
          Expanded(
            child: MergeSemantics(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    Text('$streak', style: T.display(60, color: Colors.white).copyWith(height: 0.9)),
                    const SizedBox(width: 8),
                    Text('day streak', style: T.ui(16, w: FontWeight.w700, color: Colors.white)),
                  ]),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          MergeSemantics(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0x59060D0B),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0x1FFFFFFF)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                Text('Best streak', style: T.ui(12, w: FontWeight.w600, color: const Color(0xCCFFFFFF))),
                const SizedBox(height: 2),
                Text(best == 1 ? '1 day' : '$best days', style: T.ui(17, w: FontWeight.w800, color: _light)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 18),
        Semantics(
          label: 'This week',
          container: true,
          explicitChildNodes: true,
          child: Row(children: [
            for (var i = 0; i < 7; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(child: _day(today, DateTime(today.year, today.month, today.day - (today.weekday - 1) + i), first)),
            ],
          ]),
        ),
        const SizedBox(height: 18),
        Text(streakLine(streak: streak, heardSeconds: log.secondsOn(now), goalMinutes: goal),
            style: T.ui(15, w: FontWeight.w600, color: Colors.white, height: 1.4)),
        const SizedBox(height: 12),
        const Align(alignment: Alignment.centerLeft, child: _ContinueButton()),
      ]),
    );
  }

  Widget _day(DateTime today, DateTime d, DateTime? first) {
    final isToday = d == today;
    final mark = log.counts(d)
        ? _Mark.counted
        : isToday
            ? _Mark.open
            // Before the first listen there was nothing to miss.
            : d.isAfter(today) || first == null || d.isBefore(first)
                ? _Mark.ahead
                : _Mark.missed;
    final name = isToday ? 'Today' : _weekdays[d.weekday - 1];
    final said = switch (mark) {
      _Mark.counted => '$name, counted',
      _Mark.missed => '$name, missed',
      _Mark.open => '$name, not counted yet',
      _Mark.ahead => name,
    };
    final Widget circle = switch (mark) {
      _Mark.counted => Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: _gold, shape: BoxShape.circle),
          child: const LineIcon(LineIcons.check, size: 19, color: _ink, stroke: 2.8),
        ),
      _Mark.missed => Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0x66FFFFFF), width: 1.5)),
          child: const LineIcon(LineIcons.minus, size: 16, color: Color(0xB3FFFFFF), stroke: 2.4),
        ),
      _Mark.open => const CustomPaint(
          painter: _Dashed(_light, width: 2, radius: 18, dash: 4.6, gap: 3.2),
          child: SizedBox(width: 36, height: 36, child: Center(child: LineIcon(LineIcons.flame, size: 17, color: _light, fill: true))),
        ),
      _Mark.ahead => Container(width: 36, height: 36, decoration: const BoxDecoration(color: Color(0x12FFFFFF), shape: BoxShape.circle)),
    };
    final label = isToday ? 'Today' : _short[d.weekday - 1];
    return Semantics(
      container: true,
      label: said,
      excludeSemantics: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        circle,
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label,
              maxLines: 1,
              style: T.ui(12,
                  w: isToday ? FontWeight.w800 : FontWeight.w600,
                  color: isToday
                      ? _light
                      : switch (mark) {
                          _Mark.counted => const Color(0xEBFFFFFF),
                          _Mark.missed => const Color(0xBFFFFFFF),
                          _ => const Color(0xB3FFFFFF),
                        })),
        ),
      ]),
    );
  }
}

/// "Continue Al-Mulk": the place last listened to, on the player. With
/// nothing listened to yet, the surah list.
class _ContinueButton extends StatelessWidget {
  const _ContinueButton();

  static const _ink = Color(0xFF060D0B);

  @override
  Widget build(BuildContext context) {
    final session = context.select<Playback?, (bool, int)?>((p) => p == null ? null : (p.hasSession, p.surah));
    if (session == null) return const SizedBox.shrink();
    final repo = context.read<QuranRepository>();
    final (has, n) = session;
    final resume = has && repo.surahs.isNotEmpty;
    return Material(
      color: const Color(0xFFEAF2EE),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () {
          if (!resume) return goToTab(1);
          final pb = context.read<Playback>();
          if (!pb.playing) unawaited(pb.toggle());
          Nav.nowPlaying(context);
        },
        child: Container(
          height: 44,
          padding: const EdgeInsets.fromLTRB(14, 0, 18, 0),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const LineIcon(LineIcons.playMark, size: 20, color: _ink, fill: true),
            const SizedBox(width: 6),
            Flexible(
              child: Text(resume ? 'Continue ${repo.surah(n).nameEn}' : 'Choose a surah',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(14, w: FontWeight.w800, color: _ink)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A dashed outline: a circle or a rounded box, as the board's dashed borders.
class _Dashed extends CustomPainter {
  final Color color;
  final double width, radius, dash, gap;
  const _Dashed(this.color, {required this.width, required this.radius, required this.dash, required this.gap});

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius((Offset.zero & size).deflate(width / 2), Radius.circular(math.max(0, radius - width / 2)));
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      // Whole dashes all round: the gaps share what is left.
      final n = math.max(1, (m.length / (dash + gap)).round());
      final step = m.length / n;
      for (var i = 0; i < n; i++) {
        canvas.drawPath(m.extractPath(i * step, i * step + dash), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed o) => o.color != color || o.width != width || o.radius != radius || o.dash != dash || o.gap != gap;
}

// ---------------------------------------------------------------- goal

class _GoalCard extends StatelessWidget {
  final ListeningLog log;
  final DateTime now;
  final int goal;
  final VoidCallback onChange;
  const _GoalCard({required this.log, required this.now, required this.goal, required this.onChange});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final ink = _Ink.of(context);
    final minutes = log.minutesOn(now);
    final frac = goal <= 0 ? 0.0 : (minutes / goal).clamp(0.0, 1.0);
    final left = (goal - minutes).ceil();
    final met = log.goalDays(now, goal);
    return _Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Semantics(
            container: true,
            label: '${minutes.floor()} of $goal minutes today',
            excludeSemantics: true,
            child: SizedBox(
              width: 84,
              height: 84,
              child: CustomPaint(
                painter: _Ring(frac.toDouble(), c.gold, ink.ring),
                child: Center(
                  child: SizedBox(
                    width: 60,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('${minutes.floor()}', style: T.display(26, w: FontWeight.w700, color: c.fg).copyWith(height: 1)),
                        Text('of $goal min', style: T.ui(11.5, color: c.fg2)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('Daily goal', style: T.display(17, w: FontWeight.w700, color: c.fg).copyWith(height: 1.2)),
              const SizedBox(height: 2),
              Text(left <= 0 ? 'Goal met today' : left == 1 ? '1 minute to go today' : '$left minutes to go today', style: T.ui(14, color: c.fg)),
              InkWell(
                onTap: onChange,
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Change goal', style: T.ui(13.5, w: FontWeight.w700, color: c.gold)),
                    const SizedBox(width: 4),
                    LineIcon(LineIcons.chevronRight, size: 16, color: c.gold, stroke: 2.2),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Container(height: 1, color: ink.divider),
        const SizedBox(height: 14),
        MergeSemantics(
          child: Row(children: [
            SizedBox(width: 84, child: Text('$met', textAlign: TextAlign.center, style: T.display(34, color: c.gold).copyWith(height: 1))),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(met == 1 ? 'day you met your goal' : 'days you met your goal', style: T.ui(14.5, w: FontWeight.w700, color: c.fg)),
                const SizedBox(height: 2),
                Text('in ${_months[now.month - 1]} so far', style: T.ui(12.5, color: c.fg2)),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// The goal ring: 8 wide on a 37 radius. At zero a dot marks where it starts.
class _Ring extends CustomPainter {
  final double v;
  final Color color, track;
  _Ring(this.v, this.color, this.track);
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 84;
    final o = size.center(Offset.zero);
    final r = Rect.fromCircle(center: o, radius: 37 * s);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8 * s
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (v > 0) {
      canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false, p..color = color);
    } else {
      canvas.drawCircle(Offset(o.dx, o.dy - 37 * s), 4 * s, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_Ring o) => o.v != v || o.color != color || o.track != track;
}

// ---------------------------------------------------------------- all time

/// 10912 as "10,912".
String _grouped(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

class _AllTime extends StatelessWidget {
  final ListeningLog log;
  const _AllTime({required this.log});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final ink = _Ink.of(context);
    final minutes = log.totalSeconds / 60;
    final hours = minutes / 60;
    final (time, timeLabel) = minutes < 60
        ? ('${minutes.floor()}', minutes.floor() == 1 ? 'minute listened' : 'minutes listened')
        : (hours < 100 ? hours.toStringAsFixed(1) : _grouped(hours.round()), 'hours listened');
    final ayahs = log.totalAyahs;
    final surahs = log.surahsHeard;
    final value = T.display(23, w: FontWeight.w700, color: c.fg).copyWith(height: 1.1);
    Widget tile(Widget v, String label, {String? said, Widget? below}) => Semantics(
          container: true,
          label: said,
          excludeSemantics: said != null,
          child: MergeSemantics(
            child: _Box(
              radius: 18,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: v),
                const SizedBox(height: 4),
                Text(label, style: T.ui(12.5, color: c.fg2, height: 1.3)),
                if (below != null) ...[const SizedBox(height: 8), below],
              ]),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: tile(Text(time, style: value), timeLabel)),
          const SizedBox(width: 8),
          Expanded(child: tile(Text(_grouped(ayahs), style: value), ayahs == 1 ? 'ayah heard' : 'ayahs heard')),
          const SizedBox(width: 8),
          Expanded(
            child: tile(
              Text.rich(TextSpan(text: '$surahs', children: [TextSpan(text: '/114', style: T.ui(15, w: FontWeight.w700, color: c.fg2))]), style: value),
              'surahs heard',
              said: '$surahs of 114 surahs heard in full',
              below: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: Container(
                  height: 4,
                  color: ink.ring,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(widthFactor: surahs / 114, child: Container(color: c.gold)),
                ),
              ),
            ),
          ),
        ]),
      ),
      // Until then the 0 needs saying: the log began to keep each ayah only
      // with this screen, and a surah counts once all of its ayahs are heard.
      if (surahs == 0)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('A surah counts here once you have heard each of its ayahs.', style: T.ui(12.5, color: c.fg2, height: 1.4)),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- most listened

class _MostListened extends StatelessWidget {
  final ListeningLog log;
  final DateTime now;
  const _MostListened({required this.log, required this.now});

  static final _known = {for (final r in [...reciters, ...translationVoices]) r.id};

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final repo = context.watch<QuranRepository>();
    // A reciter since removed from the app is left out, not shown as another.
    final topR = log.top('reciter', now: now).where((e) => _known.contains(e.key)).take(3).toList();
    final topS = log.top('surah', now: now).where((e) => (int.tryParse(e.key) ?? 0) >= 1 && int.parse(e.key) <= 114).take(3).toList();
    if (topR.isEmpty && topS.isEmpty) {
      return _Box(
        child: Text('The reciters and surahs you listen to most show here, for the last 30 days.', style: T.ui(13.5, color: c.fg2, height: 1.4)),
      );
    }
    String surahName(int n) => repo.surahs.isEmpty ? 'Surah $n' : repo.surah(n).nameEn;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: _TopList('Reciters', [
            for (final e in topR) (ReciterAvatar(reciterById(e.key), size: 30), reciterById(e.key).name, e.value),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _TopList('Surahs', [
            for (final e in topS) (_SurahMark(int.parse(e.key)), surahName(int.parse(e.key)), e.value),
          ]),
        ),
      ]),
    );
  }
}

class _TopList extends StatelessWidget {
  final String title;
  final List<(Widget, String, int)> rows;
  const _TopList(this.title, this.rows);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final ink = _Ink.of(context);
    final max = rows.isEmpty ? 1 : rows.first.$3;
    return _Box(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: T.ui(14, w: FontWeight.w700, color: c.fg)),
        const SizedBox(height: 2),
        for (final (i, (lead, name, seconds)) in rows.indexed)
          Semantics(
            container: true,
            label: '$name, ${_spoken(seconds / 60)}',
            excludeSemantics: true,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: i == 0 ? null : BoxDecoration(border: Border(top: BorderSide(color: ink.hair))),
              child: Row(children: [
                lead,
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: T.ui(13, w: FontWeight.w600, color: c.fg, height: 1.25)),
                    const SizedBox(height: 5),
                    Row(children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: Container(
                            height: 4,
                            color: ink.track,
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(widthFactor: max == 0 ? 0 : (seconds / max).clamp(0.0, 1.0), child: Container(color: c.gold)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(fmtMinutes(seconds / 60), style: T.ui(12, w: FontWeight.w600, color: c.fg2)),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// The surah's number in the board's gold eight-pointed star.
class _SurahMark extends StatelessWidget {
  final int n;
  const _SurahMark(this.n);
  @override
  Widget build(BuildContext context) {
    final gold = context.ov.gold;
    return SizedBox(
      width: 30,
      height: 30,
      child: CustomPaint(
        painter: _Star(gold),
        child: Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: Text('$n', maxLines: 1, style: T.ui(10.5, w: FontWeight.w800, color: gold))),
        ),
      ),
    );
  }
}

/// Two squares of 13 on a 24 grid, one turned 45°, stroked 1.3.
class _Star extends CustomPainter {
  final Color color;
  _Star(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = color;
    final sq = RRect.fromRectAndRadius(const Rect.fromLTWH(5.5, 5.5, 13, 13), const Radius.circular(1));
    canvas.drawRRect(sq, p);
    canvas.translate(12, 12);
    canvas.rotate(math.pi / 4);
    canvas.translate(-12, -12);
    canvas.drawRRect(sq, p);
  }

  @override
  bool shouldRepaint(_Star o) => o.color != color;
}

// ---------------------------------------------------------------- when you listen

/// The two-hour stretch with the most listening in [hours] (seconds in each
/// hour of the day, 0 to 23): where it starts, its share in percent, and the
/// start of the next most, apart from it (null when there is none).
@visibleForTesting
({int start, int share, int? next}) listeningPeak(List<int> hours) {
  int win(int s) => hours[s % 24] + hours[(s + 1) % 24];
  final total = hours.fold(0, (a, b) => a + b);
  var best = 0;
  for (var s = 1; s < 24; s++) {
    if (win(s) > win(best)) best = s;
  }
  int? next;
  for (var s = 0; s < 24; s++) {
    final apart = s != best && (s + 1) % 24 != best && s != (best + 1) % 24;
    if (apart && win(s) > 0 && (next == null || win(s) > win(next))) next = s;
  }
  return (start: best, share: total == 0 ? 0 : (win(best) * 100 / total).round(), next: next);
}

/// The part of the day a stretch starting at [hour] falls in: after "Most",
/// and on its own.
@visibleForTesting
(String, String) dayPart(int hour) => switch (hour) {
      < 4 => ('late at night', 'late night'),
      < 7 => ('in the early morning', 'early morning'),
      < 11 => ('in the morning', 'morning'),
      < 13 => ('around midday', 'midday'),
      < 17 => ('in the afternoon', 'afternoon'),
      < 20 => ('in the evening', 'evening'),
      _ => ('at night', 'night'),
    };

String _hour(int h, bool h24) => h24 ? '${h.toString().padLeft(2, '0')}:00' : '${h % 12 == 0 ? 12 : h % 12} ${h < 12 ? 'AM' : 'PM'}';

/// The two hours from [start]: "9 to 11 PM", "11 AM to 1 PM", "21:00 to 23:00".
@visibleForTesting
String hourSpan(int start, {bool h24 = false}) {
  final end = (start + 2) % 24;
  if (h24) return '${_hour(start, true)} to ${_hour(end, true)}';
  final same = (start < 12) == (end < 12);
  return same ? '${start % 12 == 0 ? 12 : start % 12} to ${_hour(end, false)}' : '${_hour(start, false)} to ${_hour(end, false)}';
}

class _WhenYouListen extends StatelessWidget {
  final ListeningLog log;
  final DateTime now;
  const _WhenYouListen({required this.log, required this.now});

  /// Days with listening before the screen says when.
  static const minDays = 3;

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final ink = _Ink.of(context);
    final h24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final hours = log.hourTotals(now: now);
    final title = Text('When you listen', style: T.display(17, w: FontWeight.w700, color: c.fg).copyWith(height: 1.2));
    if (log.daysWithHours(now: now) < minDays) {
      return _Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          title,
          const SizedBox(height: 6),
          Text('Listen for a few days to see when you listen.', style: T.ui(14, color: c.fg2, height: 1.4)),
        ]),
      );
    }
    final peak = listeningPeak(hours);
    final next = peak.next;
    final most = hours.reduce(math.max);
    bool inside(int? start, int h) => start != null && (h == start || h == (start + 1) % 24);
    final share = peak.share >= 100 ? 'All of your listening in the last 30 days.' : '${peak.share}% of your listening in the last 30 days.';
    final also = next == null ? '' : ' Next most: ${dayPart(next).$2}, ${hourSpan(next, h24: h24)}.';
    final said = 'Listening by hour of the day. Highest at ${_hour(peak.start, h24)} and ${_hour((peak.start + 1) % 24, h24)}'
        '${next == null ? '' : ', then ${_hour(next, h24)} and ${_hour((next + 1) % 24, h24)}'}.';
    return _Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        title,
        const SizedBox(height: 6),
        Text('Most ${dayPart(peak.start).$1}, ${hourSpan(peak.start, h24: h24)}', style: T.ui(15, w: FontWeight.w700, color: ink.softGold)),
        const SizedBox(height: 2),
        Text('$share$also', style: T.ui(12.5, color: c.fg2, height: 1.4)),
        const SizedBox(height: 14),
        Semantics(
          container: true,
          label: said,
          excludeSemantics: true,
          child: SizedBox(
            height: 72,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var h = 0; h < 24; h++) ...[
                if (h > 0) const SizedBox(width: 3),
                Expanded(
                  child: Container(
                    height: hours[h] == 0 ? 3 : math.max(4.0, hours[h] / most * 72),
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(3), bottom: Radius.circular(1)),
                      color: inside(peak.start, h)
                          ? c.gold
                          : inside(next, h)
                              ? c.gold.withValues(alpha: 0.55)
                              : hours[h] == 0
                                  ? ink.divider
                                  : c.fg.withValues(alpha: 0.26),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: Row(children: [
            for (final h in [0, 6, 12, 18]) Expanded(child: Text(_hour(h, h24), style: T.ui(11.5, w: FontWeight.w600, color: c.fg3))),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- calendar

class _Calendar extends StatelessWidget {
  final ListeningLog log;
  final DateTime now;
  final int goal;

  /// Months back from this one.
  final int back;
  final ValueChanged<int> onBack;
  const _Calendar({required this.log, required this.now, required this.goal, required this.back, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final ink = _Ink.of(context);
    final today = DateTime(now.year, now.month, now.day);
    final first = log.firstDay;
    // As far back as the first month with listening.
    final furthest = first == null ? 0 : math.max(0, (now.year - first.year) * 12 + now.month - first.month);
    final b = back.clamp(0, furthest);
    final month = DateTime(now.year, now.month - b, 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = month.weekday - 1;
    final before = DateTime(month.year, month.month, 0).day;
    final met = log.goalDays(month, goal);
    Widget arrow(String path, String tip, VoidCallback? onTap) => IconButton(
          onPressed: onTap,
          tooltip: tip,
          style: IconButton.styleFrom(
            fixedSize: const Size(44, 44),
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
            side: BorderSide(color: c.line2),
            foregroundColor: c.fg,
            disabledForegroundColor: ink.disabled,
          ),
          icon: LineIcon(path, size: 20, stroke: 2.2),
        );

    Widget cell(int i) {
      final d = i - lead + 1;
      if (d < 1 || d > days) {
        return Container(
          height: 40,
          alignment: Alignment.center,
          child: ExcludeSemantics(child: Text('${d < 1 ? before + d : d - days}', style: T.ui(13, w: FontWeight.w600, color: ink.outside))),
        );
      }
      final date = DateTime(month.year, month.month, d);
      final future = date.isAfter(today);
      final isToday = date == today;
      final secs = future ? 0 : log.secondsOn(date);
      final v = secs / 60;
      final level = v >= 25 ? 3 : v >= 10 ? 2 : v >= 1 ? 1 : 0;
      final goalMet = !future && secs >= goal * 60;
      final ayahs = log.days[dayKey(date)]?.ayahs ?? 0;
      final name = '$d ${_months[month.month - 1]}';
      final label = future
          ? name
          : '$name: ${secs == 0 ? 'no listening' : _spoken(v)}${isToday ? ' so far' : ''}'
              '${ayahs > 0 ? ', ${ayahs == 1 ? '1 ayah' : '$ayahs ayahs'}' : ''}${goalMet ? ', goal met' : ''}';
      Widget box = Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: future ? Colors.transparent : ink.heat[level],
          borderRadius: BorderRadius.circular(10),
          border: isToday ? Border.all(color: c.gold, width: 2) : null,
        ),
        child: Text('$d', style: T.ui(13, w: FontWeight.w600, color: future ? ink.onHeat[0] : ink.onHeat[level])),
      );
      if (future) box = CustomPaint(painter: _Dashed(ink.dash, width: 1, radius: 10, dash: 3, gap: 2.5), child: box);
      return Semantics(
        container: true,
        label: label,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: Stack(clipBehavior: Clip.none, children: [
            box,
            if (goalMet)
              Positioned(
                top: 2.5,
                right: 2.5,
                child: Container(
                  width: 10,
                  height: 10,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
                  child: Container(width: 7, height: 7, decoration: BoxDecoration(color: c.gold, shape: BoxShape.circle)),
                ),
              ),
          ]),
        ),
      );
    }

    final legend = T.ui(12, w: FontWeight.w600, color: c.fg2);
    return _Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: MergeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${_months[month.month - 1]} ${month.year}', style: T.display(17, w: FontWeight.w700, color: c.fg).copyWith(height: 1.2)),
                Text('${met == 1 ? '1 day' : '$met days'} goal met · ${fmtMinutes(log.monthSeconds(month) / 60)}', style: T.ui(12.5, color: c.fg2)),
              ]),
            ),
          ),
          const SizedBox(width: 6),
          arrow(LineIcons.chevronLeft, 'Previous month', b >= furthest ? null : () => onBack(b + 1)),
          const SizedBox(width: 6),
          arrow(LineIcons.chevronRight, 'Next month', b == 0 ? null : () => onBack(b - 1)),
        ]),
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: Row(children: [
            for (final (i, l) in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'].indexed) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(child: Text(l, textAlign: TextAlign.center, style: T.ui(11.5, w: FontWeight.w700, color: c.fg3))),
            ],
          ]),
        ),
        const SizedBox(height: 6),
        // Six weeks always, so the card keeps its height from month to month.
        for (var w = 0; w < 6; w++) ...[
          if (w > 0) const SizedBox(height: 5),
          Row(children: [
            for (var i = 0; i < 7; i++) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(child: cell(w * 7 + i)),
            ],
          ]),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Less', style: legend),
            for (final h in ink.heat) ...[
              const SizedBox(width: 4),
              Container(width: 12, height: 12, decoration: BoxDecoration(color: h, borderRadius: BorderRadius.circular(3))),
            ],
            const SizedBox(width: 4),
            Text('More', style: legend),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 7, height: 7, decoration: BoxDecoration(color: c.gold, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text('Goal met', style: legend),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: c.gold, width: 2)),
            ),
            const SizedBox(width: 5),
            Text('Today', style: legend),
          ]),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- reminders

/// When a reminder comes: "Today at 8:00 PM", "Tomorrow at 9:30 PM",
/// "Friday 1 January at 7:15 AM".
String _when(BuildContext context, DateTime w, DateTime now) {
  final days = DateTime.utc(w.year, w.month, w.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final at = _time(context, w.hour, w.minute);
  if (days == 0) return 'Today at $at';
  if (days == 1) return 'Tomorrow at $at';
  return '${_weekdays[w.weekday - 1]} ${w.day} ${_months[w.month - 1]} at $at';
}

class _RemindersCard extends StatelessWidget {
  final Settings settings;
  final ListeningLog log;
  final DateTime now;
  final bool blocked;
  final VoidCallback onAllow, onPickTime;

  /// After a switch asked for the permission: look again.
  final VoidCallback onAsked;
  const _RemindersCard({
    required this.settings,
    required this.log,
    required this.now,
    required this.blocked,
    required this.onAllow,
    required this.onAsked,
    required this.onPickTime,
  });

  static const _coral = Color(0xFFF0715F);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final ink = _Ink.of(context);
    final s = settings;
    final next = nextReminder(s, now: now, todayCounts: log.counts(now), streak: log.currentStreak(now));
    final rows = [
      ('daily', LineIcons.bell, false, 'Daily reminder', 'Every day, opens where you left off'),
      ('streak', LineIcons.flame, true, 'Before your streak breaks', '${_time(context, 20, 0)}, only when today has not counted yet'),
      ('kahf', LineIcons.star, false, 'Al-Kahf on Friday', 'Friday ${_time(context, 7, 15)}'),
      ('mulk', LineIcons.sleep, false, 'Al-Mulk before sleep', '${_time(context, 22, 30)} every night'),
      ('special', LineIcons.sparkles, false, 'Special days', 'Ramadan, the last ten nights, Arafah, both Eids and Ashura'),
    ];
    final daily = _time(context, s.dailyTime.hour, s.dailyTime.minute);
    final chip = TextPainter(
      text: TextSpan(text: daily, style: T.ui(13.5, w: FontWeight.w800)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return _Box(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (blocked)
          Semantics(
            liveRegion: true,
            container: true,
            child: Container(
              margin: const EdgeInsets.fromLTRB(0, 12, 0, 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x1FF0715F),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0x6BF0715F)),
              ),
              child: Row(children: [
                const LineIcon(LineIcons.bellOff, size: 22, color: _coral),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text('Notifications blocked', style: T.ui(14, w: FontWeight.w700, color: c.fg)),
                    const SizedBox(height: 2),
                    Text("Reminders can't reach you until you allow them.",
                        style: T.ui(12.5, color: context.isDark ? const Color(0xFFC3D2CB) : c.fg2, height: 1.35)),
                  ]),
                ),
                const SizedBox(width: 10),
                Material(
                  color: _coral,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: onAllow,
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      child: Text('Turn on', style: T.ui(14, w: FontWeight.w800, color: const Color(0xFF1A0B08))),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        for (final (k, icon, fill, title, sub) in rows)
          _ReminderRow(
            icon: icon,
            fill: fill,
            title: title,
            subtitle: sub,
            on: s.reminders[k] == true,
            trailingWidth: chip.width + 22,
            trailing: k != 'daily'
                ? null
                : Semantics(
                    container: true,
                    button: true,
                    label: 'Daily reminder time, $daily',
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: onPickTime,
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          widthFactor: 1,
                          child: Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: (context.isDark ? const Color(0xFFE2BE4F) : c.gold).withValues(alpha: 0.45)),
                            ),
                            child: Center(widthFactor: 1, child: Text(daily, maxLines: 1, style: T.ui(13.5, w: FontWeight.w800, color: ink.softGold))),
                          ),
                        ),
                      ),
                    ),
                  ),
            onChanged: (v) async {
              if (v && !await Reminders.instance.requestPermission()) {
                if (context.mounted) toast(context, 'Notifications are blocked for One Verse. Allow them in the phone\'s settings to get reminders.');
                onAsked();
                return;
              }
              s.update((x) => x.reminders = {...x.reminders, k: v});
              Reminders.instance.requestReschedule?.call();
              if (v) onAsked();
            },
          ),
        ListenableBuilder(
          listenable: News.instance,
          builder: (context, _) => !News.instance.available
              ? const SizedBox.shrink()
              : _ReminderRow(
                  icon: LineIcons.news,
                  title: 'News from One Verse',
                  subtitle: 'Now and then, about the app and what is new in it',
                  on: News.instance.on,
                  onChanged: (v) async {
                    if (await News.instance.turn(v) || !context.mounted) return;
                    toast(context, 'The phone blocks news from One Verse. Allow it in the phone\'s settings, under notifications.');
                  },
                ),
        ),
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 16),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: c.goldWash, borderRadius: BorderRadius.circular(12)),
                child: LineIcon(LineIcons.clock, size: 20, color: c.gold),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Next reminder', style: T.ui(12.5, w: FontWeight.w600, color: c.fg2)),
                  const SizedBox(height: 1),
                  Text(next == null ? 'No reminders are on' : _when(context, next.when, now), style: T.ui(14.5, w: FontWeight.w700, color: c.fg, height: 1.35)),
                  const SizedBox(height: 1),
                  Text(next == null ? 'Turn one on above' : next.what, style: T.ui(12.5, color: c.fg2)),
                ]),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _ReminderRow extends StatelessWidget {
  final String icon;
  final bool fill;
  final String title, subtitle;
  final bool on;
  final ValueChanged<bool> onChanged;
  final Widget? trailing;

  /// How wide [trailing] is: where it would leave no room for the title on
  /// one line, it goes under the subtitle.
  final double trailingWidth;
  const _ReminderRow(
      {required this.icon, this.fill = false, required this.title, required this.subtitle, required this.on, required this.onChanged, this.trailing, this.trailingWidth = 0});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final ink = _Ink.of(context);
    return InkWell(
      // The switch says it; the whole row is a larger place to tap it.
      excludeFromSemantics: true,
      onTap: () => onChanged(!on),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: ink.hair))),
        child: LayoutBuilder(builder: (context, box) {
          final titleStyle = T.ui(14.5, w: FontWeight.w600, color: c.fg);
          final titleWidth = trailing == null
              ? 0.0
              : (TextPainter(text: TextSpan(text: title, style: titleStyle), textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context))..layout()).width;
          // Icon, switch and the gaps take 38 + 12 + 12 + 52.
          final inline = trailing == null || box.maxWidth - 114 - 12 - trailingWidth >= titleWidth;
          return Row(children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: ink.tile, borderRadius: BorderRadius.circular(12)),
              child: LineIcon(icon, size: 20, color: c.gold, fill: fill),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: titleStyle),
                const SizedBox(height: 1),
                Text(subtitle, style: T.ui(12.5, color: c.fg2, height: 1.35)),
                if (!inline) trailing!,
              ]),
            ),
            if (inline && trailing != null) ...[const SizedBox(width: 12), trailing!],
            const SizedBox(width: 12),
            // The board's 48 × 28 switch: Material's, a little smaller.
            Semantics(
              label: title,
              child: SizedBox(
                width: 52,
                height: 44,
                child: Center(
                  child: Transform.scale(
                    scale: 28 / 32,
                    child: Switch(
                      value: on,
                      onChanged: onChanged,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      thumbColor: WidgetStatePropertyAll(on ? Colors.white : ink.knobOff),
                      trackColor: WidgetStatePropertyAll(on ? c.emerald : ink.trackOff),
                      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
                      // One knob size, on or off, as on the board.
                      thumbIcon: const WidgetStatePropertyAll(Icon(null)),
                    ),
                  ),
                ),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}
