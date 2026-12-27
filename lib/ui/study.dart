import 'ayah_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/tafsir.dart';
import '../state/playback.dart';
import '../state/settings.dart';
import '../state/tafsir_marks.dart';
import 'shell.dart';
import 'tafseer_sheet.dart';
import 'widgets/common.dart';
import 'widgets/line_icon.dart';
import 'widgets/quran_text.dart';

export 'tafseer_sheet.dart' show showTafsirSheet;

// ------------------------------------------------------------------ bookmarks

/// Saves the ayah, or opens its note when it is saved already.
void onBookmarkTap(BuildContext context, int surah, int ayah) {
  final s = context.read<Settings>();
  if (s.bookmarkOf(surah, ayah) == null) {
    s.saveBookmark(surah, ayah);
    // The snackbar outlives the screen it was shown from (the ayah menu, a
    // view that was switched away): its button then opens the note from the
    // app's navigator.
    final nav = Navigator.of(context, rootNavigator: true);
    final lift = toastClearance?.call() ?? 0; // above the player's controls
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Bookmarked $surah:$ayah'),
        duration: const Duration(milliseconds: 3200),
        behavior: lift > 0 ? SnackBarBehavior.floating : null,
        margin: lift > 0 ? EdgeInsets.fromLTRB(15, 5, 15, lift) : null,
        action: SnackBarAction(
          label: 'Add note',
          onPressed: () {
            final at = context.mounted ? context : nav.context;
            if (at.mounted) showBookmarkSheet(at, surah, ayah);
          },
        ),
      ));
  } else {
    showBookmarkSheet(context, surah, ayah);
  }
}

void showBookmarkSheet(BuildContext context, int surah, int ayah) {
  final info = context.read<QuranRepository>().surah(surah);
  showOvSheet(context, title: 'Bookmark · ${info.nameEn} $surah:$ayah', builder: (_) => _BookmarkSheet(surah: surah, ayah: ayah));
}

class _BookmarkSheet extends StatefulWidget {
  final int surah, ayah;
  const _BookmarkSheet({required this.surah, required this.ayah});
  @override
  State<_BookmarkSheet> createState() => _BookmarkSheetState();
}

class _BookmarkSheetState extends State<_BookmarkSheet> {
  late final TextEditingController _note;

  @override
  void initState() {
    super.initState();
    _note = TextEditingController(text: context.read<Settings>().bookmarkOf(widget.surah, widget.ayah)?.note ?? '');
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final s = context.read<Settings>();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _note,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          style: T.ui(15, color: c.fg),
          decoration: InputDecoration(
            hintText: 'Your note (optional): a reflection, a lesson, why this ayah matters to you',
            hintStyle: T.ui(14, color: c.fg3),
            filled: true,
            fillColor: c.raised,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: GhostButton('Remove', icon: Icons.bookmark_remove_rounded, expand: true, onTap: () {
              s.removeBookmark(widget.surah, widget.ayah);
              Navigator.pop(context);
              toast(context, 'Bookmark removed');
            }),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GoldButton('Save', icon: Icons.check_rounded, expand: true, onTap: () {
              s.saveBookmark(widget.surah, widget.ayah, note: _note.text.trim());
              Navigator.pop(context);
            }),
          ),
        ]),
      ]),
    );
  }
}

class BookmarkButton extends StatelessWidget {
  final int surah, ayah;
  final double size;
  final Color? color;
  const BookmarkButton(this.surah, this.ayah, {super.key, this.size = 36, this.color});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final saved = context.select<Settings, bool>((s) => s.bookmarkOf(surah, ayah) != null);
    return RoundIcon(saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
        tooltip: saved ? 'Bookmarked: edit note' : 'Bookmark ayah', size: size, color: saved ? c.gold : color, onTap: () => onBookmarkTap(context, surah, ayah));
  }
}

/// Opens what a bookmark keeps: the ayah in the reader, or the tafseer in
/// the same book at the same ayah.
void openBookmark(BuildContext context, Bookmark b) {
  if (b.isTafsir) {
    showTafsirSheet(context, b.surah, b.ayah, book: b.book);
  } else {
    Nav.surah(context, b.surah, ayah: b.ayah);
  }
}

/// How long ago something was saved: "now", "today", "yesterday", "3 days",
/// then the date.
String savedAgo(DateTime at, DateTime now) {
  if (now.difference(at).inMinutes.abs() < 2) return 'now';
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(at.year, at.month, at.day)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return '$days days';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${at.day} ${months[at.month - 1]}${at.year == now.year ? '' : ' ${at.year}'}';
}

final _rtlStart = RegExp(r'^[^A-Za-z\u0600-\u06FF\u0750-\u077F\uFB50-\uFEFF]*[\u0600-\u06FF\u0750-\u077F\uFB50-\uFEFF]');

/// Right to left when the text starts in Urdu or Arabic.
TextDirection directionOf(String s) => _rtlStart.hasMatch(s) ? TextDirection.rtl : TextDirection.ltr;

/// Ayah bookmarks, whole tafseer, chosen lines and notes, in one list,
/// newest first. A tafseer card has a Tafseer tag and opens the same book at
/// the same ayah; press and hold a card to remove it or change the note.
class BookmarksScreen extends StatelessWidget {
  const BookmarksScreen({super.key});

  static void open(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'bookmarks'), builder: (_) => const BookmarksScreen()));

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final s = context.watch<Settings>();
    final list = s.bookmarks;
    final now = DateTime.now();
    final back = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: c.bg,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: context.isDark
              ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF12302A), Color(0xFF060D0B)], stops: [0, 0.46])
              : null,
          color: context.isDark ? null : c.bg,
        ),
        child: SafeArea(
          bottom: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(back ? 8 : 20, 10, 16, 0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Row(children: [
                  if (back) ...[
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).maybePop(),
                      style: IconButton.styleFrom(minimumSize: const Size(44, 44), fixedSize: const Size(44, 44), padding: EdgeInsets.zero),
                      icon: LineIcon(TafsirIcons.back, size: 22, color: c.fg),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('Bookmarks', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.display(23, w: FontWeight.w800, color: c.fg).copyWith(letterSpacing: -0.46)),
                    ),
                  ),
                  if (list.isNotEmpty) Text('${list.length} saved', style: T.ui(12.5, w: FontWeight.w700, color: c.fg2)),
                ]),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(32),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.bookmark_border_rounded, size: 44, color: c.fg3),
                          const SizedBox(height: 12),
                          Text('No bookmarks yet', style: T.ui(16, w: FontWeight.w700, color: c.fg)),
                          const SizedBox(height: 6),
                          Text('Tap the bookmark on any ayah to keep it here, with your own note. A tafseer, or lines from it, can be kept here too.',
                              textAlign: TextAlign.center, style: T.ui(13.5, color: c.fg2, height: 1.45)),
                        ]),
                      ),
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(16, 10, 16, 120 + MediaQuery.paddingOf(context).bottom),
                      children: [
                        for (final b in list) BookmarkCard(b, now: now, key: ObjectKey(b)),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                          child: Text('A tafseer card opens the same book at the same ayah. Press and hold a card to remove it or change the note.',
                              style: T.ui(12.5, color: c.fg3, height: 1.5)),
                        ),
                      ],
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// One saved ayah, tafseer, or lines with a note.
class BookmarkCard extends StatelessWidget {
  final Bookmark b;
  final DateTime now;
  const BookmarkCard(this.b, {super.key, required this.now});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final k = TafsirInk(context);
    final info = context.read<QuranRepository>().surah(b.surah);
    final book = b.isTafsir ? tafsirById(b.book) : null;
    final ref = '${info.nameEn} ${b.surah}:${b.ayah}';
    final ago = savedAgo(b.at, now);
    final lines = b.lines.isEmpty ? const <String>[] : b.lines.split('\n');
    final said = [
      if (book != null) 'Tafseer, ${book.name}, $ref' else 'Ayah, $ref',
      'saved $ago',
      if (book != null && lines.isEmpty) 'the whole tafseer',
      if (lines.isNotEmpty) '${lines.length == 1 ? 'one line' : '${lines.length} lines'}: ${lines.join('. ')}',
      if (b.note.isNotEmpty) 'your note: ${b.note}',
    ].join('. ');
    final type = book == null ? null : TafsirType(book, 0, k);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        label: said,
        onLongPressHint: 'remove it or change the note',
        excludeSemantics: true,
        child: Material(
          color: c.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: k.line(0.12))),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => openBookmark(context, b),
            onLongPress: () => showBookmarkActions(context, b),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  if (book != null) ...[
                    const _TafsirTag(),
                    const SizedBox(width: 8),
                    Expanded(child: Text(book.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, w: FontWeight.w700, color: c.fg2))),
                  ] else
                    Expanded(child: Text('Ayah', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, w: FontWeight.w700, color: c.fg2))),
                  const SizedBox(width: 8),
                  Text(ref, style: T.ui(12.5, w: FontWeight.w800, color: c.gold)),
                  Text(' · $ago', style: T.ui(12, w: FontWeight.w600, color: c.fg3)),
                ]),
                const SizedBox(height: 8),
                if (lines.isNotEmpty)
                  Text(lines.join(' · '),
                      textDirection: book!.rtl ? TextDirection.rtl : TextDirection.ltr,
                      textAlign: book.rtl ? TextAlign.right : TextAlign.left,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: type!.lines(15).copyWith(height: book.urdu ? 2.1 : null))
                else ...[
                  _AyahLine(b),
                  if (book != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('The whole tafseer of this ayah', style: T.ui(12.5, w: FontWeight.w600, color: c.fg2)),
                    ),
                ],
                if (b.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(color: k.line(0.05), borderRadius: BorderRadius.circular(12)),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Padding(padding: const EdgeInsets.only(top: 1), child: LineIcon(TafsirIcons.note, size: 16, color: c.fg2)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(b.note,
                              textDirection: directionOf(b.note), maxLines: 4, overflow: TextOverflow.ellipsis, style: T.ui(13, color: k.soft, height: 1.45)),
                        ),
                      ]),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _TafsirTag extends StatelessWidget {
  const _TafsirTag();
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Container(
      constraints: const BoxConstraints(minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(11), border: Border.all(color: c.gold.withValues(alpha: 0.55))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        LineIcon(TafsirIcons.book, size: 12, stroke: 2.4, color: c.gold),
        const SizedBox(width: 4),
        Text('Tafseer', style: T.ui(11.5, w: FontWeight.w800, color: c.gold)),
      ]),
    );
  }
}

/// The ayah's Arabic on one line, in the reader's script.
class _AyahLine extends StatefulWidget {
  final Bookmark b;
  const _AyahLine(this.b);
  @override
  State<_AyahLine> createState() => _AyahLineState();
}

class _AyahLineState extends State<_AyahLine> {
  late final Future<List<VerseText>> _f = context.read<QuranRepository>().words(widget.b.surah);

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final script = context.select<Settings, QuranScript>((s) => s.script);
    final b = widget.b;
    return FutureBuilder<List<VerseText>>(
      future: _f,
      builder: (context, snap) {
        if (!snap.hasData || b.ayah > snap.data!.length) return const SizedBox(height: 32);
        return QuranText(words: snap.data![b.ayah - 1].of(script), script: script, fontSize: 19, color: k.arabic, maxLines: 1);
      },
    );
  }
}

/// Press and hold on a bookmark: change or add the note, remove it, and for
/// an ayah, play from it.
void showBookmarkActions(BuildContext context, Bookmark b) {
  final s = context.read<Settings>();
  final info = context.read<QuranRepository>().surah(b.surah);
  final book = b.isTafsir ? tafsirById(b.book) : null;
  final ref = '${info.nameEn} ${b.surah}:${b.ayah}';
  final messenger = ScaffoldMessenger.of(context);
  showOvSheet(
    context,
    title: book != null ? 'Tafseer · $ref' : 'Bookmark · $ref',
    name: book != null ? 'Tafseer bookmark' : 'Bookmark',
    builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (book != null)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(book.name, style: T.ui(13, w: FontWeight.w700, color: ctx.ov.fg2))),
      if (book == null)
        _ActionRow(Icons.play_arrow_rounded, 'Play from this ayah', onTap: () {
          Navigator.pop(ctx);
          context.read<Playback>().playAyah(b.surah, b.ayah);
        }),
      _ActionRow(Icons.edit_note_rounded, b.note.isEmpty ? 'Add a note' : 'Change the note', onTap: () async {
        Navigator.pop(ctx);
        if (book == null) return showBookmarkSheet(context, b.surah, b.ayah);
        final note = await showTafsirNote(context,
            book: book, where: '$ref · ${book.name}', lines: b.lines, note: b.note, bottom: 16, scrim: true);
        if (note != null && context.mounted) s.noteMark(b, note);
      }),
      _ActionRow(Icons.bookmark_remove_rounded, 'Remove from Bookmarks', onTap: () {
        Navigator.pop(ctx);
        final gone = s.removeMarks([b]);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(book != null ? 'Tafseer removed from Bookmarks' : 'Bookmark removed'),
            duration: const Duration(milliseconds: 4000),
            action: SnackBarAction(label: 'Undo', onPressed: () => s.restoreMarks(gone)),
          ));
      }),
    ]),
  );
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  const _ActionRow(this.icon, this.title, {required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.raised,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                Icon(icon, color: c.fg2),
                const SizedBox(width: 14),
                Expanded(child: Text(title, style: T.ui(15, w: FontWeight.w700, color: c.fg))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}


// ------------------------------------------------------------------ memorise

void showLoopSheet(BuildContext context) {
  final pb = context.read<Playback>();
  showOvSheet(context, title: 'Memorise · ${pb.info.nameEn}', builder: (_) => const _LoopSheet());
}

class _LoopSheet extends StatefulWidget {
  const _LoopSheet();
  @override
  State<_LoopSheet> createState() => _LoopSheetState();
}

class _LoopSheetState extends State<_LoopSheet> {
  late int from, to, times;
  late Duration gap;

  @override
  void initState() {
    super.initState();
    final pb = context.read<Playback>();
    from = pb.loopFrom ?? pb.ayah;
    to = pb.loopTo ?? (pb.ayah + 2).clamp(1, pb.info.ayahs);
    times = pb.looping ? pb.loopTimes : 5;
    gap = pb.looping ? pb.loopGap : Duration.zero;
  }

  static Widget _row(List<Widget> chips) => Row(children: [
        for (final (i, w) in chips.indexed) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: w)],
      ]);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final n = pb.info.ayahs;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Plays a few ayahs again and again, so they stay with you.', style: T.ui(13.5, color: c.fg2)),
      const SizedBox(height: 14),
      Row(children: [
        AyahField(
            label: 'From ayah',
            surah: pb.info,
            value: from,
            max: n,
            onChanged: (v) => setState(() {
                  from = v;
                  if (to < from) to = from;
                })),
        const SizedBox(width: 10),
        AyahField(
            label: 'To ayah',
            surah: pb.info,
            value: to,
            max: n,
            onChanged: (v) => setState(() {
                  to = v;
                  if (from > to) from = to;
                })),
      ]),
      if (n > 1)
        RangeSlider(
          values: RangeValues(from.toDouble(), to.toDouble()),
          min: 1,
          max: n.toDouble(),
          divisions: n - 1,
          activeColor: c.gold,
          labels: RangeLabels('$from', '$to'),
          onChanged: (r) => setState(() {
            from = r.start.round();
            to = r.end.round();
          }),
        ),
      const Label('How many times'),
      _row([
        for (final t in const [3, 5, 7, 10, 20, 0])
          Semantics(
            label: t == 0 ? 'Until I stop' : '$t times',
            child: OvChip(t == 0 ? '∞' : '$t×', selected: times == t, onTap: () => setState(() => times = t)),
          ),
      ]),
      const Label('Pause between rounds'),
      _row([
        for (final g in const [0, 3, 5, 10])
          OvChip(g == 0 ? 'None' : '${g}s', selected: gap.inSeconds == g, onTap: () => setState(() => gap = Duration(seconds: g))),
      ]),
      const SizedBox(height: 8),
      Text('Tip: the repeat button repeats each ayah on its own inside the loop as well.', style: T.ui(12, color: c.fg3)),
      const SizedBox(height: 16),
      Row(children: [
        if (pb.looping) ...[
          Expanded(
            child: GhostButton('Stop loop', icon: Icons.stop_rounded, expand: true, onTap: () {
              pb.clearLoop();
              Navigator.pop(context);
            }),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: GoldButton(pb.looping ? 'Update loop' : 'Start', icon: Icons.all_inclusive_rounded, expand: true, onTap: () {
            pb.setLoop(from, to, times: times, gap: gap);
            Navigator.pop(context);
          }),
        ),
      ]),
    ]);
  }
}

/// A small banner showing the running loop, with a way to stop it.
class LoopBanner extends StatelessWidget {
  const LoopBanner({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    if (!pb.looping) return const SizedBox.shrink();
    final range = pb.loopFrom == pb.loopTo ? 'Ayah ${pb.loopFrom}' : 'Ayahs ${pb.loopFrom}–${pb.loopTo}';
    final round = pb.loopTimes == 0 ? 'round ${pb.loopRound}' : 'round ${pb.loopRound} of ${pb.loopTimes}';
    return Material(
      color: c.goldWash,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showLoopSheet(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(children: [
            Icon(Icons.all_inclusive_rounded, color: c.gold, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text('Memorising · $range · $round', style: T.ui(13, w: FontWeight.w700, color: c.fg))),
            RoundIcon(Icons.close_rounded, tooltip: 'Stop loop', size: 34, onTap: pb.clearLoop),
          ]),
        ),
      ),
    );
  }
}
