import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/catalog.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../state/playback.dart';
import '../../state/settings.dart';
import '../playlists_screen.dart' show showSurahPicker;
import '../sheets.dart';
import '../study.dart';
import '../widgets/common.dart';
import '../widgets/quran_text.dart';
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
    Widget ring(Reciter r) => Container(
          padding: const EdgeInsets.all(2),
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: ReciterAvatar(r, size: size - 4),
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

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _onEnd(ScrollEndNotification n) {
    final range = _big - _small;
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
                constraints: BoxConstraints(minHeight: box.maxHeight - _small),
                child: const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 110), child: _PlayerBody()),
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
    return Container(
      // Content passing under the folded tile is hidden by the page colour.
      color: Color.lerp(Colors.transparent, Color.lerp(top, bg, 0.22), t),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: _ArtCard(t: t, cardHeight: big - 8),
    );
  }
}

class _ArtCard extends StatelessWidget {
  final double t; // 0 open, 1 folded
  final double cardHeight;
  const _ArtCard({required this.t, required this.cardHeight});

  @override
  Widget build(BuildContext context) {
    final pb = context.watch<Playback>();
    final s = context.watch<Settings>();
    final info = pb.info;
    final r = pb.leadVoice;
    final openOpacity = (1 - t * 1.7).clamp(0.0, 1.0);
    final foldOpacity = ((t - 0.45) / 0.55).clamp(0.0, 1.0);
    final sub = translationVoiceLine(s, pb) ?? (r.isTranslationVoice ? 'Translation only' : r.style);
    return Art(
      seed: pb.surah,
      radius: BorderRadius.circular(24 - 4 * t),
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
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(info.nameAr, textDirection: TextDirection.rtl, style: T.kufi(56, color: Colors.white).copyWith(height: 1.25)),
                    const SizedBox(height: 2),
                    SurahFacts(info: info),
                  ]),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => showReciterSheet(context),
                        child: Row(children: [
                          RecordingAvatar(r),
                          const SizedBox(width: 10),
                          if (r.voices.isEmpty)
                            Flexible(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                Row(children: [
                                  Flexible(
                                    child: Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(15.5, w: FontWeight.w800, color: Colors.white).copyWith(height: 1.15)),
                                  ),
                                  const Icon(Icons.expand_more_rounded, size: 18, color: Colors.white),
                                ]),
                                const SizedBox(height: 3),
                                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12, w: FontWeight.w600, color: Colors.white.withValues(alpha: 0.82))),
                              ]),
                            ),
                        ]),
                      ),
                    ),
                    if (pb.ayahWise)
                      Text('${pb.ayah}', style: T.display(pb.ayah >= 100 ? 60 : 84, color: Colors.white).copyWith(height: 0.85))
                    else if (r.alsoReads != null)
                      _LangChip(r.alsoReads!),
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
                  RecordingAvatar(r, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(child: Text(info.nameEn, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.display(19, w: FontWeight.w700, color: Colors.white))),
                        const SizedBox(width: 8),
                        Text(info.nameAr, textDirection: TextDirection.rtl, style: T.kufi(17, color: Colors.white.withValues(alpha: 0.85)).copyWith(height: 1)),
                      ]),
                      const SizedBox(height: 3),
                      Text('${r.name} · ${info.place} · ${info.ayahs} Ayahs',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, w: FontWeight.w600, color: Colors.white.withValues(alpha: 0.82))),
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

/// Makki or Madani, rukus and ayahs, as chips on the surah card.
class SurahFacts extends StatelessWidget {
  final SurahInfo info;
  const SurahFacts({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    Widget chip(String text, {bool gold = false}) => Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (gold) ...[
              Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFFF0D27A), shape: BoxShape.circle)),
              const SizedBox(width: 5),
            ],
            Text(text, style: T.ui(11.5, w: FontWeight.w700, color: gold ? const Color(0xFFF0D27A) : Colors.white)),
          ]),
        );
    return Semantics(
      label: '${info.place}, ${info.rukus} ${info.rukus == 1 ? 'ruku' : 'rukus'}, ${info.ayahs} ayahs',
      excludeSemantics: true,
      child: Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.end, children: [
        chip(info.place, gold: true),
        chip('${info.rukus} Ruku'),
        chip('${info.ayahs} Ayahs'),
      ]),
    );
  }
}

class _LangChip extends StatelessWidget {
  final String lang;
  const _LangChip(this.lang);
  @override
  Widget build(BuildContext context) {
    final native = lang == 'Urdu' ? 'اردو' : lang;
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
      ),
      // One baseline for both scripts, placed where their ink centres
      // (measured with the real fonts).
      child: Baseline(
        baseline: 19.5,
        baselineType: TextBaseline.alphabetic,
        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text('Arabic +', style: T.ui(13, w: FontWeight.w800, color: Colors.white, height: 1)),
          const SizedBox(width: 5),
          Text(native, style: const TextStyle(fontFamily: AppFonts.urdu, fontSize: 14, height: 1, color: Colors.white)),
        ]),
      ),
    );
  }
}

/// "Meaning · Urdu · Shamshad Ali Khan" when a meaning voice follows each
/// ayah.
String? meaningLine(Playback pb) {
  if (pb.mode != ListenMode.arabicTranslation) return null;
  final v = pb.settings.translationVoice;
  final lang = (v.language ?? '').split(' · ').first;
  return ['Meaning', if (lang.isNotEmpty) lang, v.name].join(' · ');
}

/// Who is heard, with a small badge for how the recording follows the
/// text, and the meaning voice under it when there is one. One line each.
class ReciterLine extends StatelessWidget {
  final String name, badge;
  final String? meaning;
  final VoidCallback onTap;
  const ReciterLine({super.key, required this.name, required this.badge, this.meaning, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Flexible(
          child: Semantics(
            button: true,
            label: '$name, change reciter',
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15.5, w: FontWeight.w700, color: c.fg2))),
                const SizedBox(width: 2),
                Icon(Icons.expand_more_rounded, size: 18, color: c.fg2),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 8),
        DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: c.line2)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(badge, maxLines: 1, style: T.ui(11, w: FontWeight.w700, color: c.fg2)),
          ),
        ),
      ]),
      if (meaning != null) ...[
        const SizedBox(height: 4),
        Text(meaning!, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(13, color: c.fg3)),
      ],
    ]);
  }
}

class _PlayerBody extends StatelessWidget {
  const _PlayerBody();

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final repo = context.read<QuranRepository>();
    final info = pb.info;
    final r = pb.leadVoice;
    final meaningOnly = pb.mode == ListenMode.translation;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      Row(children: [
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
        FavButton.surah(pb.surah, size: 44),
      ]),
      const SizedBox(height: 4),
      ReciterLine(
        name: r.name,
        badge: meaningOnly
            ? 'Meaning only'
            : pb.reciter.alsoReads != null
                ? 'With ${pb.reciter.alsoReads}'
                : pb.reciter.syncLabel,
        meaning: meaningLine(pb),
        onTap: () => showReciterSheet(context, voices: meaningOnly),
      ),
      const SizedBox(height: 12),
      pb.ayahWise ? const AyahSeek() : const SurahSeek(),
      const SizedBox(height: 8),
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
      if (pb.ayahWise) const _NowAyah() else _ListeningOnly(reciter: r, estimated: pb.estimated),
    ]);
  }
}

/// The ayah being recited, its words lighting up. Tap it for its menu.
class _NowAyah extends StatefulWidget {
  const _NowAyah();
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
      return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    void menu() => showAyahMenu(context, surah: pb.surah, ayah: pb.ayah, anchor: _key);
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
                  builder: (_, h, _) => QuranText(words: v.of(s.script), script: s.script, fontSize: 22, ayahNumber: v.ayah, highlight: h < 0 && !pb.playing ? -2 : h, active: true),
                ),
              ),
            if (s.show != ShowMode.arabic)
              FutureBuilder<List<String>>(
                future: _tr,
                builder: (_, snap) => snap.hasData && pb.ayah - 1 < snap.data!.length
                    ? Padding(
                        padding: const EdgeInsets.only(top: 6, right: 6),
                        child: TranslationText(snap.data![pb.ayah - 1], repo.translationById(s.translationId), size: 14, color: c.fg),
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
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded, color: c.gold, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Listening only', style: T.ui(15, w: FontWeight.w800, color: c.fg)),
            const SizedBox(height: 4),
            Text(
              estimated
                  ? '${both}This recording has no ayah timings, so the place is estimated. To read along, open Ayahs or Focus at the top: they follow the estimate.'
                  : '${both}This recording has no ayah timings, so no ayah is shown here. To read along, open Ayahs or Focus at the top: the audio keeps playing.',
              style: T.ui(13.5, color: c.fg2, height: 1.45),
            ),
          ]),
        ),
      ]),
    );
  }
}
