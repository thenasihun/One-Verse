import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/repository.dart';
import '../../state/playback.dart';
import '../../state/settings.dart';
import '../sheets.dart';
import '../widgets/common.dart' show LoadingSpinner;
import '../widgets/quran_text.dart';
import 'ayah_list_view.dart';
import 'ayah_menu.dart';
import 'dock.dart';
import 'player_view.dart' show pickSurah;

/// One ayah, full screen. Words light up as they are recited and a long ayah
/// scrolls itself in step with the recitation. Tap the ayah for its menu;
/// swipe for the next or previous ayah. The screen stays on.
class FocusView extends StatefulWidget {
  const FocusView({super.key});
  @override
  State<FocusView> createState() => _FocusViewState();
}

class _FocusViewState extends State<FocusView> with SingleTickerProviderStateMixin {
  final scroll = ScrollController();
  final verseKey = GlobalKey();
  final _anchor = GlobalKey();
  late final Ticker _ticker;
  DateTime _manual = DateTime(2000);
  int _shownAyah = -1;
  Future<List<String>>? _tr;
  String? _trKey;

  /// Without ayah timings the reader turns the ayahs here.
  int _readAyah = 1;
  int _readSurah = -1;

  /// With an estimated place, a swipe holds the ayah for 8 seconds, then the
  /// view follows the estimate again.
  DateTime _swiped = DateTime(2000);
  Timer? _resume;

  bool _following(Playback pb) => pb.ayahWise || (pb.estimated && DateTime.now().difference(_swiped) >= const Duration(seconds: 8));
  int _ayahShown(Playback pb) => _following(pb) ? pb.ayah : _readAyah.clamp(1, pb.info.ayahs);

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((_) {});
    _ticker = createTicker((_) => _tick())..start();
  }

  @override
  void dispose() {
    WakelockPlus.disable().catchError((_) {});
    _resume?.cancel();
    _ticker.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _tick() {
    final pb = context.read<Playback>();
    if (!scroll.hasClients) return;
    final a = _ayahShown(pb);
    if (_shownAyah != a) {
      _shownAyah = a;
      scroll.jumpTo(0);
      return;
    }
    if (!_following(pb) || !pb.playing || DateTime.now().difference(_manual).inMilliseconds < 2500) return;
    final box = verseKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final room = scroll.position.viewportDimension - 40;
    final h = box.size.height;
    final target = h > room ? (h - room) * ((pb.ayahProgress.value - 0.05) / 0.9).clamp(0.0, 1.0) + 20 : 0.0;
    final d = target.clamp(0.0, scroll.position.maxScrollExtent) - scroll.offset;
    if (d.abs() > 0.6) scroll.jumpTo(scroll.offset + d * 0.08);
  }

  void _swipe(Playback pb, bool forward) {
    HapticFeedback.selectionClick();
    if (pb.ayahWise) {
      forward ? pb.next() : pb.previous();
      return;
    }
    final from = _ayahShown(pb);
    if (pb.estimated) {
      _swiped = DateTime.now();
      _resume?.cancel();
      _resume = Timer(const Duration(seconds: 8), () {
        if (mounted) setState(() {});
      });
    }
    setState(() => _readAyah = (from + (forward ? 1 : -1)).clamp(1, pb.info.ayahs));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final pb = context.watch<Playback>();
    final s = context.watch<Settings>();
    final repo = context.read<QuranRepository>();
    final info = pb.info;
    // Another surah starts at its first ayah.
    if (_readSurah != pb.surah) {
      _readSurah = pb.surah;
      _readAyah = 1;
    }
    final a = _ayahShown(pb);
    final about = pb.estimated && _following(pb);
    final v = a - 1 < pb.verses.length ? pb.verses[a - 1] : null;
    final k = '${pb.surah}|${s.translationId}';
    if (_trKey != k) {
      _trKey = k;
      _tr = repo.translation(s.translationId, pb.surah);
    }
    void menu() => showAyahMenu(context, surah: pb.surah, ayah: a, anchor: _anchor);

    return Column(
      children: [
        SizedBox(
          height: 46,
          child: Row(
            children: [
              const SizedBox(width: 52),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => pickSurah(context),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: info.nameEn,
                          style: T.ui(14, w: FontWeight.w700, color: c.fg),
                        ),
                        TextSpan(
                          text: about ? '  ≈$a' : '  $a',
                          style: T.ui(14, w: FontWeight.w800, color: c.gold),
                        ),
                        TextSpan(
                          text: '  / ${info.ayahs}',
                          style: T.ui(13, w: FontWeight.w400, color: c.fg3),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              AaButton(onTap: () => showDisplaySheet(context)),
              const SizedBox(width: 12),
            ],
          ),
        ),
        Expanded(
          child: GestureDetector(
            onHorizontalDragEnd: (d) {
              final vx = d.primaryVelocity ?? 0;
              if (vx.abs() < 250) return;
              // Swipe left for the next ayah, right for the previous one.
              _swipe(pb, vx < 0);
            },
            child: NotificationListener<ScrollStartNotification>(
              onNotification: (n) {
                if (n.dragDetails != null) _manual = DateTime.now();
                return false;
              },
              // A short ayah sits in the middle of the screen, a long one
              // scrolls from the top.
              child: LayoutBuilder(
                builder: (_, box) => SingleChildScrollView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 30),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - 48)),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!pb.ayahWise)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: NoteBanner(pb.estimated
                                ? 'This recording has no ayah timings: the ayah shown is an estimate of where the recitation is. Swipe to turn the ayahs yourself.'
                                : 'This recording has no ayah timings: swipe to turn the ayahs yourself while it plays.'),
                          ),
                        if (v == null && pb.error != null)
                          Text(
                            pb.error!,
                            textAlign: TextAlign.center,
                            style: T.ui(13, color: c.gold),
                          )
                        else if (v == null)
                          const Padding(
                            padding: EdgeInsets.all(40),
                            child: Center(child: LoadingSpinner()),
                          )
                        else
                          InkWell(
                            key: _anchor,
                            borderRadius: BorderRadius.circular(18),
                            onTap: menu,
                            onLongPress: menu,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Column(
                                key: verseKey,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (s.show != ShowMode.translation)
                                    ValueListenableBuilder<int>(
                                      valueListenable: pb.word,
                                      builder: (_, h, _) => QuranText(
                                        words: v.of(s.script),
                                        script: s.script,
                                        fontSize: s.focusSize,
                                        ayahNumber: v.ayah,
                                        highlight: pb.ayahWise && (h >= 0 || pb.playing) ? h : -2,
                                        active: pb.ayahWise,
                                        align: TextAlign.center,
                                        // Only the word being recited is lit.
                                        upcomingColor: c.fg,
                                      ),
                                    ),
                                  if (s.show != ShowMode.arabic)
                                    FutureBuilder<List<String>>(
                                      future: _tr,
                                      builder: (_, snap) => snap.hasData && a - 1 < snap.data!.length
                                          ? Padding(
                                              padding: const EdgeInsets.only(top: 22),
                                              child: TranslationText(
                                                snap.data![a - 1],
                                                repo.translationById(s.translationId),
                                                size: s.translationSize + 2,
                                                align: TextAlign.center,
                                                color: pb.phase == Phase.translation ? c.fg : c.fg2,
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(height: 22),
                        Text(
                          'Tap the ayah for Bookmark, Tafseer, Share, Memorise · swipe for the next ayah',
                          textAlign: TextAlign.center,
                          style: T.ui(12, w: FontWeight.w600, color: c.fg3),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const CompactPlayer(),
      ],
    );
  }
}
