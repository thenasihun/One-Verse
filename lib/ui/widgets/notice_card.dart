import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../data/board.dart';
import '../../data/repository.dart';
import '../../state/app_update.dart';
import '../../state/notice_board.dart';
import '../../state/settings.dart';
import '../playlists_screen.dart';
import '../shell.dart';
import '../study.dart';
import 'common.dart';

/// Opens what a notice leads to.
Future<void> openNoticeTarget(BuildContext context, NoticeTarget to) async {
  switch (to.screen) {
    case NoticeScreen.surahs:
      goToTab(1);
    case NoticeScreen.progress:
      goToTab(2);
    case NoticeScreen.library:
      goToTab(3);
    case NoticeScreen.playlists:
      PlaylistsScreen.open(context);
    case NoticeScreen.bookmarks:
      BookmarksScreen.open(context);
    case null:
  }
  if (to.place case (:final surah, :final ayah)) {
    Nav.surah(context, surah, ayah: math.min(ayah, context.read<QuranRepository>().surah(surah).ayahs));
  }
  if (to.link case final link?) {
    final ok = await launchUrl(link, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && context.mounted) toast(context, 'Could not open the link');
  }
}

/// The notice from the admin panel, at the top of Home. Takes no room when
/// there is none, and waits while the update card is there.
class NoticeCard extends StatelessWidget {
  const NoticeCard({super.key});

  @override
  Widget build(BuildContext context) {
    // In front: Home is the open tab, and no page or sheet covers it.
    final front = Visibility.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    final readsUrdu = context.watch<QuranRepository>().translationById(context.watch<Settings>().translationId).urdu;
    return ListenableBuilder(
      listenable: Listenable.merge([NoticeBoard.instance, AppUpdate.instance]),
      builder: (context, _) {
        final board = NoticeBoard.instance;
        final notice = AppUpdate.instance.visible ? null : board.showing;
        if (notice != null && front) WidgetsBinding.instance.addPostFrameCallback((_) => board.seen());
        return AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: notice != null
              ? Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 14), child: _Card(notice, board.picture, readsUrdu ? notice.ur : null))
              : const SizedBox(width: double.infinity),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  final Notice notice;
  final Uint8List? picture;

  /// Null: the English is shown.
  final NoticeText? ur;
  const _Card(this.notice, this.picture, this.ur);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final urdu = ur != null, picture = this.picture;
    final (:title, :subtitle, :button) = ur ?? notice.en;
    return Directionality(
      textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
      child: Semantics(
        container: true,
        child: Material(
          color: c.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: c.line2)),
          clipBehavior: Clip.antiAlias,
          child: Stack(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (picture != null)
                AspectRatio(
                  aspectRatio: 10 / 3,
                  child: Image.memory(
                    picture,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => const Art(seed: 0, radius: BorderRadius.zero),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(16, urdu ? 8 : 13, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    // Clear of the close button.
                    padding: EdgeInsetsDirectional.only(end: picture == null && notice.closable ? 30 : 0),
                    child: Text(title, style: _style(urdu ? 17 : 16.5, FontWeight.w700, c.fg, urdu ? 2.1 : 1.3)),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    if (!urdu) const SizedBox(height: 3),
                    Text(subtitle, style: _style(urdu ? 14 : 13.5, FontWeight.w500, c.fg2, urdu ? 2.2 : 1.45)),
                  ],
                  if (button.isNotEmpty && !notice.opens.isNone) ...[
                    const SizedBox(height: 12),
                    Align(alignment: AlignmentDirectional.centerStart, child: _button(context, button)),
                  ],
                ]),
              ),
            ]),
            if (notice.closable)
              // 34 to look at and 48 to touch.
              PositionedDirectional(
                top: 1,
                end: 1,
                child: IconButton(
                  onPressed: () => unawaited(NoticeBoard.instance.close()),
                  tooltip: 'Close this notice',
                  iconSize: 18,
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(34),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.padded,
                    // Dark in both themes: the picture may have any colour.
                    backgroundColor: picture == null ? null : OvColors.dark.scrim,
                    foregroundColor: picture == null ? c.fg2 : Colors.white,
                  ),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  TextStyle _style(double size, FontWeight w, Color color, double height) =>
      T.ui(size, w: w, color: color, height: height).copyWith(fontFamily: ur == null ? null : AppFonts.urdu);

  /// A [GoldButton] that can be Urdu, and that grows with a large text size
  /// rather than cut its text.
  Widget _button(BuildContext context, String label) {
    final c = context.ov;
    return Semantics(
      container: true,
      button: true,
      child: Material(
        color: c.gold,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () {
            NoticeBoard.instance.tapped();
            unawaited(openNoticeTarget(context, notice.opens));
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(label, textAlign: TextAlign.center, style: _style(15, FontWeight.w700, c.goldInk, ur == null ? 1.2 : 2.2)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
