import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../state/playback.dart';
import '../../state/settings.dart';
import '../sheets.dart';
import '../study.dart';
import '../widgets/common.dart';
import '../widgets/line_icon.dart';

/// The menu for one ayah: Bookmark, Tafseer, Share and Memorise (and, with
/// an estimated place, Play from here), in a card that points at the ayah,
/// which gets a faint gold ring while it is open. It opens under the ayah,
/// or above it when there is no room below. [clearBelow] is what the
/// screen keeps at its foot (its dock, say), which the menu does not cover.
void showAyahMenu(BuildContext context, {required int surah, required int ayah, required GlobalKey anchor, double clearBelow = 150}) {
  final box = anchor.currentContext?.findRenderObject() as RenderBox?;
  final overlay = Overlay.of(context);
  final overlayBox = overlay.context.findRenderObject() as RenderBox?;
  if (box == null || overlayBox == null || !box.attached) return;
  final topLeft = box.localToGlobal(Offset.zero, ancestor: overlayBox);
  final rect = topLeft & box.size;
  HapticFeedback.selectionClick();
  // A route of its own, so the Back button closes the menu and not the
  // screen under it.
  Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (ctx, _, _) => _AyahMenuLayer(
      anchor: rect,
      area: Offset.zero & overlayBox.size,
      clearBelow: clearBelow,
      surah: surah,
      ayah: ayah,
      host: context,
      onClose: () {
        if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
      },
    ),
  ));
}

class _AyahMenuLayer extends StatefulWidget {
  final Rect anchor, area;
  final double clearBelow;
  final int surah, ayah;
  final BuildContext host;
  final VoidCallback onClose;
  const _AyahMenuLayer(
      {required this.anchor, required this.area, required this.clearBelow, required this.surah, required this.ayah, required this.host, required this.onClose});

  @override
  State<_AyahMenuLayer> createState() => _AyahMenuLayerState();
}

class _AyahMenuLayerState extends State<_AyahMenuLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 170))..forward();
  bool _closing = false;

  // Four 70 × 56 buttons, 2 apart, in 5 of padding and a 1 border.
  static const _item = 70.0, _itemH = 56.0, _gap = 2.0, _pad = 5.0;
  static const _w = 4 * _item + 3 * _gap + 2 * _pad + 2, _h = _itemH + 2 * _pad + 2, _playH = 46.0;

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  Future<void> _close([VoidCallback? then]) async {
    if (_closing) return;
    _closing = true;
    await _a.reverse();
    widget.onClose();
    then?.call();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pad = MediaQuery.paddingOf(context);
    // Without ayah timings the place is estimated: it can still start about
    // here in the surah that is loaded.
    final pb = widget.host.read<Playback>();
    final about = pb.estimated && pb.surah == widget.surah;
    final h = _h + (about ? _playH : 0);
    final below = widget.anchor.bottom + 12 + h < widget.area.bottom - pad.bottom - widget.clearBelow;
    final top = below ? widget.anchor.bottom + 10 : math.max(pad.top + 8, widget.anchor.top - 10 - h);
    final left = (widget.anchor.center.dx - _w / 2).clamp(12.0, widget.area.width - _w - 12);
    final arrowX = (widget.anchor.center.dx - left).clamp(24.0, _w - 24);
    final s = context.watch<Settings>();
    final marked = s.bookmarkOf(widget.surah, widget.ayah) != null;
    final host = widget.host;
    // A bookmarked ayah's bookmark is filled.
    final items = <(String, String, VoidCallback)>[
      (LineIcons.bookmark, marked ? 'Bookmarked' : 'Bookmark', () => onBookmarkTap(host, widget.surah, widget.ayah)),
      (LineIcons.tafseer, 'Tafseer', () => showTafsirSheet(host, widget.surah, widget.ayah)),
      (LineIcons.share, 'Share', () => shareAyah(host, widget.surah, widget.ayah)),
      (
        LineIcons.memorise,
        'Memorise',
        () async {
          final pb = host.read<Playback>();
          if (!pb.ayahWise) return toast(host, Playback.noAyahReason(pb.reciter));
          // The loop starts from this ayah.
          if (pb.surah != widget.surah || pb.ayah != widget.ayah) await pb.playAyah(widget.surah, widget.ayah);
          if (host.mounted) showLoopSheet(host);
        }
      ),
    ];
    final edge = c.gold.withValues(alpha: 0.4);
    return Stack(children: [
      Positioned.fill(
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close, child: const SizedBox.expand()),
      ),
      // The ayah the menu is for, ringed.
      Positioned.fromRect(
        rect: widget.anchor.inflate(4),
        child: IgnorePointer(
          child: FadeTransition(
            opacity: _a,
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: c.gold.withValues(alpha: 0.08), width: 4)),
            ),
          ),
        ),
      ),
      Positioned(
        left: left,
        top: top,
        width: _w,
        child: FadeTransition(
          opacity: _a,
          child: ScaleTransition(
            scale: Tween(begin: 0.92, end: 1.0).animate(CurvedAnimation(parent: _a, curve: Curves.easeOutCubic)),
            alignment: Alignment(((arrowX / _w) * 2 - 1).toDouble(), below ? -1 : 1),
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 25, offset: Offset(0, 14))],
                ),
                child: Material(
                  color: c.raised2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: edge)),
                  clipBehavior: Clip.antiAlias,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (about)
                      InkWell(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                        onTap: () => _close(() => pb.seekToAboutAyah(widget.ayah)),
                        child: Container(
                          height: _playH,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
                          child: Row(children: [
                            Icon(Icons.play_arrow_rounded, size: 22, color: c.gold),
                            const SizedBox(width: 8),
                            Text('Play from here (about)', style: T.ui(13, w: FontWeight.w700, color: c.fg)),
                          ]),
                        ),
                      ),
                    // The border is drawn inside the padding: 1 more for it.
                    Padding(
                      padding: const EdgeInsets.all(_pad + 1),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        for (final (icon, label, act) in items)
                          Semantics(
                            button: true,
                            label: label,
                            excludeSemantics: true,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _close(act),
                              child: SizedBox(
                                width: _item,
                                height: _itemH,
                                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  LineIcon(icon, size: 20, color: c.gold, fill: marked && icon == LineIcons.bookmark),
                                  const SizedBox(height: 4),
                                  FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: T.ui(11, w: FontWeight.w700, color: c.fg))),
                                ]),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  ]),
                ),
              ),
              // The point, centred on the edge that faces the ayah.
              Positioned(
                left: arrowX - 6,
                top: below ? -6 : null,
                bottom: below ? null : -6,
                child: Transform.rotate(
                  angle: math.pi / 4,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: c.raised2,
                      border: Border(
                        left: below ? BorderSide(color: edge) : BorderSide.none,
                        top: below ? BorderSide(color: edge) : BorderSide.none,
                        right: below ? BorderSide.none : BorderSide(color: edge),
                        bottom: below ? BorderSide.none : BorderSide(color: edge),
                      ),
                    ),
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
