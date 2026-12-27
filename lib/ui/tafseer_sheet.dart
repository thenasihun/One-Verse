import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../data/network.dart';
import '../data/repository.dart';
import '../data/tafsir.dart';
import '../state/analytics.dart';
import '../state/settings.dart';
import '../state/tafsir_marks.dart';
import 'listen/listen_screen.dart';
import 'study.dart' show BookmarksScreen;
import 'widgets/line_icon.dart';
import 'widgets/quran_text.dart';

// The Tafseer board: the commentary on one ayah in a sheet over the screen,
// half open or at full height, with the ayah on top, a book picker, text
// size, and Copy, Share, Save and Note on selected lines.

/// Opens the tafseer of [surah]:[ayah], half open. [book] opens that book
/// (a bookmark's) without changing the reader's own choice.
Future<void> showTafsirSheet(BuildContext context, int surah, int ayah, {int? book}) {
  return showModalBottomSheet<void>(
    context: context,
    routeSettings: const RouteSettings(name: 'sheet Tafseer'),
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    // The sheet's own handle and header move it between half and full height.
    enableDrag: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: const Color(0x9E030605),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => TafsirSheet(surah: surah, ayah: ayah, book: book),
  );
}

/// The board's line icons (24 × 24, stroked 2).
class TafsirIcons {
  static const bookmark = 'M7 4.5h10a1 1 0 011 1V20l-6-4-6 4V5.5a1 1 0 011-1z';
  static const up = 'M6 15l6-6 6 6';
  static const down = 'M6 9l6 6 6-6';
  static const close = 'M6 6l12 12M18 6L6 18';
  static const back = 'M15 6l-6 6 6 6';
  static const forward = 'M9 6l6 6-6 6';
  static const layers = 'M12 4l8 4-8 4-8-4zM4 12l8 4 8-4M4 16l8 4 8-4';
  static const minus = 'M5 12h14';
  static const plus = 'M12 5v14M5 12h14';
  static const copy =
      'M8.5 10.5a2 2 0 012-2h7a2 2 0 012 2v7a2 2 0 01-2 2h-7a2 2 0 01-2-2zM15.5 8.5V6A1.5 1.5 0 0014 4.5H6A1.5 1.5 0 004.5 6v8A1.5 1.5 0 006 15.5h2.5';
  static const share = 'M12 3.5v11M7.5 8L12 3.5 16.5 8M5 13v5.5A1.5 1.5 0 006.5 20h11a1.5 1.5 0 001.5-1.5V13';
  static const note = 'M5 19.5h4l10-10a2.1 2.1 0 00-3-3l-10 10v3zM14.5 8l3 3';
  static const offline = 'M7 18a4.5 4.5 0 01-.6-8.96 6 6 0 014.4-4.4M15.6 6.1A6 6 0 0118 9.5a4.25 4.25 0 01.9 8.3M3.5 3.5l17 17';
  static const alert = 'M20.5 12a8.5 8.5 0 1 1-17 0a8.5 8.5 0 1 1 17 0zM12 7.8v5M12 16.3v.2';
  static const retry = 'M20 11a8 8 0 10-2.3 5.7M20 4.5V11h-6.5';
  static const book = 'M4 5.5A1.5 1.5 0 015.5 4H11v15H5.5A1.5 1.5 0 014 17.5zM20 5.5A1.5 1.5 0 0018.5 4H13v15h5.5a1.5 1.5 0 001.5-1.5z';
}

/// The board's colours in the dark theme; the theme's own in the light one.
class TafsirInk {
  TafsirInk(BuildContext context) : c = context.ov, dark = context.isDark;
  final OvColors c;
  final bool dark;
  Color get card => dark ? const Color(0xFF16231F) : c.raised;
  Color get soft => dark ? const Color(0xFFC3D2CB) : c.fg2;
  Color get body => dark ? const Color(0xFFD9E4DF) : c.fg;
  Color get bodyEn => dark ? const Color(0xFFD5E1DB) : c.fg;
  Color get arabic => dark ? const Color(0xFFF4EBD0) : c.fg;
  Color get ayah => dark ? const Color(0xFFF4F1E6) : c.fg;
  Color get goldLight => dark ? const Color(0xFFF0D27A) : c.gold;
  Color get heading => dark ? Colors.white : c.fg;
  Color get off => dark ? const Color(0xFF4A5C55) : c.fg3.withValues(alpha: 0.55);
  Color get offNav => dark ? const Color(0xFF5E716A) : c.fg3;
  Color get red => const Color(0xFFF0715F);
  Color line(double a) => (dark ? const Color(0xFFD6ECE2) : const Color(0xFF06281E)).withValues(alpha: a);
  Color gold(double a) => c.gold.withValues(alpha: a);
}

/// Letters some Arabic fonts lack (Urdu ones, as Urdu books quote ayahs).
final _urduLetters = RegExp('[\u06A9\u06C1\u06C3\u06D2\u0679\u06BE\u06D4]');

/// The font for quoted Arabic: Amiri Quran, as on the board, unless the
/// quote has letters it lacks.
String arabicFontFor(String s) => _urduLetters.hasMatch(s) ? 'ScheherazadeNew' : 'AmiriQuran';

/// The text styles of one book at one text size ([z] steps).
class TafsirType {
  TafsirType(this.book, this.z, this.k);
  final TafsirBook book;
  final int z;
  final TafsirInk k;

  bool get rtl => book.rtl;
  TextDirection get dir => rtl ? TextDirection.rtl : TextDirection.ltr;
  TextAlign get start => rtl ? TextAlign.right : TextAlign.left;

  TextStyle get body => book.urdu
      ? TextStyle(fontFamily: AppFonts.urdu, fontSize: 17.0 + z, height: 2.25, color: k.body)
      : book.rtl
      ? TextStyle(fontFamily: 'NotoNaskhArabic', fontSize: 18.0 + z, height: 1.9, color: k.body)
      : TextStyle(fontFamily: AppFonts.ui, fontFamilyFallback: _signs, fontSize: 16.0 + z, height: 1.7, color: k.bodyEn);

  /// A quote's meaning, a little smaller.
  TextStyle get small => book.urdu
      ? TextStyle(fontFamily: AppFonts.urdu, fontSize: 14.5 + z, height: 2.05, color: k.soft)
      : book.rtl
      ? TextStyle(fontFamily: 'NotoNaskhArabic', fontSize: 15.5 + z, height: 1.8, color: k.soft)
      : TextStyle(fontFamily: AppFonts.ui, fontFamilyFallback: _signs, fontSize: 13.5 + z, height: 1.6, color: k.soft);

  TextStyle quote(String s) => TextStyle(fontFamily: arabicFontFor(s), fontSize: (book.urdu ? 20.0 : 19.0) + z, height: 1.9, color: k.arabic);

  TextStyle get heading => book.rtl
      ? TextStyle(
          fontFamily: book.urdu ? AppFonts.urdu : 'NotoNaskhArabic',
          fontSize: 19.0 + z,
          height: book.urdu ? 2.0 : 1.6,
          fontWeight: FontWeight.w700,
          color: k.heading,
        )
      : T.display(19.0 + z, w: FontWeight.w700, color: k.heading).copyWith(height: 1.25, fontFamilyFallback: _signs);

  TextStyle get kicker => book.rtl
      ? TextStyle(fontFamily: book.urdu ? AppFonts.urdu : 'NotoNaskhArabic', fontSize: 13.5 + z * 0.5, height: 1.9, color: k.c.fg2)
      : T.ui(12.5 + z * 0.5, w: FontWeight.w600, color: k.c.fg2, height: 1.4).copyWith(fontFamilyFallback: _signs);

  TextStyle get poem => body.copyWith(height: book.urdu ? 2.15 : 1.8, color: k.goldLight);

  /// The chosen lines as Bookmarks and the note show them.
  TextStyle lines(double size) => book.urdu
      ? TextStyle(fontFamily: AppFonts.urdu, fontSize: size, height: 2.0, color: k.goldLight)
      : book.rtl
      ? TextStyle(fontFamily: 'NotoNaskhArabic', fontSize: size + 1, height: 1.8, color: k.goldLight)
      : T.ui(size - 1, w: FontWeight.w600, color: k.goldLight, height: 1.45).copyWith(fontFamilyFallback: _signs);

  /// For ﷺ and the like in English books (Figtree has no Arabic).
  static const _signs = ['NotoNaskhArabic'];
}

/// The reference of a passage: "Al-Mulk 67:2", or "67:1–5" for a group.
String tafsirRef(SurahInfo info, int from, [int? to]) => '${info.nameEn} ${info.number}:$from${to != null && to > from ? '–$to' : ''}';

/// Opens ayah [r] in the ayah list, over what is open (Back comes back).
void openQuotedAyah(BuildContext context, TafsirRef r) {
  Analytics.instance.tap('Open the quoted ayah');
  Navigator.of(context).push(
    MaterialPageRoute(
      settings: const RouteSettings(name: 'listen_list'),
      builder: (_) => ListenScreen(view: ListenView.list, surah: r.surah, scrollToAyah: r.ayah),
    ),
  );
}

class TafsirSheet extends StatefulWidget {
  final int surah, ayah;
  final int? book;
  const TafsirSheet({super.key, required this.surah, required this.ayah, this.book});
  @override
  State<TafsirSheet> createState() => _TafsirSheetState();
}

enum _Load { loading, offline, error, done }

class _TafsirSheetState extends State<TafsirSheet> {
  late int ayah = widget.ayah;
  late TafsirBook book;
  late int zoom;
  bool full = false;
  bool whole = false; // the whole ayah shown at full height
  double? _dragH;

  TafsirEntry? _entry;
  Object? _error;
  _Load _state = _Load.loading;
  int _loadId = 0;
  (int, int) _range = (0, 0);

  Future<(List<VerseText>, List<String>?)>? _verses;
  List<VerseText>? _words;

  final _scroll = ScrollController();
  final _lines = _JoinedLines();
  String _selected = '';

  TafsirToastData? _toast;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    final s = context.read<Settings>();
    // A bookmark opens its own book, unless the admin panel hid that book.
    final kept = widget.book == null ? null : tafsirById(widget.book!);
    book = kept != null && !kept.hidden ? kept : s.tafsir;
    zoom = s.tafsirZoom;
    _range = (ayah, ayah);
    _loadVerses();
    _load();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _scroll.dispose();
    _lines.dispose();
    super.dispose();
  }

  QuranRepository get _repo => context.read<QuranRepository>();
  SurahInfo get _info => _repo.surah(widget.surah);

  void _loadVerses() {
    final repo = _repo, tr = context.read<Settings>().translationId, n = widget.surah;
    _verses = () async {
      final v = await repo.words(n);
      if (mounted) setState(() => _words = v);
      List<String>? t;
      try {
        t = await repo.translation(tr, n);
      } catch (e) {
        debugPrint('Tafseer: translation: $e'); // shown without it
      }
      return (v, t);
    }();
  }

  Future<void> _load() async {
    final id = ++_loadId, at = ayah, b = book.id;
    setState(() {
      _state = _Load.loading;
      _entry = null;
      _range = (at, at);
    });
    try {
      final e = await _repo.tafsir(b, widget.surah, at);
      if (!mounted || id != _loadId) return;
      setState(() {
        _entry = e;
        _range = e.range(widget.surah, at);
        _state = _Load.done;
      });
    } catch (e) {
      if (!mounted || id != _loadId) return;
      final offline = (e is NetworkException && e.offline) || !NetworkStatus.instance.online;
      setState(() {
        _error = e;
        _state = offline ? _Load.offline : _Load.error;
      });
      debugPrint('Tafseer: $_error');
    }
  }

  void _go(int a) {
    Analytics.instance.tap(a > ayah ? 'Next ayah' : 'Previous ayah');
    setState(() {
      ayah = a;
      whole = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  Future<void> _pickBook() async {
    final id = await showTafsirPicker(context, book.id);
    if (id == null || !mounted || id == book.id) return;
    setState(() => book = tafsirById(id));
    context.read<Settings>().update((x) => x.tafsirId = id);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  void _zoomBy(int d) {
    final z = (zoom + d).clamp(tafsirZoomMin, tafsirZoomMax);
    if (z == zoom) return;
    setState(() => zoom = z);
    context.read<Settings>().tafsirZoom = z;
  }

  // ---------------------------------------------------------------- bookmarks

  /// Everything saved from this book's commentary on the ayahs it covers.
  List<Bookmark> _marks(Settings s) {
    final (from, to) = _range;
    return [
      for (final b in s.bookmarks)
        if (b.book == book.id && b.surah == widget.surah && b.ayah >= math.min(from, ayah) && b.ayah <= math.max(to, ayah)) b,
    ];
  }

  String get _where => '${tafsirRef(_info, ayah)} · ${book.name}';

  void _toggleSaved() {
    final s = context.read<Settings>();
    final marks = _marks(s);
    if (marks.isEmpty) {
      s.saveTafsir(book.id, widget.surah, ayah);
      _show(TafsirToastData('Saved to Bookmarks', _where, 'Open', _openBookmarks));
    } else {
      final gone = s.removeMarks(marks);
      final noted = marks.any((m) => m.note.isNotEmpty);
      _show(
        TafsirToastData(
          'Removed from Bookmarks',
          '$_where${marks.length > 1 ? ' · ${marks.length} saved' : ''}${noted ? ' · your note' : ''}',
          'Undo',
          () => s.restoreMarks(gone),
        ),
      );
    }
  }

  void _openBookmarks() {
    _hideToast();
    BookmarksScreen.open(context);
  }

  void _show(TafsirToastData t) {
    _toastTimer?.cancel();
    setState(() => _toast = t);
    _toastTimer = Timer(const Duration(milliseconds: 4200), _hideToast);
  }

  void _hideToast() {
    _toastTimer?.cancel();
    if (mounted && _toast != null) setState(() => _toast = null);
  }

  // ---------------------------------------------------------------- selection

  String get _cite {
    final (from, to) = _range;
    return '${book.name} · ${tafsirRef(_info, from, to)}';
  }

  String _withCite(String text) => '${tidyLines(text)}\n\n— $_cite';

  String _count(String lines) {
    final n = tidyLines(lines).split('\n').length;
    return n > 1 ? ' · $n lines' : '';
  }

  Future<void> _copy(String text) async {
    Analytics.instance.tap('Copy tafseer');
    await Clipboard.setData(ClipboardData(text: _withCite(text)));
    _show(TafsirToastData('Copied', _cite, null, null));
  }

  Future<void> _share(String text) async {
    Analytics.instance.tap('Share tafseer');
    try {
      await SharePlus.instance.share(ShareParams(text: _withCite(text)));
    } catch (e) {
      debugPrint('Tafseer share: $e');
    }
  }

  void _saveLines(String text) {
    Analytics.instance.tap('Save tafseer lines');
    context.read<Settings>().saveTafsir(book.id, widget.surah, ayah, lines: text);
    _show(TafsirToastData('Saved to Bookmarks', '$_where${_count(text)}', 'Open', _openBookmarks));
  }

  Future<void> _note(String text) async {
    Analytics.instance.tap('Note on tafseer lines');
    final s = context.read<Settings>();
    final lines = tidyLines(text);
    final old = s.tafsirMarksOf(book.id, widget.surah, ayah).where((b) => b.lines == lines).firstOrNull;
    final note = await showTafsirNote(context, book: book, where: _where, lines: lines, note: old?.note ?? '', bottom: _navHeight + 12);
    if (note == null || !mounted) return;
    s.saveTafsir(book.id, widget.surah, ayah, lines: lines, note: note);
    _show(
      TafsirToastData(
        note.isEmpty ? 'Saved to Bookmarks' : 'Note saved to Bookmarks',
        '$_where${_count(lines)}${note.isEmpty ? '' : ' · your note'}',
        'Open',
        _openBookmarks,
      ),
    );
  }

  Widget _toolbar(BuildContext context, SelectableRegionState region) {
    void run(void Function(String) action) {
      final text = _selected;
      region.hideToolbar();
      if (text.trim().isEmpty) return;
      region.clearSelection();
      action(text);
    }

    final anchors = region.contextMenuAnchors;
    return TafsirSelectionToolbar(
      anchors: anchors,
      onCopy: () => run(_copy),
      onShare: () => run(_share),
      onSave: () => run(_saveLines),
      onNote: () => run(_note),
    );
  }

  // ---------------------------------------------------------------- layout

  double get _navHeight => (full ? 76.0 : 70.0) + MediaQuery.paddingOf(context).bottom * (full ? 0.6 : 0.4);

  void _dragStart(double h) => setState(() => _dragH = h);
  void _dragUpdate(DragUpdateDetails d, double maxH) => setState(() => _dragH = ((_dragH ?? 0) - d.delta.dy).clamp(0.0, maxH));
  void _dragEnd(DragEndDetails d, double half, double maxH) {
    final h = _dragH ?? half;
    final v = d.primaryVelocity ?? 0;
    setState(() => _dragH = null);
    if (v < -400 || (v.abs() <= 400 && h > (half + maxH) / 2)) {
      setState(() => full = true);
    } else if (v > 400 && !full || (v.abs() <= 400 && h < half * 0.62)) {
      Navigator.of(context).maybePop();
    } else {
      setState(() => full = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final settings = context.watch<Settings>();
    final saved = _marks(settings).isNotEmpty;
    return LayoutBuilder(
      builder: (context, cons) {
        final maxH = cons.maxHeight.isFinite ? cons.maxHeight : MediaQuery.sizeOf(context).height;
        final half = math.min(maxH, math.max(MediaQuery.sizeOf(context).height * 0.69, 440.0));
        final h = _dragH ?? (full ? maxH : half);
        final atFull = full && _dragH == null;
        final type = TafsirType(book, zoom, k);
        return AnimatedContainer(
          duration: _dragH != null ? Duration.zero : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          height: h,
          decoration: BoxDecoration(
            color: k.c.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: k.line(0.12))),
            boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 40, offset: Offset(0, -16))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragStart: (_) => _dragStart(h),
                    onVerticalDragUpdate: (d) => _dragUpdate(d, maxH),
                    onVerticalDragEnd: (d) => _dragEnd(d, half, maxH),
                    child: _header(k, saved),
                  ),
                  if (atFull && !whole) _strip(k) else _ayahCard(k, maxH),
                  Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: _bookRow(k, atFull)),
                  Expanded(child: _body(k, type, atFull)),
                  _nav(k),
                ],
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: _navHeight + 12,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _toast == null ? const SizedBox.shrink() : TafsirToast(key: ValueKey(_toast), toast: _toast!, onClose: _hideToast),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _header(TafsirInk k, bool saved) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(color: k.line(0.3), borderRadius: BorderRadius.circular(2)),
          ),
        ),
        SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 6, 0),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Tafseer',
                      maxLines: 1,
                      style: T.display(19, w: FontWeight.w700, color: k.c.fg),
                    ),
                  ),
                ),
                TafsirIconButton(
                  TafsirIcons.bookmark,
                  tooltip: saved ? 'Saved in Bookmarks. Remove' : 'Save this tafseer to Bookmarks',
                  color: saved ? k.c.gold : k.soft,
                  fill: saved,
                  onTap: _toggleSaved,
                ),
                TafsirIconButton(
                  full ? TafsirIcons.down : TafsirIcons.up,
                  tooltip: full ? 'Make it half height' : 'Open full height',
                  color: k.soft,
                  onTap: () => setState(() {
                    full = !full;
                    whole = false;
                  }),
                ),
                TafsirIconButton(TafsirIcons.close, tooltip: 'Close', color: k.soft, onTap: () => Navigator.of(context).maybePop()),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _ayahCard(TafsirInk k, double maxH) {
    final s = context.read<Settings>();
    final repo = _repo;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      constraints: BoxConstraints(maxHeight: math.max(96, maxH * (full ? 0.42 : 0.26))),
      decoration: BoxDecoration(
        color: k.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: k.line(0.1)),
      ),
      child: FutureBuilder<(List<VerseText>, List<String>?)>(
        future: _verses,
        builder: (context, snap) {
          final v = snap.data != null && ayah <= snap.data!.$1.length ? snap.data!.$1[ayah - 1] : null;
          final tr = snap.data?.$2;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            physics: full ? null : const NeverScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tafsirRef(_info, ayah),
                        style: T.ui(12.5, w: FontWeight.w800, color: k.c.gold),
                      ),
                    ),
                    if (full)
                      Semantics(
                        button: true,
                        label: 'Show less of the ayah',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => setState(() => whole = false),
                          child: SizedBox(
                            width: 44,
                            height: 28,
                            child: Center(child: LineIcon(TafsirIcons.up, size: 18, color: k.c.fg2)),
                          ),
                        ),
                      ),
                  ],
                ),
                if (v != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: QuranText(
                      words: v.of(s.script),
                      script: s.script,
                      fontSize: 19,
                      ayahNumber: ayah,
                      color: k.ayah,
                      numberColor: k.c.gold,
                      maxLines: full ? null : 2,
                    ),
                  ),
                if (tr != null && ayah <= tr.length)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: TranslationText(tr[ayah - 1], repo.translationById(s.translationId), size: 12.5, color: k.soft, maxLines: full ? null : 2),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// At full height the ayah is a thin strip; a tap shows the whole of it.
  Widget _strip(TafsirInk k) {
    final s = context.read<Settings>();
    final repo = _repo;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: k.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: k.line(0.1)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() => whole = true),
          child: Semantics(
            button: true,
            label: '${tafsirRef(_info, ayah)}. Show the whole ayah',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Row(
                children: [
                  Container(
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: k.gold(0.14), borderRadius: BorderRadius.circular(13)),
                    child: Text(
                      '${widget.surah}:$ayah',
                      style: T.ui(12, w: FontWeight.w800, color: k.c.gold),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FutureBuilder<(List<VerseText>, List<String>?)>(
                      future: _verses,
                      builder: (context, snap) {
                        final v = snap.data != null && ayah <= snap.data!.$1.length ? snap.data!.$1[ayah - 1] : null;
                        final tr = snap.data?.$2;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (v != null) QuranText(words: v.of(s.script), script: s.script, fontSize: 17, color: k.ayah, maxLines: 1),
                            if (tr != null && ayah <= tr.length)
                              TranslationText(tr[ayah - 1], repo.translationById(s.translationId), size: 12.5, color: k.soft, maxLines: 1),
                            if (v == null) const SizedBox(height: 30),
                          ],
                        );
                      },
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    height: 44,
                    child: Center(child: LineIcon(TafsirIcons.down, size: 18, color: k.c.fg2)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bookRow(TafsirInk k, bool atFull) {
    final minOff = zoom <= tafsirZoomMin, maxOff = zoom >= tafsirZoomMax;
    Widget size(String label, bool off, int d, double glyph, String sign) => Semantics(
      button: true,
      enabled: !off,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: off ? null : () => _zoomBy(d),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'A',
                textScaler: TextScaler.noScaling,
                style: T.ui(glyph, w: FontWeight.w800, color: off ? k.off : k.c.fg),
              ),
              const SizedBox(width: 1),
              LineIcon(sign, size: 12, stroke: 3, color: off ? k.off : k.c.fg),
            ],
          ),
        ),
      ),
    );
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: 'Tafseer book: ${book.name}, ${book.languageName}. Change',
              excludeSemantics: true,
              child: Material(
                color: k.card,
                shape: StadiumBorder(side: BorderSide(color: k.line(0.14))),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: _pickBook,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(7, 0, 12, 0),
                    child: Row(
                      children: [
                        TafsirLanguageChip(book.languageName),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                book.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.ui(14.5, w: FontWeight.w700, color: k.c.fg, height: 1.2),
                              ),
                              if (atFull)
                                Text(
                                  book.author,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: T.ui(11.5, color: k.c.fg2, height: 1.3),
                                ),
                            ],
                          ),
                        ),
                        LineIcon(TafsirIcons.down, size: 18, color: k.c.fg2),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            container: true,
            label: 'Text size',
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              decoration: ShapeDecoration(
                shape: StadiumBorder(side: BorderSide(color: k.line(0.14))),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  size('Smaller text', minOff, -1, 13, TafsirIcons.minus),
                  Container(width: 1, height: 20, color: k.line(0.16)),
                  size('Bigger text', maxOff, 1, 18, TafsirIcons.plus),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(TafsirInk k, TafsirType type, bool atFull) {
    final pad = EdgeInsets.fromLTRB(atFull ? 24 : 22, 14, atFull ? 24 : 22, 0);
    final Widget child;
    switch (_state) {
      case _Load.loading:
        child = SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: pad.copyWith(top: 20),
          child: TafsirSkeleton(rtl: book.rtl, label: 'Loading ${book.name}'),
        );
      case _Load.offline:
        child = TafsirProblem(
          offline: true,
          onRetry: () {
            Analytics.instance.tap('Try again');
            _load();
          },
        );
      case _Load.error:
        child = TafsirProblem(
          offline: false,
          onRetry: () {
            Analytics.instance.tap('Try again');
            _load();
          },
          onOtherBooks: _pickBook,
        );
      case _Load.done:
        child = _text(k, type, pad);
    }
    return Stack(
      children: [
        Positioned.fill(child: child),
        // The text fades under the edges.
        if (_state == _Load.done) ...[
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: atFull ? 56 : 64,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [k.c.surface.withValues(alpha: 0), k.c.surface]),
                ),
              ),
            ),
          ),
          if (atFull)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 30,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [k.c.surface.withValues(alpha: 0), k.c.surface]),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _text(TafsirInk k, TafsirType type, EdgeInsets pad) {
    final e = _entry!;
    final (from, to) = _range;
    final blocks = <Widget>[
      if (to > from)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(padding: const EdgeInsets.only(bottom: 2), child: TafsirCoversChip(from, to)),
        ),
      if (e.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 30),
          child: Text(
            'This book explains this ayah together with the ayahs around it. Try the previous ayah.',
            textAlign: TextAlign.center,
            style: T.ui(13.5, color: k.c.fg2, height: 1.45),
          ),
        ),
      for (final (i, b) in e.blocks.indexed)
        TafsirBlockView(b, type: type, first: i == 0 && to <= from, after: i == 0 ? null : e.blocks[i - 1].kind, surah: widget.surah, words: _words),
    ];
    return Theme(
      data: Theme.of(context).copyWith(
        textSelectionTheme: TextSelectionThemeData(selectionColor: k.gold(0.3), selectionHandleColor: k.c.gold),
      ),
      child: SelectionArea(
        onSelectionChanged: (c) => _selected = c?.plainText ?? '',
        contextMenuBuilder: _toolbar,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: pad.copyWith(bottom: 64),
          child: SelectionContainer(
            delegate: _lines,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: blocks),
          ),
        ),
      ),
    );
  }

  Widget _nav(TafsirInk k) {
    final (from, to) = _range;
    final count = _info.ayahs;
    final canBack = from > 1, canNext = to < count;
    final grouped = to > from;
    return Container(
      height: _navHeight,
      padding: EdgeInsets.fromLTRB(16, 10, 16, _navHeight - 56),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: k.line(0.08))),
      ),
      child: Row(
        children: [
          Expanded(
            child: TafsirNavButton(
              label: 'Previous',
              detail: canBack ? 'ayah ${from - 1}' : null,
              back: true,
              semantics: canBack ? 'Previous: ayah ${from - 1}' : 'Previous ayah: this commentary starts at ayah 1',
              onTap: canBack ? () => _go(from - 1) : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TafsirNavButton(
              label: 'Next',
              detail: canNext ? 'ayah ${to + 1}' : null,
              semantics: canNext ? 'Next: ayah ${to + 1}${grouped ? ', after this group' : ''}' : 'Next ayah: this is the last ayah of the surah',
              onTap: canNext ? () => _go(to + 1) : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Lines from several paragraphs, joined with a line break (Flutter joins
/// the texts of a selection without one).
class _JoinedLines extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final parts = <String>[
      for (final s in selectables)
        if (s.getSelectedContent() case final SelectedContent c)
          if (c.plainText.trim().isNotEmpty) c.plainText.trim(),
    ];
    if (parts.isEmpty) return null;
    return SelectedContent(plainText: parts.join('\n'));
  }
}

class TafsirToastData {
  final String title, line;
  final String? action;
  final VoidCallback? onAction;
  const TafsirToastData(this.title, this.line, this.action, this.onAction);
}

// ---------------------------------------------------------------- pieces

/// An icon button 44 across with a tooltip, as the board's header.
class TafsirIconButton extends StatelessWidget {
  final String path, tooltip;
  final Color color;
  final bool fill;
  final VoidCallback? onTap;
  const TafsirIconButton(this.path, {super.key, required this.tooltip, required this.color, this.fill = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap == null
          ? null
          : () {
              Analytics.instance.tap(tooltip);
              onTap!();
            },
      style: IconButton.styleFrom(minimumSize: const Size(44, 44), fixedSize: const Size(44, 44), padding: EdgeInsets.zero),
      icon: SizedBox(
        width: 22,
        height: 22,
        child: Stack(
          children: [
            if (fill) LineIcon(path, size: 22, color: color, fill: true),
            LineIcon(path, size: 22, color: color),
          ],
        ),
      ),
    );
  }
}

class TafsirLanguageChip extends StatelessWidget {
  final String language;
  const TafsirLanguageChip(this.language, {super.key});
  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: k.gold(0.16), borderRadius: BorderRadius.circular(16)),
      child: Text(
        language,
        maxLines: 1,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
        style: T.ui(12, w: FontWeight.w800, color: k.goldLight),
      ),
    );
  }
}

/// "Covers ayahs 1–5 together".
class TafsirCoversChip extends StatelessWidget {
  final int from, to;
  const TafsirCoversChip(this.from, this.to, {super.key});
  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    return SelectionContainer.disabled(
      child: Container(
        constraints: const BoxConstraints(minHeight: 30),
        padding: const EdgeInsets.fromLTRB(9, 4, 12, 4),
        decoration: BoxDecoration(
          color: k.gold(0.12),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: k.gold(0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LineIcon(TafsirIcons.layers, size: 16, color: k.goldLight),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Covers ayahs $from–$to together',
                style: T.ui(12.5, w: FontWeight.w700, color: k.goldLight),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Previous or Next, with the ayah it goes to.
class TafsirNavButton extends StatelessWidget {
  final String label, semantics;
  final String? detail;
  final bool back;
  final VoidCallback? onTap;
  const TafsirNavButton({super.key, required this.label, required this.semantics, this.detail, this.back = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final on = onTap != null;
    final ink = on ? k.c.fg : k.offNav;
    final icon = LineIcon(back ? TafsirIcons.back : TafsirIcons.forward, size: 20, color: ink);
    return Semantics(
      button: true,
      enabled: on,
      label: semantics,
      excludeSemantics: true,
      child: Material(
        color: on ? k.card : Colors.transparent,
        shape: StadiumBorder(side: BorderSide(color: k.line(on ? 0.16 : 0.1))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (back) icon,
                  const SizedBox(width: 4),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: label),
                            if (detail != null)
                              TextSpan(
                                text: ' · $detail',
                                style: TextStyle(fontWeight: FontWeight.w600, color: k.c.fg2),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        style: T.ui(14, w: FontWeight.w700, color: ink),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (!back) icon,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One block of commentary as the board sets it.
class TafsirBlockView extends StatelessWidget {
  final TafsirBlock b;
  final TafsirType type;
  final bool first;
  final TafsirKind? after;
  final int surah;

  /// The surah's words, to find which ayah a quote is from.
  final List<VerseText>? words;
  const TafsirBlockView(this.b, {super.key, required this.type, required this.first, required this.after, required this.surah, this.words});

  @override
  Widget build(BuildContext context) {
    final k = type.k;
    final top = first
        ? 0.0
        : switch (b.kind) {
            TafsirKind.heading => after == TafsirKind.kicker ? 2.0 : 18.0,
            TafsirKind.kicker => 14.0,
            TafsirKind.quote || TafsirKind.poem => 12.0,
            TafsirKind.text => after == TafsirKind.heading || after == TafsirKind.kicker ? 8.0 : 12.0,
          };
    final Widget child = switch (b.kind) {
      TafsirKind.heading => Text(b.text, textDirection: type.dir, textAlign: type.start, style: type.heading),
      TafsirKind.kicker => Text(b.text, textDirection: type.dir, textAlign: type.start, style: type.kicker),
      TafsirKind.text => TafsirParagraph(b, type: type),
      TafsirKind.poem => _poem(k),
      TafsirKind.quote => TafsirQuote(b, type: type, surah: surah, words: words),
    };
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: child,
    );
  }

  Widget _poem(TafsirInk k) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      children: [
        for (final l in b.lines) Text(l, textDirection: type.dir, textAlign: TextAlign.center, style: type.poem),
        SelectionContainer.disabled(
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 40, height: 1, color: k.gold(0.4)),
                const SizedBox(width: 8),
                Transform.rotate(
                  angle: math.pi / 4,
                  child: Container(width: 6, height: 6, color: k.c.gold),
                ),
                const SizedBox(width: 8),
                Container(width: 40, height: 1, color: k.gold(0.4)),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// A paragraph, with Arabic set in an Arabic font and sources smaller. A
/// source that names an ayah ([2-البقرة:28]) opens it.
class TafsirParagraph extends StatefulWidget {
  final TafsirBlock b;
  final TafsirType type;
  const TafsirParagraph(this.b, {super.key, required this.type});
  @override
  State<TafsirParagraph> createState() => _TafsirParagraphState();
}

class _TafsirParagraphState extends State<TafsirParagraph> {
  final _taps = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    final type = widget.type;
    final base = type.body;
    final spans = <InlineSpan>[];
    for (final r in widget.b.pieces) {
      switch (r.kind) {
        case TafsirRunKind.plain:
          spans.add(TextSpan(text: r.text));
        case TafsirRunKind.arabic:
          spans.add(
            TextSpan(
              text: r.text,
              style: TextStyle(fontFamily: arabicFontFor(r.text), fontSize: base.fontSize! + (type.book.urdu ? 1 : 2), color: type.k.arabic),
            ),
          );
        case TafsirRunKind.note:
          final ref = r.ref;
          TapGestureRecognizer? tap;
          if (ref != null) {
            tap = TapGestureRecognizer()..onTap = () => openQuotedAyah(context, ref);
            _taps.add(tap);
          }
          spans.add(
            TextSpan(
              text: r.text,
              recognizer: tap,
              semanticsLabel: ref == null ? null : 'Open ayah $ref',
              style: TextStyle(fontSize: base.fontSize! * 0.8, color: ref != null ? type.k.c.gold : type.k.c.fg3),
            ),
          );
      }
    }
    return Text.rich(
      TextSpan(children: spans),
      textDirection: type.dir,
      textAlign: type.start,
      style: base,
    );
  }
}

/// A quoted ayah or hadith in its own box: the Arabic, its meaning, and the
/// ayah it is from, which opens it. When the book names only the surah, or
/// nothing, the ayah is looked up in the surah's text; a hadith (« ») is not.
class TafsirQuote extends StatefulWidget {
  final TafsirBlock b;
  final TafsirType type;
  final int surah;
  final List<VerseText>? words;
  const TafsirQuote(this.b, {super.key, required this.type, required this.surah, this.words});
  @override
  State<TafsirQuote> createState() => _TafsirQuoteState();
}

class _TafsirQuoteState extends State<TafsirQuote> {
  TafsirRef? _found;
  int? _lookedIn;

  bool get _hadith => widget.b.text.trimLeft().startsWith('«');

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(TafsirQuote old) {
    super.didUpdateWidget(old);
    if (old.b != widget.b || old.words != widget.words) _find();
  }

  Future<void> _find() async {
    final ref = widget.b.ref;
    if (ref?.ayah != null || _hadith) return;
    final s = ref?.surah ?? widget.surah;
    if (_lookedIn == s && _found != null) return;
    List<VerseText>? v = s == widget.surah ? widget.words : null;
    if (v == null && ref != null) {
      try {
        v = await context.read<QuranRepository>().words(s);
      } catch (_) {
        return; // the surah's name is still shown
      }
    }
    if (v == null || !mounted) return;
    final a = findQuotedAyah([for (final x in v) x.of(QuranScript.simple)], widget.b.text);
    _lookedIn = s;
    if (a != null && mounted) setState(() => _found = TafsirRef(s, a));
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    final k = type.k;
    final b = widget.b;
    final ref = (b.ref?.ayah != null ? b.ref : _found) ?? b.ref;
    final repo = context.read<QuranRepository>();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: k.gold(0.07),
        borderRadius: BorderRadius.circular(type.book.urdu ? 18 : 16),
        border: Border.all(color: k.gold(type.book.urdu ? 0.28 : 0.26)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(b.text, textDirection: TextDirection.rtl, textAlign: TextAlign.right, style: type.quote(b.text)),
          if (b.meaning != null)
            Padding(
              padding: EdgeInsets.only(top: type.book.urdu ? 2 : 4),
              child: Text(b.meaning!, textDirection: type.dir, textAlign: type.start, style: type.small),
            ),
          if (ref != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(
                alignment: type.rtl ? Alignment.centerLeft : Alignment.centerRight,
                child: SelectionContainer.disabled(child: TafsirRefButton(ref, name: repo.surah(ref.surah).nameEn)),
              ),
            ),
        ],
      ),
    );
  }
}

/// "Al-Baqara 2:28 ›": opens the quoted ayah.
class TafsirRefButton extends StatelessWidget {
  final TafsirRef ref;
  final String name;
  const TafsirRefButton(this.ref, {super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final label = ref.ayah == null ? name : '$name $ref';
    return Semantics(
      button: true,
      label: 'Open $label',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        shape: StadiumBorder(side: BorderSide(color: k.gold(0.45))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => openQuotedAyah(context, ref),
          child: Container(
            constraints: const BoxConstraints(minHeight: 32, minWidth: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              textDirection: TextDirection.ltr,
              children: [
                Flexible(
                  child: Text(
                    label,
                    textDirection: TextDirection.ltr,
                    style: T.ui(12, w: FontWeight.w800, color: k.c.gold),
                  ),
                ),
                const SizedBox(width: 4),
                LineIcon(TafsirIcons.forward, size: 14, stroke: 2.4, color: k.c.gold),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Grey bars where the text will be, pulsing (still when animations are off).
class TafsirSkeleton extends StatefulWidget {
  final bool rtl;
  final String label;
  const TafsirSkeleton({super.key, required this.rtl, required this.label});
  @override
  State<TafsirSkeleton> createState() => _TafsirSkeletonState();
}

class _TafsirSkeletonState extends State<TafsirSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _a.value = 1;
      _a.stop();
    } else if (!_a.isAnimating) {
      _a.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final bar = k.dark ? const Color(0xFF1C2B26) : k.c.raised2;
    Widget line(double f, {double h = 14, Color? color, double r = 7}) => FractionallySizedBox(
      widthFactor: f,
      child: Container(
        height: h,
        decoration: BoxDecoration(color: color ?? bar, borderRadius: BorderRadius.circular(r)),
      ),
    );
    return Semantics(
      label: widget.label,
      liveRegion: true,
      child: FadeTransition(
        opacity: Tween(begin: 0.5, end: 1.0).animate(_a),
        child: Column(
          crossAxisAlignment: widget.rtl ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            for (final (i, f) in const [1.0, 0.92, 0.97, 0.64].indexed) ...[
              if (i > 0) const SizedBox(height: 14),
              Align(alignment: widget.rtl ? Alignment.centerRight : Alignment.centerLeft, child: line(f)),
            ],
            const SizedBox(height: 14),
            line(1, h: 46, r: 14, color: k.gold(0.1)),
          ],
        ),
      ),
    );
  }
}

/// Offline, or the book did not load: what happened and what to do.
class TafsirProblem extends StatelessWidget {
  final bool offline;
  final VoidCallback onRetry;
  final VoidCallback? onOtherBooks;
  const TafsirProblem({super.key, required this.offline, required this.onRetry, this.onOtherBooks});

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final retry = _OutlineButton('Try again', icon: TafsirIcons.retry, gold: true, onTap: onRetry);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: offline ? k.card : k.red.withValues(alpha: 0.14), shape: BoxShape.circle),
          alignment: Alignment.center,
          child: LineIcon(offline ? TafsirIcons.offline : TafsirIcons.alert, size: 24, color: offline ? k.c.fg2 : k.red),
        ),
        const SizedBox(height: 12),
        Text(
          offline ? "You're offline" : "This commentary didn't load",
          textAlign: TextAlign.center,
          style: T.ui(16, w: FontWeight.w700, color: k.c.fg),
        ),
        const SizedBox(height: 4),
        Text(
          offline
              ? 'This book needs the internet the first time. After that it stays on your phone.'
              : "Quran.com didn't answer. Try again, or read it in another book.",
          textAlign: TextAlign.center,
          style: T.ui(13.5, color: k.c.fg2, height: 1.45),
        ),
        const SizedBox(height: 14),
        if (onOtherBooks == null)
          retry
        else
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              retry,
              _OutlineButton('Other books', onTap: onOtherBooks!),
            ],
          ),
      ],
    );
    // In the middle when there is room; scrolls on a short sheet.
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 16, 28, 16),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight.isFinite ? math.max(0, c.maxHeight - 32) : 0),
          child: Center(child: offline ? content : Semantics(liveRegion: true, child: content)),
        ),
      ),
    );
  }
}

class _OutlineButton extends StatelessWidget {
  final String label;
  final String? icon;
  final bool gold;

  /// Fills the width it is given, the label in the middle.
  final bool expand;
  final VoidCallback onTap;
  const _OutlineButton(this.label, {this.icon, this.gold = false, this.expand = false, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final ink = gold ? k.c.gold : k.c.fg;
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(color: gold ? k.gold(0.6) : k.line(0.25), width: gold ? 1.5 : 1),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: EdgeInsets.fromLTRB(icon != null ? 14 : 16, 8, icon != null ? 18 : 16, 8),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[LineIcon(icon!, size: 18, color: ink), const SizedBox(width: 6)],
              Flexible(
                child: Text(
                  label,
                  style: T.ui(14, w: gold ? FontWeight.w800 : FontWeight.w700, color: ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The toast inside the sheet: what was done, where, and Open or Undo.
class TafsirToast extends StatelessWidget {
  final TafsirToastData toast;
  final VoidCallback onClose;
  const TafsirToast({super.key, required this.toast, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final action = k.dark ? const Color(0xFF0B6B4F) : const Color(0xFF7FD9B5);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        decoration: BoxDecoration(
          color: k.c.fg,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 28, offset: Offset(0, 12))],
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                Stack(
                  children: [
                    LineIcon(TafsirIcons.bookmark, size: 20, color: k.c.bg, fill: true),
                    LineIcon(TafsirIcons.bookmark, size: 20, color: k.c.bg),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        toast.title,
                        style: T.ui(14, w: FontWeight.w800, color: k.c.bg),
                      ),
                      Text(
                        toast.line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.ui(12, color: Color.lerp(k.c.bg, k.c.fg, 0.25)),
                      ),
                    ],
                  ),
                ),
                if (toast.action != null)
                  TextButton(
                    onPressed: () {
                      onClose();
                      toast.onAction?.call();
                    },
                    style: TextButton.styleFrom(minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 14), foregroundColor: action),
                    child: Text(
                      toast.action!,
                      style: T.ui(14, w: FontWeight.w800, color: action),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Copy, Share, Save and Note over the selected lines.
class TafsirSelectionToolbar extends StatelessWidget {
  final TextSelectionToolbarAnchors anchors;
  final VoidCallback onCopy, onShare, onSave, onNote;
  const TafsirSelectionToolbar({super.key, required this.anchors, required this.onCopy, required this.onShare, required this.onSave, required this.onNote});

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final ink = k.c.bg;
    Widget item(String label, String path, VoidCallback onTap, String semantics) => Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LineIcon(path, size: 18, color: ink),
              const SizedBox(width: 5),
              Text(
                label,
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                style: T.ui(14, w: FontWeight.w800, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
    Widget gap() => Container(width: 1, height: 22, color: ink.withValues(alpha: 0.18));
    return TextSelectionToolbar(
      anchorAbove: anchors.primaryAnchor,
      anchorBelow: anchors.secondaryAnchor ?? anchors.primaryAnchor,
      toolbarBuilder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 28, offset: Offset(0, 12))],
        ),
        child: Material(
          color: k.c.fg,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: child),
        ),
      ),
      children: [
        item('Copy', TafsirIcons.copy, onCopy, 'Copy, with the book and ayah'),
        gap(),
        item('Share', TafsirIcons.share, onShare, 'Share, with the book and ayah'),
        gap(),
        item('Save', TafsirIcons.bookmark, onSave, 'Save these lines to Bookmarks'),
        gap(),
        item('Note', TafsirIcons.note, onNote, 'Write a note on these lines'),
      ],
    );
  }
}

// ---------------------------------------------------------------- the book picker

/// The books by language; returns the one picked.
Future<int?> showTafsirPicker(BuildContext context, int current) {
  return showModalBottomSheet<int>(
    context: context,
    routeSettings: const RouteSettings(name: 'sheet Choose a tafseer'),
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: const Color(0xA8030605),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => TafsirPicker(current: current),
  );
}

class TafsirPicker extends StatelessWidget {
  final int current;
  const TafsirPicker({super.key, required this.current});

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final shown = shownTafsirBooks();
    final maxH = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).top;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH - math.min(84.0, maxH * 0.1)),
      decoration: BoxDecoration(
        color: k.c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: k.line(0.12))),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(color: k.line(0.3), borderRadius: BorderRadius.circular(2)),
            ),
          ),
          SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Choose a tafseer',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.display(19, w: FontWeight.w700, color: k.c.fg),
                      ),
                    ),
                  ),
                  TafsirIconButton(TafsirIcons.close, tooltip: 'Close', color: k.soft, onTap: () => Navigator.of(context).maybePop()),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text('${shown.length} books from Quran.com. Your pick stays for every ayah.', style: T.ui(12.5, color: k.c.fg2, height: 1.4)),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(12, 4, 12, 16 + MediaQuery.paddingOf(context).bottom),
              children: [
                for (final MapEntry(key: code, value: label) in tafsirLanguages.entries)
                  if (shownTafsirBooksIn(code) case final books when books.isNotEmpty)
                    Semantics(
                      container: true,
                      label: '$label books',
                      explicitChildNodes: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Text(
                                    label,
                                    style: T.ui(13, w: FontWeight.w800, color: k.c.fg),
                                  ),
                                ),
                                Text(
                                  books.length == 1 ? '1 book' : '${books.length} books',
                                  style: T.ui(12, w: FontWeight.w600, color: k.c.fg3),
                                ),
                              ],
                            ),
                          ),
                          for (final b in books) _BookRow(b, on: b.id == current),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BookRow extends StatelessWidget {
  final TafsirBook b;
  final bool on;
  const _BookRow(this.b, {required this.on});

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: on,
        button: true,
        label: '${b.name}, ${b.author}',
        excludeSemantics: true,
        child: Material(
          color: on ? k.gold(0.1) : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: on ? k.gold(0.55) : Colors.transparent),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              Analytics.instance.tap('Choose a tafseer');
              Navigator.of(context).pop(b.id);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: on ? k.c.gold : k.line(0.35), width: 2),
                    ),
                    alignment: Alignment.center,
                    child: on
                        ? Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: k.c.gold, shape: BoxShape.circle),
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          b.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.ui(15, w: FontWeight.w700, color: k.c.fg, height: 1.25),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          b.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.ui(12.5, color: k.c.fg2, height: 1.25),
                        ),
                      ],
                    ),
                  ),
                  if (b.nativeName.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 0,
                      child: Text(
                        b.nativeName,
                        textDirection: TextDirection.rtl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: b.urdu
                            ? TextStyle(fontFamily: AppFonts.urdu, fontSize: 13.5, height: 2, color: k.soft)
                            : TextStyle(fontFamily: arabicFontFor(b.nativeName), fontSize: 16, height: 1.6, color: k.soft),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- the note

/// "Your note" on chosen [lines] (none: the whole tafseer): returns the note
/// (maybe empty) on Save note, null on Cancel. [bottom] keeps it above the
/// sheet's buttons; [scrim] dims what is behind it.
Future<String?> showTafsirNote(
  BuildContext context, {
  required TafsirBook book,
  required String where,
  required String lines,
  String note = '',
  double bottom = 88,
  bool scrim = false,
}) {
  return showGeneralDialog<String>(
    context: context,
    routeSettings: const RouteSettings(name: 'sheet Your note'),
    barrierDismissible: false,
    barrierLabel: 'Your note',
    barrierColor: scrim ? const Color(0x9E030605) : Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    transitionBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
    pageBuilder: (ctx, _, _) => TafsirNoteBox(book: book, where: where, lines: lines, note: note, bottom: bottom),
  );
}

class TafsirNoteBox extends StatefulWidget {
  final TafsirBook book;
  final String where, lines, note;
  final double bottom;
  const TafsirNoteBox({super.key, required this.book, required this.where, required this.lines, this.note = '', this.bottom = 88});
  @override
  State<TafsirNoteBox> createState() => _TafsirNoteBoxState();
}

class _TafsirNoteBoxState extends State<TafsirNoteBox> {
  late final _text = TextEditingController(text: widget.note);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = TafsirInk(context);
    final type = TafsirType(widget.book, 0, k);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final mq = MediaQuery.of(context);
    final rtl = widget.book.rtl;
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 616),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12, keyboard > 0 ? keyboard - mq.padding.bottom + 12 : widget.bottom),
            child: Material(
              color: k.card,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: k.line(0.16)),
                  boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 36, offset: Offset(0, 16))],
                ),
                padding: const EdgeInsets.all(14),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                'Your note',
                                style: T.ui(15, w: FontWeight.w800, color: k.c.fg),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              widget.where,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: T.ui(12, w: FontWeight.w700, color: k.c.fg2),
                            ),
                          ),
                        ],
                      ),
                      if (widget.lines.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 120),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: k.gold(0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: BorderDirectional(
                              end: BorderSide.none,
                              start: BorderSide(color: k.c.gold, width: 3),
                            ),
                          ),
                          child: Directionality(
                            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                            child: SingleChildScrollView(
                              child: Text(widget.lines.split('\n').join(' · '), textAlign: rtl ? TextAlign.right : TextAlign.left, style: type.lines(15)),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: _text,
                        autofocus: true,
                        minLines: 3,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        style: T.ui(14, color: k.c.fg, height: 1.5),
                        decoration: InputDecoration(
                          labelText: null,
                          hintText: 'Write what this means to you. Urdu or English.',
                          hintStyle: T.ui(14, color: k.c.fg3, height: 1.5),
                          filled: true,
                          fillColor: k.c.surface,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: k.line(0.22)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: k.gold(0.7)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: _OutlineButton('Cancel', expand: true, onTap: () => Navigator.of(context).pop())),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Material(
                              color: k.c.gold,
                              shape: const StadiumBorder(),
                              child: InkWell(
                                customBorder: const StadiumBorder(),
                                onTap: () => Navigator.of(context).pop(_text.text.trim()),
                                child: Container(
                                  constraints: const BoxConstraints(minHeight: 44),
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  child: Text(
                                    'Save note',
                                    style: T.ui(14, w: FontWeight.w800, color: k.c.goldInk),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        widget.lines.isEmpty
                            ? 'Saved with this tafseer in Bookmarks. Only on this phone.'
                            : 'Saved with the lines in Bookmarks. Only on this phone.',
                        style: T.ui(12, color: k.c.fg2, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
