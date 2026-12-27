import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/cache_store.dart';
import '../data/catalog.dart' show ayahCounts;

String dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class DayStats {
  int seconds;
  final List<int> hours;
  final Map<String, int> reciters;
  final Map<String, int> surahs;
  int ayahs;

  /// The ayahs heard to their end that day, by surah. Kept since the Progress
  /// board (December 2026); days from before have none, only [ayahs].
  final Map<String, Set<int>> heard;
  DayStats([this.seconds = 0, List<int>? hours, Map<String, int>? reciters, Map<String, int>? surahs, this.ayahs = 0, Map<String, Set<int>>? heard])
      : hours = hours ?? List.filled(24, 0),
        reciters = reciters ?? {},
        surahs = surahs ?? {},
        heard = heard ?? {};

  Map<String, dynamic> toJson() => {
        's': seconds,
        'h': hours,
        'r': reciters,
        'q': surahs,
        'a': ayahs,
        if (heard.isNotEmpty) 'v': {for (final e in heard.entries) e.key: ayahRanges(e.value)},
      };
  factory DayStats.fromJson(Map j) => DayStats(
        j['s'] as int? ?? 0,
        List<int>.from(j['h'] as List? ?? List.filled(24, 0)),
        Map<String, int>.from(j['r'] as Map? ?? {}),
        Map<String, int>.from(j['q'] as Map? ?? {}),
        j['a'] as int? ?? 0,
        _heardFromJson(j['v']),
      );

  /// A day that cannot be read keeps the rest of the day.
  static Map<String, Set<int>> _heardFromJson(Object? v) {
    if (v is! Map) return {};
    try {
      return {for (final e in v.entries) e.key as String: parseAyahRanges(e.value as String)};
    } catch (_) {
      return {};
    }
  }
}

/// Ayah numbers as short ranges, "1-7,9,12-20", as the log keeps them.
String ayahRanges(Iterable<int> ayahs) {
  final l = ayahs.toSet().toList()..sort();
  final out = <String>[];
  for (var i = 0; i < l.length;) {
    var j = i;
    while (j + 1 < l.length && l[j + 1] == l[j] + 1) {
      j++;
    }
    out.add(i == j ? '${l[i]}' : '${l[i]}-${l[j]}');
    i = j + 1;
  }
  return out.join(',');
}

/// The ayah numbers in "1-7,9,12-20".
Set<int> parseAyahRanges(String s) {
  final out = <int>{};
  for (final part in s.split(',')) {
    if (part.isEmpty) continue;
    final ends = part.split('-');
    final a = int.parse(ends.first), b = int.parse(ends.last);
    for (var n = a; n <= b && n - a < 300; n++) {
      out.add(n);
    }
  }
  return out;
}

/// Our own listening history and streak algorithm, stored on the device.
///
/// A day counts toward the streak when at least [minSecondsForStreak] of
/// recitation were played. The current streak stays alive through today even
/// before today's first listen, so it never shows a broken streak in the
/// morning.
class ListeningLog extends ChangeNotifier {
  ListeningLog({CacheStore? store}) : store = store ?? CacheStore.instance;
  final CacheStore store;
  static const minSecondsForStreak = 60;

  /// History is stored one month per document, so a save writes this
  /// month's few kilobytes instead of the whole history.
  static const monthPrefix = 'listen_log_';
  static const _legacyKey = 'listen_log';
  static String monthKey(String day) => '$monthPrefix${day.substring(0, 7)}';

  final Map<String, DayStats> days = {};

  /// Every ayah heard to its end on any day, by surah: [DayStats.heard] of
  /// all days together.
  final Map<int, Set<int>> _heard = {};
  final Set<String> _dirty = {}; // month keys with unsaved changes
  int _unsaved = 0;
  Timer? _saveTimer;

  Future<void> init() async {
    for (final key in await store.keys(monthPrefix)) {
      final e = await store.read(key);
      if (e?.data is! Map) continue;
      for (final en in (e!.data as Map).entries) {
        days[en.key as String] = DayStats.fromJson(en.value as Map);
      }
    }
    // One document with every day, from earlier versions: split it by month.
    final old = await store.read(_legacyKey);
    if (old?.data is Map) {
      for (final en in (old!.data as Map).entries) {
        days.putIfAbsent(en.key as String, () => DayStats.fromJson(en.value as Map));
        _dirty.add(monthKey(en.key as String));
      }
      await flush();
      await store.delete(_legacyKey);
    }
    for (final d in days.values) {
      for (final e in d.heard.entries) {
        final n = int.tryParse(e.key);
        if (n != null) (_heard[n] ??= {}).addAll(e.value);
      }
    }
    notifyListeners();
  }

  /// Adds listening time. Listeners hear about it when a whole minute is
  /// reached (screens show minutes), not every second.
  /// Called when today first reaches a minute and so counts for the streak
  /// (reminders are planned again then).
  void Function()? onTodayCounts;

  void add(int seconds, {required String reciterId, required int surah, DateTime? at}) {
    final now = at ?? DateTime.now();
    final key = dayKey(now);
    final d = days.putIfAbsent(key, DayStats.new);
    final before = d.seconds ~/ 60;
    final counted = d.seconds >= minSecondsForStreak;
    d.seconds += seconds;
    d.hours[now.hour] += seconds;
    d.reciters[reciterId] = (d.reciters[reciterId] ?? 0) + seconds;
    d.surahs['$surah'] = (d.surahs['$surah'] ?? 0) + seconds;
    _dirty.add(monthKey(key));
    _unsaved += seconds;
    if (_unsaved >= 30) {
      _unsaved = 0;
      _scheduleSave();
    }
    if (d.seconds ~/ 60 != before) notifyListeners();
    if (!counted && d.seconds >= minSecondsForStreak) onTodayCounts?.call();
  }

  /// One ayah heard to its end. With [surah] and [ayah] the log also keeps
  /// which one, so it can tell when a whole surah has been heard; without
  /// them (a recording without ayah timings) only the count goes up.
  void addAyah({DateTime? at, int? surah, int? ayah}) {
    final key = dayKey(at ?? DateTime.now());
    final d = days.putIfAbsent(key, DayStats.new);
    d.ayahs++;
    if (surah != null && ayah != null && surah >= 1 && surah <= ayahCounts.length && ayah >= 1 && ayah <= ayahCounts[surah - 1]) {
      (d.heard['$surah'] ??= {}).add(ayah);
      if ((_heard[surah] ??= {}).add(ayah) && _heard[surah]!.length == ayahCounts[surah - 1]) notifyListeners();
    }
    _dirty.add(monthKey(key));
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), flush);
  }

  /// Writes the months that changed.
  Future<void> flush() async {
    final months = _dirty.toList();
    _dirty.clear();
    for (final m in months) {
      final prefix = m.substring(monthPrefix.length);
      await store.write(m, {for (final e in days.entries) if (e.key.startsWith(prefix)) e.key: e.value.toJson()});
    }
  }

  int secondsOn(DateTime d) => days[dayKey(d)]?.seconds ?? 0;
  double minutesOn(DateTime d) => secondsOn(d) / 60;
  bool counts(DateTime d) => secondsOn(d) >= minSecondsForStreak;

  int currentStreak([DateTime? today]) {
    final t = _date(today ?? DateTime.now());
    var day = counts(t) ? t : t.subtract(const Duration(days: 1));
    var n = 0;
    while (counts(day)) {
      n++;
      day = DateTime(day.year, day.month, day.day - 1);
    }
    return n;
  }

  int bestStreak() {
    final keys = days.keys.where((k) => days[k]!.seconds >= minSecondsForStreak).toList()..sort();
    var best = 0, run = 0;
    DateTime? prev;
    for (final k in keys) {
      final d = DateTime.parse(k);
      run = prev != null && DateTime(prev.year, prev.month, prev.day + 1) == d ? run + 1 : 1;
      if (run > best) best = run;
      prev = d;
    }
    return best;
  }

  static DateTime _date(DateTime d) => DateTime(d.year, d.month, d.day);

  /// All listening ever logged, in seconds.
  int get totalSeconds => days.values.fold(0, (t, d) => t + d.seconds);

  /// Ayahs heard to their end, repeats included.
  int get totalAyahs => days.values.fold(0, (t, d) => t + d.ayahs);

  /// Surahs of which every ayah has been heard to its end, on any days.
  int get surahsHeard => _heard.entries.where((e) => e.key >= 1 && e.key <= ayahCounts.length && e.value.length >= ayahCounts[e.key - 1]).length;

  /// The first day with any listening, or null before the first.
  DateTime? get firstDay {
    String? first;
    for (final e in days.entries) {
      if (e.value.seconds > 0 && (first == null || e.key.compareTo(first) < 0)) first = e.key;
    }
    return first == null ? null : DateTime.parse(first);
  }

  /// The last [daysBack] days up to [now], today included.
  Iterable<DayStats> _recent(int daysBack, DateTime? now) sync* {
    final t = _date(now ?? DateTime.now());
    for (var i = 0; i < daysBack; i++) {
      final d = days[dayKey(DateTime(t.year, t.month, t.day - i))];
      if (d != null) yield d;
    }
  }

  /// Seconds listened in each hour of the day (0 to 23) over the last
  /// [daysBack] days.
  List<int> hourTotals({int daysBack = 30, DateTime? now}) {
    final out = List.filled(24, 0);
    for (final d in _recent(daysBack, now)) {
      for (var h = 0; h < 24 && h < d.hours.length; h++) {
        out[h] += d.hours[h];
      }
    }
    return out;
  }

  /// Days of the last [daysBack] with listening in their hour record.
  int daysWithHours({int daysBack = 30, DateTime? now}) => _recent(daysBack, now).where((d) => d.hours.any((s) => s > 0)).length;

  /// Seconds listened in the month of [month].
  int monthSeconds(DateTime month) {
    final prefix = dayKey(month).substring(0, 7);
    return days.entries.where((e) => e.key.startsWith(prefix)).fold(0, (t, e) => t + e.value.seconds);
  }

  /// Days of the month of [month] with at least [goalMinutes] of listening.
  int goalDays(DateTime month, int goalMinutes) {
    final prefix = dayKey(month).substring(0, 7);
    return days.entries.where((e) => e.key.startsWith(prefix) && e.value.seconds >= goalMinutes * 60).length;
  }

  /// Seconds per key over the last [daysBack] days, sorted high to low.
  List<MapEntry<String, int>> top(String kind, {int daysBack = 30, DateTime? now}) {
    final t = _date(now ?? DateTime.now());
    final acc = <String, int>{};
    for (var i = 0; i < daysBack; i++) {
      final d = days[dayKey(DateTime(t.year, t.month, t.day - i))];
      if (d == null) continue;
      for (final e in (kind == 'reciter' ? d.reciters : d.surahs).entries) {
        acc[e.key] = (acc[e.key] ?? 0) + e.value;
      }
    }
    return acc.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}
