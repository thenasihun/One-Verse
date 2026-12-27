// Home's suggestions. The lists moved out of the code; what Home shows must
// not have changed with them: the new Recommender is compared with a copy of
// the old one for every hour of three years.

import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/recommend.dart';

import 'support/recommend_legacy.dart';

String _line(Object p) => switch (p) {
      Pick p => '${p.key}|${p.kicker}|${p.title}|${p.why}|${p.kind}',
      LegacyPick p => '${p.key}|${p.kicker}|${p.title}|${p.why}|${p.kind}',
      _ => '$p',
    };

void main() {
  const old = LegacyRecommender();
  const now = Recommender();

  group('the same as before the move', () {
    // Three years hold every Hijri month and special day three times.
    final days = [for (var d = 0; d < 3 * 366; d++) DateTime(2026, 1, 1 + d)];
    const discover = {18, 20, 21, 12, 19, 49, 31, 50, 81, 82, 91, 92, 99, 71, 76, 89, 60, 61, 47, 35, 29, 14, 13};

    test('every hour of three years, with and without surahs heard lately', () {
      final kickers = <String>{};
      var compared = 0;
      for (final day in days) {
        for (var h = 0; h < 24; h++) {
          final t = day.add(Duration(hours: h, minutes: 30));
          for (final recent in [const <int>{}, const {18, 50, 36, 67}, discover]) {
            final a = old.picksFor(t, recent: recent).map(_line).toList();
            expect(now.picksFor(t, recent: recent).map(_line).toList(), a, reason: '$t, heard lately: $recent');
            kickers.addAll(a.map((l) => l.split('|')[1]));
            compared++;
          }
        }
      }
      expect(compared, 3 * 366 * 24 * 3);
      // Each special day came up.
      expect(kickers, containsAll(['Ramadan Mubarak', 'The last ten nights', 'Ramadan', 'Eid Mubarak', 'The ten days of Dhul Hijjah', 'The Day of Arafah',
          'Eid al-Adha Mubarak', 'Dhul Hijjah', 'The Day of Ashura', 'A new Hijri year', 'Rajab', 'Sha\'ban', 'Rabi\' al-Awwal', 'Friday', 'Friday Fajr', 'Tonight']));
    });

    test('fewer and more than four', () {
      for (final day in days.where((d) => d.day % 3 == 0)) {
        for (final h in [3, 7, 12, 18, 22]) {
          final t = day.add(Duration(hours: h));
          for (final count in [1, 2, 3, 6, 9]) {
            expect(now.picksFor(t, count: count).map(_line).toList(), old.picksFor(t, count: count).map(_line).toList(), reason: '$t, $count');
          }
        }
      }
    });

    test('the special days and months, and the verse of the day', () {
      for (final day in days) {
        expect(now.special(day).map(_line).toList(), old.special(day).map(_line).toList(), reason: '$day');
        for (final h in [0, 13, 23]) {
          final t = day.add(Duration(hours: h));
          expect(now.verseOfTheDay(t), old.verseOfTheDay(t), reason: '$t');
        }
      }
    });
  });
}
