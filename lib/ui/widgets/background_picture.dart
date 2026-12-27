import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/background_pictures.dart';

/// The small picture of a video, asked for when this is first built. Until it
/// is here nothing is drawn, so what lies under it shows.
class BackgroundPicture extends StatefulWidget {
  final BackgroundPictures from;
  final String id;

  /// Shown when it cannot be had. The next time it is built it is asked for again.
  final Widget otherwise;
  const BackgroundPicture({super.key, required this.from, required this.id, required this.otherwise});

  @override
  State<BackgroundPicture> createState() => _BackgroundPictureState();
}

class _BackgroundPictureState extends State<BackgroundPicture> {
  Uint8List? _bytes;
  bool _none = false;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void didUpdateWidget(BackgroundPicture old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _find();
  }

  void _find() {
    final id = widget.id;
    _bytes = widget.from.here(id);
    _none = false;
    if (_bytes != null) return;
    widget.from.of(id).then((bytes) {
      if (!mounted || widget.id != id) return;
      setState(() {
        _bytes = bytes;
        _none = bytes == null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_none) return widget.otherwise;
    final bytes = _bytes;
    return bytes == null
        ? const SizedBox.expand()
        : Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true, errorBuilder: (_, _, _) => widget.otherwise);
  }
}
