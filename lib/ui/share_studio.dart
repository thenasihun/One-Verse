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
import '../data/backgrounds.dart';
import '../data/catalog.dart';
import '../data/downloads.dart';
import '../data/exporter.dart';
import '../data/ground.dart';
import '../data/ffmpeg_runner.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state/analytics.dart';
import '../state/playback.dart';
import '../state/settings.dart';
import 'ayah_picker.dart';
import 'sheets.dart';
import 'widgets/background_preview.dart';
import 'widgets/background_tool.dart';
import 'widgets/common.dart';
import 'widgets/card_text.dart';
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
///
/// Everything a person sets in Style is drawn here, the fade over the
/// background too: over a video the card is a see-through picture laid on it,
/// so the studio and the shared image and video show the same.
class ShareCard extends StatelessWidget {
  final SurahInfo info;
  final List<VerseText> verses;
  final List<String>? translations; // one per verse, or null
  final TranslationEdition edition;
  final QuranScript script;
  final CardStyle style;
  final CardSize size;
  final CardPattern pattern;

  /// Drawn over a video: see-through, whatever the [style]. With a [fit] only
  /// the text has a shadow; without one all of it has a shade, and light ink.
  final bool overVideo;

  /// In a video frame: the word being recited (0-based), -1 before the
  /// first word; -2 shows every word lit.
  final int highlight;

  /// Who recites, for cards that go with the recitation (videos).
  final String? reciter;

  /// Where the text stands, its sizes, inks, shadow and box, and the fade.
  final CardText text;

  /// What was measured on the background behind the card, for Auto; none on
  /// the colours.
  final CardFit? fit;

  /// What the phone measured on the video under each part of the card.
  final CardGrounds? grounds;

  /// Told where the ayah and the meaning are after a layout: from their top
  /// to their foot, as parts of the card's height.
  final void Function(CardPart part, double top, double bottom)? onArea;

  /// How the word being recited stands out.
  final WordStyle wordStyle;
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
    this.overVideo = false,
    this.highlight = -2,
    this.reciter,
    this.text = CardText.auto,
    this.fit,
    this.grounds,
    this.onArea,
    this.wordStyle = WordStyle.fill,
  });

  static const width = 360.0;

  /// How high a card is in a video 1080 wide: even, as video needs.
  static int pixelHeight(CardSize size) => (size.height * 3 / 2).ceil() * 2;

  /// Words still to come in a video: faint, yet read on light and dark grounds.
  static const upcoming = 0.62;
  double get height => size.height;

  /// The look of this card: also what the studio warns about.
  CardLook get look => text.resolve(ground: overVideo ? BackgroundShade.ground : style.colors ?? artFor(info.number), lightGround: style.light && !overVideo, fit: fit, grounds: grounds);

  @override
  Widget build(BuildContext context) {
    final light = style.light && !overVideo;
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
    final look = this.look;
    // Letters with their marks: a short ayah is about 60.
    final arSize = (30 * math.sqrt(120 / math.max(arLen, 40)) * f).clamp(12.0, 40.0 * f) * look.ayahScale;
    final trSize = (15 * math.sqrt(140 / math.max(trLen, 60)) * (wide ? 0.72 : f.clamp(0.8, 1.0))).clamp(8.0, 15.5) * look.meaningScale;
    final first = verses.first.ayah, last = verses.last.ayah;
    final ref = first == last ? '${info.number}:$first' : '${info.number}:$first–$last';
    // The lattice and the glow belong to the colour, under the fade; the frame
    // and its corners lie over it, in the ink of the ground they are on. The
    // text takes the chosen ink, the name and the credits theirs.
    final groundAccent = light ? const Color(0xFF8A5A12) : const Color(0xFFE9C46A);
    final frameAccent = look.frameDark ? const Color(0xFF8A5A12) : const Color(0xFFE9C46A);
    final frameInk = light ? const Color(0xFF2A2116) : Colors.white;
    final ink = look.ink, accent = look.accent;
    List<Shadow>? shadows(List<Shadow> s) => s.isEmpty ? null : s;
    Widget diamond(double d, {double opacity = 0.8, Color? color}) =>
        Transform.rotate(angle: math.pi / 4, child: Container(width: d, height: d, color: (color ?? frameAccent).withValues(alpha: opacity)));
    final pad = switch (size) {
      CardSize.story => const EdgeInsets.fromLTRB(26, 40, 26, 22),
      CardSize.wide => const EdgeInsets.fromLTRB(30, 14, 30, 13),
      _ => const EdgeInsets.fromLTRB(26, 26, 26, 22),
    };
    final passageWidth = width - pad.horizontal;
    final ayahs = [
      for (final v in verses)
        QuranText(
          words: v.of(s),
          script: s,
          fontSize: arSize,
          ayahNumber: v.ayah,
          align: TextAlign.center,
          color: ink,
          shadows: shadows(look.ayahShadows),
          // In a video the word being recited stands out; the ones still to
          // come are faint.
          currentColor: wordStyle == WordStyle.colour ? accent : ink,
          currentStyle: wordStyle == WordStyle.glow
              ? TextStyle(
                  background: Paint()
                    ..color = accent.withValues(alpha: look.darkInk ? 0.30 : 0.36)
                    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
                  shadows: [Shadow(color: accent.withValues(alpha: 0.75), blurRadius: 14)],
                )
              : null,
          upcomingColor: ink.withValues(alpha: upcoming),
          numberColor: accent,
          highlight: verses.length == 1 ? highlight : -2,
          active: verses.length == 1 && highlight != -2,
        ),
    ];
    final apart = look.layout == CardLayout.apart && translations != null;
    final boxed = look.box != null;
    final tr = translations;
    final texts = tr == null
        ? const <Widget>[]
        : [
            for (final (i, t) in tr.indexed)
              Padding(
                padding: EdgeInsets.only(bottom: boxed && i == tr.length - 1 ? 0 : 6),
                child: Text(
                  verses.length > 1 ? '(${verses[i].ayah}) $t' : t,
                  textAlign: TextAlign.center,
                  textDirection: edition.rtl ? TextDirection.rtl : TextDirection.ltr,
                  style: TextStyle(
                    fontFamily: edition.urdu ? AppFonts.urdu : edition.rtl ? 'NotoNaskhArabic' : AppFonts.ui,
                    fontSize: trSize,
                    height: edition.urdu ? 2.15 : 1.5,
                    color: look.meaningInk.withValues(alpha: 0.9),
                    shadows: shadows(look.meaningShadows),
                  ),
                ),
              ),
          ];
    // The ayahs, and the meaning in its box when there is one; each tells the
    // studio where it is, and has its bands when the shadow is Lines.
    final ayahPart = _AreaProbe(
      part: CardPart.ayah,
      onArea: onArea,
      child: _LineShade(color: look.ayahLines, top: 0.30, bottom: 0.78, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: ayahs)),
    );
    final meaningPart = tr == null
        ? null
        : _AreaProbe(
            part: CardPart.meaning,
            onArea: onArea,
            child: _LineShade(
              color: look.meaningLines,
              top: edition.rtl ? 0.24 : 0.14,
              bottom: edition.rtl ? 0.84 : 0.90,
              child: boxed
                  ? Container(
                      padding: EdgeInsets.symmetric(horizontal: wide ? 8 : 15, vertical: wide ? 6 : 11),
                      decoration: BoxDecoration(color: look.box, borderRadius: BorderRadius.circular(wide ? 8 : 14)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: texts),
                    )
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: texts),
            ),
          );
    // Together: the line over the meaning, as before, unless it is boxed.
    final meaning = meaningPart == null
        ? const <Widget>[]
        : [
            if (!boxed) ...[
              Center(child: Container(height: 1, width: 70, color: accent.withValues(alpha: 0.6))),
              SizedBox(height: wide ? 6 : 14),
            ],
            meaningPart,
          ];
    // The passage, scaled down as a whole when it is too tall: nothing is cut.
    Widget passage() {
      if (!apart) {
        return Align(
          alignment: look.align,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: passageWidth,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ayahPart,
                if (meaning.isNotEmpty) SizedBox(height: boxed ? (wide ? 5 : 10) : (wide ? 6 : 14)),
                ...meaning,
              ]),
            ),
          ),
        );
      }
      // Apart: the two open out from the middle, the same amount each way;
      // at Full the ayah is at the top and the meaning at the foot.
      final outside = (100 - look.gap * 100).round(), between = (look.gap * 200).round();
      return LayoutBuilder(
        builder: (_, room) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: passageWidth,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: room.maxHeight),
              child: IntrinsicHeight(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (outside > 0) Spacer(flex: outside),
                  ayahPart,
                  SizedBox(height: wide ? 5 : 10),
                  if (between > 0) Spacer(flex: between),
                  meaningPart!,
                  if (outside > 0) Spacer(flex: outside),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    final name = Text(info.nameArPlain,
        textDirection: TextDirection.rtl, style: T.kufi(wide ? 20 : 36, color: look.headAccent).copyWith(height: 1.25, shadows: shadows(look.titleShadows)));
    return _CardRoot(
      child: Theme(
        data: theme,
        child: Material(
          type: MaterialType.transparency,
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(children: [
              if (!overVideo)
                Positioned.fill(child: Art(seed: info.number, colors: style.colors, radius: BorderRadius.zero, pattern: 0))
              else if (fit == null)
                const Positioned.fill(child: BackgroundShade()),
              // The star lattice in the card's ink: dark on the light styles.
              if (pattern.alpha > 0 && !overVideo) Positioned.fill(child: CustomPaint(painter: _CardLattice(frameInk.withValues(alpha: pattern.alpha)))),
              if (!overVideo)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.topCenter,
                        radius: 0.95,
                        colors: [groundAccent.withValues(alpha: light ? 0.10 : 0.14), groundAccent.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              // The background fades to white or black: at 0% only that shows.
              if (look.fade != null) Positioned.fill(child: ColoredBox(color: look.fade!)),
              Positioned.fill(
                child: Container(
                  margin: const EdgeInsets.all(11),
                  decoration: BoxDecoration(border: Border.all(color: frameAccent.withValues(alpha: 0.5)), borderRadius: BorderRadius.circular(4)),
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
                    diamond(6, color: look.headAccent),
                    SizedBox(width: wide ? 8 : 12),
                    if (look.titleLines != null) _LineShade(color: look.titleLines, top: 0.14, bottom: 0.92, child: name) else name,
                    SizedBox(width: wide ? 8 : 12),
                    diamond(6, color: look.headAccent),
                  ]),
                  Text('${info.nameEn} · $ref',
                      textAlign: TextAlign.center,
                      style: T.ui(wide ? 9 : 11.5, w: FontWeight.w700, color: look.headInk.withValues(alpha: look.headDark ? 0.72 : 0.78))
                          .copyWith(letterSpacing: 0.7)),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: wide ? 4 : 10),
                      child: passage(),
                    ),
                  ),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        if (reciter != null)
                          Text('Recited by $reciter',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(wide ? 8.5 : 10.5, w: FontWeight.w700, color: look.footInk.withValues(alpha: look.footDark ? 0.72 : 0.78))),
                        if (translations != null && edition.englishName.isNotEmpty)
                          Text('Translation: ${edition.englishName}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(wide ? 7.5 : 9.5, color: look.footInk.withValues(alpha: look.footDark ? 0.6 : 0.62))),
                      ]),
                    ),
                    // The mark: the logo, with the name and the site centred on it.
                    Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
                      ClipOval(child: Image.asset('assets/images/logo.png', width: wide ? 19 : 26, height: wide ? 19 : 26, fit: BoxFit.cover)),
                      SizedBox(width: wide ? 5 : 7),
                      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('One Verse', style: T.display(wide ? 10.5 : 13, w: FontWeight.w700, color: look.footInk).copyWith(height: 1)),
                        SizedBox(height: wide ? 1.5 : 2),
                        Text('nasihun.com',
                            style: T.ui(wide ? 7 : 9, w: FontWeight.w600, color: look.footInk.withValues(alpha: 0.8)).copyWith(height: 1, letterSpacing: 0.2)),
                      ]),
                    ]),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The top of a [ShareCard]: where its parts measure from.
class _CardRoot extends SingleChildRenderObjectWidget {
  const _CardRoot({required super.child});
  @override
  RenderProxyBox createRenderObject(BuildContext context) => _RenderCardRoot();
}

class _RenderCardRoot extends RenderProxyBox {}

/// Tells [onArea] where [child] is on the card after it was laid out: from its
/// top to its foot, as parts of the card's height. Only when that moves.
class _AreaProbe extends SingleChildRenderObjectWidget {
  final CardPart part;
  final void Function(CardPart part, double top, double bottom)? onArea;
  const _AreaProbe({required this.part, required this.onArea, required super.child});
  @override
  _RenderAreaProbe createRenderObject(BuildContext context) => _RenderAreaProbe(part, onArea);
  @override
  void updateRenderObject(BuildContext context, _RenderAreaProbe r) => r
    ..part = part
    ..onArea = onArea;
}

class _RenderAreaProbe extends RenderProxyBox {
  _RenderAreaProbe(this.part, this.onArea);
  CardPart part;
  void Function(CardPart part, double top, double bottom)? onArea;
  (double, double)? _told;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final tell = onArea;
    if (tell == null) return;
    RenderObject? root = parent;
    while (root != null && root is! _RenderCardRoot) {
      root = root.parent;
    }
    if (root is! _RenderCardRoot || !root.hasSize || root.size.height == 0) return;
    final r = MatrixUtils.transformRect(getTransformTo(root), Offset.zero & size);
    final at = (r.top / root.size.height, r.bottom / root.size.height);
    if (at == _told) return;
    _told = at;
    final p = part;
    // Not while painting: the studio builds again for it.
    WidgetsBinding.instance.addPostFrameCallback((_) => tell(p, at.$1, at.$2));
  }
}

/// A soft band behind each line of the text in [child], in [color]: from
/// [top] to [bottom] of the line's height, a little past both its ends.
class _LineShade extends SingleChildRenderObjectWidget {
  final Color? color;
  final double top, bottom;
  const _LineShade({required this.color, required this.top, required this.bottom, required super.child});
  @override
  _RenderLineShade createRenderObject(BuildContext context) => _RenderLineShade(color, top, bottom);
  @override
  void updateRenderObject(BuildContext context, _RenderLineShade r) => r
    ..color = color
    ..top = top
    ..bottom = bottom
    ..markNeedsPaint();
}

class _RenderLineShade extends RenderProxyBox {
  _RenderLineShade(this.color, this.top, this.bottom);
  Color? color;
  double top, bottom;

  /// The boards' 6 px blur and 4 px past each end, on a card 240 wide.
  static const _sigma = 9.0, _past = 6.0;

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = color, child = this.child;
    if (c != null && child != null) {
      final paint = Paint()
        ..color = c
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, _sigma);
      final canvas = context.canvas;
      void visit(RenderObject o) {
        if (o is RenderParagraph && o.hasSize) {
          final m = o.getTransformTo(this);
          // Each line, as the runs of text on it: from its first to its last.
          final lines = <(double, double), Rect>{};
          final all = TextSelection(baseOffset: 0, extentOffset: o.text.toPlainText().length);
          for (final b in o.getBoxesForSelection(all, boxHeightStyle: ui.BoxHeightStyle.max)) {
            final r = b.toRect();
            if (r.width > 0) lines.update((r.top, r.bottom), (l) => l.expandToInclude(r), ifAbsent: () => r);
          }
          for (final l in lines.values) {
            final band = Rect.fromLTRB(l.left - _past, l.top + top * l.height, l.right + _past, l.top + bottom * l.height);
            final r = MatrixUtils.transformRect(m, band).shift(offset);
            canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(r.height / 2)), paint);
          }
        }
        o.visitChildren(visit);
      }

      visit(child);
    }
    super.paint(context, offset);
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

enum _Tool { ayahs, background, style, size, audio }

class ShareStudio extends StatefulWidget {
  final int surah, ayah;

  /// For tests: the videos to choose from, and what makes the files.
  final Backgrounds? backgrounds;
  final Exporter? exporter;
  const ShareStudio({super.key, required this.surah, required this.ayah, this.backgrounds, this.exporter});

  static void open(BuildContext context, int surah, int ayah) =>
      Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'share_studio'), builder: (_) => ShareStudio(surah: surah, ayah: ayah)));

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

  late final Backgrounds _backgrounds = (widget.backgrounds ?? Backgrounds())..addListener(() => setState(() {}));
  bool _moving = false; // Background shows Videos, not Colours

  /// The video behind the ayah; null for the colour.
  ({BackgroundVideo video, String path})? get _video => format == ShareFormat.video && _moving ? _backgrounds.shown : null;

  // The text and its background: where, how big, which inks, shadow, box and
  // fade. Kept when the background or the size changes.
  CardText cardText = CardText.auto;
  int _stylePage = 0; // Place, Size, Colour, Box, Backdrop

  // The video behind the card, measured on the phone ([_groundOf] the one
  // measured), and where the ayah and the meaning stand on the card now.
  GroundMap? _ground;
  String? _groundOf;
  final _areas = <CardPart, (double, double)>{};
  bool _areasMoved = false; // the card is built again for where they moved
  (Object, CardGrounds?)? _measured;
  // Word by word in a video, when the recitation has word timings.
  bool wordByWord = true;
  WordStyle wordStyle = WordStyle.glow;
  // The studio's preview of word by word: the word lit now.
  Timer? _wordTick;
  int _previewWord = -2;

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
    _wordTick = Timer.periodic(const Duration(milliseconds: 650), (_) => _tickPreview());
    // A message from the screen before is not about this one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    });
  }

  @override
  void dispose() {
    _backgrounds.dispose();
    _wordTick?.cancel();
    super.dispose();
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

  Exporter get ex => _ex ??= widget.exporter ?? Exporter(context.read<QuranRepository>(), context.read<Downloads>(), run: kIsWeb ? null : runFfmpegKit);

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

  /// Words can light up: a video of the recitation, by a reciter with word timings.
  bool get _wordsCan => format == ShareFormat.video && hear != ListenMode.translation && _reciter.hasWordSyncIn(widget.surah);
  bool get _wordsOn => _wordsCan && wordByWord;

  /// Words in the chosen ayahs.
  int get _wordCount {
    if (verses.isEmpty) return 0;
    var n = 0;
    for (var a = from; a <= to; a++) {
      n += verses[a - 1].of(_cardScript).length;
    }
    return n;
  }

  /// Too many words to light each one: the video gets one card per ayah.
  /// Each ayah draws a frame before its first word and one after its last.
  bool get _wordsTooMany => _wordCount + 2 * count > Exporter.maxWordFrames;

  /// The preview lights one word after another, as the video will; with
  /// reduced motion, one word stays lit.
  bool get _previewOn => _wordsOn && count == 1 && _busy == null && verses.isNotEmpty;

  void _tickPreview() {
    if (!mounted) return;
    final on = _previewOn;
    if (!on) {
      if (_previewWord != -2) setState(() => _previewWord = -2);
      return;
    }
    final n = verses[from - 1].of(_cardScript).length;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() => _previewWord = still ? math.min(2, n - 1) : (_previewWord < 0 ? 0 : (_previewWord + 1) % (n + 2)));
  }

  /// Measures the video behind the card once it is there, for Auto.
  void _measure(({BackgroundVideo video, String path})? video) {
    final path = video?.path;
    if (path == _groundOf) return;
    _groundOf = path;
    _ground = null;
    _measured = null;
    if (path == null || kIsWeb) return;
    ex.groundOf(path, seconds: video!.video.seconds).then((g) {
      if (mounted && _groundOf == path && g != null) setState(() => _ground = g);
    });
  }

  /// The card says where its ayah and its meaning are.
  void _onArea(CardPart part, double top, double bottom) {
    final was = _areas[part];
    if (was != null && (was.$1 - top).abs() < 0.003 && (was.$2 - bottom).abs() < 0.003) return;
    _areas[part] = (top, bottom);
    if (_ground == null || !mounted) return; // nothing to measure them on
    _measured = null;
    _areasMoved = true;
    setState(() {});
  }

  /// What lies under each part of the card on the video, with the fade.
  CardGrounds? _grounds(CardFit? fit) {
    final g = _ground;
    if (g == null || fit == null) return null;
    final fade = cardText.fadeColour(naturalDark: fit.darkInk), alpha = cardText.fadeAlpha;
    final key = (g, size, fade, alpha, _areas[CardPart.ayah], _areas[CardPart.meaning]);
    final done = _measured;
    if (done != null && done.$1 == key) return done.$2;
    final ratio = size.height / ShareCard.width;
    GroundArea? at((double, double)? r, {int least = 0}) => r == null ? null : g.area(ratio, r.$1, r.$2, fade: fade, alpha: alpha, least: least);
    final grounds = CardGrounds(
      ayah: at(_areas[CardPart.ayah]),
      meaning: at(_areas[CardPart.meaning]),
      // Where the panel measures the surah's name and the credits.
      head: at((0.05, 0.165), least: 4),
      foot: at((0.885, 0.965), least: 4),
    );
    _measured = (key, grounds);
    return grounds;
  }

  String? get problem {
    if (kIsWeb && (format == ShareFormat.video || format == ShareFormat.audio)) return 'Audio and video sharing work in the Android and iOS app.';
    if (format == ShareFormat.image && count > maxImage) return 'An image holds up to $maxImage ayahs. Choose fewer, or share audio.';
    if (format == ShareFormat.video && count > Exporter.maxVideoAyahs) return 'A video holds up to ${Exporter.maxVideoAyahs} ayahs. Choose fewer, or share audio.';
    if (format == ShareFormat.video && _moving && _backgrounds.getting) return 'The video for the background is still coming. Wait a moment, or choose Colours.';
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
    // The ayah or the meaning moved (another ayah is shown): what lies under
    // them is measured again, and the card drawn with it, as in the studio.
    for (var i = 0; i < 3 && _areasMoved; i++) {
      await WidgetsBinding.instance.endOfFrame;
    }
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
        final video = _video;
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
            // timings and word by word is on. A word held over several timings
            // is drawn once.
            wordCardFor: !_wordsOn ? null : (a, t, ms) async {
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
            background: video == null ? null : MovingBackground(video.path, ShareCard.pixelHeight(size), loops: video.video.loops),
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
        Analytics.instance.event('share_made', {'format': format.name, 'to': dest, 'ayahs': count, 'surah': widget.surah});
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
      Analytics.instance.event('share_made', {
        'format': format.name, 'to': dest, 'ayahs': count, 'surah': widget.surah, 'reciter': _reciter.id,
        if (format == ShareFormat.video) 'background': _video != null ? 'video' : 'colour',
      });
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
    } on BackgroundException catch (e) {
      if (mounted) unawaited(_offerColour(dest, e.message));
    } on ExportException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      Analytics.instance.event('share_failed', {'format': format.name});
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

  /// The video could not be made with its moving background: with the colour?
  Future<void> _offerColour(String dest, String why) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Use a colour instead?'),
        content: Text('$why With a colour behind the ayah it may work.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Use the colour')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _moving = false);
    await _go(dest);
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
        _Tool.background || _Tool.style || _Tool.size => _visual,
        _Tool.audio => format == ShareFormat.video || format == ShareFormat.audio,
      };

  void _nextStyle(int d) {
    if (_video != null) return; // its colour does not show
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
    final video = _video;
    _measure(video);
    _areasMoved = false;
    final fit = CardFit.fromJson(video?.video.fit[size.name]);
    final shareCard = shownVerses.isEmpty
        ? null
        : ShareCard(
              info: info,
              verses: shownVerses,
              translations: showTr && tr != null ? [for (final v in shownVerses) tr![v.ayah - 1]] : null,
              edition: edition,
              script: s.script,
              style: style,
              size: size,
              pattern: pattern,
              overVideo: video != null,
              fit: fit,
              grounds: _grounds(fit),
              onArea: _onArea,
              highlight: _cardAyah != null ? _cardWord : (_previewOn ? _previewWord : -2),
              text: cardText,
              wordStyle: wordStyle,
              // Only a video is heard: an image names no reciter.
              reciter: format == ShareFormat.video ? (hear == ListenMode.translation ? voice?.name : _reciter.name) : null,
            );
    final layer = shareCard == null ? const SizedBox() : RepaintBoundary(key: _card, child: shareCard);
    final card = video == null || shownVerses.isEmpty ? layer : BackgroundPreview(background: video, pictures: _backgrounds.pictures, exporter: ex, playing: _busy == null, child: layer);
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
                              child: Stack(alignment: Alignment.topCenter, children: [
                                ClipRRect(borderRadius: BorderRadius.circular(14), child: FittedBox(child: card)),
                                // Over the card in the studio only: the shared one has none.
                                if (shareCard != null && _visual && shareCard.look.hardToRead) const Positioned(top: 6, child: _HardToRead()),
                              ]),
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
                    child: tool == _Tool.background && format == ShareFormat.video
                        ? _videoBackgroundTool(c) // scrolls by itself
                        : tool == _Tool.style
                            ? _styleTool(c) // its part scrolls under its tabs
                            : SingleChildScrollView(
                            key: ValueKey(tool),
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                            child: switch (tool) {
                              _Tool.ayahs => _ayahsTool(c, edition),
                              _Tool.background => _colourTool(c),
                              _Tool.style => const SizedBox(),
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
                    (_Tool.style, null, 'Style'),
                    (_Tool.size, null, 'Size'),
                    (_Tool.audio, Icons.headphones_rounded, 'Audio'),
                  ])
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: tool == t,
                        label: label,
                        excludeSemantics: true,
                        // Also for a screen reader, which reads only this.
                        onTap: () => _pickTool(t),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _pickTool(t),
                          child: Opacity(
                            opacity: _toolOn(t) ? 1 : 0.35,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 52),
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                if (t == _Tool.style)
                                  LineIcon(LineIcons.textStyle, size: 21, color: tool == t ? c.gold : c.fg2)
                                else if (icon == null)
                                  _SizesIcon(color: tool == t ? c.gold : c.fg2)
                                else
                                  Icon(icon, size: 21, color: tool == t ? c.gold : c.fg2),
                                const SizedBox(height: 4),
                                // Five tools on a narrow phone: a long name shrinks.
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(label, maxLines: 1, style: T.ui(11.5, w: FontWeight.w700, color: tool == t ? c.gold : c.fg2)),
                                ),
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

  Widget _videoBackgroundTool(OvColors c) => BackgroundTool(
        backgrounds: _backgrounds,
        moving: _moving,
        switcher: _Tabs(
          options: const [(false, 'Colours'), (true, 'Videos')],
          value: _moving,
          onChanged: (v) => setState(() => _moving = v),
          small: true,
        ),
        colours: _colourTool(c),
        choice: (label, selected, onTap) => _Choice(label, selected: selected, onTap: onTap),
      );

  Widget _colourTool(OvColors c) {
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

  /// One line of the Style tool: its name, then its choices (they scroll
  /// sideways on a narrow phone), [gap] apart.
  /// The name at the start of a Style line, on one line: smaller rather than
  /// broken when the text is large.
  Widget _rowName(OvColors c, String name) => SizedBox(
        width: 62,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(name, maxLines: 1, style: T.ui(12.5, w: FontWeight.w700, color: c.fg2)),
        ),
      );

  Widget _styleRow(OvColors c, String name, List<Widget> choices, {double gap = 8}) => SizedBox(
        height: 46,
        child: Row(children: [
          _rowName(c, name),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (i, w) in choices.indexed) ...[if (i > 0) SizedBox(width: gap), w],
              ]),
            ),
          ),
        ]),
      );

  /// Opens tool [t], or says why it is not for this kind of share.
  void _pickTool(_Tool t) {
    if (!_toolOn(t)) {
      return toast(context, t == _Tool.audio ? 'Audio is for video and audio shares' : 'For image and video shares');
    }
    setState(() => tool = t);
  }

  /// A slider line of the Style tool: its name, the slider from [min] to
  /// [max] in steps of 5, and what it is at, [shown].
  Widget _slideRow(OvColors c, String name,
          {required String label, required int value, required int min, required int max, required String Function(int) shown, required ValueChanged<int> onChanged}) =>
      SizedBox(
        height: 46,
        child: Row(children: [
          _rowName(c, name),
          Expanded(
            // One node: the slider and what it sets.
            child: MergeSemantics(
              child: Semantics(
              label: label,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: c.gold,
                  inactiveTrackColor: c.line2,
                  thumbColor: c.gold,
                  overlayColor: c.gold.withValues(alpha: 0.14),
                  trackHeight: 4,
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: Slider(
                  value: value.toDouble(),
                  min: min.toDouble(),
                  max: max.toDouble(),
                  divisions: (max - min) ~/ 5,
                  semanticFormatterCallback: (v) => shown(v.round()),
                  onChanged: (v) {
                    if (v.round() != value) onChanged(v.round());
                  },
                ),
              ),
            ),
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(shown(value),
                textAlign: TextAlign.right, maxLines: 1, style: T.ui(13, w: FontWeight.w800, color: c.gold).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ]),
      );

  /// The text and its background, in five parts: Place, Size, Colour, Box and
  /// Backdrop. Each left on Auto follows the background; the round arrow puts
  /// all of it back.
  Widget _styleTool(OvColors c) {
    final t = cardText;
    void set(CardText v) {
      if (v == t) return;
      HapticFeedback.selectionClick();
      setState(() => cardText = v);
    }

    final hasMeaning = showTr && tr != null;
    const noMeaning = 'This card shows no meaning. Turn on the translation in Ayahs.';
    Widget step(String name, int value, ValueChanged<int> onChanged, {bool on = true, String? why}) => Opacity(
          opacity: on ? 1 : 0.4,
          child: SizedBox(
            height: 46,
            child: Row(children: [
              _rowName(c, name),
              RoundIcon(Icons.remove_rounded, tooltip: '$name smaller', size: 44, iconSize: 20,
                  onTap: !on ? () => toast(context, why!) : value > textSteps.first ? () => onChanged(value - 1) : null),
              Expanded(
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final v in textSteps) ...[
                    if (v != textSteps.first) const SizedBox(width: 7),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: v == value ? 9 : 6,
                      height: v == value ? 9 : 6,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: v == value ? c.gold : c.line2),
                    ),
                  ],
                ]),
              ),
              RoundIcon(Icons.add_rounded, tooltip: '$name larger', size: 44, iconSize: 20,
                  onTap: !on ? () => toast(context, why!) : value < textSteps.last ? () => onChanged(value + 1) : null),
              SizedBox(
                width: 58,
                child: Text(stepLabel(value), textAlign: TextAlign.right, style: T.ui(12.5, w: FontWeight.w700, color: value == 0 ? c.fg3 : c.gold)),
              ),
            ]),
          ),
        );
    // Auto, then the eight colours, for [what] (the ayah, the meaning, the box).
    List<Widget> inks(String what, CardInk now, ValueChanged<CardInk> pick) => [
          Padding(padding: const EdgeInsets.only(right: 4), child: _Choice('Auto', selected: now == CardInk.auto, tall: true, onTap: () => pick(CardInk.auto))),
          for (final i in CardInk.swatches) _InkSwatch(i, label: '${i.label} $what', selected: now == i, onTap: () => pick(i)),
        ];
    final page = switch (_stylePage) {
      0 => [
          _styleRow(c, 'Layout', [
            for (final l in CardLayout.values)
              Opacity(
                opacity: hasMeaning || l == CardLayout.together ? 1 : 0.4,
                child: _Choice(l.label,
                    selected: t.layout == l,
                    tall: true,
                    onTap: () => hasMeaning || l == CardLayout.together
                        ? set(t.copyWith(layout: l))
                        : toast(context, 'Apart sets the ayah and the meaning apart: show the translation first (Ayahs).')),
              ),
          ]),
          if (t.layout == CardLayout.together)
            _styleRow(c, 'Place', [
              for (final p in CardPlace.values) _Choice(p.label, selected: t.place == p, tall: true, onTap: () => set(t.copyWith(place: p))),
            ])
          else
            _slideRow(c, 'Gap',
                label: 'How far the ayah and the meaning stand apart',
                value: t.gap,
                min: 10,
                max: 100,
                shown: (v) => v == 100 ? 'Full' : '$v%',
                onChanged: (v) => set(t.copyWith(gap: v))),
        ],
      1 => [
          step('Ayah', t.ayahStep, (v) => set(t.copyWith(ayahStep: v))),
          step('Meaning', t.meaningStep, (v) => set(t.copyWith(meaningStep: v)), on: hasMeaning, why: noMeaning),
        ],
      2 => [
          _styleRow(c, 'Ayah', inks('ayah', t.ayahInk, (i) => set(t.copyWith(ayahInk: i))), gap: 2),
          const SizedBox(height: 8),
          Opacity(
            opacity: hasMeaning ? 1 : 0.4,
            child: _styleRow(c, 'Meaning', inks('meaning', t.meaningInk, (i) => hasMeaning ? set(t.copyWith(meaningInk: i)) : toast(context, noMeaning)), gap: 2),
          ),
          const SizedBox(height: 8),
          _styleRow(c, 'Shadow', [
            for (final v in CardShadow.values) _Choice(v.label, selected: t.shadow == v, tall: true, onTap: () => set(t.copyWith(shadow: v))),
          ]),
          const SizedBox(height: 8),
          // A row of its own, not a ListTile: the panel's colour would hide a tile's ink.
          MergeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => set(t.copyWith(titleShadow: !t.titleShadow)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Row(children: [
                  Expanded(child: Text('Shadow on the surah name too', maxLines: 2, style: T.ui(13, w: FontWeight.w700, color: c.fg))),
                  const SizedBox(width: 10),
                  Switch(value: t.titleShadow, activeTrackColor: c.emerald, onChanged: (v) => set(t.copyWith(titleShadow: v))),
                ]),
              ),
            ),
          ),
        ],
      3 => [
          Opacity(
            opacity: hasMeaning ? 1 : 0.4,
            child: AbsorbPointer(
              absorbing: !hasMeaning,
              child: _slideRow(c, 'Box',
                  label: 'How solid the box behind the meaning is',
                  value: t.box,
                  min: 0,
                  max: 100,
                  shown: (v) => v == 0 ? 'Off' : v == 100 ? 'Solid' : '$v%',
                  onChanged: (v) => set(t.copyWith(box: v))),
            ),
          ),
          Opacity(
            opacity: hasMeaning ? 1 : 0.4,
            // A colour for a box that is Off puts it at 60%, to be seen.
            child: _styleRow(c, 'Colour', inks('box', t.boxInk, (i) => hasMeaning ? set(t.copyWith(boxInk: i, box: t.box == 0 && i != CardInk.auto ? 60 : null)) : toast(context, noMeaning)),
                gap: 2),
          ),
          if (!hasMeaning)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text('The box goes behind the meaning. Turn on the translation in Ayahs.', style: T.ui(12.5, color: c.gold))),
        ],
      _ => [
          _slideRow(c, 'Opacity',
              label: _video != null ? 'How much of the video shows' : 'How much of the colour shows',
              value: t.opacity,
              min: 0,
              max: 100,
              shown: (v) => '$v%',
              onChanged: (v) => set(t.copyWith(opacity: v))),
          _styleRow(c, 'Fade to', [
            for (final f in CardFade.values) _Choice(f.label, selected: t.fade == f, tall: true, onTap: () => set(t.copyWith(fade: f))),
          ]),
        ],
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: _Tabs(
              options: const [(0, 'Place'), (1, 'Size'), (2, 'Colour'), (3, 'Box'), (4, 'Backdrop')],
              value: _stylePage,
              onChanged: (v) => setState(() => _stylePage = v),
              small: true,
            ),
          ),
          const SizedBox(width: 4),
          Opacity(
            opacity: t.isAuto ? 0.4 : 1,
            child: RoundIcon.line(LineIcons.reset, tooltip: 'All to Auto', size: 44, iconSize: 22, color: c.gold, onTap: () => set(CardText.auto)),
          ),
        ]),
        const SizedBox(height: 6),
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey(_stylePage),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: page),
          ),
        ),
      ]),
    );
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
        _voiceRow(c, r, r.name, hear == ListenMode.arabic ? '${r.hasWordSync && !r.hasWordSyncIn(widget.surah) ? 'Ayah sync' : r.syncLabel} · for this share only' : 'Recites · for this share only', pickReciter),
      if (hear != ListenMode.arabic)
        _voiceRow(
          c,
          voice,
          voice?.name ?? 'No voice',
          voice != null ? 'Reads the meaning in ${(voice.language ?? '').split(' · ').first} · for this share only' : 'This translation has no audio',
          pickVoice,
        ),
      if (format == ShareFormat.video && hear != ListenMode.translation) _wordsRows(c, r),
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

  /// Word by word in a video: the switch, its styles, and why it is off.
  Widget _wordsRows(OvColors c, Reciter r) {
    final can = r.hasWordSyncIn(widget.surah);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      // A row of its own, not a ListTile: the panel's colour would hide a tile's ink.
      MergeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: can ? () => setState(() => wordByWord = !wordByWord) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(children: [
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Word by word', style: T.ui(14, w: FontWeight.w800, color: can ? c.fg : c.fg3)),
                  Text(can ? 'Each word lights up as it is recited' : "${r.name}'s recording${r.hasWordSync ? ' of this surah' : ''} has no word timings",
                      style: T.ui(12, w: FontWeight.w600, color: c.fg3)),
                ]),
              ),
              Switch(
                value: can && wordByWord,
                activeTrackColor: c.emerald,
                onChanged: can ? (v) => setState(() => wordByWord = v) : null,
              ),
            ]),
          ),
        ),
      ),
      if (!can)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _Choice('Reciters with word sync',
              selected: false,
              onTap: () => showReciterSheet(context, surah: widget.surah, selected: _reciterId, filter: 'Word sync', onPick: _setReciter)),
        )
      else if (wordByWord) ...[
        Row(children: [
          for (final w in WordStyle.values) ...[
            if (w != WordStyle.values.first) const SizedBox(width: 8),
            Expanded(child: _WordStyleChoice(w, selected: wordStyle == w, onTap: () => setState(() => wordStyle = w))),
          ],
        ]),
        if (_wordsTooMany)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'These $count ayahs have $_wordCount words. Words light up for ${Exporter.maxWordFrames} at most, '
              'so this video would play without it. Choose fewer ayahs in Ayahs.',
              style: T.ui(12.5, color: c.gold),
            ),
          ),
      ],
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

/// Over the studio's card: a colour that cannot be read where it is.
class _HardToRead extends StatelessWidget {
  const _HardToRead();
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(13), border: Border.all(color: c.gold)),
        child: Text('Hard to read: try another colour', style: T.ui(12, w: FontWeight.w700, color: c.gold)),
      ),
    );
  }
}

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
    void pick(V v) {
      HapticFeedback.selectionClick();
      onChanged(v);
    }

    // The pill's edge is part of each option, so that a small one is tapped
    // anywhere 44 high.
    return DecoratedBox(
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
              onTap: () => pick(v),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => pick(v),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(i == 0 ? 3 : 0, 3, i == options.length - 1 ? 3 : 0, 3),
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

  /// Drawn 36 high, tapped anywhere in 44.
  final bool tall;
  const _Choice(this.label, {required this.selected, required this.onTap, this.tall = false});
  @override
  Widget build(BuildContext context) {
    if (tall) {
      return MergeSemantics(
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: _Choice(label, selected: selected, onTap: onTap)),
          ),
        ),
      );
    }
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

/// One way for the word being recited to stand out, shown on a word.
class _WordStyleChoice extends StatelessWidget {
  final WordStyle style;
  final bool selected;
  final VoidCallback onTap;
  const _WordStyleChoice(this.style, {required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    const gold = Color(0xFFE9C46A);
    final now = switch (style) {
      WordStyle.fill => const TextStyle(color: Colors.white),
      WordStyle.colour => const TextStyle(color: gold),
      WordStyle.glow => TextStyle(
          color: Colors.white,
          background: Paint()
            ..color = gold.withValues(alpha: 0.36)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
          shadows: const [Shadow(color: Color(0xBFE9C46A), blurRadius: 10)],
        ),
    };
    return Semantics(
      button: true,
      selected: selected,
      label: '${style.label} style',
      excludeSemantics: true,
      child: Material(
        color: const Color(0xFF0A1411),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? c.gold : c.line2, width: selected ? 2 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            height: 64,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text.rich(
                TextSpan(style: const TextStyle(fontFamily: 'UthmanicHafs', fontSize: 17, height: 1.5, color: Colors.white), children: [
                  TextSpan(text: 'بِذِكۡرِ', style: now),
                  TextSpan(text: ' ٱللَّهِ', style: TextStyle(color: Colors.white.withValues(alpha: ShareCard.upcoming))),
                ]),
                textDirection: TextDirection.rtl,
                textScaler: TextScaler.noScaling,
              ),
              Text(style.label, style: T.ui(12, w: FontWeight.w800, color: selected ? c.gold : c.fg2)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One colour of the Style tool, as a round swatch; [label] names it.
class _InkSwatch extends StatelessWidget {
  final CardInk ink;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _InkSwatch(this.ink, {required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: selected ? c.gold : Colors.transparent, width: 2)),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(shape: BoxShape.circle, color: ink.ink, border: Border.all(color: Colors.white.withValues(alpha: 0.25))),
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
