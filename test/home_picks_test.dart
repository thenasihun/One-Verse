// Home's suggestions from the admin panel: what is read from board/home, what
// is left for the app's own lists, and when the app asks. The server is played
// by a fake here, and time by the test.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/recommend.dart';
import 'package:oneverse/state/home_picks.dart';

const _min = Duration(minutes: 1);

/// A value as Firestore's REST API writes it.
Map<String, Object?> _fs(Object? v) => switch (v) {
      String() => {'stringValue': v},
      bool() => {'booleanValue': v},
      int() => {'integerValue': '$v'},
      double() => {'doubleValue': v},
      List() => {
          'arrayValue': {if (v.isNotEmpty) 'values': [for (final x in v) _fs(x)]},
        },
      Map() => {
          'mapValue': {
            if (v.isNotEmpty) 'fields': {for (final e in v.entries) '${e.key}': _fs(e.value)},
          },
        },
      _ => {'nullValue': null},
    };

Map<String, Object?> _document(Map<String, Object?> m) => {
      'name': 'projects/nasihun-one-verse/databases/(default)/documents/board/home',
      ..._fs(m)['mapValue'] as Map<String, Object?>,
    };

Map<String, Object?> _pick(int surah, [Map<String, Object?> change = const {}]) => {'surah': surah, 'kicker': 'Our morning', 'title': 'Surah $surah', 'why': 'Because', ...change};

/// Four good ones, as the panel writes them.
List<Object?> _four([int from = 100]) => [for (var i = 0; i < 4; i++) _pick(from + i)];

HomeLists get _own => HomeLists.builtIn;
HomeLists _with(Map<String, Object?> m) => _own.withBoard(_document(m));
List<String> _titles(HomeLists l, String id) => [for (final p in l.picks[id]!) p.title];

void main() {
  group('the app\'s own lists, in home.json', () {
    final json = jsonDecode(File(HomeLists.asset).readAsStringSync()) as Map;
    final lists = (json['lists'] as List).cast<Map>();

    test('every list and every pick is read, none left out', () {
      final ids = [for (final l in lists) l['id']];
      expect(ids.toSet().length, ids.length, reason: 'each id once');
      expect(_own.info.keys, ids);
      for (final l in lists) {
        final id = l['id'] as String, size = _own.info[id]!;
        if (l['kind'] == 'verse') {
          expect(_own.verses.length, (l['verses'] as List).length, reason: 'a verse is not right');
          expect(_own.verses.length, inInclusiveRange(size.least, size.most));
          continue;
        }
        expect(_own.picks[id]!.length, (l['picks'] as List).length, reason: 'a pick of $id is not right');
        expect(_own.picks[id]!.length, inInclusiveRange(size.least, size.most), reason: id);
        expect(_own.picks[id]!.every((p) => p.kind == l['kind']), isTrue);
      }
      expect(_own.days.map((d) => d.id), [for (final l in lists) if (l['month'] != null) l['id']]);
      expect(_own.days.every((d) => d.month >= 1 && d.month <= 12 && d.first >= 1 && d.first <= d.last && d.last <= 30), isTrue);
      expect(_own.fridayVerse, (62, 9));
      expect(_own.days.where((d) => d.verse != null).map((d) => (d.id, d.verse)), [('ramadanFirst', (2, 185)), ('ramadanOddNights', (97, 3)), ('arafah', (5, 3)), ('ashura', (20, 77))]);
    });
  });

  group('board/home', () {
    test('nothing there, or an empty document: the app\'s own, all of them', () {
      for (final doc in [null, _document({})]) {
        final l = _own.withBoard(doc);
        for (final id in _own.picks.keys) {
          expect(identical(l.picks[id], _own.picks[id]), isTrue, reason: id);
        }
        expect(identical(l.verses, _own.verses), isTrue);
      }
    });

    test('a list of ours takes the place of the app\'s own; the others stay', () {
      final l = _with({
        'morning': [_pick(36, {'kicker': ' This morning ', 'why': 'Ours'}), _pick(2, {'title': 'Ayat al-Kursi', 'from': 255, 'to': 255}), ..._four()],
        'ramadanFirst': [],
        'verses': [{'surah': 1, 'ayah': 1}, {'surah': 114, 'ayah': 6}],
      });
      final morning = l.picks['morning']!;
      expect([for (final p in morning) (p.key, p.kicker, p.kind)].take(2), [('36:1-0', 'This morning', 'morning'), ('2:255-255', 'Our morning', 'morning')]);
      expect(morning.length, 6);
      expect(l.picks['night'], same(_own.picks['night']));
      expect(l.verses, [(1, 1), (114, 6)]);

      // An empty list for a day: nothing special that day.
      final ramadan1 = [for (var d = 0; d < 400; d++) DateTime(2026, 6, 1 + d, 9)].firstWhere((t) => HijriCalendar.fromDate(t).hMonth == 9 && HijriCalendar.fromDate(t).hDay == 1);
      expect(const Recommender().special(ramadan1).map((p) => p.title), ['Al-Baqarah', 'The ayahs of fasting']);
      expect(Recommender(l).special(ramadan1).map((p) => p.title), ['The ayahs of fasting']);
      // And Home uses them: two of the morning, in our order and rotation.
      final picks = Recommender(l).picksFor(DateTime(2026, 11, 3, 7));
      expect(picks.where((p) => p.kind == 'morning').every((p) => morning.contains(p)), isTrue);
      expect(Recommender(l).verseOfTheDay(DateTime(2026, 11, 3, 7)), anyOf((1, 1), (114, 6)));
    });

    test('a list that is not right in any part stays the app\'s own; the others are ours', () {
      final odd = <String, Object?>{
        'a surah after 114': _pick(115),
        'surah 0': _pick(0),
        'a surah as text': _pick(1, {'surah': '1'}),
        'a surah with a fraction': _pick(1, {'surah': 1.5}),
        'an ayah after the end of the surah': _pick(108, {'from': 1, 'to': 4}),
        'ayah 0': _pick(2, {'from': 0, 'to': 3}),
        'from after to': _pick(2, {'from': 5, 'to': 4}),
        'a start without an end': _pick(2, {'from': 5}),
        'no kicker': _pick(2, {'kicker': '   '}),
        'no title': _pick(2, {'title': null}),
        'no why': _pick(2)..remove('why'),
        'a kicker that is too long': _pick(2, {'kicker': 'k' * 31}),
        'a title that is too long': _pick(2, {'title': 't' * 41}),
        'a why that is too long': _pick(2, {'why': 'w' * 71}),
        'not a map': 'Ya-Sin',
      };
      for (final MapEntry(key: what, value: bad) in odd.entries) {
        final l = _with({'morning': [..._four(), bad], 'evening': _four(50)});
        expect(l.picks['morning'], same(_own.picks['morning']), reason: what);
        expect(_titles(l, 'evening'), ['Surah 50', 'Surah 51', 'Surah 52', 'Surah 53'], reason: '$what: only that list');
      }
      // At the longest, it is right.
      final longest = _with({'morning': [..._four(), _pick(2, {'kicker': 'k' * 30, 'title': 't' * 40, 'why': 'w' * 70, 'from': 1, 'to': 286})]});
      expect(longest.picks['morning']!.length, 5);
    });

    test('what the panel writes is read as it was meant', () {
      // As admin/test/home.mjs saves it after its first Publish, from its OUT folder.
      final l = _own.withBoard(jsonDecode(File('test/support/board_home.json').readAsStringSync()));
      final morning = l.picks['morning']!;
      expect(morning.length, 9);
      expect([for (final p in morning) if (p.surah == 36) (p.kicker, p.title, p.why, p.from, p.to, p.kind)], [('After fajr', '<img src=x onerror=alert(1)>', 'Read it slowly', 12, 40, 'morning')]);
      expect((morning.last.title, morning.last.passage), ('Al-Mulk', false));
      expect(l.picks['ramadanFirst'], isEmpty);
      expect((l.verses.length, l.verses.first, l.verses.last), (61, (112, 1), (114, 6)));
      for (final id in _own.picks.keys.where((id) => id != 'morning' && id != 'ramadanFirst')) {
        expect(l.picks[id], same(_own.picks[id]), reason: id);
      }
    });

    test('too few, too many, or not a list', () {
      for (final MapEntry(key: what, value: v) in <String, Object?>{
        'three for a part of the day': _four().take(3).toList(),
        '31 for a part of the day': [for (var i = 0; i < 31; i++) _pick(1 + i)],
        'a map': {'0': _pick(1)},
        'text': 'morning',
      }.entries) {
        expect(_with({'morning': v}).picks['morning'], same(_own.picks['morning']), reason: what);
      }
      expect(_with({'morning': [for (var i = 0; i < 30; i++) _pick(1 + i)]}).picks['morning']!.length, 30);
      expect(_with({'friday': []}).picks['friday'], same(_own.picks['friday']), reason: 'Friday needs one');
      expect(_with({'friday': [_pick(18)]}).picks['friday']!.single.kind, 'friday');
      expect(_with({'arafah': [for (var i = 0; i < 11; i++) _pick(1 + i)]}).picks['arafah'], same(_own.picks['arafah']));
      expect(_with({'verses': []}).verses, same(_own.verses), reason: 'there must be a verse');
      expect(_with({'verses': [{'surah': 1, 'ayah': 8}]}).verses, same(_own.verses), reason: 'Al-Fatihah has 7');
      expect(_with({'verses': [{'surah': 1, 'ayah': 7}, 'x']}).verses, same(_own.verses));
      // A list this version does not know is passed over.
      expect(_with({'mood': _four(), 'night': _four()}).picks.keys, _own.picks.keys);
    });
  });

  group('the Recommender with lists it does not expect', () {
    test('no list at all, or one pick each: no error, no surah twice', () {
      final one = HomeLists(
        picks: {for (final id in _own.picks.keys) id: [_own.picks[id]!.isEmpty ? Pick(1, 'K', 'T', 'W', 'month') : _own.picks[id]!.first]},
        days: _own.days,
        verses: const [(2, 255)],
        info: _own.info,
      );
      for (final lists in [const HomeLists(), one]) {
        for (var d = 0; d < 400; d++) {
          for (final h in [3, 8, 13, 18, 22]) {
            final t = DateTime(2026, 1, 1 + d, h), picks = Recommender(lists).picksFor(t);
            expect(picks.map((p) => p.key).toSet().length, picks.length);
            expect(Recommender(lists).verseOfTheDay(t), isA<(int, int)>());
          }
        }
      }
      expect(const Recommender(HomeLists()).picksFor(DateTime(2026, 11, 3, 7)), isEmpty);
    });
  });

  group('when the app asks', () {
    late DateTime now;
    late List<String> asked;
    late Object? Function() answer;
    late Duration every;
    HomePicks picks() => HomePicks(
          now: () => now,
          every: () async => every,
          get: (url) async {
            asked.add(url);
            return answer();
          },
        );

    setUp(() {
      CacheStore.instance = MemoryCacheStore();
      now = DateTime(2026, 12, 27, 9);
      asked = [];
      every = const Duration(minutes: 15);
      answer = () => _document({'night': _four(70)});
    });

    test('at most once in the time board/live says, and again a minute after no answer', () async {
      final h = picks();
      var told = 0;
      h.addListener(() => told++);
      expect(h.lists, same(_own), reason: 'before an answer');
      await h.check();
      expect(asked, [HomePicks.url]);
      expect(_titles(h.lists, 'night'), ['Surah 70', 'Surah 71', 'Surah 72', 'Surah 73']);
      expect(told, 1);
      now = now.add(const Duration(minutes: 14));
      await h.check();
      expect(asked.length, 1, reason: 'not before 15 minutes');
      every = const Duration(hours: 6);
      now = now.add(const Duration(minutes: 2));
      await h.check();
      expect(asked.length, 1, reason: 'board/live says 6 hours now');
      now = now.add(const Duration(hours: 6));
      answer = () => throw const SocketException('no internet');
      await h.check();
      await h.check();
      expect(asked.length, 2, reason: 'once, then a minute');
      expect(_titles(h.lists, 'night'), ['Surah 70', 'Surah 71', 'Surah 72', 'Surah 73'], reason: 'what was there stays');
      now = now.add(_min);
      answer = () => null; // the document was deleted: the app's own again
      await h.check();
      expect(asked.length, 3);
      expect(h.lists.picks['night'], same(_own.picks['night']));
      expect(told, 2);
    });

    test('an answer that is not from Firestore changes nothing', () async {
      final h = picks();
      await h.check();
      now = now.add(const Duration(minutes: 20));
      answer = () => '<html>Log in to the hotel Wi-Fi</html>';
      await h.check();
      expect(asked.length, 2);
      expect(_titles(h.lists, 'night'), ['Surah 70', 'Surah 71', 'Surah 72', 'Surah 73']);
      final again = picks();
      await again.load();
      expect(_titles(again.lists, 'night'), ['Surah 70', 'Surah 71', 'Surah 72', 'Surah 73'], reason: 'the good one was kept');
    });

    test('the last answer is kept on the phone: the next start has it without asking', () async {
      await picks().check();
      now = now.add(const Duration(minutes: 5));
      final next = picks();
      await next.load();
      expect(_titles(next.lists, 'night'), ['Surah 70', 'Surah 71', 'Surah 72', 'Surah 73']);
      await next.check();
      expect(asked.length, 1, reason: '15 minutes since the last answer, also across starts');
      now = now.add(const Duration(minutes: 10));
      await next.check();
      expect(asked.length, 2);
    });

    test('without room on the phone it still works', () async {
      CacheStore.instance = _FullStorage();
      final h = picks();
      await h.check();
      expect(_titles(h.lists, 'night'), ['Surah 70', 'Surah 71', 'Surah 72', 'Surah 73']);
    });
  });
}

class _FullStorage extends MemoryCacheStore {
  @override
  Future<CacheEntry?> read(String key) async => throw const FileSystemException('No space left on device');

  @override
  Future<void> write(String key, Object? data, {DateTime? fetchedAt}) async => throw const FileSystemException('No space left on device');
}
