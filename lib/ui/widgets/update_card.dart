import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../state/analytics.dart';
import '../../state/app_update.dart';
import '../../state/listening_log.dart';
import '../../state/playback.dart';
import 'common.dart';

/// "A new version is ready", at the top of Home. Takes no room when there is
/// nothing to say.
class UpdateCard extends StatelessWidget {
  const UpdateCard({super.key});

  @override
  Widget build(BuildContext context) {
    // In front: Home is the open tab, and no page or sheet covers it.
    final front = Visibility.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    return ListenableBuilder(
      listenable: AppUpdate.instance,
      builder: (context, _) {
        final u = AppUpdate.instance;
        if (u.visible && front) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(u.seen()));
        return AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: u.visible && u.state != UpdateState.none
              ? Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 14), child: _Card(u))
              : const SizedBox(width: double.infinity),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  final AppUpdate u;
  const _Card(this.u);

  /// Play closes the app: keep the place and today's minutes first.
  Future<void> _restart(BuildContext context) async {
    context.read<Playback>().saveSession();
    await context.read<ListeningLog>().flush();
    Analytics.instance.flush();
    await u.install();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final (icon, title, text) = switch (u.state) {
      UpdateState.downloading => (Icons.system_update_rounded, 'Downloading the update', 'You can keep listening. We tell you when it is ready.'),
      UpdateState.ready => (Icons.restart_alt_rounded, 'The update is downloaded', 'One Verse closes for a moment and opens again. Your place is kept.'),
      UpdateState.failed => (Icons.system_update_rounded, 'The update stopped', 'You can finish it in Google Play.'),
      _ => (Icons.system_update_rounded, 'A new version is ready', 'It downloads while you keep listening.'),
    };
    final buttons = switch (u.state) {
      UpdateState.downloading => const <Widget>[],
      UpdateState.ready => [
          GoldButton('Restart now', onTap: () => _restart(context)),
          GhostButton('Later', onTap: u.later),
        ],
      UpdateState.failed => [
          GoldButton('Open Google Play', onTap: u.openStore),
          GhostButton('Tomorrow', onTap: u.later),
        ],
      _ => [
          GoldButton('Update', onTap: u.update),
          GhostButton('Tomorrow', onTap: u.later),
        ],
    };
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: c.line2)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: c.goldWash, borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, size: 24, color: c.gold),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: T.ui(16.5, w: FontWeight.w700, color: c.fg, height: 1.3)),
                const SizedBox(height: 3),
                Text(text, style: T.ui(13.5, color: c.fg2, height: 1.45)),
              ]),
            ),
          ]),
          if (buttons.isEmpty) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: u.progress,
              minHeight: 6,
              color: c.gold,
              backgroundColor: c.line2,
              borderRadius: BorderRadius.circular(9),
              semanticsLabel: title,
            ),
          ] else ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: buttons),
          ],
        ]),
      ),
    );
  }
}
