import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/api.dart';
import '../data/catalog.dart';
import '../data/downloads.dart';
import '../data/models.dart';
import '../data/network.dart';
import '../data/offline_sync.dart';
import '../data/repository.dart';
import 'audio_handler.dart';
import 'listening_log.dart';
import 'playlists.dart';
import 'settings.dart';

enum Phase { arabic, translation }

/// One playlist entry: an ayah's Arabic recitation or its translation.
class PlanItem {
  final int ayah;
  final Phase phase;
  const PlanItem(this.ayah, this.phase);
}

/// Saved so a closed app reopens on the same ayah, position and settings.
class Session {
  final int surah, ayah, positionMs;
  const Session(this.surah, this.ayah, this.positionMs);
}

/// The playback engine.
///
/// * Reciters with word timings and Arabic-only listening play one full-surah
///   file (gapless); the ayah and word come from the timings.
/// * Arabic + translation with timings plays clips of that file between
///   translation ayahs.
/// * Reciters without timings play alquran.cloud ayah files.
class Playback extends ChangeNotifier implements PlayerCommands {
  Playback({
    required this.repo,
    required this.settings,
    required this.downloads,
    required this.log,
    required this.sync,
    required this.handler,
  }) : player = handler.player {
    handler.commands = this;
    // just_audio repeats the index with later playback events; a repeat
    // seeks back, so a repeated index would count as one more end.
    _subs.add(player.currentIndexStream.distinct().listen(_onIndex));
    _subs.add(player.createPositionStream(steps: 2000, minPeriod: const Duration(milliseconds: 40), maxPeriod: const Duration(milliseconds: 120)).listen(_onPosition));
    _subs.add(player.playerStateStream.listen(_onState));
    _subs.add(player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace _) => _recover()));
    NetworkStatus.instance.addListener(_onNetwork);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  final QuranRepository repo;
  final Settings settings;
  final Downloads downloads;
  final ListeningLog log;
  final OfflineSync sync;
  final OvAudioHandler handler;
  final AudioPlayer player;
  final List<StreamSubscription> _subs = [];
  late final Timer _ticker;

  // What is loaded
  int surah = 67;
  int ayah = 1;
  bool hasSession = false;
  bool loading = false;
  String? error;
  Phase phase = Phase.arabic;
  List<VerseText> verses = const [];
  SurahTiming? timing;
  bool singleFile = false;
  List<PlanItem> items = const [];
  String? _loadedKey;

  // Fine-grained state for the UI (no full rebuilds)
  final ValueNotifier<int> word = ValueNotifier(-2); // -2 idle (all lit), -1 none yet, >= count all lit
  final ValueNotifier<double> ayahProgress = ValueNotifier(0);
  final ValueNotifier<Duration> ayahPosition = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> ayahLength = ValueNotifier(Duration.zero);

  // The surah clock: time across the whole surah, for the player bar, the
  // mini player and the notification. Playlist items whose length is not
  // known yet count as the average of the known ones.
  final ValueNotifier<Duration> surahPosition = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> surahLength = ValueNotifier(Duration.zero);
  List<int?> _itemMs = const [];
  List<int> _startMs = const [0]; // start of each item in surah time; last = total
  int _buildGen = 0;

  /// One-off messages for the user (shown as a toast by the shell).
  final ValueNotifier<String?> notice = ValueNotifier(null);

  // Memorisation loop: plays ayahs [loopFrom]..[loopTo] of this surah
  // [loopTimes] times (0 = until stopped), with [loopGap] of quiet between
  // rounds.
  int? loopFrom, loopTo;
  int loopTimes = 0;
  int loopRound = 1;
  Duration loopGap = Duration.zero;
  bool _loopBusy = false;
  Timer? _gapTimer;
  bool get looping => loopFrom != null;

  // A playlist being played: the item now playing, and where it ends.
  Playlist? run;
  int runIndex = 0;
  PlaylistItem? get runItem => run == null || runIndex >= run!.items.length ? null : run!.items[runIndex];

  /// Which time through its repeats the item playing is on, from 1.
  int runRound = 1;

  // The items played to the end in this round of the list, and the place
  // each one has in a shuffled round. Kept by identity, so an item moved
  // or another one removed does not change what is left.
  final Set<PlaylistItem> _runDone = Set.identity();
  final Map<PlaylistItem, double> _shuffleKey = Map.identity();

  /// Where shuffled rounds get their order.
  @visibleForTesting
  math.Random random = math.Random();

  double _keyOf(PlaylistItem it) => _shuffleKey.putIfAbsent(it, random.nextDouble);

  /// The index of the item that plays after the one playing in this round,
  /// or null when the round ends with it. Shuffled, it is the next of the
  /// round's random order among the items not played yet.
  int? _nextIndex(Playlist p) {
    if (!p.shuffle) return runIndex + 1 < p.items.length ? runIndex + 1 : null;
    final now = runItem;
    int? best;
    for (var i = 0; i < p.items.length; i++) {
      final it = p.items[i];
      if (identical(it, now) || _runDone.contains(it)) continue;
      if (best == null || _keyOf(it) < _keyOf(p.items[best])) best = i;
    }
    return best;
  }

  /// What plays after the item playing (its own repeats aside): null at the
  /// end of the list, and when a shuffled list starts a new order.
  PlaylistItem? get runNext {
    final p = run;
    if (p == null || runItem == null) return null;
    final i = _nextIndex(p);
    if (i != null) return p.items[i];
    return p.repeat && !p.shuffle ? p.items.first : null;
  }

  /// How far into the list the round is: 1 for its first item. Shuffled,
  /// this counts the items played, not the place in the list.
  int get runStep {
    final p = run;
    if (p == null) return 0;
    if (!p.shuffle) return runIndex + 1;
    return p.items.where(_runDone.contains).where((it) => !identical(it, runItem)).length + 1;
  }

  int _reps = 0;
  int _recoveries = 0;
  bool _resumeWhenOnline = false;
  bool _repeatSeek = false;
  // Where a newly loaded full-surah file should start; positions before it
  // still come from the previous file and are ignored until it is reached.
  int? _expectFromMs;
  DateTime _expectSince = DateTime(0);

  bool _stale(int ms) {
    final expect = _expectFromMs;
    if (expect == null) return false;
    if (DateTime.now().difference(_expectSince) > const Duration(seconds: 8)) {
      _expectFromMs = null;
      return false;
    }
    return ms < expect - 1500;
  }

  void _expect(int ms) {
    _expectFromMs = ms > 3000 ? ms : null;
    _expectSince = DateTime.now();
  }
  int _pendingPosMs = 0;
  bool _userNav = false;

  // Each load gets a number; a load that a newer one overtook drops its result
  // and its errors, so a stale "may not have this surah" never covers a surah
  // that is playing.
  int _loadGen = 0;

  // Offline, a surah saved with another reciter plays with that reciter, for
  // this play only; the chosen reciter in Settings stays as it was.
  Reciter? _override;
  int? _lastIndex;
  DateTime? sleepAt;
  bool sleepEndOfSurah = false;
  Timer? _sleepTimer;
  int _sinceSave = 0;

  /// How long each ayah lasts in surah time, in ms, for the player's ayah
  /// strip. An ayah whose length is not known yet gets the average.
  List<int> get ayahSpans {
    final n = repo.surahs.isEmpty ? verses.length : info.ayahs;
    if (n <= 0) return const [];
    final out = List<int>.filled(n, 0);
    final t = timing;
    if (singleFile && t != null && t.ayahs.isNotEmpty) {
      for (var i = 0; i < n && i < t.ayahs.length; i++) {
        out[i] = t.ayahs[i].to - t.ayahs[i].from;
      }
    } else {
      for (var i = 0; i < items.length && i + 1 < _startMs.length; i++) {
        final a = items[i].ayah;
        if (a >= 1 && a <= n) out[a - 1] += _startMs[i + 1] - _startMs[i];
      }
    }
    final known = out.where((ms) => ms > 0).toList();
    final avg = known.isEmpty ? 1 : known.reduce((a, b) => a + b) ~/ known.length;
    return [for (final ms in out) ms > 0 ? ms : avg];
  }

  double get surahFraction {
    final t = surahLength.value.inMilliseconds;
    return t > 0 ? (surahPosition.value.inMilliseconds / t).clamp(0.0, 1.0) : 0;
  }

  bool get playing => player.playing && player.processingState != ProcessingState.completed;
  bool get wordExact => (timing?.hasWords ?? false) && mode != ListenMode.translation;

  /// How the surah playing is followed, for the player: as the catalog has
  /// it for this surah, and by its timings while the recording played in
  /// place of our own timings does ([Reciter.fallbackIn]).
  String get syncLabel {
    final t = timing, r = reciter;
    if (t == null || loading || t.recording == null || t.recording == r.recordingName(surah)) return r.syncLabelIn(surah);
    return t.hasWords ? 'Word sync' : 'Ayah sync';
  }
  SurahInfo get info => repo.surah(surah);
  VerseText? get verse => ayah - 1 < verses.length ? verses[ayah - 1] : null;
  Reciter get reciter => _override ?? settings.reciter;
  /// Whether a chosen ayah can be played and followed. False for reciters
  /// whose surahs are single files without ayah timings, in Arabic mode.
  @override
  bool get ayahWise => ayahWiseWith(reciter);
  bool ayahWiseWith(Reciter r) => settings.listenMode == ListenMode.translation || r.hasAyahSync;

  /// Without ayah timings, where the recording is in the surah is estimated
  /// from the length of each ayah: close, not exact.
  bool get estimated => !ayahWise && singleFile && (timing?.ayahs.isNotEmpty ?? false);

  /// Jumps to about where ayah [a] starts in a recording without timings.
  Future<void> seekToAboutAyah(int a) async {
    if (!estimated || a < 1 || a > info.ayahs) return;
    _userNav = true;
    _expect(_fromMs(a));
    await player.seek(Duration(milliseconds: _fromMs(a)));
    _setAyah(a, Phase.arabic);
    _userNav = false;
    word.value = -1;
    if (!player.playing) unawaited(player.play().catchError((Object e) => debugPrint('Play: $e')));
    saveSession();
  }
  static String noAyahReason(Reciter r) =>
      '${r.name} is recorded as one file per surah, without ayah timings, so a chosen ayah cannot be played. '
      'Pick a reciter marked Ayah sync or Word sync for that.';
  /// Said once per reciter in a session, not on every tap.
  void _noAyah() {
    if (_toldNoAyah.add(reciter.id)) notice.value = noAyahReason(reciter);
  }

  final Set<String> _toldNoAyah = {};

  /// The surah that plays when [surah] ends: the next one this reciter (or a
  /// voice of a recording by two) recorded, in Translation mode the next one
  /// the translation voice recorded.
  int? get nextSurah {
    final r = settings.reciter;
    final translation = mode == ListenMode.translation;
    for (var m = surah + 1; m <= 114; m++) {
      if (translation ? settings.translationVoice.has(m) : r.has(m) || standInFor(r, m) != null) return m;
    }
    return null;
  }

  Reciter get leadVoice => mode == ListenMode.translation ? settings.translationVoice : reciter;

  /// What is heard: the chosen listen mode, except that Arabic + translation
  /// plays the recording alone when it already reads the meaning after the
  /// Arabic (Sudais & Shuraim's Urdu, the Hausa set: the meaning would be
  /// heard twice), when it has no ayah timings to pair the meaning with, or
  /// when the translation voice has no recording of this surah.
  ListenMode get mode =>
      settings.listenMode == ListenMode.arabicTranslation && !_pairs(reciter, surah) ? ListenMode.arabic : settings.listenMode;

  /// Whether the translation voice can follow each ayah of [r] in surah [n].
  bool _pairs(Reciter r, int n) => r.hasAyahSync && r.alsoReads == null && _voiceHas(n);

  /// Whether the translation voice recorded surah [n]: by its list of surahs,
  /// and for a voice without one, by the files a load found (none: missing).
  bool _voiceHas(int n) => settings.translationVoice.has(n) && !_voiceLacks.contains('${settings.translationVoiceId}|$n');

  /// Voice and surah pairs whose ayah files came back empty.
  final Set<String> _voiceLacks = {};

  /// Voice and surah pairs already told that the Arabic plays alone.
  final Set<String> _toldNoVoice = {};

  /// Reciters already told that the meaning is not read after each ayah.
  final Set<String> _toldNoPairing = {};

  // ---------------------------------------------------------------- session

  Future<Session?> restore() async {
    final p = settings.prefs;
    final s = p.getInt('session_surah');
    if (s == null) return null;
    surah = s;
    ayah = p.getInt('session_ayah') ?? 1;
    _pendingPosMs = p.getInt('session_pos') ?? 0;
    hasSession = true;
    // The text comes from the cache or the network after the first frame; the
    // app does not wait for it to open.
    final s0 = surah;
    unawaited(repo.words(s0).then((v) {
      if (surah == s0 && verses.isEmpty) {
        verses = v;
        notifyListeners();
      }
    }).catchError((Object e) => debugPrint('Session text: $e')));
    return Session(surah, ayah, _pendingPosMs);
  }

  /// Saves the place that is loaded; nothing while a surah loads, after one
  /// failed to, or before anything has loaded (a restored place stays).
  void saveSession() {
    if (loading || _loadedKey == null) return;
    final p = settings.prefs;
    p.setInt('session_surah', surah);
    p.setInt('session_ayah', ayah);
    p.setInt('session_pos', ayahPosition.value.inMilliseconds);
  }

  // ---------------------------------------------------------------- loading

  String _key() => '$surah|${settings.reciterId}|${_override?.id}|${settings.translationVoiceId}|${settings.listenMode.name}';

  /// Loads [n] and starts at [startAyah]. Keeps the current position when
  /// only a setting changed.
  /// [as]: who recites, for this play only (an ayah asked for from a
  /// reciter without ayah timings).
  Future<void> play(int n, {int startAyah = 1, bool autoplay = true, int offsetMs = 0, Reciter? as}) async {
    final gen = ++_loadGen;
    if (n != surah) clearLoop(notify: false);
    // Choosing another surah leaves the playlist.
    if (runItem != null && n != runItem!.surah) run = null;
    _override = as;
    if (as == null) {
      _useDownloadedReciter(n);
      _useStandIn(n);
    }
    // Another surah's words never stand in for this one's while it loads.
    if (n != surah) verses = const [];
    surah = n;
    startAyah = startAyah.clamp(1, repo.surahs.isEmpty ? 1 << 20 : info.ayahs);
    ayah = startAyah;
    hasSession = true;
    error = null;
    loading = true;
    _reps = 0;
    _userNav = false;
    word.value = -1;
    // Not the place in what played before, should the session be saved.
    ayahPosition.value = Duration(milliseconds: offsetMs);
    notifyListeners();
    try {
      if (settings.listenMode == ListenMode.arabicTranslation && !reciter.hasAyahSync && reciter.alsoReads == null && _toldNoPairing.add(reciter.id)) {
        notice.value = '${reciter.name} has no ayah timings, so the meaning is not read after each ayah: the Arabic plays on its own.';
      }
      // The text and the audio load together; the audio does not wait for
      // every page of words.
      final wordsF = repo.words(n);
      await Future.wait([wordsF.then((v) => gen == _loadGen ? verses = v : v), _buildNewest(startAyah, offsetMs, wordsF, gen)]);
      if (gen != _loadGen) return; // a newer load took over
      _loadedKey = _key();
      _pendingPosMs = 0;
      loading = false;
      notifyListeners();
      saveSession();
      // play() completes only when playback pauses, so it is not awaited.
      if (autoplay) unawaited(player.play().catchError((Object e) => debugPrint('Play: $e')));
    } catch (e) {
      // An interrupted load of the newest surah is not dropped: it was tried
      // once more and failed again, so it is reported like any failure.
      if (gen != _loadGen || e is _Superseded) return;
      loading = false;
      _pendingPosMs = offsetMs; // a retry starts where this one meant to
      error = loadError(e, leadVoice); // in Translation mode, the voice
      // What was playing before is not this surah: it stops, so the screen
      // and the sound never disagree.
      _loadedKey = null;
      unawaited(player.stop().catchError((Object e) => debugPrint('Stop: $e')));
      notifyListeners();
    }
  }

  /// [_build], once more after a stop when just_audio interrupted the load
  /// though no newer one took over (two loads while the player first
  /// starts). Dropped, it left the surah, and every one picked after it,
  /// loading for good.
  Future<void> _buildNewest(int startAyah, int offsetMs, Future<List<VerseText>> wordsF, int gen) async {
    try {
      await _build(startAyah, offsetMs, wordsF, gen);
    } on PlayerInterruptedException {
      if (gen != _loadGen) rethrow;
      await player.stop();
      if (gen != _loadGen) throw const _Superseded();
      await _build(startAyah, offsetMs, wordsF, gen);
    }
  }

  /// What to tell the user when a load failed.
  static String loadError(Object e, Reciter r) {
    if (e is StateError && e.message == 'pairing') {
      return 'Arabic + translation plays each ayah with its meaning, so it needs ayah timings. ${r.name} has none: choose Arabic or Translation only, or another reciter.';
    }
    if (e is NetworkException && e.offline) return 'You are offline and this surah is not downloaded yet.';
    if (e is NetworkException && !e.missing) {
      return 'The recitation server did not answer${e.status != null ? ' (${e.status})' : ''}. Try again in a moment.';
    }
    if (e is StateError && e.message == 'no ayah audio') {
      return '${r.name} has no recording of this surah. Try another ${r.isTranslationVoice ? 'voice' : 'reciter'}.';
    }
    if (e is PlayerException) return 'The recording could not be played (${e.message ?? 'error ${e.code}'}). Try again, or try another reciter.';
    return 'Could not load this recitation. Try again, or try another reciter.';
  }

  Future<void> _build(int startAyah, int offsetMs, Future<List<VerseText>> wordsF, int loadGen) async {
    final gen = ++_buildGen;
    final r = reciter;
    final voice = settings.translationVoice;
    final n = surah;
    void check() {
      if (loadGen != _loadGen) throw const _Superseded();
    }

    // A voice without a list of its surahs lacks this one when it has no
    // files of it: known before the plan is made, so the Arabic plays alone
    // (as one file where there is one) rather than unpaired clips.
    final pairing = settings.listenMode == ListenMode.arabicTranslation && r.hasAyahSync && r.alsoReads == null;
    if (pairing && voice.surahs == null && voice.ayahEdition != null) {
      final urls = await repo.ayahAudio(voice.ayahEdition!, n);
      check();
      if (urls.isEmpty) _voiceLacks.add('${voice.id}|$n');
    }
    if (pairing && !_voiceHas(n) && _toldNoVoice.add('${voice.id}|$n')) {
      notice.value = '${voice.name} has no recording of ${repo.surahs.isEmpty ? 'this surah' : repo.surah(n).nameEn}: the Arabic plays alone.';
    }
    final mode = this.mode;

    // Kept local until this load is known to be the newest: a load that a
    // newer one overtook never leaves its timings under the surah playing.
    var t = mode == ListenMode.translation ? null : await repo.timing(r, n);
    check();
    timing = t;
    // The index of the plan being replaced means nothing in the new one.
    _lastIndex = null;
    final count = info.ayahs;

    // The file of the recording these timings belong to, never another one's.
    final recording = t?.recording;
    UriAudioSource chapterSource(String url) {
      final local = downloads.chapterFile(r.id, n, recording: recording) ?? downloads.cachedStream(r.id, n, recording: recording);
      if (local != null) return AudioSource.file(local);
      // Streamed: on Wi-Fi a copy is saved in the background for next time,
      // unless "Auto-save what you play" is off.
      if (settings.keepPlays && NetworkStatus.instance.unmetered) unawaited(downloads.cacheStream(r.id, n, url, recording: recording));
      return AudioSource.uri(Uri.parse(url));
    }

    // A recording without published timings: its length comes from the main
    // player once the file is loaded (no second player), and the ayah
    // boundaries are estimated from it.
    var preloaded = false;
    if (t != null && t.ayahs.isEmpty) {
      final key = 'len_${r.id}_$n';
      var ms = (await repo.store.read(key))?.data as int?;
      check(); // an overtaken load must not put its file in the player
      if (ms == null || ms <= 0) {
        final d = await player.setAudioSource(chapterSource(t.audioUrl));
        check();
        preloaded = true;
        ms = d?.inMilliseconds;
        if (ms != null && ms > 0) await repo.store.write(key, ms);
      }
      final text = await wordsF;
      check();
      timing = t = _guessed = _estimateTiming(t, ms ?? 60000, text, n);
    }

    Future<List<UriAudioSource>> ayahSources(Reciter who) async {
      final ed = who.ayahEdition;
      if (ed == null || !who.has(n)) throw StateError('no ayah audio');
      final urls = await repo.ayahAudio(ed, n);
      return [
        for (var i = 0; i < urls.length; i++)
          () {
            final local = downloads.ayahFile(ed, n, i + 1);
            return local != null ? AudioSource.file(local) : AudioSource.uri(Uri.parse(urls[i]));
          }(),
      ];
    }

    if (mode == ListenMode.arabic && t != null) {
      singleFile = true;
      items = const [];
      // The surah from its start keeps the opening (isti'adha, basmala)
      // before the first ayah, as a shared clip of the whole surah does.
      final start = startAyah <= 1 && offsetMs == 0 ? 0 : _fromMs(startAyah) + offsetMs;
      _expect(start);
      if (preloaded) {
        if (start > 0) await player.seek(Duration(milliseconds: start));
      } else {
        await player.setAudioSource(chapterSource(t.audioUrl), initialPosition: Duration(milliseconds: start));
      }
      check();
      surahLength.value = player.duration ?? Duration(milliseconds: t.ayahs.last.to);
      surahPosition.value = Duration(milliseconds: start);
    } else {
      singleFile = false;
      final sources = <AudioSource>[];
      final plan = <PlanItem>[];
      final ar = mode == ListenMode.translation || t != null ? null : await ayahSources(r);
      final tr = mode == ListenMode.arabic ? null : await ayahSources(voice);
      check();
      // One child for every clip: a downloaded or cached file when there is
      // one, so clips are cut from it rather than from the remote file.
      final chapter = t == null ? null : chapterSource(t.audioUrl);
      for (var a = 1; a <= count; a++) {
        if (mode != ListenMode.translation) {
          if (t != null) {
            // A timing list shorter than the surah leaves the missing ayahs out.
            final at = a - 1 < t.ayahs.length ? t.ayahs[a - 1] : null;
            if (at != null && at.to > at.from) {
              sources.add(ClippingAudioSource(
                child: chapter!,
                start: Duration(milliseconds: at.from),
                end: Duration(milliseconds: at.to),
              ));
              plan.add(PlanItem(a, Phase.arabic));
            }
          } else if (a - 1 < ar!.length) {
            sources.add(ar[a - 1]);
            plan.add(PlanItem(a, Phase.arabic));
          }
        }
        if (tr != null && a - 1 < tr.length) {
          sources.add(tr[a - 1]);
          plan.add(PlanItem(a, Phase.translation));
        }
      }
      if (plan.isEmpty) throw StateError('no ayah audio');
      items = plan;
      _itemMs = [
        for (final p in plan)
          p.phase == Phase.arabic && t != null ? t.ayahs[p.ayah - 1].to - t.ayahs[p.ayah - 1].from : null,
      ];
      _letters = const [];
      _recomputeClock();
      unawaited(_lettersOf(wordsF).then((l) {
        if (gen != _buildGen) return;
        _letters = l;
        _recomputeClock();
      }));
      unawaited(_measureItems(gen, n, mode == ListenMode.translation || t != null ? null : r, mode == ListenMode.arabic ? null : voice));
      final idx = plan.indexWhere((p) => p.ayah >= startAyah);
      await player.setAudioSources(sources,
          initialIndex: idx < 0 ? 0 : idx, initialPosition: Duration(milliseconds: offsetMs));
      check();
      final at = idx < 0 ? 0 : idx;
      if (at + 1 < _startMs.length) surahPosition.value = Duration(milliseconds: _startMs[at] + offsetMs);
    }
    await player.setSpeed(settings.speed);
    _lastIndex = player.currentIndex;
    _publishMediaItem();
  }

  /// Offline, a surah saved with another reciter plays with that reciter
  /// rather than failing with the chosen one.
  void _useDownloadedReciter(int n) {
    final saved = _savedReciter(n);
    if (saved == null) return;
    _override = saved;
    if (_toldOffline.add('$n|${saved.id}')) notice.value = 'Offline: playing ${saved.name}, saved on this phone';
  }

  /// Offline, a reciter surah [n] is saved with, when the chosen one's copy
  /// is not on the phone.
  Reciter? _savedReciter(int n) {
    if (NetworkStatus.instance.online || downloads.recordFor(n, settings.reciterId) != null) return null;
    final saved = downloads.recordFor(n);
    return saved == null ? null : reciterById(saved.reciterId);
  }

  /// Who recites surah [n] when [play] is not told who: offline a reciter it
  /// is saved with, a voice of a recording by two that lacks it, else the
  /// chosen reciter. Known before the load, so a passage or a chosen ayah is
  /// started where that reciter can start it (not where the last surah's
  /// reciter could).
  Reciter _reciterFor(int n) => _savedReciter(n) ?? standInFor(settings.reciter, n) ?? settings.reciter;

  /// Surahs (with the reciter) already told about, once each.
  final Set<String> _toldOffline = {};

  /// A recording by two reciters that lacks surah [n] (Sudais & Shuraim with
  /// Urdu has 95 surahs) plays it with the first of them that recited it,
  /// saying so once for that surah.
  void _useStandIn(int n) {
    final chosen = settings.reciter;
    if (_override != null || chosen.has(n)) return;
    final stand = standInFor(chosen, n);
    if (stand == null) return;
    _override = stand;
    if (_toldStandIn.add('$n|${stand.id}')) {
      notice.value = '${chosen.name} did not record ${repo.surahs.isEmpty ? 'this surah' : repo.surah(n).nameEn}${chosen.alsoReads != null ? ' with ${chosen.alsoReads}' : ''}: ${stand.name} recites it.';
    }
  }

  final Set<String> _toldStandIn = {};

  /// Who recites a chosen ayah of surah [n] for [r], which has no ayah
  /// timings: one of its voices that has them, else the first reciter.
  static Reciter? ayahStandIn(Reciter r, int n) {
    if (r.hasAyahSync && r.has(n)) return null;
    for (final id in r.voices) {
      final v = reciterById(id);
      if (v.hasAyahSync && v.has(n)) return v;
    }
    final f = fallbackReciter();
    return f.hasAyahSync && f.id != r.id ? f : null;
  }

  /// Who recites surah [n] in place of [r] when [r] lacks it: one of its
  /// voices, or null.
  static Reciter? standInFor(Reciter r, int n) {
    if (r.has(n)) return null;
    for (final id in r.voices) {
      final v = reciterById(id);
      if (v.has(n)) return v;
    }
    return null;
  }

  /// A stream that stops (a dropped connection, a server hiccup) is reloaded
  /// at the same place, a few times, and again when the network returns.
  Future<void> _recover() async {
    final wasPlaying = player.playing || player.processingState == ProcessingState.buffering;
    if (!NetworkStatus.instance.online || _recoveries >= 3) {
      error = NetworkStatus.instance.online
          ? 'Playback stopped. Check the connection or download this surah.'
          : 'You are offline. Playback carries on when the connection is back, or download this surah.';
      _resumeWhenOnline = wasPlaying || _resumeWhenOnline;
      notifyListeners();
      return;
    }
    _recoveries++;
    final a = ayah, at = ayahPosition.value.inMilliseconds, n = surah, gen = _loadGen;
    await Future.delayed(Duration(seconds: 2 * _recoveries));
    // Something else was loaded meanwhile (another surah, a new reciter):
    // that load wins.
    if (gen != _loadGen || n != surah) return;
    _loadedKey = null;
    await play(n, startAyah: a, autoplay: wasPlaying, offsetMs: at);
  }

  void _onNetwork() {
    if (!NetworkStatus.instance.online || !_resumeWhenOnline || !hasSession || loading) return;
    _resumeWhenOnline = false;
    _recoveries = 0;
    error = null;
    _loadedKey = null;
    unawaited(play(surah, startAyah: ayah, offsetMs: ayahPosition.value.inMilliseconds));
  }

  /// For recordings without published timings: ayah boundaries estimated from
  /// the length of each ayah's text and the file's length [total].
  SurahTiming _estimateTiming(SurahTiming t, int total, List<VerseText> text, int n) {
    final letters = [for (final v in text) _letterCount(v)];
    final intro = n == 1 || n == 9 ? 1500 : (total ~/ 12).clamp(2000, 7000);
    return SurahTiming.estimated(t.audioUrl, total, letters, introMs: intro, recording: t.recording);
  }

  static final _marks = RegExp('[\u064B-\u065F\u0670\u06D6-\u06ED]');
  static int _letterCount(VerseText v) => v.of(QuranScript.simple).join().replaceAll(_marks, '').replaceAll(' ', '').length;

  /// Letters in each ayah, or nothing when the text could not be loaded.
  static Future<List<int>> _lettersOf(Future<List<VerseText>> wordsF) async {
    try {
      return [for (final v in await wordsF) _letterCount(v)];
    } catch (_) {
      return const [];
    }
  }

  /// Where ayah [a] starts in the full-surah file (clamped to the timings).
  int _fromMs(int a) {
    final t = timing?.ayahs ?? const [];
    return t.isEmpty ? 0 : t[(a - 1).clamp(0, t.length - 1)].from;
  }

  /// Rebuilds the plan after a reciter, voice or mode change, staying on the
  /// same ayah.
  Future<void> reload() async {
    if (!hasSession || _loadedKey == null || _loadedKey == _key()) return;
    final wasPlaying = playing;
    await play(surah, startAyah: ayah, autoplay: wasPlaying);
  }

  // ---------------------------------------------------------------- tracking

  void _onIndex(int? index) {
    // While a surah loads, its plan replaces the one playing: _build says
    // where the new one starts.
    if (loading || index == null || singleFile || items.isEmpty || index >= items.length) return;
    final item = items[index];
    final prev = _lastIndex;
    _lastIndex = index;
    if (prev != null && !_userNav && prev < items.length && items[prev].ayah != item.ayah && index == prev + 1) {
      if (_shouldRepeat()) {
        final first = items.indexWhere((p) => p.ayah == items[prev].ayah);
        _lastIndex = first;
        Future.delayed(const Duration(milliseconds: 40), () => player.seek(Duration.zero, index: first));
        return;
      }
      _heard(items[prev].ayah);
      if (_loopEnds(items[prev].ayah, item.ayah)) {
        _lastIndex = items.indexWhere((p) => p.ayah == loopFrom);
        unawaited(_restartLoop());
        return;
      }
      if (!looping && _runEnds(items[prev].ayah, item.ayah)) {
        unawaited(_nextInRun());
        return;
      }
    }
    _userNav = false;
    _setAyah(item.ayah, item.phase);
  }

  bool _shouldRepeat() {
    final rep = settings.repeat;
    if (rep == 0 || !ayahWise) return false;
    if (rep < 0 || _reps < rep) {
      _reps++;
      return true;
    }
    _reps = 0;
    return false;
  }

  void _setAyah(int a, Phase p) {
    final changed = a != ayah || p != phase;
    if (changed) _recoveries = 0;
    if (a != ayah) _reps = _userNav ? 0 : _reps;
    ayah = a;
    phase = p;
    if (changed) {
      _publishMediaItem();
      notifyListeners();
    }
  }

  void _onPosition(Duration pos) {
    // While a surah loads, a position is the file before's (or a file whose
    // timings are not ready): it must not move the ayah of the new one.
    if (loading) return;
    final ms = pos.inMilliseconds;
    final count = verse?.wordCount ?? 0;
    if (singleFile && timing != null && timing!.ayahs.isNotEmpty) {
      // For 8 s after a jump forward, a position before the target is the
      // old file or a seek that has not landed (the player first reports the
      // target, then the old place), so it must not move the ayah.
      if (_stale(ms)) return;
      var ai = timing!.ayahAt(ms);
      if (ai < 0) ai = 0;
      final current = ayah - 1;
      if (_loopBusy) return;
      if (_repeatSeek) {
        if (ai != current) return; // waiting for the repeat seek to land
        _repeatSeek = false;
      }
      if (ai > current && ai - current <= 3 && !_userNav && player.playing && _loopEnds(ayah, ai + 1)) {
        if (_shouldRepeat()) {
          _repeatSeek = true;
          player.seek(Duration(milliseconds: _fromMs(current + 1)));
          return;
        }
        _heard(ayah);
        unawaited(_restartLoop());
        return;
      }
      if (ai > current && ai - current <= 3 && !_userNav && player.playing && !looping && _runEnds(ayah, ai + 1)) {
        _loopBusy = true; // stop reacting until the next item loads
        _heard(ayah);
        unawaited(_nextInRun().whenComplete(() => _loopBusy = false));
        return;
      }
      // Natural move to the next ayah: repeat or count it.
      if (ai == current + 1 && !_userNav && player.playing) {
        if (_shouldRepeat()) {
          _repeatSeek = true;
          player.seek(Duration(milliseconds: _fromMs(current + 1)));
          return;
        }
        _heard(ayah);
      }
      if (ai != current) {
        _userNav = false;
        _setAyah(ai + 1, Phase.arabic);
      }
      surahPosition.value = pos;
      final d = player.duration;
      // Only the loaded file's own length; a value left from the previous
      // file would make the clock jump.
      if (d != null && d != surahLength.value && !loading && player.processingState == ProcessingState.ready && d.inMilliseconds >= ms) {
        surahLength.value = d;
      }
      final t = timing!.ayahs[ai.clamp(0, timing!.ayahs.length - 1)];
      final len = (t.to - t.from).clamp(1, 1 << 31);
      ayahPosition.value = Duration(milliseconds: (ms - t.from).clamp(0, len));
      ayahLength.value = Duration(milliseconds: len);
      ayahProgress.value = ((ms - t.from) / len).clamp(0.0, 1.0);
      word.value = player.playing || ms > t.from ? wordAt(t, ms, count) : -2;
      return;
    }
    final idx = player.currentIndex;
    if (idx == null || idx >= items.length) return;
    final item = items[idx];
    final dur = player.duration ?? Duration.zero;
    final dms = dur.inMilliseconds.clamp(1, 1 << 31);
    // The real length, once this item has loaded. While loading, the player
    // can still report the previous file's length (an hour-long surah after
    // a change of reciter), and no single ayah file runs past [maxItemMs].
    final settled = !loading && player.processingState == ProcessingState.ready;
    if (settled && idx < _itemMs.length && dur > Duration.zero && dms <= maxItemMs && (_itemMs[idx] == null || (_itemMs[idx]! - dms).abs() > 400)) {
      _itemMs[idx] = dms;
      _recomputeClock();
    }
    surahPosition.value = Duration(milliseconds: (idx + 1 < _startMs.length ? _startMs[idx] : 0) + ms);
    final frac = (ms / dms).clamp(0.0, 1.0);
    ayahPosition.value = pos;
    ayahLength.value = dur;
    final paired = mode == ListenMode.arabicTranslation;
    ayahProgress.value = !paired ? frac : item.phase == Phase.arabic ? frac * 0.6 : 0.6 + frac * 0.4;
    if (item.phase == Phase.translation) {
      word.value = count; // Arabic done, fully lit
    } else if (timing != null && item.ayah - 1 < timing!.ayahs.length) {
      final t = timing!.ayahs[item.ayah - 1];
      word.value = wordAt(t, t.from + ms, count);
    } else {
      word.value = !player.playing && ms == 0 ? -2 : (frac * count).floor().clamp(0, count);
    }
  }

  void _onState(PlayerState s) {
    // Each end is handled once. Pausing after it reports the end again (the
    // playing flag changed), and handled twice it went on to the next surah
    // after "sleep at the end of the surah", counted the ayah twice and
    // stepped a loop twice.
    final ended = s.processingState == ProcessingState.completed && _lastProcessing != ProcessingState.completed;
    _lastProcessing = s.processingState;
    // Ignore a late 'completed' from the previous file while the next loads.
    final expect = _expectFromMs;
    if (ended && !loading && !_advancing && expect != null && singleFile && _stale(player.position.inMilliseconds)) {
      // A late end of the previous file, or a jump that did not land: go to
      // where this one should start.
      unawaited(player.seek(Duration(milliseconds: expect)).then((_) => player.play()));
      return;
    }
    if (ended && !loading && !_advancing) {
      if (settings.repeat != 0 && _shouldRepeat()) {
        if (singleFile) {
          player.seek(Duration(milliseconds: _fromMs(ayah)));
        } else {
          final first = items.indexWhere((p) => p.ayah == ayah);
          player.seek(Duration.zero, index: first < 0 ? 0 : first);
        }
        player.play();
        return;
      }
      _heard(ayah);
      // What comes next: the loop's next round, the playlist's next passage
      // or the next surah. Sleep at the end of the surah wins over each: the
      // loop and the playlist make their next part ready and pause (so play
      // goes on with it), and the surah stops here.
      if (_loopEnds(ayah, info.ayahs + 1)) {
        unawaited(_restartLoop());
        return;
      }
      if (runItem != null && runItem!.surah == surah) {
        unawaited(_nextInRun());
        return;
      }
      if (sleepEndOfSurah) {
        sleepEndOfSurah = false;
        _gapTimer?.cancel();
        player.pause();
        word.value = verse?.wordCount ?? 0;
        handler.refresh();
        notifyListeners();
        return;
      }
      final next = nextSurah;
      if (settings.autoNext && next != null) {
        unawaited(play(next));
        return;
      }
      player.pause();
      word.value = verse?.wordCount ?? 0;
    }
    handler.refresh();
    notifyListeners();
  }

  /// The timing last estimated for a recording without ayah timings.
  SurahTiming? _guessed;

  /// Ayah [a] of this surah was heard to its end. In a recording without
  /// ayah timings the ayah is a guess, so the log only counts it.
  void _heard(int a) {
    final t = timing;
    final known = !singleFile || (t != null && t.ayahs.isNotEmpty && !identical(t, _guessed));
    log.addAyah(surah: known ? surah : null, ayah: known ? a : null);
  }

  void _tick() {
    if (player.playing && player.processingState == ProcessingState.ready) {
      log.add(1, reciterId: leadVoice.id, surah: surah);
      if (++_sinceSave >= 5) {
        _sinceSave = 0;
        saveSession();
      }
    }
  }

  void _publishMediaItem() {
    final s = info;
    final photo = sync.photoPath(leadVoice.id);
    final url = repo.profileOf(leadVoice)?.imageUrl;
    handler.mediaItem.add(MediaItem(
      id: '$surah:$ayah',
      title: ayahWise ? '${s.nameEn} · Ayah $ayah' : s.nameEn,
      artist: leadVoice.name,
      album: 'One Verse · ${s.meaning}',
      displaySubtitle: phase == Phase.translation ? 'Translation · ${settings.translationVoice.name}' : leadVoice.name,
      displayDescription: verse?.plain(),
      artUri: photo != null ? Uri.file(photo) : (url != null ? Uri.parse(url) : null),
      duration: surahLength.value > Duration.zero ? surahLength.value : null,
      extras: {'surah': surah, 'ayah': ayah},
    ));
  }

  // ---------------------------------------------------------------- commands

  Future<void> toggle() async {
    if (player.playing) return player.pause();
    return _start();
  }

  /// Starts playback (loading first when needed); never pauses.
  Future<void> _start() async {
    if (player.playing) return;
    if (_loadedKey != _key() || player.processingState == ProcessingState.idle) {
      // [_pendingPosMs] is the saved session's place until the first load,
      // and after a failed load the place that load meant to start at.
      return play(surah, startAyah: ayah, offsetMs: _loadedKey == null ? _pendingPosMs : ayahPosition.value.inMilliseconds);
    }
    if (player.processingState == ProcessingState.completed) ayahWise ? await seekToAyah(1) : await seekInSurah(Duration.zero);
    unawaited(player.play().catchError((Object e) => debugPrint('Play: $e')));
  }

  Future<void> seekToAyah(int a, {bool autoplay = false}) async {
    if (a < 1 || a > info.ayahs) return;
    if (!ayahWise && _loadedKey == _key()) return _noAyah();
    _userNav = true;
    _reps = 0;
    _pendingPosMs = 0;
    if (_loadedKey != _key()) {
      await play(surah, startAyah: a, autoplay: autoplay || player.playing);
      return;
    }
    // The clock is set here too: paused, the player may report no position
    // after a seek, and the times under the slider stayed at the old place.
    if (singleFile) {
      _expect(_fromMs(a));
      await player.seek(Duration(milliseconds: _fromMs(a)));
      _setAyah(a, Phase.arabic);
      surahPosition.value = Duration(milliseconds: _fromMs(a));
    } else {
      final idx = items.indexWhere((p) => p.ayah == a);
      if (idx >= 0) {
        // The index change this seek causes (if any) is the user's, not a
        // natural move: _onIndex sees it as no move at all.
        _lastIndex = idx;
        await player.seek(Duration.zero, index: idx);
        _setAyah(items[idx].ayah, items[idx].phase);
        if (idx + 1 < _startMs.length) surahPosition.value = Duration(milliseconds: _startMs[idx]);
      }
    }
    // Cleared after every seek, also one that stays on the same file
    // ("previous" more than 3 s in), so the next natural move still counts
    // repeats, the end of a memorise loop and the end of a playlist item.
    _userNav = false;
    word.value = -1;
    if (autoplay && !player.playing) unawaited(player.play().catchError((Object e) => debugPrint('Play: $e')));
    saveSession();
  }

  Future<void> playAyah(int n, int a) async {
    // Whoever will recite it: the reciter of the surah loaded, else the one
    // play() picks for [n] (not a stand-in left from the last surah).
    final here = n == surah && _loadedKey == _key();
    final wise = ayahWiseWith(here ? reciter : _reciterFor(n));
    if (!wise && a > 1) {
      // A chosen ayah (verse of the day, a bookmark): recited by one who can
      // start there, for this play only.
      final by = ayahStandIn(settings.reciter, n);
      if (by != null) {
        notice.value = '${settings.reciter.name} has no ayah timings: ${by.name} recites ${repo.surahs.isEmpty ? '' : '${repo.surah(n).nameEn} '}$n:$a.';
        return play(n, startAyah: a, as: by);
      }
    }
    if (!wise) {
      // Only the whole surah, from the start (or carry on if it is playing).
      if (a > 1) _noAyah();
      if (here) {
        if (player.playing) return;
        // A surah that has ended starts again from the top.
        if (player.processingState == ProcessingState.completed) await seekInSurah(Duration.zero);
        unawaited(player.play().catchError((Object e) => debugPrint('Play: $e')));
        return;
      }
      return play(n);
    }
    if (here) {
      await seekToAyah(a, autoplay: true);
    } else {
      await play(n, startAyah: a);
    }
  }

  /// Next ayah; 15 seconds on for reciters without ayah timings.
  Future<void> next() => ayahWise ? seekToAyah(ayah + 1, autoplay: player.playing) : seekInSurah(surahPosition.value + const Duration(seconds: 15));

  Future<void> previous() async {
    if (!ayahWise) return seekInSurah(surahPosition.value - const Duration(seconds: 15));
    if (ayahPosition.value > const Duration(seconds: 3) && player.playing) {
      return seekToAyah(ayah, autoplay: true);
    }
    return seekToAyah(ayah - 1, autoplay: player.playing);
  }

  /// Seek inside the current ayah, 0..1.
  Future<void> seekWithinAyah(double f) async {
    if (singleFile) {
      final t = timing!.ayahs[(ayah - 1).clamp(0, timing!.ayahs.length - 1)];
      await player.seek(Duration(milliseconds: (t.from + (t.to - t.from) * f).round()));
    } else {
      final d = player.duration;
      if (d != null) await player.seek(d * f);
    }
  }

  /// Seek to a point in the whole surah (the player bar and notification).
  Future<void> seekInSurah(Duration d) async {
    final ms = d.inMilliseconds.clamp(0, surahLength.value.inMilliseconds);
    _reps = 0;
    if (singleFile) {
      _expect(ms);
      await player.seek(Duration(milliseconds: ms));
      final ai = timing!.ayahAt(ms);
      if (ai >= 0) _setAyah(ai + 1, Phase.arabic);
      _userNav = false;
    } else {
      var i = 0;
      while (i + 2 < _startMs.length && _startMs[i + 1] <= ms) {
        i++;
      }
      _lastIndex = i; // a jump, not a natural move
      await player.seek(Duration(milliseconds: ms - _startMs[i]), index: i);
      if (i < items.length) _setAyah(items[i].ayah, items[i].phase);
      _userNav = false;
    }
    surahPosition.value = Duration(milliseconds: ms);
    saveSession();
  }

  /// The longest a single playlist item can be. A longer length is a stale
  /// value from another file, not this item's.
  static const maxItemMs = 15 * 60 * 1000;

  List<int> _letters = const [];

  /// Items whose length is not known yet are estimated from their ayah's
  /// length in letters, at the pace of the items already measured (each
  /// phase on its own: a translation is read at another pace).
  void _recomputeClock() {
    int weight(int i) {
      final a = i < items.length ? items[i].ayah : 0;
      return 20 + (a - 1 >= 0 && a - 1 < _letters.length ? _letters[a - 1] : 60);
    }

    final pace = <Phase, double>{};
    for (final ph in Phase.values) {
      var ms = 0, w = 0;
      for (var i = 0; i < _itemMs.length && i < items.length; i++) {
        if (items[i].phase != ph || _itemMs[i] == null) continue;
        ms += _itemMs[i]!;
        w += weight(i);
      }
      if (w > 0) pace[ph] = ms / w;
    }
    final fallback = pace.values.isEmpty ? 6000 / 80 : pace.values.reduce((a, b) => a + b) / pace.length;
    var t = 0;
    final starts = <int>[];
    for (var i = 0; i < _itemMs.length; i++) {
      starts.add(t);
      final ph = i < items.length ? items[i].phase : Phase.arabic;
      t += _itemMs[i] ?? (weight(i) * (pace[ph] ?? fallback)).round();
    }
    _startMs = [...starts, t];
    surahLength.value = Duration(milliseconds: t);
  }

  /// Fills in the lengths of ayah files that are on the phone, from their
  /// sizes, in the background. Streamed files are measured as they play
  /// (no HEAD request per ayah).
  Future<void> _measureItems(int gen, int n, Reciter? arabic, Reciter? voice) async {
    Future<List<int?>> lengths(Reciter? who) async => who?.ayahEdition == null
        ? const []
        : await downloads.ayahDurations(who!.ayahEdition!, n, localOnly: true).catchError((_) => <int?>[]);
    final ar = await lengths(arabic);
    final tr = await lengths(voice);
    if (gen != _buildGen) return; // a different surah or setting by now
    for (var i = 0; i < items.length && i < _itemMs.length; i++) {
      if (_itemMs[i] != null) continue;
      final it = items[i];
      final l = it.phase == Phase.arabic ? ar : tr;
      if (it.ayah - 1 < l.length) _itemMs[i] = l[it.ayah - 1];
    }
    _recomputeClock();
    _publishMediaItem();
    handler.refresh();
  }

  // ---------------------------------------------------------------- memorise

  /// Starts looping ayahs [from]..[to] of the current surah.
  Future<void> setLoop(int from, int to, {int times = 0, Duration gap = Duration.zero}) async {
    if (!ayahWise) return _noAyah();
    if (from > to) (from, to) = (to, from);
    loopFrom = from.clamp(1, info.ayahs);
    loopTo = to.clamp(1, info.ayahs);
    loopTimes = times;
    loopGap = gap;
    loopRound = 1;
    notifyListeners();
    await seekToAyah(loopFrom!, autoplay: true);
  }

  /// Plays [p] from item [index], with the playlist's reciter. Without an
  /// index it starts at the top, or shuffled, with an item picked at random.
  Future<void> playPlaylist(Playlist p, {int? index}) async {
    if (p.items.isEmpty) return;
    clearLoop(notify: false);
    run = p;
    _newRound();
    runIndex = p.items.length; // nothing playing yet: any item can come first
    runIndex = (index ?? (p.shuffle ? _nextIndex(p) ?? 0 : 0)).clamp(0, p.items.length - 1);
    final rid = p.reciterId;
    // A reciter hidden in the admin panel gives way to the one chosen.
    if (rid != null && rid != settings.reciterId && !reciterById(rid).hidden) settings.update((x) => x.reciterId = rid);
    final it = p.items[runIndex];
    _loadedKey = null;
    await play(it.surah, startAyah: _runStart(it));
  }

  /// Where passage [it] starts: its first ayah, or the top of the surah when
  /// whoever recites it has no ayah timings (the passage plays as the whole
  /// surah).
  int _runStart(PlaylistItem it) => ayahWiseWith(_reciterFor(it.surah)) ? it.from : 1;

  void stopPlaylist() {
    run = null;
    notifyListeners();
  }

  /// A new round of the list: nothing played yet, a new shuffled order.
  void _newRound() {
    _runDone.clear();
    _shuffleKey.clear();
    runRound = 1;
  }

  /// Whether moving from ayah [from] to [to] leaves the playlist item.
  bool _runEnds(int from, int to) {
    final it = runItem;
    // Without ayah timings a passage plays as the whole surah.
    return ayahWise && it != null && it.surah == surah && from <= it.to && to > it.to && from >= it.from;
  }

  bool _advancing = false;
  ProcessingState _lastProcessing = ProcessingState.idle;

  Future<void> _nextInRun() async {
    final p = run;
    if (p == null || _advancing) return;
    _advancing = true;
    try {
      // Asleep at the end of a passage: the next one is made ready, paused,
      // so play goes on with the list rather than past the passage.
      final asleep = sleepEndOfSurah;
      if (asleep) {
        sleepEndOfSurah = false;
        await player.pause();
      }
      await _advanceRun(p, autoplay: !asleep);
    } finally {
      _advancing = false;
    }
  }

  Future<void> _advanceRun(Playlist p, {bool autoplay = true}) async {
    final done = runItem;
    // The item once more, as many times as it is set to play.
    if (done != null && runRound < done.reps) {
      runRound++;
      _loadedKey = null;
      notifyListeners();
      await play(done.surah, startAyah: _runStart(done), autoplay: autoplay);
      return;
    }
    if (done != null) _runDone.add(done);
    runRound = 1;
    var next = _nextIndex(p);
    if (next == null && p.repeat && p.items.isNotEmpty) {
      // The list again: in its order, or in a new shuffled one that does
      // not start with the item just heard (unless it is the only one).
      _newRound();
      next = p.shuffle ? _nextIndex(p) ?? runIndex.clamp(0, p.items.length - 1) : 0;
    }
    if (next == null) {
      run = null;
      await player.pause();
      _followPlayer();
      notice.value = '${p.name} finished';
      notifyListeners();
      return;
    }
    runIndex = next;
    final it = p.items[runIndex];
    _loadedKey = null;
    await play(it.surah, startAyah: _runStart(it), autoplay: autoplay);
  }

  /// After a stop at the end of a passage (a loop or a playlist done), the
  /// ayah shown, and counted from, is the file the player goes on with.
  void _followPlayer() {
    final i = player.currentIndex;
    if (singleFile || i == null || i >= items.length) return;
    _lastIndex = i;
    _setAyah(items[i].ayah, items[i].phase);
  }

  void clearLoop({bool notify = true}) {
    _gapTimer?.cancel();
    loopFrom = loopTo = null;
    loopRound = 1;
    if (notify) notifyListeners();
  }

  /// Whether moving from ayah [from] to [to] leaves the end of the loop.
  bool _loopEnds(int from, int to) => ayahWise && looping && from <= loopTo! && to > loopTo! && from >= loopFrom!;

  Future<void> _restartLoop() async {
    if (loopTimes > 0 && loopRound >= loopTimes) {
      final rounds = loopTimes;
      clearLoop(notify: false);
      sleepEndOfSurah = false; // it stops here, asleep or not
      await player.pause();
      _followPlayer();
      notice.value = 'Memorisation loop done · $rounds rounds';
      notifyListeners();
      return;
    }
    loopRound++;
    _loopBusy = true;
    try {
      final gap = loopGap;
      // Asleep at the end of a round (the end of the surah never comes in a
      // loop inside it): the next round is made ready, paused.
      final asleep = sleepEndOfSurah;
      sleepEndOfSurah = false;
      if (gap > Duration.zero || asleep) await player.pause();
      _userNav = true;
      _reps = 0;
      if (singleFile) {
        await player.seek(Duration(milliseconds: _fromMs(loopFrom!)));
      } else {
        final idx = items.indexWhere((p) => p.ayah == loopFrom);
        _lastIndex = idx < 0 ? 0 : idx;
        await player.seek(Duration.zero, index: idx < 0 ? 0 : idx);
      }
      _setAyah(loopFrom!, Phase.arabic);
      _userNav = false;
      word.value = -1;
      notifyListeners();
      if (asleep) {
        _gapTimer?.cancel();
      } else if (gap > Duration.zero) {
        _gapTimer?.cancel();
        _gapTimer = Timer(gap, () {
          if (looping) player.play();
        });
      } else {
        unawaited(player.play()); // completes only when paused, so not awaited
      }
    } finally {
      _loopBusy = false;
    }
  }

  void setSpeed(double s) {
    settings.update((x) => x.speed = s);
    player.setSpeed(s);
    handler.refresh();
    notifyListeners();
  }

  void setRepeat(int times) {
    settings.update((x) => x.repeat = times);
    _reps = 0;
    handler.refresh();
    notifyListeners();
  }

  void cycleRepeat() {
    const steps = [0, 1, 3, -1];
    final i = steps.indexOf(settings.repeat);
    settings.update((x) => x.repeat = steps[(i + 1) % steps.length]);
    _reps = 0;
    handler.refresh();
    notifyListeners();
  }

  void setSleep({Duration? after, bool endOfSurah = false}) {
    _sleepTimer?.cancel();
    sleepEndOfSurah = endOfSurah;
    sleepAt = after == null ? null : DateTime.now().add(after);
    unawaited(player.setVolume(1));
    if (after != null) {
      // The last 12 seconds fade out, so sleep is not broken by a sudden stop.
      const fade = Duration(seconds: 12);
      final quiet = after > fade ? after - fade : Duration.zero;
      _sleepTimer = Timer(quiet, () {
        const steps = 24;
        var i = 0;
        _sleepTimer = Timer.periodic(fade ~/ steps, (t) async {
          i++;
          await player.setVolume((1 - i / steps).clamp(0.0, 1.0));
          if (i < steps) return;
          t.cancel();
          await player.pause();
          await player.setVolume(1);
          _gapTimer?.cancel(); // a memorise gap does not start it again
          sleepAt = null;
          notifyListeners();
        });
      });
    }
    notifyListeners();
  }

  void dismissError() {
    error = null;
    notifyListeners();
  }

  // PlayerCommands (notification, lock screen, headset)
  /// A "play" from a headset, car, watch or the notification only ever
  /// starts playback; it never pauses a recitation that is playing.
  @override
  Future<void> cmdPlay() => _start();
  @override
  Future<void> cmdPause() => player.pause();
  @override
  Future<void> cmdNext() => next();
  @override
  Future<void> cmdPrevious() => previous();
  @override
  Future<void> cmdStop() async {
    await player.pause();
    saveSession();
    handler.dismiss();
  }

  @override
  Future<void> cmdSeek(Duration p) => seekInSurah(p);
  @override
  Duration get positionInSurah {
    if (singleFile) return player.position;
    final i = player.currentIndex ?? 0;
    return Duration(milliseconds: (i + 1 < _startMs.length ? _startMs[i] : 0)) + player.position;
  }
  @override
  /// Repeat needs ayah timings; from the notification it does nothing without.
  Future<void> cmdToggleRepeat() async {
    if (ayahWise) cycleRepeat();
  }
  /// Shown by the notification: off for a reciter repeat does not apply to.
  @override
  int get repeatSetting => ayahWise ? settings.repeat : 0;

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _ticker.cancel();
    _sleepTimer?.cancel();
    _gapTimer?.cancel();
    NetworkStatus.instance.removeListener(_onNetwork);
    player.dispose();
    super.dispose();
  }
}

/// Thrown inside a load that a newer load overtook; it is dropped quietly.
class _Superseded implements Exception {
  const _Superseded();
}

/// Picks the reciter used for "Arabic" when the chosen one has neither timings
/// nor ayah files for a surah (never for the catalog today, kept for safety).
Reciter fallbackReciter() => reciters.first;
