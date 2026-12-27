import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/analytics.dart';
import 'package:oneverse/state/audio_handler.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

// What the statistics follow (settings, player, listening time, downloads,
// requests, pages) and what they make of it. The notice and the on/off rules
// are in analytics_test.dart.

class _Sink implements AnalyticsSink {
  final events = <(String, Map<String, Object>)>[];
  final screens = <String>[];
  final properties = <String, String>{};
  final requests = <(String, String)>[]; // address, method
  final answers = <int?>[];
  Object? requestError;

  /// Every event as [name, parameters], which a test can compare in depth.
  List<List<Object>> get all => [for (final e in events) [e.$1, e.$2]];
  List<Map<String, Object>> named(String name) => [for (final e in events) if (e.$1 == name) e.$2];

  @override
  Future<bool> connect() async => true;
  @override
  Future<void> collect(bool on) async {}
  @override
  void event(String name, Map<String, Object> params) => events.add((name, params));
  @override
  void screen(String name) => screens.add(name);
  @override
  void property(String name, String value) => properties[name] = value;
  @override
  void crash(Object error, StackTrace? stack, {required bool fatal}) {}
  @override
  void Function(int?) request(String url, String method) {
    requests.add((url, method));
    if (requestError != null) throw requestError!;
    return answers.add;
  }

  @override
  Future<String?> code() async => 'abc123';
  @override
  Future<void> forget() async {}
}

/// A player that loads anything at once (as in playback_test.dart). Like the
/// real plugin it sends nothing back for play and pause.
class _FakePlayer extends AudioPlayerPlatform {
  _FakePlayer(super.id);
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  int index = 0;
  Duration pos = Duration.zero;
  ProcessingStateMessage state = ProcessingStateMessage.idle;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;
  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => const Stream.empty();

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

  /// The last ayah of the surah ends.
  void finish() {
    state = ProcessingStateMessage.completed;
    emit();
  }

  @override
  Future<LoadResponse> load(LoadRequest r) async {
    index = r.initialIndex ?? 0;
    pos = r.initialPosition ?? Duration.zero;
    state = ProcessingStateMessage.ready;
    emit();
    return LoadResponse(duration: const Duration(seconds: 10));
  }

  @override
  Future<PlayResponse> play(PlayRequest r) async => PlayResponse();

  @override
  Future<PauseResponse> pause(PauseRequest r) async => PauseResponse();

  @override
  Future<SeekResponse> seek(SeekRequest r) async {
    index = r.index ?? index;
    pos = r.position ?? Duration.zero;
    if (state == ProcessingStateMessage.completed) state = ProcessingStateMessage.ready;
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

class _FilesStore extends MemoryCacheStore {
  _FilesStore(this.root);
  final String root;
  @override
  String? get filesRoot => root;
}

/// A reciter without ayah timings, who cannot be paired with a translation.
const _oneFile = 'ov.hatemfarid';

/// Quran data without the network: every surah has its ayah files, and
/// [_oneFile] one file for each surah. Loads can be held back or made to fail.
class _Repo extends QuranRepository {
  _Repo(CacheStore store, int ayahs) : super(store: store) {
    surahs = [for (var i = 1; i <= 114; i++) SurahInfo(i, '', 'Surah $i', '', ayahs, true)];
  }

  final holds = <int, Completer<void>>{};
  final failing = <int, Object>{};

  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async {
    await holds[n]?.future;
    if (failing[n] != null) throw failing[n]!;
    return [
      for (var a = 1; a <= surah(n).ayahs; a++)
        VerseText(a, 1, 1, {QuranScript.hafs: const ['one', 'two'], QuranScript.simple: const ['abc', 'def']}),
    ];
  }

  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async =>
      r.id == _oneFile ? SurahTiming('https://files.invalid/$_oneFile/$n.mp3', const []) : null;
  @override
  Future<List<String>> ayahAudio(String edition, int n) async =>
      [for (var a = 1; a <= surah(n).ayahs; a++) 'https://files.invalid/audio/128/$edition/$n/$a.mp3'];
}

/// Answers requests from a function; nothing leaves the test.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.answer);
  final FutureOr<ResponseBody> Function(RequestOptions o) answer;
  final asked = <Uri>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    asked.add(o.uri);
    return answer(o);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object o, {int status = 200}) => ResponseBody.fromString(jsonEncode(o), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      'x-served-by': ['test'],
    });

/// The app's real objects, put together in the order main.dart does it.
class _App {
  final sink = _Sink();
  final log = ListeningLog(store: MemoryCacheStore());
  final audio = _FakeAudio();
  final settings = Settings();
  late final _Repo repo;
  late final Downloads downloads;
  late final Playback pb;
  late final Analytics a;

  /// [heardBefore]: seconds listened today before the app was opened.
  static Future<_App> open({String choice = 'told', CacheStore? store, int ayahs = 5, int heardBefore = 0}) async {
    SharedPreferences.setMockInitialValues({'stats_choice': choice});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final app = _App();
    JustAudioPlatform.instance = app.audio;
    await app.settings.load();
    final repo = app.repo = _Repo(store ?? MemoryCacheStore(), ayahs);
    app.downloads = Downloads(repo)..useNativeDownloader = false;
    await app.downloads.init();
    if (heardBefore > 0) app.hear(heardBefore);
    app.pb = Playback(
      repo: repo,
      settings: app.settings,
      downloads: app.downloads,
      log: app.log,
      sync: OfflineSync(repo),
      handler: OvAudioHandler(AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false)),
    );
    app.a = Analytics(sink: app.sink, timezone: () async => 'Asia/Karachi')
      ..watch(settings: app.settings, playback: app.pb, downloads: app.downloads, log: app.log);
    await app.a.start();
    return app;
  }

  /// A recitation is heard, without going through the player.
  void recite(int surah) => a.playbackIs(surah: surah, reciter: 'ar.alafasy', mode: 'arabic', playing: true);
  void hear(int seconds) => log.add(seconds, reciterId: 'ar.alafasy', surah: 2, at: now);

  int _nights = 0;
  DateTime get now => DateTime.now().add(Duration(days: _nights));
  void midnight() => _nights++;

  /// It is yesterday again: a flight to the west, or a clock set by hand.
  void backADay() => _nights--;

  /// The seconds of every `listened` event so far.
  List<Object?> get heard => [for (final e in sink.named('listened')) e['seconds']];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<_App> open({String choice = 'told', CacheStore? store, int ayahs = 5, int heardBefore = 0}) async {
    final app = await _App.open(choice: choice, store: store, ayahs: ayahs, heardBefore: heardBefore);
    addTearDown(app.pb.dispose);
    return app;
  }

  /// A test with the real player and its one-second ticker on the test clock.
  void testPlayer(String name, Future<void> Function(WidgetTester t, _App app) body, {String choice = 'told'}) => testWidgets(name, (t) async {
        final app = await _App.open(choice: choice);
        try {
          await body(t, app);
        } finally {
          app.pb.dispose();
          await t.pump(const Duration(seconds: 5)); // the last timers (saving the log)
        }
      });

  /// Waits for [done] without moving the test clock: the player waits for
  /// replies from the platform, which come in real time.
  Future<void> until(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 1000 && !done(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(Duration.zero);
    }
    expect(done(), isTrue, reason: 'the player did not get there');
    await t.pump(Duration.zero); // what is told about it
  }

  /// [surah] is heard, by [reciter].
  Future<void> playing(WidgetTester t, _App app, int surah, [String reciter = 'ar.alafasy']) =>
      until(t, () => app.pb.surah == surah && app.pb.reciter.id == reciter && !app.pb.loading && app.pb.playing);

  group('settings', () {
    test('a new reciter, translation or theme is reported once, with its value', () async {
      final app = await open();
      app.settings.update((s) => s.reciterId = 'ar.husary');
      expect(app.sink.all, [
        ['setting_change', {'setting': 'reciter', 'choice': 'ar.husary'}],
      ]);
      app.sink.events.clear();
      // This changes the voice, the quick list and what is shown as well.
      app.settings.setTranslation('ur.jalandhry');
      expect(app.sink.all, [
        ['setting_change', {'setting': 'translation', 'choice': 'ur.jalandhry'}],
      ]);
      app.sink.events.clear();
      app.settings.update((s) => s.themeMode = ThemeMode.light);
      expect(app.sink.all, [
        ['setting_change', {'setting': 'theme', 'choice': 'light'}],
      ]);
      expect(app.sink.properties, {
        'reciter': 'ar.husary',
        'translation': 'ur.jalandhry',
        'script': 'hafs',
        'listen_mode': 'arabic',
        'theme': 'light',
      });
    });

    test('other changes, and the same choice again, are not reported', () async {
      final app = await open();
      app.settings
        ..update((s) => s.speed = 1.25)
        ..update((s) => s.goalMinutes = 30)
        ..toggleFavSurah(67)
        ..toggleFavReciter('ar.husary')
        ..saveBookmark(2, 255, note: 'a private note')
        ..update((s) => s.reciterId = 'ar.alafasy')
        ..setTranslation(app.settings.translationId);
      expect(app.sink.events, isEmpty);
    });

    test('nothing is sent when statistics are off', () async {
      final app = await open(choice: 'off');
      app.settings
        ..update((s) => s.reciterId = 'ar.husary')
        ..setTranslation('ur.jalandhry')
        ..update((s) => s.themeMode = ThemeMode.light);
      expect(app.sink.events, isEmpty);
      expect(app.sink.properties, isEmpty);
    });

    test('choices made while off are not reported as changes later', () async {
      final app = await open(choice: 'off');
      app.settings
        ..update((s) => s.reciterId = 'ar.husary')
        ..update((s) => s.themeMode = ThemeMode.light);
      await app.a.choose(StatsChoice.allowed);
      expect(app.sink.named('setting_change'), isEmpty);
      expect(app.sink.properties['reciter'], 'ar.husary', reason: 'what is chosen now is known');
      app.settings.update((s) => s.speed = 1.5);
      expect(app.sink.named('setting_change'), isEmpty);
      app.settings.update((s) => s.themeMode = ThemeMode.dark);
      expect(app.sink.named('setting_change'), [
        {'setting': 'theme', 'choice': 'dark'},
      ]);
    });
  });

  group('listening', () {
    testPlayer('the seconds go to the surah that was playing, not to the next one', (t, app) async {
      unawaited(app.pb.play(67));
      await playing(t, app, 67);
      await t.pump(const Duration(seconds: 90));
      app.audio.last.finish(); // the next surah starts by itself
      await playing(t, app, 68);
      expect(app.sink.named('listened'), [
        {'surah': 67, 'reciter': 'ar.alafasy', 'listen_mode': 'arabic', 'seconds': 90, 'value': 90},
      ]);
      await t.pump(const Duration(seconds: 30));
      app.a.flush();
      expect([for (final e in app.sink.named('listened')) (e['surah'], e['seconds'])], [(67, 90), (68, 30)]);
      expect([for (final e in app.sink.named('recitation_start')) e['surah']], [67, 68]);
    });

    testPlayer('the seconds go to the reciter who was heard', (t, app) async {
      unawaited(app.pb.play(67));
      await playing(t, app, 67);
      await t.pump(const Duration(seconds: 40));
      app.settings.update((s) => s.reciterId = 'ar.husary');
      final reloaded = app.pb.reload();
      await playing(t, app, 67, 'ar.husary');
      await reloaded;
      await t.pump(const Duration(seconds: 25));
      app.a.flush();
      expect([for (final e in app.sink.named('listened')) (e['reciter'], e['seconds'])], [('ar.alafasy', 40), ('ar.husary', 25)]);
    });

    testPlayer('five minutes are reported while the surah goes on', (t, app) async {
      unawaited(app.pb.play(2));
      await playing(t, app, 2);
      await t.pump(const Duration(seconds: 299));
      expect(app.heard, isEmpty);
      await t.pump(const Duration(seconds: 1));
      expect(app.heard, [300]);
      await t.pump(const Duration(seconds: 300));
      expect(app.heard, [300, 300], reason: 'each second once');
    });

    testPlayer('a flush with nothing new sends nothing', (t, app) async {
      app.a.flush();
      expect(app.sink.events, isEmpty, reason: 'nothing has played');
      unawaited(app.pb.play(67));
      await playing(t, app, 67);
      await t.pump(const Duration(seconds: 20));
      unawaited(app.pb.toggle()); // paused
      await until(t, () => !app.pb.playing);
      app.a.flush();
      expect(app.heard, [20]);
      await t.pump(const Duration(seconds: 30));
      app.a
        ..flush()
        ..flush();
      expect(app.heard, [20]);
    });

    test('what was heard before the app was opened is not reported again', () async {
      final app = await open(heardBefore: 250);
      app
        ..recite(67)
        ..hear(10)
        ..a.flush();
      expect(app.heard, [10]);
    });

    for (final before in ['none', 'off']) {
      testPlayer('what was heard before the yes is not reported after it ($before)', choice: before, (t, app) async {
        unawaited(app.pb.play(67));
        await until(t, () => app.pb.playing && !app.pb.loading);
        await t.pump(const Duration(seconds: 120));
        await app.a.choose(StatsChoice.allowed);
        expect(app.sink.named('recitation_start'), hasLength(1), reason: 'it is playing now');
        await t.pump(const Duration(seconds: 30));
        app.a.flush();
        expect(app.heard, [30]);
        expect(app.sink.named('recitation_start'), hasLength(1));
      });
    }

    testPlayer('a surah heard to its end and played again is heard twice', (t, app) async {
      app.settings.update((s) => s.autoNext = false);
      unawaited(app.pb.play(67));
      await playing(t, app, 67);
      app.audio.last.finish();
      await until(t, () => !app.pb.playing);
      expect(app.sink.named('recitation_start'), hasLength(1));
      unawaited(app.pb.play(67));
      await until(t, () => app.pb.playing && !app.pb.loading);
      await t.pump();
      expect(app.sink.named('recitation_start'), hasLength(2));
    });

    testPlayer('the reciter reported is the one heard, not one chosen since', (t, app) async {
      unawaited(app.pb.play(67));
      await playing(t, app, 67);
      app.settings.update((s) => s.reciterId = 'ar.husary'); // not loaded yet
      app.pb.notifyListeners();
      await t.pump(const Duration(seconds: 20));
      app.a.flush();
      expect([for (final e in app.sink.named('listened')) e['reciter']], ['ar.alafasy']);
      expect(app.sink.named('recitation_start'), hasLength(1));
    });

    test('a new day gives neither negative nor doubled seconds', () async {
      final app = await open();
      app
        ..recite(2)
        ..hear(120)
        ..a.flush()
        ..midnight()
        ..a.flush();
      expect(app.heard, [120], reason: 'nothing heard yet today');
      app
        ..hear(50)
        ..a.flush();
      expect(app.heard, [120, 50]);
    });

    test('more heard after midnight than was reported before it is not cut short', () async {
      final app = await open();
      app
        ..recite(2)
        ..hear(120)
        ..a.flush()
        ..midnight()
        ..hear(200)
        ..a.flush();
      expect(app.heard, [120, 200]);
    });

    test('what the old day had left is reported with the new day', () async {
      final app = await open();
      app
        ..recite(2)
        ..hear(120)
        ..a.flush()
        ..hear(100)
        ..midnight()
        ..hear(50)
        ..a.flush();
      expect(app.heard, [120, 150]);
    });

    test('five minutes are reported after midnight too', () async {
      final app = await open();
      app.recite(2);
      void fiveMinutes() {
        for (var i = 0; i < 5; i++) {
          app.hear(60);
        }
      }

      fiveMinutes();
      expect(app.heard, [300]);
      app.midnight();
      fiveMinutes();
      expect(app.heard, [300, 300]);
    });

    test('five minutes with midnight in the middle are reported', () async {
      final app = await open();
      app
        ..recite(2)
        ..hear(180)
        ..midnight()
        ..hear(60);
      expect(app.heard, isEmpty);
      app.hear(60);
      expect(app.heard, [300]);
    });

    test('a clock that goes back a day does not double the seconds', () async {
      final app = await open();
      app
        ..recite(2)
        ..hear(120)
        ..a.flush()
        ..midnight()
        ..hear(60)
        ..a.flush()
        ..backADay()
        ..hear(30)
        ..a.flush();
      expect(app.heard, [120, 60, 30]);
      app
        ..midnight()
        ..hear(20)
        ..a.flush();
      expect(app.heard, [120, 60, 30, 20]);
    });
  });

  group('recitations', () {
    List<Object?> starts(_App app, String what) => [for (final e in app.sink.named('recitation_start')) e[what]];

    testPlayer('pausing and going on, or repeating the last ayah, is still the same one', (t, app) async {
      app.settings.update((s) => s.repeat = 1);
      unawaited(app.pb.play(67, startAyah: 5));
      await playing(t, app, 67);
      unawaited(app.pb.toggle());
      await until(t, () => !app.pb.playing);
      unawaited(app.pb.toggle());
      await playing(t, app, 67);
      app.audio.last.finish(); // the last ayah, which is repeated once
      await until(t, () => app.audio.last.state == ProcessingStateMessage.ready);
      await playing(t, app, 67);
      expect(starts(app, 'surah'), [67]);
    });

    for (final gap in const [Duration.zero, Duration(seconds: 3)]) {
      testPlayer('memorising the last ayahs, ${gap.inSeconds} s apart, is one, not one for each round', (t, app) async {
        unawaited(app.pb.play(67));
        await playing(t, app, 67);
        unawaited(app.pb.setLoop(4, 5, gap: gap));
        await until(t, () => app.pb.looping && app.pb.ayah == 4 && app.pb.playing);
        for (var round = 0; round < 3; round++) {
          app.audio.last.finish();
          await until(t, () => app.audio.last.state == ProcessingStateMessage.ready);
          await t.pump(gap);
          await playing(t, app, 67);
        }
        expect(starts(app, 'surah'), [67]);
      });
    }

    testPlayer('the load time starts again when another surah is chosen meanwhile', (t, app) async {
      final slow = app.repo.holds[2] = Completer<void>();
      unawaited(app.pb.play(2));
      // The sound is there; the text keeps it waiting.
      await until(t, () => app.audio.players.isNotEmpty && app.audio.last.state == ProcessingStateMessage.ready);
      expect(app.pb.loading, isTrue);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
      final watch = Stopwatch()..start();
      unawaited(app.pb.play(67));
      await playing(t, app, 67);
      final took = watch.elapsedMilliseconds;
      slow.complete();
      expect(starts(app, 'surah'), [67]);
      expect(starts(app, 'load_ms').single, inInclusiveRange(0, took));
    });

    testPlayer('a surah that cannot be loaded is an error, not a recitation', (t, app) async {
      unawaited(app.pb.play(67));
      await playing(t, app, 67);
      await t.pump(const Duration(seconds: 20));
      app.repo.failing[2] = const NetworkException('Could not reach the server');
      unawaited(app.pb.play(2));
      await until(t, () => app.pb.error != null);
      app.a.flush();
      expect(starts(app, 'surah'), [67]);
      expect([for (final e in app.sink.named('recitation_error')) (e['surah'], e['reciter'])], [(2, 'ar.alafasy')]);
      expect([for (final e in app.sink.named('listened')) (e['surah'], e['seconds'])], [(67, 20)]);
    });

    testPlayer('the listening mode is what is heard, not what was asked for', (t, app) async {
      app.settings.update((s) => s.listenMode = ListenMode.arabicTranslation);
      unawaited(app.pb.play(67));
      await playing(t, app, 67);
      app.settings.update((s) => s.reciterId = _oneFile); // cannot be paired
      unawaited(app.pb.play(68));
      await playing(t, app, 68, _oneFile);
      expect(starts(app, 'listen_mode'), ['arabicTranslation', 'arabic']);
    });

    testPlayer('saved means that the translation voice is on the phone too, when it is heard', (t, app) async {
      for (final (surah, voice) in [(2, null), (4, null), (5, 'en.walk'), (6, null), (7, 'en.walk')]) {
        app.downloads.debugAddRecord(DownloadRecord(surah, 'ar.alafasy', const [], voice, 1000, DateTime(2026)));
      }
      for (final (surah, mode) in [
        (1, ListenMode.arabic),
        (2, ListenMode.arabic),
        (3, ListenMode.arabicTranslation),
        (4, ListenMode.arabicTranslation),
        (5, ListenMode.arabicTranslation),
        (6, ListenMode.translation),
        (7, ListenMode.translation),
      ]) {
        app.settings.update((s) => s.listenMode = mode);
        unawaited(app.pb.play(surah));
        await playing(t, app, surah);
      }
      expect([for (final e in app.sink.named('recitation_start')) (e['surah'], e['play_source'])],
          [(1, 'online'), (2, 'saved'), (3, 'online'), (4, 'online'), (5, 'saved'), (6, 'online'), (7, 'saved')]);
    });
  });

  group('downloads', () {
    late Directory dir;
    late int bytes; // in each ayah file

    setUp(() {
      bytes = 400 << 10;
      dir = Directory.systemTemp.createTempSync('ov_stats');
      final before = Api.instance.dio.httpClientAdapter;
      Api.instance.dio.httpClientAdapter = _Adapter((_) => ResponseBody.fromBytes(Uint8List(bytes), 200));
      addTearDown(() {
        Api.instance.dio.httpClientAdapter = before;
        dir.deleteSync(recursive: true);
      });
    });

    Future<DownloadRecord?> save(_App app, int surah, [String reciter = 'ar.husary']) =>
        app.downloads.download(surah: surah, reciter: reciterById(reciter), translations: const []);

    test('each surah saved is reported once', () async {
      final app = await open(store: _FilesStore(dir.path));
      await save(app, 67);
      expect(app.sink.all, [
        ['download_done', {'surah': 67, 'reciter': 'ar.husary', 'megabytes': 2}],
      ]);
      await save(app, 67, 'ar.hudhaify');
      await save(app, 68);
      expect([for (final e in app.sink.named('download_done')) (e['surah'], e['reciter'])],
          [(67, 'ar.husary'), (67, 'ar.hudhaify'), (68, 'ar.husary')]);
      await app.downloads.remove(app.downloads.recordFor(68)!);
      expect(app.sink.events, hasLength(3), reason: 'removing is not a download');
    });

    test('surahs saved before the app was opened are not reported', () async {
      final store = _FilesStore(dir.path);
      await store.write('downloads_index', {
        for (final n in [1, 36, 67]) '${n}_ar.husary': DownloadRecord(n, 'ar.husary', const [], null, 10, DateTime(2026)).toJson(),
      });
      final app = await open(store: store);
      expect(app.downloads.records, hasLength(3));
      await save(app, 68);
      expect([for (final e in app.sink.named('download_done')) e['surah']], [68]);
    });

    test('a download that fails is not reported', () async {
      final app = await open(store: _FilesStore(dir.path));
      bytes = 0;
      await expectLater(save(app, 67), throwsA(anything));
      expect(app.sink.events, isEmpty);
    });

    test('a surah saved while off is not reported later', () async {
      final app = await open(choice: 'off', store: _FilesStore(dir.path));
      await save(app, 67);
      await app.a.choose(StatsChoice.allowed);
      await save(app, 68);
      expect([for (final e in app.sink.named('download_done')) e['surah']], [68]);
    });

    test('the complete Quran is one download, not 114', () async {
      final app = await open(store: _FilesStore(dir.path), ayahs: 1);
      bytes = 100;
      await save(app, 67); // a surah on its own, with another reciter
      await app.downloads.startQuran(const QuranPlan('ar.alafasy', [], null));
      await app.downloads.quranIdle;
      expect(app.downloads.quranDone, 114);
      expect([for (final e in app.sink.named('download_done')) e['reciter']], ['ar.husary']);
      expect(app.sink.named('quran_download'), [
        {'state': 'running', 'reciter': 'ar.alafasy'},
        {'state': 'done', 'reciter': 'ar.alafasy'},
      ]);
    });

    test('a surah on its own is reported while the complete Quran is paused', () async {
      final app = await open(store: _FilesStore(dir.path), ayahs: 1);
      bytes = 100;
      final started = app.downloads.startQuran(const QuranPlan('ar.alafasy', [], null));
      await app.downloads.pauseQuran();
      await started;
      await app.downloads.quranIdle;
      expect(app.downloads.quranState, QuranState.paused);
      expect(app.sink.named('download_done'), isEmpty);
      await save(app, 114, 'ar.alafasy');
      expect([for (final e in app.sink.named('download_done')) e['surah']], [114]);
    });

    test('a surah saved again after the complete Quran is done is reported', () async {
      final app = await open(store: _FilesStore(dir.path), ayahs: 1);
      bytes = 100;
      await app.downloads.startQuran(const QuranPlan('ar.alafasy', [], null));
      await app.downloads.quranIdle;
      expect(app.downloads.quranState, QuranState.done);
      await app.downloads.remove(app.downloads.recordFor(50)!);
      await save(app, 50, 'ar.alafasy');
      expect([for (final e in app.sink.named('download_done')) e['surah']], [50]);
    });

    test('the start of the complete Quran is reported when nothing was downloaded before it', () async {
      final app = await open(store: _FilesStore(dir.path), ayahs: 1);
      bytes = 100;
      await app.downloads.startQuran(const QuranPlan('ar.alafasy', [], null));
      await app.downloads.quranIdle;
      expect([for (final e in app.sink.named('quran_download')) e['state']], ['running', 'done']);
    });
  });

  group('requests', () {
    late _Sink sink;
    late Analytics a;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'stats_choice': 'told'});
      sink = _Sink();
      a = Analytics(sink: sink, timezone: () async => 'Asia/Karachi');
      await a.start();
    });

    Dio counted(_Adapter adapter) => Dio()
      ..httpClientAdapter = adapter
      ..interceptors.add(a.interceptor);

    /// The app's own Dio, answered by [adapter] and counted, for this test.
    void countApi(_Adapter adapter) {
      final dio = Api.instance.dio, before = dio.httpClientAdapter;
      dio
        ..httpClientAdapter = adapter
        ..interceptors.add(a.interceptor);
      addTearDown(() => dio
        ..httpClientAdapter = before
        ..interceptors.remove(a.interceptor));
    }

    test('calls, failures and the average time are reported for each host', () async {
      final dio = counted(_Adapter((o) async {
        await Future<void>.delayed(Duration(milliseconds: o.uri.path == '/slow' ? 150 : 10));
        if (o.uri.path == '/cut') throw const SocketException('cut');
        return _json({}, status: o.uri.path == '/gone' ? 404 : 200);
      }));
      final watch = Stopwatch()..start();
      await dio.get<dynamic>('https://one.invalid/quick');
      await dio.get<dynamic>('https://one.invalid/slow');
      final took = watch.elapsedMilliseconds;
      await dio.get<dynamic>('https://two.invalid/quick');
      await expectLater(dio.get<dynamic>('https://two.invalid/gone'), throwsA(isA<DioException>()));
      await expectLater(dio.get<dynamic>('https://two.invalid/cut'), throwsA(isA<DioException>()));
      expect(sink.events, isEmpty, reason: 'only when the app is left');

      a.flush();
      final use = sink.named('api_use');
      expect([for (final e in use) (e['api'], e['calls'], e['failed'])], [('one.invalid', 2, 0), ('two.invalid', 3, 2)]);
      // 10 ms and 150 ms, less a millisecond of rounding each; a busy machine
      // makes them longer, never shorter.
      expect(use.first['average_ms'], inInclusiveRange(79, took ~/ 2 + 1));
      expect(sink.answers, [200, 200, 200, 404, null]);

      a.flush();
      expect(sink.named('api_use'), hasLength(2), reason: 'counted from zero again');
    });

    test('each attempt of a request the app repeats is a call', () async {
      countApi(_Adapter((_) => _json({}, status: 503)));
      await expectLater(
          Api.instance.getJson('https://one.invalid/x'), throwsA(isA<NetworkException>().having((e) => e.status, 'status', 503)));
      a.flush();
      expect([for (final e in sink.named('api_use')) (e['calls'], e['failed'])], [(2, 2)]);
    });

    test('the address is given without its query, which still reaches the server', () async {
      final adapter = _Adapter((_) => _json({}));
      await counted(adapter).get<dynamic>('https://one.invalid/v1/verses?page=2', queryParameters: {'words': 'true'});
      expect(sink.requests, [('https://one.invalid/v1/verses', 'GET')]);
      expect(adapter.asked.single.queryParameters, {'page': '2', 'words': 'true'});
    });

    test('audio files are not counted, and arrive whole', () async {
      final adapter = _Adapter((_) => ResponseBody.fromBytes([1, 2, 3], 200));
      final dio = counted(adapter);
      final dir = Directory.systemTemp.createTempSync('ov_bytes');
      addTearDown(() => dir.deleteSync(recursive: true));
      final r = await dio.get<List<int>>('https://files.invalid/1.mp3', options: Options(responseType: ResponseType.bytes));
      await dio.download('https://files.invalid/2.mp3', '${dir.path}/2.mp3');
      a.flush();
      expect(r.data, [1, 2, 3]);
      expect(File('${dir.path}/2.mp3').readAsBytesSync(), [1, 2, 3]);
      expect(adapter.asked, hasLength(2));
      expect(sink.requests, isEmpty);
      expect(sink.events, isEmpty);
    });

    // Downloads asks for the size of audio files with HEAD, one request for
    // each ayah.
    test('asking for the size of audio files is not counted either', () async {
      final adapter = _Adapter((_) => ResponseBody.fromBytes([], 200, headers: {
            Headers.contentLengthHeader: ['16000'],
          }));
      countApi(adapter);
      final lengths = await Downloads(_Repo(MemoryCacheStore(), 5)).ayahDurations('ar.husary', 67);
      a.flush();
      expect(lengths, List.filled(5, 1000));
      expect(adapter.asked, hasLength(5));
      expect(sink.requests, isEmpty);
      expect(sink.events, isEmpty);
    });

    test('nothing is counted when off, also not for later', () async {
      await a.choose(StatsChoice.off);
      final adapter = _Adapter((o) => _json({'ok': true}, status: o.uri.path == '/gone' ? 404 : 200));
      final dio = counted(adapter);
      expect((await dio.get<dynamic>('https://one.invalid/x')).data, {'ok': true});
      await expectLater(dio.get<dynamic>('https://one.invalid/gone'), throwsA(isA<DioException>()));
      await a.choose(StatsChoice.allowed);
      a.flush();
      expect(adapter.asked, hasLength(2));
      expect(sink.requests, isEmpty);
      expect(sink.events, isEmpty);
    });

    test('what was counted before "Delete my data" is not sent after a new yes', () async {
      await counted(_Adapter((_) => _json({}))).get<dynamic>('https://one.invalid/x');
      await a.forgetMe();
      await a.choose(StatsChoice.allowed);
      a.flush();
      expect(sink.named('api_use'), isEmpty);
    });

    /// Everything a caller sees of an answer or an error.
    Future<Map<String, Object?>> seen(Dio dio, String path) async {
      Map<String, Object?> parts(Response<dynamic>? r) => {'status': r?.statusCode, 'data': r?.data, 'headers': r?.headers.map};
      try {
        final r = await dio.get<dynamic>('https://one.invalid$path', options: Options(extra: {'mine': 1}));
        return {...parts(r), 'extra': r.requestOptions.extra};
      } on DioException catch (e) {
        return {...parts(e.response), 'extra': e.requestOptions.extra, 'type': e.type, 'error': e.error, 'message': e.message};
      }
    }

    test('answers and errors reach the caller unchanged', () async {
      const cut = SocketException('cut');
      final adapter = _Adapter((o) => switch (o.uri.path) {
            '/cut' => throw cut,
            '/gone' => _json({'why': 'no such surah'}, status: 404),
            _ => _json({'surah': 67}),
          });
      final plain = Dio()..httpClientAdapter = adapter, dio = counted(adapter);

      final ok = await seen(dio, '/ok');
      expect(ok, await seen(plain, '/ok'));
      expect(ok['data'], {'surah': 67});
      expect(ok['extra'], {'mine': 1}, reason: 'the stopwatch is taken out again');

      final gone = await seen(dio, '/gone');
      expect(gone, await seen(plain, '/gone'));
      expect(gone['status'], 404);
      expect(gone['data'], {'why': 'no such surah'});

      final lost = await seen(dio, '/cut');
      expect(lost, await seen(plain, '/cut'));
      expect(lost['error'], same(cut));
      expect(lost['extra'], {'mine': 1});
      expect(sink.requests, hasLength(3), reason: 'and they were counted');
    });

    test('a request goes through when Firebase cannot time it', () async {
      sink.requestError = StateError('no Performance');
      final r = await counted(_Adapter((_) => _json({'ok': true}))).get<dynamic>('https://one.invalid/x');
      expect(r.data, {'ok': true});
      a.flush();
      expect(sink.named('api_use').single['calls'], 1);
    });
  });

  group('screens', () {
    late _Sink sink;
    final nav = GlobalKey<NavigatorState>();

    Future<void> openApp(WidgetTester t) async {
      final before = Analytics.instance;
      showedTab(0); // the tab outlives a test; [before] is not connected
      SharedPreferences.setMockInitialValues({'stats_choice': 'told'});
      sink = _Sink();
      final a = Analytics.instance = Analytics(sink: sink, timezone: () async => 'Asia/Karachi');
      addTearDown(() => Analytics.instance = before);
      await a.start();
      await t.pumpWidget(MaterialApp(
        navigatorKey: nav,
        navigatorObservers: [a.observer],
        theme: AppTheme.build(Brightness.dark),
        home: const Scaffold(),
      ));
    }

    MaterialPageRoute<void> page(String name) => MaterialPageRoute(settings: RouteSettings(name: name), builder: (_) => const Scaffold());

    Future<void> push(WidgetTester t, String name) async {
      unawaited(nav.currentState!.push(page(name)));
      await t.pumpAndSettle();
    }

    Future<void> pop(WidgetTester t) async {
      nav.currentState!.pop();
      await t.pumpAndSettle();
    }

    /// Opens a dialog, which has no name in this app, and closes it.
    Future<void> dialog(WidgetTester t) async {
      unawaited(showDialog<void>(context: nav.currentContext!, builder: (_) => const AlertDialog(title: Text('Sure?'))));
      await t.pumpAndSettle();
      expect(find.text('Sure?'), findsOneWidget);
      await pop(t);
      expect(find.text('Sure?'), findsNothing);
    }

    testWidgets('a page is reported when it opens, and the one under it when it closes', (t) async {
      await openApp(t);
      expect(sink.screens, ['home']);
      await push(t, 'bookmarks');
      await push(t, 'listen_player');
      expect(sink.screens, ['home', 'bookmarks', 'listen_player']);
      await pop(t);
      await pop(t);
      expect(sink.screens, ['home', 'bookmarks', 'listen_player', 'bookmarks', 'home']);
    });

    testWidgets('a page that takes the place of another is reported', (t) async {
      await openApp(t);
      await push(t, 'playlists');
      await push(t, 'about');
      unawaited(nav.currentState!.pushReplacement(page('playlist_edit')));
      await t.pumpAndSettle();
      expect(sink.screens, ['home', 'playlists', 'about', 'playlist_edit']);
      await pop(t);
      expect(sink.screens.last, 'playlists');
    });

    testWidgets('a sheet is reported by its title, without the surah in it', (t) async {
      await openApp(t);
      await push(t, 'listen_player');
      unawaited(showOvSheet<void>(nav.currentContext!, title: 'Memorise · Al-Mulk', builder: (_) => const Text('loop')));
      await t.pumpAndSettle();
      expect(find.text('loop'), findsOneWidget);
      expect(sink.screens, ['home', 'listen_player', 'sheet Memorise']);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(sink.screens, ['home', 'listen_player', 'sheet Memorise', 'listen_player']);
    });

    testWidgets('a dialog without a name changes nothing', (t) async {
      await openApp(t);
      await push(t, 'bookmarks');
      await dialog(t);
      expect(sink.screens, ['home', 'bookmarks']);
    });

    testWidgets('the first page goes by the tab that shows', (t) async {
      await openApp(t);
      showedTab(3);
      expect(sink.screens, ['home', 'library']);
      await dialog(t);
      expect(sink.screens, ['home', 'library']);
      await push(t, 'playlists');
      await pop(t);
      expect(sink.screens, ['home', 'library', 'playlists', 'library']);
      showedTab(1);
      expect(sink.screens.last, 'surahs');
    });

    // The listening screen is one page with three views, and reports a switch
    // between them itself (listen_screen.dart, _switch).
    testWidgets('closing a dialog goes back to the view that was showing', (t) async {
      await openApp(t);
      await push(t, 'listen_player');
      Analytics.instance.screen('listen_focus');
      await dialog(t);
      expect(sink.screens, ['home', 'listen_player', 'listen_focus']);
    });

    testWidgets('closing a sheet, or a dialog over a sheet, goes back to that view too', (t) async {
      await openApp(t);
      await push(t, 'listen_player');
      Analytics.instance.screen('listen_focus');
      unawaited(showOvSheet<void>(nav.currentContext!, title: 'Speed', builder: (_) => const Text('1x')));
      await t.pumpAndSettle();
      await dialog(t);
      await pop(t);
      expect(sink.screens, ['home', 'listen_player', 'listen_focus', 'sheet Speed', 'listen_focus']);
      // The page opened anew starts with its own view.
      await pop(t);
      await push(t, 'listen_player');
      expect(sink.screens.skip(5), ['home', 'listen_player']);
    });
  });
}
