import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../state/playback.dart';
import '../../state/settings.dart';
import '../sheets.dart';
import '../widgets/common.dart';
import '../widgets/quran_text.dart';
import 'ayah_menu.dart';
import 'dock.dart';
import '../playlists_screen.dart' show showSurahPicker;
import 'player_view.dart';

/// A surah as a list of ayah cards that follows the recitation: the list keeps
/// the current ayah in view and scrolls through a long ayah as it is recited.
/// Tapping another ayah plays from it; the ayah being recited, or its "…",
/// opens its menu.
class AyahListView extends StatefulWidget {
  final int surah;
  final int? scrollToAyah;

  /// The next surah started by itself: the list turns to it.
  final ValueChanged<int> onSurah;
  const AyahListView({super.key, required this.surah, this.scrollToAyah, required this.onSurah});
  @override
  State<AyahListView> createState() => _AyahListViewState();
}

class _AyahListViewState extends State<AyahListView> with SingleTickerProviderStateMixin {
  final controller = ScrollController();
  final keys = <int, GlobalKey>{};
  late final Ticker _ticker;
  bool follow = true;
  bool _heardHere = false;
  bool showPill = false;
  int? _jumpTo;
  Future<_Data>? _future;
  String? _futureKey;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _tick())..start();
    final pb = context.read<Playback>();
    // Without ayah timings the list opens at the estimated ayah, or at the
    // top when there is no estimate.
    _jumpTo = widget.scrollToAyah ?? (pb.hasSession && pb.surah == widget.surah && _follows(pb) ? pb.ayah : null);
  }

  @override
  void didUpdateWidget(AyahListView old) {
    super.didUpdateWidget(old);
    if (old.surah != widget.surah) {
      keys.clear();
      _future = null;
      _heardHere = false;
      _jumpTo = widget.scrollToAyah;
      if (controller.hasClients) controller.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    controller.dispose();
    super.dispose();
  }

  Future<_Data> _load(QuranRepository repo, Settings s) async {
    final verses = await repo.words(widget.surah);
    List<String>? tr;
    try {
      tr = await repo.translation(s.translationId, widget.surah);
    } catch (e) {
      debugPrint('Ayah list translation: $e'); // the surah opens without the translation
    }
    return _Data(verses, tr);
  }

  GlobalKey _key(int a) => keys.putIfAbsent(a, GlobalKey.new);

  /// The list follows the ayah being recited, or its estimate.
  static bool _follows(Playback pb) => pb.ayahWise || pb.estimated;

  static const _headerPad = 8.0;

  (double, double)? _offsetOf(int a) {
    final ctx = keys[a]?.currentContext;
    if (ctx == null) return null;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return null;
    final reveal = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
    return (reveal - _headerPad, box.size.height);
  }

  double _estimate(int a) {
    final mounted = [for (final e in keys.entries) if (_offsetOf(e.key) != null) e.key]..sort();
    if (mounted.isEmpty) return a * 180.0;
    final first = mounted.first, last = mounted.last;
    final o1 = _offsetOf(first)!.$1;
    final avg = last > first ? (_offsetOf(last)!.$1 - o1) / (last - first) : 180.0;
    return o1 + (a - first) * avg;
  }

  void _tick() {
    if (!controller.hasClients) return;
    final pb = context.read<Playback>();
    final pos = controller.position;
    double? target;
    var smooth = true;
    if (_jumpTo != null) {
      final o = _offsetOf(_jumpTo!);
      if (o == null) {
        controller.jumpTo(_estimate(_jumpTo!).clamp(0, pos.maxScrollExtent));
        return;
      }
      target = o.$1 - 40;
      smooth = false;
      _jumpTo = null;
    } else if (follow && pb.playing && pb.surah == widget.surah && _follows(pb)) {
      final o = _offsetOf(pb.ayah);
      if (o == null) {
        controller.jumpTo(_estimate(pb.ayah).clamp(0, pos.maxScrollExtent));
        return;
      }
      final room = pos.viewportDimension - _headerPad - 24;
      final h = o.$2;
      final p = pb.ayahProgress.value;
      target = h > room ? o.$1 + (h - room) * ((p - 0.06) / 0.88).clamp(0.0, 1.0) : o.$1 - math.min(60.0, (room - h) * 0.18);
    }
    if (target == null) return;
    target = target.clamp(0.0, pos.maxScrollExtent);
    final d = target - pos.pixels;
    if (d.abs() < 0.6) return;
    controller.jumpTo(smooth ? pos.pixels + d * (d.abs() > 400 ? 0.22 : 0.085) : target);
  }

  bool _onScroll(ScrollNotification n) {
    final pb = context.read<Playback>();
    final user = (n is ScrollStartNotification && n.dragDetails != null) || (n is UserScrollNotification && n.direction != ScrollDirection.idle);
    // With no ayah timing at all the list does not follow: no "Back to ayah".
    if (user && pb.surah == widget.surah && pb.playing && _follows(pb) && follow) {
      setState(() {
        follow = false;
        showPill = true;
      });
    }
    return false;
  }

  void _resumeFollow() => setState(() {
        follow = true;
        showPill = false;
      });

  void _goTo(int a) {
    final pb = context.read<Playback>();
    // With an estimated place the audio stays put: the list stops following
    // until "Back to about ayah".
    final keep = pb.estimated && pb.surah == widget.surah && pb.playing;
    setState(() {
      _jumpTo = a;
      follow = !keep;
      showPill = keep;
    });
    if (pb.surah == widget.surah && pb.hasSession && pb.ayahWise) pb.seekToAyah(a, autoplay: pb.playing);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final repo = context.read<QuranRepository>();
    final settings = context.watch<Settings>();
    final pb = context.watch<Playback>();
    final info = repo.surah(widget.surah);
    final key = '${widget.surah}|${settings.translationId}';
    if (_future == null || _futureKey != key) {
      _futureKey = key;
      _future = _load(repo, settings);
    }
    final here = pb.hasSession && pb.surah == widget.surah;
    if (here && pb.playing && _follows(pb) && !follow && !showPill) showPill = true;
    // The next surah started by itself: follow it, like a book turning the page.
    if (here) _heardHere = true;
    if (_heardHere && follow && pb.surah == widget.surah + 1) {
      _heardHere = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSurah(pb.surah);
      });
    }

    return Column(children: [
      // The surah, then Go to ayah and the script and size.
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 10, 4),
        child: Row(children: [
          Text(info.nameArPlain, textDirection: TextDirection.rtl, style: T.kufi(24, color: c.gold).copyWith(height: 1.2)),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              button: true,
              label: '${info.nameEn}, open another surah',
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final n = await showSurahPicker(context, title: 'Open a surah', reciter: pb.settings.reciter, current: widget.surah);
                  if (n != null && n != widget.surah) widget.onSurah(n);
                },
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(info.nameEn, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w800, color: c.fg)),
                  Text('${info.ayahs} ayahs · ${info.place}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12, w: FontWeight.w600, color: c.fg3)),
                ]),
              ),
            ),
          ),
          RoundIcon(Icons.tag_rounded, tooltip: 'Go to ayah', size: 44, iconSize: 20, color: c.fg2, onTap: () => showJumpSheet(context, widget.surah, _goTo)),
          AaButton(onTap: () => showDisplaySheet(context)),
        ]),
      ),
      Expanded(
        child: Stack(children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: FutureBuilder<_Data>(
              future: _future,
              builder: (context, snap) {
                return CustomScrollView(controller: controller, slivers: [
                  if (here && !pb.ayahWise)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: NoteBanner(pb.estimated
                            ? '${pb.reciter.name} has no ayah timings: the list follows an estimate of where the recitation is.'
                            : '${pb.reciter.name}${pb.reciter.alsoReads != null ? ' with ${pb.reciter.alsoReads}' : ''} is playing. This recording has no ayah timings, '
                                'so the list does not follow it and no ayah is lit.'),
                      ),
                    ),
                  if (snap.hasError)
                    SliverToBoxAdapter(child: _Offline(onRetry: () => setState(() => _future = _load(repo, settings))))
                  else if (!snap.hasData)
                    const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(60), child: Center(child: LoadingSpinner())))
                  else ...[
                    if (widget.surah != 1 && widget.surah != 9)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: QuranText(
                            words: splitWords(bismillahByScript[settings.script]!),
                            script: settings.script,
                            fontSize: 22,
                            align: TextAlign.center,
                            color: c.gold,
                          ),
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                      sliver: SliverList.builder(
                        itemCount: snap.data!.verses.length,
                        itemBuilder: (_, i) {
                          final v = snap.data!.verses[i];
                          return _VerseCard(
                            key: _key(v.ayah),
                            surah: widget.surah,
                            verse: v,
                            translation: snap.data!.translation != null && i < snap.data!.translation!.length ? snap.data!.translation![i] : null,
                            edition: repo.translationById(settings.translationId),
                          );
                        },
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 40)),
                  ],
                ]);
              },
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 14,
            child: Center(
              child: AnimatedSlide(
                offset: showPill && !follow && _follows(pb) ? Offset.zero : const Offset(0, 3),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                child: Material(
                  color: c.fg,
                  shape: const StadiumBorder(),
                  elevation: 8,
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: _resumeFollow,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.arrow_downward_rounded, size: 17, color: c.bg),
                        const SizedBox(width: 8),
                        Text('Back to ${pb.estimated ? 'about ' : ''}ayah ${pb.ayah}', style: T.ui(13, w: FontWeight.w700, color: c.bg)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
      CompactPlayer(surah: widget.surah),
    ]);
  }
}

class _Data {
  final List<VerseText> verses;
  final List<String>? translation;
  const _Data(this.verses, this.translation);
}

/// "Aa": the script and the text size.
class AaButton extends StatelessWidget {
  final VoidCallback onTap;
  const AaButton({super.key, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Tooltip(
      message: 'Script and text size',
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox(width: 44, height: 44, child: Center(child: Text('Aa', style: T.ui(15, w: FontWeight.w800, color: c.fg2)))),
      ),
    );
  }
}

/// A short note with an info icon.
class NoteBanner extends StatelessWidget {
  final String text;
  const NoteBanner(this.text, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line2)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded, size: 20, color: c.gold),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: T.ui(13, w: FontWeight.w600, color: c.fg, height: 1.4))),
      ]),
    );
  }
}

class _VerseCard extends StatefulWidget {
  final int surah;
  final VerseText verse;
  final String? translation;
  final TranslationEdition edition;
  const _VerseCard({super.key, required this.surah, required this.verse, required this.translation, required this.edition});

  @override
  State<_VerseCard> createState() => _VerseCardState();
}

class _VerseCardState extends State<_VerseCard> {
  final _anchor = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final s = context.watch<Settings>();
    final pb = context.watch<Playback>();
    final a = widget.verse.ayah;
    final here = pb.hasSession && pb.surah == widget.surah && pb.ayah == a;
    final active = here && pb.ayahWise;
    // About here: the estimated place, marked softly, no words lit.
    final about = here && pb.estimated;
    final words = widget.verse.of(s.script);
    void menu() => showAyahMenu(context, surah: widget.surah, ayah: a, anchor: _anchor);
    // Only the word being recited is lit; the ones still to come keep the
    // text colour.
    Widget arabic(int h) =>
        QuranText(words: words, script: s.script, fontSize: s.arabicSize, ayahNumber: a, highlight: h < 0 && !pb.playing ? -2 : h, active: active, upcomingColor: c.fg);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        key: _anchor,
        color: active || about ? c.surface : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: active ? c.gold.withValues(alpha: 0.55) : about ? c.gold.withValues(alpha: 0.3) : c.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            // A recording without ayah timings cannot start at this ayah:
            // the tap offers what can be done with it instead.
            if (active || !pb.ayahWiseWith(pb.settings.reciter)) return menu();
            pb.playAyah(widget.surah, a);
          },
          onLongPress: menu,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // 32 high: the "…" button's tap area reaches past it.
              SizedBox(
                height: 32,
                child: Row(children: [
                  AyahBadge(a, lit: active),
                  const SizedBox(width: 8),
                  Text('${widget.surah}:$a', style: T.ui(12.5, w: FontWeight.w700, color: active ? c.gold : c.fg3)),
                  if (about) ...[
                    const SizedBox(width: 8),
                    Text('≈ now', style: T.ui(11.5, w: FontWeight.w700, color: c.gold.withValues(alpha: 0.8))),
                  ],
                  const Spacer(),
                  if (s.bookmarkOf(widget.surah, a) != null) Icon(Icons.bookmark_rounded, size: 18, color: c.gold),
                  SizedBox(
                    width: 48,
                    height: 32,
                    child: OverflowBox(
                      maxHeight: 48,
                      child: RoundIcon(Icons.more_horiz_rounded, tooltip: 'Ayah $a actions', size: 36, iconSize: 20, color: c.fg2, onTap: menu),
                    ),
                  ),
                ]),
              ),
              if (s.show != ShowMode.translation)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: active ? ValueListenableBuilder<int>(valueListenable: pb.word, builder: (_, h, _) => arabic(h)) : arabic(-2),
                ),
              if (s.show != ShowMode.arabic && widget.translation != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 8),
                  child: TranslationText(widget.translation!, widget.edition, size: s.translationSize, color: active ? c.fg : c.fg2),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Offline extends StatelessWidget {
  final VoidCallback onRetry;
  const _Offline({required this.onRetry});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(children: [
        Icon(Icons.cloud_off_rounded, size: 40, color: c.fg3),
        const SizedBox(height: 12),
        Text('This surah is not on your device yet', style: T.ui(16, w: FontWeight.w700, color: c.fg)),
        const SizedBox(height: 6),
        Text('Connect to the internet once. After that it stays available offline for at least 30 days.',
            textAlign: TextAlign.center, style: T.ui(13.5, color: c.fg2)),
        const SizedBox(height: 16),
        GhostButton('Try again', icon: Icons.refresh_rounded, onTap: onRetry),
      ]),
    );
  }
}
