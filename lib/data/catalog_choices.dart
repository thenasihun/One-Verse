// Plain Dart, no Flutter: tool/rules_test/read_catalog.dart reads with it.
import 'board.dart';

/// Which recording plays a surah, as the admin panel can choose it. [wire] is
/// how board/catalog writes it.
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
/// `board/catalog`, read with a plain request. The panel (admin/public/pages/
/// catalog.js) writes it and firestore.rules checks its outline; change the
/// three together.
///
/// | Field | Type | |
/// |---|---|---|
/// | `hiddenReciters` | list of strings | Reciters not offered in the app ([reciters]) |
/// | `hiddenVoices` | list of strings | Translation voices not offered ([translationVoices]) |
/// | `hiddenTranslations` | list of strings | Text translations not offered (alquran.cloud's ids) |
/// | `hiddenTafsir` | list of numbers | Tafseer books not offered ([tafsirBooks]) |
/// | `recordings` | list of maps | `reciter` (id), `surah` (1–114), `use` ([AudioUse.wire]) |
///
/// Anything missing or odd is left out, so what is left is the catalog as
/// built. Whether a reciter's surah can have the recording chosen is
/// [Reciter.offers]: a choice it cannot have is the catalog's.
class CatalogChoices {
  final Set<String> hiddenReciters, hiddenVoices, hiddenTranslations;
  final Set<int> hiddenTafsir;
  final Map<String, Map<int, AudioUse>> uses;

  const CatalogChoices({
    this.hiddenReciters = const {},
    this.hiddenVoices = const {},
    this.hiddenTranslations = const {},
    this.hiddenTafsir = const {},
    this.uses = const {},
  });

  /// What the app goes by now. CatalogBoard sets it from the last answer.
  static CatalogChoices current = const CatalogChoices();

  /// Works without a key or a sign-in: the rules let anyone read this one.
  static const url = 'https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/board/catalog';

  /// As many as the rules let the panel write.
  static const mostReciters = 100, mostVoices = 50, mostTranslations = 300, mostTafsir = 50, mostRecordings = 500;

  AudioUse useOf(String reciterId, int n) => uses[reciterId]?[n] ?? AudioUse.catalog;

  bool get isEmpty => hiddenReciters.isEmpty && hiddenVoices.isEmpty && hiddenTranslations.isEmpty && hiddenTafsir.isEmpty && uses.isEmpty;

  CatalogChoices copyWith({Set<String>? hiddenReciters, Set<String>? hiddenVoices, Set<int>? hiddenTafsir}) => CatalogChoices(
        hiddenReciters: hiddenReciters ?? this.hiddenReciters,
        hiddenVoices: hiddenVoices ?? this.hiddenVoices,
        hiddenTranslations: hiddenTranslations,
        hiddenTafsir: hiddenTafsir ?? this.hiddenTafsir,
        uses: uses,
      );

  /// From the document as Firestore's REST API sends it.
  factory CatalogChoices.fromFirestore(Object? document) {
    final m = Board.fields(document);
    Set<String> ids(String field, int most) => {
          for (final v in _list(m[field]).take(most))
            if (v case {'stringValue': final String id} when _id.hasMatch(id)) id,
        };
    final uses = <String, Map<int, AudioUse>>{};
    for (final v in _list(m['recordings']).take(mostRecordings)) {
      final r = Board.fields(v is Map ? v['mapValue'] : null);
      final id = r['reciter'], n = r['surah'], use = AudioUse.byWire(r['use']);
      if (id is! String || !_id.hasMatch(id) || n is! int || n < 1 || n > 114 || use == null || use == AudioUse.catalog) continue;
      uses.putIfAbsent(id, () => {}).putIfAbsent(n, () => use); // the first one counts
    }
    return CatalogChoices(
      hiddenReciters: ids('hiddenReciters', mostReciters),
      hiddenVoices: ids('hiddenVoices', mostVoices),
      hiddenTranslations: ids('hiddenTranslations', mostTranslations),
      hiddenTafsir: {
        for (final v in _list(m['hiddenTafsir']).take(mostTafsir))
          if (v case {'integerValue': final String n} when int.tryParse(n) != null) int.parse(n),
      },
      uses: uses,
    );
  }

  static final _id = RegExp(r'^[a-z0-9._-]{1,64}$');

  static List<Object?> _list(Object? v) => v is Map && v['values'] is List ? v['values'] as List : const [];

  @override
  bool operator ==(Object other) =>
      other is CatalogChoices &&
      _sameSet(hiddenReciters, other.hiddenReciters) &&
      _sameSet(hiddenVoices, other.hiddenVoices) &&
      _sameSet(hiddenTranslations, other.hiddenTranslations) &&
      _sameSet(hiddenTafsir, other.hiddenTafsir) &&
      uses.length == other.uses.length &&
      uses.entries.every((e) => _same(e.value, other.uses[e.key]));

  static bool _sameSet<T>(Set<T> a, Set<T> b) => a.length == b.length && a.containsAll(b);

  static bool _same(Map<int, AudioUse> a, Map<int, AudioUse>? b) =>
      b != null && a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  @override
  int get hashCode => Object.hash(Object.hashAllUnordered(hiddenReciters), Object.hashAllUnordered(hiddenVoices),
      Object.hashAllUnordered(hiddenTranslations), Object.hashAllUnordered(hiddenTafsir), Object.hashAllUnordered(uses.keys));
}

/// Whether the text translation [id] is offered in the app.
bool translationShown(String id) => !CatalogChoices.current.hiddenTranslations.contains(id);
