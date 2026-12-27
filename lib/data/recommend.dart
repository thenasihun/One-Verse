import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:hijri/hijri_calendar.dart';

import 'board.dart';
import 'catalog.dart' show ayahCounts;

/// A suggestion for the Home screen: a whole surah, or a passage of it.
class Pick {
  final int surah, from, to; // to == 0: the whole surah
  final String kicker, title, why;
  final String kind; // special, friday, morning, day, evening, night, month, discover
  const Pick(this.surah, this.kicker, this.title, this.why, this.kind, {this.from = 1, this.to = 0});

  bool get passage => to != 0;
  String get key => '$surah:$from-$to';

  /// The longest texts: what fits on Home's card at the usual text size.
  static const longest = (kicker: 30, title: 40, why: 70);

  /// One of home.json or of board/home: `{surah, kicker, title, why}`, with
  /// `from` and `to` for a passage. Null when anything is missing or odd.
  static Pick? read(Object? m, String kind) {
    if (m is! Map) return null;
    final surah = m['surah'], from = m['from'] ?? 1, to = m['to'] ?? 0;
    final kicker = _words(m['kicker'], longest.kicker), title = _words(m['title'], longest.title), why = _words(m['why'], longest.why);
    if (surah is! int || surah < 1 || surah > 114 || from is! int || to is! int || kicker == null || title == null || why == null) return null;
    // A passage lies inside its surah; a whole surah has no ayahs of its own.
    if (to == 0 ? from != 1 : from < 1 || from > to || to > ayahCounts[surah - 1]) return null;
    return Pick(surah, kicker, title, why, kind, from: from, to: to);
  }

  static String? _words(Object? s, int longest) {
    final t = s is String ? s.trim() : '';
    return t.isEmpty || t.length > longest ? null : t;
  }
}

/// Some days of a Hijri month, with their own list. When more than one is
/// today, their picks come in the order of home.json.
class HijriDays {
  final String id;
  final int month, first, last;

  /// Only the odd ones: the nights Laylat al-Qadr is looked for.
  final bool odd;

  /// The verse of the day on these days, if they have their own.
  final (int, int)? verse;

  const HijriDays(this.id, this.month, {this.first = 1, this.last = 30, this.odd = false, this.verse});

  bool has(HijriCalendar h) => h.hMonth == month && h.hDay >= first && h.hDay <= last && (!odd || h.hDay.isOdd);
}

/// What Home picks from. The app's own lists are in assets/data/home.json;
/// the admin panel can put one of its own in place of each, in board/home.
class HomeLists {
  /// By the ids of home.json: morning, afternoon, evening, night,
  /// fridayMorning, friday, thursdayEvening, discover, and one for each of [days].
  final Map<String, List<Pick>> picks;
  final List<HijriDays> days;

  /// One a day, in turn.
  final List<(int, int)> verses;

  /// On Fridays with an even date.
  final (int, int) fridayVerse;

  /// Each list by id, verses included: what its picks are, and how many it may
  /// have. The panel and firestore.rules keep to the same numbers.
  final Map<String, ({String kind, int least, int most})> info;

  const HomeLists({this.picks = const {}, this.days = const [], this.verses = const [], this.fridayVerse = (62, 9), this.info = const {}});

  /// The app's own, once [load] is done. Empty before.
  static HomeLists builtIn = const HomeLists();

  static const asset = 'assets/data/home.json';

  static Future<void> load() async => builtIn = HomeLists.fromJson(jsonDecode(await rootBundle.loadString(asset)));

  /// From home.json. A list or a pick that is not right is left out, which
  /// recommend_test.dart would say.
  factory HomeLists.fromJson(Object? json) {
    final m = json is Map ? json : const {};
    final picks = <String, List<Pick>>{}, info = <String, ({String kind, int least, int most})>{}, days = <HijriDays>[];
    var verses = const <(int, int)>[];
    var friday = (62, 9);
    for (final l in m['lists'] is List ? m['lists'] as List : const []) {
      if (l is! Map || l['id'] is! String || l['kind'] is! String || l['least'] is! int || l['most'] is! int) continue;
      final String id = l['id'], kind = l['kind'];
      info[id] = (kind: kind, least: l['least'], most: l['most']);
      if (kind == 'verse') {
        verses = [for (final v in l['verses'] is List ? l['verses'] as List : const []) ?_verse(v)];
        friday = _verse(l['fridays']) ?? friday;
        continue;
      }
      picks[id] = [for (final p in l['picks'] is List ? l['picks'] as List : const []) ?Pick.read(p, kind)];
      final month = l['month'], span = l['days'];
      if (month is int) {
        final (first, last) = span is List && span.length == 2 && span.every((d) => d is int) ? (span[0] as int, span[1] as int) : (1, 30);
        days.add(HijriDays(id, month, first: first, last: last, odd: l['odd'] == true, verse: _verse(l['verse'])));
      }
    }
    return HomeLists(picks: picks, days: days, verses: verses, fridayVerse: friday, info: info);
  }

  /// These lists, with those in board/home in place of their own. A list that
  /// is not there, or is not right in any part, stays as it is here.
  ///
  /// [document] is as Firestore's REST API sends it. firestore.rules sees only
  /// how long each list is, so each pick is looked at here.
  HomeLists withBoard(Object? document) {
    final f = Board.fields(document);
    List<T>? all<T>(String id, T? Function(Object? item) read) {
      final items = _list(f[id]), size = info[id];
      if (items == null || size == null || items.length < size.least || items.length > size.most) return null;
      final out = [for (final v in items) read(v is Map ? Board.fields(v['mapValue']) : null)];
      return out.contains(null) ? null : out.cast<T>();
    }

    return HomeLists(
      picks: {
        for (final MapEntry(key: id, value: own) in picks.entries) id: all(id, (p) => Pick.read(p, info[id]!.kind)) ?? own,
      },
      days: days,
      verses: all('verses', _verse) ?? verses,
      fridayVerse: fridayVerse,
      info: info,
    );
  }

  /// The items of an array, as `Board.fields` leaves it: `{values: [...]}`,
  /// or `{}` when it is empty.
  static List<Object?>? _list(Object? v) => v is Map && v['values'] is List ? v['values'] as List : (v is Map && v.isEmpty ? const [] : null);

  static (int, int)? _verse(Object? v) {
    if (v is! Map) return null;
    final s = v['surah'], a = v['ayah'];
    return s is int && s >= 1 && s <= 114 && a is int && a >= 1 && a <= ayahCounts[s - 1] ? (s, a) : null;
  }
}

/// Suggestions change with the time of day, the weekday, the Hijri month and
/// special days. Within a part of the day they stay the same; from day to
/// day they rotate through wide lists. No surah is shown twice, and surahs
/// heard in the last days give way to others in the "discover" slot.
class Recommender {
  /// Null: the app's own, [HomeLists.builtIn].
  final HomeLists? lists;
  const Recommender([this.lists]);

  HomeLists get _l => lists ?? HomeLists.builtIn;
  List<Pick> _of(String id) => _l.picks[id] ?? const [];

  /// Picks for the Hijri month or a special day.
  List<Pick> special(DateTime now) {
    final h = HijriCalendar.fromDate(now);
    return [
      for (final d in _l.days)
        if (d.has(h)) ..._of(d.id),
    ];
  }

  /// Up to [count] suggestions for [now]. [recent] are surahs heard in the
  /// last days; they are passed over in the discover slot.
  List<Pick> picksFor(DateTime now, {Set<int> recent = const {}, int count = 4}) {
    final hour = now.hour;
    final slot = hour >= 20 || hour < 4
        ? 3
        : hour < 11
            ? 0
            : hour < 16
                ? 1
                : 2;
    final seed = now.year * 10000 + now.month * 100 + now.day;
    final pool = _of(const ['morning', 'afternoon', 'evening', 'night'][slot]);
    final out = <Pick>[];
    final used = <String>{};
    final surahs = <int>{};
    void add(Pick p) {
      if (out.length >= count || used.contains(p.key)) return;
      // The same surah twice only when the passages differ (Ayat al-Kursi and
      // the end of Al-Baqarah).
      if (!p.passage && surahs.contains(p.surah)) return;
      used.add(p.key);
      surahs.add(p.surah);
      out.add(p);
    }

    // The first of a list always, then one of the others by date.
    void firstAndOne(List<Pick> f) {
      if (f.isEmpty) return;
      add(f[0]);
      if (f.length > 1) add(f[1 + seed % (f.length - 1)]);
    }

    // 1. Today's special day or the month.
    for (final p in special(now)) {
      add(p);
    }
    // 2. Friday, and Thursday night for Al-Kahf.
    if (now.weekday == DateTime.friday) {
      firstAndOne(_of(hour < 11 ? 'fridayMorning' : 'friday'));
    } else if (now.weekday == DateTime.thursday && hour >= 17) {
      firstAndOne(_of('thursdayEvening'));
    }
    // 3. Two from the part of the day, rotating by date.
    final start = pool.isEmpty ? 0 : seed % pool.length;
    for (var i = 0; i < pool.length && out.length < count - 1; i++) {
      add(pool[(start + i * 3) % pool.length]);
      if (out.where((p) => p.kind == pool.first.kind).length >= 2) break;
    }
    // 4. One to discover, not heard lately.
    final discover = _of('discover');
    final fresh = discover.where((p) => !recent.contains(p.surah)).toList();
    final list = fresh.isEmpty ? discover : fresh;
    for (var i = 0; i < list.length && out.length < count; i++) {
      add(list[(seed + i) % list.length]);
      if (out.any((p) => p.kind == 'discover')) break;
    }
    // Fill up from the day's pool if anything is missing.
    for (var i = 0; i < pool.length && out.length < count; i++) {
      add(pool[(start + i) % pool.length]);
    }
    return out;
  }

  /// Verse of the day: a wide list of well-known ayahs, one a day, with a
  /// fitting one on Fridays, in Ramadan and on special days.
  (int, int) verseOfTheDay(DateTime now) {
    final h = HijriCalendar.fromDate(now);
    for (final d in _l.days) {
      if (d.verse != null && d.has(h)) return d.verse!;
    }
    if (now.weekday == DateTime.friday && now.day % 2 == 0) return _l.fridayVerse;
    final verses = _l.verses;
    if (verses.isEmpty) return (1, 1);
    final day = DateTime(now.year, now.month, now.day).difference(DateTime(2024)).inDays;
    return verses[day % verses.length];
  }
}
