import 'dart:async';

import 'ayah_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/catalog.dart';
import '../data/downloads.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/playback.dart';
import '../state/playlists.dart';
import '../state/reminders.dart';
import '../state/settings.dart';
import 'sheets.dart';
import 'shell.dart';
import 'screens/surahs_screen.dart';
import 'widgets/common.dart';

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

String remindLabel(BuildContext context, Playlist p) {
  if (!p.remind) return 'No reminder';
  final t = TimeOfDay(hour: p.remindAt ~/ 60, minute: p.remindAt % 60).format(context);
  if (p.daily) return 'Every day at $t';
  const names = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${(p.days.toList()..sort()).map((d) => names[d]).join(', ')} at $t';
}

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  static void open(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'playlists'), builder: (_) => const PlaylistsScreen()));

  Playlist _new(Settings s, String name, {List<PlaylistItem>? items, int? at}) => Playlist(
        id: s.newPlaylistId(),
        name: s.uniquePlaylistName(name),
        items: items == null ? null : List.of(items),
        remind: at != null,
        remindAt: at ?? 6 * 60,
      );

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final s = context.watch<Settings>();
    final repo = context.read<QuranRepository>();
    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, title: Text('Playlists', style: T.display(20, w: FontWeight.w700, color: c.fg))),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: c.gold,
        foregroundColor: c.goldInk,
        onPressed: () {
          final p = _new(s, 'My playlist');
          s.savePlaylist(p);
          PlaylistEditor.open(context, p.id, fresh: true);
        },
        icon: const Icon(Icons.add_rounded),
        label: Text('New playlist', style: T.ui(14.5, w: FontWeight.w700, color: c.goldInk)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 110), children: [
        Text('Your own order of surahs and passages, with your reciter, and a reminder when you want it.',
            style: T.ui(13.5, color: c.fg2)),
        const SizedBox(height: 12),
        for (final p in s.playlists) ...[
          _PlaylistCard(p),
          const SizedBox(height: 10),
        ],
        const Label('Start from a ready list'),
        for (final (name, items, at) in playlistTemplates)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: c.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                title: Text(name, style: T.ui(15, w: FontWeight.w700, color: c.fg)),
                subtitle: Text(items.map((it) => repo.surah(it.surah).nameEn).join(' · '), style: T.ui(12.5, color: c.fg2)),
                trailing: Icon(Icons.add_circle_outline_rounded, color: c.gold),
                onTap: () {
                  final p = _new(s, name, items: items, at: at);
                  s.savePlaylist(p);
                  Reminders.instance.requestReschedule?.call();
                  PlaylistEditor.open(context, p.id);
                },
              ),
            ),
          ),
      ]),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  final Playlist p;
  const _PlaylistCard(this.p);
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final repo = context.read<QuranRepository>();
    final pb = context.watch<Playback>();
    final playing = pb.run?.id == p.id;
    final reciter = p.reciterId == null ? 'Your chosen reciter' : reciterById(p.reciterId!).name;
    return Material(
      color: playing ? c.goldWash : c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: playing ? c.gold : c.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => PlaylistEditor.open(context, p.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(16, w: FontWeight.w700, color: c.fg)),
                const SizedBox(height: 2),
                Text('${p.items.length} ${p.items.length == 1 ? 'item' : 'items'} · $reciter', style: T.ui(12.5, color: c.fg2)),
                if (p.items.isNotEmpty)
                  Text(p.items.map((it) => repo.surah(it.surah).nameEn).join(' · '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12, color: c.fg3)),
                const SizedBox(height: 4),
                Row(children: [
                  Icon(p.remind ? Icons.notifications_active_rounded : Icons.notifications_off_outlined, size: 15, color: p.remind ? c.gold : c.fg3),
                  const SizedBox(width: 5),
                  Flexible(child: Text(remindLabel(context, p), style: T.ui(12, color: p.remind ? c.gold : c.fg3))),
                ]),
              ]),
            ),
            Opacity(
              // An empty list has nothing to play: the button says so.
              opacity: p.items.isEmpty ? 0.4 : 1,
              child: Material(
                color: c.gold,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: p.items.isEmpty
                      ? null
                      : () {
                          pb.playPlaylist(p);
                          Nav.nowPlaying(context);
                        },
                  child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Icon(Icons.play_arrow_rounded, size: 30, color: c.goldInk, semanticLabel: 'Play ${p.name}'),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class PlaylistEditor extends StatefulWidget {
  final String id;

  /// Made just now by "New playlist": left as it was made (no items, the
  /// name it was given), it is removed again on the way out, so lists that
  /// were never filled do not pile up.
  final bool fresh;
  const PlaylistEditor({super.key, required this.id, this.fresh = false});

  static void open(BuildContext context, String id, {bool fresh = false}) =>
      Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'playlist_edit'), builder: (_) => PlaylistEditor(id: id, fresh: fresh)));

  @override
  State<PlaylistEditor> createState() => _PlaylistEditorState();
}

class _PlaylistEditorState extends State<PlaylistEditor> {
  late final Settings _settings;
  late final TextEditingController _name;
  late final String _madeAs;

  // The last version shown: a deleted list stays on its page while the page
  // closes, instead of a blank one.
  Playlist? _shown;

  Playlist? get p => _settings.playlistById(widget.id);

  @override
  void initState() {
    super.initState();
    _settings = context.read<Settings>();
    _madeAs = p?.name ?? '';
    _name = TextEditingController(text: _madeAs);
  }

  @override
  void dispose() {
    _name.dispose();
    if (widget.fresh) {
      // After this frame: the tree is locked while a page is disposed.
      final s = _settings, id = widget.id, name = _madeAs;
      scheduleMicrotask(() {
        final list = s.playlistById(id);
        if (list != null && list.items.isEmpty && list.name == name) s.removePlaylist(id);
      });
    }
    Reminders.instance.requestReschedule?.call();
    super.dispose();
  }

  void _save(void Function(Playlist p) change) {
    final list = p;
    if (list == null) return;
    // Playback plays this same list: an item moved or removed while it plays
    // must not change which item is playing and what comes after it.
    final pb = context.read<Playback>();
    final playing = identical(pb.run, list) ? pb.runItem : null;
    final count = list.items.length;
    change(list);
    _settings.savePlaylist(list);
    if (playing != null) keepRunOnItem(pb, list, playing, count);
  }

  Future<void> _delete(Playlist list) async {
    if (list.items.isNotEmpty) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Delete ${list.name}?'),
          content: Text('Its ${list.items.length == 1 ? 'item' : '${list.items.length} items'} and its reminder go. Downloads stay on this phone.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    // Deleted while it plays: the recitation goes on, the list does not.
    final pb = context.read<Playback>();
    if (pb.run?.id == list.id) pb.stopPlaylist();
    _settings.removePlaylist(list.id);
    Navigator.pop(context);
  }

  /// Who recites surah [n] of this list: its reciter, or the voice that
  /// stands in for a surah the reciter did not record.
  Reciter _voiceFor(int n) => Playback.standInFor(_reciter, n) ?? _reciter;

  /// Whether a chosen passage of surah [n] plays as chosen.
  bool _ayahWise(int n) => context.read<Playback>().ayahWiseWith(_voiceFor(n));

  Future<void> _addSurah() async {
    final n = await showSurahPicker(context, reciter: _reciter);
    if (n == null || !mounted) return;
    final s = context.read<QuranRepository>().surah(n);
    _save((x) => x.items.add(PlaylistItem(n, 1, s.ayahs)));
  }

  Reciter get _reciter {
    final id = (p ?? _shown)?.reciterId;
    return id == null ? _settings.reciter : reciterById(id);
  }

  bool _downloading = false;

  /// Saves every surah of the list with its reciter (and the translation
  /// voice when it is heard), one after another.
  Future<void> _download() async {
    final list = p;
    if (list == null) return;
    final s = context.read<Settings>();
    final dl = context.read<Downloads>();
    final r = _reciter;
    final voice = s.listenMode == ListenMode.arabic ? null : s.translationVoice;
    setState(() => _downloading = true);
    try {
      for (final n in {for (final it in list.items) it.surah}) {
        if (!mounted || !_downloading) break;
        // A surah the reciter did not record is saved with the voice that
        // stands in for it: that is the recording that plays.
        final who = Playback.standInFor(r, n) ?? r;
        if (!who.has(n) || dl.recordFor(n, who.id) != null) continue;
        await dl.download(surah: n, reciter: who, translations: [s.translationId], voice: voice);
      }
      if (mounted && _downloading) toast(context, '${list.name} is saved on this phone');
    } catch (e) {
      if (mounted) toast(context, 'Download stopped: ${e.toString().split('\n').first}');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _editItem(int i) async {
    final list = p!;
    final it = list.items[i];
    if (!_ayahWise(it.surah)) return toast(context, Playback.noAyahReason(_voiceFor(it.surah)));
    final s = context.read<QuranRepository>().surah(it.surah);
    final r = await showRangeSheet(context, s, it.from, it.to);
    if (r != null) _save((x) => x.items[i] = PlaylistItem(it.surah, r.$1, r.$2));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    context.watch<Settings>();
    final list = p ?? _shown;
    if (list == null) return Scaffold(appBar: AppBar(backgroundColor: c.bg));
    _shown = list;
    final repo = context.read<QuranRepository>();
    final dlw = context.watch<Downloads>();
    final reciter = list.reciterId == null ? null : reciterById(list.reciterId!);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: c.bg,
        title: Text('Edit playlist', style: T.display(19, w: FontWeight.w700, color: c.fg)),
        actions: [
          IconButton(
            tooltip: 'Delete playlist',
            icon: Icon(Icons.delete_outline_rounded, color: c.fg2),
            onPressed: () => _delete(list),
          ),
        ],
      ),
      floatingActionButton: list.items.isEmpty
          ? null
          : FloatingActionButton.extended(
              backgroundColor: c.gold,
              foregroundColor: c.goldInk,
              onPressed: () {
                context.read<Playback>().playPlaylist(list);
                Nav.nowPlaying(context);
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text('Play', style: T.ui(15, w: FontWeight.w700, color: c.goldInk)),
            ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 110), children: [
        TextField(
          controller: _name,
          style: T.ui(18, w: FontWeight.w700, color: c.fg),
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(Settings.playlistNameMax)],
          decoration: InputDecoration(
            labelText: 'Name',
            filled: true,
            fillColor: c.raised,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
          onChanged: (v) => _save((x) => x.name = v.trim().isEmpty ? 'My playlist' : v.trim()),
        ),
        const Label('Reciter'),
        Material(
          color: c.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            leading: reciter == null ? CircleAvatar(backgroundColor: c.raised, child: Icon(Icons.person_rounded, color: c.fg2)) : ReciterAvatar(reciter, size: 44),
            title: Text(reciter?.name ?? 'Whoever is chosen in the player', style: T.ui(15, w: FontWeight.w700, color: c.fg)),
            subtitle: Text(reciter?.syncLabel ?? 'Pick one to always hear this list in that voice', style: T.ui(12, color: c.fg3)),
            trailing: Text('Change', style: T.ui(12.5, w: FontWeight.w700, color: c.gold)),
            onTap: () => showReciterSheet(context, selected: list.reciterId, onPick: (r) => _save((x) => x.reciterId = r.id)),
          ),
        ),
        Label('In this order · ${list.items.length}'),
        if (list.items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('Add surahs, then drag them into the order you like.', style: T.ui(13.5, color: c.fg2)),
          ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: list.items.length,
          onReorderItem: (a, b) => _save((x) => x.items.insert(b, x.items.removeAt(a))),
          itemBuilder: (_, i) {
            final it = list.items[i];
            final s = repo.surah(it.surah);
            return Padding(
              key: ValueKey('${it.surah}:${it.from}:${it.to}:$i'),
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: c.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _editItem(i),
                  child: SizedBox(
                    height: 64,
                    child: Row(children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Icon(Icons.drag_indicator_rounded, color: c.fg3)),
                      ),
                      StarNumber(i + 1, size: 32),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.nameEn, style: T.ui(15, w: FontWeight.w700, color: c.fg)),
                          Text(_ayahWise(it.surah) || itemRange(s, it) == (1, s.ayahs) ? itemLabel(s, it) : '${itemLabel(s, it)} · plays the whole surah with this reciter',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, color: c.fg2)),
                        ]),
                      ),
                      if (dlw.recordFor(it.surah, _voiceFor(it.surah).id) != null)
                        Padding(padding: const EdgeInsets.only(right: 2), child: Icon(Icons.download_done_rounded, size: 18, color: c.emerald)),
                      RoundIcon(Icons.close_rounded, tooltip: 'Remove ${s.nameEn}', size: 40, color: c.fg3, onTap: () => _save((x) => x.items.removeAt(i))),
                      const SizedBox(width: 6),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
        GhostButton('Add a surah', icon: Icons.add_rounded, expand: true, onTap: _addSurah),
        if (!context.read<Playback>().ayahWiseWith(_reciter))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
                '${_reciter.name} has no ayah timings, so ${_reciter.voices.isEmpty ? 'every item plays' : 'the surahs it recorded play'} as a whole surah. To play chosen ayahs, pick a reciter marked Ayah sync or Word sync.',
                style: T.ui(12.5, color: c.fg2, height: 1.4)),
          ),
        if (dlw.supported && list.items.isNotEmpty) ...[
          const Label('Offline'),
          Builder(builder: (context) {
            final dl = dlw;
            final surahs = {for (final it in list.items) it.surah};
            final saved = surahs.where((n) => dl.recordFor(n, _voiceFor(n).id) != null).length;
            final job = dl.jobs.values.where((j) => surahs.contains(j.surah) && j.reciterId == _voiceFor(j.surah).id).firstOrNull;
            return Material(
              color: saved == surahs.length ? c.emeraldWash : c.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Icon(saved == surahs.length ? Icons.offline_pin_rounded : Icons.download_rounded, color: saved == surahs.length ? c.emerald : c.gold),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(saved == surahs.length ? 'Saved: plays at once, even offline' : '$saved of ${surahs.length} surahs saved with ${_reciter.name}',
                          style: T.ui(14, w: FontWeight.w700, color: c.fg)),
                    ),
                  ]),
                  if (job != null) ...[
                    const SizedBox(height: 10),
                    Text('${repo.surah(job.surah).nameEn}…', style: T.ui(12, color: c.fg3)),
                    const SizedBox(height: 6),
                    ValueListenableBuilder<double>(
                      valueListenable: job.progress,
                      builder: (_, v, _) => LinearProgressIndicator(value: v, color: c.gold, backgroundColor: c.line),
                    ),
                  ],
                  if (saved < surahs.length) ...[
                    const SizedBox(height: 10),
                    _downloading
                        ? GhostButton('Stop', icon: Icons.stop_rounded, expand: true, onTap: () {
                            setState(() => _downloading = false);
                            if (job != null) dl.cancel(job.surah, job.reciterId);
                          })
                        : GoldButton('Download playlist', icon: Icons.download_rounded, expand: true, onTap: _download),
                    const SizedBox(height: 6),
                    Text('Then the next surah and the next reciter start at once, with no waiting.', style: T.ui(12, color: c.fg3)),
                  ],
                ]),
              ),
            );
          }),
        ],
        const Label('Playing'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeTrackColor: c.gold,
          value: list.repeat,
          onChanged: (v) => _save((x) => x.repeat = v),
          title: Text('Repeat the playlist', style: T.ui(15, w: FontWeight.w700, color: c.fg)),
          subtitle: Text('Start again from the first item after the last', style: T.ui(12.5, color: c.fg3)),
        ),
        Row(children: [
          Expanded(
            child: GhostButton('Shuffle play', icon: Icons.shuffle_rounded, expand: true, onTap: list.items.length < 2
                ? null
                : () {
                    final shuffled = list.copy(id: list.id, name: list.name)..items.shuffle();
                    context.read<Playback>().playPlaylist(shuffled);
                    Nav.nowPlaying(context);
                  }),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GhostButton('Duplicate', icon: Icons.copy_all_rounded, expand: true, onTap: () {
              const suffix = ' (copy)';
              const room = Settings.playlistNameMax - suffix.length;
              final base = list.name.length > room ? list.name.substring(0, room).trimRight() : list.name;
              final copy = list.copy(id: _settings.newPlaylistId(), name: _settings.uniquePlaylistName('$base$suffix'));
              _settings.savePlaylist(copy);
              Navigator.pushReplacement(context, MaterialPageRoute(settings: const RouteSettings(name: 'playlist_edit'), builder: (_) => PlaylistEditor(id: copy.id)));
              toast(context, 'Copied as "${copy.name}"');
            }),
          ),
        ]),
        const Label('Reminder'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeTrackColor: c.gold,
          value: list.remind,
          onChanged: (v) => _save((x) => x.remind = v),
          title: Text('Remind me to listen', style: T.ui(15, w: FontWeight.w700, color: c.fg)),
          subtitle: Text(remindLabel(context, list), style: T.ui(12.5, color: c.fg3)),
        ),
        if (list.remind) ...[
          Material(
            color: c.raised,
            borderRadius: BorderRadius.circular(16),
            child: ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              leading: Icon(Icons.schedule_rounded, color: c.gold),
              title: Text(TimeOfDay(hour: list.remindAt ~/ 60, minute: list.remindAt % 60).format(context), style: T.display(20, w: FontWeight.w700, color: c.fg)),
              subtitle: Text('Tap to change the time', style: T.ui(12, color: c.fg3)),
              onTap: () async {
                final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: list.remindAt ~/ 60, minute: list.remindAt % 60));
                if (t != null) _save((x) => x.remindAt = t.hour * 60 + t.minute);
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            for (final (d, n) in const [(1, 'M'), (2, 'T'), (3, 'W'), (4, 'T'), (5, 'F'), (6, 'S'), (7, 'S')])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Semantics(
                    button: true,
                    selected: list.days.contains(d),
                    label: const ['', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][d],
                    excludeSemantics: true,
                    child: Material(
                      color: list.days.contains(d) ? c.gold : c.raised,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _save((x) {
                          if (x.days.contains(d)) {
                            if (x.days.length > 1) x.days.remove(d);
                          } else {
                            x.days.add(d);
                          }
                        }),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: Center(child: Text(n, style: T.ui(15, w: FontWeight.w800, color: list.days.contains(d) ? c.goldInk : c.fg))),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ],
      ]),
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

/// Picks ayahs [from]..[to] of [s]; returns the range, or null.
Future<(int, int)?> showRangeSheet(BuildContext context, SurahInfo s, int from, int to) {
  // A stored range is kept inside the surah, so "Done" never returns one
  // that is not.
  var (a, b) = itemRange(s, PlaylistItem(s.number, from, to));
  return showOvSheet<(int, int)>(context, title: s.nameEn, name: 'Ayahs', builder: (ctx) {
    return StatefulBuilder(builder: (ctx, set) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          AyahField(
              label: 'From ayah',
              surah: s,
              value: a,
              max: s.ayahs,
              onChanged: (v) => set(() {
                    a = v;
                    if (b < a) b = a;
                  })),
          const SizedBox(width: 10),
          AyahField(
              label: 'To ayah',
              surah: s,
              value: b,
              max: s.ayahs,
              onChanged: (v) => set(() {
                    b = v;
                    if (a > b) a = b;
                  })),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          OvChip('Whole surah', selected: a == 1 && b == s.ayahs, onTap: () => set(() => (a, b) = (1, s.ayahs))),
        ]),
        const SizedBox(height: 16),
        GoldButton('Done', icon: Icons.check_rounded, expand: true, onTap: () => Navigator.pop(ctx, (a, b))),
      ]);
    });
  });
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
        PlaylistEditor.open(context, p.id);
      }),
    ]);
  });
}
