// The notice board: when the app looks for news, when a notice is on Home and
// with which picture, and what is counted. The server is played by a fake
// here, and time by the test, so hours pass at once.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/board.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_io.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog_choices.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/state/analytics.dart';
import 'package:oneverse/state/catalog_board.dart';
import 'package:oneverse/state/home_picks.dart';
import 'package:oneverse/state/notice_board.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _s = Duration(seconds: 1), _min = Duration(minutes: 1), _h = Duration(hours: 1), _day = Duration(days: 1);

/// A value as Firestore's REST API writes it.
Map<String, Object?> _fs(Object? v) => switch (v) {
      String() => {'stringValue': v},
      bool() => {'booleanValue': v},
      int() => {'integerValue': '$v'},
      Uint8List() => {'bytesValue': base64Encode(v)},
      Map() => {
          'mapValue': {
            if (v.isNotEmpty) 'fields': {for (final e in v.entries) '${e.key}': _fs(e.value)},
          },
        },
      _ => {'nullValue': null},
    };

Map<String, Object?> _document(String path, Map<String, Object?> m) => {
      'name': 'projects/nasihun-one-verse/databases/(default)/documents/$path',
      ..._fs(m)['mapValue'] as Map<String, Object?>,
    };

Map<String, Object?> _board(DateTime now, String? id,
        {String title = 'Eid', String picture = '', String below = '', String important = '', int every = 15, Duration from = Duration.zero, Duration until = const Duration(days: 9), Map<String, int>? stamps}) =>
    _document('board/live', {
      'every': every,
      'importantBelow': important,
      'stamps': ?stamps,
      if (id != null)
        'notice': {
          'id': id,
          'on': true,
          'en': {'title': title, 'subtitle': '', 'button': ''},
          'ur': <String, Object?>{},
          'picture': picture,
          'opens': {'kind': 'none'},
          'from': now.add(from).millisecondsSinceEpoch,
          'until': now.add(until).millisecondsSinceEpoch,
          'below': below,
          'closable': true,
        },
    });

final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(20, 1)]);
final _webp = Uint8List.fromList([...'RIFF'.codeUnits, 9, 0, 0, 0, ...'WEBPVP8 '.codeUnits, 1, 2, 3]);

Map<String, Object?> _image(Uint8List bytes) => _document('pictures/x', {'type': 'image/jpeg', 'data': bytes});

class _Sink implements AnalyticsSink {
  final events = <String>[];
  @override
  Future<bool> connect() async => true;
  @override
  Future<void> collect(bool on) async {}
  @override
  void event(String name, Map<String, Object> params) => events.add('$name ${params['step']} ${params['notice']}');
  @override
  void screen(String name) {}
  @override
  void property(String name, String value) {}
  @override
  void crash(Object error, StackTrace? stack, {required bool fatal}) {}
  @override
  void Function(int?) request(String url, String method) => (_) {};
  @override
  Future<String?> code() async => null;
  @override
  Future<void> forget() async {}
}

class _FullStorage extends Fake implements CacheStore {
  @override
  Future<CacheEntry?> read(String key) async => throw const FileSystemException('read');
  @override
  Future<void> write(String key, Object? data, {DateTime? fetchedAt}) async => throw const FileSystemException('No space left');
}

/// A phone with the app on it, and the panel's documents.
class _World {
  _World(this.t);
  final WidgetTester t;

  /// The documents; null and missing ones are a 404.
  Object? live;
  final pictures = <String, Object?>{};

  /// board/home and board/catalog, by the end of their address. Read alongside
  /// board/live only when [follows].
  final others = <String, Object?>{};
  bool follows = false;
  bool offline = false;

  /// Answers held back until completed: 'board', or a picture.
  final gates = <String, Completer<void>>{};
  final asked = <String>[];
  String get requests => asked.join(' ');

  String? version = '2.3.0';
  Duration clockOff = Duration.zero;
  DateTime get now => t.binding.clock.now().add(clockOff);

  NoticeBoard? _app;
  NoticeBoard get app => _app!;

  /// What the person saw, change by change: 'n1', 'n1+jpeg' or '-'.
  final saw = <String>[];
  String get card => switch ((app.showing, app.picture)) {
        (null, final p) => p == null ? '-' : 'a picture alone',
        (final n!, null) => n.id,
        (final n!, final p!) => '${n.id}+${listEquals(p, _jpeg) ? 'jpeg' : listEquals(p, _webp) ? 'webp' : 'other'}',
      };

  Completer<void> hold(String what) => gates[what] = Completer();

  Future<Object?> _get(String url) async {
    final what = url == Board.url ? 'board' : url.split('/').last;
    asked.add(what);
    await gates[what]?.future;
    if (offline) throw const NetworkException('No internet connection', offline: true);
    return what == 'board' ? live : pictures[what] ?? others[what];
  }

  /// The app is closed and opened again.
  Future<void> open() async {
    _app?.dispose();
    final home = HomePicks(now: () => now, get: _get), catalog = CatalogBoard(now: () => now, get: _get);
    final b = _app = NoticeBoard(
      now: () => now,
      get: _get,
      version: () async => version ?? (throw StateError('no version')),
      alongside: follows ? (board) => Future.wait([catalog.follow(board), home.follow(board)]) : null,
    );
    b.addListener(() => saw.add(card));
    await front();
  }

  /// The app comes to the front.
  Future<void> front() async {
    unawaited(app.check());
    await t.pump();
  }

  Future<void> pass(Duration d) => t.pump(d);
}

void main() {
  late _Sink sink;

  setUp(() {
    CacheStore.instance = MemoryCacheStore();
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    SharedPreferences.setMockInitialValues({'stats_choice': 'told'});
  });

  /// Fails too if any timer is left when the app is gone.
  void board(String name, Future<void> Function(_World w) body) => testWidgets(name, (t) async {
        Analytics.instance = Analytics(sink: sink = _Sink(), timezone: () async => 'Asia/Karachi');
        await Analytics.instance.start();
        final w = _World(t);
        await body(w);
        w._app?.dispose();
        await t.pump();
      });

  group('looking for news', () {
    board('nothing on the board (404) is an answer: no notice, and no second look for 15 minutes', (w) async {
      await w.open();
      expect((w.card, w.asked.length), ('-', 1));
      await w.pass(_min * 14);
      await w.front();
      await w.open();
      expect(w.asked, hasLength(1));
      await w.pass(_min);
      await w.front();
      expect(w.asked, hasLength(2));
    });

    board('as often as the panel says, also when the app was closed', (w) async {
      w.live = _board(w.now, 'n1', every: 60);
      await w.open();
      expect(w.card, 'n1');
      await w.pass(_min * 59);
      await w.open();
      expect((w.card, w.asked.length), ('n1', 1));
      await w.pass(_min);
      await w.open();
      expect(w.asked, hasLength(2));
    });

    board('a clock that went backwards does not block it', (w) async {
      w.live = _board(w.now, null, every: 1440);
      await w.open();
      w.clockOff = -_h * 3;
      await w.front();
      expect(w.asked, hasLength(2));
      await w.front();
      await w.open();
      expect(w.asked, hasLength(2), reason: 'by the new time it has just looked');
    });

    board('two calls at once make one request, and both are done', (w) async {
      final gate = w.hold('board');
      w.live = _board(w.now, 'n1');
      await w.open();
      var done = 0;
      unawaited(w.app.check().then((_) => done++));
      unawaited(w.app.check().then((_) => done++));
      await w.pass(_s);
      expect((done, w.asked.length), (0, 1));
      await w.pass(_min * 2);
      await w.front(); // a very slow one is not joined by a second
      expect(w.asked, hasLength(1));
      gate.complete();
      await w.pass(Duration.zero);
      expect((done, w.asked.length, w.card), (2, 1, 'n1'));
    });

    board('no answer: the last one is kept, and it asks again after a minute at the earliest', (w) async {
      w.live = _board(w.now, 'n1');
      await w.open();
      w
        ..live = null
        ..offline = true;
      await w.pass(_h);
      await w.front();
      expect((w.card, w.asked.length), ('n1', 2));
      await w.pass(_s * 59);
      await w.front();
      expect(w.asked, hasLength(2));
      w.offline = false;
      await w.pass(_s);
      await w.front();
      expect((w.card, w.asked.length), ('-', 3));
    });

    for (final (name, answer) in [('a web page', '<html>Welcome to our Wi-Fi</html>'), ('other JSON', <String, Object?>{'ok': true})]) {
      board('$name instead of the document is no answer', (w) async {
        w.live = _board(w.now, 'n1', important: '2.2.0');
        await w.open();
        w.live = answer;
        await w.pass(_h);
        await w.front();
        expect((w.card, w.app.importantBelow), ('n1', '2.2.0'));
      });
    }

    board('the important update: unknown is empty, and the last value is kept', (w) async {
      expect(NoticeBoard().importantBelow, '');
      w.live = _board(w.now, null, important: '2.4.0');
      await w.open();
      expect(w.app.importantBelow, '2.4.0');
      w.offline = true;
      await w.pass(_h);
      await w.open();
      expect(w.app.importantBelow, '2.4.0');
      w
        ..offline = false
        ..live = null;
      await w.pass(_h);
      await w.open();
      expect(w.app.importantBelow, '');
    });
  });

  group('the stored notice', () {
    /// It was on Home yesterday.
    Future<void> yesterday(_World w) async {
      w.live = _board(w.now, 'n1');
      await w.open();
      await w.pass(_day);
      w.saw.clear();
    }

    board('taken down meanwhile: not seen for a moment', (w) async {
      await yesterday(w);
      final gate = w.hold('board');
      w.live = _board(w.now, null);
      await w.open();
      await w.pass(_s * 2);
      gate.complete();
      await w.pass(_h);
      expect(w.saw, isEmpty);
    });

    board('comes after 3 seconds without an answer, and goes if a late one says so', (w) async {
      await yesterday(w);
      final gate = w.hold('board');
      w.live = null;
      await w.open();
      await w.pass(_s * 2.9);
      expect(w.card, '-');
      await w.pass(_s * 0.1);
      expect(w.card, 'n1');
      await w.front(); // the request still runs: nothing changes
      expect((w.card, w.asked.length), ('n1', 2));
      gate.complete();
      await w.pass(Duration.zero);
      expect(w.saw, ['n1', '-']);
    });

    board('is there at once when no look is due', (w) async {
      w.live = _board(w.now, 'n1');
      await w.open();
      w.hold('board');
      await w.open();
      expect((w.card, w.asked.length), ('n1', 1));
    });

    board('is there at once when the phone is offline', (w) async {
      await yesterday(w);
      NetworkStatus.instance.debugSet(NetKind.offline);
      w.hold('board');
      await w.open();
      expect(w.card, 'n1');
      await w.pass(NoticeBoard.answerWait);
    });

    board('already on screen, it stays there while the app asks', (w) async {
      await yesterday(w);
      final gate = w.hold('board');
      await w.front();
      await w.pass(_s);
      expect(w.card, 'n1');
      gate.complete();
      await w.pass(Duration.zero);
      expect(w.saw, isNot(contains('-')));
    });

    board('goes when it is taken down, with the app still open', (w) async {
      await yesterday(w);
      w.live = _board(w.now, null);
      await w.front();
      expect(w.saw, ['-']);
    });
  });

  group('its hours', () {
    board('comes and goes by itself, also after many days', (w) async {
      w.live = _board(w.now, 'n1', from: _day * 40, until: _day * 100);
      await w.open();
      await w.pass(_day * 40 - const Duration(milliseconds: 1));
      expect(w.card, '-');
      await w.pass(const Duration(milliseconds: 1));
      expect(w.card, 'n1');
      await w.pass(_day * 60 - const Duration(milliseconds: 1));
      expect(w.card, 'n1');
      await w.pass(const Duration(milliseconds: 1));
      expect(w.saw, ['n1', '-']);
      expect(w.asked, hasLength(1), reason: 'nobody opened the app again');
    });

    board('over before the app was opened: never there, and its picture is not asked for', (w) async {
      w.live = _board(w.now, 'n1', picture: 'p1', from: -_h * 2, until: -_h);
      await w.open();
      await w.pass(_day);
      expect((w.saw.length, w.requests), (0, 'board'));
    });

    board('over while the phone slept: gone as soon as the app is in front', (w) async {
      w.live = _board(w.now, 'n1', until: _h);
      await w.open();
      w.hold('board');
      w.clockOff = _h * 2; // no timer ran
      await w.front();
      expect(w.card, '-');
      await w.pass(NoticeBoard.answerWait);
      expect(w.card, '-');
    });

    board('the clock is changed while the app is open: right within the hour', (w) async {
      w.live = _board(w.now, 'n1', until: _day * 3);
      await w.open();
      w.clockOff = _day * 4;
      await w.pass(_h);
      expect(w.card, '-');
      w.clockOff = Duration.zero;
      await w.front();
      expect(w.card, 'n1');
    });

    board('over while the app waits for news', (w) async {
      w.live = _board(w.now, 'n1', until: _h);
      await w.open();
      await w.pass(_h - _s);
      w.hold('board');
      await w.open();
      await w.pass(_min);
      expect(w.saw, ['n1']);
    });
  });

  group('for some versions', () {
    board('only those below the number', (w) async {
      w.live = _board(w.now, 'n1', below: '2.4.0', picture: 'p1');
      w.version = '2.4.0';
      await w.open();
      expect((w.card, w.requests), ('-', 'board'));
      w.version = '2.3.9';
      await w.open();
      expect(w.card, 'n1');
    });

    board('a phone that does not tell its version sees what is for everyone', (w) async {
      w.version = null;
      w.live = _board(w.now, 'n1', below: '9.0.0');
      await w.open();
      expect(w.card, '-');
      w.live = _board(w.now, 'n2');
      await w.pass(_h);
      await w.front();
      expect(w.card, 'n2');
    });
  });

  group('the picture', () {
    board('the notice waits for it; it is asked for once and kept', (w) async {
      w
        ..live = _board(w.now, 'n1', picture: 'p1')
        ..pictures['p1'] = _image(_jpeg);
      final gate = w.hold('p1');
      await w.open();
      await w.pass(_s * 4);
      expect(w.card, '-');
      gate.complete();
      await w.pass(Duration.zero);
      expect(w.saw, ['n1+jpeg']);
      await w.open();
      await w.pass(_day);
      await w.open();
      expect(w.card, 'n1+jpeg');
      expect(w.asked.where((a) => a == 'p1'), hasLength(1));
    });

    board('WebP too', (w) async {
      w
        ..live = _board(w.now, 'n1', picture: 'p1')
        ..pictures['p1'] = _image(_webp);
      await w.open();
      expect(w.card, 'n1+webp');
    });

    for (final (name, document) in <(String, Object?)>[
      ('is not there', null),
      ('is no picture', _image(Uint8List.fromList(utf8.encode('<svg>not one we can draw</svg>')))),
      ('is empty', _image(Uint8List(0))),
      ('has no data', _document('pictures/p1', {'type': 'image/jpeg'})),
      ('is a web page', '<html></html>'),
    ]) {
      board('$name: the notice comes without it', (w) async {
        w
          ..live = _board(w.now, 'n1', picture: 'p1')
          ..pictures['p1'] = document;
        await w.open();
        expect(w.saw, ['n1']);
      });
    }

    board('failed: tried again a minute later at the earliest, and put on the card when the app comes to the front', (w) async {
      w.live = _board(w.now, 'n1', picture: 'p1');
      await w.open();
      await w.pass(_s * 30);
      await w.front();
      expect((w.card, w.requests), ('n1', 'board p1'));
      w.pictures['p1'] = _image(_jpeg);
      await w.pass(_s * 30);
      await w.front();
      expect((w.card, w.requests), ('n1', 'board p1 p1'), reason: 'the card does not grow while it is looked at');
      await w.front();
      expect((w.card, w.asked.length), ('n1+jpeg', 3));
      expect(w.saw, ['n1', 'n1+jpeg']);
    });

    board('slow: the notice goes first after 5 seconds, and the late picture is there the next time', (w) async {
      w
        ..live = _board(w.now, 'n1', picture: 'p1')
        ..pictures['p1'] = _image(_jpeg);
      final gate = w.hold('p1');
      await w.open();
      await w.pass(_s * 4.9);
      expect(w.card, '-');
      await w.pass(_s * 0.1);
      expect(w.card, 'n1');
      await w.pass(_min * 2);
      await w.front(); // still on its way: not asked for twice
      gate.complete();
      await w.pass(_s);
      expect((w.card, w.requests), ('n1', 'board p1'));
      await w.open();
      expect((w.card, w.asked.length), ('n1+jpeg', 2));
    });

    board('coming to the front while it is on its way asks for nothing twice', (w) async {
      w
        ..live = _board(w.now, 'n1', picture: 'p1')
        ..pictures['p1'] = _image(_jpeg);
      final gate = w.hold('p1');
      await w.open();
      await w.front();
      await w.pass(_s);
      await w.front();
      gate.complete();
      await w.pass(Duration.zero);
      expect((w.saw.join(' '), w.requests), ('n1+jpeg', 'board p1'));
    });

    board('is here before the first hour of its notice, for a phone that is offline by then', (w) async {
      w
        ..live = _board(w.now, 'n1', picture: 'p1', from: _day)
        ..pictures['p1'] = _image(_jpeg);
      await w.open();
      w.offline = true;
      await w.pass(_h * 20);
      await w.open();
      await w.pass(_h * 4);
      expect(w.saw, ['n1+jpeg']);
    });
  });

  group('another notice', () {
    Future<void> first(_World w, {Duration until = const Duration(days: 9)}) async {
      w
        ..live = _board(w.now, 'n1', picture: 'p1', until: until)
        ..pictures['p1'] = _image(_jpeg)
        ..pictures['p2'] = _image(_webp);
      await w.open();
      await w.pass(_h);
    }

    board('takes the place of the first in one step, when its picture is here', (w) async {
      await first(w);
      final gate = w.hold('p2');
      w.live = _board(w.now, 'n2', picture: 'p2');
      await w.front();
      await w.pass(_s);
      expect(w.card, 'n1+jpeg');
      gate.complete();
      await w.pass(Duration.zero);
      expect(w.saw, ['n1+jpeg', 'n2+webp']);

      // Only the new picture is still on the phone.
      final kept = (await CacheStore.instance.read('board_picture'))!.data as Map;
      expect(kept['id'], 'p2');
      expect(await CacheStore.instance.keys('board_picture'), ['board_picture']);
      await w.open();
      expect(w.asked.where((a) => a == 'p2'), hasLength(1));
    });

    board('the first one is closed while the second waits for its picture', (w) async {
      await first(w);
      final gate = w.hold('p2');
      w.live = _board(w.now, 'n2', picture: 'p2');
      await w.front();
      await w.app.close();
      expect(w.card, '-');
      gate.complete();
      await w.pass(Duration.zero);
      expect(w.saw, ['n1+jpeg', '-', 'n2+webp']);
      expect(sink.events, ['notice_card closed n1']);
    });

    board('without a picture, does not take over the old one', (w) async {
      await first(w);
      w.live = _board(w.now, 'n2');
      await w.front();
      expect(w.saw, ['n1+jpeg', 'n2']);
    });

    board('came while the first still waited for its picture, which then arrives', (w) async {
      w
        ..live = _board(w.now, 'n1', picture: 'p1')
        ..pictures['p1'] = _image(_jpeg)
        ..pictures['p2'] = _image(_webp);
      final late = w.hold('p1');
      await w.open();
      await w.pass(_h);
      w.live = _board(w.now, 'n2', picture: 'p2');
      final gate = w.hold('p2');
      await w.front();
      late.complete();
      await w.pass(_s);
      await w.front();
      expect(w.card, 'n1');
      gate.complete();
      await w.pass(_s);
      expect((w.card, w.requests), ('n2+webp', 'board p1 board p2'));
      expect(((await CacheStore.instance.read('board_picture'))!.data as Map)['id'], 'p2');
    });

    board('the same one with new words changes in place', (w) async {
      await first(w);
      w.live = _board(w.now, 'n1', picture: 'p1', title: 'Eid Mubarak');
      await w.front();
      expect(w.app.showing!.en.title, 'Eid Mubarak');
      expect(w.saw.toSet(), {'n1+jpeg'});
      expect(w.asked.where((a) => a == 'p1'), hasLength(1));
    });
  });

  group('closed', () {
    board('does not come back, but the next notice comes', (w) async {
      w.live = _board(w.now, 'n1');
      await w.open();
      await w.app.close();
      expect(w.card, '-');
      await w.front();
      await w.open();
      await w.pass(_h);
      await w.open();
      expect(w.saw, ['n1', '-']);
      w.live = _board(w.now, 'n2');
      await w.pass(_h);
      await w.front();
      expect(w.card, 'n2');
    });

    board('while the app asks: the same notice in the answer stays closed', (w) async {
      w.live = _board(w.now, 'n1');
      await w.open();
      await w.pass(_h);
      final gate = w.hold('board');
      await w.front();
      await w.app.close();
      gate.complete();
      await w.pass(_min);
      expect(w.saw, ['n1', '-']);
    });

    board('the last 20 are remembered', (w) async {
      for (var i = 1; i <= 22; i++) {
        w.live = _board(w.now, 'n$i');
        await w.open();
        expect(w.card, 'n$i');
        await w.app.close();
        await w.pass(_h);
      }
      final kept = (await SharedPreferences.getInstance()).getStringList('notice_closed')!;
      expect((kept.length, kept.first, kept.last), (20, 'n3', 'n22'));
    });

    board('with nothing there, nothing happens', (w) async {
      await w.open();
      w.app
        ..seen()
        ..tapped();
      await w.app.close();
      expect(sink.events, isEmpty);
    });
  });

  group('statistics', () {
    board('shown once for each notice, also after a restart; every tap', (w) async {
      w.live = _board(w.now, 'n1');
      await w.open();
      w.app
        ..seen()
        ..seen();
      await w.pass(_s);
      w.app
        ..seen()
        ..tapped()
        ..tapped();
      await w.open();
      w.app.seen();
      await w.app.close();
      expect(sink.events, ['notice_card shown n1', 'notice_card tap n1', 'notice_card tap n1', 'notice_card closed n1']);
    });

    board('seen before the statistics have started: counted when they have', (w) async {
      Analytics.instance = Analytics(sink: sink = _Sink(), timezone: () async => 'Asia/Karachi');
      w.live = _board(w.now, 'n1');
      await w.open();
      w.app.seen();
      await w.pass(_s);
      expect(sink.events, isEmpty);
      await Analytics.instance.start();
      await w.pass(Duration.zero);
      expect(sink.events, ['notice_card shown n1']);
    });

    board('off: not counted, and counted when it is seen after they are turned on', (w) async {
      await Analytics.instance.choose(StatsChoice.off);
      w.live = _board(w.now, 'n1');
      await w.open();
      w.app.seen();
      await w.pass(_s);
      expect(sink.events, isEmpty);
      await Analytics.instance.choose(StatsChoice.allowed);
      w.app.seen();
      await w.pass(_s);
      expect(sink.events, ['notice_card shown n1']);
    });
  });

  group('trouble', () {
    board('storage that fails: the notice is there all the same, and closes', (w) async {
      CacheStore.instance = _FullStorage();
      w
        ..live = _board(w.now, 'n1', picture: 'p1')
        ..pictures['p1'] = _image(_jpeg);
      await w.open();
      expect(w.card, 'n1+jpeg');
      await w.front();
      expect(w.asked, ['board', 'p1'], reason: 'the answer is known until the app is closed');
      await w.app.close();
      expect(w.card, '-');
    });

    board('something odd in the storage', (w) async {
      SharedPreferences.setMockInitialValues({'notice_closed': 'text', 'notice_counted': 7});
      await CacheStore.instance.write('board', ['x'], fetchedAt: w.now.subtract(_day));
      await CacheStore.instance.write('board_picture', 'x');
      w
        ..live = _board(w.now, 'n1', picture: 'p1')
        ..pictures['p1'] = _image(_jpeg);
      await w.open();
      expect(w.card, 'n1+jpeg');
    });

    for (final (what, answers) in [('board', true), ('board', false), ('p1', true), ('p1', false)]) {
      board('the app is gone while it waits for $what, which ${answers ? 'comes later' : 'never comes'}', (w) async {
        w
          ..live = _board(w.now, 'n1', picture: 'p1')
          ..pictures['p1'] = _image(_jpeg);
        final gate = w.hold(what);
        await w.open();
        final app = w.app;
        w._app = null;
        app.dispose();
        if (answers) gate.complete();
        await w.pass(Duration.zero); // a timer left behind fails the test
        await app.check();
        expect(w.saw, isEmpty);
      });
    }
  });

  group('the panel\'s other documents', () {
    board('each look is one read, of board/live, unless the panel published', (w) async {
      addTearDown(() => CatalogChoices.current = const CatalogChoices());
      w
        ..follows = true
        ..live = _board(w.now, null, stamps: {'home': 1, 'catalog': 1})
        ..others['home'] = _document('board/home', {})
        ..others['catalog'] = _document('board/catalog', {});

      /// What the next look reads, [after] this long. [open]: the app was
      /// closed meanwhile.
      Future<List<String>> look([Duration after = const Duration(minutes: 15), bool open = false]) async {
        await w.pass(after);
        final before = w.asked.length;
        await (open || w._app == null ? w.open() : w.front());
        await w.pass(Duration.zero);
        return w.asked.sublist(before)..sort();
      }

      expect(await look(Duration.zero), ['board', 'catalog', 'home'], reason: 'the first time on this phone');
      expect(await look(), ['board']);
      expect(await look(const Duration(minutes: 15), true), ['board'], reason: 'also after the app was closed');
      expect(await look(const Duration(minutes: 14)), isEmpty, reason: 'board/live says 15 minutes');

      w.live = _board(w.now, null, stamps: {'home': 2, 'catalog': 1});
      expect(await look(_min), ['board', 'home'], reason: 'Home suggestions were published');
      w.live = _board(w.now, null, stamps: {'home': 2, 'catalog': 2});
      expect(await look(), ['board', 'catalog'], reason: 'and then the catalog');
      expect(await look(), ['board']);

      w.live = _board(w.now, 'n1'); // the notice page of an older panel, without the stamps
      expect(await look(), ['board'], reason: 'the others were read less than 6 hours ago');
      expect(await look(const Duration(hours: 6)), ['board', 'catalog', 'home']);
      expect(await look(), ['board']);

      w
        ..live = _board(w.now, 'n1', stamps: {'home': 3, 'catalog': 3})
        ..offline = true;
      expect(await look(), ['board'], reason: 'without board/live their stamps are not known');
      w.offline = false;
      expect(await look(_min), ['board', 'catalog', 'home']);
      expect(w.card, 'n1', reason: 'and the notice did not wait for them');
    });
  });

  group('for real', () {
    test('kept on disk between two runs of the app', () async {
      final dir = Directory.systemTemp.createTempSync('notice');
      addTearDown(() => dir.deleteSync(recursive: true));
      Directory('${dir.path}/cache').createSync();
      final now = DateTime.now();
      final asked = <String>[];
      Future<NoticeBoard> run() async {
        CacheStore.instance = IoCacheStore(dir); // nothing left in memory
        final b = NoticeBoard(
          version: () async => '2.3.0',
          get: (url) async {
            asked.add(url);
            return url == Board.url ? _board(now, 'n1', picture: 'p1', important: '2.2.0') : _image(_jpeg);
          },
        );
        addTearDown(b.dispose);
        final shown = Completer<void>();
        b.addListener(shown.complete);
        await b.check();
        await shown.future;
        return b;
      }

      await run();
      expect(asked, [Board.url, Board.pictureUrl('p1')]);
      // The picture is written after the notice is there.
      while (!File('${dir.path}/cache/board_picture.json').existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final again = await run();
      expect((again.showing!.id, again.importantBelow), ('n1', '2.2.0'));
      expect(again.picture, _jpeg);
      expect(asked, hasLength(2));
    });

    test('through the app\'s own network code: a document, a 404, a server in trouble, no connection', () async {
      final before = Api.instance.dio.httpClientAdapter;
      addTearDown(() => Api.instance.dio.httpClientAdapter = before);
      final server = Api.instance.dio.httpClientAdapter = _Server();
      Future<(String, int)> after(int? status, String body, {bool stored = true}) async {
        CacheStore.instance = MemoryCacheStore();
        final old = DateTime.now().subtract(_day);
        if (stored) await CacheStore.instance.write('board', _board(old, null, important: '1.0.0'), fetchedAt: old);
        server
          ..status = status
          ..body = body
          ..asked = 0;
        final b = NoticeBoard(version: () async => '2.3.0');
        addTearDown(b.dispose);
        await b.check();
        return (b.importantBelow, server.asked);
      }

      expect(await after(200, jsonEncode(_board(DateTime.now(), null, important: '2.4.0'))), ('2.4.0', 1));
      expect(await after(404, '{"error": {"code": 404, "status": "NOT_FOUND"}}'), ('', 1));
      expect(await after(429, '{"error": {"code": 429, "status": "RESOURCE_EXHAUSTED"}}'), ('1.0.0', 1));
      expect(await after(500, 'x'), ('1.0.0', 1));
      expect(await after(null, ''), ('1.0.0', 1));
    });
  });
}

class _Server implements HttpClientAdapter {
  int? status;
  String body = '';
  int asked = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    expect(options.uri.toString(), startsWith('https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/'));
    asked++;
    final s = status;
    if (s == null) throw const SocketException('No route to host');
    return ResponseBody.fromString(body, s, headers: {
      'content-type': ['application/json; charset=UTF-8'],
    });
  }

  @override
  void close({bool force = false}) {}
}
