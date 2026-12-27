import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/catalog.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/analytics.dart';
import '../state/playback.dart';
import '../state/playlists.dart';
import '../state/reminders.dart';
import '../state/settings.dart';
import 'playlists_screen.dart';
import 'widgets/common.dart';
import 'widgets/line_icon.dart';
import 'widgets/playlist_cover.dart';

/// The Add sheet of playlist [id]: what is playing now in one tap, and any
/// number of surahs, whole or only some of their ayahs, added in the order
/// they were picked. [onAdded] hears how many picked surahs went in.
Future<void> showAddSheet(BuildContext context, String id, {void Function(int count)? onAdded}) {
  final mq = MediaQuery.of(context);
  final top = mq.padding.top + 48 > 92 ? mq.padding.top + 48 : 92.0;
  return showModalBottomSheet<void>(
    context: context,
    routeSettings: RouteSettings(name: 'sheet ${Analytics.label('Add to playlist')}'),
    isScrollControlled: true,
    useSafeArea: false,
    showDragHandle: false, // it draws the board's own grabber
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xA3030605),
    constraints: BoxConstraints(maxWidth: 640, maxHeight: mq.size.height - top),
    builder: (_) => SizedBox(height: mq.size.height - top, child: _AddSheet(id: id, onAdded: onAdded)),
  );
}

class _AddSheet extends StatefulWidget {
  final String id;
  final void Function(int count)? onAdded;
  const _AddSheet({required this.id, this.onAdded});

  @override
  State<_AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<_AddSheet> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  String _q = '';

  // The surahs picked, in the order they were picked, each with its ayahs.
  final Map<int, (int, int)> _picked = {};
  int? _open;

  // What "Add" under Playing now put in the list, so a second tap takes it
  // out again.
  PlaylistItem? _nowAdded;

  late final Settings _settings = context.read<Settings>();

  Playlist? get _list => _settings.playlistById(widget.id);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  Reciter get _reciter {
    final id = _list?.reciterId;
    return id == null ? _settings.reciter : reciterById(id);
  }

  void _save(void Function(Playlist p) change) {
    final p = _list;
    if (p == null) return;
    change(p);
    _settings.savePlaylist(p);
    // Its notification says how many items it has.
    if (p.remind) Reminders.instance.requestReschedule?.call();
  }

  /// What plays now, as an item: the passage of the playlist item or the
  /// memorise loop playing, or else the whole surah.
  PlaylistItem? _playingItem(Playback pb) {
    if (!pb.hasSession) return null;
    final s = pb.info;
    final run = pb.runItem;
    if (run != null && run.surah == pb.surah) {
      final (a, b) = itemRange(s, run);
      return PlaylistItem(s.number, a, b);
    }
    if (pb.looping) return PlaylistItem(s.number, pb.loopFrom!, pb.loopTo!);
    return PlaylistItem(s.number, 1, s.ayahs);
  }

  bool _inList(Playlist list, PlaylistItem it) {
    final s = context.read<QuranRepository>().surah(it.surah);
    final want = itemRange(s, it);
    return list.items.any((x) => x.surah == it.surah && itemRange(s, x) == want);
  }

  void _toggleNow(PlaylistItem it) {
    final added = _nowAdded;
    if (added != null) {
      _save((x) => x.items.removeWhere((y) => identical(y, added)));
      setState(() => _nowAdded = null);
    } else {
      _save((x) => x.items.add(it));
      setState(() => _nowAdded = it);
    }
  }

  void _toggle(SurahInfo s) {
    setState(() {
      if (_picked.remove(s.number) != null) {
        if (_open == s.number) _open = null;
      } else {
        _picked[s.number] = (1, s.ayahs);
      }
    });
  }

  void _setRange(SurahInfo s, int a, int b) => setState(() => _picked[s.number] = (a, b));

  void _add() {
    final n = _picked.length;
    if (n == 0) return;
    _save((x) {
      for (final e in _picked.entries) {
        x.items.add(PlaylistItem(e.key, e.value.$1, e.value.$2));
      }
    });
    Navigator.pop(context);
    widget.onAdded?.call(n);
  }

  void _clear() {
    _search.clear();
    setState(() => _q = '');
  }

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final c = context.ov;
    final repo = context.read<QuranRepository>();
    final pb = context.watch<Playback>();
    context.watch<Settings>();
    final list = _list;
    if (list == null) return const SizedBox();
    final found = repo.surahs.where((s) => surahMatches(s, _q)).toList();
    final now = _playingItem(pb);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final k = _picked.length;

    return Material(
      color: context.isDark ? pl.card : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        side: BorderSide(color: pl.edge),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.fromLTRB(0, 10, 0, 4),
                decoration: BoxDecoration(color: pl.fg.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            SizedBox(
              height: 44,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
                child: Row(children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('Add to ${list.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.display(19, w: FontWeight.w700, color: pl.fg)),
                    ),
                  ),
                  BoardIconButton(LineIcons.close, label: 'Close', iconSize: 22, color: pl.meta, onTap: () => Navigator.pop(context)),
                ]),
              ),
            ),
            if (now != null) _nowCard(pb, list, now),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: _searchField(pl),
            ),
            if (found.isEmpty)
              _NoMatch(query: _q.trim(), onClear: _clear)
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
                child: Row(children: [
                  Expanded(
                    child: Text(_q.trim().isEmpty ? 'All 114 surahs' : '${found.length} ${found.length == 1 ? 'surah' : 'surahs'}',
                        style: T.ui(12.5, w: FontWeight.w700, color: pl.fg2)),
                  ),
                  if (k > 0) Text('$k picked', style: T.ui(12.5, w: FontWeight.w700, color: pl.gold)),
                ]),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
                  itemCount: found.length,
                  itemBuilder: (_, i) => _row(found[i], pb),
                ),
              ),
            ],
          ]),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + (bottom > 0 ? 0 : MediaQuery.paddingOf(context).bottom)),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.25],
                  colors: [(context.isDark ? pl.card : c.surface).withValues(alpha: 0), context.isDark ? pl.card : c.surface],
                ),
              ),
              child: _AddButton(label: k > 0 ? 'Add $k to ${list.name}' : 'Pick surahs to add', onTap: k > 0 ? _add : null),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _searchField(PlColors pl) {
    final focused = _focus.hasFocus;
    return Semantics(
      label: 'Search surahs',
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: pl.field,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: focused ? pl.gold : pl.edge, width: focused ? 1.5 : 1),
        ),
        child: Row(children: [
          const SizedBox(width: 14),
          LineIcon(LineIcons.search, size: 20, color: pl.fg2),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _search,
              focusNode: _focus,
              onChanged: (v) => setState(() => _q = v),
              textInputAction: TextInputAction.search,
              style: T.ui(16, color: pl.fg),
              cursorColor: pl.gold,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Search surah, e.g. Yaseen, Mulk, 67',
                hintStyle: T.ui(16, color: pl.fg3),
              ),
            ),
          ),
          if (_q.isNotEmpty)
            BoardIconButton(LineIcons.close, label: 'Clear search', iconSize: 18, color: pl.fg2, onTap: _clear)
          else
            const SizedBox(width: 14),
        ]),
      ),
    );
  }

  Widget _nowCard(Playback pb, Playlist list, PlaylistItem it) {
    final pl = PlColors.of(context);
    final s = pb.info;
    final mine = _nowAdded;
    final added = mine != null && list.items.any((x) => identical(x, mine));
    final already = !added && _inList(list, it);
    final (a, b) = itemRange(s, it);
    final where = a == 1 && b == s.ayahs ? 'ayah ${pb.ayah}' : itemLabel(s, it).toLowerCase();
    final green = pl.saved;
    final (bg, edge, fg) = added
        ? (green.withValues(alpha: 0.16), pl.savedEdge, green)
        : already
            ? (Colors.transparent, pl.fg.withValues(alpha: 0.18), pl.fg2)
            : (Colors.transparent, pl.gold.withValues(alpha: 0.6), pl.gold);
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
      decoration: BoxDecoration(
        color: pl.gold.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pl.gold.withValues(alpha: 0.4)),
      ),
      child: Row(children: [
        ExcludeSemantics(
          child: SizedBox(
            width: 44,
            height: 44,
            child: CoverArt(
              colors: _paletteFor(pb, s.number),
              radius: 12,
              border: Colors.transparent,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(s.nameArPlain, textScaler: TextScaler.noScaling, style: T.kufi(13, color: Colors.white).copyWith(height: 1)),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(pb.playing ? 'Playing now' : 'Paused', style: T.ui(11.5, w: FontWeight.w700, color: pl.goldLight)),
            const SizedBox(height: 1),
            Text('${s.nameEn} · $where', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(14.5, w: FontWeight.w700, color: pl.fg)),
          ]),
        ),
        Semantics(
          container: true,
          button: true,
          enabled: !already,
          label: added
              ? '${s.nameEn} added. Tap to undo'
              : already
                  ? '${s.nameEn} is in the list already'
                  : 'Add ${s.nameEn}, ${pb.playing ? 'playing now' : 'paused'}',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: already ? null : () => _toggleNow(it),
            child: SizedBox(
              height: 44,
              child: Center(
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18), border: Border.all(color: edge, width: 1.5)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (!already) ...[
                      LineIcon(added ? LineIcons.check : LineIcons.plus, size: 17, color: fg, stroke: added ? 2.6 : 2.4),
                      const SizedBox(width: 6),
                    ],
                    Text(added ? 'Added' : already ? 'In the list' : 'Add',
                        textScaler: TextScaler.noScaling, style: T.ui(14, w: FontWeight.w800, color: fg)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  /// The colours of the small cover of what plays: the playlist's when one
  /// plays, else those of the first ready list with that surah.
  List<Color> _paletteFor(Playback pb, int n) {
    if (pb.run != null) return coverOf(pb.run!).colors;
    for (final r in readyLists) {
      if (r.items.any((it) => it.surah == n)) return coverPalettes[r.id] ?? coverPalettes['friday']!;
    }
    return coverPalettes['friday']!;
  }

  Widget _row(SurahInfo s, Playback pb) {
    final pl = PlColors.of(context);
    final r = _reciter;
    final stand = Playback.standInFor(r, s.number);
    final missing = !r.has(s.number) && stand == null;
    final range = _picked[s.number];
    final on = range != null;
    final open = on && _open == s.number;
    final (a, b) = range ?? (1, s.ayahs);
    final whole = a == 1 && b == s.ayahs;
    final sub = missing
        ? 'Not recorded by ${r.name}'
        : on
            ? whole
                ? 'Whole surah'
                : a == b
                    ? 'Ayah $a'
                    : 'Ayahs $a–$b'
            : '${s.meaning} · ${s.ayahs} ayahs';
    final row = Container(
      decoration: BoxDecoration(color: on ? pl.gold.withValues(alpha: 0.08) : Colors.transparent, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Expanded(
          child: Semantics(
            container: true,
            checked: on,
            enabled: !missing,
            label: '${s.nameEn}, $sub',
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: missing ? () => toast(context, '${r.name} did not record ${s.nameEn}. Choose another reciter for this playlist.') : () => _toggle(s),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: on ? pl.gold : Colors.transparent,
                        border: Border.all(color: on ? pl.gold : pl.fg.withValues(alpha: 0.35), width: 2),
                      ),
                      child: on ? Center(child: LineIcon(LineIcons.check, size: 15, color: pl.ink, stroke: 3.2)) : null,
                    ),
                    const SizedBox(width: 12),
                    BoardStar(s.number),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.nameEn, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: pl.fg, height: 1.25)),
                          const SizedBox(height: 1),
                          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12, color: on ? pl.goldLight : pl.fg2)),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (on)
          Semantics(
            container: true,
            button: true,
            expanded: open,
            label: 'Choose ayahs of ${s.nameEn}',
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                final voice = stand ?? r;
                if (!pb.ayahWiseWith(voice)) return toast(context, Playback.noAyahReason(voice));
                setState(() => _open = open ? null : s.number);
              },
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Container(
                    height: 32,
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
                    decoration: BoxDecoration(
                      color: open ? pl.gold.withValues(alpha: 0.16) : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: pl.gold.withValues(alpha: 0.55), width: 1.5),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('Ayahs', textScaler: TextScaler.noScaling, style: T.ui(13, w: FontWeight.w800, color: pl.gold)),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: const Duration(milliseconds: 160),
                        child: LineIcon(LineIcons.chevronDown, size: 16, color: pl.gold),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ExcludeSemantics(child: Text(s.nameAr, textScaler: TextScaler.noScaling, style: T.kufi(18, color: pl.fg2))),
          ),
      ]),
    );
    return Opacity(
      opacity: missing ? 0.45 : 1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        row,
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(44, 4, 8, 8),
            child: AyahRangePanel(surah: s, from: a, to: b, onChanged: (x, y) => _setRange(s, x, y)),
          ),
      ]),
    );
  }
}

/// The big button at the foot of the sheet.
class _AddButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const _AddButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final on = onTap != null;
    final fg = on ? pl.ink : pl.fg2;
    return Semantics(
      container: true,
      button: true,
      enabled: on,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: on ? pl.gold : pl.offBg,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                LineIcon(LineIcons.plus, size: 20, color: fg, stroke: 2.4),
                const SizedBox(width: 8),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(16, w: FontWeight.w800, color: fg))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Search found no surah: what to try, and a way back to the full list.
class _NoMatch extends StatelessWidget {
  final String query;
  final VoidCallback onClear;
  const _NoMatch({required this.query, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
      child: Column(children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: pl.field, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: LineIcon(LineIcons.search, size: 24, color: pl.fg2),
        ),
        const SizedBox(height: 12),
        Text('No surah matches “$query”', textAlign: TextAlign.center, style: T.ui(16, w: FontWeight.w700, color: pl.fg)),
        const SizedBox(height: 4),
        Text("Try a surah's name or number, like Mulk or 67.", textAlign: TextAlign.center, style: T.ui(13.5, color: pl.fg2, height: 1.45)),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: onClear,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            shape: const StadiumBorder(),
            side: BorderSide(color: pl.fg.withValues(alpha: 0.3)),
            foregroundColor: pl.fg,
          ),
          child: Text('Clear search', style: T.ui(14, w: FontWeight.w700, color: pl.fg)),
        ),
      ]),
    );
  }
}

/// The two pickers of a passage, From ayah and To ayah, side by side, with
/// what the passage is and a way back to the whole surah. The two ends keep
/// their order: one moved past the other takes it along.
class AyahRangePanel extends StatelessWidget {
  final SurahInfo surah;
  final int from, to;
  final void Function(int from, int to) onChanged;
  const AyahRangePanel({super.key, required this.surah, required this.from, required this.to, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final s = surah;
    final whole = from == 1 && to == s.ayahs;
    final n = to - from + 1;
    final line = whole
        ? 'Whole surah, ${s.ayahs} ayahs'
        : '${n == 1 ? '1 ayah' : '$n ayahs'}${s.number == 2 && from == 255 && to == 255 ? ' · Ayat al-Kursi' : ''}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pl.field, borderRadius: BorderRadius.circular(16), border: Border.all(color: pl.fg.withValues(alpha: 0.1))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: AyahWheel(
              label: 'From ayah',
              value: from,
              max: s.ayahs,
              onChanged: (a) => onChanged(a, a > to ? a : to),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AyahWheel(
              label: 'To ayah',
              value: to,
              max: s.ayahs,
              onChanged: (b) => onChanged(b < from ? b : from, b),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text(line, style: T.ui(12.5, color: pl.meta, height: 1.35))),
          Semantics(
            container: true,
            button: true,
            selected: whole,
            label: 'Whole surah',
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => onChanged(1, s.ayahs),
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: pl.fg.withValues(alpha: 0.25))),
                    child: Text('Whole surah', textScaler: TextScaler.noScaling, style: T.ui(13, w: FontWeight.w700, color: pl.fg)),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// One end of a passage: the ayah before, the ayah chosen in its gold box,
/// and the ayah after. Tap the one before or after for one step, or turn
/// it like a wheel for many.
class AyahWheel extends StatefulWidget {
  final String label;
  final int value, max;
  final ValueChanged<int> onChanged;
  const AyahWheel({super.key, required this.label, required this.value, required this.max, required this.onChanged});

  @override
  State<AyahWheel> createState() => _AyahWheelState();
}

class _AyahWheelState extends State<AyahWheel> {
  static const _extent = 36.0, _height = 102.0, _box = 42.0;
  late final FixedExtentScrollController _ctl = FixedExtentScrollController(initialItem: widget.value - 1);

  @override
  void didUpdateWidget(AyahWheel old) {
    super.didUpdateWidget(old);
    // The other end pushed this one along: turn the wheel to it.
    if (widget.value != old.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _ctl.hasClients && _ctl.selectedItem != widget.value - 1) _ctl.jumpToItem(widget.value - 1);
      });
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _step(int by) {
    final v = (widget.value + by).clamp(1, widget.max);
    if (v != widget.value) widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final v = widget.value;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    return Column(children: [
      ExcludeSemantics(child: Text(widget.label, maxLines: 1, style: T.ui(12, w: FontWeight.w700, color: pl.fg2))),
      Semantics(
        container: true,
        label: widget.label,
        value: '$v',
        increasedValue: v < widget.max ? '${v + 1}' : null,
        decreasedValue: v > 1 ? '${v - 1}' : null,
        onIncrease: v < widget.max ? () => _step(1) : null,
        onDecrease: v > 1 ? () => _step(-1) : null,
        child: ExcludeSemantics(
          child: SizedBox(
            height: _height,
            child: Stack(children: [
              Positioned(
                left: 0,
                right: 0,
                top: (_height - _box) / 2,
                height: _box,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: pl.gold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: pl.gold.withValues(alpha: 0.45)),
                  ),
                ),
              ),
              // The ayah before and after take a tap each, 44 px high.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  final y = d.localPosition.dy;
                  if (y < 44) _step(-1);
                  if (y > _height - 44) _step(1);
                },
                child: ListWheelScrollView.useDelegate(
                  controller: _ctl,
                  itemExtent: _extent,
                  diameterRatio: 100,
                  perspective: 0.0001,
                  physics: const FixedExtentScrollPhysics(),
                  onSelectedItemChanged: (i) {
                    if (i + 1 != widget.value) widget.onChanged(i + 1);
                  },
                  childDelegate: ListWheelChildBuilderDelegate(
                    childCount: widget.max,
                    builder: (_, i) {
                      final here = i + 1 == v;
                      return Center(
                        child: Text('${i + 1}',
                            textScaler: scaler,
                            style: here
                                ? T.display(22, w: FontWeight.w800, color: pl.goldLight).copyWith(height: 1.1)
                                : T.ui(15, w: FontWeight.w600, color: pl.fg3)),
                      );
                    },
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// Picks ayahs [from]..[to] of [s] with the two wheels; returns the range,
/// or null.
Future<(int, int)?> showRangeSheet(BuildContext context, SurahInfo s, int from, int to) {
  // A stored range is kept inside the surah, so "Done" never returns one
  // that is not.
  var (a, b) = itemRange(s, PlaylistItem(s.number, from, to));
  return showOvSheet<(int, int)>(context, title: s.nameEn, name: 'Ayahs', builder: (ctx) {
    return StatefulBuilder(builder: (ctx, set) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AyahRangePanel(surah: s, from: a, to: b, onChanged: (x, y) => set(() => (a, b) = (x, y))),
        const SizedBox(height: 16),
        BoardGoldButton('Done', icon: LineIcons.check, expand: true, height: 52, onTap: () => Navigator.pop(ctx, (a, b))),
      ]);
    });
  });
}
