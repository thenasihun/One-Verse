import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/catalog.dart';
import '../data/models.dart';
import '../data/tafsir.dart';
import 'playlists.dart';

/// A saved ayah, or a saved tafseer of an ayah ([book] is not 0): the whole
/// commentary, or [lines] chosen from it. Each may carry a note, which stays
/// on the phone.
class Bookmark {
  final int surah, ayah;
  final String note;
  final DateTime at;

  /// The tafseer book (tafsir.dart), or 0 for an ayah.
  final int book;

  /// The lines chosen from the tafseer, one per line; empty for the whole.
  final String lines;
  const Bookmark(this.surah, this.ayah, {this.note = '', required this.at, this.book = 0, this.lines = ''});

  bool get isTafsir => book != 0;

  Bookmark withNote(String n) => Bookmark(surah, ayah, note: n, at: at, book: book, lines: lines);

  /// An ayah's bookmark is stored as it always was ("s", "a", "n", "t"); a
  /// tafseer adds "b" and "l".
  Map<String, dynamic> toJson() => {
        's': surah,
        'a': ayah,
        'n': note,
        't': at.millisecondsSinceEpoch,
        if (book != 0) 'b': book,
        if (lines.isNotEmpty) 'l': lines,
      };
  factory Bookmark.fromJson(Map<String, dynamic> j) => Bookmark(j['s'] as int, j['a'] as int,
      note: (j['n'] as String?) ?? '',
      at: DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
      book: (j['b'] as int?) ?? 0,
      lines: (j['l'] as String?) ?? '');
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
  // Download settings (the Library's gear): big downloads wait for Wi-Fi; the
  // translation audio is saved with each surah for Arabic + meaning; a
  // streamed surah is kept for next time (the stream cache).
  bool downloadWifiOnly = true, downloadVoice = true, keepPlays = true;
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

  /// The book chosen, or the one for the translation's language.
  TafsirBook get chosenTafsir => tafsirById(tafsirId != 0 ? tafsirId : defaultTafsirFor(translationId));

  /// The book that opens: [chosenTafsir] unless the admin panel hid it. Then
  /// the first shown book in the translation's language, or the first shown.
  TafsirBook get tafsir => tafsirFor(tafsirId, translationId);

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
    downloadWifiOnly = read('dlWifiOnly', () => _p.getBool('dlWifiOnly') ?? downloadWifiOnly, downloadWifiOnly);
    downloadVoice = read('dlVoice', () => _p.getBool('dlVoice') ?? downloadVoice, downloadVoice);
    keepPlays = read('keepPlays', () => _p.getBool('keepPlays') ?? keepPlays, keepPlays);
    autoNext = read('autoNext', () => _p.getBool('autoNext') ?? autoNext, autoNext);
    favSurahs = read('favSurahs', () => [for (final x in _p.getStringList('favSurahs') ?? const <String>[]) ?int.tryParse(x)], favSurahs);
    favReciters = read('favReciters', () => _p.getStringList('favReciters') ?? <String>[], favReciters);
    // A bookmark or playlist that cannot be read is skipped on its own: the
    // rest are kept, and are not lost at the next save.
    bookmarks = read('bookmarks', () => _each(_p.getString('bookmarks'), Bookmark.fromJson, _validBookmark), bookmarks);
    tafsirId = read('tafsir', () => _p.getInt('tafsir') ?? tafsirId, tafsirId);
    playlists = read('playlists', () {
      final out = <Playlist>[];
      for (final p in _each(_p.getString('playlists'), Playlist.fromJson, (_) => true)) {
        if (out.any((x) => x.id == p.id)) continue; // one list per id
        p.items.removeWhere((it) => it.surah < 1 || it.surah > 114 || it.from < 1 || it.to < it.from);
        p.name = playlistName(p.name);
        out.add(p);
      }
      return out;
    }, playlists);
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
        'dlWifiOnly': downloadWifiOnly,
        'dlVoice': downloadVoice,
        'keepPlays': keepPlays,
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

  /// Reads a stored JSON list one entry at a time: an entry that cannot be
  /// read, or that [valid] refuses, is left out instead of the whole list.
  static List<T> _each<T>(String? raw, T Function(Map<String, dynamic> j) parse, bool Function(T x) valid) {
    final out = <T>[];
    for (final j in jsonDecode(raw ?? '[]') as List) {
      try {
        final x = parse(Map<String, dynamic>.from(j as Map));
        if (valid(x)) out.add(x);
      } catch (e) {
        debugPrint('Skipped an unreadable entry: $e');
      }
    }
    return out;
  }

  static bool _validBookmark(Bookmark b) => b.surah >= 1 && b.surah <= 114 && b.ayah >= 1;

  /// The ayah's own bookmark (not a tafseer of it).
  Bookmark? bookmarkOf(int surah, int ayah) {
    for (final b in bookmarks) {
      if (!b.isTafsir && b.surah == surah && b.ayah == ayah) return b;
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

  void removeBookmark(int surah, int ayah) => update((s) => s.bookmarks.removeWhere((b) => !b.isTafsir && b.surah == surah && b.ayah == ayah));

  Playlist? playlistById(String id) {
    for (final p in playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// The longest playlist name kept; a longer one is cut.
  static const playlistNameMax = 60;

  /// [name] as a playlist is called: trimmed, never empty, never too long.
  static String playlistName(String name) {
    final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (n.isEmpty) return 'My playlist';
    return n.length <= playlistNameMax ? n : n.substring(0, playlistNameMax).trimRight();
  }

  /// [name], or "[name] 2", "[name] 3"… when a playlist is called that
  /// already, so new lists can be told apart.
  String uniquePlaylistName(String name) {
    final base = playlistName(name);
    bool taken(String n) => playlists.any((p) => p.name.toLowerCase() == n.toLowerCase());
    if (!taken(base)) return base;
    for (var i = 2;; i++) {
      final suffix = ' $i';
      final n = '${base.length + suffix.length > playlistNameMax ? base.substring(0, playlistNameMax - suffix.length).trimRight() : base}$suffix';
      if (!taken(n)) return n;
    }
  }

  /// An id no playlist has yet.
  String newPlaylistId() {
    var id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    while (playlistById(id) != null) {
      id = '${id}x';
    }
    return id;
  }

  /// Adds the playlist, or stores its changes.
  void savePlaylist(Playlist p) => update((s) {
        p.name = playlistName(p.name);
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
