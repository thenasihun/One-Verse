import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../data/offline_sync.dart';
import '../../data/repository.dart';
import '../../state/analytics.dart';
import '../../state/settings.dart';
import 'line_icon.dart';

const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
String arNum(int n) => n.toString().split('').map((d) => arabicDigits[int.parse(d)]).join();

String fmtDur(Duration d) {
  final s = d.inSeconds.clamp(0, 1 << 31);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// The time left, as "−1:23". Blank while the length is not known yet
/// (still loading, or a restored place past it), not a misleading "−0:00".
String fmtLeft(Duration len, Duration pos) => len <= Duration.zero || pos > len ? '' : '−${fmtDur(len - pos)}';

String fmtMinutes(double m) {
  if (m >= 120) return '${(m / 60).toStringAsFixed(m >= 600 ? 0 : 1)} h';
  return '${m.round()} min';
}

String fmtBytes(int b) {
  if (b > 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
  if (b > 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  return '${(b / 1024).round()} KB';
}

/// Gradient card art with an eight-pointed star lattice.
class Art extends StatelessWidget {
  final Object seed;
  final Widget? child;
  final BorderRadius radius;
  final EdgeInsetsGeometry padding;
  final List<Color>? colors; // overrides the colours picked from [seed]

  /// How strongly the star lattice shows; 0 hides it.
  final double pattern;

  /// The lattice: one star every [cell] px, each two squares of side
  /// 2×[star], drawn [stroke] px wide.
  final double cell, star, stroke;

  /// A hairline drawn over the edge, or none.
  final Color? border;

  /// Where the gradient starts and ends.
  final AlignmentGeometry begin, end;
  const Art({
    super.key,
    required this.seed,
    this.child,
    this.radius = const BorderRadius.all(Radius.circular(22)),
    this.padding = EdgeInsets.zero,
    this.colors,
    this.pattern = 0.09,
    this.cell = 56,
    this.star = 12,
    this.stroke = 1,
    this.border,
    this.begin = Alignment.topLeft,
    this.end = Alignment.bottomRight,
  });

  @override
  Widget build(BuildContext context) {
    final c = colors ?? artFor(seed);
    final art = ClipRRect(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(begin: begin, end: end, colors: c)),
        child: CustomPaint(
          painter: pattern <= 0 ? null : _StarLattice(pattern, cell, star, stroke),
          child: Padding(padding: padding, child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: child ?? const SizedBox())),
        ),
      ),
    );
    if (border == null) return art;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(borderRadius: radius, border: Border.all(color: border!)),
      child: art,
    );
  }
}

class _StarLattice extends CustomPainter {
  final double alpha, step, r, stroke;
  _StarLattice(this.alpha, this.step, this.r, this.stroke);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withValues(alpha: alpha);
    for (var y = 0.0; y < size.height + step; y += step) {
      for (var x = 0.0; x < size.width + step; x += step) {
        _star(canvas, Offset(x + step / 2, y + step / 2), r, p);
      }
    }
  }

  void _star(Canvas c, Offset o, double r, Paint p) {
    final sq = Rect.fromCenter(center: o, width: r * 2, height: r * 2);
    c.drawRect(sq, p);
    c.save();
    c.translate(o.dx, o.dy);
    c.rotate(math.pi / 4);
    c.drawRect(Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 2), p);
    c.restore();
  }

  @override
  bool shouldRepaint(covariant _StarLattice old) => old.alpha != alpha || old.step != step || old.r != r || old.stroke != stroke;
}

/// Ayah or surah number inside an eight-pointed star.
class StarNumber extends StatelessWidget {
  final int n;
  final double size;
  final Color? color; // the star's outline
  final bool showNumber;
  const StarNumber(this.n, {super.key, this.size = 38, this.color, this.showNumber = true});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _StarOutline(color ?? c.gold.withValues(alpha: 0.75)),
        child: showNumber
            ? Center(
                child: Text('$n', style: T.ui(size * 0.32, w: FontWeight.w700, color: c.fg).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              )
            : null,
      ),
    );
  }
}

class _StarOutline extends CustomPainter {
  final Color color;
  _StarOutline(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = color;
    final r = size.width * 0.3;
    final o = size.center(Offset.zero);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: o, width: r * 2, height: r * 2), const Radius.circular(2)), p);
    canvas.save();
    canvas.translate(o.dx, o.dy);
    canvas.rotate(math.pi / 4);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 2), const Radius.circular(2)), p);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StarOutline old) => old.color != color;
}

/// Reciter photo (cached on the device), falling back to a monogram.
class ReciterAvatar extends StatelessWidget {
  final Reciter reciter;
  final double size;
  final double? radius;
  const ReciterAvatar(this.reciter, {super.key, this.size = 44, this.radius});

  @override
  Widget build(BuildContext context) {
    final r0 = BorderRadius.circular(radius ?? size / 2);
    if (reciter.voices.length >= 2) {
      // A recording by two reciters: half of each photo.
      return ClipRRect(
        borderRadius: r0,
        child: SizedBox(
          width: size,
          height: size,
          child: Row(children: [
            for (final (i, id) in reciter.voices.take(2).indexed) ...[
              if (i > 0) Container(width: 1.5, color: Colors.white),
              Expanded(
                child: ClipRect(
                  child: OverflowBox(maxWidth: size, minWidth: size, child: ReciterAvatar(reciterById(id), size: size, radius: 0)),
                ),
              ),
            ],
          ]),
        ),
      );
    }
    final repo = context.watch<QuranRepository>();
    final sync = context.read<OfflineSync>();
    final local = sync.photoPath(reciter.id);
    final url = repo.profileOf(reciter)?.imageUrl;
    final r = r0;
    Widget fallback() => _Monogram(reciter, size);
    Widget img;
    if (local != null && !kIsWeb) {
      img = Image.file(File(local), width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback());
    } else if (url != null) {
      img = Image.network(url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * 3).round(),
          errorBuilder: (_, _, _) => fallback(),
          frameBuilder: (_, child, frame, sync) => frame == null && !sync ? fallback() : child);
      if (!kIsWeb) sync.cachePhoto(reciter.id).catchError((_) {});
    } else {
      img = fallback();
    }
    return ClipRRect(borderRadius: r, child: SizedBox(width: size, height: size, child: img));
  }
}

class _Monogram extends StatelessWidget {
  final Reciter r;
  final double size;
  const _Monogram(this.r, this.size);
  @override
  Widget build(BuildContext context) {
    final c = artFor(r.id);
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(colors: c, begin: Alignment.topLeft, end: Alignment.bottomRight)),
      // Scaled down to the box, so a large text size cannot spill the
      // initials out of a small avatar.
      child: Padding(
        padding: EdgeInsets.all(size * 0.14),
        child: Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(r.initials, maxLines: 1, style: T.display(size * 0.3, w: FontWeight.w700, color: Colors.white))),
        ),
      ),
    );
  }
}

/// Opens the script sheet. Always reads "Script", with the chosen one beside
/// it, so it is clear what the button changes.
class ScriptChip extends StatelessWidget {
  final VoidCallback onTap;
  const ScriptChip({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) =>
      PickerChip(label: 'Script', icon: Icons.menu_book_rounded, value: context.watch<Settings>().script.short, onTap: onTap);
}

/// A gold chip that opens a picker: its name, then the current choice.
class PickerChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final String? value;
  final VoidCallback onTap;
  const PickerChip({super.key, required this.label, required this.icon, this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Material(
      color: c.goldWash,
      shape: StadiumBorder(side: BorderSide(color: c.gold.withValues(alpha: 0.4))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15, color: c.gold),
            const SizedBox(width: 6),
            Text(label, style: T.ui(13, w: FontWeight.w700, color: c.gold)),
            if (value != null) ...[const SizedBox(width: 6), Text(value!, style: T.ui(12, w: FontWeight.w600, color: c.fg2))],
            Icon(Icons.expand_more_rounded, size: 16, color: c.gold),
          ]),
        ),
      ),
    );
  }
}

class OvChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool urdu;
  final Widget? leading, trailing;
  final Color? tint;
  const OvChip(this.label, {super.key, this.selected = false, this.onTap, this.urdu = false, this.leading, this.trailing, this.tint});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final bg = tint != null ? c.goldWash : selected ? c.fg : c.raised;
    final fg = tint ?? (selected ? c.bg : c.fg2);
    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: tint != null ? Colors.transparent : selected ? c.fg : c.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        // No alignment here: an aligned box grows to the full width a Wrap
        // offers, so every chip would take a whole line.
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          // A chip in a crowded row shrinks its label rather than overflow.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              if (leading != null) ...[leading!, const SizedBox(width: 6)],
              Text(label,
                  style: urdu
                      ? TextStyle(fontFamily: AppFonts.urdu, fontSize: 13, color: fg, height: 1.2)
                      : T.ui(13, w: FontWeight.w600, color: fg)),
              if (trailing != null) ...[const SizedBox(width: 4), trailing!],
            ]),
          ),
        ),
      ),
    );
  }
}

class GoldButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool expand;
  const GoldButton(this.label, {super.key, this.icon, this.onTap, this.expand = false});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Material(
      color: c.gold,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, color: c.goldInk, size: 22), const SizedBox(width: 8)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: c.goldInk))),
          ]),
        ),
      ),
    );
  }
}

class GhostButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool expand;
  final Color? color;
  const GhostButton(this.label, {super.key, this.icon, this.onTap, this.expand = false, this.color});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Material(
      color: c.raised,
      shape: StadiumBorder(side: BorderSide(color: c.line)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, size: 20, color: color ?? c.fg), const SizedBox(width: 8)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(14, w: FontWeight.w600, color: color ?? c.fg))),
          ]),
        ),
      ),
    );
  }
}

class RoundIcon extends StatelessWidget {
  final IconData? icon;

  /// A [LineIcons] path drawn in place of [icon].
  final String? line;
  final VoidCallback? onTap;
  final String tooltip;
  final double size;
  final Color? color;

  /// The glyph's size; 55% of [size] when null.
  final double? iconSize;
  const RoundIcon(IconData this.icon, {super.key, required this.tooltip, this.onTap, this.size = 40, this.color, this.iconSize}) : line = null;
  const RoundIcon.line(String this.line, {super.key, required this.tooltip, this.onTap, this.size = 40, this.color, this.iconSize}) : icon = null;
  @override
  Widget build(BuildContext context) {
    final glyph = iconSize ?? size * 0.55;
    return IconButton(
      onPressed: onTap == null
          ? null
          : () {
              Analytics.instance.tap(tooltip);
              onTap!();
            },
      tooltip: tooltip,
      iconSize: glyph,
      style: IconButton.styleFrom(minimumSize: Size(size, size), foregroundColor: color ?? context.ov.fg),
      icon: line != null ? LineIcon(line!, size: glyph) : Icon(icon),
    );
  }
}

/// Heart that adds a surah or a reciter to the favourites.
class FavButton extends StatelessWidget {
  final int? surah;
  final String? reciterId;
  final double size;
  final Color? color;
  final bool filled; // a round button with a background
  const FavButton.surah(int this.surah, {super.key, this.size = 46, this.color, this.filled = true}) : reciterId = null;
  const FavButton.reciter(String this.reciterId, {super.key, this.size = 30, this.color, this.filled = true}) : surah = null;

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final s = context.watch<Settings>();
    final on = surah != null ? s.isFavSurah(surah!) : s.isFavReciter(reciterId!);
    final icon = Icon(on ? Icons.favorite_rounded : Icons.favorite_border_rounded, size: size * 0.5, color: on ? const Color(0xFFE25B6A) : color ?? c.fg2);
    return Semantics(
      button: true,
      label: on ? 'Remove from favourites' : 'Add to favourites',
      child: Material(
        color: filled ? (on ? const Color(0x24E25B6A) : c.raised) : Colors.transparent,
        shape: CircleBorder(side: filled ? BorderSide(color: on ? const Color(0x66E25B6A) : c.line) : BorderSide.none),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            final added = surah != null ? s.toggleFavSurah(surah!) : s.toggleFavReciter(reciterId!);
            toast(context, added ? 'Added to favourites' : 'Removed from favourites');
          },
          child: SizedBox(width: size, height: size, child: Center(child: icon)),
        ),
      ),
    );
  }
}

/// How precisely a reciter's recitation is followed: word by word, ayah by
/// ayah, or a full surah with estimated ayahs.
class SyncBadge extends StatelessWidget {
  final Reciter reciter;
  final String? suffix;
  const SyncBadge(this.reciter, {super.key, this.suffix});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final exact = reciter.hasWordSync || reciter.hasAyahSync;
    final text = reciter.hasWordSync
        ? 'Word-exact timing'
        : reciter.hasAyahSync
            ? 'Ayah-exact timing'
            : 'Full surah only · no ayah timings';
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: exact ? c.emeraldWash : c.raised, borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(exact ? Icons.check_rounded : Icons.graphic_eq_rounded, size: 13, color: exact ? c.emerald : c.fg3),
        const SizedBox(width: 5),
        Flexible(
          child: Text('$text${suffix ?? ''}',
              overflow: TextOverflow.ellipsis, style: T.ui(11.5, w: FontWeight.w700, color: exact ? c.emerald : c.fg3)),
        ),
      ]),
    );
  }
}

/// A section heading, 20px in from both edges: 20px above the title, 10px
/// below it. With [onAction] the action is a gold link (such as "See all");
/// without it, a quiet note such as a count.
class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;

  /// What a screen reader says for the link; "[action]: [title]" when null.
  final String? actionLabel;
  const SectionTitle(this.title, {super.key, this.action, this.onAction, this.actionLabel});

  static const _above = 20.0, _below = 10.0;

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final link = action != null && onAction != null;
    // The link takes the heading's whole height, the space above and below
    // the title included, so its tap area stays about 48px tall; its own 12px
    // side padding brings its text to 20px from the edge.
    return Padding(
      padding: EdgeInsets.only(left: 20, right: link ? 8 : 20),
      child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: _above, bottom: _below),
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.display(17, w: FontWeight.w700, color: c.fg).copyWith(height: 1.2)),
          ),
        ),
        if (action != null)
          onAction == null
              ? Text(action!, style: T.ui(13, w: FontWeight.w600, color: c.fg3))
              : TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: c.gold,
                    padding: const EdgeInsets.fromLTRB(12, _above, 12, _below),
                    minimumSize: const Size(48, 0),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  // "See all" alone does not say which list it opens.
                  child: Text(action!, semanticsLabel: actionLabel ?? '${action!}: $title', style: T.ui(13, w: FontWeight.w700, color: c.gold)),
                ),
      ]),
    );
  }
}

class Label extends StatelessWidget {
  final String text;
  final EdgeInsetsGeometry padding;
  const Label(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(0, 18, 0, 10)});
  @override
  Widget build(BuildContext context) => Padding(padding: padding, child: Text(text.toUpperCase(), style: T.label(context.ov.fg3)));
}

/// A spinner that, after a few seconds, says it is still working. On some
/// networks the first request waits half a minute for an address.
class LoadingSpinner extends StatefulWidget {
  final Color? color;
  final double strokeWidth;
  const LoadingSpinner({super.key, this.color, this.strokeWidth = 2});
  @override
  State<LoadingSpinner> createState() => _LoadingSpinnerState();
}

class _LoadingSpinnerState extends State<LoadingSpinner> {
  static const _after = Duration(seconds: 8);
  bool _slow = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_after, () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      CircularProgressIndicator(color: widget.color, strokeWidth: widget.strokeWidth),
      if (_slow)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text('Still loading · the connection is slow',
              textAlign: TextAlign.center, style: T.ui(12.5, color: c.fg3)),
        ),
    ]);
  }
}

/// Segmented control.
class Segmented<V> extends StatelessWidget {
  final List<(V, String)> options;
  final V value;
  final ValueChanged<V> onChanged;
  const Segmented({super.key, required this.options, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line)),
      child: Row(children: [
        for (final o in options)
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(o.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: o.$1 == value ? c.fg : Colors.transparent, borderRadius: BorderRadius.circular(10)),
                child: Text(o.$2,
                    textAlign: TextAlign.center,
                    style: T.ui(12.5, w: FontWeight.w700, color: o.$1 == value ? c.bg : c.fg2, height: 1.1)),
              ),
            ),
          ),
      ]),
    );
  }
}

/// The room a screen on top keeps at the bottom for its own controls (the
/// listen screen sets it), so toasts float above them rather than over them.
double Function()? toastClearance;

/// [bottom] lifts the toast that far above the safe area; by default it
/// clears [toastClearance].
void toast(BuildContext context, String msg, {double? bottom}) {
  final lift = bottom ?? toastClearance?.call() ?? 0;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(milliseconds: 2200),
      behavior: lift > 0 ? SnackBarBehavior.floating : null,
      margin: lift > 0 ? EdgeInsets.fromLTRB(15, 5, 15, lift) : null,
    ));
}

/// [name]: what the statistics call it, when the title has a name in it.
Future<R?> showOvSheet<R>(BuildContext context, {required String title, String? name, required WidgetBuilder builder, bool scroll = true}) {
  return showModalBottomSheet<R>(
    context: context,
    routeSettings: RouteSettings(name: 'sheet ${Analytics.label(name ?? title)}'),
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88, maxWidth: 640),
    builder: (ctx) {
      final c = ctx.ov;
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 8, 6),
          child: Row(children: [
            Expanded(child: Text(title, style: T.display(20, w: FontWeight.w700, color: c.fg))),
            RoundIcon(Icons.close_rounded, tooltip: 'Close', onTap: () => Navigator.pop(ctx)),
          ]),
        ),
        Flexible(
          child: scroll
              ? SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), child: builder(ctx))
              : Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 0), child: builder(ctx)),
        ),
      ]);
    },
  );
}
