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

/// The menu for one ayah: Bookmark, Tafseer, Share and Memorise (and, with
/// an estimated place, Play from here), in a card that points at the ayah. It opens under the ayah, or above it when there
/// is no room below.
void showAyahMenu(BuildContext context, {required int surah, required int ayah, required GlobalKey anchor}) {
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
  final int surah, ayah;
  final BuildContext host;
  final VoidCallback onClose;
  const _AyahMenuLayer({required this.anchor, required this.area, required this.surah, required this.ayah, required this.host, required this.onClose});

  @override
  State<_AyahMenuLayer> createState() => _AyahMenuLayerState();
}

class _AyahMenuLayerState extends State<_AyahMenuLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 170))..forward();
  bool _closing = false;

  static const _w = 300.0, _h = 76.0, _playH = 46.0;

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
    final below = widget.anchor.bottom + 12 + h < widget.area.bottom - pad.bottom - 150;
    final top = below ? widget.anchor.bottom + 10 : math.max(pad.top + 8, widget.anchor.top - 10 - h);
    final left = (widget.anchor.center.dx - _w / 2).clamp(12.0, widget.area.width - _w - 12);
    final arrowX = (widget.anchor.center.dx - left).clamp(24.0, _w - 24);
    final s = context.watch<Settings>();
    final marked = s.bookmarkOf(widget.surah, widget.ayah) != null;
    final host = widget.host;
    final items = <(IconData, String, VoidCallback)>[
      (marked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, marked ? 'Bookmarked' : 'Bookmark', () => onBookmarkTap(host, widget.surah, widget.ayah)),
      (Icons.article_outlined, 'Tafseer', () => showTafsirSheet(host, widget.surah, widget.ayah)),
      (Icons.ios_share_rounded, 'Share', () => shareAyah(host, widget.surah, widget.ayah)),
      (
        Icons.repeat_on_rounded,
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
    return Stack(children: [
      Positioned.fill(
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close, child: const SizedBox.expand()),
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
              Material(
                color: c.raised,
                elevation: 12,
                shadowColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.gold.withValues(alpha: 0.35))),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (about)
                    InkWell(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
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
                  SizedBox(
                    height: _h,
                    child: Row(children: [
                      for (final (icon, label, act) in items)
                        Expanded(
                          child: Semantics(
                            button: true,
                            label: label,
                            excludeSemantics: true,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _close(act),
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Icon(icon, size: 22, color: c.gold),
                                const SizedBox(height: 7),
                                Text(label, style: T.ui(11.5, w: FontWeight.w700, color: c.fg)),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ]),
              ),
              Positioned(
                left: arrowX - 7,
                top: below ? -6.5 : null,
                bottom: below ? null : -6.5,
                child: Transform.rotate(
                  angle: math.pi / 4,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: c.raised,
                      border: Border(
                        left: below ? BorderSide(color: c.gold.withValues(alpha: 0.35)) : BorderSide.none,
                        top: below ? BorderSide(color: c.gold.withValues(alpha: 0.35)) : BorderSide.none,
                        right: below ? BorderSide.none : BorderSide(color: c.gold.withValues(alpha: 0.35)),
                        bottom: below ? BorderSide.none : BorderSide(color: c.gold.withValues(alpha: 0.35)),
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
