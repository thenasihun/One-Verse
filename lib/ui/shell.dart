import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';
import '../data/board.dart' show NoticeScreen, NoticeTarget;
import '../data/offline_sync.dart';
import '../data/repository.dart';
import '../state/analytics.dart';
import '../state/app_update.dart';
import '../state/home_picks.dart';
import '../state/catalog_board.dart';
import '../state/listening_log.dart';
import '../state/news.dart';
import '../state/notice_board.dart';
import '../state/playback.dart';
import '../state/reminders.dart';
import '../state/settings.dart';
import 'screens/downloads_screen.dart';
import 'screens/home_screen.dart';
import 'screens/progress_screen.dart';
import 'screens/surahs_screen.dart';
import 'listen/dock.dart' show Skip15;
import 'listen/listen_screen.dart';
import 'listen/player_view.dart' show RecordingAvatar;
import 'stats_sheet.dart';
import 'widgets/common.dart';
import 'widgets/notice_card.dart' show openNoticeTarget;

/// Navigation helpers used across screens.
class Nav {
  /// Surah [n]: its ayah list, with the Player and Focus a switch away. A
  /// reciter without ayah timings (one file per surah) opens on the Player
  /// with the surah loaded, since the list cannot follow that recording.
  static void surah(BuildContext context, int n, {int? ayah}) {
    final pb = context.read<Playback>();
    if (!pb.ayahWiseWith(pb.reciter) && pb.reciter.has(n)) {
      if (!pb.hasSession || pb.surah != n) pb.play(n, autoplay: pb.playing);
      Navigator.of(context).push(SlideUpRoute(const ListenScreen(), name: 'listen_player'));
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'listen_list'), builder: (_) => ListenScreen(view: ListenView.list, surah: n, scrollToAyah: ayah)));
  }

  static void nowPlaying(BuildContext context) => Navigator.of(context).push(SlideUpRoute(const ListenScreen(), name: 'listen_player'));

  static void focus(BuildContext context) => Navigator.of(context).push(SlideUpRoute(const ListenScreen(view: ListenView.focus), name: 'listen_focus'));
}

class SlideUpRoute<R> extends PageRouteBuilder<R> {
  SlideUpRoute(Widget page, {String? name})
      : super(
          settings: RouteSettings(name: name),
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (_, _, _) => page,
          transitionsBuilder: (_, a, _, child) => SlideTransition(
            position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: child,
          ),
        );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;
  static final tabIndex = ValueNotifier<int>(0);

  // Whether each tab is scrolled down: the status bar then gets the page's
  // background behind it, so its icons stay readable over the content.
  final Map<int, bool> _scrolledTabs = {};
  final ValueNotifier<bool> _scrolled = ValueNotifier(false);

  bool _onScroll(ScrollUpdateNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      final down = n.metrics.pixels > 4;
      _scrolledTabs[tab] = down;
      _scrolled.value = down;
    }
    return false;
  }

  void _onTab() => setState(() {
        tab = tabIndex.value;
        showedTab(tab);
        _scrolled.value = _scrolledTabs[tab] ?? false;
      });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    tabIndex.addListener(_onTab);
    WidgetsBinding.instance.addPostFrameCallback((_) => _afterLaunch());
    _notice = context.read<Playback>().notice..addListener(_showNotice);
    CatalogBoard.instance.told.addListener(_showTold);
  }

  late final ValueNotifier<String?> _notice;

  void _showNotice() {
    final m = _notice.value;
    if (m == null || !mounted) return;
    toast(context, m);
    _notice.value = null;
  }

  /// The chosen reciter was hidden in the admin panel: said once, also when
  /// it happened before the app was on screen.
  void _showTold() {
    final told = CatalogBoard.instance.told;
    if (told.value == null || !mounted) return;
    toast(context, told.value!);
    told.value = null;
  }

  Future<void> _afterLaunch() async {
    _showTold();
    unawaited(AppUpdate.instance.check());
    unawaited(NoticeBoard.instance.check());
    unawaited(HomePicks.instance.check());
    Reminders.instance.onOpen = _openPayload;
    Reminders.instance.requestReschedule = _reschedule;
    final launch = await Reminders.instance.launchPayload();
    if (!mounted) return;
    // The mini player is the way back to what was playing: no sheet on launch.
    if (launch != null) _openPayload(launch);
    context.read<ListeningLog>().onTodayCounts = _reschedule;
    _reschedule();
    News.instance.onOpen = _openNews;
    final news = await News.instance.start();
    if (!mounted) return;
    if (news != null) _openNews(news);
    // Opened from a reminder or from news: the notice waits for the next time.
    if (launch == null && news == null) unawaited(showStatsNoticeIfDue(context));
  }

  void _openNews(NoticeTarget to) {
    if (!mounted) return;
    // A tab lies under the pages that are open, so those go first.
    if (const {NoticeScreen.surahs, NoticeScreen.progress, NoticeScreen.library}.contains(to.screen)) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
    unawaited(openNoticeTarget(context, to));
  }

  void _openPayload(String p) {
    if (News.targetOf(p) case final news?) return _openNews(news);
    if (p.startsWith('playlist:')) {
      final list = context.read<Settings>().playlistById(p.substring(9));
      if (list != null && mounted) {
        unawaited(context.read<Playback>().playPlaylist(list));
        Nav.nowPlaying(context);
      }
      return;
    }
    final parts = p.split(':');
    final n = int.tryParse(parts.first);
    if (n == null || !mounted) return;
    Nav.surah(context, n, ayah: int.tryParse(parts.length > 1 ? parts[1] : '1'));
  }

  void _reschedule() {
    final pb = context.read<Playback>();
    final s = context.read<Settings>();
    final log = context.read<ListeningLog>();
    final repo = context.read<QuranRepository>();
    unawaited(Reminders.instance.reschedule(
      s,
      continueLabel: pb.ayahWise ? 'Continue ${repo.surah(pb.surah).nameEn}, ayah ${pb.ayah}.' : 'Continue ${repo.surah(pb.surah).nameEn}.',
      continuePayload: '${pb.surah}:${pb.ayah}',
      todayCounts: log.counts(DateTime.now()),
      streak: log.currentStreak(),
    ));
    unawaited(_askForNotificationsOnce());
  }

  /// Reminders start on, so the permission is asked for once, after the first
  /// minute of listening rather than at the very first launch.
  Future<void> _askForNotificationsOnce() async {
    final s = context.read<Settings>();
    final log = context.read<ListeningLog>();
    if (!s.reminders.values.any((v) => v == true) || !log.days.values.any((d) => d.seconds >= ListeningLog.minSecondsForStreak)) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('asked_notifications') == true) return;
    await prefs.setBool('asked_notifications', true);
    await Reminders.instance.requestPermission();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final pb = context.read<Playback>();
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      pb.saveSession();
      context.read<ListeningLog>().flush();
      Analytics.instance.flush();
      _reschedule();
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(Analytics.instance.resumed());
      unawaited(AppUpdate.instance.check());
      unawaited(NoticeBoard.instance.check());
      unawaited(HomePicks.instance.check());
      unawaited(News.instance.check());
    }
    if (state == AppLifecycleState.resumed && context.read<Settings>().wifiPrefetch) {
      unawaited(context.read<OfflineSync>().run());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    tabIndex.removeListener(_onTab);
    _notice.removeListener(_showNotice);
    CatalogBoard.instance.told.removeListener(_showTold);
    _scrolled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Scaffold(
      body: Stack(children: [
        NotificationListener<ScrollUpdateNotification>(
          onNotification: _onScroll,
          child: IndexedStack(index: tab, children: const [HomeScreen(), SurahsScreen(), ProgressScreen(), DownloadsScreen()]),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: MediaQuery.paddingOf(context).top,
          child: IgnorePointer(
            child: ValueListenableBuilder<bool>(
              valueListenable: _scrolled,
              builder: (_, on, _) => AnimatedOpacity(
                opacity: on ? 0.94 : 0,
                duration: const Duration(milliseconds: 160),
                child: ColoredBox(color: c.bg),
              ),
            ),
          ),
        ),
      ]),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        const MiniPlayer(),
        _TabBar(tab: tab, onTap: (i) => tabIndex.value = i),
      ]),
    );
  }
}

void goToTab(int i) => _ShellState.tabIndex.value = i;

/// Home, Surahs, Progress and Library: the chosen tab's icon in gold on a
/// gold pill, its name in white; the others in grey.
class _TabBar extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onTap;
  const _TabBar({required this.tab, required this.onTap});

  static const _tabs = ['Home', 'Surahs', 'Progress', 'Library'];

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return DecoratedBox(
      decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
      child: Padding(
        padding: EdgeInsets.fromLTRB(10, 6, 10, bottom > 10 ? bottom : 10),
        child: Row(children: [
          for (final (i, label) in _tabs.indexed) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: Semantics(
                button: true,
                selected: i == tab,
                label: '$label, tab ${i + 1} of ${_tabs.length}',
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onTap(i),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 62),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 60,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: i == tab ? c.gold.withValues(alpha: 0.16) : c.gold.withValues(alpha: 0),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: CustomPaint(size: const Size.square(22), painter: _TabGlyph(i, i == tab ? c.gold : c.fg2, selected: i == tab)),
                      ),
                      const SizedBox(height: 4),
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(11.5, w: FontWeight.w600, color: i == tab ? c.fg : c.fg2)),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

/// The tab icons, drawn on a 24-unit grid with a 2-unit round stroke: a
/// house (filled when it is the chosen tab), an open book, a line through
/// four points, and a download circle.
class _TabGlyph extends CustomPainter {
  final int tab;
  final Color color;
  final bool selected;
  const _TabGlyph(this.tab, this.color, {required this.selected});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (tab) {
      case 0:
        final house = Path()
          ..moveTo(4, 10.5)
          ..lineTo(12, 4)
          ..lineTo(20, 10.5)
          ..lineTo(20, 19)
          ..arcToPoint(const Offset(19, 20), radius: const Radius.circular(1))
          ..lineTo(14.5, 20)
          ..lineTo(14.5, 14.5)
          ..lineTo(9.5, 14.5)
          ..lineTo(9.5, 20)
          ..lineTo(5, 20)
          ..arcToPoint(const Offset(4, 19), radius: const Radius.circular(1))
          ..close();
        if (selected) canvas.drawPath(house, Paint()..color = color);
        canvas.drawPath(house, stroke);
      case 1:
        for (final side in [1.0, -1.0]) {
          final x = side > 0 ? 3.0 : 21.0;
          canvas.drawPath(
            Path()
              ..moveTo(x, 5.5)
              ..relativeCubicTo(2.7 * side, -1, 5.7 * side, -0.7, 9 * side, 1.2)
              ..relativeLineTo(0, 12.6)
              ..relativeCubicTo(-3.3 * side, -1.9, -6.3 * side, -2.2, -9 * side, -1.2)
              ..close(),
            stroke,
          );
        }
      case 2:
        const points = [Offset(4, 18), Offset(9, 12.5), Offset(13, 15.5), Offset(20, 8)];
        canvas.drawPath(Path()..addPolygon(points, false), stroke);
        for (final p in points) {
          canvas.drawCircle(p, 1.2, stroke);
        }
      default:
        canvas.drawCircle(const Offset(12, 12), 9, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(12, 7.5)
            ..lineTo(12, 14.5)
            ..moveTo(8.8, 11.5)
            ..lineTo(12, 14.7)
            ..lineTo(15.2, 11.5)
            ..moveTo(8.5, 17.5)
            ..lineTo(15.5, 17.5),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(_TabGlyph old) => old.tab != tab || old.color != color || old.selected != selected;
}

/// The recitation in a small tile in the surah's colours, above the
/// navigation bar: tap it for the player.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final pb = context.watch<Playback>();
    final repo = context.read<QuranRepository>();
    if (!pb.hasSession || repo.surahs.isEmpty) return const SizedBox.shrink();
    final c = context.ov;
    final s = repo.surah(pb.surah);
    final r = pb.leadVoice;
    final art = artFor(pb.surah);
    final line = pb.error ?? (pb.ayahWise ? '${r.name} · Ayah ${pb.ayah} of ${s.ayahs}' : '${r.name} · full surah');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [art[0], Color.lerp(art[1], art[0], 0.15)!]),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 28, offset: Offset(0, 12))],
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Nav.nowPlaying(context),
            child: Stack(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 6, 0),
                child: Row(children: [
                  RecordingAvatar(r, size: 44),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.nameEn, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w800, color: Colors.white)),
                      const SizedBox(height: 2),
                      Text(line, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: T.ui(12, w: FontWeight.w600, color: pb.error != null ? const Color(0xFFF0D27A) : Colors.white.withValues(alpha: 0.82))),
                    ]),
                  ),
                  if (pb.loading)
                    const Padding(padding: EdgeInsets.all(13), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)))
                  else
                    Semantics(
                      button: true,
                      label: pb.playing ? 'Pause' : 'Play',
                      excludeSemantics: true,
                      child: Material(
                        color: const Color(0xFFEAF2EE),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: pb.toggle,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(pb.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 26, color: const Color(0xFF060D0B)),
                          ),
                        ),
                      ),
                    ),
                  // Without ayah timings it moves 15 seconds on.
                  IconButton(
                    onPressed: pb.next,
                    tooltip: pb.ayahWise ? 'Next ayah' : 'Forward 15 seconds',
                    iconSize: 24,
                    style: IconButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: Colors.white),
                    icon: pb.ayahWise ? const Icon(Icons.skip_next_rounded) : const Skip15(forward: true),
                  ),
                ]),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ValueListenableBuilder<Duration>(
                  valueListenable: pb.surahPosition,
                  builder: (_, _, _) => Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(widthFactor: pb.surahFraction, child: Container(height: 3, color: c.gold)),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
