import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../data/background_pictures.dart';
import '../../data/backgrounds.dart';
import '../../data/exporter.dart';
import 'background_picture.dart';

/// Darkens a whole video behind the ayah so that white and gold can be read on
/// it, also on clouds and snow. For a video on which nothing was measured. It is
/// part of the card, so the studio and the finished video have the same.
class BackgroundShade extends StatelessWidget {
  const BackgroundShade({super.key});

  /// What the card's ink is chosen for: under the shade every video counts as dark.
  static const ground = [Color(0xFF120608)];

  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x8C120608), Color(0x94120608), Color(0xA3120608)],
            stops: [0, 0.45, 1],
          ),
        ),
      );
}

/// The card over its video, in the studio.
///
/// Played as a flip book of small pictures that FFmpeg, already in the app,
/// draws from the video: a video player would bring its own copy of the library
/// that plays the recitation, five versions newer. Until the first picture is
/// there, and where none can be made, the still from the list shows.
class BackgroundPreview extends StatefulWidget {
  final ({BackgroundVideo video, String path}) background;
  final BackgroundPictures pictures;
  final Exporter exporter;

  /// False while the video is made: the phone has enough to do.
  final bool playing;
  final Widget child;
  const BackgroundPreview({super.key, required this.background, required this.pictures, required this.exporter, required this.playing, required this.child});

  @override
  State<BackgroundPreview> createState() => _BackgroundPreviewState();
}

class _BackgroundPreviewState extends State<BackgroundPreview> {
  Directory? _dir;
  ui.Image? _page;
  Timer? _timer;
  int _number = 0;
  bool _whole = false, _opening = false;

  /// The book being played; another object for each.
  Object? _book;

  @override
  void initState() {
    super.initState();
    _draw();
  }

  @override
  void didUpdateWidget(BackgroundPreview old) {
    super.didUpdateWidget(old);
    if (old.background.path != widget.background.path || old.background.video.loops != widget.background.video.loops) {
      _close();
      _draw();
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  void _close() {
    _book = null;
    _timer?.cancel();
    _page?.dispose();
    _page = null;
    _drop(_dir);
    _dir = null;
    _number = 0;
    _whole = false;
  }

  static void _drop(Directory? d) => unawaited(d?.delete(recursive: true).then((_) {}, onError: (Object e) => debugPrint('Background preview: $e')));

  Future<void> _draw() async {
    final book = _book = Object();
    Directory? dir;
    try {
      dir = await widget.exporter.newWorkDir('frames');
      if (_book != book) return _drop(dir);
      _dir = dir;
      _timer = Timer.periodic(const Duration(milliseconds: 1000 ~/ Exporter.flipRate), (_) => _turn());
      await widget.exporter.flipBook(widget.background.path, dir, loops: widget.background.video.loops);
    } catch (e) {
      debugPrint('Background preview: $e');
    }
    if (_book == book) {
      _whole = true;
    } else if (dir?.existsSync() ?? false) {
      _drop(dir); // A picture written while the folder was being removed keeps it there.
    }
  }

  /// Shows the next picture, if it is there: they are drawn while they play.
  Future<void> _turn() async {
    final dir = _dir, book = _book;
    if (dir == null || _opening || !widget.playing || !TickerMode.valuesOf(context).enabled) return;
    if (_page != null && MediaQuery.disableAnimationsOf(context)) return;
    File at(int n) => File('${dir.path}/${'$n'.padLeft(4, '0')}.jpg');
    var n = _number + 1;
    if (!at(n).existsSync()) {
      if (!_whole || n <= 2) return;
      n = 1;
    }
    _opening = true;
    try {
      final codec = await ui.instantiateImageCodec(await at(n).readAsBytes());
      final page = (await codec.getNextFrame()).image;
      codec.dispose();
      if (_book != book) return page.dispose();
      setState(() {
        _page?.dispose();
        _page = page;
        _number = n;
      });
    } catch (e) {
      debugPrint('Background preview: $e');
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return Stack(children: [
      Positioned.fill(
        child: ExcludeSemantics(
          child: page != null
              ? RawImage(image: page, fit: BoxFit.cover, filterQuality: FilterQuality.low)
              : ColoredBox(
                  color: const Color(0xFF14231E),
                  child: BackgroundPicture(from: widget.pictures, id: widget.background.video.picture, otherwise: const SizedBox.expand()),
                ),
        ),
      ),
      widget.child,
    ]);
  }
}
