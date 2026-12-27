import 'dart:async';

import 'package:flutter/foundation.dart';

import 'board.dart';
import 'cache_store.dart';

/// The small pictures of the videos on the list, each a document in `pictures/`.
///
/// One is asked for when its tile is built, [most] at a time, and then kept on
/// the phone for good: such a document never changes, a new picture has a new id.
class BackgroundPictures {
  BackgroundPictures(this._get);

  /// Gives the document at an address, null when there is none, and throws
  /// when there is no answer.
  final Future<Object?> Function(String url) _get;

  /// So many are on their way at once.
  static const most = 4;
  static const _prefix = 'video_picture_'; // in CacheStore

  final _here = <String, Uint8List>{};
  final _coming = <String, Future<Uint8List?>>{};
  final _waiting = <Completer<void>>[];
  int _busy = 0;
  bool _gone = false;

  /// The picture, when it was shown before on this visit.
  Uint8List? here(String id) => _here[id];

  /// From the phone, or else from the panel. Null when it cannot be had: the
  /// next one to ask tries again.
  Future<Uint8List?> of(String id) => _coming[id] ??= _find(id).whenComplete(() {
        _coming.remove(id);
      });

  Future<Uint8List?> _find(String id) async {
    var bytes = _here[id];
    if (bytes != null) return bytes;
    try {
      bytes = Board.picture((await CacheStore.instance.read('$_prefix$id'))?.data);
    } catch (e) {
      debugPrint('Video picture $id: $e');
    }
    bytes ??= await _fetch(id);
    if (bytes != null) _here[id] = bytes;
    return bytes;
  }

  Future<Uint8List?> _fetch(String id) async {
    if (_busy >= most) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future; // whoever is done hands over the place
    } else {
      _busy++;
    }
    Uint8List? bytes;
    try {
      if (_gone) return null;
      final document = await _get(Board.pictureUrl(id));
      bytes = Board.picture(document);
      if (bytes != null) await CacheStore.instance.write('$_prefix$id', document);
    } catch (e) {
      debugPrint('Video picture $id: $e'); // also a full phone: the picture shows all the same
    } finally {
      // The last one asked for goes first: after a scroll that is the one in view.
      if (_waiting.isNotEmpty) {
        _waiting.removeLast().complete();
      } else {
        _busy--;
      }
    }
    return bytes;
  }

  /// Takes the pictures off the phone whose video is no longer on the list.
  Future<void> keepOnly(Set<String> ids) async {
    _here.removeWhere((id, _) => !ids.contains(id));
    for (final key in await CacheStore.instance.keys(_prefix)) {
      if (!ids.contains(key.substring(_prefix.length))) await CacheStore.instance.delete(key);
    }
  }

  /// The studio is closed: what still waits is not asked for.
  void stop() => _gone = true;
}
