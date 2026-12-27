import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/audio_handler.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/playlists.dart';
import 'package:oneverse/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A player that loads anything at once and moves only when told to.
class _FakePlayer extends AudioPlayerPlatform {
  _FakePlayer(super.id, this.audio);
  final _FakeAudio audio;
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();
  int index = 0;
  Duration pos = Duration.zero;
  ProcessingStateMessage state = ProcessingStateMessage.idle;
  final seeks = <(Duration?, int?)>[];
  int loads = 0, pauses = 0;
  /// Seeks that send no playback event, as a paused player on the phone did.
  bool quietSeeks = false;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;
  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => _data.stream;

  void emit() => _events.add(PlaybackEventMessage(
        processingState: state,
        updateTime: DateTime.now(),
        updatePosition: pos,
        bufferedPosition: pos,
        duration: const Duration(seconds: 10),
        icyMetadata: null,
        currentIndex: index,
        androidAudioSessionId: null,
      ));

  /// The current item ends and the next one starts, as in real playback.
  void advance() {
    index++;
    pos = Duration.zero;
    emit();
  }

  /// The last item (or the one file) plays to its end.
  void complete() {
    state = ProcessingStateMessage.completed;
    pos = const Duration(seconds: 10);
    emit();
  }

  /// Playback reaches [p] in the current file.
  void reach(Duration p) {
    pos = p;
    emit();
  }

  @override
  Future<LoadResponse> load(LoadRequest r) async {
    if (audio.interrupts > 0) {
      // As when two loads meet while the player first starts.
      audio.interrupts--;
      throw PlatformException(code: 'abort', message: 'Loading interrupted');
    }
    loads++;
    // just_audio puts one file in a list of one.
    final one = switch (r.audioSourceMessage) { ConcatenatingAudioSourceMessage(:final children) when children.length == 1 => children.single, final m => m };
    if (one case UriAudioSourceMessage(:final uri)) audio.uris.add(uri);
    index = r.initialIndex ?? 0;
    pos = r.initialPosition ?? Duration.zero;
    state = ProcessingStateMessage.ready;
    emit();
    return LoadResponse(duration: const Duration(seconds: 10));
  }

  @override
  Future<PlayResponse> play(PlayRequest r) async {
    _data.add(PlayerDataMessage(playing: true));
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest r) async {
    pauses++;
    _data.add(PlayerDataMessage(playing: false));
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest r) async {
    seeks.add((r.position, r.index));
    index = r.index ?? index;
    pos = r.position ?? Duration.zero;
    // A seek after the end plays again, as on a phone.
    if (state == ProcessingStateMessage.completed) state = ProcessingStateMessage.ready;
    if (!quietSeeks) emit();
    return SeekResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest r) async => SetVolumeResponse();
  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest r) async => SetSpeedResponse();
  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest r) async => SetPitchResponse();
  @override
  Future<SetSkipSilenceResponse> setSkipSilence(SetSkipSilenceRequest r) async => SetSkipSilenceResponse();
  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest r) async => SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(SetShuffleModeRequest r) async => SetShuffleModeResponse();
  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(SetShuffleOrderRequest r) async => SetShuffleOrderResponse();
  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(SetAndroidAudioAttributesRequest r) async =>
      SetAndroidAudioAttributesResponse();
  @override
  Future<SetAutomaticallyWaitsToMinimizeStallingResponse> setAutomaticallyWaitsToMinimizeStalling(
          SetAutomaticallyWaitsToMinimizeStallingRequest r) async =>
      SetAutomaticallyWaitsToMinimizeStallingResponse();
  @override
  Future<SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse> setCanUseNetworkResourcesForLiveStreamingWhilePaused(
          SetCanUseNetworkResourcesForLiveStreamingWhilePausedRequest r) async =>
      SetCanUseNetworkResourcesForLiveStreamingWhilePausedResponse();
  @override
  Future<SetPreferredPeakBitRateResponse> setPreferredPeakBitRate(SetPreferredPeakBitRateRequest r) async =>
      SetPreferredPeakBitRateResponse();
  @override
  Future<SetAllowsExternalPlaybackResponse> setAllowsExternalPlayback(SetAllowsExternalPlaybackRequest r) async =>
      SetAllowsExternalPlaybackResponse();
  @override
  Future<ConcatenatingInsertAllResponse> concatenatingInsertAll(ConcatenatingInsertAllRequest r) async => ConcatenatingInsertAllResponse();
  @override
  Future<ConcatenatingRemoveRangeResponse> concatenatingRemoveRange(ConcatenatingRemoveRangeRequest r) async =>
      ConcatenatingRemoveRangeResponse();
  @override
  Future<ConcatenatingMoveResponse> concatenatingMove(ConcatenatingMoveRequest r) async => ConcatenatingMoveResponse();
  @override
  Future<DisposeResponse> dispose(DisposeRequest r) async => DisposeResponse();
}

class _FakeAudio extends JustAudioPlatform {
  final players = <_FakePlayer>[];
  _FakePlayer get last => players.last;

  /// What each load of one file played: its address, or its path on the phone.
  final uris = <String>[];

  /// How many of the next loads just_audio reports as interrupted.
  int interrupts = 0;

  @override
  Future<AudioPlayerPlatform> init(InitRequest r) async {
    final p = _FakePlayer(r.id, this);
    players.add(p);
    return p;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest r) async => DisposePlayerResponse();
  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(DisposeAllPlayersRequest r) async => DisposeAllPlayersResponse();
}

/// A memory store whose reads can be held back.
class _Store extends MemoryCacheStore {
  final holds = <String, Completer<void>>{};

  @override
  Future<CacheEntry?> read(String key) async {
    final h = holds[key];
    if (h != null) await h.future;
    return super.read(key);
  }
}

/// Quran data without the network: every surah has its ayah files, and
/// loads can be held back or made to fail. A recording without published
/// timings is one file per surah, as in the real repository; other reciters
/// have no timings unless [timings] gives them.
class _Repo extends QuranRepository {
  _Repo() : this._(_Store());
  _Repo._(this.cache) : super(store: cache);
  final _Store cache;
  final holds = <int, Completer<void>>{};
  final timingHolds = <int, Completer<void>>{};
  final failing = <int, Object>{};
  final timings = <String, SurahTiming Function(int n)>{};
  final noFiles = <String>{}; // 'edition|surah' with no ayah files

  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async {
    final h = holds[n];
    if (h != null) await h.future;
    final f = failing[n];
    if (f != null) throw f;
    return [
      for (var a = 1; a <= surah(n).ayahs; a++)
        VerseText(a, 1, 1, {QuranScript.hafs: ['s$n', '$a'], QuranScript.simple: const ['abc', 'def']}),
    ];
  }

  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async {
    final h = timingHolds[n];
    if (h != null) await h.future;
    final given = timings[r.id];
    if (given != null) return given(n);
    final t = r.timingFor(n);
    if (t != null && t.kind == TimingKind.mp3quran && t.read == null && r.has(n)) {
      return SurahTiming(QuranRepository.mp3quranUrl(t, n), const []);
    }
    return null;
  }

  @override
  Future<List<String>> ayahAudio(String edition, int n) async =>
      noFiles.contains('$edition|$n') ? const [] : [for (var a = 1; a <= surah(n).ayahs; a++) 'https://example.invalid/$edition/$n/$a.mp3'];
}

/// A store with a folder for files, so saved copies can be found.
class _FilesStore extends MemoryCacheStore {
  _FilesStore(this.root);
  final String root;
  @override
  String? get filesRoot => root;
}

/// One file per surah with exact ayah timings: ayah a runs (a-1)*2 s to a*2 s.
SurahTiming _timed(int n) => SurahTiming('https://example.invalid/timed/$n.mp3', [
      for (var a = 0; a < 5; a++) AyahTiming(a * 2000, (a + 1) * 2000, const []),
    ]);

const _pair = 'ov.sudaisshuraimurdu';
const _sudais = 'ar.abdurrahmaansudais';
const _untimed = 'ov.badrturki'; // one file per surah, no ayah timings

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Past the engine's 40 ms wait before a repeat seek.
Future<void> _later() async {
  await Future<void>.delayed(const Duration(milliseconds: 80));
  await _settle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeAudio audio;
  late _Repo repo;
  late Settings settings;
  late Downloads downloads;
  late Playback pb;
  late ListeningLog log;
  late List<String> notices;

  setUp(() async {
    audio = _FakeAudio();
    JustAudioPlatform.instance = audio;
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    settings = Settings();
    await settings.load();
    repo = _Repo()..surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', 'Surah $i', '', 5, true)];
    downloads = Downloads(repo);
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    log = ListeningLog(store: MemoryCacheStore());
    pb = Playback(
      repo: repo,
      settings: settings,
      downloads: downloads,
      log: log,
      sync: OfflineSync(repo),
      handler: OvAudioHandler(player),
    );
    // As the shell does: each notice is shown once, then cleared.
    notices = [];
    pb.notice.addListener(() {
      final m = pb.notice.value;
      if (m == null) return;
      notices.add(m);
      pb.notice.value = null;
    });
  });

  tearDown(() {
    pb.dispose();
    NetworkStatus.instance.debugSet(NetKind.unmetered);
  });

  /// The ayah file playing ends and the next one starts.
  Future<void> next() async {
    audio.last.advance();
    await _later();
  }

  /// The surah (or its last ayah file) plays to the end.
  Future<void> end() async {
    audio.last.complete();
    await _later();
  }

  /// A one-file surah reaches [ms].
  Future<void> reach(int ms) async {
    audio.last.reach(Duration(milliseconds: ms));
    await _settle();
  }

  test('a "play" from a headset or car never pauses a recitation that is playing', () async {
    await pb.play(67);
    await _settle();
    expect(pb.player.playing, isTrue);
    await pb.cmdPlay();
    await _settle();
    expect(pb.player.playing, isTrue);
    expect(audio.last.pauses, 0);
    // The app's own button still toggles.
    await pb.toggle();
    await _settle();
    expect(pb.player.playing, isFalse);
  });

  // A guard more than a reproduction: just_audio reports the index with every
  // playback event, so the flag was cleared by the seek's own event too.
  test('"previous" within the same ayah file still lets the next ayah repeat', () async {
    settings.update((s) => s.repeat = 1);
    await pb.play(67);
    await _settle();
    expect(pb.ayah, 1);
    // More than 3 s into ayah 1: "previous" restarts the same file.
    pb.ayahPosition.value = const Duration(seconds: 5);
    await pb.previous();
    await _settle();
    // Ayah 1 ends naturally: with repeat on it must play once more.
    audio.last.advance();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await _settle();
    expect(audio.last.seeks.last.$2, 0, reason: 'seeked back to ayah 1 for the repeat');
    expect(pb.ayah, 1);
  });

  test('a load that a newer one overtook does not show its error', () async {
    repo.holds[2] = Completer<void>();
    repo.failing[2] = const NetworkException('Could not reach the server');
    final slow = pb.play(2);
    await _settle();
    await pb.play(67);
    await _settle();
    repo.holds[2]!.complete();
    await slow;
    await _settle();
    expect(pb.surah, 67);
    expect(pb.error, isNull);
    expect(pb.loading, isFalse);
  });

  test('paused, a jump to an ayah moves the clock under the slider', () async {
    await pb.play(67, autoplay: false);
    await _settle();
    expect(pb.singleFile, isFalse);
    audio.last.quietSeeks = true;
    await pb.seekToAyah(5);
    await _settle();
    expect(pb.ayah, 5);
    expect(pb.player.playing, isFalse);
    expect(pb.surahPosition.value, greaterThan(Duration.zero), reason: 'the times stayed at 0:00 on the phone');
  });

  test('the fake player moves to the next ayah', () async {
    await pb.play(67);
    await _settle();
    audio.last.advance();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await _settle();
    expect(pb.ayah, 2);
  });

  test('a server that does not answer is not reported as a missing surah', () {
    final r = settings.reciter;
    expect(Playback.loadError(const NetworkException('x', status: 503), r), contains('did not answer'));
    expect(Playback.loadError(const NetworkException('x', offline: true), r), contains('offline'));
    expect(Playback.loadError(StateError('no ayah audio'), r), contains('has no recording'));
  });

  test('offline, a saved reciter plays for this play only', () async {
    downloads.debugAddRecord(DownloadRecord(36, 'ar.husary', const ['en.sahih'], null, 1000, DateTime(2026)));
    NetworkStatus.instance.debugSet(NetKind.offline);
    await pb.play(36);
    await _settle();
    expect(pb.reciter.id, 'ar.husary');
    expect(settings.reciterId, 'ar.alafasy', reason: 'the chosen reciter is kept');
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    await pb.play(37);
    await _settle();
    expect(pb.reciter.id, 'ar.alafasy');
  });

  test('a surah that fails to load stops what was playing', () async {
    await pb.play(67);
    await _settle();
    expect(pb.player.playing, isTrue);
    repo.failing[2] = const NetworkException('Could not reach the server');
    await pb.play(2);
    await _settle();
    expect(pb.error, isNotNull);
    expect(pb.player.playing, isFalse, reason: 'Al-Mulk must not go on under Al-Baqarah');
    expect(pb.verses, isEmpty, reason: 'no words of the old surah under the new name');
  });

  test('the next surah is the next one the reciter recorded', () async {
    settings.update((s) => s.reciterId = _pair);
    pb.surah = 1;
    expect(pb.nextSurah, 2, reason: 'Sudais recites the surahs the pair did not record');
    pb.surah = 114;
    expect(pb.nextSurah, isNull);
  });

  test('a start ayah past the end of the surah is clamped', () async {
    await pb.play(67, startAyah: 99);
    await _settle();
    expect(pb.error, isNull);
    expect(pb.ayah, 5);
  });

  // ------------------------------------------------------------ auto-next

  group('auto-next', () {
    test('the end of a surah plays the next one from its first ayah', () async {
      await pb.play(67, startAyah: 5);
      await _settle();
      await end();
      expect((pb.surah, pb.ayah), (68, 1));
      expect(pb.error, isNull);
      expect(pb.player.playing, isTrue);
    });

    test('after a surah Sudais & Shuraim recorded, the next one plays with Sudais, who recorded it', () async {
      settings.update((s) => s.reciterId = _pair);
      await pb.play(1);
      await _settle();
      expect(pb.reciter.id, _pair);
      await end();
      expect((pb.surah, pb.reciter.id), (2, _sudais));
      expect(pb.error, isNull);
      expect(pb.player.playing, isTrue);
    });

    test('with auto-next off the surah ends paused', () async {
      settings.update((s) => s.autoNext = false);
      await pb.play(67);
      await _settle();
      await end();
      expect(pb.surah, 67);
      expect(pb.player.playing, isFalse);
      expect(audio.last.loads, 1, reason: 'nothing else was loaded');
    });

    test('the end of a surah is handled once: its last ayah counts once', () async {
      settings.update((s) => s.autoNext = false);
      await pb.play(67, startAyah: 5);
      await _settle();
      await end();
      expect(log.days.values.fold<int>(0, (t, d) => t + d.ayahs), 1);
      expect(pb.player.playing, isFalse);
    });

    test('the log learns which ayahs were heard, but not from a recording without ayah timings', () async {
      settings.update((s) => s.autoNext = false);
      await pb.play(113); // Al-Falaq: 5 ayahs, as every surah here
      await _settle();
      for (var a = 1; a < 5; a++) {
        await next();
      }
      await end();
      expect(log.days.values.single.heard, {'113': {1, 2, 3, 4, 5}});
      expect(log.surahsHeard, 1);

      settings.update((s) => s.reciterId = _untimed);
      await pb.play(67);
      await _settle();
      expect((pb.singleFile, pb.ayahWise), (true, false));
      await end();
      expect(log.totalAyahs, 6, reason: 'the end of the recording still counts');
      expect(log.days.values.single.heard.keys, ['113'], reason: 'nothing says which ayah of 67 played');
    });

    test('after An-Nas nothing more plays', () async {
      await pb.play(114);
      await _settle();
      await end();
      expect(pb.surah, 114);
      expect(pb.player.playing, isFalse);
      expect(audio.last.loads, 1);
    });
  });

  // ------------------------------------------------------------ sleep

  group('sleep at the end of the surah', () {
    test('pauses where the next surah would start, and is cleared', () async {
      await pb.play(67);
      await _settle();
      pb.setSleep(endOfSurah: true);
      await end();
      expect(pb.surah, 67);
      expect(pb.player.playing, isFalse);
      expect(pb.sleepEndOfSurah, isFalse);
      // Cleared: the next surah's end goes on again.
      await pb.play(68);
      await _settle();
      await end();
      expect(pb.surah, 69);
      expect(pb.player.playing, isTrue);
    });

    test('in a playlist, pauses at the end of the passage; play goes on with the next one', () async {
      await pb.playPlaylist(Playlist(id: 'p', name: 'Night', items: const [PlaylistItem(67, 2, 3), PlaylistItem(68, 1, 5)]));
      await _settle();
      pb.setSleep(endOfSurah: true);
      await next(); // 67:3
      await next(); // 67:4 is past the passage
      expect(pb.player.playing, isFalse);
      expect(pb.sleepEndOfSurah, isFalse);
      expect(pb.run, isNotNull);
      // Waking up: the list carries on with its next passage, not with 67:4.
      await pb.cmdPlay();
      await _settle();
      expect((pb.surah, pb.ayah, pb.runIndex), (68, 1, 1));
      expect(pb.player.playing, isTrue);
    });

    test('in a playlist, a passage to the end of the surah sleeps there too', () async {
      await pb.playPlaylist(Playlist(id: 'p', name: 'Night', items: const [PlaylistItem(67, 1, 5), PlaylistItem(68, 2, 5)]));
      await _settle();
      pb.setSleep(endOfSurah: true);
      await end();
      expect(pb.player.playing, isFalse);
      expect(pb.sleepEndOfSurah, isFalse);
      await pb.cmdPlay();
      await _settle();
      expect((pb.surah, pb.ayah, pb.runIndex), (68, 2, 1), reason: 'not Al-Mulk again from its first ayah');
      expect(pb.player.playing, isTrue);
    });

    test('in a memorise loop, pauses at the end of the round, ready for the next', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(2, 3, gap: const Duration(milliseconds: 100));
      await _settle();
      pb.setSleep(endOfSurah: true);
      await next(); // 67:3
      await next(); // 67:4: the round is over
      await Future<void>.delayed(const Duration(milliseconds: 250)); // past the gap
      await _settle();
      expect(pb.player.playing, isFalse, reason: 'the gap does not start the next round');
      expect(pb.sleepEndOfSurah, isFalse);
      expect(pb.looping, isTrue);
      expect((pb.ayah, pb.loopRound), (2, 2));
      expect(audio.last.seeks.last.$2, 1, reason: 'back at the start of the loop');
      await pb.cmdPlay();
      await _settle();
      expect(pb.player.playing, isTrue);
      expect(pb.ayah, 2);
    });

    test('a loop to the last ayah sleeps at the end of the surah, ready for its next round', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(4, 5);
      await _settle();
      pb.setSleep(endOfSurah: true);
      await next(); // 67:5
      await end();
      expect(pb.player.playing, isFalse);
      expect(pb.sleepEndOfSurah, isFalse);
      expect((pb.surah, pb.ayah), (67, 4));
      expect(pb.looping, isTrue);
    });
  });

  // ------------------------------------------------------------ memorise

  group('memorise loop', () {
    test('starts again after its last ayah, counts rounds and is done after the last', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(2, 3, times: 2);
      await _settle();
      expect((pb.ayah, pb.loopRound), (2, 1));
      await next(); // 67:3
      await next(); // 67:4: round 1 is over
      expect((pb.ayah, pb.loopRound), (2, 2));
      expect(audio.last.seeks.last.$2, 1);
      expect(pb.player.playing, isTrue);
      await next(); // 67:3
      await next(); // 67:4: round 2 is over, and so is the loop
      expect(pb.looping, isFalse);
      expect(pb.player.playing, isFalse);
      expect(notices.last, 'Memorisation loop done · 2 rounds');
      expect(pb.ayah, 4, reason: 'the ayah shown is the one play goes on with');
    });

    test('a loop to the last ayah starts again at the end of the surah', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(4, 5);
      await _settle();
      await next(); // 67:5
      await end();
      expect(pb.surah, 67, reason: 'the loop wins over the next surah');
      expect((pb.ayah, pb.loopRound), (4, 2));
      expect(audio.last.seeks.last.$2, 3);
      expect(pb.player.playing, isTrue);
    });

    test('a loop to the last ayah with a gap counts one round for each end', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(4, 5, gap: const Duration(milliseconds: 100));
      await _settle();
      await next(); // 67:5
      await end(); // round 1 is over: the gap
      expect((pb.ayah, pb.loopRound), (4, 2));
      expect(pb.player.playing, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _settle();
      expect(pb.loopRound, 2);
      expect(pb.player.playing, isTrue);
    });

    test('in one file with ayah timings, the loop seeks back to its first ayah', () async {
      repo.timings['ar.alafasy'] = _timed;
      await pb.play(67);
      await _settle();
      expect(pb.singleFile, isTrue);
      await pb.setLoop(2, 3, times: 3);
      await _settle();
      await reach(4100); // 67:3
      expect(pb.ayah, 3);
      await reach(6100); // 67:4: round 1 is over
      expect((pb.ayah, pb.loopRound), (2, 2));
      expect(audio.last.seeks.last.$1, const Duration(milliseconds: 2000));
    });

    test('the gap between rounds is quiet, then the next round plays', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(2, 3, gap: const Duration(milliseconds: 150));
      await _settle();
      await next();
      await next(); // round 1 is over: the gap
      expect(pb.player.playing, isFalse);
      expect(pb.ayah, 2);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _settle();
      expect(pb.player.playing, isTrue);
    });

    test('stopping the loop in the gap cancels the next round', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(2, 3, gap: const Duration(milliseconds: 150));
      await _settle();
      await next();
      await next(); // the gap
      expect(pb.player.playing, isFalse);
      pb.clearLoop();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _settle();
      expect(pb.player.playing, isFalse, reason: 'no round after the loop was stopped');
    });

    test('a loop to the last ayah, once done, does not go on to the next surah', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(5, 5, times: 2);
      await _settle();
      await end(); // round 1
      expect((pb.ayah, pb.loopRound), (5, 2));
      await end(); // round 2: done
      expect(pb.looping, isFalse);
      expect(notices.last, 'Memorisation loop done · 2 rounds');
      expect(pb.surah, 67);
      expect(pb.player.playing, isFalse);
    });

    // Real time: the sleep timer fades out over 12 s.
    test('a sleep timer that runs out in the gap is not undone by it', () async {
      await pb.play(67);
      await _settle();
      await pb.setLoop(2, 3, gap: const Duration(seconds: 13));
      await _settle();
      await next();
      await next(); // round 1 is over: a 13 s gap
      expect(pb.player.playing, isFalse);
      pb.setSleep(after: Duration.zero); // 12 s of fading, inside the gap
      await Future<void>.delayed(const Duration(milliseconds: 12500));
      await _settle();
      expect(pb.sleepAt, isNull, reason: 'the timer ran out');
      await Future<void>.delayed(const Duration(seconds: 1)); // past the gap
      await _settle();
      expect(pb.player.playing, isFalse, reason: 'the gap does not start a round after sleep');
    }, timeout: const Timeout(Duration(seconds: 40)));
  });

  // ------------------------------------------------------------ playlists

  group('playlist', () {
    test('plays each passage from its first ayah, in order, and says when the list is done', () async {
      await pb.playPlaylist(Playlist(
          id: 'p', name: 'Evening', items: const [PlaylistItem(67, 2, 3), PlaylistItem(68, 4, 5), PlaylistItem(69, 1, 5)]));
      await _settle();
      expect((pb.surah, pb.ayah, pb.runIndex), (67, 2, 0));
      await next(); // 67:3
      await next(); // 67:4 is past the passage
      expect((pb.surah, pb.ayah, pb.runIndex), (68, 4, 1));
      await next(); // 68:5
      await end();
      expect((pb.surah, pb.ayah, pb.runIndex), (69, 1, 2));
      await end();
      expect(pb.run, isNull);
      expect(pb.player.playing, isFalse);
      expect(notices.last, 'Evening finished');
      expect(pb.surah, 69, reason: 'the end of the list is not followed by the next surah');
    });

    test('repeat starts the list again after its last passage', () async {
      await pb.playPlaylist(Playlist(id: 'p', name: 'Daily', repeat: true, items: const [PlaylistItem(67, 1, 5), PlaylistItem(68, 3, 5)]));
      await _settle();
      await end();
      expect((pb.surah, pb.ayah, pb.runIndex), (68, 3, 1));
      await end();
      expect((pb.surah, pb.ayah, pb.runIndex), (67, 1, 0));
      expect(pb.run, isNotNull);
      expect(pb.player.playing, isTrue);
      expect(notices, isEmpty);
    });

    test('a passage that starts one file after where the last one stopped plays from its first ayah', () async {
      settings.update((s) => s.repeat = 1);
      await pb.playPlaylist(Playlist(id: 'p', name: 'Short', items: const [PlaylistItem(67, 1, 1), PlaylistItem(68, 3, 5)]));
      await _settle();
      await next(); // 67:1 ends: once more
      await next(); // 67:1 ends again: the passage is over
      await _later();
      expect((pb.surah, pb.ayah, pb.runIndex), (68, 3, 1));
      expect(audio.last.index, 2, reason: '68:3, not 68:2 "repeated"');
    });

    test('Al-Baqarah 285-286 by Sudais & Shuraim starts at 285, first in the list or after Al-Fatiha', () async {
      repo.surahs[1] = SurahInfo(2, '', 'Al-Baqarah', '', 286, true);
      settings.update((s) => s.reciterId = _pair);
      await pb.playPlaylist(Playlist(id: 'k', name: 'End of Al-Baqarah', items: const [PlaylistItem(2, 285, 286)]));
      await _settle();
      expect((pb.reciter.id, pb.surah, pb.ayah), (_sudais, 2, 285));
      expect(audio.last.index, 284);
      await pb.playPlaylist(Playlist(id: 'p', name: 'Protection', items: const [PlaylistItem(1, 1, 7), PlaylistItem(2, 285, 286)]));
      await _settle();
      expect((pb.reciter.id, pb.surah), (_pair, 1));
      await end(); // Al-Fatiha, by the pair
      expect((pb.reciter.id, pb.surah, pb.ayah), (_sudais, 2, 285));
      expect(audio.last.index, 284);
    });

    test('with Sudais & Shuraim, each passage starts where whoever recites it can', () async {
      settings.update((s) => s.reciterId = _pair);
      await pb.playPlaylist(Playlist(
          id: 'p', name: 'Mixed', items: const [PlaylistItem(2, 3, 4), PlaylistItem(67, 2, 3), PlaylistItem(3, 2, 5)]));
      await _settle();
      // Sudais recites Al-Baqarah, with ayah timings: its passage plays.
      expect((pb.reciter.id, pb.surah, pb.ayah), (_sudais, 2, 3));
      await next(); // 2:4
      await next(); // 2:5 is past the passage
      // The pair recites Al-Mulk without ayah timings: the whole surah.
      expect((pb.reciter.id, pb.surah, pb.ayah), (_pair, 67, 1));
      expect(audio.last.pos, Duration.zero, reason: 'from the very start');
      await end();
      expect((pb.reciter.id, pb.surah, pb.ayah), (_sudais, 3, 2));
    });

    test('shuffle stays on: every round plays each item once, in a new order, until it is turned off', () async {
      pb.random = math.Random(7);
      final p = Playlist(id: 'p', name: 'Mix', shuffle: true, repeat: true, items: [
        for (final n in [67, 68, 69, 70]) PlaylistItem(n, 1, 5),
      ]);
      await pb.playPlaylist(p);
      await _settle();
      final rounds = <List<int>>[];
      for (var r = 0; r < 3; r++) {
        final round = <int>[];
        for (var i = 0; i < 4; i++) {
          expect(pb.runStep, i + 1);
          round.add(pb.surah);
          await end();
        }
        rounds.add(round);
      }
      for (final r in rounds) {
        expect(r.toSet(), {67, 68, 69, 70}, reason: 'each item once a round: $rounds');
      }
      expect(rounds.map((r) => r.join()).toSet().length, greaterThan(1), reason: 'a new order every round: $rounds');
      expect(pb.run, same(p), reason: 'with Repeat, it keeps going');
      expect(notices, isEmpty);

      p.shuffle = false; // turned off while it plays: the list order from here
      final at = pb.runIndex;
      await end();
      expect(pb.runIndex, (at + 1) % 4);
    });

    test('shuffle without repeat plays each item once and stops', () async {
      pb.random = math.Random(3);
      final p = Playlist(id: 'p', name: 'Mix', shuffle: true, items: [for (final n in [67, 68, 69]) PlaylistItem(n, 1, 5)]);
      await pb.playPlaylist(p);
      await _settle();
      final played = <int>[];
      for (var i = 0; i < 3; i++) {
        played.add(pb.surah);
        if (i < 2) expect(pb.runNext, isNotNull);
        await end();
      }
      expect(played.toSet(), {67, 68, 69});
      expect(pb.run, isNull);
      expect(notices.last, 'Mix finished');
    });

    test('an item set to ×3 plays three times, then the next one', () async {
      await pb.playPlaylist(Playlist(id: 'p', name: 'Learn', items: const [PlaylistItem(67, 2, 3, reps: 3), PlaylistItem(68, 4, 5)]));
      await _settle();
      for (var round = 1; round <= 3; round++) {
        expect((pb.surah, pb.ayah, pb.runIndex, pb.runRound), (67, 2, 0, round));
        expect(pb.runNext!.surah, 68);
        await next(); // 67:3
        await next(); // 67:4 is past the passage
      }
      expect((pb.surah, pb.ayah, pb.runIndex, pb.runRound), (68, 4, 1, 1));
      expect(pb.runNext, isNull, reason: 'the last item, and no Repeat');
    });

    test('what comes next: the next item, the first again with Repeat', () async {
      final p = Playlist(id: 'p', name: 'Daily', items: const [PlaylistItem(67, 1, 5), PlaylistItem(68, 3, 5)]);
      await pb.playPlaylist(p, index: 1);
      await _settle();
      expect((pb.runStep, pb.runNext), (2, null));
      p.repeat = true;
      expect(pb.runNext, same(p.items.first));
    });
  });

  // ------------------------------------------------------------ repeat

  group('repeat each ayah', () {
    test('ayah files: each ayah plays once more for each repeat, the last one too', () async {
      settings.update((s) => s.repeat = 2);
      await pb.play(67, startAyah: 4);
      await _settle();
      for (var i = 0; i < 2; i++) {
        await next(); // 67:4 ends
        expect(audio.last.seeks.last.$2, 3);
        expect(pb.ayah, 4);
      }
      await next(); // the third time: on to 67:5
      expect(pb.ayah, 5);
      final seeks = audio.last.seeks.length;
      await end(); // 67:5 ends: again
      await end(); // and again
      expect(audio.last.seeks.length, seeks + 2);
      expect(pb.surah, 67);
      await end(); // the third time: the next surah
      expect(pb.surah, 68);
    });

    test('one file with ayah timings: the ayah plays again from its start', () async {
      repo.timings['ar.alafasy'] = _timed;
      settings.update((s) => s.repeat = 1);
      await pb.play(67);
      await _settle();
      expect(pb.singleFile, isTrue);
      final seeks = audio.last.seeks.length;
      await reach(2100); // 67:1 ends
      expect(audio.last.seeks.length, seeks + 1);
      expect(audio.last.seeks.last.$1, Duration.zero);
      expect(pb.ayah, 1);
      await reach(2100); // and ends again: on to 67:2
      expect(pb.ayah, 2);
      expect(audio.last.seeks.length, seeks + 1);
    });

    test('without ayah timings repeat is ignored, also from the notification', () async {
      settings.update((s) => s.reciterId = _untimed);
      await pb.cmdToggleRepeat();
      expect(settings.repeat, 0, reason: 'the notification button does nothing');
      settings.update((s) => s.repeat = 1); // chosen earlier, with another reciter
      expect(pb.repeatSetting, 0, reason: 'the notification does not show repeat as on');
      await pb.play(67);
      await _settle();
      expect((pb.singleFile, pb.ayahWise), (true, false));
      final seeks = audio.last.seeks.length;
      await reach(3700); // past the estimated end of 67:1
      await end();
      expect(audio.last.seeks.length, seeks, reason: 'nothing was played again');
      expect(pb.surah, 68);
    });
  });

  // ------------------------------------------------------------ offline

  test('offline, a surah saved with another reciter plays with it, said once for each surah', () async {
    for (final n in [36, 37]) {
      downloads.debugAddRecord(DownloadRecord(n, 'ar.husary', const ['en.sahih'], null, 1000, DateTime(2026)));
    }
    NetworkStatus.instance.debugSet(NetKind.offline);
    await pb.play(36);
    await _settle();
    expect(pb.reciter.id, 'ar.husary');
    expect(pb.error, isNull);
    expect(pb.player.playing, isTrue);
    expect(notices, ['Offline: playing Mahmoud Al-Husary, saved on this phone']);
    await pb.play(36);
    await pb.play(37);
    await pb.play(36);
    await _settle();
    expect(pb.reciter.id, 'ar.husary');
    expect(notices, hasLength(2), reason: 'Ya-Sin and As-Saffat once each, not on every play');
  });

  // ------------------------------------------------------------ the pair

  group('Sudais & Shuraim with Urdu', () {
    setUp(() => settings.update((s) => s.reciterId = _pair));

    test('Al-Baqarah, which the pair did not record, plays with Sudais, said once', () async {
      await pb.play(2);
      await _settle();
      expect(pb.reciter.id, _sudais);
      expect(settings.reciterId, _pair, reason: 'the chosen reciter is kept');
      expect(pb.error, isNull);
      expect(notices, hasLength(1));
      expect(notices.single, contains('As-Sudais recites it'));
      await pb.play(2);
      await _settle();
      expect(notices, hasLength(1), reason: 'not again on a second play');
      await pb.play(3);
      await pb.play(2);
      await _settle();
      expect(notices, hasLength(2), reason: 'Al-Imran once, Al-Baqarah not again');
    });

    test('Al-Mulk, which the pair recorded, plays the pair itself', () async {
      await pb.play(2);
      await pb.play(67);
      await _settle();
      expect(pb.reciter.id, _pair);
      expect(pb.singleFile, isTrue);
      expect(pb.error, isNull);
      expect(notices, hasLength(1), reason: "only Al-Baqarah's");
    });

    test('Arabic + translation plays the recording as it is, with its Urdu, and says nothing', () async {
      settings.update((s) => s.listenMode = ListenMode.arabicTranslation);
      await pb.play(67);
      await _settle();
      expect(pb.mode, ListenMode.arabic);
      expect(pb.error, isNull);
      expect(notices, isEmpty);
    });

    test('a chosen ayah of a surah the pair recorded is recited by Sudais, also right after Al-Baqarah', () async {
      await pb.play(2); // Sudais stands in
      await _settle();
      notices.clear();
      await pb.playAyah(67, 3);
      await _settle();
      expect((pb.surah, pb.ayah), (67, 3));
      expect(pb.reciter.id, _sudais);
      expect(notices.single, contains('has no ayah timings'));
    });
  });

  // ------------------------------------------------------------ listen mode

  test('Arabic + translation with a reciter without ayah timings plays the Arabic, said once per reciter', () async {
    settings.update((s) {
      s.listenMode = ListenMode.arabicTranslation;
      s.reciterId = _untimed;
    });
    await pb.play(67);
    await _settle();
    expect(pb.error, isNull);
    expect(pb.mode, ListenMode.arabic);
    expect(pb.singleFile, isTrue);
    expect(pb.items, isEmpty, reason: 'no translation clips');
    expect(pb.player.playing, isTrue);
    expect(notices, hasLength(1));
    expect(notices.single, contains('the Arabic plays on its own'));
    await pb.play(68);
    await _settle();
    await end(); // on to 69
    expect(pb.surah, 69);
    expect(pb.error, isNull);
    expect(notices, hasLength(1), reason: 'once for this reciter');
    settings.update((s) => s.reciterId = 'ov.muhaisany');
    await pb.reload();
    await _settle();
    expect(pb.error, isNull);
    expect(notices, hasLength(2), reason: 'once for the next reciter');
    // A reciter with ayah timings reads the meaning after each ayah.
    settings.update((s) => s.reciterId = 'ar.alafasy');
    await pb.reload();
    await _settle();
    expect(pb.mode, ListenMode.arabicTranslation);
    expect(pb.items.map((i) => i.phase).toSet(), {Phase.arabic, Phase.translation});
    expect(pb.error, isNull);
    expect(notices, hasLength(2));
  });

  test('the Hausa set in Arabic + translation plays as recorded: the meaning is not read twice', () async {
    settings.update((s) {
      s.listenMode = ListenMode.arabicTranslation;
      s.reciterId = 'ov.hausa';
    });
    await pb.play(67);
    await _settle();
    expect(pb.reciter.id, 'ov.hausa');
    expect(pb.mode, ListenMode.arabic);
    expect(pb.items.map((i) => i.phase).toSet(), {Phase.arabic}, reason: 'its own ayah files, Arabic then Hausa');
    expect(pb.items, hasLength(5));
    expect(pb.error, isNull);
    expect(notices, isEmpty);
  });

  group('a translation voice without the surah', () {
    test('Arabic + translation plays the Arabic alone, said once', () async {
      repo.timings['ar.alafasy'] = _timed;
      settings.update((s) {
        s.listenMode = ListenMode.arabicTranslation;
        s.translationVoiceId = 'bn.mp3quran'; // no As-Saffat
      });
      await pb.play(37);
      await _settle();
      expect(pb.error, isNull);
      expect(pb.mode, ListenMode.arabic);
      expect(pb.singleFile, isTrue, reason: 'the one file, not unpaired clips');
      expect(pb.player.playing, isTrue);
      expect(notices, ['Bengali has no recording of Surah 37: the Arabic plays alone.']);
      await pb.play(37);
      await _settle();
      expect(notices, hasLength(1), reason: 'once');
      await pb.play(36);
      await _settle();
      expect(pb.mode, ListenMode.arabicTranslation);
      expect(pb.items.map((i) => i.phase).toSet(), {Phase.arabic, Phase.translation});
      expect(notices, hasLength(1));
    });

    test('a voice with no list of its surahs is missing one when it has no files of it', () async {
      repo.noFiles.add('en.walk|5');
      settings.update((s) => s.listenMode = ListenMode.arabicTranslation);
      await pb.play(5);
      await _settle();
      expect(pb.error, isNull);
      expect(pb.mode, ListenMode.arabic);
      expect(pb.items.map((i) => i.phase).toSet(), {Phase.arabic});
      expect(notices, ['Ibrahim Walk has no recording of Surah 5: the Arabic plays alone.']);
    });

    test('in Translation mode the error names the voice, and the next surah is one it recorded', () async {
      settings.update((s) {
        s.listenMode = ListenMode.translation;
        s.translationVoiceId = 'bn.mp3quran';
      });
      await pb.play(37);
      await _settle();
      expect(pb.loading, isFalse);
      expect(pb.error, 'Bengali has no recording of this surah. Try another voice.');
      pb.surah = 36;
      expect(pb.nextSurah, 38, reason: 'As-Saffat is left out');
    });
  });

  // ------------------------------------------------------------ playAyah

  group('playAyah', () {
    test('on a one-file surah that has ended, starts it again from the top', () async {
      settings.update((s) {
        s.reciterId = _untimed;
        s.autoNext = false;
      });
      await pb.play(67);
      await _settle();
      expect(audio.last.pos, Duration.zero, reason: 'a surah starts with its opening');
      await end();
      expect(pb.player.playing, isFalse);
      await pb.playAyah(67, 1);
      await _settle();
      expect(pb.player.playing, isTrue);
      expect(audio.last.seeks.last.$1, Duration.zero);
      expect(pb.ayah, 1);
      expect(pb.error, isNull);
      expect(audio.last.loads, 1, reason: 'the loaded file plays again');
    });

    test('on a one-file surah with ayah timings that has ended, starts at the ayah asked for', () async {
      repo.timings['ar.alafasy'] = _timed;
      settings.update((s) => s.autoNext = false);
      await pb.play(67);
      await _settle();
      await end();
      expect(pb.player.playing, isFalse);
      await pb.playAyah(67, 3);
      await _settle();
      expect(pb.player.playing, isTrue);
      expect(audio.last.seeks.last.$1, const Duration(milliseconds: 4000));
      expect(pb.ayah, 3);
    });
  });

  // ------------------------------------------------------------ races

  test('switching surahs quickly ends on the last one, with its words and timings', () async {
    repo.timings['ar.alafasy'] = _timed;
    repo.timingHolds[2] = Completer<void>();
    repo.holds[3] = Completer<void>();
    final a = pb.play(2);
    final b = pb.play(3);
    final c = pb.play(67);
    await c;
    await _settle();
    repo.timingHolds[2]!.complete();
    repo.holds[3]!.complete();
    await Future.wait([a, b]);
    await _settle();
    expect(pb.surah, 67);
    expect(pb.error, isNull);
    expect(pb.loading, isFalse);
    expect(pb.verses, hasLength(5));
    expect(pb.verses.first.of(QuranScript.hafs).first, 's67');
    expect(pb.timing!.audioUrl, endsWith('/67.mp3'));
    expect(audio.last.loads, 1, reason: 'only Al-Mulk was loaded');
    expect(pb.player.playing, isTrue);
  });

  test('a load that just_audio interrupts with no newer one is tried once more', () async {
    audio.interrupts = 1;
    await pb.play(67);
    await _settle();
    expect(pb.loading, isFalse);
    expect(pb.error, isNull);
    expect(pb.surah, 67);
    expect(pb.player.playing, isTrue);
  });

  test('interrupted twice, the load says so and the next surah picked plays', () async {
    audio.interrupts = 2;
    await pb.play(67);
    await _settle();
    expect(pb.loading, isFalse, reason: 'never loading for good');
    expect(pb.error, isNotNull);
    await pb.play(68);
    await _settle();
    expect(pb.loading, isFalse);
    expect(pb.error, isNull);
    expect(pb.surah, 68);
    expect(pb.player.playing, isTrue);
  });

  test('a load overtaken while it reads a recording length does not load its file', () async {
    settings.update((s) => s.reciterId = _untimed);
    repo.cache.holds['len_${_untimed}_67'] = Completer<void>();
    final slow = pb.play(67);
    await _settle();
    await pb.play(68);
    await _settle();
    final loads = audio.last.loads;
    repo.cache.holds['len_${_untimed}_67']!.complete();
    await slow;
    await _settle();
    expect(audio.last.loads, loads, reason: "Al-Mulk's file is not loaded over Al-Qalam");
    expect(pb.surah, 68);
    expect(pb.timing!.audioUrl, endsWith('068.mp3'));
  });

  // ------------------------------------------------------------ session

  group('session', () {
    (int?, int?, int?) saved() =>
        (settings.prefs.getInt('session_surah'), settings.prefs.getInt('session_ayah'), settings.prefs.getInt('session_pos'));

    test('is saved for a surah that loaded, not for one that failed', () async {
      await pb.play(67, startAyah: 3);
      await _settle();
      expect(saved(), (67, 3, 0));
      repo.failing[2] = const NetworkException('Could not reach the server');
      await pb.play(2);
      await _settle();
      expect(pb.error, isNotNull);
      pb.saveSession(); // the app goes to the background
      expect(saved(), (67, 3, 0));
    });

    test('a restored place is kept until something has played', () async {
      await settings.prefs.setInt('session_surah', 36);
      await settings.prefs.setInt('session_ayah', 4);
      await settings.prefs.setInt('session_pos', 1234);
      await pb.restore();
      pb.saveSession(); // the app goes to the background before play
      expect(saved(), (36, 4, 1234));
    });

    test('while a surah loads, the place before it is kept; once loaded, its own start is saved', () async {
      await pb.play(67, startAyah: 3);
      await _settle();
      pb.ayahPosition.value = const Duration(seconds: 4);
      pb.saveSession();
      expect(saved(), (67, 3, 4000));
      repo.holds[2] = Completer<void>();
      final loading = pb.play(2);
      await _settle();
      pb.saveSession();
      expect(saved(), (67, 3, 4000));
      repo.holds[2]!.complete();
      await loading;
      expect(saved(), (2, 1, 0));
    });
  });

  test("a saved file plays only with its own recording's timings, and the player says how it is followed", () async {
    final dir = Directory.systemTemp.createTempSync('ov_recording');
    addTearDown(() => dir.deleteSync(recursive: true));
    final saved = File('${dir.path}/files/audio/$_sudais/3_q1.mp3')..createSync(recursive: true);
    final files = Downloads(QuranRepository(store: _FilesStore('${dir.path}/files')));
    final p = Playback(repo: repo, settings: settings, downloads: files, log: log, sync: OfflineSync(repo), handler: OvAudioHandler(AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false)));
    addTearDown(p.dispose);
    settings.update((s) => s.reciterId = _sudais);
    List<AyahTiming> ayahs(bool words) => [for (var a = 0; a < 5; a++) AyahTiming(a * 2000, (a + 1) * 2000, words ? [[1, a * 2000, a * 2000 + 900]] : const [])];

    // Our site is away: the recording before ours streams, with its own timings.
    repo.timings[_sudais] = (n) => SurahTiming('https://example.invalid/mp3quran/$n.mp3', ayahs(false), recording: '${n}_r2');
    await p.play(3);
    await _settle();
    expect(audio.uris.last, 'https://example.invalid/mp3quran/3.mp3', reason: 'the copy on the phone is of another recording');
    expect(p.syncLabel, 'Ayah sync');

    repo.timings[_sudais] = (n) => SurahTiming('https://example.invalid/qdc/$n.mp3', ayahs(true), recording: '${n}_q1');
    await p.play(3);
    await _settle();
    expect(audio.uris.last, contains(saved.path));
    expect((p.syncLabel, p.wordExact), ('Word sync', true));
  });

  group('Auto-save what you play', () {
    for (final keep in [true, false]) {
      test(keep ? 'on, a streamed surah is kept for next time' : 'off, a streamed surah is not kept', () async {
        final dl = _KeptDownloads(repo);
        final p = Playback(
          repo: repo,
          settings: settings,
          downloads: dl,
          log: log,
          sync: OfflineSync(repo),
          handler: OvAudioHandler(AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false)),
        );
        addTearDown(p.dispose);
        repo.timings['ar.alafasy'] = _timed;
        settings.update((s) {
          s.reciterId = 'ar.alafasy';
          s.listenMode = ListenMode.arabic;
          s.keepPlays = keep;
        });
        await p.play(67);
        await _settle();
        expect(audio.uris.last, endsWith('/timed/67.mp3'), reason: 'streamed');
        expect(dl.kept, keep ? [67] : isEmpty);
      });
    }
  });
}

/// Notes the streams it is asked to keep.
class _KeptDownloads extends Downloads {
  _KeptDownloads(super.repo);
  final kept = <int>[];
  @override
  Future<void> cacheStream(String reciterId, int n, String url, {String? recording}) async => kept.add(n);
}
