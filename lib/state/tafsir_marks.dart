import 'settings.dart';

/// Tafseer in the Bookmarks list: the whole commentary on an ayah in one
/// book, or lines chosen from it, with an optional note. They share the list
/// (and its stored format) with the ayah bookmarks; see [Bookmark].
extension TafsirMarks on Settings {
  /// Everything saved from [book]'s commentary on this ayah.
  List<Bookmark> tafsirMarksOf(int book, int surah, int ayah) => [
    for (final b in bookmarks)
      if (b.book == book && b.surah == surah && b.ayah == ayah) b,
  ];

  /// Saves the whole commentary ([lines] empty) or the chosen lines, newest
  /// first. The same lines again keep their place; a [note] given replaces
  /// theirs. Returns what is now in the list.
  Bookmark saveTafsir(int book, int surah, int ayah, {String lines = '', String? note}) {
    final text = tidyLines(lines);
    late Bookmark saved;
    update((s) {
      final i = s.bookmarks.indexWhere((b) => b.book == book && b.surah == surah && b.ayah == ayah && b.lines == text);
      if (i >= 0) {
        saved = note == null ? s.bookmarks[i] : s.bookmarks[i].withNote(note);
        s.bookmarks[i] = saved;
      } else {
        saved = Bookmark(surah, ayah, book: book, lines: text, note: note ?? '', at: DateTime.now());
        s.bookmarks.insert(0, saved);
      }
    });
    return saved;
  }

  /// Takes [marks] out of the list; returns them with their places, last
  /// taken first, for [restoreMarks].
  List<(int, Bookmark)> removeMarks(Iterable<Bookmark> marks) {
    final gone = <(int, Bookmark)>[];
    update((s) {
      for (final m in marks.toList()) {
        final i = s.bookmarks.indexOf(m);
        if (i < 0) continue;
        gone.add((i, m));
        s.bookmarks.removeAt(i);
      }
    });
    return gone.reversed.toList();
  }

  /// Puts back what [removeMarks] took, where it was.
  void restoreMarks(List<(int, Bookmark)> gone) => update((s) {
    for (final (i, m) in gone) {
      if (s.bookmarks.contains(m)) continue;
      s.bookmarks.insert(i.clamp(0, s.bookmarks.length), m);
    }
  });

  /// Gives [mark] a new note, in the same place.
  Bookmark noteMark(Bookmark mark, String note) {
    final now = mark.withNote(note.trim());
    update((s) {
      final i = s.bookmarks.indexOf(mark);
      if (i >= 0) s.bookmarks[i] = now;
    });
    return now;
  }

  /// The tafseer's text size, a step from -2 to 4 (0 is the board's).
  int get tafsirZoom => (prefs.getInt('tafsirZoom') ?? 0).clamp(tafsirZoomMin, tafsirZoomMax);
  set tafsirZoom(int z) => prefs.setInt('tafsirZoom', z.clamp(tafsirZoomMin, tafsirZoomMax));
}

const tafsirZoomMin = -2, tafsirZoomMax = 4;

/// Chosen lines as kept: each line trimmed, no empty ones.
String tidyLines(String s) => [
  for (final l in s.split('\n'))
    if (l.trim().isNotEmpty) l.trim().replaceAll(RegExp(r'\s+'), ' '),
].join('\n');
