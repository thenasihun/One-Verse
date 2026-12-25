import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/backgrounds.dart';
import 'common.dart';

/// What lies behind the ayah of a video: the colours, or a video from the admin
/// panel's list. Without such a list this is just [colours].
class BackgroundTool extends StatefulWidget {
  final Backgrounds backgrounds;

  /// Videos is chosen, not Colours.
  final bool moving;
  final ValueChanged<bool> onMoving;
  final Widget colours;

  /// The studio's own button for one of a few choices.
  final Widget Function(String label, bool selected, VoidCallback onTap) choice;
  const BackgroundTool({super.key, required this.backgrounds, required this.moving, required this.onMoving, required this.colours, required this.choice});

  @override
  State<BackgroundTool> createState() => _BackgroundToolState();
}

class _BackgroundToolState extends State<BackgroundTool> {
  @override
  void initState() {
    super.initState();
    widget.backgrounds.look();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.backgrounds,
        builder: (context, _) => widget.backgrounds.videos.isEmpty
            ? widget.colours
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  widget.choice('Colours', !widget.moving, () => widget.onMoving(false)),
                  const SizedBox(width: 8),
                  widget.choice('Videos', widget.moving, () => widget.onMoving(true)),
                ]),
                SizedBox(height: widget.moving ? 4 : 12),
                if (widget.moving) _Videos(widget.backgrounds) else widget.colours,
              ]),
      );
}

class _Videos extends StatelessWidget {
  final Backgrounds b;
  const _Videos(this.b);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final v = b.picked;
    final (says, does, action) = switch (v) {
      null => ('Pick a video to move behind the ayah', null, null),
      _ when b.getting => ('Getting “${v.name}” · ${fmtBytes(v.bytes)}, once', 'Cancel', b.cancel),
      _ when b.problem != null => (b.problem!, 'Try again', () => b.pick(v)),
      _ => ('${v.name} · moves behind the ayah', null, null),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(says, style: T.ui(12.5, w: FontWeight.w700, color: b.problem != null ? c.gold : c.fg2, height: 1.3)),
            ),
          ),
          if (does != null)
            TextButton(
              onPressed: action,
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(48, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              child: Text(does, style: T.ui(13, w: FontWeight.w800, color: c.gold)),
            ),
        ]),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, x) in b.videos.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            _Tile(x, picked: x.id == v?.id, progress: b.getting && x.id == v?.id ? b.progress : null, onTap: () => b.pick(x)),
          ],
        ]),
      ),
    ]);
  }
}

class _Tile extends StatelessWidget {
  final BackgroundVideo video;
  final bool picked;

  /// While it is on its way.
  final ValueNotifier<double>? progress;
  final VoidCallback onTap;
  const _Tile(this.video, {required this.picked, required this.progress, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Semantics(
      button: true,
      selected: picked,
      label: 'Video ${video.name}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 58,
          child: Column(children: [
            Container(
              width: 58,
              height: 84,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(12)),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: picked ? c.gold : c.line2, width: picked ? 2.5 : 1),
              ),
              child: Stack(fit: StackFit.expand, children: [
                Image.memory(video.thumb, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => Icon(Icons.movie_outlined, color: c.fg3)),
                if (progress != null)
                  Center(
                    child: Container(
                      width: 34,
                      height: 34,
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                      child: ValueListenableBuilder<double>(
                        valueListenable: progress!,
                        builder: (_, p, _) => CircularProgressIndicator(
                          value: p == 0 ? null : p,
                          strokeWidth: 3.2,
                          strokeCap: StrokeCap.round,
                          color: const Color(0xFFE2BE4F),
                          backgroundColor: const Color(0x4DFFFFFF),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 4),
            Text(video.name,
                maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: T.ui(11.5, w: FontWeight.w600, color: picked ? c.fg : c.fg2, height: 1.25)),
          ]),
        ),
      ),
    );
  }
}
