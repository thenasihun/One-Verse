import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../data/deletion.dart';
import '../state/analytics.dart';
import 'screens/about_screen.dart' show Links;
import 'widgets/common.dart';

/// Shown once: what is counted and how to turn it off. In the EEA, the UK and
/// Switzerland it is a question, and closing it means no.
Future<void> showStatsNoticeIfDue(BuildContext context) async {
  final a = Analytics.instance;
  await a.ready;
  if (!a.noticeDue || !context.mounted) return;
  final ask = a.askFirst;
  final yes = await showOvSheet<bool>(context, title: ask ? 'May we count how the app is used?' : 'Helping One Verse improve', builder: (ctx) {
    final c = ctx.ov;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        ask
            ? 'It shows us what to fix and improve: which screens are opened, which surahs and reciters are played, and what goes wrong. Nothing is counted unless you allow it.'
            : 'One Verse now counts how it is used, so we know what to fix and improve: which screens are opened, which surahs and reciters are played, and what goes wrong.',
        style: T.ui(14.5, color: c.fg2, height: 1.5),
      ),
      const SizedBox(height: 14),
      const _Points(),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(child: GhostButton(ask ? 'No, thanks' : 'Turn off', onTap: () => Navigator.pop(ctx, false))),
        const SizedBox(width: 10),
        // Yes and no look the same where it is a question: neither is pushed.
        Expanded(child: ask ? GhostButton('Allow', onTap: () => Navigator.pop(ctx, true)) : GoldButton('OK', onTap: () => Navigator.pop(ctx, true))),
      ]),
    ]);
  });
  await a.choose(switch (yes) {
    true => ask ? StatsChoice.allowed : StatsChoice.told,
    false => StatsChoice.off,
    // Closed without a button: told, or not allowed where a yes is needed.
    null => ask ? StatsChoice.off : StatsChoice.told,
  });
}

/// A deletion request is on its way. It goes on when the sheet is closed.
final _asking = ValueNotifier(false);

/// Settings › Privacy and statistics.
void showStatsSheet(BuildContext context) {
  showOvSheet(context, title: 'Privacy and statistics', builder: (ctx) {
    final c = ctx.ov;
    return ListenableBuilder(
      listenable: Listenable.merge([Analytics.instance, _asking]),
      builder: (_, _) {
        final a = Analytics.instance;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: a.on,
            onChanged: !a.available ? null : (v) => a.choose(v ? StatsChoice.allowed : StatsChoice.off),
            title: Text('Share usage statistics', style: T.ui(15, w: FontWeight.w700, color: c.fg)),
            subtitle: Text(
              a.available ? 'Screens opened, surahs and reciters played, errors and crashes' : 'This build of the app does not collect any',
              style: T.ui(12.5, color: c.fg2, height: 1.4),
            ),
          ),
          const SizedBox(height: 8),
          const _Points(),
          const SizedBox(height: 16),
          GhostButton(_asking.value ? 'Sending your request…' : 'Delete my data', onTap: !a.available || _asking.value ? null : () => _delete(ctx)),
          const SizedBox(height: 8),
          GhostButton('Privacy policy', onTap: () => launchUrl(Uri.parse(Links.privacy), mode: LaunchMode.externalApplication)),
        ]);
      },
    );
  });
}

Future<void> _delete(BuildContext context) async {
  // Outlives the sheet, so the answer is also seen after it was closed.
  final app = Navigator.of(context, rootNavigator: true);
  final sure = await _say(
    app,
    'Delete my data?',
    'Statistics are turned off and cleared from this phone now. To delete what was already sent, we get a request with '
        'the random code of this install, and nothing else. We ask Google to delete the data within 7 days, '
        'and Google finishes within about two months. Crash reports (90 days) and speed data (60 days) '
        'expire by themselves.\n\n'
        'Your bookmarks, playlists and downloads are not touched.',
    yes: 'Delete',
    no: 'Cancel',
  );
  if (!sure || _asking.value) return;
  final List<String> left;
  _asking.value = true;
  try {
    final codes = await Analytics.instance.forgetMe();
    if (codes == null) {
      if (context.mounted) toast(context, 'Statistics are off. Nothing had been sent from this phone.');
      return;
    }
    left = await Deletion.ask(codes.split(', '));
  } finally {
    _asking.value = false;
  }
  if (left.isEmpty) {
    await _say(app, 'We have your request', 'We ask Google to delete the data within 7 days. Statistics are off.', yes: 'OK');
    return;
  }
  final mail = await _say(
    app,
    'Please send it by email',
    'Statistics are off, but your request could not be sent from here. Your email app opens with it instead: please send it. '
        'Or try again later: this phone keeps the code.',
    yes: 'Open email',
    no: 'Later',
  );
  if (mail) await _email(app, left.join(', '));
}

Future<void> _email(NavigatorState app, String code) async {
  final mail = Uri.parse('mailto:${Links.email}?subject=${Uri.encodeComponent('One Verse: delete my data')}'
      '&body=${Uri.encodeComponent('Please delete the statistics of this app install.\n\nCode: $code')}');
  final opened = await launchUrl(mail).catchError((_) => false);
  if (opened) return;
  await Clipboard.setData(ClipboardData(text: code));
  await _say(app, 'No email app here', 'Your code is copied. Please send it to ${Links.email}.', yes: 'OK');
}

/// True for [yes]. False for [no], for a tap next to it, and when the app is
/// gone.
Future<bool> _say(NavigatorState app, String title, String text, {required String yes, String? no}) async {
  if (!app.mounted) return false;
  final answer = await showDialog<bool>(
    context: app.context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        if (no != null) TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  return answer ?? false;
}

class _Points extends StatelessWidget {
  const _Points();

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    Widget line(IconData i, String t) => Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 18, color: c.gold),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: T.ui(13.5, color: c.fg, height: 1.4))),
          ]),
        );
    return Column(children: [
      line(Icons.person_off_outlined, 'No name, email or account. A random code stands for this install.'),
      line(Icons.edit_off_outlined, 'Your notes, playlist names and searches are never sent to us.'),
      line(Icons.money_off_rounded, 'No ads. The data is never sold or used for advertising.'),
      line(Icons.cloud_outlined, 'Google Firebase stores it for us, with your phone model and approximate area.'),
    ]);
  }
}
