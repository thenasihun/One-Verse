// Plain Dart, no Flutter: tool/rules_test/read_audio.dart reads with it.
import 'board.dart';

/// Which recording plays a surah, as the admin panel can choose it. [wire] is
/// how board/audio writes it.
enum AudioUse {
  /// As the catalog is built ([Reciter.builtIn]).
  catalog('default'),

  /// The reciter's own source, [Reciter.timing]: Quran.com for most.
  quranCom('quran.com'),

  /// Quran.com's file with the word timings on our data site (QUL's).
  qul('qul'),

  /// The other recording of the catalog, [Reciter.replaced].
  replacement('replacement');

  final String wire;
  const AudioUse(this.wire);

  static AudioUse? byWire(Object? s) => values.where((u) => u.wire == s).firstOrNull;
}

/// What the admin panel changed in the catalog: one public Firestore document,
/// `board/audio`, read with a plain request. The panel (admin/public/pages/
/// audio.js) writes it and firestore.rules checks its outline; change the
/// three together.
///
/// | Field | Type | |
/// |---|---|---|
/// | `hidden` | list of strings | Reciters not offered in the app |
/// | `recordings` | list of maps | `reciter` (id), `surah` (1–114), `use` ([AudioUse.wire]) |
///
/// Anything missing or odd is left out, so what is left is the catalog as
/// built. Whether a reciter's surah can have the recording chosen is
/// [Reciter.offers]: a choice it cannot have is the catalog's.
class AudioChoices {
  final Set<String> hidden;
  final Map<String, Map<int, AudioUse>> uses;

  const AudioChoices({this.hidden = const {}, this.uses = const {}});

  /// What the app goes by now. AudioBoard sets it from the last answer.
  static AudioChoices current = const AudioChoices();

  /// Works without a key or a sign-in: the rules let anyone read this one.
  static const url = 'https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/board/audio';

  /// As many as the rules let the panel write.
  static const mostHidden = 100, mostRecordings = 500;

  AudioUse useOf(String reciterId, int n) => uses[reciterId]?[n] ?? AudioUse.catalog;

  bool get isEmpty => hidden.isEmpty && uses.isEmpty;

  /// From the document as Firestore's REST API sends it.
  factory AudioChoices.fromFirestore(Object? document) {
    final m = Board.fields(document);
    final hidden = <String>{
      for (final v in _list(m['hidden']).take(mostHidden))
        if (v case {'stringValue': final String id} when _id.hasMatch(id)) id,
    };
    final uses = <String, Map<int, AudioUse>>{};
    for (final v in _list(m['recordings']).take(mostRecordings)) {
      final r = Board.fields(v is Map ? v['mapValue'] : null);
      final id = r['reciter'], n = r['surah'], use = AudioUse.byWire(r['use']);
      if (id is! String || !_id.hasMatch(id) || n is! int || n < 1 || n > 114 || use == null || use == AudioUse.catalog) continue;
      uses.putIfAbsent(id, () => {}).putIfAbsent(n, () => use); // the first one counts
    }
    return AudioChoices(hidden: hidden, uses: uses);
  }

  static final _id = RegExp(r'^[a-z0-9._-]{1,64}$');

  static List<Object?> _list(Object? v) => v is Map && v['values'] is List ? v['values'] as List : const [];

  @override
  bool operator ==(Object other) =>
      other is AudioChoices &&
      hidden.length == other.hidden.length &&
      hidden.containsAll(other.hidden) &&
      uses.length == other.uses.length &&
      uses.entries.every((e) => _same(e.value, other.uses[e.key]));

  static bool _same(Map<int, AudioUse> a, Map<int, AudioUse>? b) =>
      b != null && a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  @override
  int get hashCode => Object.hash(Object.hashAllUnordered(hidden), Object.hashAllUnordered(uses.keys));
}
