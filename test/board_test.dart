// What the admin panel says, as Firestore's REST API sends it.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/board.dart';

const _answer = r'''
{
  "name": "projects/nasihun-one-verse/databases/(default)/documents/board/live",
  "fields": {
    "every": {"integerValue": "30"},
    "importantBelow": {"stringValue": "2.4.0"},
    "notice": {
      "mapValue": {
        "fields": {
          "id": {"stringValue": "n-1766620800"},
          "on": {"booleanValue": true},
          "en": {"mapValue": {"fields": {
            "title": {"stringValue": "Surah Al-Kahf, every Friday"},
            "subtitle": {"stringValue": "Listen to it today."},
            "button": {"stringValue": "Open"}
          }}},
          "ur": {"mapValue": {"fields": {
            "title": {"stringValue": "سورۃ الکہف"},
            "subtitle": {"stringValue": ""},
            "button": {"stringValue": "کھولیں"}
          }}},
          "picture": {"stringValue": "p1"},
          "opens": {"mapValue": {"fields": {
            "kind": {"stringValue": "surah"},
            "surah": {"integerValue": "18"},
            "ayah": {"integerValue": "10"}
          }}},
          "from": {"integerValue": "1766620800000"},
          "until": {"integerValue": "1766707200000"},
          "below": {"stringValue": "2.10.0"},
          "closable": {"booleanValue": false}
        }
      }
    }
  },
  "createTime": "2026-12-25T02:11:08.123456Z",
  "updateTime": "2026-12-25T02:14:41.654321Z"
}
''';

const _missing = r'''
{
  "error": {
    "code": 404,
    "message": "Document \"projects/nasihun-one-verse/databases/(default)/documents/board/live\" not found.",
    "status": "NOT_FOUND"
  }
}
''';

/// A notice as a plain map, with some fields changed.
Map<String, Object?> _notice([Map<String, Object?> change = const {}]) => {
      'id': 'n1',
      'on': true,
      'en': {'title': 'Eid', 'subtitle': '', 'button': ''},
      'ur': <String, Object?>{},
      'picture': '',
      'opens': {'kind': 'none'},
      'from': 1000,
      'until': 2000,
      'below': '',
      'closable': true,
      ...change,
    };

void main() {
  group('the answer', () {
    test('every field', () {
      final b = Board.fromFirestore(jsonDecode(_answer));
      expect((b.every, b.importantBelow), (const Duration(minutes: 30), '2.4.0'));
      final n = b.notice!;
      expect((n.id, n.picture, n.below, n.closable), ('n-1766620800', 'p1', '2.10.0', false));
      expect(n.en, (title: 'Surah Al-Kahf, every Friday', subtitle: 'Listen to it today.', button: 'Open'));
      expect(n.ur, (title: 'سورۃ الکہف', subtitle: '', button: 'کھولیں'));
      expect(n.opens.place, (surah: 18, ayah: 10));
      expect((n.from.toUtc(), n.until.toUtc()), (DateTime.utc(2025, 12, 25), DateTime.utc(2025, 12, 26)));
    });

    test('an empty map has no fields at all: no Urdu', () {
      final d = jsonDecode(_answer) as Map;
      (((d['fields'] as Map)['notice'] as Map)['mapValue']['fields'] as Map)['ur'] = {'mapValue': <String, Object?>{}};
      final n = Board.fromFirestore(d).notice!;
      expect(n.ur, isNull);
      expect(n.en.title, isNotEmpty);
    });

    test('a picture: base64 becomes bytes, a broken one nothing', () {
      Object? data(String s) => Board.fields({
            'name': 'projects/p/databases/(default)/documents/pictures/p1',
            'fields': {
              'type': {'stringValue': 'image/webp'},
              'data': {'bytesValue': s},
            },
          })['data'];
      expect(data('UklGRg=='), [82, 73, 70, 70]);
      expect(data('%%'), isNull);
    });

    test('nothing there, or something else: no notice and no error', () {
      for (final x in [null, '', '<html></html>', 7, <Object?>[], <String, Object?>{}, jsonDecode(_missing), {'fields': 'x'}, {'name': 'an empty document'}]) {
        final b = Board.fromFirestore(x);
        expect((b.notice, b.importantBelow, b.every), (null, '', Board.minEvery), reason: '$x');
      }
    });

    test('values of a kind the app does not know do not stop the rest', () {
      final b = Board.fromFirestore({
        'fields': {
          'every': {'doubleValue': 20.5},
          'importantBelow': {'nullValue': null},
          'notice': {
            'arrayValue': {'values': <Object?>[]},
          },
          'later': <String, Object?>{},
        },
      });
      expect((b.notice, b.importantBelow, b.every), (null, '', Board.minEvery));
    });

    test('the stamps of the panel\'s other documents; an odd one is left out, odd stamps are none', () {
      final d = jsonDecode(_answer) as Map;
      (d['fields'] as Map)['stamps'] = {
        'mapValue': {
          'fields': {
            'home': {'integerValue': '1766620800000'},
            'catalog': {'integerValue': '0'},
          },
        },
      };
      final b = Board.fromFirestore(d);
      expect(b.stamps, {'home': 1766620800000, 'catalog': 0});
      expect(b.notice?.id, 'n-1766620800', reason: 'the rest is read as before');
      expect(Board.fromFirestore(jsonDecode(_answer)).stamps, isEmpty, reason: 'a board from before the stamps');
      expect(Board.fromMap({'stamps': {'home': '17', 'catalog': 1.5, 'mood': 3}}).stamps, {'mood': 3});
      for (final odd in [null, 5, 'home', <Object?>[], <String, Object?>{}]) {
        expect(Board.fromMap({'stamps': odd}).stamps, isEmpty, reason: '$odd');
      }
      expect(Board.fromFirestore(null).stamps, isEmpty, reason: 'no board/live (404)');
    });

    test('how often to look stays between 15 minutes and a day', () {
      Duration every(Object? v) => Board.fromMap({'every': v}).every;
      expect(every(0), const Duration(minutes: 15));
      expect(every(-5), const Duration(minutes: 15));
      expect(every(60), const Duration(hours: 1));
      expect(every(99999), const Duration(days: 1));
      expect(every('60'), const Duration(minutes: 15));
    });
  });

  group('a notice', () {
    test('taken down, or not whole: none', () {
      expect(Notice.fromMap(_notice()), isNotNull);
      for (final change in <Map<String, Object?>>[
        {'on': false},
        {'on': null},
        {'id': ' '},
        {'en': null},
        {
          'en': {'title': '  ', 'subtitle': 'x'},
        },
        {'from': null},
        {'until': '2000'},
        {'until': 9000000000000000}, // no date is this late
        {'from': -9000000000000000},
      ]) {
        expect(Notice.fromMap(_notice(change)), isNull, reason: '$change');
      }
    });

    test('is on from its first moment until just before its last', () {
      final n = Notice.fromMap(_notice())!;
      bool at(int ms) => n.isOnAt(DateTime.fromMillisecondsSinceEpoch(ms));
      expect([at(999), at(1000), at(1999), at(2000)], [false, true, true, false]);
    });

    test('is for everyone, or for versions below a number', () {
      expect(Notice.fromMap(_notice())!.isFor('9.9.9'), isTrue);
      final n = Notice.fromMap(_notice({'below': '2.4.0'}))!;
      expect([n.isFor('2.3.0'), n.isFor('2.4.0'), n.isFor('2.10.0'), n.isFor('')], [true, false, false, false]);
    });

    test('what the button opens; a choice this app does not know gives no button', () {
      NoticeTarget to(Map<String, Object?> m) => Notice.fromMap(_notice({'opens': m}))!.opens;
      for (final s in NoticeScreen.values) {
        expect(to({'kind': 'screen', 'screen': s.name}).screen, s);
      }
      expect(to({'kind': 'surah', 'surah': 114, 'ayah': 6}).place, (surah: 114, ayah: 6));
      expect(to({'kind': 'web', 'url': 'https://nasihun.com/eid?a=1'}).link, Uri.parse('https://nasihun.com/eid?a=1'));
      for (final m in <Map<String, Object?>>[
        {},
        {'kind': 'none'},
        {'kind': 'video'},
        {'kind': 'screen', 'screen': 'shop'},
        {'kind': 'screen'},
        {'kind': 'surah', 'surah': 115, 'ayah': 1},
        {'kind': 'surah', 'surah': 1, 'ayah': 0},
        {'kind': 'surah', 'surah': 1},
        {'kind': 'web', 'url': 'http://nasihun.com'},
        {'kind': 'web', 'url': 'javascript:alert(1)'},
        {'kind': 'web', 'url': 'https://'},
        {'kind': 'web', 'url': 'https://nasihun.com:port'},
      ]) {
        expect(to(m).isNone, isTrue, reason: '$m');
      }
    });
  });

  test('versions are compared by number', () {
    for (final (a, b) in [('2.3.0', '2.4.0'), ('2.3.0', '2.10.0'), ('2.3', '2.3.1'), ('2.3.0', '3'), ('2.3.0+8', '2.3.1'), ('0.9.9', '1.0.0')]) {
      expect(olderThan(a, b), isTrue, reason: '$a before $b');
      expect(olderThan(b, a), isFalse, reason: '$b after $a');
    }
    for (final (a, b) in [('2.3.0', '2.3.0'), ('2.3', '2.3.0'), ('2.3.0+8', '2.3.0+9'), ('', '2.0.0'), ('2.0.0', ''), ('new', '2.0.0'), ('2.0.0', '2.x')]) {
      expect(olderThan(a, b), isFalse, reason: '$a and $b');
    }
  });
}
