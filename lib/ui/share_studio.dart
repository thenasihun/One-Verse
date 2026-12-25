import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../data/catalog.dart';
import '../data/downloads.dart';
import '../data/exporter.dart';
import '../data/ffmpeg_runner.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/playback.dart';
import '../state/settings.dart';
import 'ayah_picker.dart';
import 'sheets.dart';
import 'widgets/common.dart';
import 'widgets/line_icon.dart';
import 'widgets/quran_text.dart';

const _storeLink = 'https://play.google.com/store/apps/details?id=com.nasihun.oneverse';

enum ShareFormat { image, video, audio, text }

/// In the order the swatches show.
enum CardStyle {
  emerald('Emerald', [Color(0xFF0B5D47), Color(0xFF032A21)], false),
  night('Night', [Color(0xFF1B2A4A), Color(0xFF070B1A)], false),
  sand('Sand', [Color(0xFFF7EEDC), Color(0xFFE6D2AA)], true),
  midnightGold('Midnight gold', [Color(0xFF3A2E14), Color(0xFF0E0B06)], false),
  teal('Deep teal', [Color(0xFF0F5563), Color(0xFF05262E)], false),
  plum('Plum', [Color(0xFF4A2346), Color(0xFF1A0C19)], false),
  goldSand('Gold sand', [Color(0xFFF6E6BF), Color(0xFFD9B06A)], true),
  dune('Desert dune', [Color(0xFFF1D7B0), Color(0xFFC98F5A)], true),
  roseSand('Rose sand', [Color(0xFFF8E7DD), Color(0xFFE3B49D)], true),
  ivory('Ivory', [Color(0xFFFFFCF4), Color(0xFFEDE3CC)], true),
  surah('Surah colours', null, false);

  final String label;
  final List<Color>? colors;
  final bool light;
  const CardStyle(this.label, this.colors, this.light);
}

/// The card's shape. The layout stays the same; the text scales.
enum CardSize {
  story('Story', '9:16', 640),
  post('Post', '4:5', 450),
  square('Square', '1:1', 360),
  wide('Wide', '16:9', 202.5);

  final String label, ratio;
  final double height;
  const CardSize(this.label, this.ratio, this.height);
}

/// The star lattice behind the text.
enum CardPattern {
  off('Off', 0),
  faint('Faint', 0.035),
  classic('Classic', 0.06);

  final String label;
  final double alpha;
  const CardPattern(this.label, this.alpha);
}

/// The card drawn for images and videos: a thin gold frame, the surah in
/// Kufi, the ayahs, their meaning, who recites and the app's name. Laid out at
/// 360 logical pixels wide and captured at 3× (1080 px).
class ShareCard extends StatelessWidget {
  final SurahInfo info;
  final List<VerseText> verses;
  final List<String>? translations; // one per verse, or null
  final TranslationEdition edition;
  final QuranScript script;
  final CardStyle style;
  final CardSize size;
  final CardPattern pattern;

  /// In a video frame: the word being recited (0-based), -1 before the
  /// first word; -2 shows every word lit.
  final int highlight;

  /// Who recites, for cards that go with the recitation (videos).
  final String? reciter;
  const ShareCard({
    super.key,
    required this.info,
    required this.verses,
    this.translations,
    required this.edition,
    required this.script,
    required this.style,
    this.size = CardSize.story,
    this.pattern = CardPattern.classic,
    this.highlight = -2,
    this.reciter,
  });

  static const width = 360.0;
  double get height => size.height;

  @override
  Widget build(BuildContext context) {
    final light = style.light;
    final theme = AppTheme.build(light ? Brightness.light : Brightness.dark);
    final s = script == QuranScript.tajweed ? QuranScript.uthmani : script;
    final arLen = verses.fold<int>(0, (n, v) => n + v.plain(s).length);
    final trLen = translations?.fold<int>(0, (n, t) => n + t.length) ?? 0;
    final wide = size == CardSize.wide;
    // How much the text scales for this shape.
    final f = switch (size) {
      CardSize.story => 1.0,
      CardSize.post => 0.86,
      CardSize.square => translations == null ? 0.95 : 0.74,
      CardSize.wide => 0.56,
    };
    // Letters with their marks: a short ayah is about 60.
    final arSize = (30 * math.sqrt(120 / math.max(arLen, 40)) * f).clamp(12.0, 40.0 * f);
    final trSize = (15 * math.sqrt(140 / math.max(trLen, 60)) * (wide ? 0.72 : f.clamp(0.8, 1.0))).clamp(8.0, 15.5);
    final first = verses.first.ayah, last = verses.last.ayah;
    final ref = first == last ? '${info.number}:$first' : '${info.number}:$first–$last';
    final ink = light ? const Color(0xFF2A2116) : Colors.white;
    final accent = light ? const Color(0xFF8A5A12) : const Color(0xFFE9C46A);
    Widget diamond(double d, {double opacity = 0.8}) =>
        Transform.rotate(angle: math.pi / 4, child: Container(width: d, height: d, color: accent.withValues(alpha: opacity)));
    final pad = switch (size) {
      CardSize.story => const EdgeInsets.fromLTRB(26, 40, 26, 22),
      CardSize.wide => const EdgeInsets.fromLTRB(30, 14, 30, 13),
      _ => const EdgeInsets.fromLTRB(26, 26, 26, 22),
    };
    return Theme(
      data: theme,
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(children: [
            Positioned.fill(child: Art(seed: info.number, colors: style.colors, radius: BorderRadius.zero, pattern: 0)),
            // The star lattice in the card's ink: dark on the light styles.
            if (pattern.alpha > 0) Positioned.fill(child: CustomPaint(painter: _CardLattice(ink.withValues(alpha: pattern.alpha)))),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.topCenter,
                    radius: 0.95,
                    colors: [accent.withValues(alpha: light ? 0.10 : 0.14), accent.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Container(
                margin: const EdgeInsets.all(11),
                decoration: BoxDecoration(border: Border.all(color: accent.withValues(alpha: 0.5)), borderRadius: BorderRadius.circular(4)),
              ),
            ),
            for (final (x, y) in const [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)])
              Positioned(
                left: x == 0 ? 7.5 : null,
                right: x == 1 ? 7.5 : null,
                top: y == 0 ? 7.5 : null,
                bottom: y == 1 ? 7.5 : null,
                child: diamond(7, opacity: 0.75),
              ),
            Padding(
              padding: pad,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  diamond(6),
                  SizedBox(width: wide ? 8 : 12),
                  Text(info.nameArPlain, textDirection: TextDirection.rtl, style: T.kufi(wide ? 20 : 36, color: accent).copyWith(height: 1.25)),
                  SizedBox(width: wide ? 8 : 12),
                  diamond(6),
                ]),
                Text('${info.nameEn} · $ref',
                    textAlign: TextAlign.center,
                    style: T.ui(wide ? 9 : 11.5, w: FontWeight.w700, color: ink.withValues(alpha: light ? 0.72 : 0.78)).copyWith(letterSpacing: 0.7)),
                // The passage is scaled down as a whole when it is too tall.
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: wide ? 4 : 10),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: width - pad.horizontal,
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            for (final v in verses)
                              QuranText(
                                words: v.of(s),
                                script: s,
                                fontSize: arSize,
                                ayahNumber: v.ayah,
                                align: TextAlign.center,
                                color: ink,
                                // In a video, words light up in the ink; the
                                // ones still to come are faint.
                                currentColor: ink,
                                upcomingColor: ink.withValues(alpha: 0.55),
                                numberColor: accent,
                                highlight: verses.length == 1 ? highlight : -2,
                                active: verses.length == 1 && highlight != -2,
                              ),
                            if (translations != null) ...[
                              SizedBox(height: wide ? 6 : 14),
                              Center(child: Container(height: 1, width: 70, color: accent.withValues(alpha: 0.6))),
                              SizedBox(height: wide ? 6 : 14),
                              for (final (i, t) in translations!.indexed)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(
                                    verses.length > 1 ? '(${verses[i].ayah}) $t' : t,
                                    textAlign: TextAlign.center,
                                    textDirection: edition.rtl ? TextDirection.rtl : TextDirection.ltr,
                                    style: TextStyle(
                                      fontFamily: edition.urdu ? AppFonts.urdu : edition.rtl ? 'NotoNaskhArabic' : AppFonts.ui,
                                      fontSize: trSize,
                                      height: edition.urdu ? 2.15 : 1.5,
                                      color: ink.withValues(alpha: 0.9),
                                    ),
                                  ),
                                ),
                            ],
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      if (reciter != null)
                        Text('Recited by $reciter',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(wide ? 8.5 : 10.5, w: FontWeight.w700, color: ink.withValues(alpha: light ? 0.72 : 0.78))),
                      if (translations != null && edition.englishName.isNotEmpty)
                        Text('Translation: ${edition.englishName}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(wide ? 7.5 : 9.5, color: ink.withValues(alpha: light ? 0.6 : 0.62))),
                    ]),
                  ),
                  // The mark: the logo, with the name and the site centred on it.
                  Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
                    ClipOval(child: Image.asset('assets/images/logo.png', width: wide ? 19 : 26, height: wide ? 19 : 26, fit: BoxFit.cover)),
                    SizedBox(width: wide ? 5 : 7),
                    Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('One Verse', style: T.display(wide ? 10.5 : 13, w: FontWeight.w700, color: ink).copyWith(height: 1)),
                      SizedBox(height: wide ? 1.5 : 2),
                      Text('nasihun.com',
                          style: T.ui(wide ? 7 : 9, w: FontWeight.w600, color: ink.withValues(alpha: 0.8)).copyWith(height: 1, letterSpacing: 0.2)),
                    ]),
                  ]),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The eight-pointed star lattice of [Art], drawn in [ink].
class _CardLattice extends CustomPainter {
  final Color ink;
  const _CardLattice(this.ink);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = ink;
    const step = 64.0, r = 14.0;
    for (var y = 0.0; y < size.height + step; y += step) {
      for (var x = 0.0; x < size.width + step; x += step) {
        final o = Offset(x + step / 2, y + step / 2);
        canvas.drawRect(Rect.fromCenter(center: o, width: r * 2, height: r * 2), p);
        canvas
          ..save()
          ..translate(o.dx, o.dy)
          ..rotate(math.pi / 4)
          ..drawRect(Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 2), p)
          ..restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CardLattice old) => old.ink != ink;
}

enum _Tool { ayahs, background, size, audio }

class ShareStudio extends StatefulWidget {
  final int surah, ayah;
  const ShareStudio({super.key, required this.surah, required this.ayah});

  static void open(BuildContext context, int surah, int ayah) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShareStudio(surah: surah, ayah: ayah)));

  /// Why "With meaning" cannot be heard with [r], or null: the recording
  /// has a translation in it already, or no ayah timings to pair it by.
  static String? meaningBlocked(Reciter r) {
    if (r.alsoReads != null) return '${r.name} already has the ${r.alsoReads} meaning in the recording, so another voice cannot be added. Choose Arabic.';
    if (!r.hasAyahSync) return '${r.name} is one file per surah, without ayah timings, so the meaning cannot follow each ayah. Choose Arabic or Meaning only.';
    return null;
  }

  /// Why an audio or video share of [surah] cannot be made as chosen, or
  /// null. [whole]: the whole surah is chosen.
  static String? recitationProblem({required Reciter reciter, required Reciter? voice, required ListenMode hear, required SurahInfo surah, required bool whole}) {
    if (hear != ListenMode.translation) {
      if (!reciter.has(surah.number)) return '${reciter.name} did not record ${surah.nameEn}. Pick another reciter.';
      final why = hear == ListenMode.arabicTranslation ? meaningBlocked(reciter) : null;
      if (why != null) return why;
      if (!reciter.hasAyahSync && !whole) {
        return '${reciter.name} has no ayah timings, so only the whole surah can be shared. Choose Whole surah, or another reciter.';
      }
    }
    if (hear != ListenMode.arabic && voice?.ayahEdition == null) return 'This translation has no audio. Tap Change to pick a voice.';
    return null;
  }

  @override
  State<ShareStudio> createState() => _ShareStudioState();
}

class _ShareStudioState extends State<ShareStudio> {
  final _card = GlobalKey();
  late int from = widget.ayah, to = widget.ayah;
  ShareFormat format = ShareFormat.image;
  CardStyle style = CardStyle.emerald;
  CardSize size = CardSize.story;
  CardPattern pattern = CardPattern.classic;
  _Tool tool = _Tool.background;
  bool showTr = true;
  ListenMode hear = ListenMode.arabic; // what the audio and video say
  // The reciter and translation of this share. They start from the app's
  // and change only here: picking another one does not change the app's
  // settings or the player. A reciter who did not record this surah gives
  // way to the voice who did.
  late String _reciterId = _recorded(context.read<Settings>().reciter).id;
  late String _translationId = context.read<Settings>().translationId; // the one in [tr]
  String? _trLoading; // a translation loading to replace it
  Reciter get _reciter => reciterById(_reciterId);
  Reciter? get _voice => voiceFor(_translationId);
  Reciter _recorded(Reciter r) => Playback.standInFor(r, widget.surah) ?? r;
  List<VerseText> verses = const [];
  List<String>? tr;
  int? _cardAyah; // while rendering video cards: the one ayah shown
  int _cardWord = -2; // and its word lit
  Exporter? _ex;
  String? _busy;

  static const _status = MethodChannel('oneverse/share');

  /// WhatsApp Status takes text up to this length.
  static const _statusTextMax = 700;

  /// Files from earlier shares, cleared once before the first export.
  late final Future<void> _cleared = kIsWeb ? Future.value() : ex.clearOld().catchError((Object e) => debugPrint('Share cleanup: $e'));

  @override
  void initState() {
    super.initState();
    _load();
    unawaited(_cleared);
    // A message from the screen before is not about this one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    });
  }

  Future<void> _load() async {
    final repo = context.read<QuranRepository>();
    try {
      final v = await repo.words(widget.surah);
      List<String>? t;
      try {
        t = await repo.translation(_translationId, widget.surah);
      } catch (e) {
        debugPrint('Share translation: $e');
      }
      if (mounted) {
        setState(() {
          verses = v;
          tr = t;
        });
      }
    } catch (_) {
      if (mounted) toast(context, 'This surah is not on the phone yet. Connect to the internet once.');
    }
  }

  /// Shows translation [id]. The one shown stays until the new one has
  /// loaded, and when it cannot load.
  Future<void> _setTranslation(String id) async {
    if (id == _translationId && tr != null) {
      if (_trLoading != null) setState(() => _trLoading = null); // the load in flight is dropped
      return;
    }
    final repo = context.read<QuranRepository>();
    setState(() => _trLoading = id);
    List<String>? t;
    try {
      t = await repo.translation(id, widget.surah);
    } catch (e) {
      debugPrint('Share translation: $e');
    }
    if (!mounted || _trLoading != id) return;
    setState(() {
      _trLoading = null;
      if (t != null) {
        _translationId = id;
        tr = t;
      }
    });
    if (t == null) toast(context, 'Could not load ${repo.translationById(id).englishName}. Check the connection and try again.');
  }

  /// For this share only. A reciter who did not record this surah gives way
  /// to the voice who did.
  void _setReciter(Reciter r) {
    final use = _recorded(r);
    setState(() => _reciterId = use.id);
    if (use.id != r.id) toast(context, '${r.name} did not record ${info.nameEn}: ${use.name} recites it.');
  }

  Exporter get ex => _ex ??= Exporter(context.read<QuranRepository>(), context.read<Downloads>(), run: kIsWeb ? null : runFfmpegKit);

  SurahInfo get info => context.read<QuranRepository>().surah(widget.surah);
  int get count => to - from + 1;
  bool get _whole => from == 1 && to == info.ayahs;
  int get maxImage => 5;

  List<VerseText> get shown {
    if (verses.isEmpty) return const [];
    final a = _cardAyah;
    return a != null ? [verses[a - 1]] : verses.sublist(from - 1, to);
  }

  QuranScript get _cardScript {
    final s = context.read<Settings>().script;
    return s == QuranScript.tajweed ? QuranScript.uthmani : s;
  }

  bool get _visual => format == ShareFormat.image || format == ShareFormat.video;

  String? get problem {
    if (kIsWeb && (format == ShareFormat.video || format == ShareFormat.audio)) return 'Audio and video sharing work in the Android and iOS app.';
    if (format == ShareFormat.image && count > maxImage) return 'An image holds up to $maxImage ayahs. Choose fewer, or share audio.';
    if (format == ShareFormat.video && count > Exporter.maxVideoAyahs) return 'A video holds up to ${Exporter.maxVideoAyahs} ayahs. Choose fewer, or share audio.';
    if (format == ShareFormat.audio || format == ShareFormat.video) {
      return ShareStudio.recitationProblem(reciter: _reciter, voice: _voice, hear: hear, surah: info, whole: _whole);
    }
    return null;
  }

  ExportRequest _request() {
    final voice = hear != ListenMode.arabic ? _voice : null;
    return ExportRequest(surah: widget.surah, from: from, to: to, reciter: _reciter, voice: voice, arabic: hear != ListenMode.translation);
  }

  /// Draws the card into [name].png: in [into] (video frames), else with
  /// the finished files.
  Future<String> _capture(String name, {Directory? into}) async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _card.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) throw const ExportException('The card is not ready yet. Try again in a moment.');
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final dir = into ?? await ex.outDir();
    final f = File('${dir.path}/$name.png');
    await f.writeAsBytes(bytes);
    return f.path;
  }

  String get _title => Exporter.fileTitle(info, ExportRequest(surah: widget.surah, from: from, to: to, reciter: _reciter));

  Future<String?> _make() async {
    switch (format) {
      case ShareFormat.image:
        setState(() => _busy = 'Drawing the image');
        await _cleared;
        return _capture(Exporter.safeName('$_title - One Verse'));
      case ShareFormat.audio:
        setState(() => _busy = 'Preparing the audio');
        await _cleared;
        return (await ex.audio(_request())).path;
      case ShareFormat.video:
        setState(() => _busy = 'Making video');
        await _cleared;
        // Without ayah timings the recitation is one piece: one card shows
        // all of it.
        final one = !_reciter.hasAyahSync && hear != ListenMode.translation;
        final frames = await ex.newWorkDir('frames');
        final drawn = <String, String>{};
        try {
          final f = await ex.video(
            _request(),
            (a) async {
              setState(() {
                _cardAyah = one ? null : a;
                _cardWord = -2;
              });
              return _capture('card_$a', into: frames);
            },
            oneCard: one,
            // Each word lights up as it is recited, where the reciter has word
            // timings. A word held over several timings is drawn once.
            wordCardFor: (a, t, ms) async {
              final w = ms == -2 ? -2 : wordAt(t, ms, verses[a - 1].of(_cardScript).length);
              final key = '${a}_$w';
              final done = drawn[key];
              if (done != null) return done;
              setState(() {
                _cardAyah = a;
                _cardWord = w;
              });
              return drawn[key] = await _capture('card_$key', into: frames);
            },
            onNote: (note) {
              if (mounted) toast(context, note);
            },
          );
          if (mounted) {
            setState(() {
              _cardAyah = null;
              _cardWord = -2;
            });
          }
          return f.path;
        } finally {
          unawaited(frames.delete(recursive: true).then((_) {}, onError: (Object e) => debugPrint('Share frames: $e')));
        }
      case ShareFormat.text:
        await SharePlus.instance.share(ShareParams(text: _text()));
        return null;
    }
  }

  String _text() {
    final text = StringBuffer();
    for (var a = from; a <= to; a++) {
      text.writeln(verses[a - 1].plain(QuranScript.uthmani));
      if (showTr && tr != null) text.writeln(tr![a - 1]);
      text.writeln();
    }
    text.write('— ${info.nameEn} ${from == to ? '${widget.surah}:$from' : '${widget.surah}:$from-$to'}\n'
        'One Verse: $_storeLink');
    return text.toString();
  }

  /// [dest]: save to the phone, share, or WhatsApp (where Status is first).
  Future<void> _go(String dest) async {
    if (_busy != null) return;
    if (verses.isEmpty) {
      // The text did not load (offline, first open): try again.
      unawaited(_load());
      return toast(context, 'The surah text is still loading. Try again in a moment.');
    }
    final p = problem;
    if (p != null) return toast(context, p);
    final caption = '${info.nameEn} ${from == to ? '${widget.surah}:$from' : '${widget.surah}:$from-$to'} · shared from One Verse\n$_storeLink';
    try {
      if (format == ShareFormat.text && dest != 'save') {
        if (dest == 'status') {
          final opened = await _whatsApp(null, _text());
          if (opened == true) return;
          if (opened == false && mounted) toast(context, 'WhatsApp is not installed: choose where to share');
        }
        await SharePlus.instance.share(ShareParams(text: _text()));
        return;
      }
      final path = await _make();
      if (path == null || !mounted) return;
      if (dest == 'save') {
        final saved = await FlutterFileDialog.saveFile(params: SaveFileDialogParams(sourceFilePath: path));
        if (saved != null && mounted) toast(context, 'Saved');
      } else {
        // WhatsApp opened: Status is the first choice there.
        final opened = dest == 'status' ? await _whatsApp(path, caption) : null;
        if (opened == true) return;
        if (opened == false && mounted) toast(context, 'WhatsApp is not installed: choose where to share');
        await SharePlus.instance.share(ShareParams(files: [XFile(path)], text: caption));
      }
    } on ExportException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, 'Could not prepare this. ${e.toString().split('\n').first}');
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _cardAyah = null;
          _cardWord = -2;
        });
      }
    }
  }

  /// Opens WhatsApp's share screen with the file (or text): true when it
  /// opened, false when WhatsApp is not installed, null when it could not
  /// be asked.
  Future<bool?> _whatsApp(String? path, String text) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      return await _status.invokeMethod<bool>('whatsapp', {'path': path, 'text': text, 'mime': _mime(path)});
    } on PlatformException catch (e) {
      debugPrint('WhatsApp share: $e');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// WhatsApp Status: on Android (the share channel is there), for images,
  /// videos and short texts.
  bool get _statusOn {
    if (kIsWeb || !Platform.isAndroid) return false;
    return switch (format) {
      ShareFormat.audio => false,
      ShareFormat.text => verses.isEmpty || _text().length <= _statusTextMax,
      _ => true,
    };
  }

  static String _mime(String? path) {
    if (path == null) return 'text/plain';
    if (path.endsWith('.png')) return 'image/png';
    if (path.endsWith('.mp4')) return 'video/mp4';
    return 'audio/mp4';
  }

  void _setRange(int a, int b) => setState(() {
        from = a.clamp(1, info.ayahs);
        to = b.clamp(from, info.ayahs);
      });

  void _setFormat(ShareFormat f) => setState(() {
        format = f;
        tool = switch (f) {
          ShareFormat.image => tool == _Tool.audio ? _Tool.background : tool,
          ShareFormat.video => _Tool.audio,
          ShareFormat.audio => _Tool.audio,
          ShareFormat.text => _Tool.ayahs,
        };
      });

  bool _toolOn(_Tool t) => switch (t) {
        _Tool.ayahs => true,
        _Tool.background || _Tool.size => _visual,
        _Tool.audio => format == ShareFormat.video || format == ShareFormat.audio,
      };

  void _nextStyle(int d) {
    final all = CardStyle.values;
    HapticFeedback.selectionClick();
    setState(() => style = all[(style.index + d) % all.length]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final s = context.watch<Settings>();
    final repo = context.read<QuranRepository>();
    final edition = repo.translationById(_translationId);
    final voice = _voice;
    final shownVerses = shown;
    final card = shownVerses.isEmpty
        ? const SizedBox()
        : RepaintBoundary(
            key: _card,
            child: ShareCard(
              info: info,
              verses: shownVerses,
              translations: showTr && tr != null ? [for (final v in shownVerses) tr![v.ayah - 1]] : null,
              edition: edition,
              script: s.script,
              style: style,
              size: size,
              pattern: pattern,
              highlight: _cardAyah != null ? _cardWord : -2,
              reciter: format == ShareFormat.image || format == ShareFormat.video
                  ? (hear == ListenMode.translation && format == ShareFormat.video ? voice?.name : _reciter.name)
                  : null,
            ),
          );
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          // Back, then Save, Status and Share within thumb reach of each other.
          Container(
            height: 60,
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 0),
            child: Row(children: [
              RoundIcon(Icons.chevron_left_rounded, tooltip: 'Back', size: 44, iconSize: 26, onTap: () => Navigator.maybePop(context)),
              const Spacer(),
              if (format != ShareFormat.text && !kIsWeb) ...[
                _Pill('Save', icon: Icons.download_rounded, onTap: _busy == null ? () => _go('save') : null),
                const SizedBox(width: 8),
              ],
              if (_statusOn) ...[
                _Pill('Status', icon: Icons.motion_photos_on_outlined, line: LineIcons.status, color: _onPhone(context), onTap: _busy == null ? () => _go('status') : null),
                const SizedBox(width: 8),
              ],
              _SharePill(progress: ex.progress, busy: _busy != null, onTap: () => _go('share')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: _Tabs(
              options: const [(ShareFormat.image, 'Image'), (ShareFormat.video, 'Video'), (ShareFormat.audio, 'Audio'), (ShareFormat.text, 'Text')],
              value: format,
              onChanged: _busy == null ? _setFormat : (_) {},
            ),
          ),
          Expanded(
            child: GestureDetector(
              // Swipe the card for the next colour.
              onHorizontalDragEnd: !_visual || _busy != null
                  ? null
                  : (d) {
                      final v = d.primaryVelocity ?? 0;
                      if (v.abs() > 250) _nextStyle(v < 0 ? 1 : -1);
                    },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Column(children: [
                  Expanded(
                    child: _visual
                        ? Center(
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 40, offset: Offset(0, 18))],
                              ),
                              child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FittedBox(child: card)),
                            ),
                          )
                        : Stack(children: [
                            // The card is still laid out off screen for the capture code.
                            Offstage(child: card),
                            Positioned.fill(child: format == ShareFormat.audio ? _AudioPreview(reciter: _reciter, info: info, from: from, to: to, hear: hear) : _TextPreview(text: verses.isEmpty ? '' : _text())),
                          ]),
                  ),
                  if (_busy != null && format != ShareFormat.text)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: ValueListenableBuilder<double?>(
                        valueListenable: ex.progress,
                        builder: (_, v, _) => Container(
                          height: 30,
                          padding: const EdgeInsets.fromLTRB(6, 0, 10, 0),
                          decoration: BoxDecoration(
                            color: c.bg.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: c.gold.withValues(alpha: 0.35)),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(value: v, strokeWidth: 2.6, strokeCap: StrokeCap.round, color: c.gold, backgroundColor: c.line2),
                            ),
                            const SizedBox(width: 7),
                            Text(v == null ? _busy! : '${_busy!} · ${(v * 100).round()}%', style: T.ui(12, w: FontWeight.w800, color: c.fg)),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
          // One panel, 222 high: the chosen tool's options, at one height so
          // the card does not jump, then the tools. Nothing changes while an
          // export runs.
          Container(
            width: double.infinity,
            height: 222 + bottom,
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Column(children: [
              Expanded(
                child: AbsorbPointer(
                  absorbing: _busy != null,
                  child: AnimatedOpacity(
                    opacity: _busy != null ? 0.5 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: SingleChildScrollView(
                      key: ValueKey(tool),
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: switch (tool) {
                        _Tool.ayahs => _ayahsTool(c, edition),
                        _Tool.background => _backgroundTool(c),
                        _Tool.size => _sizeTool(c),
                        _Tool.audio => _audioTool(c, voice),
                      },
                    ),
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(8, 0, 8, 6 + bottom),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
                child: Row(children: [
                  for (final (t, icon, label) in const [
                    (_Tool.ayahs, Icons.format_list_bulleted_rounded, 'Ayahs'),
                    (_Tool.background, Icons.image_outlined, 'Background'),
                    (_Tool.size, null, 'Size'),
                    (_Tool.audio, Icons.headphones_rounded, 'Audio'),
                  ])
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: tool == t,
                        label: label,
                        excludeSemantics: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            if (!_toolOn(t)) {
                              return toast(context, t == _Tool.audio ? 'Audio is for video and audio shares' : 'For image and video shares');
                            }
                            setState(() => tool = t);
                          },
                          child: Opacity(
                            opacity: _toolOn(t) ? 1 : 0.35,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 52),
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                if (icon == null)
                                  _SizesIcon(color: tool == t ? c.gold : c.fg2)
                                else
                                  Icon(icon, size: 21, color: tool == t ? c.gold : c.fg2),
                                const SizedBox(height: 4),
                                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(11.5, w: FontWeight.w700, color: tool == t ? c.gold : c.fg2)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _caption(OvColors c, String text) =>
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text, style: T.ui(12, w: FontWeight.w700, color: c.fg2)));

  Widget _ayahsTool(OvColors c, TranslationEdition edition) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        AyahField(label: 'From ayah', surah: info, value: from, onChanged: (v) => _setRange(v, math.max(v, to)), max: info.ayahs),
        const SizedBox(width: 10),
        AyahField(label: 'To ayah', surah: info, value: to, onChanged: (v) => _setRange(math.min(from, v), v), max: info.ayahs),
      ]),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          OvChip('This ayah', selected: count == 1 && from == widget.ayah, onTap: () => _setRange(widget.ayah, widget.ayah)),
          const SizedBox(width: 8),
          OvChip('${math.min(5, info.ayahs - widget.ayah + 1)} ayahs from here',
              selected: from == widget.ayah && to == math.min(info.ayahs, widget.ayah + 4) && count > 1, onTap: () => _setRange(widget.ayah, widget.ayah + 4)),
          const SizedBox(width: 8),
          OvChip('Whole surah', selected: from == 1 && to == info.ayahs, onTap: () => _setRange(1, info.ayahs)),
        ]),
      ),
      if (format != ShareFormat.audio)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeTrackColor: c.gold,
          value: showTr && tr != null,
          onChanged: tr == null ? null : (v) => setState(() => showTr = v),
          title: Text(format == ShareFormat.text ? 'Add the translation' : 'Show the translation', style: T.ui(14, w: FontWeight.w600, color: c.fg)),
          subtitle: Text(
              _trLoading != null ? 'Loading ${context.read<QuranRepository>().translationById(_trLoading!).englishName}…' : edition.englishName,
              style: T.ui(12, color: c.fg3)),
          secondary: TextButton(
            onPressed: () => showTranslationSheet(context, selected: _translationId, onPick: (t) => _setTranslation(t.id)),
            child: Text('Change', style: T.ui(12.5, w: FontWeight.w700, color: c.gold)),
          ),
        ),
      if (problem != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(problem!, style: T.ui(12.5, color: c.gold))),
    ]);
  }

  Widget _backgroundTool(OvColors c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _caption(c, 'Colour · ${CardStyle.values.length} styles, or swipe the card'),
      SizedBox(
        height: 60,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final st in CardStyle.values)
            Semantics(
              button: true,
              selected: st == style,
              label: 'Colour ${st.label}',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => setState(() => style = st),
                // 4px around each swatch for the ring; 9px between swatches.
                child: Container(
                  margin: const EdgeInsets.only(right: 1),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: st == style ? c.gold : Colors.transparent, width: 2),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Container(
                        width: 42,
                        height: 52,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: st.colors ?? artFor(widget.surah)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      _caption(c, 'Pattern'),
      Row(children: [
        for (final p in CardPattern.values) ...[
          _Choice(p.label, selected: pattern == p, onTap: () => setState(() => pattern = p)),
          const SizedBox(width: 8),
        ],
      ]),
    ]);
  }

  Widget _sizeTool(OvColors c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _caption(c, 'Size · the layout stays the same, only the text scales'),
      Row(children: [
        for (final (i, z) in CardSize.values.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              button: true,
              selected: size == z,
              label: '${z.label} ${z.ratio}',
              excludeSemantics: true,
              child: Material(
                color: size == z ? c.gold.withValues(alpha: 0.12) : Colors.transparent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: size == z ? c.gold : c.line2)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => size = z),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 92),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      // The shape, drawn to its ratio.
                      Container(
                        // Outer sizes, the 2-wide border included.
                        width: switch (z) { CardSize.story => 22, CardSize.post => 28, CardSize.square => 32, CardSize.wide => 38 },
                        height: switch (z) { CardSize.story => 36, CardSize.post => 34, CardSize.square => 32, CardSize.wide => 23 },
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: size == z ? c.gold : c.fg2, width: 2)),
                      ),
                      const SizedBox(height: 6),
                      Text(z.label, style: T.ui(13, w: FontWeight.w800, color: c.fg)),
                      const SizedBox(height: 6),
                      Text(z.ratio, style: T.ui(11.5, w: FontWeight.w600, color: c.fg2)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]),
    ]);
  }

  Widget _audioTool(OvColors c, Reciter? voice) {
    final dl = context.watch<Downloads>();
    final r = _reciter;
    bool saved(String ed) => List.generate(count, (i) => dl.ayahFile(ed, widget.surah, from + i)).every((f) => f != null);
    // Offline only when every voice heard is on the phone, the meaning's too.
    final arabicSaved = hear == ListenMode.translation || (r.ayahEdition != null ? saved(r.ayahEdition!) : dl.chapterFile(r.id, widget.surah) != null);
    final voiceSaved = hear == ListenMode.arabic || (voice?.ayahEdition != null && saved(voice!.ayahEdition!));
    final offline = arabicSaved && voiceSaved;
    final meaningOff = ShareStudio.meaningBlocked(r);
    void pickReciter() => showReciterSheet(context, surah: widget.surah, selected: _reciterId, onPick: _setReciter);
    // The text follows the voice, as in the player: it reads that translation.
    void pickVoice() => showReciterSheet(context, voices: true, surah: widget.surah, selected: voice?.id, onPick: (v) => _setTranslation(v.textEdition!));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _caption(c, 'You hear'),
      _Tabs(
        options: const [(ListenMode.arabic, 'Arabic'), (ListenMode.arabicTranslation, 'Arabic + meaning'), (ListenMode.translation, 'Meaning only')],
        value: hear,
        off: {if (meaningOff != null) ListenMode.arabicTranslation},
        onChanged: (v) {
          if (v == ListenMode.arabicTranslation && meaningOff != null) return toast(context, meaningOff);
          setState(() => hear = v);
        },
        small: true,
      ),
      const SizedBox(height: 8),
      if (hear != ListenMode.translation)
        _voiceRow(c, r, r.name, hear == ListenMode.arabic ? '${r.syncLabel} · for this share only' : 'Recites · for this share only', pickReciter),
      if (hear != ListenMode.arabic)
        _voiceRow(
          c,
          voice,
          voice?.name ?? 'No voice',
          voice != null ? 'Reads the meaning in ${(voice.language ?? '').split(' · ').first} · for this share only' : 'This translation has no audio',
          pickVoice,
        ),
      const SizedBox(height: 8),
      Row(children: [
        Icon(offline ? Icons.check_rounded : Icons.cloud_download_outlined, size: 16, color: offline ? _onPhone(context) : c.fg3),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            offline ? 'Audio is on this phone, so the ${format == ShareFormat.video ? 'video' : 'file'} is made offline' : 'The audio is downloaded once to make this',
            style: T.ui(12.5, w: FontWeight.w600, color: offline ? _onPhone(context) : c.fg3),
          ),
        ),
      ]),
      if (problem != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(problem!, style: T.ui(12.5, color: c.gold))),
    ]);
  }

  /// Who is heard, and Change to pick another.
  Widget _voiceRow(OvColors c, Reciter? who, String title, String subtitle, VoidCallback onTap) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Row(children: [
            if (who != null) ReciterAvatar(who, size: 36) else SizedBox(width: 36, height: 36, child: Icon(Icons.volume_off_rounded, color: c.fg3)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(14, w: FontWeight.w700, color: c.fg)),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12, w: FontWeight.w600, color: c.fg3)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('Change', style: T.ui(13, w: FontWeight.w800, color: c.gold)),
            ),
          ]),
        ),
      );
}

/// Text on the studio's dark panels that says the audio is on the phone, and
/// the Status pill: a light emerald (the emerald itself on the light theme).
const _mint = Color(0xFF7FE0BC);
Color _onPhone(BuildContext context) => context.isDark ? _mint : context.ov.emerald;

/// An outlined pill: Save, or Status (emerald) with [color].
class _Pill extends StatelessWidget {
  final String label;
  final IconData icon;
  /// A line icon from the boards, drawn in place of [icon].
  final String? line;
  final Color? color;
  final VoidCallback? onTap;
  const _Pill(this.label, {required this.icon, this.line, this.color, this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final fg = color ?? c.fg;
    return Material(
      color: Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: color != null ? c.emerald.withValues(alpha: 0.6) : c.line2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            height: 40,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (line != null) LineIcon(line!, size: 18, color: fg) else Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Text(label, style: T.ui(14, w: FontWeight.w700, color: fg)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Share, in gold; while a video is made it fills up with its progress.
class _SharePill extends StatelessWidget {
  final ValueNotifier<double?> progress;
  final bool busy;
  final VoidCallback onTap;
  const _SharePill({required this.progress, required this.busy, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return ValueListenableBuilder<double?>(
      valueListenable: progress,
      builder: (_, v, _) {
        // An image has no progress to show: the pill stays full, with a spinner.
        final known = busy && v != null;
        final p = known ? v : 1.0;
        return Semantics(
          button: true,
          label: busy ? (known ? 'Preparing, ${(p * 100).round()} percent' : 'Preparing') : 'Share',
          excludeSemantics: true,
          child: Material(
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [c.gold, c.gold, c.gold.withValues(alpha: 0.45), c.gold.withValues(alpha: 0.45)],
                  stops: [0, p, p, 1],
                ),
              ),
              child: InkWell(
                onTap: busy ? null : onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    height: 40,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (busy && !known)
                        SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2.2, color: c.goldInk))
                      else
                        Icon(Icons.ios_share_rounded, size: 18, color: c.goldInk),
                      const SizedBox(width: 6),
                      Text(known ? '${(p * 100).round()}%' : 'Share', style: T.ui(14, w: FontWeight.w800, color: c.goldInk)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Image, Video, Audio, Text: a pill with the chosen one light.
class _Tabs<V> extends StatelessWidget {
  final List<(V, String)> options;
  final V value;
  final ValueChanged<V> onChanged;
  final bool small;

  /// Options shown faint: a tap still comes through, to say why.
  final Set<V> off;
  const _Tabs({super.key, required this.options, required this.value, required this.onChanged, this.small = false, this.off = const {}});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: small ? c.bg : c.surface, borderRadius: BorderRadius.circular(small ? 22 : 20), border: Border.all(color: c.line)),
      child: Row(children: [
        for (final (i, (v, label)) in options.indexed) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(
            child: Semantics(
              button: true,
              selected: v == value,
              label: label,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(v);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: small ? 38 : 34,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(color: v == value ? c.fg : Colors.transparent, borderRadius: BorderRadius.circular(small ? 19 : 17)),
                  child: Opacity(
                    opacity: off.contains(v) ? 0.4 : 1,
                    // A long label shrinks rather than cut off.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label,
                          maxLines: 1,
                          style: T.ui(small ? 12.5 : 13.5, w: v == value ? FontWeight.w800 : FontWeight.w600, color: v == value ? c.bg : c.fg2)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

class _Choice extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Choice(this.label, {required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Material(
      color: selected ? c.gold : Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: selected ? c.gold : c.line2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            height: 36,
            child: Center(child: Text(label, style: T.ui(13, w: FontWeight.w700, color: selected ? c.bg : c.fg))),
          ),
        ),
      ),
    );
  }
}

/// A tall card beside a small one: the Size tool.
class _SizesIcon extends StatelessWidget {
  final Color color;
  const _SizesIcon({required this.color});
  @override
  Widget build(BuildContext context) => SizedBox(width: 21, height: 21, child: CustomPaint(painter: _SizesPainter(color)));
}

class _SizesPainter extends CustomPainter {
  final Color color;
  const _SizesPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * k
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(3.5 * k, 3.5 * k, 8 * k, 17 * k), Radius.circular(1.5 * k)), p);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(14 * k, 8.5 * k, 6.5 * k, 7 * k), Radius.circular(1.2 * k)), p);
  }

  @override
  bool shouldRepaint(_SizesPainter old) => old.color != color;
}

class _AudioPreview extends StatelessWidget {
  final Reciter reciter;
  final SurahInfo info;
  final int from, to;
  final ListenMode hear;
  const _AudioPreview({required this.reciter, required this.info, required this.from, required this.to, required this.hear});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Center(
      child: Container(
        width: 280,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(22), border: Border.all(color: c.line)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.graphic_eq_rounded, size: 46, color: c.gold),
          const SizedBox(height: 10),
          Text('${info.nameEn} ${info.number}:$from${to > from ? '–$to' : ''}', style: T.display(19, w: FontWeight.w700, color: c.fg)),
          const SizedBox(height: 4),
          Text(
              switch (hear) {
                ListenMode.arabic => reciter.name,
                ListenMode.arabicTranslation => '${reciter.name} + meaning',
                ListenMode.translation => 'Meaning only',
              },
              style: T.ui(13, color: c.fg2)),
          const SizedBox(height: 4),
          Text('An audio file (m4a) for WhatsApp or anywhere', textAlign: TextAlign.center, style: T.ui(12, color: c.fg3)),
        ]),
      ),
    );
  }
}

class _TextPreview extends StatelessWidget {
  final String text;
  const _TextPreview({required this.text});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line)),
      child: SingleChildScrollView(
        child: Text(text, textAlign: TextAlign.start, style: T.ui(14, color: c.fg, height: 1.6)),
      ),
    );
  }
}
