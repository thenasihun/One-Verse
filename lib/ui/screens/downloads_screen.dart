import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/catalog.dart';
import '../../data/device_storage.dart';
import '../../data/downloads.dart';
import '../../data/network.dart';
import '../../data/offline_sync.dart';
import '../../state/settings.dart';
import '../playlists_screen.dart';
import '../sheets.dart';
import '../study.dart';
import '../widgets/common.dart';
import '../widgets/line_icon.dart';
import 'download_settings_screen.dart';
import 'library_parts.dart';
import 'library_reciter_screen.dart';

/// The Library tab, as on the Library board: Bookmarks and Playlists, what
/// One Verse keeps on the phone, the Complete Quran, and the reciters saved.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});
  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

/// Sizes the storage card reads from the disk.
typedef _Disk = ({int text, int kept, int? free});

class _DownloadsScreenState extends State<DownloadsScreen> {
  Future<_Disk>? _disk;

  /// The download records [_disk] was measured for.
  int? _diskFor;

  static Future<_Disk> _measure(Downloads dl) async =>
      (text: await dl.textBytes(), kept: await dl.streamCacheBytes(), free: await DeviceStorage.freeBytes());

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final dl = context.watch<Downloads>();
    final s = context.watch<Settings>();
    final net = context.watch<NetworkStatus>();
    final top = MediaQuery.paddingOf(context).top;
    // Measured again whenever a download finishes or is removed, wherever
    // that happens, not only from this screen.
    final key = Object.hash(dl.records.length, dl.records.fold<int>(0, (t, r) => t + r.bytes));
    if (_disk == null || _diskFor != key) {
      _diskFor = key;
      _disk = _measure(dl);
    }
    final saved = _ordered(dl.savedReciters, s.reciterId, dl.quranPlan?.reciterId);
    final empty = dl.records.isEmpty && (dl.quranPlan == null || dl.quranState == QuranState.idle);
    final topTint = context.isDark ? const Color(0xFF12302A) : Color.lerp(c.bg, c.emerald, 0.1)!;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.46], colors: [topTint, c.bg]),
      ),
      child: Column(children: [
        Container(
          constraints: BoxConstraints(minHeight: top + 64),
          padding: EdgeInsets.fromLTRB(20, top + 10, 10, 0),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('Saved on this phone', style: T.ui(12, w: FontWeight.w600, color: c.fg2)),
                Text('Library', style: T.display(23, color: c.fg).copyWith(height: 1.1)),
              ]),
            ),
            if (!net.online) const _OfflinePill(),
            RoundIcon.line(LineIcons.gear, tooltip: 'Download settings', size: 44, iconSize: 22, onTap: () => DownloadSettingsScreen.open(context)),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              await context.read<OfflineSync>().run(force: true);
              if (mounted) setState(() => _disk = null);
            },
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 24), children: [
              if (!net.online) ...[_OfflineBanner(saved.where((x) => x.surahs > 0).length), const SizedBox(height: 12)],
              const _TopButtons(),
              if (!dl.supported)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 18, 4, 0),
                  child: Text('Audio downloads are available in the Android and iOS app.', style: T.ui(13.5, color: c.fg3, height: 1.4)),
                )
              else if (empty) ...[
                const SizedBox(height: 12),
                const _EmptyCard(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: Text('Or open any surah and tap the cloud button to save it.',
                      textAlign: TextAlign.center, style: T.ui(12.5, color: c.fg3, height: 1.4)),
                ),
              ] else ...[
                const SizedBox(height: 12),
                FutureBuilder<_Disk>(future: _disk, builder: (_, snap) => _StorageCard(saved, snap.data)),
                const SizedBox(height: 12),
                const _QuranCard(),
                if (saved.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                      Expanded(child: Text('Saved reciters', style: T.display(17, w: FontWeight.w700, color: c.fg).copyWith(height: 1.2))),
                      Text('${saved.length}', style: T.ui(13, w: FontWeight.w700, color: c.fg2)),
                    ]),
                  ),
                  LibCard(
                    padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
                    child: Column(children: [
                      for (final (i, r) in saved.indexed) _ReciterRow(r, first: i == 0),
                    ]),
                  ),
                ],
              ],
            ]),
          ),
        ),
      ]),
    );
  }

  /// The reciter in use first, then the one being saved, then the most bytes.
  static List<SavedReciter> _ordered(List<SavedReciter> list, String inUse, String? saving) {
    int rank(SavedReciter r) => r.id == inUse ? 0 : r.id == saving ? 1 : 2;
    return [...list]..sort((a, b) {
        final x = rank(a).compareTo(rank(b));
        return x != 0 ? x : b.bytes.compareTo(a.bytes);
      });
  }
}

/// Bookmarks and Playlists, side by side, each with its count.
class _TopButtons extends StatelessWidget {
  const _TopButtons();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final c = context.ov;
    final playlist = Stack(children: [
      LineIcon(LineIcons.playlistLines, size: 19, color: c.gold),
      LineIcon(LineIcons.playlistMark, size: 19, color: c.gold),
      LineIcon(LineIcons.playlistMark, size: 19, color: c.gold, fill: true),
    ]);
    return Row(children: [
      Expanded(child: _TopButton('Bookmarks', LineIcon(LineIcons.bookmark, size: 19, color: c.gold), s.bookmarks.length, () => BookmarksScreen.open(context))),
      const SizedBox(width: 10),
      Expanded(child: _TopButton('Playlists', playlist, s.playlists.length, () => PlaylistsScreen.open(context))),
    ]);
  }
}

class _TopButton extends StatelessWidget {
  final String label;
  final Widget icon;
  final int count;
  final VoidCallback onTap;
  const _TopButton(this.label, this.icon, this.count, this.onTap);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Semantics(
      container: true,
      button: true,
      label: count == 0 ? label : '$label, $count',
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: LibColors.of(context).line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                icon,
                const SizedBox(width: 8),
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(14, w: FontWeight.w700, color: c.fg))),
                if (count > 0) Text('$count', style: T.ui(12.5, w: FontWeight.w700, color: c.fg2)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// "One Verse uses 3.1 GB", the free space, and a bar of who takes how much.
class _StorageCard extends StatelessWidget {
  final List<SavedReciter> saved;
  final _Disk? disk;
  const _StorageCard(this.saved, this.disk);

  /// The board's colours for the reciters, biggest first.
  static const _palette = [Color(0xFF2FBF8F), Color(0xFFE2BE4F), Color(0xFF8FB8FF), Color(0xFFD69BEA), Color(0xFFF2A65A)];
  static const _kept = Color(0xFF5CC8D0);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final l = LibColors.of(context);
    final byBytes = [for (final r in saved) if (r.bytes > 0) r]..sort((a, b) => b.bytes.compareTo(a.bytes));
    final parts = <(String, int, Color)>[];
    final many = byBytes.length > _palette.length;
    for (final (i, r) in byBytes.indexed) {
      if (many && i >= _palette.length - 1) break;
      parts.add((r.reciter.name, r.bytes, _palette[i]));
    }
    if (many) {
      final rest = byBytes.skip(_palette.length - 1).toList();
      parts.add(('${rest.length} more reciters', rest.fold(0, (t, r) => t + r.bytes), _palette.last));
    }
    if ((disk?.text ?? 0) > 0) parts.add(('Text and timings', disk!.text, c.fg3));
    if ((disk?.kept ?? 0) > 0) parts.add(('Auto-saved plays', disk!.kept, _kept));
    parts.sort((a, b) => b.$2.compareTo(a.$2));
    final total = parts.fold<int>(0, (t, p) => t + p.$2);
    final free = disk?.free;

    return LibCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // The free space goes under the total when large text leaves no room.
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.end, spacing: 10, runSpacing: 8, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('One Verse uses', style: T.ui(12.5, w: FontWeight.w600, color: c.fg2)),
            Text(libSize(total), style: T.display(30, color: c.fg).copyWith(height: 1.05)),
          ]),
          if (free != null)
            Container(
              constraints: const BoxConstraints(minHeight: 30),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
              decoration: BoxDecoration(
                color: l.green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: l.green.withValues(alpha: 0.4)),
              ),
              child: Text('${libSize(free)} free on phone', style: T.ui(12.5, w: FontWeight.w700, color: l.mint, height: 1.2)),
            ),
        ]),
        if (parts.isNotEmpty) ...[
          const SizedBox(height: 10),
          Semantics(
            container: true,
            label: 'Storage: ${[for (final p in parts) '${p.$1} ${libSize(p.$2)}'].join(', ')}',
            excludeSemantics: true,
            child: _Bar(parts),
          ),
          const SizedBox(height: 10),
          ExcludeSemantics(
            child: LayoutBuilder(builder: (_, box) {
              // Two columns, as on the board; one when the text is large.
              final w = box.maxWidth < 300 * MediaQuery.textScalerOf(context).scale(1) ? box.maxWidth : (box.maxWidth - 12) / 2;
              return Wrap(spacing: 12, runSpacing: 5, children: [
                for (final p in parts)
                  SizedBox(
                    width: w,
                    child: Row(children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: p.$3, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(p.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(12.5, color: l.soft))),
                      const SizedBox(width: 6),
                      Text(libSize(p.$2), style: T.ui(12.5, w: FontWeight.w700, color: c.fg)),
                    ]),
                  ),
              ]);
            }),
          ),
        ],
      ]),
    );
  }
}

/// The storage bar: one piece per part, as wide as its share, the small ones
/// at least 4 px.
class _Bar extends StatelessWidget {
  final List<(String, int, Color)> parts;
  const _Bar(this.parts);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        const gap = 2.0, least = 4.0;
        final room = box.maxWidth - gap * (parts.length - 1);
        final total = parts.fold<int>(0, (t, p) => t + p.$2);
        final share = [for (final p in parts) room * p.$2 / total];
        final small = [for (final w in share) w < least];
        final big = [for (var i = 0; i < parts.length; i++) if (!small[i]) share[i]].fold<double>(0, (a, b) => a + b);
        final left = room - least * small.where((x) => x).length;
        final widths = [for (var i = 0; i < parts.length; i++) small[i] ? least : (big == 0 ? 0.0 : share[i] / big * left)];
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: Row(children: [
              for (var i = 0; i < parts.length; i++) ...[
                if (i > 0) const SizedBox(width: gap),
                Container(width: widths[i].clamp(0.0, room), color: parts[i].$3),
              ],
            ]),
          ),
        );
      });
}

/// The Complete Quran: a ring of how much is saved, the reciter, and the
/// one big Pause / Resume button.
class _QuranCard extends StatefulWidget {
  const _QuranCard();
  @override
  State<_QuranCard> createState() => _QuranCardState();
}

class _QuranCardState extends State<_QuranCard> {
  String? _for;
  Future<int?>? _estimate;

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final dl = context.watch<Downloads>();
    final s = context.watch<Settings>();
    final net = context.watch<NetworkStatus>();
    final plan = dl.quranPlan;
    final state = dl.quranState;
    final active = plan != null && state != QuranState.done && state != QuranState.idle;
    final reciter = plan != null ? reciterById(plan.reciterId) : s.reciter;
    final mine = dl.records.where((r) => r.reciterId == reciter.id);
    final done = active ? dl.quranDone : mine.length;
    final total = reciter.surahCount;
    final complete = !active && done >= total;
    if (active && state == QuranState.waitingForNetwork && !net.online) return _OfflineQuranCard(done: done, total: total);

    final key = '${reciter.id}|${plan?.voiceId}';
    if (active && _for != key && Visibility.of(context)) {
      _for = key;
      _estimate = dl.estimateQuranBytes(reciter, voice: plan.voiceId == null ? null : reciterById(plan.voiceId));
    }

    return Art(
      seed: 'library',
      colors: quranCardColors,
      begin: const Alignment(-0.34, -1),
      end: const Alignment(0.34, 1),
      pattern: 0.06,
      star: 14,
      stroke: 1.2,
      radius: BorderRadius.circular(22),
      border: c.gold.withValues(alpha: 0.3),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          QuranRing(
            done: done,
            total: total,
            size: 76,
            stroke: 7,
            // The board's gold in both themes: the card is dark in both.
            color: const Color(0xFFE2BE4F),
            track: Colors.white.withValues(alpha: 0.14),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$done', style: T.display(23, color: Colors.white).copyWith(height: 1)),
              Text('of $total', style: T.ui(11.5, w: FontWeight.w600, color: Colors.white.withValues(alpha: 0.8))),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(complete ? (total < 114 ? 'All recorded surahs saved' : 'Complete Quran saved') : 'Complete Quran',
                  style: T.display(18, w: FontWeight.w700, color: Colors.white).copyWith(height: 1.15)),
              const SizedBox(height: 3),
              Row(children: [
                ReciterAvatar(reciter, size: 22),
                const SizedBox(width: 6),
                Expanded(child: Text(reciterLine(reciter), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(13, w: FontWeight.w600, color: Colors.white))),
              ]),
              const SizedBox(height: 5),
              Container(
                constraints: const BoxConstraints(minHeight: 22),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: libInk.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(11)),
                child: Text(total < 114 ? '$total recorded surahs' : '114 surahs', style: T.ui(11.5, w: FontWeight.w700, color: const Color(0xFFF0D27A), height: 1.2)),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: FutureBuilder<int?>(
            future: active ? _estimate : null,
            builder: (_, snap) => Text(
              complete
                  ? '${allSurahs(reciter)} play without internet · ${libSize(mine.fold(0, (t, r) => t + r.bytes))}'
                  : quranStatus(context, reciter: reciter, estimate: snap.data),
              style: T.ui(13, color: dl.quranError != null && state == QuranState.paused ? const Color(0xFFF0D27A) : const Color(0xFFDCE7E2), height: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (active)
          const QuranControls()
        else if (complete)
          LibButton('Download for another reciter',
              fontSize: 14,
              bg: Colors.transparent,
              fg: Colors.white,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
              onTap: () => showQuranDownloadSheet(context))
        else
          LibButton(total < 114 ? 'Download ${allSurahs(reciter).toLowerCase()}' : 'Download complete Quran',
              path: LineIcons.download, iconStroke: 2.4, bg: c.gold, fg: libInk, onTap: () => showQuranDownloadSheet(context)),
      ]),
    );
  }
}

/// The Complete Quran while the phone has no connection: it waits, and
/// carries on by itself.
class _OfflineQuranCard extends StatelessWidget {
  final int done, total;
  const _OfflineQuranCard({required this.done, required this.total});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final l = LibColors.of(context);
    return LibCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(children: [
        QuranRing(
          done: done,
          total: total,
          size: 64,
          stroke: 6,
          color: const Color(0xFF8C7A44),
          track: c.fg.withValues(alpha: 0.12),
          child: Text('$done', style: T.display(19, color: l.soft)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Complete Quran', style: T.display(17, w: FontWeight.w700, color: c.fg).copyWith(height: 1.2)),
            const SizedBox(height: 2),
            Text('Waiting for a connection', style: T.ui(13, w: FontWeight.w600, color: l.goldText)),
            const SizedBox(height: 2),
            Text('$done of $total saved. It carries on by itself when you are back online.', style: T.ui(12.5, color: c.fg2, height: 1.35)),
          ]),
        ),
      ]),
    );
  }
}

/// Nothing saved yet: one button for the whole Quran.
class _EmptyCard extends StatefulWidget {
  const _EmptyCard();
  @override
  State<_EmptyCard> createState() => _EmptyCardState();
}

class _EmptyCardState extends State<_EmptyCard> {
  String? _for;
  Future<int?>? _estimate;

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final s = context.watch<Settings>();
    final dl = context.read<Downloads>();
    final r = s.reciter;
    final voice = saveVoiceByDefault(s) && r.hasAyahSync && r.alsoReads == null ? s.translationVoice : null;
    final key = '${r.id}|${voice?.id}';
    // Asked once the Library is on screen, not on every launch.
    if (_for != key && Visibility.of(context)) {
      _for = key;
      _estimate = dl.estimateQuranBytes(r, voice: voice);
    }
    return Art(
      seed: 'library',
      colors: quranCardColors,
      begin: const Alignment(-0.34, -1),
      end: const Alignment(0.34, 1),
      pattern: 0.06,
      star: 14,
      stroke: 1.2,
      radius: BorderRadius.circular(22),
      border: c.gold.withValues(alpha: 0.3),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(children: [
        Text('القرآن', textDirection: TextDirection.rtl, style: T.kufi(34, color: const Color(0xFFF0D27A)).copyWith(height: 1.3)),
        const SizedBox(height: 4),
        Text('Nothing saved yet', textAlign: TextAlign.center, style: T.display(18, w: FontWeight.w700, color: Colors.white)),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 290),
          child: Text(
            '${r.surahCount < 114 ? 'Save every surah ${r.name} recorded' : 'Save the whole Quran'} once${s.downloadWifiOnly ? ' on Wi-Fi' : ''}, '
            'then listen anywhere without internet.',
            textAlign: TextAlign.center,
            style: T.ui(13.5, color: const Color(0xFFDCE7E2), height: 1.45),
          ),
        ),
        const SizedBox(height: 14),
        LibButton(r.surahCount < 114 ? 'Download ${allSurahs(r).toLowerCase()}' : 'Download complete Quran',
            path: LineIcons.download, iconStroke: 2.4, height: 50, bg: c.gold, fg: libInk, onTap: () => showQuranDownloadSheet(context)),
        const SizedBox(height: 8),
        FutureBuilder<int?>(
          future: _estimate,
          builder: (_, snap) => Text('${r.name}${snap.data != null ? ' · about ${libSize(snap.data!)}' : ''}',
              textAlign: TextAlign.center, style: T.ui(12.5, color: const Color(0xFFC3D2CB))),
        ),
      ]),
    );
  }
}

/// One saved reciter: photo, what is saved and how big; tap for their page.
class _ReciterRow extends StatelessWidget {
  final SavedReciter saved;
  final bool first;
  const _ReciterRow(this.saved, {required this.first});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final l = LibColors.of(context);
    final dl = context.watch<Downloads>();
    final s = context.watch<Settings>();
    final r = saved.reciter;
    final plan = dl.quranPlan;
    final saving = plan?.reciterId == r.id && dl.quranState != QuranState.idle && dl.quranState != QuranState.done;
    final tag = saving
        ? switch (dl.quranState) {
            QuranState.running => 'Saving',
            QuranState.waitingForNetwork => 'Waiting',
            _ => 'Paused',
          }
        : s.reciterId == r.id
            ? 'In use'
            : null;
    final what = saved.complete
        ? allSurahs(r)
        : saving
            ? '${saved.surahs} ${ofSurahs(r)}'
            : surahCount(saved.surahs);
    final sub = saved.bytes > 0 ? '$what · ${libSize(saved.bytes)}' : what;
    return Semantics(
      container: true,
      button: true,
      label: '${r.name}, ${sub.replaceAll(' · ', ', ')}${tag != null ? ', ${tag.toLowerCase()}' : ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => LibraryReciterScreen.open(context, r.id),
        child: Container(
          constraints: const BoxConstraints(minHeight: 66),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: c.fg.withValues(alpha: 0.07)))),
          child: Row(children: [
            ReciterAvatar(r, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(15, w: FontWeight.w700, color: c.fg))),
                  if (tag != null) ...[
                    const SizedBox(width: 6),
                    tag == 'In use'
                        ? LibTag(tag, bg: l.green.withValues(alpha: 0.14), fg: l.mint)
                        : LibTag(tag, bg: c.gold.withValues(alpha: 0.16), fg: l.goldText),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(12.5, color: c.fg2)),
              ]),
            ),
            SizedBox(width: 40, height: 44, child: Center(child: LineIcon(LineIcons.chevronRight, size: 20, color: c.fg3))),
          ]),
        ),
      ),
    );
  }
}

/// "Offline" in the top bar.
class _OfflinePill extends StatelessWidget {
  const _OfflinePill();

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final l = LibColors.of(context);
    return Container(
      margin: const EdgeInsets.only(right: 4),
      constraints: const BoxConstraints(minHeight: 28),
      padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
      decoration: BoxDecoration(color: l.pill, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.fg.withValues(alpha: 0.16))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        LineIcon(LineIcons.cloudOff, size: 15, color: l.soft),
        const SizedBox(width: 5),
        Text('Offline', style: T.ui(12.5, w: FontWeight.w700, color: l.soft)),
      ]),
    );
  }
}

/// No internet, and what still plays.
class _OfflineBanner extends StatelessWidget {
  final int reciters;
  const _OfflineBanner(this.reciters);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final l = LibColors.of(context);
    final text = switch (reciters) {
      0 => 'No internet. Surahs you save play without it.',
      1 => 'No internet, and that is fine: your saved surahs still play.',
      _ => 'No internet, and that is fine: all $reciters saved reciters still play.',
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: l.green.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: l.green.withValues(alpha: 0.35)),
        ),
        child: Row(children: [
          LineIcon(LineIcons.checkCircle, size: 22, color: l.mint),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: T.ui(13.5, color: c.fg, height: 1.4))),
        ]),
      ),
    );
  }
}
