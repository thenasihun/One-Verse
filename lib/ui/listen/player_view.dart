import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../state/playback.dart';
import '../../state/settings.dart';
import '../playlists_screen.dart' show showSurahPicker;
import '../study.dart';
import '../widgets/common.dart';
import '../widgets/quran_text.dart';
import '../widgets/surah_band.dart';
import 'ayah_menu.dart';
import 'ayah_seek.dart';
import 'dock.dart';

/// The reciter's photo with a white ring; a shared recording shows each
/// reciter's photo, overlapping.
class RecordingAvatar extends StatelessWidget {
  final Reciter reciter;
  final double size;
  const RecordingAvatar(this.reciter, {super.key, this.size = 58});

  @override
  Widget build(BuildContext context) {
    // A picture: the initials standing in for a photo keep to its size
    // whatever the text size, or they run under the next photo.
    Widget ring(Reciter r) => DecoratedBox(
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Padding(padding: const EdgeInsets.all(2), child: MediaQuery.withNoTextScaling(child: ReciterAvatar(r, size: size - 4))),
        );
    if (reciter.voices.isEmpty) return ring(reciter);
    final step = size * 0.72;
    return SizedBox(
      width: size + step * (reciter.voices.length - 1),
      height: size,
      child: Stack(children: [
        for (final (i, id) in reciter.voices.indexed) Positioned(left: step * i, child: ring(reciterById(id))),
      ]),
    );
  }
}

/// Picks another surah and plays it (playing on if the player was playing).
Future<void> pickSurah(BuildContext context) async {
  final pb = context.read<Playback>();
  final n = await showSurahPicker(context, title: 'Play a surah', reciter: pb.settings.reciter, current: pb.hasSession ? pb.surah : null);
  if (n != null && (n != pb.surah || !pb.hasSession)) await pb.play(n, autoplay: true);
}

/// "English: Ibrahim Walk" when the meaning is heard too.
String? translationVoiceLine(Settings s, Playback pb) {
  if (pb.mode != ListenMode.arabicTranslation) return null;
  final v = s.translationVoice;
  final lang = (v.language ?? '').split(' · ').first;
  return lang.isEmpty ? v.name : '$lang: ${v.name}';
}

/// Player A: the surah card, the ayah strip, the buttons and the ayah being
/// recited. Sliding up folds the card into a small tile, so the ayah gets
/// the screen.
class PlayerView extends StatefulWidget {
  const PlayerView({super.key});
  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  final _scroll = ScrollController();
  // Without ayah timings there is no ayah number on the card: it is shorter.
  static const _bigAyah = 338.0, _bigFull = 280.0, _small = 84.0;
  double _big = _bigAyah;

  /// Folded, the page goes on this much further, so the faded title passes
  /// under the tile and the strip sits just below it.
  static const _tuck = 16.0;

  /// Whether the card is folded all the way: the ayah then grows.
  final _folded = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _folded.value = _scroll.offset >= _big - _small - 0.5);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _folded.dispose();
    super.dispose();
  }

  bool _onEnd(ScrollEndNotification n) {
    final range = _big - _small + _tuck;
    final o = _scroll.hasClients ? _scroll.offset : 0.0;
    if (o > 0.5 && o < range - 0.5) {
      // Never stop half folded.
      Future.microtask(() {
        if (_scroll.hasClients) _scroll.animateTo(o < range / 2 ? 0 : range, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final pb = context.watch<Playback>();
    final c = context.ov;
    _big = pb.ayahWise ? _bigAyah : _bigFull;
    return Stack(children: [
      LayoutBuilder(
        builder: (context, box) => NotificationListener<ScrollEndNotification>(
          onNotification: _onEnd,
          child: CustomScrollView(controller: _scroll, slivers: [
            SliverPersistentHeader(pinned: true, delegate: _ArtHeader(big: _big, small: _small, surah: pb.surah, bg: c.bg)),
            SliverToBoxAdapter(
              child: ConstrainedBox(
                // Always room to fold the card, and no blank screen after it.
                constraints: BoxConstraints(minHeight: box.maxHeight - _small + _tuck),
                child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 110), child: _PlayerBody(scroll: _scroll, foldRange: _big - _small, folded: _folded)),
              ),
            ),
          ]),
        ),
      ),
      Positioned(
        left: 12,
        right: 12,
        bottom: 10 + MediaQuery.paddingOf(context).bottom,
        child: const PlayerDock(),
      ),
    ]);
  }
}

class _ArtHeader extends SliverPersistentHeaderDelegate {
  final double big, small;
  final int surah;
  final Color bg;
  _ArtHeader({required this.big, required this.small, required this.surah, required this.bg});

  @override
  double get maxExtent => big;
  @override
  double get minExtent => small;

  @override
  bool shouldRebuild(_ArtHeader o) => o.surah != surah || o.bg != bg || o.big != big;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / (big - small)).clamp(0.0, 1.0);
    final top = Color.lerp(artFor(surah)[0], bg, 0.45)!;
    final radius = BorderRadius.circular(24 - 2 * t);
    // Folded, the card is a tile a little wider than the card, raised over
    // what scrolls under it.
    final side = 20 - 8 * t;
    return Container(
      // Content passing under the folded tile is hidden by the page colour.
      color: Color.lerp(Colors.transparent, Color.lerp(top, bg, 0.22), t),
      padding: EdgeInsets.fromLTRB(side, 0, side, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: t > 0 ? [BoxShadow(color: Colors.black.withValues(alpha: 0.45 * t), blurRadius: 28, offset: Offset(0, 12 * t))] : null,
        ),
        position: DecorationPosition.background,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(borderRadius: radius, border: t > 0 ? Border.all(color: Colors.white.withValues(alpha: 0.14 * t)) : null),
          child: _ArtCard(t: t, cardHeight: big - 8, radius: radius),
        ),
      ),
    );
  }
}

class _ArtCard extends StatelessWidget {
  final double t; // 0 open, 1 folded
  final double cardHeight;
  final BorderRadius radius;
  const _ArtCard({required this.t, required this.cardHeight, required this.radius});

  @override
  Widget build(BuildContext context) {
    final pb = context.watch<Playback>();
    final s = context.watch<Settings>();
    final info = pb.info;
    final r = pb.leadVoice;
    final openOpacity = (1 - t * 1.7).clamp(0.0, 1.0);
    final foldOpacity = ((t - 0.45) / 0.55).clamp(0.0, 1.0);
    final meaning = translationVoiceLine(s, pb);
    final rec = pb.reciter;
    final sync = pb.mode == ListenMode.translation ? 'Meaning only' : rec.syncLabel;
    final white82 = Colors.white.withValues(alpha: 0.82);
    return Art(
      seed: pb.surah,
      radius: radius,
      // The folded tile is the card's colour alone.
      pattern: 0.09 * (1 - t),
      child: Stack(children: [
        if (openOpacity > 0)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: cardHeight,
            child: Opacity(
              opacity: openOpacity,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 34, 20, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  SurahBand(info: info),
                  // Who is heard, and how closely the screen follows it. The
                  // reciter is changed from the dock below, not here.
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        child: Row(children: [
                          RecordingAvatar(r),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(15.5, w: FontWeight.w800, color: Colors.white).copyWith(height: 1.15)),
                              if (meaning != null) ...[
                                const SizedBox(height: 3),
                                Text(meaning, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12, w: FontWeight.w600, color: white82)),
                              ],
                            ]),
                          ),
                        ]),
                      ),
                      if (pb.ayahWise) ...[
                        const SizedBox(width: 8),
                        // Already display size: growing it with the text size
                        // would squeeze the reciter's name. Two and three
                        // digits are set smaller, so that on a 360-wide phone
                        // "Mishary Alafasy" still fits on one line.
                        Text('${pb.ayah}',
                            textScaler: TextScaler.noScaling,
                            style: T.display(pb.ayah >= 100 ? 50 : pb.ayah >= 10 ? 68 : 84, color: Colors.white).copyWith(height: 0.85)),
                      ],
                    ]),
                    const SizedBox(height: 12),
                    // How closely the screen follows the recording, and what
                    // else it reads, on a line of their own.
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      _CardPill(child: Text(sync, maxLines: 1, style: _CardPill.style)),
                      if (rec.alsoReads != null && pb.mode != ListenMode.translation) _CardPill.lang(rec.alsoReads!),
                    ]),
                  ]),
                ]),
              ),
            ),
          ),
        if (foldOpacity > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 76,
            child: Opacity(
              opacity: foldOpacity,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
                child: Row(children: [
                  RecordingAvatar(r, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                        Flexible(child: Text(info.nameEn, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.display(19, w: FontWeight.w700, color: Colors.white).copyWith(height: 1.1))),
                        const SizedBox(width: 8),
                        Text(info.nameArPlain, textDirection: TextDirection.rtl, style: T.kufi(17, color: Colors.white.withValues(alpha: 0.85)).copyWith(height: 1)),
                      ]),
                      const SizedBox(height: 3),
                      Text('${r.name} · ${info.place} · ${info.ayahs} Ayahs', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, w: FontWeight.w600, color: white82)),
                    ]),
                  ),
                  if (pb.ayahWise) ...[
                    const SizedBox(width: 10),
                    Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text('AYAH', style: T.ui(10, w: FontWeight.w700, color: Colors.white.withValues(alpha: 0.8)).copyWith(letterSpacing: 0.8)),
                      Text('${pb.ayah}', style: T.display(32, color: Colors.white).copyWith(height: 1)),
                    ]),
                  ],
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A small glass pill on the surah card: "Word sync", "Ayah sync", "Full
/// surah" or "Meaning only", or the language the recording also reads.
class _CardPill extends StatelessWidget {
  final Widget child;
  const _CardPill({required this.child});

  static final style = T.ui(13, w: FontWeight.w800, color: Colors.white, height: 1);

  /// "Arabic + اردو": the two scripts on one baseline, where their ink
  /// centres in the pill.
  factory _CardPill.lang(String lang) {
    final native = lang == 'Urdu' ? 'اردو' : lang;
    return _CardPill(
      child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text('Arabic +', style: style),
        const SizedBox(width: 6),
        Text(native, style: const TextStyle(fontFamily: AppFonts.urdu, fontSize: 14, height: 1, color: Colors.white)),
      ]),
    );
  }

  /// Where every pill's baseline sits in its 28-high inside: there the
  /// Latin capitals centre. The baseline is placed from the top, never by
  /// centring the text's box, because the Urdu font's tall box would push
  /// "Arabic +" low (it sat about 4 px under "Full surah" on the phone).
  static const _baseline = 18.5;

  @override
  Widget build(BuildContext context) {
    // Shrinks a little, rather than overflow, when a large text size makes
    // it wider than the card.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
        ),
        // A Row of its own size: an aligned box would take the whole line.
        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Baseline(baseline: _baseline, baselineType: TextBaseline.alphabetic, child: child),
        ]),
      ),
    );
  }
}

class _PlayerBody extends StatelessWidget {
  final ScrollController scroll;
  final double foldRange; // how far the page scrolls to fold the card
  final ValueListenable<bool> folded;
  const _PlayerBody({required this.scroll, required this.foldRange, required this.folded});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final repo = context.read<QuranRepository>();
    final info = pb.info;
    final r = pb.leadVoice;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 18 under the card, with the 8 under the header.
      const SizedBox(height: 10),
      // The title goes as the card folds: the tile above names the surah.
      AnimatedBuilder(
        animation: scroll,
        builder: (context, child) {
          final t = scroll.hasClients && foldRange > 0 ? (scroll.offset / foldRange).clamp(0.0, 1.0) : 0.0;
          final o = (1 - t * 1.4).clamp(0.0, 1.0);
          return IgnorePointer(ignoring: o == 0, child: Opacity(opacity: o, child: child));
        },
        child: Row(children: [
          Expanded(
            child: Semantics(
              button: true,
              label: '${info.nameEn}, change surah',
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => pickSurah(context),
                child: Row(children: [
                  Flexible(child: Text(info.nameEn, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.display(27, w: FontWeight.w700, color: c.fg))),
                  const SizedBox(width: 4),
                  Icon(Icons.expand_more_rounded, size: 26, color: c.fg2),
                ]),
              ),
            ),
          ),
          // A thin ring around the heart, coral once it is a favourite.
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: context.watch<Settings>().isFavSurah(pb.surah) ? const Color(0x59F0715F) : c.line2),
            ),
            child: FavButton.surah(pb.surah, size: 44, filled: false),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      pb.ayahWise ? const AyahSeek() : const SurahSeek(),
      const SizedBox(height: 10),
      const TransportRow(big: true),
      if (pb.error != null)
        Padding(padding: const EdgeInsets.only(top: 12), child: Text(pb.error!, textAlign: TextAlign.center, style: T.ui(13, color: c.gold))),
      if (pb.looping && pb.ayahWise) const Padding(padding: EdgeInsets.only(top: 12), child: LoopBanner()),
      if (pb.runItem != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: c.goldWash,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => showUpNextSheet(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(children: [
                  Icon(Icons.queue_music_rounded, color: c.gold, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('${pb.run!.name} · ${pb.runIndex + 1} of ${pb.run!.items.length}'
                        '${pb.runIndex + 1 < pb.run!.items.length ? ' · next: ${repo.surah(pb.run!.items[pb.runIndex + 1].surah).nameEn}' : ''}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(13, w: FontWeight.w700, color: c.fg)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      const SizedBox(height: 18),
      if (pb.ayahWise) _NowAyah(folded: folded) else _ListeningOnly(reciter: r, estimated: pb.estimated),
    ]);
  }
}

/// The ayah being recited, its words lighting up. Tap it for its menu.
class _NowAyah extends StatefulWidget {
  final ValueListenable<bool> folded;
  const _NowAyah({required this.folded});
  @override
  State<_NowAyah> createState() => _NowAyahState();
}

class _NowAyahState extends State<_NowAyah> {
  final _key = GlobalKey();
  Future<List<String>>? _tr;
  String? _trKey;

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final s = context.watch<Settings>();
    final repo = context.read<QuranRepository>();
    final v = pb.verse;
    final k = '${pb.surah}|${s.translationId}';
    if (_trKey != k) {
      _trKey = k;
      _tr = repo.translation(s.translationId, pb.surah);
    }
    if (v == null) {
      return const SizedBox(height: 120, child: Center(child: LoadingSpinner()));
    }
    // Under the ayah when it clears the dock (66, 10 from the foot) by 10.
    void menu() => showAyahMenu(context, surah: pb.surah, ayah: pb.ayah, anchor: _key, clearBelow: 86);
    // Folded, the ayah has the screen: 27 and 15.5 instead of 22 and 14.
    return ValueListenableBuilder<bool>(
      valueListenable: widget.folded,
      builder: (_, folded, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: folded ? 1 : 0),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder: (_, k, _) => _card(c, pb, s, repo, v, menu, arabic: 22 + 5 * k, translation: 14 + 1.5 * k),
      ),
    );
  }

  Widget _card(OvColors c, Playback pb, Settings s, QuranRepository repo, VerseText v, VoidCallback menu, {required double arabic, required double translation}) {
    return Material(
      key: _key,
      color: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.gold.withValues(alpha: 0.55))),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: menu,
        onLongPress: menu,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              AyahBadge(pb.ayah, lit: true),
              const SizedBox(width: 8),
              Text('${pb.surah}:${pb.ayah}', style: T.ui(12.5, w: FontWeight.w700, color: c.gold)),
              const Spacer(),
              RoundIcon(Icons.more_horiz_rounded, tooltip: 'Ayah ${pb.ayah} actions', size: 36, color: c.fg2, onTap: menu),
            ]),
            if (s.show != ShowMode.translation)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ValueListenableBuilder<int>(
                  valueListenable: pb.word,
                  // Only the word being recited is lit; the rest stays white, as
                  // in the ayah list and Focus.
                  builder: (_, h, _) => QuranText(
                      words: v.of(s.script), script: s.script, fontSize: arabic, ayahNumber: v.ayah, highlight: h < 0 && !pb.playing ? -2 : h, active: true, upcomingColor: c.fg),
                ),
              ),
            if (s.show != ShowMode.arabic)
              FutureBuilder<List<String>>(
                future: _tr,
                builder: (_, snap) => snap.hasData && pb.ayah - 1 < snap.data!.length
                    ? Padding(
                        padding: const EdgeInsets.only(top: 6, right: 6),
                        child: TranslationText(snap.data![pb.ayah - 1], repo.translationById(s.translationId), size: translation, color: c.fg),
                      )
                    : const SizedBox.shrink(),
              ),
          ]),
        ),
      ),
    );
  }
}

/// The ayah number in a small gold eight-pointed star.
class AyahBadge extends StatelessWidget {
  final int n;
  final bool lit;
  const AyahBadge(this.n, {super.key, this.lit = false});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return SizedBox(
      width: 30,
      height: 30,
      child: Stack(alignment: Alignment.center, children: [
        StarNumber(0, size: 30, color: lit ? c.gold : c.fg3, showNumber: false),
        Text('$n', style: T.ui(n > 99 ? 8.5 : 10, w: FontWeight.w800, color: lit ? c.gold : c.fg2)),
      ]),
    );
  }
}

class _ListeningOnly extends StatelessWidget {
  final Reciter reciter;
  final bool estimated;
  const _ListeningOnly({required this.reciter, this.estimated = false});
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final both = reciter.alsoReads != null
        ? 'Each part is recited in Arabic and then read in ${reciter.alsoReads}. '
        : '';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded, color: c.gold, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Listening only', style: T.ui(14, w: FontWeight.w800, color: c.fg)),
            const SizedBox(height: 4),
            Text(
              estimated
                  ? '${both}This recording has no ayah timings, so the place is estimated. To read along, open Ayahs or Focus at the top: they follow the estimate.'
                  : '${both}This recording has no ayah timings, so no ayah is shown here. To read along, open Ayahs or Focus at the top: the audio keeps playing.',
              style: T.ui(13, color: c.fg2, height: 1.5),
            ),
          ]),
        ),
      ]),
    );
  }
}
