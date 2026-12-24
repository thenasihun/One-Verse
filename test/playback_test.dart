import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/audio_handler.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A player that loads anything at once and moves only when told to.
class _FakePlayer extends AudioPlayerPlatform {
  _FakePlayer(super.id);
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();
  int index = 0;
  Duration pos = Duration.zero;
  ProcessingStateMessage state = ProcessingStateMessage.idle;
  final seeks = <(Duration?, int?)>[];
  int loads = 0, pauses = 0;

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

  @override
  Future<LoadResponse> load(LoadRequest r) async {
    loads++;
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
    emit();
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

  @override
  Future<AudioPlayerPlatform> init(InitRequest r) async {
    final p = _FakePlayer(r.id);
    players.add(p);
    return p;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest r) async => DisposePlayerResponse();
  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(DisposeAllPlayersRequest r) async => DisposeAllPlayersResponse();
}

/// Quran data without the network: every surah has its ayah files, no
/// word timings, and loads can be held back or made to fail.
class _Repo extends QuranRepository {
  _Repo() : super(store: MemoryCacheStore());
  final holds = <int, Completer<void>>{};
  final failing = <int, Object>{};

  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async {
    final h = holds[n];
    if (h != null) await h.future;
    final f = failing[n];
    if (f != null) throw f;
    return [
      for (var a = 1; a <= surah(n).ayahs; a++)
        VerseText(a, 1, 1, {QuranScript.hafs: const ['one', 'two'], QuranScript.simple: const ['abc', 'def']}),
    ];
  }

  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async => null;

  @override
  Future<List<String>> ayahAudio(String edition, int n) async => [for (var a = 1; a <= surah(n).ayahs; a++) 'https://example.invalid/$edition/$n/$a.mp3'];
}

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeAudio audio;
  late _Repo repo;
  late Settings settings;
  late Downloads downloads;
  late Playback pb;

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
    pb = Playback(
      repo: repo,
      settings: settings,
      downloads: downloads,
      log: ListeningLog(store: MemoryCacheStore()),
      sync: OfflineSync(repo),
      handler: OvAudioHandler(player),
    );
  });

  tearDown(() {
    pb.dispose();
    NetworkStatus.instance.debugSet(NetKind.unmetered);
  });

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
    settings.update((s) => s.reciterId = 'ov.sudaisshuraimurdu');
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
}
