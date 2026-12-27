import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/downloads.dart';
import '../../data/network.dart';
import '../../data/offline_sync.dart';
import '../../state/settings.dart';
import '../widgets/common.dart';
import '../widgets/line_icon.dart';
import 'library_parts.dart';

/// The Library's gear, as on the board: how downloads behave, the stream
/// cache ("Auto-save what you play"), the Quran text kept in sync, and
/// checking or removing what is saved.
///
/// The board's "Quality" row is left out: nearly every recitation comes in
/// one quality, and there are no data-saver sources.
class DownloadSettingsScreen extends StatefulWidget {
  const DownloadSettingsScreen({super.key});

  static void open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute(settings: const RouteSettings(name: 'download_settings'), builder: (_) => const DownloadSettingsScreen()));

  @override
  State<DownloadSettingsScreen> createState() => _DownloadSettingsScreenState();
}

class _DownloadSettingsScreenState extends State<DownloadSettingsScreen> {
  Future<int>? _kept, _audio;
  int? _audioFor;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _kept = context.read<Downloads>().streamCacheBytes();
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final n = await context.read<Downloads>().verify();
    if (!mounted) return;
    setState(() => _checking = false);
    toast(context, n == 0 ? 'All saved files are complete' : '${surahCount(n)} were incomplete and were removed; save them again');
  }

  Future<void> _removeAll(int bytes) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove all downloads?'),
        content: Text('This deletes every saved recitation (${libSize(bytes)}) from this phone, and stops the Complete Quran download. '
            'The Quran text, bookmarks and notes stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove all')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await context.read<Downloads>().removeAll();
    if (mounted) toast(context, 'All downloads removed · ${libSize(bytes)} freed');
  }

  void _measureKept() {
    final f = context.read<Downloads>().streamCacheBytes();
    setState(() {
      _kept = f;
    });
  }

  Future<void> _clearKept() async {
    await context.read<Downloads>().clearStreamCache();
    if (!mounted) return;
    _measureKept();
    toast(context, 'Auto-saved plays cleared');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final l = LibColors.of(context);
    final s = context.watch<Settings>();
    final dl = context.watch<Downloads>();
    final sync = context.watch<OfflineSync>();
    final net = context.watch<NetworkStatus>();
    final top = MediaQuery.paddingOf(context).top;
    final key = Object.hash(dl.records.length, dl.records.fold<int>(0, (t, r) => t + r.bytes));
    if (_audio == null || _audioFor != key) {
      _audioFor = key;
      _audio = dl.audioBytes();
    }
    final voice = s.translationVoice.language?.split(' · ').first ?? 'translation';
    final topTint = context.isDark ? const Color(0xFF12302A) : Color.lerp(c.bg, c.emerald, 0.1)!;

    Widget section(String title, {double above = 16}) => Padding(
          padding: EdgeInsets.fromLTRB(4, above, 0, 8),
          child: Semantics(header: true, child: Text(title, style: T.ui(13, w: FontWeight.w800, color: c.fg2))),
        );

    return Scaffold(
      backgroundColor: c.bg,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, 0.4], colors: [topTint, c.bg]),
        ),
        child: Column(children: [
          Container(
            constraints: BoxConstraints(minHeight: top + 64),
            padding: EdgeInsets.fromLTRB(8, top + 10, 12, 0),
            child: Row(children: [
              RoundIcon.line(LineIcons.back, tooltip: 'Back', size: 44, iconSize: 24, onTap: () => Navigator.maybePop(context)),
              const SizedBox(width: 4),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('Library', style: T.ui(12, w: FontWeight.w600, color: c.fg2)),
                  Semantics(header: true, child: Text('Download settings', style: T.display(23, color: c.fg).copyWith(height: 1.1))),
                ]),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + MediaQuery.paddingOf(context).bottom), children: [
              section('Downloads', above: 0),
              LibCard(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(children: [
                  _SwitchRow(
                    title: 'Wi-Fi only',
                    sub: 'Big downloads wait for Wi-Fi and carry on by themselves',
                    value: s.downloadWifiOnly,
                    onChanged: (v) {
                      s.update((x) => x.downloadWifiOnly = v);
                      dl.setWifiOnly(v);
                    },
                  ),
                  Divider(height: 1, color: c.fg.withValues(alpha: 0.08)),
                  _SwitchRow(
                    title: 'Translation audio too',
                    sub: 'For Arabic + meaning: the $voice reading is saved with each surah',
                    value: s.downloadVoice,
                    onChanged: (v) => s.update((x) => x.downloadVoice = v),
                  ),
                ]),
              ),
              section('While you listen'),
              LibCard(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _SwitchRow(
                    title: 'Auto-save what you play',
                    sub: 'A surah you stream stays for next time. Oldest go first.',
                    value: s.keepPlays,
                    onChanged: (v) {
                      s.update((x) => x.keepPlays = v);
                      _measureKept();
                    },
                  ),
                  FutureBuilder<int>(
                    future: _kept,
                    builder: (_, snap) {
                      final kept = snap.data ?? 0;
                      const limit = Downloads.streamCacheLimit;
                      final mb = (kept / (1 << 20)).round();
                      if (s.keepPlays) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Semantics(
                            container: true,
                            label: '$mb MB of ${limit >> 20} MB used',
                            excludeSemantics: true,
                            child: Row(children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: LinearProgressIndicator(
                                      value: (kept / limit).clamp(0.0, 1.0), minHeight: 6, color: l.green, backgroundColor: c.fg.withValues(alpha: 0.12)),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text('$mb of ${limit >> 20} MB', style: T.ui(12.5, w: FontWeight.w700, color: l.soft)),
                            ]),
                          ),
                        );
                      }
                      if (kept == 0) return const SizedBox(height: 4);
                      // Off: nothing new is kept; what was kept can go.
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(children: [
                          Expanded(child: Text('${libSize(kept)} kept from earlier plays', style: T.ui(12.5, w: FontWeight.w700, color: l.soft))),
                          TextButton(
                            onPressed: _clearKept,
                            style: TextButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: c.gold),
                            child: Text('Clear', semanticsLabel: 'Clear auto-saved plays', style: T.ui(13.5, w: FontWeight.w800, color: c.gold)),
                          ),
                        ]),
                      );
                    },
                  ),
                ]),
              ),
              section('Quran text'),
              LibCard(
                padding: const EdgeInsets.fromLTRB(14, 0, 8, 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _SwitchRow(
                      title: 'Keep in sync on Wi-Fi',
                      sub: 'Five scripts and your translation, good for 30 days without internet',
                      value: s.wifiPrefetch,
                      label: 'Keep Quran text in sync on Wi-Fi',
                      bottom: 4,
                      onChanged: (v) {
                        s.update((x) => x.wifiPrefetch = v);
                        if (v) sync.run();
                      },
                    ),
                  ),
                  _SyncLine(sync: sync, online: net.online),
                ]),
              ),
              const SizedBox(height: 14),
              LibCard(
                padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
                child: Column(children: [
                  _ActionRow(
                    icon: LineIcons.shieldCheck,
                    iconColor: c.gold,
                    title: 'Check saved files',
                    sub: 'Finds downloads that did not finish',
                    busy: _checking,
                    onTap: dl.records.isEmpty || _checking ? null : _check,
                  ),
                  Divider(height: 1, color: c.fg.withValues(alpha: 0.08)),
                  FutureBuilder<int>(
                    future: _audio,
                    builder: (_, snap) {
                      final bytes = snap.data ?? dl.records.fold<int>(0, (t, r) => t + r.bytes);
                      final none = dl.records.isEmpty && dl.quranPlan == null && bytes == 0;
                      return _ActionRow(
                        icon: LineIcons.trash,
                        iconColor: l.coral,
                        title: 'Remove all downloads',
                        titleColor: none ? c.fg3 : l.coralText,
                        sub: none ? 'Nothing is saved' : 'Frees ${libSize(bytes)}. Text and bookmarks stay.',
                        onTap: none ? null : () => _removeAll(bytes),
                      );
                    },
                  ),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A setting with a switch: its name, a line about it, the switch.
class _SwitchRow extends StatelessWidget {
  final String title, sub;
  final String? label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final double bottom;
  const _SwitchRow({required this.title, required this.sub, required this.value, required this.onChanged, this.label, this.bottom = 12});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Padding(
      padding: EdgeInsets.only(top: 12, bottom: bottom),
      child: Row(children: [
        Expanded(
          child: ExcludeSemantics(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: T.ui(14.5, w: FontWeight.w700, color: c.fg)),
              const SizedBox(height: 2),
              Text(sub, style: T.ui(12.5, color: c.fg2, height: 1.35)),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        LibSwitch(value: value, onChanged: onChanged, label: '${label ?? title}. $sub'),
      ]),
    );
  }
}

/// How much of the Quran text is on the phone, and when it was last synced.
class _SyncLine extends StatelessWidget {
  final OfflineSync sync;
  final bool online;
  const _SyncLine({required this.sync, required this.online});

  static String _ago(DateTime d) {
    final m = DateTime.now().difference(d).inMinutes;
    if (m < 2) return 'just now';
    if (m < 60) return '$m minutes ago';
    if (m < 60 * 24) return m < 120 ? '1 hour ago' : '${m ~/ 60} hours ago';
    final days = m ~/ (60 * 24);
    return days == 1 ? 'yesterday' : '$days days ago';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final l = LibColors.of(context);
    final ready = sync.textSurahsReady;
    final all = ready >= 114;
    final text = sync.running
        ? 'Syncing ${sync.done} of ${sync.total}…'
        : '$ready of 114 surahs ready${sync.lastComplete != null ? ' · synced ${_ago(sync.lastComplete!)}' : ''}';
    return Row(children: [
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (all && !sync.running) ...[
                Padding(padding: const EdgeInsets.only(top: 1), child: LineIcon(LineIcons.checkCircle, size: 15, color: l.mint)),
                const SizedBox(width: 6),
              ],
              Expanded(child: Text(text, style: T.ui(12.5, w: FontWeight.w700, color: all && !sync.running ? l.mint : c.fg2, height: 1.3))),
            ]),
          ),
        ),
      ),
      if (online && !sync.running)
        TextButton(
          onPressed: () => sync.run(force: true),
          style: TextButton.styleFrom(minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 10), foregroundColor: c.gold),
          child: Text('Sync now', semanticsLabel: 'Sync the Quran text now', style: T.ui(13, w: FontWeight.w700, color: c.gold)),
        ),
    ]);
  }
}

/// "Check saved files", "Remove all downloads".
class _ActionRow extends StatelessWidget {
  final String icon, title, sub;
  final Color iconColor;
  final Color? titleColor;
  final bool busy;
  final VoidCallback? onTap;
  const _ActionRow({required this.icon, required this.iconColor, required this.title, required this.sub, this.titleColor, this.busy = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: '$title. $sub',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : LineIcon(icon, size: 20, color: onTap == null ? c.fg3 : iconColor),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: T.ui(14.5, w: FontWeight.w700, color: titleColor ?? c.fg)),
                  const SizedBox(height: 1),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.ui(12.5, color: c.fg2)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
