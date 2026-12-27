import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/catalog.dart';
import '../data/downloads.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/playback.dart';
import '../state/playlist_facts.dart';
import '../state/playlists.dart';
import '../state/reminders.dart';
import '../state/settings.dart';
import 'playlist_add_sheet.dart';
import 'playlists_screen.dart';
import 'sheets.dart';
import 'shell.dart';
import 'widgets/common.dart';
import 'widgets/line_icon.dart';
import 'widgets/playlist_cover.dart';

/// One playlist: its cover, Play with Shuffle and Repeat, saving it offline,
/// its reminder, and its items in order, each with its own repeat. A ready
/// list plays the same way; saving a copy or editing it makes it the
/// listener's own.
class PlaylistScreen extends StatefulWidget {
  /// A list of the listener's own, or a ready list's [ReadyList.playlistId].
  final String id;

  /// Made just now by "New playlist": left as it was made (no items, the
  /// name it was given), it is removed again on the way out, so lists that
  /// were never filled do not pile up.
  final bool fresh;
  const PlaylistScreen({super.key, required this.id, this.fresh = false});

  static void open(BuildContext context, String id, {bool fresh = false}) =>
      Navigator.of(context).push(_route(id, fresh: fresh));

  static void openReady(BuildContext context, ReadyList r) => open(context, r.playlistId);

  static Route<void> _route(String id, {bool fresh = false}) =>
      MaterialPageRoute(settings: const RouteSettings(name: 'playlist'), builder: (_) => PlaylistScreen(id: id, fresh: fresh));

  /// Asks for the right to show notifications, as the reminders on the
  /// Progress screen do. Replaced in tests.
  @visibleForTesting
  static Future<bool> Function() askForNotifications = () => Reminders.instance.requestPermission();

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late final Settings _settings = context.read<Settings>();
  late final PlaylistFacts _facts = PlaylistFacts.of(context.read<Downloads>(), context.read<Settings>(), context.read<Playback>())..retryUnknown();
  late final String _madeAs = _list?.name ?? '';

  // The last version shown: a deleted list stays on its page while the page
  // closes, instead of a blank one.
  Playlist? _shown;
  bool _downloading = false;

  bool get _ready => widget.id.startsWith(ReadyList.idPrefix);

  Playlist? get _list => _ready ? ReadyPlaylists.of(_settings.prefs).byPlaylistId(widget.id) : _settings.playlistById(widget.id);

  @override
  void initState() {
    super.initState();
    _madeAs; // the name it was made with, before any rename
  }

  @override
  void dispose() {
    if (widget.fresh) {
      // After this frame: the tree is locked while a page is disposed.
      final s = _settings, id = widget.id, name = _madeAs;
      scheduleMicrotask(() {
        final list = s.playlistById(id);
        if (list != null && list.items.isEmpty && list.name == name) s.removePlaylist(id);
      });
    }
    super.dispose();
  }

  /// The notifications follow the lists: their names, how many items they
  /// have, their times, and their place among the lists.
  static void _reschedule() => Reminders.instance.requestReschedule?.call();

  /// Changes the list and keeps it. A ready list keeps only its Shuffle and
  /// Repeat; anything else is done to a copy (see [_makeOwn]).
  void _save(void Function(Playlist p) change) {
    final list = _list;
    if (list == null) return;
    if (list.isReady) {
      setState(() => change(list));
      ReadyPlaylists.of(_settings.prefs).save();
      return;
    }
    // Playback plays this same list: an item moved or removed while it plays
    // must not change which item is playing and what comes after it.
    final pb = context.read<Playback>();
    final playing = identical(pb.run, list) ? pb.runItem : null;
    final count = list.items.length;
    change(list);
    _settings.savePlaylist(list);
    if (playing != null) keepRunOnItem(pb, list, playing, count);
    if (list.remind) _reschedule();
  }

  /// Saves a ready list as the listener's own; with [open], its page takes
  /// this one's place, to edit it.
  void _makeOwn(Playlist ready, {bool open = false}) {
    // Edit opens the copy saved before, if there is one: not a second copy.
    final saved = open ? _copyOf(ready) : null;
    final copy = saved ?? saveReadyCopy(_settings, ready);
    if (open) {
      Navigator.of(context).pushReplacement(PlaylistScreen._route(copy.id));
    } else {
      toast(context, 'Saved to your playlists as "${copy.name}"');
    }
  }

  Reciter get _reciter {
    final id = (_list ?? _shown)?.reciterId;
    return id == null ? _settings.reciter : reciterById(id);
  }

  /// Who recites surah [n] of this list: its reciter, or the voice that
  /// stands in for a surah the reciter did not record.
  Reciter _voiceFor(int n) => Playback.standInFor(_reciter, n) ?? _reciter;

  /// Whether a chosen passage of surah [n] plays as chosen.
  bool _ayahWise(int n) => context.read<Playback>().ayahWiseWith(_voiceFor(n));

  // ---------------------------------------------------------------- actions

  Future<void> _rename(Playlist list) async {
    final name = await showDialog<String>(context: context, builder: (_) => _RenameDialog(name: list.name));
    if (name == null || !mounted) return;
    _save((x) => x.name = name.trim().isEmpty ? 'My playlist' : name.trim());
  }

  void _duplicate(Playlist list) {
    const suffix = ' (copy)';
    const room = Settings.playlistNameMax - suffix.length;
    final base = list.name.length > room ? list.name.substring(0, room).trimRight() : list.name;
    final copy = list.copy(id: _settings.newPlaylistId(), name: _settings.uniquePlaylistName('$base$suffix'));
    _settings.savePlaylist(copy);
    if (copy.remind) _reschedule();
    Navigator.of(context).pushReplacement(PlaylistScreen._route(copy.id));
    toast(context, 'Copied as "${copy.name}"');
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
    _reschedule(); // the lists after it moved up a place
    Navigator.pop(context);
  }

  void _more(Playlist list) {
    showOvSheet(context, title: list.name, name: 'Playlist options', builder: (ctx) {
      Widget row(String icon, String label, VoidCallback onTap) => _SheetRow(icon: icon, label: label, onTap: () {
            Navigator.pop(ctx);
            onTap();
          });
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (list.isReady) ...[
          row(LineIcons.plus, 'Save a copy', () => _makeOwn(list)),
          row(LineIcons.pencil, 'Edit (saves a copy first)', () => _makeOwn(list, open: true)),
        ] else ...[
          row(LineIcons.pencil, 'Rename', () => _rename(list)),
          row(LineIcons.plus, 'Duplicate', () => _duplicate(list)),
          row(LineIcons.trash, 'Delete', () => _delete(list)),
        ],
      ]);
    });
  }

  void _itemMore(Playlist list, int i) {
    final it = list.items[i];
    final s = context.read<QuranRepository>().surah(it.surah);
    showOvSheet(context, title: s.nameEn, name: 'Playlist item options', builder: (ctx) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _SheetRow(
            icon: LineIcons.pencil,
            label: 'Change ayahs',
            onTap: () {
              Navigator.pop(ctx);
              _editItem(list, i);
            }),
        _SheetRow(
            icon: LineIcons.trash,
            label: 'Remove',
            onTap: () {
              Navigator.pop(ctx);
              _remove(list, i);
            }),
      ]);
    });
  }

  Future<void> _editItem(Playlist list, int i) async {
    final it = list.items[i];
    if (!_ayahWise(it.surah)) return toast(context, Playback.noAyahReason(_voiceFor(it.surah)));
    final s = context.read<QuranRepository>().surah(it.surah);
    final r = await showRangeSheet(context, s, it.from, it.to);
    if (r == null || !mounted || i >= list.items.length || !identical(list.items[i], it)) return;
    _save((x) => x.items[i] = PlaylistItem(it.surah, r.$1, r.$2, reps: it.reps));
  }

  void _remove(Playlist list, int i) {
    final it = list.items[i];
    final name = context.read<QuranRepository>().surah(it.surah).nameEn;
    _save((x) => x.items.removeAt(i));
    final pl = PlColors.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        backgroundColor: pl.fg,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        duration: const Duration(seconds: 4),
        content: Row(children: [
          Expanded(child: Text('Removed $name', style: T.ui(14, w: FontWeight.w700, color: pl.ink))),
          TextButton(
            onPressed: () {
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              final now = _list;
              if (now == null || !mounted) return;
              _save((x) => x.items.insert(i.clamp(0, x.items.length), it));
            },
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            child: Text('Undo', style: T.ui(14, w: FontWeight.w800, color: const Color(0xFF5B4313))),
          ),
        ]),
      ));
  }

  /// Saves every surah of the list with its reciter (and the translation
  /// voice when it is heard), one after another.
  Future<void> _download(Playlist list) async {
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

  void _stopDownload(Playlist list) {
    final dl = context.read<Downloads>();
    setState(() => _downloading = false);
    for (final n in {for (final it in list.items) it.surah}) {
      final job = dl.jobFor(n, _voiceFor(n).id);
      if (job != null) dl.cancel(job.surah, job.reciterId);
    }
  }

  void _addSheet(Playlist list) => showAddSheet(context, list.id, onAdded: (n) {
        if (mounted) toast(context, 'Added $n to ${list.name}');
      });

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pl = PlColors.of(context);
    context.watch<Settings>();
    final pb = context.watch<Playback>();
    final dl = context.watch<Downloads>();
    final list = _list ?? _shown;
    if (list == null) return Scaffold(backgroundColor: c.bg);
    _shown = list;
    final repo = context.read<QuranRepository>();
    final top = MediaQuery.paddingOf(context).top;
    final look = coverOf(list);
    final dark = context.isDark;
    // The cover's colours run down from the top, as on the board.
    final tintA = dark ? Color.lerp(look.colors.first, c.bg, 0.27)! : Color.lerp(c.bg, look.colors.first, 0.16)!;
    final tintB = dark ? Color.lerp(look.colors.last, c.bg, 0.05)! : Color.lerp(c.bg, look.colors.first, 0.06)!;
    final empty = list.items.isEmpty;

    return Scaffold(
      backgroundColor: c.bg,
      body: Stack(children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: top + 560,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, (top + 300) / (top + 560), 1],
                  colors: [tintA, tintB, c.bg]),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: _facts,
          builder: (context, _) => ListView(padding: EdgeInsets.fromLTRB(0, 0, 0, 32 + MediaQuery.paddingOf(context).bottom), children: [
            Container(
              height: top + 56,
              padding: EdgeInsets.fromLTRB(8, top + 8, 8, 0),
              child: Row(children: [
                BoardIconButton(LineIcons.back, label: 'Back', onTap: () => Navigator.maybePop(context)),
                const Spacer(),
                BoardIconButton(LineIcons.dots,
                    label: list.isReady ? 'More: save a copy, edit' : 'More: rename, duplicate, delete', fill: true, iconSize: 22, onTap: () => _more(list)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                empty
                    ? const EmptyCover()
                    : PlaylistCover(list,
                        size: 108,
                        titles: coverTitles(repo, list),
                        shadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 12))]),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Semantics(
                      header: true,
                      child: Text(list.name, maxLines: 3, overflow: TextOverflow.ellipsis, style: T.display(26, color: pl.fg).copyWith(height: 1.1)),
                    ),
                    const SizedBox(height: 4),
                    Text(listMeta(_facts, list), style: T.ui(13.5, color: pl.meta)),
                    if (empty)
                      _TextLink(icon: LineIcons.pencil, label: 'Rename', onTap: () => _rename(list))
                    else
                      _ReciterButton(
                        reciter: _reciter,
                        onTap: () => list.isReady
                            // A ready list plays with the reciter chosen in the player.
                            ? showReciterSheet(context)
                            : showReciterSheet(context, selected: list.reciterId, onPick: (r) => _save((x) => x.reciterId = r.id)),
                      ),
                  ]),
                ),
              ]),
            ),
            if (empty)
              _NothingYet(onAdd: () => _addSheet(list))
            else ...[
              _Controls(list: list, onShuffle: () => _save((x) => x.shuffle = !x.shuffle), onRepeat: () => _save((x) => x.repeat = !x.repeat)),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: _offlineTile(list, dl)),
                    const SizedBox(width: 10),
                    Expanded(child: list.isReady ? _copyTile(list) : _reminderTile(list)),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 16, 0),
                child: Row(children: [
                  Expanded(
                    child: Semantics(header: true, child: Text('In this order', style: T.display(17, w: FontWeight.w700, color: pl.fg).copyWith(height: 1.2))),
                  ),
                  list.isReady
                      ? _OutlinePill(icon: LineIcons.pencil, label: 'Edit', semantics: 'Edit: saves a copy of ${list.name}', onTap: () => _makeOwn(list, open: true))
                      : _OutlinePill(icon: LineIcons.plus, label: 'Add', semantics: 'Add surahs or ayahs', onTap: () => _addSheet(list)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
                child: Text(
                    list.isReady
                        ? 'Tap an item to play from there. Edit to change the order or the repeats.'
                        : 'Tap an item to play from there. Hold the handle to move it, swipe left to remove.',
                    style: T.ui(12.5, color: pl.fg3, height: 1.4)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  padding: EdgeInsets.zero,
                  itemCount: list.items.length,
                  proxyDecorator: (child, _, _) => Material(type: MaterialType.transparency, child: child),
                  onReorderItem: (a, b) => _save((x) => x.items.insert(b, x.items.removeAt(a))),
                  itemBuilder: (_, i) {
                    final it = list.items[i];
                    final row = _ItemRow(
                      list: list,
                      index: i,
                      facts: _facts,
                      playing: identical(pb.run, list) && pb.runIndex == i,
                      ayahWise: _ayahWise(it.surah),
                      onPlay: () {
                        if (identical(pb.run, list) && pb.runIndex == i) {
                          Nav.nowPlaying(context);
                        } else {
                          unawaited(pb.playPlaylist(list, index: i));
                        }
                      },
                      onReps: list.isReady
                          ? null
                          : () {
                              const steps = PlaylistItem.repSteps;
                              final at = steps.indexOf(it.reps);
                              _save((x) => x.items[i] = it.withReps(steps[(at + 1) % steps.length]));
                            },
                      onMore: list.isReady ? null : () => _itemMore(list, i),
                    );
                    return Padding(
                      key: ObjectKey(it),
                      padding: const EdgeInsets.only(bottom: 6),
                      child: list.isReady
                          ? row
                          : Dismissible(
                              key: ObjectKey(it),
                              direction: DismissDirection.endToStart,
                              background: _RemoveBehind(pl),
                              onDismissed: (_) => _remove(list, list.items.indexWhere((x) => identical(x, it))),
                              child: row,
                            ),
                    );
                  },
                ),
              ),
              if (!pb.ayahWiseWith(_reciter) && list.items.any((it) => itemRange(repo.surah(it.surah), it) != (1, repo.surah(it.surah).ayahs)))
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                  child: Text(
                      '${_reciter.name} has no ayah timings, so ${_reciter.voices.isEmpty ? 'every item plays' : 'the surahs it recorded play'} as a whole surah. To play chosen ayahs, pick a reciter marked Ayah sync or Word sync.',
                      style: T.ui(12.5, color: pl.fg3, height: 1.4)),
                ),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _offlineTile(Playlist list, Downloads dl) {
    final pl = PlColors.of(context);
    if (!dl.supported) {
      return _Tile(icon: LineIcons.download, title: 'Save offline', sub: 'In the phone app', onTap: null);
    }
    final off = _facts.offline(list);
    final all = off.count > 0 && off.saved == off.count;
    if (all) {
      return _Tile(
        icon: LineIcons.checkCircle,
        iconColor: pl.saved,
        title: 'Saved offline',
        sub: fmtBytes(off.savedBytes),
        onTap: () => toast(context, 'Every surah of ${list.name} plays without internet'),
      );
    }
    if (_downloading) {
      return _Tile(
        icon: LineIcons.close,
        title: 'Saving…',
        sub: '${off.saved} of ${off.count} saved',
        semantics: 'Saving offline, ${off.saved} of ${off.count} surahs saved. Tap to stop',
        onTap: () => _stopDownload(list),
      );
    }
    final left = off.count - off.saved;
    final sub = off.leftBytes != null
        ? off.saved > 0
            ? '${fmtBytes(off.leftBytes!)} left'
            : fmtBytes(off.leftBytes!)
        : '$left ${left == 1 ? 'surah' : 'surahs'}${off.saved > 0 ? ' left' : ''}';
    return _Tile(icon: LineIcons.download, title: 'Save offline', sub: sub, onTap: () => _download(list));
  }

  Widget _reminderTile(Playlist list) => _Tile(
        icon: LineIcons.bell,
        title: 'Reminder',
        sub: remindShort(context, list),
        semantics: 'Reminder: ${list.remind ? remindLabel(context, list) : 'off'}. Change',
        onTap: () => showPlaylistReminder(context, list.id),
      );

  /// The listener's own copy of ready list [ready], if one was saved.
  Playlist? _copyOf(Playlist ready) {
    final id = ready.id.substring(ReadyList.idPrefix.length);
    for (final p in _settings.playlists) {
      if (p.ready == id) return p;
    }
    return null;
  }

  Widget _copyTile(Playlist list) {
    final mine = _copyOf(list);
    if (mine != null) {
      return _Tile(
        icon: LineIcons.check,
        title: 'Saved as yours',
        sub: mine.name,
        semantics: 'Saved as yours: ${mine.name}. Open it',
        onTap: () => Navigator.of(context).pushReplacement(PlaylistScreen._route(mine.id)),
      );
    }
    return _Tile(icon: LineIcons.plus, title: 'Save a copy', sub: 'Make it yours', onTap: () => _makeOwn(list));
  }
}

/// Asks for a playlist's new name.
class _RenameDialog extends StatefulWidget {
  final String name;
  const _RenameDialog({required this.name});

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _ctl = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Rename playlist'),
        content: TextField(
          controller: _ctl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(Settings.playlistNameMax)],
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, _ctl.text), child: const Text('Save')),
        ],
      );
}

/// Play (or Pause), Shuffle and Repeat, and a line that says what happens at
/// the end.
class _Controls extends StatelessWidget {
  final Playlist list;
  final VoidCallback onShuffle, onRepeat;
  const _Controls({required this.list, required this.onShuffle, required this.onRepeat});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final pb = context.watch<Playback>();
    final repo = context.read<QuranRepository>();
    final here = pb.run?.id == list.id;
    final playing = here && pb.playing;
    final last = repo.surah(list.items.last.surah).nameEn;
    final line = list.shuffle && list.repeat
        ? 'A new order every round, and it keeps going.'
        : list.shuffle
            ? 'A new order, then it stops.'
            : list.repeat
                ? 'Starts again after $last.'
                : 'Stops after $last.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Row(children: [
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              label: '${playing ? 'Pause' : 'Play'} ${list.name}',
              excludeSemantics: true,
              child: Material(
                color: pl.gold,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => playOrPause(context, list),
                  child: SizedBox(
                    height: 52,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      LineIcon(playing ? LineIcons.pause : LineIcons.play, size: 22, color: pl.ink, fill: true),
                      const SizedBox(width: 8),
                      Flexible(child: Text(playing ? 'Pause' : 'Play', maxLines: 1, style: T.ui(16, w: FontWeight.w800, color: pl.ink))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _Toggle(icon: LineIcons.shuffle, label: 'Shuffle', on: list.shuffle, onTap: onShuffle),
          const SizedBox(width: 10),
          _Toggle(icon: LineIcons.loop, label: 'Repeat the playlist', on: list.repeat, onTap: onRepeat),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Text(line, style: T.ui(12.5, color: pl.meta, height: 1.4)),
      ),
    ]);
  }
}

/// A 52 px round button that stays on until tapped again.
class _Toggle extends StatelessWidget {
  final String icon, label;
  final bool on;
  final VoidCallback onTap;
  const _Toggle({required this.icon, required this.label, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Semantics(
      container: true,
      button: true,
      toggled: on,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: on ? pl.gold.withValues(alpha: 0.18) : Colors.transparent,
        shape: CircleBorder(side: BorderSide(color: on ? pl.gold : pl.fg.withValues(alpha: 0.22), width: 1.5)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 52, height: 52, child: Center(child: LineIcon(icon, size: 22, color: on ? pl.goldLight : pl.fg))),
        ),
      ),
    );
  }
}

/// The reciter under the name: photo, name and a chevron, 44 high.
class _ReciterButton extends StatelessWidget {
  final Reciter reciter;
  final VoidCallback onTap;
  const _ReciterButton({required this.reciter, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Semantics(
        container: true,
        button: true,
        label: 'Reciter for this playlist: ${reciter.name}. Change',
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ReciterAvatar(reciter, size: 28),
              const SizedBox(width: 8),
              Flexible(child: Text(reciter.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(13.5, w: FontWeight.w600, color: pl.fg))),
              const SizedBox(width: 8),
              LineIcon(LineIcons.chevronDown, size: 16, color: pl.fg2),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A small gold text button with an icon, 44 high ("Rename").
class _TextLink extends StatelessWidget {
  final String icon, label;
  final VoidCallback onTap;
  const _TextLink({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            LineIcon(icon, size: 16, color: pl.gold),
            const SizedBox(width: 6),
            Text(label, style: T.ui(13.5, w: FontWeight.w700, color: pl.gold)),
          ]),
        ),
      ),
    );
  }
}

/// A list with nothing in it yet: what can go in, and the button for it.
class _NothingYet extends StatelessWidget {
  final VoidCallback onAdd;
  const _NothingYet({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
      child: Column(children: [
        Text('Nothing here yet', textAlign: TextAlign.center, style: T.display(17, w: FontWeight.w700, color: pl.fg).copyWith(height: 1.2)),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 290),
          child: Text('Add whole surahs, a few ayahs, or what is playing now.',
              textAlign: TextAlign.center, style: T.ui(13.5, color: pl.fg2, height: 1.45)),
        ),
        const SizedBox(height: 14),
        BoardGoldButton('Add surahs or ayahs', onTap: onAdd),
      ]),
    );
  }
}

/// A 60 px button of the two under Play: an icon in its square, a title and
/// a line under it.
class _Tile extends StatelessWidget {
  final String icon, title, sub;
  final String? semantics;
  final Color? iconColor;
  final VoidCallback? onTap;
  const _Tile({required this.icon, required this.title, required this.sub, this.onTap, this.iconColor, this.semantics});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: semantics ?? '$title: $sub',
      excludeSemantics: true,
      child: Material(
        color: pl.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: pl.edge)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: pl.field, borderRadius: BorderRadius.circular(10)),
                  alignment: Alignment.center,
                  child: LineIcon(icon, size: 19, color: iconColor ?? pl.gold),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(14, w: FontWeight.w700, color: pl.fg)),
                    const SizedBox(height: 1),
                    Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(12, color: pl.fg2, height: 1.25)),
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

/// The gold outlined pill beside "In this order": Add, or Edit on a ready
/// list.
class _OutlinePill extends StatelessWidget {
  final String icon, label, semantics;
  final VoidCallback onTap;
  const _OutlinePill({required this.icon, required this.label, required this.semantics, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return Semantics(
      container: true,
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Container(
              height: 36,
              padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: pl.gold.withValues(alpha: 0.6), width: 1.5)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                LineIcon(icon, size: 18, color: pl.gold, stroke: 2.4),
                const SizedBox(width: 6),
                Text(label, maxLines: 1, textScaler: TextScaler.noScaling, style: T.ui(14, w: FontWeight.w800, color: pl.gold)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// What shows under an item swiped left: red, with Remove.
class _RemoveBehind extends StatelessWidget {
  final PlColors pl;
  const _RemoveBehind(this.pl);

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: pl.remove, borderRadius: BorderRadius.circular(16)),
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: 92,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const LineIcon(LineIcons.trash, size: 20, color: Colors.white),
            const SizedBox(height: 2),
            Text('Remove', maxLines: 1, style: T.ui(12.5, w: FontWeight.w800, color: Colors.white)),
          ]),
        ),
      );
}

/// One item: the handle, its number (bars when it plays), name and passage,
/// its repeat, and More.
class _ItemRow extends StatelessWidget {
  final Playlist list;
  final int index;
  final PlaylistFacts facts;
  final bool playing, ayahWise;
  final VoidCallback onPlay;
  final VoidCallback? onReps, onMore;
  const _ItemRow({
    required this.list,
    required this.index,
    required this.facts,
    required this.playing,
    required this.ayahWise,
    required this.onPlay,
    required this.onReps,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final pb = context.read<Playback>();
    final it = list.items[index];
    final s = context.read<QuranRepository>().surah(it.surah);
    final whole = itemRange(s, it) == (1, s.ayahs);
    final ms = facts.itemMs(list, it);
    final label = itemLabel(s, it);
    final sub = playing
        ? 'Playing now${it.reps > 1 ? ' · ${pb.runRound} of ${it.reps}' : ''}'
        : !ayahWise && !whole
            ? '$label · plays the whole surah'
            : ms == null
                ? label
                : '$label · ${fmtLength(ms)}';
    final r = it.reps;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.only(right: 2),
      decoration: BoxDecoration(
        color: playing ? pl.playingBg : pl.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: playing ? pl.gold : pl.edge),
      ),
      child: Row(children: [
        if (onMore != null)
          ReorderableDragStartListener(
            index: index,
            child: Semantics(
              label: 'Move ${s.nameEn}',
              child: SizedBox(width: 32, height: 44, child: Center(child: LineIcon(LineIcons.handle, size: 18, color: pl.fg3, fill: true))),
            ),
          )
        else
          const SizedBox(width: 10),
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            label: playing ? '${s.nameEn}, playing now. Open the player' : 'Play from ${s.nameEn}. $sub',
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onPlay,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Row(children: [
                  playing
                      ? SizedBox(width: 30, height: 30, child: Center(child: LineIcon(LineIcons.bars, size: 22, color: pl.gold, fill: true)))
                      : ExcludeSemantics(child: BoardStar(index + 1)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(s.nameEn, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: pl.fg, height: 1.25)),
                        const SizedBox(height: 1),
                        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, color: playing ? pl.goldLight : pl.fg2)),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
        Semantics(
          container: true,
          button: onReps != null,
          label: 'Repeat ${s.nameEn}: ${r > 1 ? '$r times' : 'once'}${onReps != null ? '. Tap to change' : ''}',
          excludeSemantics: true,
          child: InkResponse(
            onTap: onReps,
            radius: 22,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 34),
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: r > 1 ? pl.gold.withValues(alpha: 0.16) : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: r > 1 ? pl.gold.withValues(alpha: 0.55) : pl.fg.withValues(alpha: 0.18)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    LineIcon(LineIcons.loop, size: 14, color: r > 1 ? pl.goldLight : pl.fg3, stroke: 2.4),
                    if (r > 1) ...[
                      const SizedBox(width: 2),
                      Text('×$r', textScaler: TextScaler.noScaling, style: T.ui(12.5, w: FontWeight.w800, color: pl.goldLight)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (onMore != null)
          BoardIconButton(LineIcons.dots, label: 'More for ${s.nameEn}: change ayahs, remove', size: 40, iconSize: 20, color: pl.fg2, fill: true, onTap: onMore)
        else
          const SizedBox(width: 6),
      ]),
    );
  }
}

/// A row in an options sheet: an icon and what it does.
class _SheetRow extends StatelessWidget {
  final String icon, label;
  final VoidCallback onTap;
  const _SheetRow({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(children: [
          const SizedBox(width: 4),
          LineIcon(icon, size: 20, color: pl.gold),
          const SizedBox(width: 14),
          Expanded(child: Text(label, style: T.ui(15, w: FontWeight.w600, color: pl.fg))),
        ]),
      ),
    );
  }
}

/// The reminder of list [id]: on or off, its time and its days. Turning it on
/// asks for notifications first, as the Progress screen's reminders do.
Future<void> showPlaylistReminder(BuildContext context, String id) {
  final s = context.read<Settings>();
  return showOvSheet(context, title: 'Reminder', name: 'Playlist reminder', builder: (ctx) => _ReminderSheet(settings: s, id: id));
}

class _ReminderSheet extends StatefulWidget {
  final Settings settings;
  final String id;
  const _ReminderSheet({required this.settings, required this.id});

  @override
  State<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<_ReminderSheet> {
  bool _blocked = false;

  void _save(void Function(Playlist p) change) {
    final p = widget.settings.playlistById(widget.id);
    if (p == null) return;
    change(p);
    widget.settings.savePlaylist(p);
    Reminders.instance.requestReschedule?.call();
    setState(() {});
  }

  Future<void> _turn(bool on) async {
    if (on && !await PlaylistScreen.askForNotifications()) {
      if (mounted) setState(() => _blocked = true);
      return;
    }
    _blocked = false;
    _save((x) => x.remind = on);
  }

  @override
  Widget build(BuildContext context) {
    final pl = PlColors.of(context);
    final c = context.ov;
    final list = widget.settings.playlistById(widget.id);
    if (list == null) return const SizedBox();
    final time = TimeOfDay(hour: list.remindAt ~/ 60, minute: list.remindAt % 60);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        activeTrackColor: pl.gold,
        value: list.remind,
        onChanged: _turn,
        title: Text('Remind me to listen', style: T.ui(15, w: FontWeight.w700, color: pl.fg)),
        subtitle: Text(list.remind ? remindLabel(context, list) : 'A notification opens ${list.name} and plays it', style: T.ui(12.5, color: pl.fg3)),
      ),
      if (_blocked)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Notifications are blocked for One Verse. Allow them in the phone\'s settings to get reminders.',
              style: T.ui(12.5, color: pl.goldLight, height: 1.4)),
        ),
      if (list.remind) ...[
        Material(
          color: c.raised,
          borderRadius: BorderRadius.circular(16),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            leading: LineIcon(LineIcons.bell, size: 22, color: pl.gold),
            title: Text(time.format(context), style: T.display(20, w: FontWeight.w700, color: pl.fg)),
            subtitle: Text('Tap to change the time', style: T.ui(12, color: pl.fg3)),
            onTap: () async {
              final t = await showTimePicker(context: context, initialTime: time);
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
                    color: list.days.contains(d) ? pl.gold : c.raised,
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
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: Center(child: Text(n, style: T.ui(15, w: FontWeight.w800, color: list.days.contains(d) ? pl.ink : pl.fg))),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ],
    ]);
  }
}
