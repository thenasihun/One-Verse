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
import '../sheets.dart' show saveVoiceByDefault;
import '../widgets/common.dart';
import '../widgets/line_icon.dart';
import 'library_parts.dart';

/// One reciter in the Library, as on the board: the surahs saved in their
/// voice, Select to remove some, and "Save the other N surahs".
class LibraryReciterScreen extends StatefulWidget {
  final String reciterId;
  const LibraryReciterScreen(this.reciterId, {super.key});

  static void open(BuildContext context, String reciterId) => Navigator.of(context).push(
      MaterialPageRoute(settings: const RouteSettings(name: 'library_reciter'), builder: (_) => LibraryReciterScreen(reciterId)));

  @override
  State<LibraryReciterScreen> createState() => _LibraryReciterScreenState();
}

class _LibraryReciterScreenState extends State<LibraryReciterScreen> {
  bool _selecting = false;
  final Set<int> _picked = {};
  bool _checking = false;

  /// How long each saved surah plays, read once.
  final Map<String, Future<Duration?>> _lengths = {};
  String? _estimateFor;
  Future<int?>? _estimate;

  Reciter get _r => reciterById(widget.reciterId);

  List<DownloadRecord> _saved(Downloads dl) => [for (final x in dl.records) if (x.reciterId == widget.reciterId) x]..sort((a, b) => a.surah.compareTo(b.surah));

  /// The translation voice saved with the rest: as with the surahs saved
  /// already, so "the other N" are exactly those; for a reciter with none
  /// saved, as the download settings say.
  String? _voiceFor(List<DownloadRecord> saved, Settings s) {
    if (saved.isEmpty) return saveVoiceByDefault(s) && _r.hasAyahSync && _r.alsoReads == null ? s.translationVoiceId : null;
    final voices = {for (final x in saved) x.voiceId};
    return voices.length == 1 ? voices.first : null;
  }

  void _select(bool on) => setState(() {
        _selecting = on;
        _picked.clear();
      });

  Future<void> _saveRest(int count, String? voiceId) async {
    final dl = context.read<Downloads>();
    final s = context.read<Settings>();
    final net = context.read<NetworkStatus>();
    final r = _r;
    final p = dl.quranPlan;
    if (p != null && p.reciterId != r.id && dl.quranState != QuranState.done && dl.quranState != QuranState.idle) {
      final other = reciterById(p.reciterId);
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Stop saving ${other.name}?'),
          content: Text('One complete download runs at a time. What is saved of ${other.name} stays, and the rest can be saved later from their page.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Save ${r.name}')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    await dl.startQuran(QuranPlan(r.id, [s.translationId], voiceId, wifiOnly: s.downloadWifiOnly));
    if (!mounted) return;
    toast(context, s.downloadWifiOnly && !net.unmetered ? 'Will save when you are on Wi-Fi' : 'Saving ${surahCount(count)} of ${r.name}');
  }

  Future<void> _removeAll(List<DownloadRecord> saved) async {
    final r = _r;
    final bytes = saved.fold(0, (t, x) => t + x.bytes);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove all of ${r.name}?'),
        content: Text('This deletes ${surahCount(saved.length)} (${libSize(bytes)}) in this voice from this phone. The Quran text, bookmarks and notes stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await context.read<Downloads>().removeReciter(r.id);
    if (mounted) toast(context, 'Removed ${r.name} · ${libSize(bytes)} freed');
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final n = await context.read<Downloads>().verify(reciterId: widget.reciterId);
    if (!mounted) return;
    setState(() => _checking = false);
    toast(context, n == 0 ? 'All saved files are complete' : '${surahCount(n)} were incomplete and were removed; save them again');
  }

  void _use(List<DownloadRecord> saved) {
    final r = _r;
    context.read<Settings>().update((x) => x.reciterId = r.id);
    context.read<Playback>().reload(); // what plays goes on in the new voice
    final what = saved.length >= r.surahCount ? allSurahs(r).toLowerCase() : '${surahCount(saved.length)} saved';
    toast(context, '${r.name} chosen · $what play offline');
  }

  Future<void> _removePicked(List<DownloadRecord> saved) async {
    final dl = context.read<Downloads>();
    final gone = [for (final x in saved) if (_picked.contains(x.surah)) x];
    final bytes = gone.fold(0, (t, x) => t + x.bytes);
    for (final x in gone) {
      await dl.remove(x);
    }
    if (!mounted) return;
    _select(false);
    toast(context, 'Removed ${surahCount(gone.length)} · ${libSize(bytes)} freed');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final dl = context.watch<Downloads>();
    final saved = _saved(dl);
    final top = MediaQuery.paddingOf(context).top;
    final art = artFor(widget.reciterId);
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(false);
      },
      child: Scaffold(
        backgroundColor: c.bg,
        body: Stack(children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + 540,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, (top + 300) / (top + 540), 1],
                  colors: _selecting
                      ? [Color.lerp(art[0], c.bg, 0.72)!, Color.lerp(art[0], c.bg, 0.85)!, c.bg]
                      : [Color.lerp(art[0], c.bg, 0.35)!, Color.lerp(art[0], c.bg, 0.72)!, c.bg],
                ),
              ),
            ),
          ),
          if (_selecting) _selectBody(saved) else _body(saved),
        ]),
      ),
    );
  }

  Widget _body(List<DownloadRecord> saved) {
    final c = context.ov;
    final l = LibColors.of(context);
    final dl = context.watch<Downloads>();
    final s = context.watch<Settings>();
    final net = context.watch<NetworkStatus>();
    final repo = context.read<QuranRepository>();
    final r = _r;
    final top = MediaQuery.paddingOf(context).top;
    final bytes = saved.fold(0, (t, x) => t + x.bytes);
    final total = r.surahCount;
    final rest = [for (var n = 1; n <= 114; n++) if (r.has(n) && dl.recordFor(n, r.id) == null) n].length;
    final plan = dl.quranPlan;
    final saving = plan?.reciterId == r.id && dl.quranState != QuranState.idle && dl.quranState != QuranState.done;
    final voiceId = _voiceFor(saved, s);
    final key = '${r.id}|$voiceId';
    if (_estimateFor != key) {
      _estimateFor = key;
      _estimate = dl.estimateQuranBytes(r, voice: voiceId == null ? null : reciterById(voiceId));
    }

    return Column(children: [
      Padding(
        padding: EdgeInsets.fromLTRB(8, top + 8, 8, 0),
        child: SizedBox(
          height: 48,
          child: Row(children: [
            RoundIcon.line(LineIcons.back, tooltip: 'Back', size: 44, iconSize: 24, onTap: () => Navigator.maybePop(context)),
            const Spacer(),
            _MoreMenu(
              reciter: r,
              inUse: s.reciterId == r.id,
              hidden: r.hidden,
              hasSaved: saved.isNotEmpty,
              checking: _checking,
              onUse: () => _use(saved),
              onRemoveAll: () => _removeAll(saved),
              onCheck: _check,
            ),
          ]),
        ),
      ),
      Expanded(
        child: Stack(children: [
          ListView(padding: const EdgeInsets.only(bottom: 40), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Row(children: [
                Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 2),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 12))],
                  ),
                  child: ReciterAvatar(r, size: 88),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.name, style: T.display(25, color: c.fg).copyWith(height: 1.1)),
                    if (r.alsoReads != null || r.style != 'Murattal') ...[
                      const SizedBox(height: 2),
                      Text(r.alsoReads != null ? 'With ${r.alsoReads}' : r.style, style: T.ui(13, w: FontWeight.w600, color: c.fg2)),
                    ],
                    const SizedBox(height: 3),
                    Text(saved.length >= total ? '${allSurahs(r)} saved' : '${saved.length} ${ofSurahs(r)} saved',
                        style: T.ui(14, w: FontWeight.w600, color: c.fg)),
                    if (bytes > 0) ...[
                      const SizedBox(height: 3),
                      Text('${libSize(bytes)} on this phone', style: T.ui(13, color: c.fg2)),
                    ],
                  ]),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Semantics(
                container: true,
                label: '${saved.length} ${ofSurahs(r)} saved',
                excludeSemantics: true,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: (saved.length / total).clamp(0.0, 1.0), minHeight: 6, color: c.gold, backgroundColor: c.fg.withValues(alpha: 0.14)),
                ),
              ),
            ),
            if (saving)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  FutureBuilder<int?>(
                    future: _estimate,
                    builder: (_, snap) => Semantics(
                      liveRegion: true,
                      child: Text(quranStatus(context, reciter: r, estimate: snap.data), style: T.ui(13, color: l.soft, height: 1.4)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  QuranControls(cancelColor: c.fg),
                ]),
              )
            else if (r.hidden)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Text('${r.name} is not available for now. You can still remove what is saved.',
                    style: T.ui(13, color: l.soft, height: 1.4)),
              )
            else if (rest > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  LibButton(saved.isEmpty ? 'Save ${allSurahs(r).toLowerCase()}' : 'Save the other ${surahCount(rest)}',
                      path: LineIcons.download,
                      iconStroke: 2.4,
                      iconSize: 21,
                      height: 54,
                      fontSize: 16,
                      bg: c.gold,
                      fg: libInk,
                      onTap: () => _saveRest(rest, voiceId)),
                  const SizedBox(height: 8),
                  FutureBuilder<int?>(
                    future: _estimate,
                    builder: (_, snap) {
                      final left = snap.data == null ? null : snap.data! - bytes;
                      final parts = [
                        if (left != null && left > 0) 'About ${libSize(left)}',
                        if (s.downloadWifiOnly) net.unmetered ? 'on Wi-Fi only' : 'waits for Wi-Fi',
                      ];
                      return Text(parts.join(' · '), textAlign: TextAlign.center, style: T.ui(12.5, color: l.soft));
                    },
                  ),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 16, 0),
              child: Row(children: [
                Expanded(child: Text('Saved surahs', style: T.display(17, w: FontWeight.w700, color: c.fg).copyWith(height: 1.2))),
                if (saved.isNotEmpty)
                  Semantics(
                    container: true,
                    button: true,
                    label: 'Select surahs to remove',
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => _select(true),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(17), border: Border.all(color: c.fg.withValues(alpha: 0.28))),
                            child: Text('Select', style: T.ui(13.5, w: FontWeight.w700, color: c.fg, height: 1.2)),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            if (saved.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text('No surahs of ${r.name} are saved on this phone yet.', style: T.ui(13.5, color: c.fg3, height: 1.4)),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                child: Column(children: [
                  for (final x in saved)
                    _SurahRow(
                      name: repo.surah(x.surah).nameEn,
                      n: x.surah,
                      bytes: x.bytes,
                      length: _lengths['${x.surah}_${x.reciterId}'] ??= dl.savedLength(x),
                      onTap: () => playSaved(context, x.reciterId, x.surah),
                    ),
                ]),
              ),
          ]),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 70,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.bg.withValues(alpha: 0), c.bg])),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }

  Widget _selectBody(List<DownloadRecord> saved) {
    final c = context.ov;
    final l = LibColors.of(context);
    final repo = context.read<QuranRepository>();
    final dl = context.read<Downloads>();
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    _picked.removeWhere((n) => !saved.any((x) => x.surah == n));
    final k = _picked.length;
    final picked = [for (final x in saved) if (_picked.contains(x.surah)) x];
    final mb = picked.fold(0, (t, x) => t + x.bytes);
    final all = saved.isNotEmpty && k == saved.length;

    return Column(children: [
      Padding(
        padding: EdgeInsets.fromLTRB(8, top + 8, 8, 0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(children: [
            RoundIcon.line(LineIcons.close, tooltip: 'Stop selecting', size: 44, iconSize: 22, onTap: () => _select(false)),
            const SizedBox(width: 4),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(k == 0 ? 'Select surahs' : '$k selected', style: T.display(19, w: FontWeight.w700, color: c.fg)),
              ),
            ),
            TextButton(
              onPressed: saved.isEmpty
                  ? null
                  : () => setState(() {
                        if (all) {
                          _picked.clear();
                        } else {
                          _picked.addAll(saved.map((x) => x.surah));
                        }
                      }),
              style: TextButton.styleFrom(minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 12), foregroundColor: c.gold),
              child: Text(all ? 'Clear' : 'Select all', style: T.ui(14, w: FontWeight.w800, color: c.gold)),
            ),
          ]),
        ),
      ),
      Expanded(
        child: Stack(children: [
          ListView(padding: EdgeInsets.fromLTRB(12, 0, 12, 130 + bottom), children: [
            for (final x in saved)
              _PickRow(
                name: repo.surah(x.surah).nameEn,
                bytes: x.bytes,
                length: _lengths['${x.surah}_${x.reciterId}'] ??= dl.savedLength(x),
                on: _picked.contains(x.surah),
                onTap: () => setState(() => _picked.contains(x.surah) ? _picked.remove(x.surah) : _picked.add(x.surah)),
              ),
          ]),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(16, 22, 16, 16 + bottom),
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.25], colors: [c.bg.withValues(alpha: 0), c.bg]),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('The Quran text, bookmarks and notes stay.', textAlign: TextAlign.center, style: T.ui(12.5, color: c.fg2)),
                const SizedBox(height: 6),
                LibButton(k == 0 ? 'Pick surahs to remove' : 'Remove ${surahCount(k)} · ${libSize(mb)}',
                    path: LineIcons.trash,
                    height: 52,
                    fontSize: 15.5,
                    bg: k == 0 ? l.offTrack : l.coral,
                    fg: k == 0 ? c.fg2 : const Color(0xFF1A0B08),
                    onTap: k == 0 ? null : () => _removePicked(saved)),
              ]),
            ),
          ),
        ]),
      ),
    ]);
  }
}

/// The ⋯ menu: listen with this reciter, remove all of them, check the files.
class _MoreMenu extends StatelessWidget {
  final Reciter reciter;
  final bool inUse, hidden, hasSaved, checking;
  final VoidCallback onUse, onRemoveAll, onCheck;
  const _MoreMenu(
      {required this.reciter,
      required this.inUse,
      required this.hidden,
      required this.hasSaved,
      required this.checking,
      required this.onUse,
      required this.onRemoveAll,
      required this.onCheck});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    if (checking) {
      return const SizedBox(width: 44, height: 44, child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2)));
    }
    return PopupMenuButton<VoidCallback>(
      tooltip: 'More: remove all of ${reciter.name}, check saved files',
      color: c.raised,
      style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
      icon: LineIcon(LineIcons.more, size: 22, color: c.fg, fill: true),
      onSelected: (f) => f(),
      itemBuilder: (_) => [
        if (!inUse && !hidden) PopupMenuItem(value: onUse, child: Text('Listen with ${reciter.name}', style: T.ui(14.5, w: FontWeight.w600, color: c.fg))),
        if (hasSaved) PopupMenuItem(value: onRemoveAll, child: Text('Remove all of ${reciter.name}', style: T.ui(14.5, w: FontWeight.w600, color: c.fg))),
        if (hasSaved) PopupMenuItem(value: onCheck, child: Text('Check saved files', style: T.ui(14.5, w: FontWeight.w600, color: c.fg))),
      ],
    );
  }
}

/// "25 min · 24 MB": the length when it is known on the phone, and the size.
class _Sub extends StatelessWidget {
  final Future<Duration?> length;
  final int bytes;
  const _Sub(this.length, this.bytes);

  @override
  Widget build(BuildContext context) => FutureBuilder<Duration?>(
        future: length,
        builder: (_, snap) => Text(
          snap.data != null ? '${libLength(snap.data!)} · ${libSize(bytes)}' : libSize(bytes),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: T.ui(12.5, color: context.ov.fg2),
        ),
      );
}

/// A saved surah: its number in a star, name, length and size; tap to play.
class _SurahRow extends StatelessWidget {
  final String name;
  final int n, bytes;
  final Future<Duration?> length;
  final VoidCallback onTap;
  const _SurahRow({required this.name, required this.n, required this.bytes, required this.length, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Semantics(
      container: true,
      button: true,
      label: 'Play $name, ${libSize(bytes)}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.only(left: 8, top: 4, bottom: 4),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.fg.withValues(alpha: 0.06)))),
          child: Row(children: [
            StarNumber(n, size: 30, color: c.gold),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: c.fg, height: 1.25)),
                const SizedBox(height: 1),
                _Sub(length, bytes),
              ]),
            ),
            SizedBox(width: 44, height: 44, child: Center(child: LineIcon(LineIcons.play, size: 22, color: c.gold, fill: true))),
          ]),
        ),
      ),
    );
  }
}

/// A saved surah while selecting: a box to tick.
class _PickRow extends StatelessWidget {
  final String name;
  final int bytes;
  final Future<Duration?> length;
  final bool on;
  final VoidCallback onTap;
  const _PickRow({required this.name, required this.bytes, required this.length, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final l = LibColors.of(context);
    return Semantics(
      container: true,
      checked: on,
      label: '$name, ${libSize(bytes)}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? l.coral.withValues(alpha: 0.1) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: on ? l.coral : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: on ? l.coral : c.fg.withValues(alpha: 0.35), width: 2),
                  ),
                  child: on ? const Center(child: LineIcon(LineIcons.check, size: 15, color: libInk, stroke: 3.2)) : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: c.fg, height: 1.25)),
                    const SizedBox(height: 1),
                    _Sub(length, bytes),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
