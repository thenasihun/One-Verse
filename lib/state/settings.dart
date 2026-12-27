import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/catalog.dart';
import '../data/models.dart';
import '../data/tafsir.dart';
import 'playlists.dart';

/// A saved ayah, with an optional note.
class Bookmark {
  final int surah, ayah;
  final String note;
  final DateTime at;
  const Bookmark(this.surah, this.ayah, {this.note = '', required this.at});

  Bookmark withNote(String n) => Bookmark(surah, ayah, note: n, at: at);

  Map<String, dynamic> toJson() => {'s': surah, 'a': ayah, 'n': note, 't': at.millisecondsSinceEpoch};
  factory Bookmark.fromJson(Map<String, dynamic> j) =>
      Bookmark(j['s'] as int, j['a'] as int, note: (j['n'] as String?) ?? '', at: DateTime.fromMillisecondsSinceEpoch(j['t'] as int));
}

/// Everything the user chooses, persisted immediately so a closed app comes
/// back exactly as it was left.
class Settings extends ChangeNotifier {
  late SharedPreferences _p;

  String reciterId = 'ar.alafasy';
  String translationVoiceId = 'en.walk';
  ListenMode listenMode = ListenMode.arabic;
  String translationId = 'en.sahih';
  ShowMode show = ShowMode.both;
  QuranScript script = QuranScript.hafs;
  double arabicSize = 27, focusSize = 36, translationSize = 15;
  double speed = 1;
  int repeat = 0; // extra plays per ayah; -1 = until stopped
  ThemeMode themeMode = ThemeMode.dark;
  int goalMinutes = 20;
  List<String> quickTranslations = List.of(defaultQuickTranslations);
  bool wifiPrefetch = true;
  bool autoNext = true; // play the next surah when one ends
  List<int> favSurahs = [];
  List<String> favReciters = [];
  List<Bookmark> bookmarks = []; // newest first
  int tafsirId = 0; // 0 = follow the translation's language
  List<Playlist> playlists = [];
  Map<String, bool> reminders = {'daily': true, 'streak': true, 'kahf': true, 'mulk': true, 'special': true};
  TimeOfDay dailyTime = const TimeOfDay(hour: 21, minute: 30);

  Reciter get reciter => reciterById(reciterId);
  Reciter get translationVoice => reciterById(translationVoiceId);
  TafsirBook get tafsir => tafsirById(tafsirId != 0 ? tafsirId : defaultTafsirFor(translationId));

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    // Every value is read on its own guard: one bad or out-of-range value
    // (an enum index from another version, broken JSON) falls back to its
    // default instead of stopping the app before it opens.
    T read<T>(String key, T Function() get, T fallback) {
      try {
        return get();
      } catch (e) {
        debugPrint('Setting $key unreadable, using the default: $e');
        return fallback;
      }
    }

    E pick<E>(List<E> values, String key, E fallback) => read(key, () {
          final i = _p.getInt(key);
          return i == null || i < 0 || i >= values.length ? fallback : values[i];
        }, fallback);

    reciterId = read('reciter', () => _p.getString('reciter') ?? reciterId, reciterId);
    translationVoiceId = read('trVoice', () => _p.getString('trVoice') ?? translationVoiceId, translationVoiceId);
    listenMode = pick(ListenMode.values, 'listenMode', listenMode);
    translationId = read('translation', () => _p.getString('translation') ?? translationId, translationId);
    show = pick(ShowMode.values, 'show', show);
    script = read('script', () => QuranScript.byName(_p.getString('script')), script);
    arabicSize = read('arSize', () => _p.getDouble('arSize') ?? arabicSize, arabicSize);
    focusSize = read('focusSize', () => _p.getDouble('focusSize') ?? focusSize, focusSize);
    translationSize = read('trSize', () => _p.getDouble('trSize') ?? translationSize, translationSize);
    speed = read('speed', () => _p.getDouble('speed') ?? speed, speed);
    repeat = read('repeat', () => _p.getInt('repeat') ?? repeat, repeat);
    themeMode = pick(ThemeMode.values, 'theme', themeMode);
    goalMinutes = read('goal', () => _p.getInt('goal') ?? goalMinutes, goalMinutes);
    quickTranslations = read('quickTr', () => _p.getStringList('quickTr') ?? quickTranslations, quickTranslations);
    wifiPrefetch = read('wifiPrefetch', () => _p.getBool('wifiPrefetch') ?? wifiPrefetch, wifiPrefetch);
    autoNext = read('autoNext', () => _p.getBool('autoNext') ?? autoNext, autoNext);
    favSurahs = read('favSurahs', () => [for (final x in _p.getStringList('favSurahs') ?? const <String>[]) ?int.tryParse(x)], favSurahs);
    favReciters = read('favReciters', () => _p.getStringList('favReciters') ?? <String>[], favReciters);
    bookmarks = read(
        'bookmarks',
        () => [for (final b in jsonDecode(_p.getString('bookmarks') ?? '[]') as List) Bookmark.fromJson(Map<String, dynamic>.from(b as Map))],
        bookmarks);
    tafsirId = read('tafsir', () => _p.getInt('tafsir') ?? tafsirId, tafsirId);
    playlists = read(
        'playlists',
        () => [for (final j in jsonDecode(_p.getString('playlists') ?? '[]') as List) Playlist.fromJson(Map<String, dynamic>.from(j as Map))],
        playlists);
    reminders = read('reminders', () {
      final rem = _p.getString('reminders');
      return rem == null ? reminders : {...reminders, ...Map<String, bool>.from(jsonDecode(rem) as Map)};
    }, reminders);
    dailyTime = read('dailyTime', () {
      final dt = _p.getInt('dailyTime');
      return dt == null || dt < 0 || dt >= 24 * 60 ? dailyTime : TimeOfDay(hour: dt ~/ 60, minute: dt % 60);
    }, dailyTime);
    _written = _values();
  }

  /// Every stored value, as written to the preferences. Lists and JSON are
  /// compared as their encoded text.
  Map<String, Object> _values() => {
        'reciter': reciterId,
        'trVoice': translationVoiceId,
        'listenMode': listenMode.index,
        'translation': translationId,
        'show': show.index,
        'script': script.name,
        'arSize': arabicSize,
        'focusSize': focusSize,
        'trSize': translationSize,
        'speed': speed,
        'repeat': repeat,
        'theme': themeMode.index,
        'goal': goalMinutes,
        'quickTr': List<String>.of(quickTranslations),
        'wifiPrefetch': wifiPrefetch,
        'autoNext': autoNext,
        'favSurahs': [for (final n in favSurahs) '$n'],
        'favReciters': List<String>.of(favReciters),
        'bookmarks': jsonEncode([for (final b in bookmarks) b.toJson()]),
        'tafsir': tafsirId,
        'playlists': jsonEncode([for (final p in playlists) p.toJson()]),
        'reminders': jsonEncode(reminders),
        'dailyTime': dailyTime.hour * 60 + dailyTime.minute,
      };

  Map<String, Object> _written = const {};

  static bool _same(Object? a, Object? b) =>
      a is List && b is List ? a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x) : a == b;

  /// Writes only the values that changed since the last write, so a speed
  /// tap no longer rewrites the bookmarks and playlists.
  void _save() {
    final now = _values();
    for (final e in now.entries) {
      if (_same(_written[e.key], e.value)) continue;
      final v = e.value;
      switch (v) {
        case String():
          _p.setString(e.key, v);
        case int():
          _p.setInt(e.key, v);
        case double():
          _p.setDouble(e.key, v);
        case bool():
          _p.setBool(e.key, v);
        case List<String>():
          _p.setStringList(e.key, v);
      }
    }
    _written = now;
  }

  void update(void Function(Settings s) change) {
    change(this);
    _save();
    notifyListeners();
  }

  /// Picks a translation and, where one exists, the voice in its language, so
  /// the audio follows the text (Jalandhry text with Shamshad Ali Khan audio).
  void setTranslation(String id) => update((s) {
        s.translationId = id;
        final v = voiceFor(id);
        if (v != null) s.translationVoiceId = v.id;
        if (s.show == ShowMode.arabic) s.show = ShowMode.both;
        if (!s.quickTranslations.contains(id)) {
          s.quickTranslations = [id, ...s.quickTranslations].take(4).toList();
        }
      });

  bool isFavSurah(int n) => favSurahs.contains(n);
  bool isFavReciter(String id) => favReciters.contains(id);

  /// Adds or removes a favourite surah; returns whether it is now a favourite.
  bool toggleFavSurah(int n) {
    final on = !favSurahs.contains(n);
    update((s) => on ? s.favSurahs.add(n) : s.favSurahs.remove(n));
    return on;
  }

  bool toggleFavReciter(String id) {
    final on = !favReciters.contains(id);
    update((s) => on ? s.favReciters.add(id) : s.favReciters.remove(id));
    return on;
  }

  Bookmark? bookmarkOf(int surah, int ayah) {
    for (final b in bookmarks) {
      if (b.surah == surah && b.ayah == ayah) return b;
    }
    return null;
  }

  /// Saves the ayah, or updates its note when it is saved already.
  void saveBookmark(int surah, int ayah, {String? note}) => update((s) {
        final old = s.bookmarkOf(surah, ayah);
        if (old != null) {
          s.bookmarks[s.bookmarks.indexOf(old)] = old.withNote(note ?? old.note);
        } else {
          s.bookmarks.insert(0, Bookmark(surah, ayah, note: note ?? '', at: DateTime.now()));
        }
      });

  void removeBookmark(int surah, int ayah) => update((s) => s.bookmarks.removeWhere((b) => b.surah == surah && b.ayah == ayah));

  Playlist? playlistById(String id) {
    for (final p in playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Adds the playlist, or stores its changes.
  void savePlaylist(Playlist p) => update((s) {
        final i = s.playlists.indexWhere((x) => x.id == p.id);
        if (i < 0) {
          s.playlists.add(p);
        } else {
          s.playlists[i] = p;
        }
      });

  void removePlaylist(String id) => update((s) => s.playlists.removeWhere((p) => p.id == id));

  SharedPreferences get prefs => _p;
}
