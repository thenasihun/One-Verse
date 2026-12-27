import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/catalog.dart';
import '../data/downloads.dart';
import '../data/models.dart';
import '../data/network.dart';
import '../data/repository.dart';
import 'playback.dart';
import 'playlists.dart';
import 'settings.dart';

/// What a playlist takes, worked out from the recordings themselves: how long
/// it plays and how much room it needs on the phone. Nothing is guessed: a
/// length or a size that is not known yet is null, and the screens show
/// nothing for it.
///
/// Lengths come from the ayah timings of the recording (fetched once, as the
/// player does, and kept), from the saved length of a recording without
/// timings once it has played, and for ayah files from the files on the
/// phone. Sizes come from what was saved and from [Downloads.estimateSurahBytes].
class PlaylistFacts extends ChangeNotifier {
  PlaylistFacts._(this.downloads, this.settings, this.playback);

  final Downloads downloads;
  final Settings settings;
  final Playback playback;
  QuranRepository get repo => downloads.repo;

  static final _of = Expando<PlaylistFacts>();

  /// The facts for the app's downloads (one set for its life).
  static PlaylistFacts of(Downloads downloads, Settings settings, Playback playback) =>
      _of[downloads] ??= PlaylistFacts._(downloads, settings, playback);

  final Map<String, int?> _ms = {};
  final Map<String, int?> _bytes = {};
  final Set<String> _asked = {};

  // One question at a time: a list of 37 surahs does not send 37 requests at
  // once.
  final List<Future<void> Function()> _queue = [];
  bool _busy = false;

  void _ask(String key, Future<void> Function() work) {
    if (!_asked.add(key)) return;
    _queue.add(work);
    if (!_busy) unawaited(_drain());
  }

  Future<void> _drain() async {
    _busy = true;
    try {
      while (_queue.isNotEmpty) {
        await _queue.removeAt(0)().catchError((Object e) => debugPrint('Playlist facts: $e'));
        notifyListeners();
      }
    } finally {
      _busy = false;
    }
  }

  /// Asks again for what was not known the last time (offline then, or the
  /// recording not played yet).
  void retryUnknown() {
    _asked.removeWhere((k) => (_ms.containsKey(k) && _ms[k] == null) || (_bytes.containsKey(k) && _bytes[k] == null));
    _ms.removeWhere((_, v) => v == null);
    _bytes.removeWhere((_, v) => v == null);
  }

  /// Who recites the list's surah [n]: its reciter, or the voice standing in
  /// for a surah it did not record.
  Reciter voiceFor(Playlist p, int n) {
    final r = p.reciterId == null ? settings.reciter : reciterById(p.reciterId!);
    return Playback.standInFor(r, n) ?? r;
  }

  // ---------------------------------------------------------------- lengths

  /// How long [it] of [p] plays once, in ms, as it would be heard now (the
  /// listen mode and translation voice chosen). Null while not known.
  int? itemMs(Playlist p, PlaylistItem it) {
    final who = voiceFor(p, it.surah);
    final mode = settings.listenMode;
    final voice = settings.translationVoice;
    final info = repo.surah(it.surah);
    // Without ayah timings a passage plays as the whole surah.
    final wise = playback.ayahWiseWith(who);
    final last = info.ayahs < 1 ? 1 : info.ayahs;
    final from = wise ? it.from.clamp(1, last) : 1;
    final to = wise ? it.to.clamp(from, last) : last;
    // Arabic + translation reads the meaning after each ayah only where the
    // two can be paired; elsewhere the Arabic plays on its own.
    final paired = mode == ListenMode.arabicTranslation && who.hasAyahSync && who.alsoReads == null && voice.has(it.surah);
    final arabic = mode != ListenMode.translation;
    final translation = mode == ListenMode.translation || paired;
    final key = 'ms|${arabic ? who.id : ''}|${translation ? voice.id : ''}|${it.surah}|$from|$to';
    if (_ms.containsKey(key)) return _ms[key];
    _ask(key, () async {
      int? total = 0;
      if (arabic) total = await _arabicMs(who, it.surah, from, to, last);
      if (total != null && translation) {
        final t = await _ayahFilesMs(voice, it.surah, from, to);
        total = t == null ? null : total + t;
      }
      _ms[key] = total;
    });
    return null;
  }

  /// The whole list once through, every item as many times as it repeats.
  /// Null until every item's length is known.
  int? totalMs(Playlist p) {
    var t = 0;
    var known = true;
    for (final it in p.items) {
      final ms = itemMs(p, it); // asks for every item, not only the first unknown
      if (ms == null) {
        known = false;
      } else {
        t += ms * it.reps;
      }
    }
    return known && p.items.isNotEmpty ? t : null;
  }

  Future<int?> _arabicMs(Reciter who, int n, int from, int to, int last) async {
    if (!who.has(n)) return null;
    final src = who.timingFor(n);
    if (src != null && src.kind != TimingKind.ayahFiles) {
      SurahTiming? t;
      try {
        t = await repo.timing(who, n);
      } catch (_) {
        return null; // offline, or the server did not answer: not known yet
      }
      if (t != null) {
        if (t.ayahs.isEmpty) {
          // No published timings: only the whole surah plays, and its length
          // is known once the player has loaded it.
          if (from != 1 || to != last) return null;
          final ms = (await repo.store.read('len_${who.id}_$n'))?.data;
          return ms is int && ms > 0 ? ms : null;
        }
        if (to > t.ayahs.length) return null;
        // From the very start of the file for the first ayah: the opening
        // (isti'adha, basmala) plays too.
        final start = from <= 1 ? 0 : t.ayahs[from - 1].from;
        final end = t.ayahs[to - 1].to;
        return end > start ? end - start : null;
      }
    }
    return _ayahFilesMs(who, n, from, to);
  }

  /// The ayah files of [who] in surah [n] that are on the phone (or measured
  /// before), from their sizes. Streamed files are not measured from here.
  Future<int?> _ayahFilesMs(Reciter who, int n, int from, int to) async {
    final ed = who.ayahEdition;
    if (ed == null) return null;
    final l = await downloads.ayahDurations(ed, n, localOnly: true);
    if (to > l.length) return null;
    var ms = 0;
    for (var a = from; a <= to; a++) {
      final x = l[a - 1];
      if (x == null) return null;
      ms += x;
    }
    return ms;
  }

  // ---------------------------------------------------------------- sizes

  /// The surahs [p] saves, each with who recites it. A surah nobody records
  /// in this list is left out.
  List<(int, Reciter)> surahsOf(Playlist p) => [
        for (final n in {for (final it in p.items) it.surah})
          if (voiceFor(p, n).has(n)) (n, voiceFor(p, n)),
      ];

  /// The translation voice saved with the surahs, as a download saves it.
  Reciter? get _voice => settings.listenMode == ListenMode.arabic ? null : settings.translationVoice;

  /// What saving [p] for offline takes: the surahs saved already, their
  /// bytes, and the bytes still to download (null while not known). Without
  /// [estimate] the server is not asked for sizes (where only the count of
  /// saved surahs is shown).
  ({int count, int saved, int savedBytes, int? leftBytes}) offline(Playlist p, {bool estimate = true}) {
    var saved = 0, savedBytes = 0;
    int? left = 0;
    final all = surahsOf(p);
    final voice = _voice;
    for (final (n, who) in all) {
      final rec = downloads.recordFor(n, who.id);
      if (rec != null) {
        saved++;
        savedBytes += rec.bytes;
        continue;
      }
      final key = 'b|${who.id}|${voice?.id}|$n';
      if (!_bytes.containsKey(key)) {
        left = null;
        if (estimate && NetworkStatus.instance.online) {
          _ask(key, () async => _bytes[key] = await downloads.estimateSurahBytes(who, n, voice: voice));
        }
        continue;
      }
      final b = _bytes[key];
      left = b == null || left == null ? null : left + b;
    }
    return (count: all.length, saved: saved, savedBytes: savedBytes, leftBytes: left);
  }
}

/// "9 min", "45 sec", "1 h 52 min": a length to read at a glance.
String fmtLength(int ms) {
  final s = (ms / 1000).round();
  if (s < 60) return '$s sec';
  final m = (s / 60).round();
  if (m < 60) return '$m min';
  return m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${m % 60} min';
}
