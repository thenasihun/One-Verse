import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../data/recommend.dart';
import '../../data/repository.dart';
import '../../data/tafsir.dart' show tafsirById;
import '../../state/home_picks.dart';
import '../../state/listening_log.dart';
import '../../state/playback.dart';
import '../../state/playlists.dart';
import '../../state/settings.dart';
import '../player_controls.dart' show OptionRow;
import '../playlists_screen.dart';
import '../sheets.dart';
import '../stats_sheet.dart';
import '../shell.dart';
import '../study.dart';
import '../widgets/common.dart';
import '../widgets/line_icon.dart';
import '../widgets/notice_card.dart';
import '../widgets/quran_text.dart';
import '../widgets/update_card.dart';
import 'about_screen.dart';
import 'surahs_screen.dart' show surahsFilter;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final repo = context.watch<QuranRepository>();
    final settings = context.watch<Settings>();
    final log = context.watch<ListeningLog>();
    if (repo.surahs.isEmpty) return const SizedBox();
    final top = MediaQuery.paddingOf(context).top;
    // Rows of fixed height grow with the phone's text size.
    final grow = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final shown = [
      for (final id in settings.favReciters.reversed) reciterById(id),
      ...reciters.where((r) => !settings.isFavReciter(r.id)),
    ].where((r) => !r.hidden).take(14).toList();

    final topTint = context.isDark ? const Color(0xFF12302A) : Color.lerp(c.bg, c.emerald, 0.1)!;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.46], colors: [topTint, c.bg]),
      ),
      child: Column(children: [
      Container(
        // The design's 64-high bar: 10 above, the greeting and buttons centred
        // in the 54 below.
        height: top + 64,
        padding: EdgeInsets.fromLTRB(20, top + 10, 10, 0),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('Assalamu Alaikum', style: T.ui(12, w: FontWeight.w600, color: c.fg2)),
              Text('One Verse', style: T.display(23, color: c.fg)),
            ]),
          ),
          RoundIcon.line(LineIcons.search, tooltip: 'Find a surah', size: 44, iconSize: 23, onTap: () async {
            final n = await showSurahPicker(context, title: 'Find a surah');
            if (n != null && context.mounted) Nav.surah(context, n);
          }),
          RoundIcon.line(LineIcons.sliders, tooltip: 'Settings', size: 44, iconSize: 23, onTap: () => _showSettings(context)),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(top: 10, bottom: 24), children: [
      const UpdateCard(),
      const NoticeCard(),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: _VerseOfDay()),
      Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 0), child: _TodayCard(log: log, goal: settings.goalMinutes)),
      const SectionTitle('For this moment'),
      SizedBox(
        height: 140,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          scrollDirection: Axis.horizontal,
          children: [
            for (final p in Recommender(context.watch<HomePicks?>()?.lists).picksFor(DateTime.now(), recent: {
              for (final e in log.top('surah', daysBack: 7)) int.tryParse(e.key) ?? 0,
            }))
              Padding(padding: const EdgeInsets.only(right: 10), child: SizedBox(width: 176, child: _MomentCard(p))),
          ],
        ),
      ),
      if (settings.favSurahs.isNotEmpty) ...[
        SectionTitle('Your favourites', action: '${settings.favSurahs.length}', actionLabel: 'See all ${settings.favSurahs.length} favourite surahs', onAction: () {
          surahsFilter.value = 'fav';
          goToTab(1);
        }),
        SizedBox(
          height: 28 + 84 * grow,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: settings.favSurahs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) => SizedBox(width: 168, child: _SurahTile(repo.surah(settings.favSurahs[settings.favSurahs.length - 1 - i]))),
          ),
        ),
      ],
      SectionTitle('Your playlists', action: settings.playlists.isEmpty ? 'Create' : 'See all', onAction: () => PlaylistsScreen.open(context)),
      SizedBox(
        height: 20 + 64 * grow,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          scrollDirection: Axis.horizontal,
          children: [
            for (final p in settings.playlists) ...[_PlaylistTile(p), const SizedBox(width: 10)],
            if (settings.playlists.isEmpty)
              for (final (name, items, _) in playlistTemplates.take(3)) ...[
                _PlaylistTile(null, name: name, subtitle: items.map((it) => repo.surah(it.surah).nameEn).join(' · ')),
                const SizedBox(width: 10),
              ],
          ],
        ),
      ),
      if (settings.bookmarks.isNotEmpty) ...[
        SectionTitle('Bookmarks', action: 'See all', onAction: () => BookmarksScreen.open(context)),
        SizedBox(
          height: 24 + 60 * grow,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: settings.bookmarks.length.clamp(0, 8),
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) => _BookmarkTile(settings.bookmarks[i]),
          ),
        ),
      ],
      SectionTitle('Reciters', action: 'See all', onAction: () => showReciterSheet(context)),
      // Favourite reciters first, then the best known.
      SizedBox(
        height: 92 + 52 * grow,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          scrollDirection: Axis.horizontal,
          itemCount: shown.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) {
            final r = shown[i];
            final on = r.id == settings.reciterId;
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                settings.update((x) => x.reciterId = r.id);
                pb.reload();
                toast(context, 'Now reciting: ${r.name}');
              },
              child: SizedBox(
                width: 92,
                child: Column(children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? c.gold : Colors.transparent, width: 2)),
                    child: ReciterAvatar(r, size: 72),
                  ),
                  const SizedBox(height: 8),
                  Text(r.name,
                      maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: T.ui(12.5, w: FontWeight.w600, color: c.fg, height: 1.2)),
                  Text(r.syncLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.ui(11, w: FontWeight.w400, color: r.hasWordSync || r.hasAyahSync ? c.emerald : c.fg3)),
                ]),
              ),
            );
          },
        ),
      ),
      SectionTitle('Start here', action: 'All 114', actionLabel: 'All 114 surahs', onAction: () => goToTab(1)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          // Without this the grid adds the status bar's height on top: the
          // blank band under "Start here".
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.5 / grow,
          children: [
            for (final n in [1, 18, 36, 55, 67, 2])
              _SurahTile(repo.surah(n)),
          ],
        ),
      ),
        ]),
      ),
      ]),
    );
  }
}

/// Settings, gathered behind the button at the top of Home.
void _showSettings(BuildContext context) {
  showOvSheet(context, title: 'Settings', builder: (ctx) {
    final c = ctx.ov;
    Widget row(IconData icon, String title, String sub, VoidCallback go) => OptionRow(
          icon: icon,
          title: title,
          subtitle: sub,
          trailing: Icon(Icons.chevron_right_rounded, color: c.fg3),
          onTap: () {
            Navigator.pop(ctx);
            go();
          },
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(Icons.text_fields_rounded, 'Script and reading', 'Madani, IndoPak, Tajweed colours · text size · theme', () => showDisplaySheet(context)),
      row(Icons.notifications_none_rounded, 'Reminders and daily goal', 'In Progress: daily reminder, Friday Al-Kahf, goal minutes', () => goToTab(2)),
      row(Icons.download_for_offline_outlined, 'Downloads and storage', 'In Library: saved surahs, the complete Quran, space used', () => goToTab(3)),
      row(Icons.shield_outlined, 'Privacy and statistics', 'What is counted, turn it off, delete it', () => showStatsSheet(context)),
      row(Icons.info_outline_rounded, 'About and credits', 'Reciters, sources and licences', () => Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'about'), builder: (_) => const AboutScreen()))),
    ]);
  });
}

/// The tiles' star lattice and edge.
const _tilePattern = 0.07;
const _tileEdge = Color(0x1AFFFFFF);
const _tileMuted = Color(0xBFFFFFFF); // white at 75%

class _MomentCard extends StatelessWidget {
  final Pick m;
  const _MomentCard(this.m);

  IconData get icon => switch (m.kind) {
        'special' => Icons.auto_awesome_rounded,
        'month' => Icons.calendar_month_rounded,
        'friday' => Icons.star_rounded,
        'morning' => Icons.wb_sunny_rounded,
        'day' => Icons.light_mode_rounded,
        'evening' => Icons.wb_twilight_rounded,
        'night' => Icons.nightlight_round,
        _ => Icons.explore_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final pb = context.read<Playback>();
    return GestureDetector(
      onTap: () {
        if (m.passage) {
          // A passage plays as a one-item playlist, so it stops at its end.
          pb.playPlaylist(Playlist(id: 'pick-${m.key}', name: m.title, items: [PlaylistItem(m.surah, m.from, m.to)]));
          Nav.surah(context, m.surah, ayah: m.from);
        } else {
          pb.play(m.surah);
          Nav.surah(context, m.surah);
        }
      },
      child: Art(
        seed: m.surah,
        radius: BorderRadius.circular(18),
        padding: const EdgeInsets.all(14),
        pattern: _tilePattern,
        cell: 44,
        star: 11,
        stroke: 1.1,
        border: _tileEdge,
        child: SizedBox(
          height: 112,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Row(children: [
              Icon(icon, size: 14, color: _tileMuted),
              const SizedBox(width: 6),
              // Some days' kickers are long: at a large text size one ends in
              // "…" rather than run past the tile.
              Flexible(
                child: Text(m.kicker.toUpperCase(),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: T.label(_tileMuted).copyWith(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1)),
              ),
            ]),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: Colors.white, height: 1.2)),
              const SizedBox(height: 3),
              if (m.passage) Text('${m.surah}:${m.from}${m.to > m.from ? '–${m.to}' : ''}', style: T.ui(11, w: FontWeight.w700, color: Colors.white)),
              Text(m.why, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(11.5, w: FontWeight.w400, color: _tileMuted, height: 1.3)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _SurahTile extends StatelessWidget {
  final SurahInfo s;
  const _SurahTile(this.s);
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Nav.surah(context, s.number),
      child: Art(
        seed: s.number,
        radius: BorderRadius.circular(18),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        pattern: _tilePattern,
        cell: 44,
        star: 11,
        stroke: 1.1,
        border: _tileEdge,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(s.nameArPlain, textAlign: TextAlign.right, style: T.kufi(22, color: Colors.white)),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.nameEn, style: T.ui(14.5, w: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 1),
            Text('${s.meaning} · ${s.ayahs} ayahs', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(11.5, w: FontWeight.w400, color: _tileMuted)),
          ]),
        ]),
      ),
    );
  }
}

class _VerseOfDay extends StatefulWidget {
  const _VerseOfDay();
  @override
  State<_VerseOfDay> createState() => _VerseOfDayState();
}

class _VerseOfDayState extends State<_VerseOfDay> {
  Future<(VerseText, String)>? _future;
  String? _forKey;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<QuranRepository>();
    final settings = context.watch<Settings>();
    final (n, a) = Recommender(context.watch<HomePicks?>()?.lists).verseOfTheDay(DateTime.now());
    // A new verse after midnight, a new translation, or a retry.
    final key = '$n:$a:${settings.translationId}';
    if (_future == null || _forKey != key) {
      _forKey = key;
      _future = () async {
        final w = await repo.words(n);
        final t = await repo.translation(settings.translationId, n);
        return (w[a - 1], t[a - 1]);
      }();
    }
    final info = repo.surah(n);
    final marked = settings.bookmarkOf(n, a) != null;
    const ink = Colors.white, gold = Color(0xFFF0D27A);
    return Semantics(
      container: true,
      label: 'Verse of the day, ${info.nameEn} $n:$a',
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: const Color(0x4DE2BE4F))),
        child: Art(
          seed: n,
          colors: const [Color(0xFF1E5444), Color(0xFF0B1F19)],
          radius: BorderRadius.circular(24),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          pattern: 0.06,
          star: 14,
          stroke: 1.2,
          child: FutureBuilder<(VerseText, String)>(
            future: _future,
            builder: (context, snap) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('VERSE OF THE DAY', style: T.label(gold).copyWith(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.15))),
                Text('${info.nameEn} · $n:$a', style: T.ui(12, w: FontWeight.w700, color: ink.withValues(alpha: 0.85))),
              ]),
              const SizedBox(height: 8),
              if (snap.hasData) ...[
                QuranText(words: snap.data!.$1.of(settings.script), script: settings.script, fontSize: 21, ayahNumber: a, color: ink),
                const SizedBox(height: 8),
                TranslationText(snap.data!.$2, repo.translationById(settings.translationId), size: 13.5, color: ink.withValues(alpha: 0.9)),
              ] else
                SizedBox(
                  height: 90,
                  child: Center(
                    child: snap.hasError
                        ? TextButton.icon(
                            onPressed: () => setState(() => _future = null),
                            icon: const Icon(Icons.refresh_rounded, color: ink),
                            label: Text('Connect once to load today\'s verse · Try again', style: T.ui(13, color: ink.withValues(alpha: 0.85))),
                          )
                        : const CircularProgressIndicator(strokeWidth: 2, color: ink),
                  ),
                ),
              const SizedBox(height: 12),
              Row(children: [
                Material(
                  color: const Color(0xFFEAF2EE),
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () {
                      context.read<Playback>().playAyah(n, a);
                      Nav.focus(context);
                    },
                    child: const Padding(
                      padding: EdgeInsets.fromLTRB(14, 0, 18, 0),
                      child: SizedBox(
                        height: 44,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.play_arrow_rounded, size: 20, color: Color(0xFF060D0B)),
                          SizedBox(width: 6),
                          Text('Listen', style: TextStyle(fontFamily: AppFonts.ui, fontSize: 14, fontWeight: FontWeight.w800, color: Color(0xFF060D0B))),
                        ]),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: Colors.transparent,
                  shape: StadiumBorder(side: BorderSide(color: ink.withValues(alpha: 0.35))),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => shareAyah(context, n, a),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(height: 44, child: Center(child: Text('Share', style: T.ui(14, w: FontWeight.w700, color: ink)))),
                    ),
                  ),
                ),
                const Spacer(),
                RoundIcon(marked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                    tooltip: marked ? 'Bookmarked' : 'Bookmark verse', size: 44, color: gold, onTap: () => onBookmarkTap(context, n, a)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _BookmarkTile extends StatelessWidget {
  final Bookmark b;
  const _BookmarkTile(this.b);
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final info = context.read<QuranRepository>().surah(b.surah);
    return SizedBox(
      width: 190,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          // A tafseer opens in the same book at the same ayah.
          onTap: () => openBookmark(context, b),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Row(children: [
                Icon(b.isTafsir ? Icons.menu_book_rounded : Icons.bookmark_rounded, size: 16, color: c.gold),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('${b.isTafsir ? 'Tafseer · ' : ''}${info.nameEn} ${b.surah}:${b.ayah}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(13.5, w: FontWeight.w700, color: c.fg)),
                ),
              ]),
              const SizedBox(height: 4),
              Text(b.note.isNotEmpty ? b.note : b.isTafsir ? tafsirById(b.book).name : info.meaning,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(12, color: c.fg2)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  final Playlist? p;
  final String? name, subtitle;
  const _PlaylistTile(this.p, {this.name, this.subtitle});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final repo = context.read<QuranRepository>();
    final list = p;
    return SizedBox(
      width: 200,
      child: Material(
        color: list == null ? c.surface : c.goldWash,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: list == null ? c.line : c.gold.withValues(alpha: 0.4))),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            if (list == null) return PlaylistsScreen.open(context);
            context.read<Playback>().playPlaylist(list);
            Nav.nowPlaying(context);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(children: [
              Icon(list == null ? Icons.playlist_add_rounded : Icons.play_circle_fill_rounded, color: c.gold, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(list?.name ?? name!, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(14, w: FontWeight.w700, color: c.fg)),
                  Text(list == null ? subtitle! : list.items.map((it) => repo.surah(it.surah).nameEn).join(' · '),
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(11.5, color: c.fg2)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Today at a glance: minutes listened against the goal, and whether today
/// already counts for the streak. Gentle words, no countdowns.
/// The streak's flame: one solid shape on a 24-unit grid.
class _Flame extends CustomPainter {
  final Color color;
  const _Flame(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    canvas.drawPath(
      Path()
        ..moveTo(12, 2.5)
        ..relativeCubicTo(0.6, 3, -1.6, 4.6, -3, 6.4)
        ..cubicTo(7.6, 10.7, 6.5, 12.4, 6.5, 15)
        ..arcToPoint(const Offset(17.5, 15), radius: const Radius.circular(5.5), clockwise: false)
        ..relativeCubicTo(0, -2.2, -1, -4, -2.3, -5.4)
        ..relativeCubicTo(-0.2, 1.4, -0.9, 2.5, -2, 3)
        ..relativeCubicTo(0.5, -3.3, -0.4, -6.9, -1.2, -10.1)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Flame old) => old.color != color;
}

class _TodayCard extends StatelessWidget {
  final ListeningLog log;
  final int goal;
  const _TodayCard({required this.log, required this.goal});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final now = DateTime.now();
    final minutes = log.minutesOn(now);
    final streak = log.currentStreak();
    final counted = log.counts(now);
    final frac = goal <= 0 ? 0.0 : (minutes / goal).clamp(0.0, 1.0);
    final done = frac >= 1;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: c.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => goToTab(2),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            SizedBox(
              width: 58,
              height: 58,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: frac,
                    strokeWidth: 6,
                    strokeAlign: CircularProgressIndicator.strokeAlignInside,
                    // Round ends, except at zero, where a round cap would show a dot.
                    strokeCap: frac > 0 ? StrokeCap.round : StrokeCap.butt,
                    color: done ? c.emerald : c.gold,
                    backgroundColor: c.line2,
                  ),
                ),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${minutes.floor()}', style: T.display(18, w: FontWeight.w700, color: c.fg).copyWith(height: 1)),
                  Text('min', style: T.ui(10, w: FontWeight.w400, color: c.fg2)),
                ]),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('TODAY', style: T.label(c.fg2).copyWith(fontSize: 10.5, letterSpacing: 1.05)),
                const SizedBox(height: 2),
                Text(done ? 'Daily goal reached, masha\'Allah' : '${minutes.floor()} of $goal minutes',
                    style: T.ui(15, w: FontWeight.w700, color: c.fg)),
                const SizedBox(height: 2),
                Text(
                    counted
                        ? 'Today counts for your streak'
                        : streak > 0
                            ? 'One minute today keeps your $streak-day streak going'
                            : 'One minute today starts a streak',
                    style: T.ui(12.5, w: FontWeight.w400, color: counted ? c.emerald : c.fg2)),
              ]),
            ),
            Column(children: [
              CustomPaint(size: const Size.square(24), painter: _Flame(counted ? c.gold : c.fg3)),
              Text('$streak', style: T.ui(14, w: FontWeight.w800, color: counted ? c.gold : c.fg2)),
              Text(streak == 1 ? 'day' : 'days', style: T.ui(10, w: FontWeight.w400, color: c.fg2)),
            ]),
          ]),
        ),
      ),
    );
  }
}
