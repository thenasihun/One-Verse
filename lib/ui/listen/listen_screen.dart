import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/downloads.dart';
import '../../state/analytics.dart';
import '../../state/playback.dart';
import '../../state/settings.dart';
import '../sheets.dart';
import '../widgets/common.dart';
import '../widgets/line_icon.dart';
import 'ayah_list_view.dart';
import 'dock.dart';
import 'focus_view.dart';
import 'player_view.dart';
import 'view_switch.dart';

export 'view_switch.dart' show ListenView;

/// Player, Ayah list and Focus window on one screen, switched at the top.
/// Closing it (the arrow, a swipe down on the top bar, or Back) returns to
/// where it was opened from.
class ListenScreen extends StatefulWidget {
  final ListenView view;

  /// The surah the ayah list opens on; the one playing when null.
  final int? surah;
  final int? scrollToAyah;
  const ListenScreen({super.key, this.view = ListenView.player, this.surah, this.scrollToAyah});

  @override
  State<ListenScreen> createState() => _ListenScreenState();
}

class _ListenScreenState extends State<ListenScreen> {
  late ListenView view = widget.view;
  late int listSurah = widget.surah ?? context.read<Playback>().surah;
  late int? _scrollTo = widget.scrollToAyah;
  double _pull = 0;

  // Toasts float above the controls of the listen screen on top.
  static final _open = <_ListenScreenState>[];

  static double _clearance() {
    for (final s in _open.reversed) {
      final l = s._lift();
      if (l != null) return l;
    }
    return 0;
  }

  /// How far above the safe area the bottom controls reach; null when this
  /// screen is covered by another page.
  double? _lift() {
    if (!mounted || !TickerMode.getValuesNotifier(context).value.enabled) return null;
    double? top;
    void visit(Element e) {
      if (e.widget is CompactPlayer || e.widget is PlayerDock) {
        final box = e.renderObject;
        if (box is RenderBox && box.attached && box.hasSize) {
          final y = box.localToGlobal(Offset.zero).dy;
          top = top == null ? y : (y < top! ? y : top);
        }
        return;
      }
      e.visitChildren(visit);
    }

    context.visitChildElements(visit);
    if (top == null) return null;
    final base = MediaQuery.sizeOf(context).height - MediaQuery.viewPaddingOf(context).bottom;
    return (base - top! + 8).clamp(0.0, base / 2);
  }

  @override
  void initState() {
    super.initState();
    _open.add(this);
    toastClearance = _clearance;
  }

  @override
  void dispose() {
    _open.remove(this);
    if (_open.isEmpty && toastClearance == _clearance) toastClearance = null;
    super.dispose();
  }

  void _switch(ListenView v) {
    final pb = context.read<Playback>();
    if (v == ListenView.list) {
      // The list shows the recitation it is switched from.
      if (pb.hasSession) listSurah = pb.surah;
      _scrollTo = null;
    } else if (listSurah != pb.surah || !pb.hasSession) {
      // From the list of another surah, when nothing else is playing: the
      // player opens on that surah, ready to play.
      if (!pb.playing) pb.play(listSurah, autoplay: false);
    }
    setState(() => view = v);
    Analytics.instance.screen('listen_${v.name}');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final seed = view == ListenView.list ? listSurah : pb.surah;
    final art = artFor(seed);
    final body = switch (view) {
      ListenView.player => const PlayerView(),
      ListenView.list => AyahListView(
          surah: listSurah,
          scrollToAyah: _scrollTo,
          onSurah: (n) => setState(() {
            listSurah = n;
            _scrollTo = null;
          }),
        ),
      ListenView.focus => const FocusView(),
    };
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.56],
            colors: [Color.lerp(art[0], c.bg, view == ListenView.player ? 0.45 : 0.62)!, c.bg],
          ),
        ),
        child: SafeArea(
          bottom: false,
          // The top bar over the view, so the name a long press shows on
          // the switch is not covered by the card under it.
          child: Stack(children: [
            Positioned.fill(
              top: 64,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a), child: child),
                ),
                child: KeyedSubtree(key: ValueKey(view), child: body),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 64,
              child: GestureDetector(
                // Pull the top bar down to close, from anywhere on it.
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) => _pull += d.delta.dy,
                onVerticalDragEnd: (d) {
                  if (_pull > 70 || (d.primaryVelocity ?? 0) > 700) Navigator.maybePop(context);
                  _pull = 0;
                },
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  // As wide on both sides, so the switch sits in the middle.
                  child: Row(children: [
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: IconButton(
                        tooltip: 'Close',
                        padding: EdgeInsets.zero,
                        style: IconButton.styleFrom(minimumSize: const Size(44, 44), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () => Navigator.maybePop(context),
                        icon: LineIcon(LineIcons.chevronDown, size: 26, color: c.fg),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Center(child: ViewSwitch(value: view, onChanged: _switch))),
                    const SizedBox(width: 8),
                    _SavedButton(surah: seed),
                    const SizedBox(width: 12),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Saved offline (green), saving (its progress), or a cloud to download.
class _SavedButton extends StatelessWidget {
  final int surah;
  const _SavedButton({required this.surah});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final s = context.watch<Settings>();
    final dl = context.watch<Downloads>();
    // Nothing to save: the chosen reciter did not record it, and no voice
    // of the recording stands in.
    if (!s.reciter.has(surah) && Playback.standInFor(s.reciter, surah) == null) return const SizedBox(width: 44);
    final saved = dl.recordFor(surah, s.reciterId) != null;
    final job = dl.jobFor(surah, s.reciterId);
    return Tooltip(
      message: saved ? 'Saved offline' : job != null ? 'Downloading' : 'Download',
      child: InkResponse(
        radius: 24,
        onTap: () => showDownloadSheet(context, surah),
        child: SizedBox(
          width: 44,
          height: 44,
          child: job != null
              ? ValueListenableBuilder<double>(
                  valueListenable: job.progress,
                  builder: (_, v, _) => Padding(padding: const EdgeInsets.all(12), child: CircularProgressIndicator(value: v, strokeWidth: 2.4, color: c.emerald)),
                )
              : Icon(saved ? Icons.cloud_done_outlined : Icons.cloud_download_outlined, color: saved ? c.emerald : c.fg),
        ),
      ),
    );
  }
}
