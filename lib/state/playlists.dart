import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A part of a playlist: ayahs [from]..[to] of [surah], played [reps] times
/// in a row before the next part.
class PlaylistItem {
  final int surah, from, to;
  final int reps;
  const PlaylistItem(this.surah, this.from, this.to, {this.reps = 1});

  /// The choices for [reps], in the order a tap steps through them.
  static const repSteps = [1, 2, 3, 5, 7];

  /// The same passage, played [times] times.
  PlaylistItem withReps(int times) => PlaylistItem(surah, from, to, reps: times);

  Map<String, dynamic> toJson() => {'s': surah, 'f': from, 't': to, if (reps != 1) 'x': reps};
  factory PlaylistItem.fromJson(Map<String, dynamic> j) =>
      PlaylistItem(j['s'] as int, j['f'] as int, j['t'] as int, reps: ((j['x'] as num?)?.toInt() ?? 1).clamp(1, 9));
}

/// The listener's own list: surahs or passages in their order, recited by one
/// reciter, with an optional reminder on chosen days.
class Playlist {
  final String id;
  String name;
  String? reciterId; // null: whoever is chosen in the player
  List<PlaylistItem> items;
  bool remind;
  int remindAt; // minutes after midnight
  Set<int> days; // DateTime.monday..DateTime.sunday
  bool repeat; // start again after the last item
  bool shuffle; // play the items in a new order each round, until turned off

  /// The ready list this one was saved from ([ReadyList.id]), for its cover.
  String? ready;

  Playlist({
    required this.id,
    required this.name,
    this.reciterId,
    List<PlaylistItem>? items,
    this.remind = false,
    this.remindAt = 6 * 60,
    Set<int>? days,
    this.repeat = false,
    this.shuffle = false,
    this.ready,
  })  : items = items ?? [],
        days = days ?? {1, 2, 3, 4, 5, 6, 7};

  bool get daily => days.length == 7;

  /// A ready list, played as it comes with the app. It is not stored with
  /// the listener's own lists; saving a copy makes one of those.
  bool get isReady => id.startsWith(ReadyList.idPrefix);

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'r': reciterId,
        'i': [for (final it in items) it.toJson()],
        'rm': remind,
        'at': remindAt,
        'd': days.toList()..sort(),
        'rp': repeat,
        if (shuffle) 'sh': true,
        if (ready != null) 'tp': ready,
      };

  /// A copy with a new id, e.g. to make a variation of a list. Its items are
  /// its own, so the two lists never share a passage being played.
  Playlist copy({required String id, String? name}) => Playlist(
        id: id,
        name: name ?? '${this.name} (copy)',
        reciterId: reciterId,
        items: [for (final it in items) PlaylistItem(it.surah, it.from, it.to, reps: it.reps)],
        remind: false,
        remindAt: remindAt,
        days: Set.of(days),
        repeat: repeat,
        shuffle: shuffle,
        ready: isReady ? this.id.substring(ReadyList.idPrefix.length) : ready,
      );

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'] as String,
        name: j['n'] as String,
        reciterId: j['r'] as String?,
        items: [for (final i in (j['i'] as List)) PlaylistItem.fromJson(Map<String, dynamic>.from(i as Map))],
        remind: (j['rm'] as bool?) ?? false,
        remindAt: (j['at'] as int?) ?? 6 * 60,
        days: {for (final d in (j['d'] as List? ?? const [1, 2, 3, 4, 5, 6, 7])) d as int},
        repeat: (j['rp'] as bool?) ?? false,
        shuffle: (j['sh'] as bool?) ?? false,
        ready: j['tp'] as String?,
      );
}

/// A list that comes with the app: it plays at once, and becomes the
/// listener's own when they save a copy or edit it.
class ReadyList {
  final String id, name;
  final List<PlaylistItem> items;

  /// When a reminder for a copy of it would ring, if one is turned on.
  final int remindAt;

  /// The cover's title when it is not the first surah's name.
  final String? arabic;
  const ReadyList(this.id, this.name, this.items, this.remindAt, {this.arabic});

  static const idPrefix = 'ready:';
  String get playlistId => '$idPrefix$id';
}

/// The ready lists, in the order the Playlists screen shows them.
const readyLists = [
  ReadyList('friday', 'Friday', [PlaylistItem(18, 1, 110)], 7 * 60 + 30),
  ReadyList('sleep', 'Before sleep', [PlaylistItem(67, 1, 30), PlaylistItem(32, 1, 30), PlaylistItem(2, 285, 286)], 22 * 60),
  ReadyList('morning', 'Morning', [PlaylistItem(36, 1, 83), PlaylistItem(55, 1, 78)], 6 * 60 + 15),
  ReadyList('protection', 'Protection',
      [PlaylistItem(1, 1, 7), PlaylistItem(2, 255, 255), PlaylistItem(112, 1, 4), PlaylistItem(113, 1, 5), PlaylistItem(114, 1, 6)], 20 * 60),
  // Juz Amma, An-Naba to An-Nas, each surah three times over.
  ReadyList('juzamma', 'Memorise Juz Amma', _juzAmma, 6 * 60, arabic: 'عمّ'),
];

const _juzAmma = [
  PlaylistItem(78, 1, 40, reps: 3), PlaylistItem(79, 1, 46, reps: 3), PlaylistItem(80, 1, 42, reps: 3), PlaylistItem(81, 1, 29, reps: 3),
  PlaylistItem(82, 1, 19, reps: 3), PlaylistItem(83, 1, 36, reps: 3), PlaylistItem(84, 1, 25, reps: 3), PlaylistItem(85, 1, 22, reps: 3),
  PlaylistItem(86, 1, 17, reps: 3), PlaylistItem(87, 1, 19, reps: 3), PlaylistItem(88, 1, 26, reps: 3), PlaylistItem(89, 1, 30, reps: 3),
  PlaylistItem(90, 1, 20, reps: 3), PlaylistItem(91, 1, 15, reps: 3), PlaylistItem(92, 1, 21, reps: 3), PlaylistItem(93, 1, 11, reps: 3),
  PlaylistItem(94, 1, 8, reps: 3), PlaylistItem(95, 1, 8, reps: 3), PlaylistItem(96, 1, 19, reps: 3), PlaylistItem(97, 1, 5, reps: 3),
  PlaylistItem(98, 1, 8, reps: 3), PlaylistItem(99, 1, 8, reps: 3), PlaylistItem(100, 1, 11, reps: 3), PlaylistItem(101, 1, 11, reps: 3),
  PlaylistItem(102, 1, 8, reps: 3), PlaylistItem(103, 1, 3, reps: 3), PlaylistItem(104, 1, 9, reps: 3), PlaylistItem(105, 1, 5, reps: 3),
  PlaylistItem(106, 1, 4, reps: 3), PlaylistItem(107, 1, 7, reps: 3), PlaylistItem(108, 1, 3, reps: 3), PlaylistItem(109, 1, 6, reps: 3),
  PlaylistItem(110, 1, 3, reps: 3), PlaylistItem(111, 1, 5, reps: 3), PlaylistItem(112, 1, 4, reps: 3), PlaylistItem(113, 1, 5, reps: 3),
  PlaylistItem(114, 1, 6, reps: 3),
];

ReadyList? readyListById(String? id) {
  for (final r in readyLists) {
    if (r.id == id) return r;
  }
  return null;
}

/// The ready lists as playlists. Each is one object for the life of the app,
/// so the list playing is the one on screen: a Shuffle or Repeat turned on
/// there applies to what plays. Those two choices are kept on the phone.
class ReadyPlaylists {
  ReadyPlaylists._(this._prefs) {
    final raw = _prefs.getString(_key);
    Map<String, dynamic> modes = const {};
    try {
      if (raw != null) modes = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {}
    for (final r in readyLists) {
      final m = modes[r.id];
      _lists[r.id] = Playlist(
        id: r.playlistId,
        name: r.name,
        items: List.of(r.items),
        remindAt: r.remindAt,
        repeat: m is Map && m['rp'] == true,
        shuffle: m is Map && m['sh'] == true,
      );
    }
  }

  static const _key = 'ready_modes';
  static final _of = Expando<ReadyPlaylists>();

  /// The ready lists kept in [prefs].
  static ReadyPlaylists of(SharedPreferences prefs) => _of[prefs] ??= ReadyPlaylists._(prefs);

  final SharedPreferences _prefs;
  final Map<String, Playlist> _lists = {};

  Playlist list(ReadyList r) => _lists[r.id]!;

  /// The ready list behind [playlistId], if it is one.
  Playlist? byPlaylistId(String playlistId) =>
      playlistId.startsWith(ReadyList.idPrefix) ? _lists[playlistId.substring(ReadyList.idPrefix.length)] : null;

  /// Stores Shuffle and Repeat of every ready list.
  void save() => _prefs.setString(_key, jsonEncode({
        for (final e in _lists.entries)
          if (e.value.repeat || e.value.shuffle) e.key: {'rp': e.value.repeat, 'sh': e.value.shuffle},
      }));
}

/// The ready lists as (name, items, reminder time), for screens that offer
/// them as a start.
final playlistTemplates = <(String, List<PlaylistItem>, int)>[
  for (final r in readyLists) (r.name, r.items, r.remindAt),
];
