import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../data/background_pictures.dart';
import '../../data/backgrounds.dart';
import 'background_picture.dart';
import 'common.dart';

/// What lies behind the ayah of a video: the colours, or a video from the admin
/// panel's list. Without such a list this is just [colours].
///
/// It fills the studio's tray and scrolls by itself, so that only the tiles in
/// view are built, and only their pictures are fetched.
class BackgroundTool extends StatefulWidget {
  final Backgrounds backgrounds;

  /// Videos is chosen, not Colours.
  final bool moving;

  /// The studio's own switch between the two.
  final Widget switcher;
  final Widget colours;

  /// The studio's own button for one of a few choices.
  final Widget Function(String label, bool selected, VoidCallback onTap) choice;
  const BackgroundTool({super.key, required this.backgrounds, required this.moving, required this.switcher, required this.colours, required this.choice});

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
        builder: (context, _) {
          final list = widget.backgrounds.videos.isNotEmpty;
          if (list && widget.moving) return _Videos(widget.backgrounds, switcher: widget.switcher, choice: widget.choice);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              if (list) ...[widget.switcher, const SizedBox(height: 12)],
              widget.colours,
            ]),
          );
        },
      );
}

/// The list: all of it by group, four of each, or one group whole.
class _Videos extends StatefulWidget {
  final Backgrounds backgrounds;
  final Widget switcher;
  final Widget Function(String label, bool selected, VoidCallback onTap) choice;
  const _Videos(this.backgrounds, {required this.switcher, required this.choice});

  @override
  State<_Videos> createState() => _VideosState();
}

class _VideosState extends State<_Videos> {
  static const _across = 4, _gap = 8.0, _groupsHigh = 48.0;

  final _down = ScrollController(), _along = ScrollController();
  final _above = GlobalKey();
  final _chips = <String?, GlobalKey>{};

  /// The group chosen; null for All.
  String? _group;

  /// A video brought to the front of its group's row, because it was chosen
  /// and is not among the first. It stays there when another one is tapped,
  /// so that the row does not move under the finger.
  final _front = <String, String>{};

  /// The tile tapped last.
  BuildContext? _tapped;

  @override
  void dispose() {
    _down.dispose();
    _along.dispose();
    super.dispose();
  }

  void _choose(String? group) {
    if (group == _group) return;
    HapticFeedback.selectionClick();
    setState(() {
      _group = group;
      _front.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // From its first tile, with the groups still at the top.
      final top = _above.currentContext?.size?.height ?? 0;
      if (_down.offset > top) _down.jumpTo(top);
      final chip = _chips[group]?.currentContext?.findRenderObject();
      if (chip == null) return;
      final still = MediaQuery.disableAnimationsOf(context);
      _along.position.ensureVisible(chip, alignment: 0.5, duration: still ? Duration.zero : const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  /// Brings the tapped tile, on which its progress shows, out from under the
  /// line that came up below the list.
  void _uncover() {
    final tile = _tapped;
    if (!widget.backgrounds.getting && widget.backgrounds.problem == null) return; // it went away again
    if (tile == null || !tile.mounted) return;
    final box = tile.findRenderObject()! as RenderBox, view = _down.position.context.notificationContext!.findRenderObject()! as RenderBox;
    final top = box.localToGlobal(Offset.zero, ancestor: view).dy;
    final by = math.min(top + box.size.height + _gap - view.size.height, top - _groupsHigh - _gap);
    if (by <= 0) return;
    final to = math.min(_down.offset + by, _down.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) return _down.jumpTo(to);
    _down.animateTo(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  /// The four of a group that show under All: the first ones, and always the chosen one.
  List<BackgroundVideo> _row(String name, List<BackgroundVideo> videos) {
    List<BackgroundVideo> four() => [
          ...videos.where((v) => v.id == _front[name]),
          ...videos.where((v) => v.id != _front[name]),
        ].take(_across).toList();
    final row = four(), id = widget.backgrounds.picked?.id;
    if (!videos.any((v) => v.id == id) || row.any((v) => v.id == id)) return row;
    _front[name] = id!;
    return four();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov, b = widget.backgrounds;
    final groups = BackgroundVideo.groups(b.videos);
    // The panel may have taken the group away meanwhile.
    final chosen = groups.where((g) => g.name == _group).firstOrNull;
    final shown = b.shown?.video;

    Widget tile(BackgroundVideo v) => _Tile(
          v,
          key: ValueKey(v.id),
          pictures: b.pictures,
          picked: v.id == b.picked?.id,
          here: v.id == b.picked?.id && v.id == shown?.id,
          progress: b.getting && v.id == b.picked?.id ? b.progress : null,
          onTap: (tile) {
            _tapped = tile;
            b.pick(v);
          },
        );

    Widget chip(String? group, String label) {
      void onTap() => _choose(group);
      final selected = group == chosen?.name;
      return Semantics(
        key: _chips[group] ??= GlobalKey(),
        button: true,
        selected: selected,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        // The space above and below the chip is part of it for a finger.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: _groupsHigh),
            child: Center(widthFactor: 1, child: widget.choice(label, selected, onTap)),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        // The groups stay at the top, inside the tray's round corners.
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(21)),
          child: CustomScrollView(
            controller: _down,
            slivers: [
              SliverToBoxAdapter(child: Padding(key: _above, padding: const EdgeInsets.fromLTRB(16, 14, 16, 2), child: widget.switcher)),
              if (groups.isNotEmpty)
                PinnedHeaderSliver(
                  child: ColoredBox(
                    color: c.surface,
                    child: SingleChildScrollView(
                      controller: _along,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(children: [
                        chip(null, 'All'),
                        for (final g in groups) ...[const SizedBox(width: 8), chip(g.name, g.name)],
                      ]),
                    ),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, groups.isEmpty ? 8 : 0, 16, chosen == null && groups.isNotEmpty ? 0 : 8),
                sliver: SliverToBoxAdapter(
                  child: Text(shown == null ? 'Pick a video to move behind the ayah' : '${shown.name} · moves behind the ayah',
                      style: T.ui(12.5, w: FontWeight.w700, color: c.fg2, height: 1.3)),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                sliver: groups.isNotEmpty && chosen == null
                    ? SliverList.builder(
                        itemCount: groups.length,
                        itemBuilder: (_, i) {
                          final (:name, :videos) = groups[i];
                          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            _Heading(name, onAll: () => _choose(name)),
                            LayoutBuilder(
                              builder: (_, box) => Row(children: [
                                for (final (i, v) in _row(name, videos).indexed) ...[
                                  if (i > 0) const SizedBox(width: _gap),
                                  SizedBox(width: (box.maxWidth - _gap * (_across - 1)) / _across, child: AspectRatio(aspectRatio: 3 / 4, child: tile(v))),
                                ],
                              ]),
                            ),
                          ]);
                        },
                      )
                    : SliverGrid.builder(
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: _across, mainAxisSpacing: _gap, crossAxisSpacing: _gap, childAspectRatio: 3 / 4),
                        itemCount: (chosen?.videos ?? b.videos).length,
                        itemBuilder: (_, i) => tile((chosen?.videos ?? b.videos)[i]),
                      ),
              ),
            ],
          ),
        ),
      ),
      // Slides in, so that a video already on the phone does not make it flash.
      AnimatedSize(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        onEnd: _uncover,
        child: b.picked != null && (b.getting || b.problem != null) ? _Now(b, b.picked!) : const SizedBox(width: double.infinity),
      ),
    ]);
  }
}

/// A group's name over its row, and the way to all of it.
class _Heading extends StatelessWidget {
  final String name;
  final VoidCallback onAll;
  const _Heading(this.name, {required this.onAll});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Row(children: [
      Expanded(
        child: Semantics(header: true, child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.ui(13, w: FontWeight.w800, color: c.fg))),
      ),
      Semantics(
        button: true,
        label: 'See all, $name',
        onTap: onAll,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onAll,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64, minHeight: 40),
            child: Align(
              alignment: Alignment.centerRight,
              widthFactor: 1,
              child: Text('See all', style: T.ui(12.5, w: FontWeight.w800, color: c.gold)),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// The video on its way, or why it is not here. Under the list, where it is
/// seen however far that is scrolled.
class _Now extends StatelessWidget {
  final Backgrounds b;
  final BackgroundVideo video;
  const _Now(this.b, this.video);

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final problem = b.problem;
    return Container(
      padding: const EdgeInsets.only(left: 16, right: 6),
      constraints: const BoxConstraints(minHeight: 41),
      decoration: BoxDecoration(color: c.surface, border: Border(top: BorderSide(color: c.line))),
      child: Row(children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(problem ?? 'Getting “${video.name}” · ${fmtBytes(video.bytes)}, once',
                style: T.ui(12.5, w: FontWeight.w700, color: problem != null ? c.gold : c.fg2, height: 1.3)),
          ),
        ),
        TextButton(
          onPressed: problem != null ? () => b.pick(video) : b.cancel,
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(48, 40), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          child: Text(problem != null ? 'Try again' : 'Cancel', style: T.ui(13, w: FontWeight.w800, color: c.gold)),
        ),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  final BackgroundVideo video;
  final BackgroundPictures pictures;
  final bool picked;

  /// It moves behind the ayah now.
  final bool here;

  /// While it is on its way.
  final ValueNotifier<double>? progress;
  final ValueChanged<BuildContext> onTap;
  const _Tile(this.video, {super.key, required this.pictures, required this.picked, required this.here, required this.progress, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Semantics(
      button: true,
      selected: picked,
      label: 'Video ${video.name}',
      onTap: () => onTap(context),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => onTap(context),
        child: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: ColoredBox(
              color: c.raised2,
              child: Stack(fit: StackFit.expand, children: [
                BackgroundPicture(from: pictures, id: video.picture, otherwise: Icon(Icons.movie_outlined, color: c.fg3)),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(6, 14, 6, 5),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB3000000)]),
                    ),
                    child: Text(video.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.ui(10.5, w: FontWeight.w700, color: Colors.white).copyWith(shadows: const [Shadow(color: Color(0x99000000), blurRadius: 3)])),
                  ),
                ),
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
          ),
          // Around the picture with a little air, so that it shows on any of them.
          if (picked)
            Positioned.fill(
              left: -4,
              top: -4,
              right: -4,
              bottom: -4,
              child: DecoratedBox(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.gold, width: 2.5)),
              ),
            ),
          if (here)
            Positioned(
              top: 5,
              right: 5,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(color: c.gold, shape: BoxShape.circle),
                child: Icon(Icons.check_rounded, size: 15, color: c.goldInk),
              ),
            ),
        ]),
      ),
    );
  }
}
