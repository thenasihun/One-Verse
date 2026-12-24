import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../data/catalog.dart';
import '../data/downloads.dart';
import '../data/exporter.dart';
import '../data/ffmpeg_runner.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/settings.dart';
import 'ayah_picker.dart';
import 'sheets.dart';
import 'widgets/common.dart';
import 'widgets/quran_text.dart';

const _storeLink = 'https://play.google.com/store/apps/details?id=com.nasihun.oneverse';

enum ShareFormat { image, video, audio, text }

enum CardStyle {
  surah('Surah colours', null, false),
  emerald('Emerald', [Color(0xFF0B5D47), Color(0xFF032A21)], false),
  night('Night', [Color(0xFF1B2A4A), Color(0xFF070B1A)], false),
  sand('Sand', [Color(0xFFF7EEDC), Color(0xFFE6D2AA)], true),
  goldSand('Gold sand', [Color(0xFFF6E6BF), Color(0xFFD9B06A)], true),
  dune('Desert dune', [Color(0xFFF1D7B0), Color(0xFFC98F5A)], true),
  roseSand('Rose sand', [Color(0xFFF8E7DD), Color(0xFFE3B49D)], true),
  ivory('Ivory', [Color(0xFFFFFCF4), Color(0xFFEDE3CC)], true),
  midnightGold('Midnight gold', [Color(0xFF3A2E14), Color(0xFF0E0B06)], false),
  teal('Deep teal', [Color(0xFF0F5563), Color(0xFF05262E)], false),
  plum('Plum', [Color(0xFF4A2346), Color(0xFF1A0C19)], false);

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
  faint('Faint', 0.045),
  classic('Classic', 0.09);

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
            Positioned.fill(child: Art(seed: info.number, colors: style.colors, radius: BorderRadius.zero, pattern: pattern.alpha)),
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
                  Text(info.nameAr, textDirection: TextDirection.rtl, style: T.kufi(wide ? 20 : 36 * math.max(f, 0.86), color: accent).copyWith(height: 1.25)),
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
                  ClipOval(child: Image.asset('assets/images/logo.png', width: wide ? 16 : 22, height: wide ? 16 : 22, fit: BoxFit.cover)),
                  const SizedBox(width: 6),
                  Text('One Verse', style: T.display(wide ? 10.5 : 13, w: FontWeight.w700, color: ink)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

enum _Tool { ayahs, background, size, audio }

class ShareStudio extends StatefulWidget {
  final int surah, ayah;
  const ShareStudio({super.key, required this.surah, required this.ayah});

  static void open(BuildContext context, int surah, int ayah) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ShareStudio(surah: surah, ayah: ayah)));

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
  // settings or the player.
  late String _reciterId = context.read<Settings>().reciterId;
  late String _translationId = context.read<Settings>().translationId;
  Reciter get _reciter => reciterById(_reciterId);
  String? _trId; // the translation [tr] was loaded for
  List<VerseText> verses = const [];
  List<String>? tr;
  int? _cardAyah; // while rendering video cards: the one ayah shown
  int _cardWord = -2; // and its word lit
  Exporter? _ex;
  String? _busy;

  static const _status = MethodChannel('oneverse/share');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = context.read<QuranRepository>();
    try {
      final v = await repo.words(widget.surah);
      List<String>? t;
      _trId = _translationId;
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

  Exporter get ex => _ex ??= Exporter(context.read<QuranRepository>(), context.read<Downloads>(), run: kIsWeb ? null : runFfmpegKit);

  SurahInfo get info => context.read<QuranRepository>().surah(widget.surah);
  int get count => to - from + 1;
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
    if (hear != ListenMode.arabic && (format == ShareFormat.audio || format == ShareFormat.video) && voiceFor(_translationId)?.ayahEdition == null) {
      return 'Your translation has no audio. Pick an Urdu, English or other voiced translation to hear it.';
    }
    return null;
  }

  ExportRequest _request() {
    final voice = hear != ListenMode.arabic ? voiceFor(_translationId) : null;
    return ExportRequest(surah: widget.surah, from: from, to: to, reciter: _reciter, voice: voice, arabic: hear != ListenMode.translation);
  }

  Future<String> _capture(String name) async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _card.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) throw const ExportException('The card is not ready yet. Try again in a moment.');
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final dir = Directory('${(await getTemporaryDirectory()).path}/oneverse_share/out');
    await dir.create(recursive: true);
    final f = File('${dir.path}/$name.png');
    await f.writeAsBytes(bytes);
    return f.path;
  }

  String get _title => Exporter.fileTitle(info, ExportRequest(surah: widget.surah, from: from, to: to, reciter: _reciter));

  Future<String?> _make() async {
    switch (format) {
      case ShareFormat.image:
        setState(() => _busy = 'Drawing the image');
        return _capture(Exporter.safeName('$_title - One Verse'));
      case ShareFormat.audio:
        setState(() => _busy = 'Preparing the audio');
        return (await ex.audio(_request())).path;
      case ShareFormat.video:
        setState(() => _busy = 'Making video');
        final drawn = <String, String>{};
        final f = await ex.video(
          _request(),
          (a) async {
            setState(() {
              _cardAyah = a;
              _cardWord = -2;
            });
            return _capture('card_$a');
          },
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
            return drawn[key] = await _capture('card_$key');
          },
        );
        if (mounted) {
          setState(() {
            _cardAyah = null;
            _cardWord = -2;
          });
        }
        return f.path;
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
        if (dest == 'status' && await _whatsApp(null, _text())) return;
        await SharePlus.instance.share(ShareParams(text: _text()));
        return;
      }
      final path = await _make();
      if (path == null || !mounted) return;
      if (dest == 'save') {
        final saved = await FlutterFileDialog.saveFile(params: SaveFileDialogParams(sourceFilePath: path));
        if (saved != null && mounted) toast(context, 'Saved');
      } else if (dest == 'status' && await _whatsApp(path, caption)) {
        // WhatsApp opened: Status is the first choice there.
      } else {
        if (dest == 'status' && mounted) toast(context, 'WhatsApp is not on this phone: choose where to share');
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

  /// Opens WhatsApp's share screen with the file (or text). False when
  /// WhatsApp is not installed.
  Future<bool> _whatsApp(String? path, String text) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _status.invokeMethod<bool>('whatsapp', {'path': path, 'text': text, 'mime': _mime(path)}) ?? false;
    } on PlatformException catch (e) {
      debugPrint('WhatsApp share: $e');
      return false;
    } on MissingPluginException {
      return false;
    }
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
    if (_trId != null && _trId != _translationId) {
      final want = _trId = _translationId;
      () async {
        List<String>? t;
        try {
          t = await repo.translation(want, widget.surah);
        } catch (e) {
          debugPrint('Share translation: $e');
        }
        if (mounted && _trId == want) setState(() => tr = t);
      }();
    }
    final voice = voiceFor(_translationId);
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
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
            child: Row(children: [
              RoundIcon(Icons.arrow_back_rounded, tooltip: 'Back', size: 44, onTap: () => Navigator.maybePop(context)),
              const Spacer(),
              if (format != ShareFormat.text && !kIsWeb) ...[
                _Pill('Save', icon: Icons.download_rounded, onTap: _busy == null ? () => _go('save') : null),
                const SizedBox(width: 8),
              ],
              _Pill('Status', icon: Icons.motion_photos_on_outlined, color: c.emerald, onTap: _busy == null ? () => _go('status') : null),
              const SizedBox(width: 8),
              _SharePill(progress: ex.progress, busy: _busy != null, onTap: () => _go('share')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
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
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(children: [
                  Expanded(
                    child: _visual
                        ? Center(
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 14))],
                              ),
                              child: ClipRRect(borderRadius: BorderRadius.circular(12), child: FittedBox(child: card)),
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
                      padding: const EdgeInsets.only(top: 10),
                      child: ValueListenableBuilder<double?>(
                        valueListenable: ex.progress,
                        builder: (_, v, _) => Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.gold.withValues(alpha: 0.5))),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(value: v, strokeWidth: 2.4, color: c.gold)),
                            const SizedBox(width: 8),
                            Text(v == null ? _busy! : '${_busy!} · ${(v * 100).round()}%', style: T.ui(13, w: FontWeight.w700, color: c.fg)),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
          // The chosen tool's options.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: KeyedSubtree(
                key: ValueKey(tool),
                child: switch (tool) {
                  _Tool.ayahs => _ayahsTool(c, edition),
                  _Tool.background => _backgroundTool(c),
                  _Tool.size => _sizeTool(c),
                  _Tool.audio => _audioTool(c, voice),
                },
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.only(bottom: bottom),
            decoration: BoxDecoration(color: c.surface, border: Border(top: BorderSide(color: c.line))),
            child: SizedBox(
              height: 60,
              child: Row(children: [
                for (final (t, icon, label) in const [
                  (_Tool.ayahs, Icons.format_list_bulleted_rounded, 'Ayahs'),
                  (_Tool.background, Icons.image_outlined, 'Background'),
                  (_Tool.size, Icons.crop_portrait_rounded, 'Size'),
                  (_Tool.audio, Icons.headphones_rounded, 'Audio'),
                ])
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: tool == t,
                      label: label,
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () {
                          if (!_toolOn(t)) {
                            return toast(context, t == _Tool.audio ? 'Audio is for video and audio shares' : 'For image and video shares');
                          }
                          setState(() => tool = t);
                        },
                        child: Opacity(
                          opacity: _toolOn(t) ? 1 : 0.35,
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(icon, size: 22, color: tool == t ? c.gold : c.fg2),
                            const SizedBox(height: 4),
                            Text(label, style: T.ui(11.5, w: FontWeight.w700, color: tool == t ? c.gold : c.fg2)),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _caption(OvColors c, String text) =>
      Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(text, style: T.ui(12.5, w: FontWeight.w700, color: c.fg2)));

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
          subtitle: Text(edition.englishName, style: T.ui(12, color: c.fg3)),
          secondary: TextButton(
            onPressed: () => showTranslationSheet(context, selected: _translationId, onPick: (t) => setState(() => _translationId = t.id)),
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
        height: 64,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final st in CardStyle.values)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Semantics(
                button: true,
                selected: st == style,
                label: 'Colour ${st.label}',
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => setState(() => style = st),
                  child: Container(
                    width: 64,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: st == style ? c.gold : c.line2, width: st == style ? 2.5 : 1),
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: st.colors ?? artFor(widget.surah)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 12),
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
                color: size == z ? c.goldWash : c.raised,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: size == z ? c.gold : c.line, width: size == z ? 1.5 : 1)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setState(() => size = z),
                  child: SizedBox(
                    height: 76,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Container(
                        width: 26 * math.min(1.0, ShareCard.width / z.height * 0.9).clamp(0.5, 1.4),
                        height: 26 * math.min(1.0, z.height / ShareCard.width * 0.9).clamp(0.5, 1.4),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: size == z ? c.gold : c.fg2, width: 1.6)),
                      ),
                      const SizedBox(height: 6),
                      Text(z.label, style: T.ui(13, w: FontWeight.w800, color: c.fg)),
                      Text(z.ratio, style: T.ui(11, w: FontWeight.w600, color: c.fg3)),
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
    final offline = _reciter.ayahEdition != null
        ? List.generate(count, (i) => dl.ayahFile(_reciter.ayahEdition!, widget.surah, from + i)).every((f) => f != null)
        : dl.chapterFile(_reciter.id, widget.surah) != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _caption(c, 'You hear'),
      _Tabs(
        options: const [(ListenMode.arabic, 'Arabic'), (ListenMode.arabicTranslation, 'With meaning'), (ListenMode.translation, 'Meaning only')],
        value: hear,
        onChanged: (v) => setState(() => hear = v),
        small: true,
      ),
      const SizedBox(height: 10),
      InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showReciterSheet(context, surah: widget.surah, selected: _reciterId, onPick: (r) => setState(() => _reciterId = r.id)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            ReciterAvatar(_reciter, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hear == ListenMode.translation ? (voice?.name ?? 'No voice') : _reciter.name, style: T.ui(15, w: FontWeight.w800, color: c.fg)),
                Text(
                    hear == ListenMode.arabic
                        ? '${_reciter.syncLabel} · for this share only'
                        : voice != null
                            ? 'Meaning read by ${voice.name} · for this share only'
                            : 'This translation has no audio',
                    style: T.ui(12, color: c.fg3)),
              ]),
            ),
            Text('Change', style: T.ui(13, w: FontWeight.w800, color: c.gold)),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Icon(offline ? Icons.check_rounded : Icons.cloud_download_outlined, size: 16, color: offline ? c.emerald : c.fg3),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            offline ? 'Audio is on this phone, so the ${format == ShareFormat.video ? 'video' : 'file'} is made offline' : 'The recitation is downloaded once to make this',
            style: T.ui(12.5, w: FontWeight.w600, color: offline ? c.emerald : c.fg3),
          ),
        ),
      ]),
      if (problem != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(problem!, style: T.ui(12.5, color: c.gold))),
    ]);
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color? color;
  final VoidCallback? onTap;
  const _Pill(this.label, {required this.icon, this.color, this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final fg = color ?? c.fg;
    return Material(
      color: color != null ? color!.withValues(alpha: 0.12) : Colors.transparent,
      shape: StadiumBorder(side: BorderSide(color: (color ?? c.fg).withValues(alpha: color != null ? 0.55 : 0.25))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            height: 40,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 19, color: fg),
              const SizedBox(width: 6),
              Text(label, style: T.ui(14, w: FontWeight.w800, color: fg)),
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
        final p = busy ? (v ?? 0.05) : 1.0;
        return Semantics(
          button: true,
          label: busy ? 'Preparing, ${(p * 100).round()} percent' : 'Share',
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
                      Icon(Icons.ios_share_rounded, size: 19, color: c.goldInk),
                      const SizedBox(width: 6),
                      Text(busy ? '${(p * 100).round()}%' : 'Share', style: T.ui(14, w: FontWeight.w800, color: c.goldInk)),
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
  const _Tabs({super.key, required this.options, required this.value, required this.onChanged, this.small = false});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(24), border: Border.all(color: c.line)),
      child: Row(children: [
        for (final (v, label) in options)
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
                  height: small ? 38 : 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: v == value ? c.fg : Colors.transparent, borderRadius: BorderRadius.circular(20)),
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: T.ui(small ? 13 : 14.5, w: FontWeight.w800, color: v == value ? c.bg : c.fg2)),
                ),
              ),
            ),
          ),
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
      color: selected ? c.gold : c.raised,
      shape: StadiumBorder(side: BorderSide(color: selected ? c.gold : c.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: SizedBox(
            height: 40,
            child: Center(child: Text(label, style: T.ui(14, w: FontWeight.w800, color: selected ? c.goldInk : c.fg))),
          ),
        ),
      ),
    );
  }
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
