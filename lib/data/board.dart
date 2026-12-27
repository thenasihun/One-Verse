import 'dart:convert';
import 'dart:typed_data';

/// What the admin panel says to the app: one public Firestore document,
/// `board/live`, read with a plain request. The panel (admin/) writes it and
/// firestore.rules checks it; change the three together.
///
/// Anything missing or odd in it means "nothing to show", never an error.
class Board {
  /// The app looks again after this long, at the next opening.
  final Duration every;

  /// Versions of the app older than this get Google Play's full-screen update.
  /// Empty: none.
  final String importantBelow;

  final Notice? notice;

  /// When the panel last published its other documents, by their names here,
  /// `home` (board/home) and `catalog` (board/catalog), in milliseconds since
  /// 1970. The app reads one only when its stamp is not the one it read it
  /// with. Empty when board/live has none; a stamp that is not a whole number
  /// is left out.
  final Map<String, int> stamps;

  const Board({this.every = minEvery, this.importantBelow = '', this.notice, this.stamps = const {}});

  static const minEvery = Duration(minutes: 15), maxEvery = Duration(days: 1);

  /// Works without a key or a sign-in: the rules let anyone read this one.
  static const url = 'https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/board/live';
  static String pictureUrl(String id) => 'https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/pictures/$id';

  /// From [url]'s answer.
  factory Board.fromFirestore(Object? json) => Board.fromMap(fields(json));

  factory Board.fromMap(Map<String, Object?> m) {
    final minutes = m['every'];
    return Board(
      every: minutes is int ? Duration(minutes: minutes.clamp(minEvery.inMinutes, maxEvery.inMinutes)) : minEvery,
      importantBelow: _text(m['importantBelow']),
      notice: Notice.fromMap(m['notice']),
      stamps: {
        if (m['stamps'] case final Map s)
          for (final MapEntry(:key, :value) in s.entries)
            if (value is int) '$key': value,
      },
    );
  }

  /// A Firestore REST document as a plain map: `{"title": {"stringValue":
  /// "x"}}` becomes `{"title": "x"}`. An empty map for anything else.
  static Map<String, Object?> fields(Object? document) {
    final f = document is Map ? document['fields'] : null;
    return f is Map ? {for (final e in f.entries) '${e.key}': _value(e.value)} : {};
  }

  /// The bytes of a document in `pictures/`, if they begin like a JPEG or a WebP.
  static Uint8List? picture(Object? document) {
    final d = fields(document)['data'];
    if (d is! Uint8List || d.length < 12) return null;
    final webp = String.fromCharCodes(d, 0, 4) == 'RIFF' && String.fromCharCodes(d, 8, 12) == 'WEBP';
    return webp || (d[0] == 0xFF && d[1] == 0xD8) ? d : null;
  }

  static Object? _value(Object? v) {
    if (v is! Map || v.isEmpty) return null;
    final x = v.values.first;
    return switch (v.keys.first) {
      'integerValue' => int.tryParse('$x'),
      'mapValue' => fields(x),
      'bytesValue' => _bytes(x),
      'nullValue' => null,
      _ => x,
    };
  }

  static Uint8List? _bytes(Object? x) {
    try {
      return base64Decode(x as String);
    } catch (_) {
      return null;
    }
  }
}

String _text(Object? v) => v is String ? v.trim() : '';

/// The words of a notice in one language.
typedef NoticeText = ({String title, String subtitle, String button});

/// One notice, as `board/live` holds it under `notice`:
///
/// | Field | Type | |
/// |---|---|---|
/// | `id` | string | New for each new notice: a closed one does not come back |
/// | `on` | bool | False after "Take down" |
/// | `en`, `ur` | map | `title` (40), `subtitle` (120), `button` (24). `ur` may be empty |
/// | `picture` | string | The document in `pictures/`, or '' |
/// | `opens` | map | `kind` screen, surah, web or none, and `screen`, `surah` + `ayah`, or `url` |
/// | `from`, `until` | int | Milliseconds since 1970 |
/// | `below` | string | Only versions older than this, or '' for everyone |
/// | `closable` | bool | |
class Notice {
  final String id, picture, below;
  final NoticeText en;

  /// Null when there is no Urdu: everyone sees the English.
  final NoticeText? ur;
  final NoticeTarget opens;
  final DateTime from, until;
  final bool closable;

  const Notice({
    required this.id,
    required this.en,
    required this.from,
    required this.until,
    this.ur,
    this.picture = '',
    this.below = '',
    this.opens = const NoticeTarget.none(),
    this.closable = true,
  });

  /// Null when it is off, or not a notice that can be shown.
  static Notice? fromMap(Object? m) {
    if (m is! Map || m['on'] != true) return null;
    final en = _words(m['en']), from = _date(m['from']), until = _date(m['until']);
    final id = _text(m['id']);
    if (id.isEmpty || en == null || from == null || until == null) return null;
    return Notice(
      id: id,
      en: en,
      ur: _words(m['ur']),
      picture: _text(m['picture']),
      below: _text(m['below']),
      opens: NoticeTarget.fromMap(m['opens']),
      from: from,
      until: until,
      closable: m['closable'] != false,
    );
  }

  /// Null for a number no date can hold, which DateTime answers with an error.
  static DateTime? _date(Object? ms) => ms is int && ms.abs() <= 8640000000000000 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;

  static NoticeText? _words(Object? m) {
    if (m is! Map) return null;
    final title = _text(m['title']);
    return title.isEmpty ? null : (title: title, subtitle: _text(m['subtitle']), button: _text(m['button']));
  }

  bool isOnAt(DateTime t) => !t.isBefore(from) && t.isBefore(until);

  /// Whether [version] ("2.3.0") is one this notice is for.
  bool isFor(String version) => below.isEmpty || olderThan(version, below);
}

/// Whether [version] comes before [other]: "2.3.0" before "2.10". False when
/// either is not a version.
bool olderThan(String version, String other) {
  List<int>? parts(String s) {
    final p = [for (final x in s.split('+').first.split('.')) int.tryParse(x)];
    return p.contains(null) ? null : [...p.cast<int>(), 0, 0, 0];
  }

  final a = parts(version), b = parts(other);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] < b[i];
  }
  return false;
}

enum NoticeScreen { surahs, progress, library, playlists, bookmarks }

/// Where the button leads. Exactly one of these is set, or none.
class NoticeTarget {
  final NoticeScreen? screen;
  final ({int surah, int ayah})? place;
  final Uri? link;

  const NoticeTarget.none()
      : screen = null,
        place = null,
        link = null;
  const NoticeTarget.screen(NoticeScreen this.screen)
      : place = null,
        link = null;
  const NoticeTarget.surah(int surah, int ayah)
      : screen = null,
        place = (surah: surah, ayah: ayah),
        link = null;
  const NoticeTarget.web(Uri this.link)
      : screen = null,
        place = null;

  bool get isNone => screen == null && place == null && link == null;

  /// A choice this version of the app does not know gives no button.
  static NoticeTarget fromMap(Object? m) {
    if (m is! Map) return const NoticeTarget.none();
    switch (m['kind']) {
      case 'screen':
        final s = NoticeScreen.values.asNameMap()[m['screen']];
        if (s != null) return NoticeTarget.screen(s);
      case 'surah':
        final n = m['surah'], a = m['ayah'];
        if (n is int && n >= 1 && n <= 114 && a is int && a >= 1) return NoticeTarget.surah(n, a);
      case 'web':
        final u = Uri.tryParse(_text(m['url']));
        if (u != null && u.isScheme('https') && u.host.contains('.')) return NoticeTarget.web(u);
    }
    return const NoticeTarget.none();
  }
}
