import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/downloads.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/playback.dart';
import '../state/playlist_facts.dart';
import '../state/playlists.dart';
import '../state/settings.dart';
import 'playlist_screen.dart';
import 'screens/surahs_screen.dart';
import 'widgets/common.dart';
import 'widgets/line_icon.dart';
import 'widgets/playlist_cover.dart';

String itemLabel(SurahInfo s, PlaylistItem it) {
  final (from, to) = itemRange(s, it);
  return from == 1 && to == s.ayahs ? 'Whole surah' : from == to ? 'Ayah $from' : 'Ayahs $from–$to';
}

/// The ayahs [it] plays, kept inside [s]: 1 ≤ from ≤ to ≤ its ayahs.
(int, int) itemRange(SurahInfo s, PlaylistItem it) {
  final last = s.ayahs < 1 ? 1 : s.ayahs;
  final from = it.from.clamp(1, last);
  return (from, it.to.clamp(from, last));
}

/// After [list], which is playing, was edited in place: the run stays on
/// [playing], the item it was on, wherever that moved to. An item replaced
/// in its place (a new range) keeps the place; when the playing item was
/// removed the run leaves the list, and the recitation plays on.
void keepRunOnItem(Playback pb, Playlist list, PlaylistItem playing, int countBefore) {
  final i = list.items.indexWhere((x) => identical(x, playing));
  if (i >= 0) {
    pb.runIndex = i;
  } else if (list.items.length < countBefore || pb.runIndex >= list.items.length) {
    pb.stopPlaylist();
  }
}

/// Whether surah [s] is what [query] looks for: its number (also typed as
/// 067 or in Arabic or Urdu digits), its name or meaning however it is
/// spelt, or its Arabic name typed with or without harakat.
bool surahMatches(SurahInfo s, String query) {
  // "Surah Mulk" is Al-Mulk.
  final q = query.trim().replaceFirst(RegExp(r'^(surah|surat|sura|soorah|soora)\b\s*', caseSensitive: false), '');
  if (q.isEmpty) return true;
  final digits = String.fromCharCodes(q.runes.map((r) => r >= 0x0660 && r <= 0x0669
      ? r - 0x0660 + 0x30
      : r >= 0x06F0 && r <= 0x06F9
          ? r - 0x06F0 + 0x30
          : r));
  // A number, also with an ayah after it (2:255).
  final number = RegExp(r'^(\d+)(\s*[:.]\s*\d*)?$').firstMatch(digits);
  if (number != null) return int.tryParse(number[1]!) == s.number;
  var ar = arabicKey(q);
  if (ar.isNotEmpty) {
    if (ar.startsWith('سوره')) ar = ar.substring(4); // "Surah …" typed in Arabic or Urdu
    return ar.isEmpty || arabicKey(s.nameAr).contains(ar);
  }
  // Only what can be compared: a query of signs alone matches nothing,
  // rather than every surah.
  final key = surahKey(q);
  return key.isNotEmpty && (surahKey(s.nameEn).contains(key) || surahKey(s.meaning).contains(key));
}

/// An Arabic name, or one typed on an Urdu keyboard, reduced for comparing:
/// letters only (no harakat, Quranic marks, tatweel or spaces), with one
/// form of alif, ya, kaf and ha.
String arabicKey(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    final c = switch (r) {
      0x0622 || 0x0623 || 0x0625 || 0x0671 || 0x0672 || 0x0673 => 0x0627, // آ أ إ ٱ → ا
      0x0649 || 0x06CC || 0x06D0 || 0x0626 => 0x064A, // ى ی ې ئ → ي
      0x06A9 => 0x0643, // ک → ك
      0x0629 || 0x06C1 || 0x06C3 || 0x06BE || 0x06D5 => 0x0647, // ة ہ ۃ ھ ە → ه
      0x0624 => 0x0648, // ؤ → و
      _ => r,
    };
    if ((c >= 0x0621 && c <= 0x063A) || (c >= 0x0641 && c <= 0x064A) || (c >= 0x0679 && c <= 0x06D3)) out.writeCharCode(c);
  }
  return out.toString();
}

/// When a reminder rings, as a list row says it: "10:30 PM every night",
/// "Weekdays at 6:15 AM", "Fridays at 7:30 AM".
String remindLabel(BuildContext context, Playlist p) {
  if (!p.remind) return 'No reminder';
  final t = TimeOfDay(hour: p.remindAt ~/ 60, minute: p.remindAt % 60).format(context);
  if (p.daily) return _night(p) ? '$t every night' : '$t every day';
  return '${_days(p)} at $t';
}

/// The same, short, as the Reminder button says it: "10:30 PM nightly".
String remindShort(BuildContext context, Playlist p) {
  if (!p.remind) return 'Off';
  final t = TimeOfDay(hour: p.remindAt ~/ 60, minute: p.remindAt % 60).format(context);
  if (p.daily) return _night(p) ? '$t nightly' : '$t daily';
  return '${_days(p)} at $t';
}

bool _night(Playlist p) => p.remindAt >= 18 * 60 || p.remindAt < 4 * 60;

String _days(Playlist p) {
  final d = p.days.toList()..sort();
  if (d.join() == '12345') return 'Weekdays';
  if (d.join() == '67') return 'Weekends';
  const one = ['', 'Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];
  if (d.length == 1) return one[d.single];
  const names = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return d.map((x) => names[x]).join(', ');
}

/// "6 items · 24 min", "6 parts, each ×5 · 41 min": what is in [p] and how
/// long it plays. The length only once it is known.
String listMeta(PlaylistFacts facts, Playlist p, {bool time = true}) {
  final n = p.items.length;
  if (n == 0) return 'No items yet';
  // Passages of one surah are its parts.
  final parts = n > 1 && p.items.every((it) => it.surah == p.items.first.surah);
  var out = '$n ${parts ? 'parts' : n == 1 ? 'item' : 'items'}';
  final reps = p.items.first.reps;
  if (reps > 1 && p.items.every((it) => it.reps == reps)) out += ', each ×$reps';
  final ms = time ? facts.totalMs(p) : null;
  return ms == null ? out : '$out · ${fmtLength(ms)}';
}

/// Saves ready list [ready] as one of the listener's own, under a name no
/// other list has, and returns it.
Playlist saveReadyCopy(Settings s, Playlist ready) {
  final copy = ready.copy(id: s.newPlaylistId(), name: s.uniquePlaylistName(ready.name));
  s.savePlaylist(copy);
  return copy;
}

/// Plays [p], or pauses and resumes it when it is what plays.
void playOrPause(BuildContext context, Playlist p) {
  final pb = context.read<Playback>();
  if (pb.run?.id == p.id) {
    unawaited(pb.toggle());
  } else {
    unawaited(pb.playPlaylist(p));
  }
}

/// Ready lists that play at once, and the listener's own lists.
class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key});

  static void open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'playlists'), builder: (_) => const PlaylistsScreen()));

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  late final PlaylistFacts _facts = PlaylistFacts.of(context.read<Downloads>(), context.read<Settings>(), context.read<Playback>())..retryUnknown();

  void _newList() {
    final s = context.read<Settings>();
    final p = Playlist(id: s.newPlaylistId(), name: s.uniquePlaylistName('My playlist'));
    s.savePlaylist(p);
    PlaylistScreen.open(context, p.id, fresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pl = PlColors.of(context);
    final s = context.watch<Settings>();
    context.watch<Playback>();
    context.watch<Downloads>();
    final ready = ReadyPlaylists.of(s.prefs);
    final top = MediaQuery.paddingOf(context).top;
    final grow = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final tint = context.isDark ? const Color(0xFF12302A) : Color.lerp(c.bg, c.emerald, 0.1)!;
    return Scaffold(
      backgroundColor: c.bg,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.46], colors: [tint, c.bg]),
        ),
        child: ListenableBuilder(
          listenable: _facts,
          builder: (context, _) => Column(children: [
            // The board's 64-high bar: back, then "Library" over the title.
            Container(
              height: top + 64,
              padding: EdgeInsets.fromLTRB(8, top + 10, 12, 0),
              child: Row(children: [
                BoardIconButton(LineIcons.back, label: 'Back', onTap: () => Navigator.maybePop(context)),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Library', maxLines: 1, style: T.ui(12, w: FontWeight.w600, color: pl.fg2)),
                    Semantics(header: true, child: Text('Playlists', maxLines: 1, style: T.display(23, color: pl.fg).copyWith(height: 1.1))),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: ListView(padding: EdgeInsets.fromLTRB(0, 6, 0, 24 + MediaQuery.paddingOf(context).bottom), children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                  child: Semantics(header: true, child: Text('Ready to play', style: T.display(17, w: FontWeight.w700, color: pl.fg).copyWith(height: 1.2))),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
                  child: Text('Tap Play to listen now. Open one to make it yours.', style: T.ui(12.5, color: pl.fg2, height: 1.4)),
                ),
                SizedBox(
                  height: 184 + 70 * (grow - 1),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: readyLists.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, i) => _ReadyCard(readyLists[i], ready.list(readyLists[i]), _facts, width: 152 + 24 * (grow - 1)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    Expanded(
                      child: Semantics(header: true, child: Text('Your playlists', style: T.display(17, w: FontWeight.w700, color: pl.fg).copyWith(height: 1.2))),
                    ),
                    if (s.playlists.isNotEmpty) Text('${s.playlists.length}', style: T.ui(13, w: FontWeight.w700, color: pl.fg2)),
                  ]),
                ),
                if (s.playlists.isEmpty)
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _NoListsYet(onNew: _newList))
                else ...[
                  for (final p in s.playlists)
                    Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 10), child: _ListRow(p, _facts)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
                    child: _DashedButton(label: 'New playlist', onTap: _newList),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 1), child: PlaylistMark(size: 16, color: pl.fg3)),
                    const SizedBox(width: 8),
                    Expanded(child: Text('In the player too: Up next, then Add to a playlist.', style: T.ui(12.5, color: pl.fg3, height: 1.4))),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A ready list's card: its cover, a Play that plays it at once, and a tap
/// anywhere else that opens it.
class _ReadyCard extends StatelessWidget {
  final ReadyList ready;
  final Playlist list;
  final PlaylistFacts facts;
  final double width;
  const _ReadyCard(this.ready, this.list, this.facts, {required this.width});

  @override
  Widget build(BuildContext context) {
    final s = context.read<Settings>();
    final pb = context.read<Playback>();
    final repo = context.read<QuranRepository>();
    final look = coverOf(list);
    final here = pb.run?.id == list.id;
    final playing = here && pb.playing;
    final saved = s.playlists.any((p) => p.ready == ready.id);
    final friday = DateTime.now().weekday == DateTime.friday && ready.id == 'friday';
    final ms = facts.totalMs(list);
    final reps = list.items.first.reps;
    final each = reps > 1 && list.items.every((it) => it.reps == reps);
    final about = _about(repo, ready);
    final sub = here && ms != null ? '$about · ${fmtLength(ms)}' : about;
    final count = '${list.items.length} ${list.items.length == 1 ? 'item' : 'items'}';
    final bottom = here
        ? '${playing ? 'Playing' : 'Paused'}${pb.ayahWise && pb.runItem != null ? ' · ayah ${pb.ayah}' : ''}'
        : each
            ? '$count · each ×$reps'
            : ms == null
                ? count
                : '$count · ${fmtLength(ms)}';
    return SizedBox(
      width: width,
      child: CoverArt(
        colors: look.colors,
        radius: 18,
        border: here ? const Color(0xFFE2BE4F) : const Color(0x1AFFFFFF),
        borderWidth: here ? 1.5 : 1,
        child: Semantics(
          container: true,
          button: true,
          label: 'Open ${ready.name}. $sub. $bottom',
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => PlaylistScreen.openReady(context, ready),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(
                    height: 34,
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (friday)
                        Flexible(child: _Badge('It\'s Friday', color: const Color(0xFFF0D27A)))
                      else if (saved)
                        Flexible(child: _Badge('Saved', color: const Color(0xFFC3E9D9), check: true))
                      else
                        const Spacer(),
                      const SizedBox(width: 4),
                      Transform.translate(
                        offset: const Offset(6, -4),
                        child: GoldPlay(
                          playing: playing,
                          size: 44,
                          icon: 20,
                          label: '${playing ? 'Pause' : 'Play'} ${ready.name}',
                          shadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 14, offset: Offset(0, 6))],
                          onTap: () => playOrPause(context, list),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 6),
                  ExcludeSemantics(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(ready.arabic ?? repo.surah(list.items.first.surah).nameArPlain,
                            textDirection: TextDirection.rtl, textScaler: TextScaler.noScaling, style: T.kufi(26, color: Colors.white).copyWith(height: 1.2)),
                      ),
                    ),
                  ),
                  const Spacer(),
                  ExcludeSemantics(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(ready.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: Colors.white, height: 1.2)),
                      const SizedBox(height: 2),
                      Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(11.5, color: const Color(0xCCFFFFFF), height: 1.3)),
                      const SizedBox(height: 2),
                      Text(bottom,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.ui(11.5, w: FontWeight.w700, color: here ? const Color(0xFFF0D27A) : const Color(0xEBFFFFFF), height: 1.2)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The words under a ready list's name, as the board writes them.
  static String _about(QuranRepository repo, ReadyList r) => switch (r.id) {
        'protection' => '${repo.surah(1).nameEn} · Ayat al-Kursi · the last 3 surahs',
        'juzamma' => '${repo.surah(r.items.first.surah).nameEn} to ${repo.surah(r.items.last.surah).nameEn}',
        _ => r.items.map((it) => passageName(repo.surah(it.surah), it)).join(' · '),
      };
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  final bool check;
  const _Badge(this.text, {required this.color, this.check = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Container(
          height: 24,
          padding: EdgeInsets.fromLTRB(check ? 6 : 9, 0, 9, 0),
          decoration: BoxDecoration(color: const Color(0x80060D0B), borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (check) ...[LineIcon(LineIcons.check, size: 14, color: color, stroke: 2.6), const SizedBox(width: 4)],
            Flexible(
              child: Text(text,
                  maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: T.ui(11.5, w: FontWeight.w700, color: color)),
            ),
          ]),
        ),
      );
}

/// One of the listener's own lists: cover, name, length, and its reminder
/// or that it is saved offline; Play plays it where it is.
class _ListRow extends StatelessWidget {
  final Playlist p;
  final PlaylistFacts facts;
  const _ListRow(this.p, this.facts);

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final pb = context.read<Playback>();
    final repo = context.read<QuranRepository>();
    final here = pb.run?.id == p.id;
    final playing = here && pb.playing;
    final off = facts.offline(p, estimate: false);
    final savedOffline = off.count > 0 && off.saved == off.count;
    final status = p.remind && p.items.isNotEmpty
        ? (LineIcons.bell, remindLabel(context, p), pl.gold)
        : savedOffline
            ? (LineIcons.checkCircle, 'Saved offline', pl.saved)
            : null;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: here ? pl.playingBg : pl.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: here ? pl.gold : pl.edge),
      ),
      child: Row(children: [
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            label: 'Open ${p.name}',
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => PlaylistScreen.open(context, p.id),
              child: Row(children: [
                p.items.isEmpty ? const EmptyCover(size: 68) : PlaylistCover(p, size: 68, titles: coverTitles(repo, p).take(1).toList()),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(16, w: FontWeight.w700, color: pl.fg, height: 1.25)),
                    const SizedBox(height: 2),
                    Text(listMeta(facts, p), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, color: pl.fg2)),
                    if (status != null) ...[
                      const SizedBox(height: 4),
                      Row(children: [
                        LineIcon(status.$1, size: 14, color: status.$3),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(status.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12, w: FontWeight.w600, color: status.$3)),
                        ),
                      ]),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 6),
        GoldPlay(
          playing: playing,
          size: 52,
          icon: 26,
          label: '${playing ? 'Pause' : 'Play'} ${p.name}',
          // An empty list has nothing to play: the button says so.
          onTap: p.items.isEmpty ? null : () => playOrPause(context, p),
        ),
      ]),
    );
  }
}

/// No list of their own yet: what a playlist is, and the button to make one.
class _NoListsYet extends StatelessWidget {
  final VoidCallback onNew;
  const _NoListsYet({required this.onNew});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Column(children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(color: pl.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: pl.edge)),
        child: Column(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: pl.gold.withValues(alpha: 0.14), shape: BoxShape.circle),
            alignment: Alignment.center,
            child: PlaylistMark(size: 24, color: pl.gold),
          ),
          const SizedBox(height: 12),
          Text('Make your first playlist', textAlign: TextAlign.center, style: T.display(18, w: FontWeight.w700, color: pl.fg).copyWith(height: 1.2)),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 290),
            child: Text('Pick surahs or a few ayahs, put them in your order, and play them with one tap.',
                textAlign: TextAlign.center, style: T.ui(13.5, color: pl.fg2, height: 1.45)),
          ),
          const SizedBox(height: 14),
          BoardGoldButton('New playlist', onTap: onNew),
        ]),
      ),
      const SizedBox(height: 12),
      Text('The ready lists above still play with one tap.', textAlign: TextAlign.center, style: T.ui(12.5, color: pl.fg3)),
    ]);
  }
}

/// "New playlist" under the lists: a dashed gold outline.
class _DashedButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _DashedButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return CustomPaint(
      painter: DashedEdge(color: pl.gold.withValues(alpha: 0.55), radius: 18),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              LineIcon(LineIcons.plus, size: 20, color: pl.gold),
              const SizedBox(width: 8),
              Flexible(child: Text(label, style: T.ui(15, w: FontWeight.w700, color: pl.gold))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A 44 px round button with one of the board's line icons.
class BoardIconButton extends StatelessWidget {
  final String icon;
  final String label;
  final VoidCallback? onTap;
  final double size, iconSize;
  final Color? color;
  final bool fill;
  const BoardIconButton(this.icon, {super.key, required this.label, this.onTap, this.size = 44, this.iconSize = 24, this.color, this.fill = false});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: label,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: InkResponse(
            onTap: onTap,
            radius: size / 2,
            child: SizedBox(width: size, height: size, child: Center(child: LineIcon(icon, size: iconSize, color: color ?? PlColors.of(context).fg, fill: fill))),
          ),
        ),
      );
}

/// The board's gold pill: 48 high, a plus and a label.
class BoardGoldButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final String icon;
  final bool expand;
  final double height;
  const BoardGoldButton(this.label, {super.key, this.onTap, this.icon = LineIcons.plus, this.expand = false, this.height = 48});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final on = onTap != null;
    return Material(
      color: on ? pl.gold : pl.offBg,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 22, 0),
            child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              LineIcon(icon, size: 20, color: on ? pl.ink : pl.fg2, stroke: 2.4),
              const SizedBox(width: 8),
              Flexible(
                child: Text(label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(expand ? 16 : 15, w: FontWeight.w800, color: on ? pl.ink : pl.fg2)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A searchable list of surahs; returns the number picked.
/// Picks a surah. With [reciter], the surahs it did not record are shown
/// dimmed and say so instead of being picked; [current] is marked.
Future<int?> showSurahPicker(BuildContext context, {String title = 'Add a surah', Reciter? reciter, int? current}) =>
    showOvSheet<int>(context, title: title, scroll: false, builder: (_) => _SurahPicker(reciter: reciter, current: current));

class _SurahPicker extends StatefulWidget {
  final Reciter? reciter;
  final int? current;
  const _SurahPicker({this.reciter, this.current});
  @override
  State<_SurahPicker> createState() => _SurahPickerState();
}

class _SurahPickerState extends State<_SurahPicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final repo = context.read<QuranRepository>();
    final pb = context.read<Playback?>();
    final list = repo.surahs.where((s) => surahMatches(s, q)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(children: [
        TextField(
          // From the player the list itself is the point: no keyboard over it.
          autofocus: widget.current == null,
          onChanged: (v) => setState(() => q = v),
          decoration: InputDecoration(
            hintText: 'Search surah, e.g. Yaseen, Mulk, 67',
            prefixIcon: const Icon(Icons.search_rounded),
            filled: true,
            fillColor: c.raised,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) {
              final s = list[i];
              final r = widget.reciter;
              final stand = r == null ? null : Playback.standInFor(r, s.number);
              final missing = r != null && !r.has(s.number) && stand == null;
              final here = s.number == widget.current;
              return Opacity(
                opacity: missing ? 0.45 : 1,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  selected: here,
                  leading: StarNumber(s.number, size: 36),
                  title: Text(s.nameEn, style: T.ui(15, w: FontWeight.w700, color: here ? c.gold : c.fg)),
                  subtitle: Text(
                      missing
                          ? 'Not recorded by ${r.name}'
                          : stand != null
                              ? '${stand.name} recites it${r!.alsoReads != null ? ', without ${r.alsoReads}' : ''}'
                              : here
                                  // [current] is the surah on screen; it is
                                  // "playing" only when it is.
                                  ? '${pb != null && pb.hasSession && pb.surah == s.number && pb.playing ? 'Playing now' : 'Open now'} · ${s.ayahs} ayahs'
                                  : '${s.meaning} · ${s.ayahs} ayahs',
                      style: T.ui(12, color: c.fg3)),
                  trailing: Text(s.nameAr, style: T.kufi(18, color: here ? c.gold : c.fg2)),
                  onTap: missing ? () => toast(context, '${r.name} did not record ${s.nameEn}. Choose another reciter for it.') : () => Navigator.pop(context, s.number),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Adds [item] to a playlist the listener picks, or to a new one.
Future<void> showAddToPlaylist(BuildContext context, PlaylistItem item) {
  final s = context.read<Settings>();
  final repo = context.read<QuranRepository>();
  final info = repo.surah(item.surah);
  final label = '${info.nameEn} · ${itemLabel(info, item).toLowerCase()}';
  return showOvSheet(context, title: 'Add to playlist', builder: (ctx) {
    final c = ctx.ov;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: T.ui(13.5, color: c.fg2)),
      const SizedBox(height: 12),
      for (final p in s.playlists)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: c.raised,
            borderRadius: BorderRadius.circular(16),
            child: ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              leading: Icon(Icons.queue_music_rounded, color: c.gold),
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: c.fg)),
              subtitle: Text('${p.items.length} ${p.items.length == 1 ? 'item' : 'items'}', style: T.ui(12, color: c.fg3)),
              trailing: Icon(Icons.add_rounded, color: c.gold),
              onTap: () {
                Navigator.pop(ctx);
                // The same passage twice by a second tap: it is there already.
                if (p.items.any((x) => x.surah == item.surah && x.from == item.from && x.to == item.to)) {
                  toast(context, '${info.nameEn} is in ${p.name} already');
                  return;
                }
                p.items.add(item);
                s.savePlaylist(p);
                toast(context, 'Added to ${p.name}');
              },
            ),
          ),
        ),
      GoldButton('New playlist with this', icon: Icons.playlist_add_rounded, expand: true, onTap: () {
        final p = Playlist(id: s.newPlaylistId(), name: s.uniquePlaylistName(info.nameEn), items: [item]);
        s.savePlaylist(p);
        Navigator.pop(ctx);
        PlaylistScreen.open(context, p.id);
      }),
    ]);
  });
}
