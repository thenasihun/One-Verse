import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/board.dart';
import '../data/recommend.dart';
import 'stamped_document.dart';

/// Home's suggestions as the admin panel left them: the app's own lists, with
/// those of `board/home` in their place where they are right. See
/// [HomeLists.withBoard] for what is read.
///
/// board/home is read only after board/live, and only when its stamp there
/// says it changed (see [StampedDocument]): each read counts against the free
/// daily quota. The last answer is kept on the phone, so the lists stay the
/// same without internet.
class HomePicks extends ChangeNotifier {
  /// [get] gives the document at an address, null when there is none (404),
  /// and throws when there is no answer.
  HomePicks({DateTime Function()? now, Future<Object?> Function(String url)? get}) {
    _board = StampedDocument(stamp: stamp, url: url, key: 'board_home', label: 'Home picks', now: now, get: get, use: _use);
  }

  static HomePicks instance = HomePicks();

  /// Works without a key or a sign-in: the rules let anyone read this one.
  static const url = 'https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/board/home';

  /// Its name in board/live's `stamps`.
  static const stamp = 'home';

  late final StampedDocument _board;

  /// From the last answer; null until there is one.
  HomeLists? _lists;
  Future<void>? _loading;

  /// What Home picks from now.
  HomeLists get lists => _lists ?? HomeLists.builtIn;

  /// The app's own lists, and the answer kept on the phone. Before the first
  /// screen, so Home never shows the app's own first and then others.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    if (HomeLists.builtIn.picks.isEmpty) await _safely(HomeLists.load);
    await _board.load();
  }

  /// After each answer of board/live (the notice board's `alongside`): reads
  /// board/home if its stamp says so. Done when the answer is here.
  Future<void> follow(Board board) async {
    await load();
    await _board.follow(board);
  }

  void _use(Object? document) {
    _lists = HomeLists.builtIn.withBoard(document);
    notifyListeners();
  }

  /// No suggestion is worth an error: storage may be full, the asset odd.
  static Future<void> _safely(Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      debugPrint('Home picks: $e');
    }
  }
}
