// Draws the Library board's six phones with the app's fonts into PNG files,
// to compare with Library.dc.html (390×844 logical px at 2×). Skipped unless
// OUT is set:
//
//   OUT=dir flutter test test/library_render_test.dart
//
// The saved surahs are made up here (their sizes are fixtures); the size of
// the whole download and the timings of Maher Al-Muaiqly's surahs are fetched
// (network), as the app does, so the lines that use them show as on a phone.
@Tags(['live'])
@Timeout(Duration(minutes: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/device_storage.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/audio_handler.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/playlists.dart';
import 'package:oneverse/state/reminders.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/screens/download_settings_screen.dart';
import 'package:oneverse/ui/screens/library_reciter_screen.dart';
import 'package:oneverse/ui/sheets.dart' show saveVoiceByDefault;
import 'package:oneverse/ui/shell.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayer extends AudioPlayerPlatform {
  _FakePlayer(super.id);
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();
  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;
  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => _data.stream;
  @override
  Future<LoadResponse> load(LoadRequest r) async => LoadResponse(duration: const Duration(minutes: 30));
  @override
  Future<PlayResponse> play(PlayRequest r) async => PlayResponse();
  @override
  Future<PauseResponse> pause(PauseRequest r) async => PauseResponse();
  @override
  Future<SeekResponse> seek(SeekRequest r) async => SeekResponse();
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
  @override
  Future<AudioPlayerPlatform> init(InitRequest r) async => _FakePlayer(r.id);
  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest r) async => DisposePlayerResponse();
  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(DisposeAllPlayersRequest r) async => DisposeAllPlayersResponse();
}

/// Files kept in a folder of the test's own, so Maher Al-Muaiqly's saved
/// surahs are found on "the phone".
class _Store extends MemoryCacheStore {
  _Store(this.root);
  final String root;
  @override
  String? get filesRoot => root;
}

/// Downloads that save nothing: the complete Quran holds at the surah it
/// starts with, as if it were being fetched.
class _Downloads extends Downloads {
  _Downloads(super.repo) : super(net: NetworkStatus.instance);
  final hold = Completer<void>();
  @override
  Future<DownloadRecord?> download({required int surah, required Reciter reciter, required List<String> translations, Reciter? voice}) async {
    await hold.future;
    return null;
  }
}

const _maher = [1, 18, 32, 36, 55, 56, 59, 67, 78, 112, 113, 114];

class _World {
  late final Settings settings;
  late final QuranRepository repo;
  late final _Downloads downloads;
  late final OfflineSync sync;
  late final ListeningLog log;
  late final Playback pb;

  static Future<_World> create(String root, {bool saved = true, NetKind net = NetKind.unmetered}) async {
    final w = _World();
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final store = _Store(root);
    CacheStore.instance = store;
    w.settings = Settings();
    await w.settings.load();
    final now = DateTime.now();
    w.repo = QuranRepository(store: store)
      ..surahs = [
        for (final j in jsonDecode(await rootBundle.loadString('assets/data/surahs.json')) as List) SurahInfo.fromJson(j as Map<String, dynamic>),
      ];
    w.downloads = _Downloads(w.repo)..quranParallel = 1;
    w.sync = OfflineSync(w.repo);
    w.log = ListeningLog(store: store);
    if (saved) {
      w.settings.update((s) {
        s.bookmarks = [for (var i = 1; i <= 12; i++) Bookmark(67, i, at: now)];
        s.playlists = [
          for (final (i, (name, items, _)) in playlistTemplates.take(3).indexed) Playlist(id: 'p$i', name: name, items: List.of(items)),
        ];
      });
      for (var n = 1; n <= 114; n++) {
        w.downloads.debugAddRecord(DownloadRecord(n, 'ar.alafasy', const ['en.sahih'], null, (1.2 * (1 << 30) / 114).round(), now));
      }
      const ss = 'ov.sudaisshuraimurdu';
      final mine = [for (final n in reciterById(ss).surahs!.toList()..sort()) if (n != 67) n].take(62);
      for (final n in mine) {
        w.downloads.debugAddRecord(DownloadRecord(n, ss, const ['ur.jalandhry'], null, (1.7 * (1 << 30) / 62).round(), now));
      }
      const sizes = [0.8, 24, 7.7, 14, 11.5, 10.5, 13, 7.5, 4.8, 0.3, 0.4, 0.5];
      final maher = reciterById('ar.mahermuaiqly');
      for (final (i, n) in _maher.indexed) {
        w.downloads.debugAddRecord(DownloadRecord(n, maher.id, const ['en.sahih'], null, (sizes[i] * (1 << 20)).round(), now));
        // A file on "the phone", and the recording's real timings, for its length.
        File('$root/audio/${maher.id}/$n.mp3')
          ..createSync(recursive: true)
          ..writeAsBytesSync([0]);
        try {
          await w.repo.timing(maher, n);
        } catch (_) {}
      }
      for (final n in [1, 112, 114]) {
        w.downloads.debugAddRecord(DownloadRecord(n, 'ov.idreesabkar', const ['en.sahih'], null, (31 << 20) ~/ 3, now));
      }
      await w.downloads.init();
      NetworkStatus.instance.debugSet(net);
      unawaited(w.downloads.startQuran(const QuranPlan(ss, ['ur.jalandhry'], null)));
    } else {
      await w.downloads.init();
      NetworkStatus.instance.debugSet(net);
    }
    // The sizes of whole downloads, fetched here: from a screen's build a
    // request would never finish in a widget test. The screens then read
    // them from the cache, as a phone does after the first time.
    final r = w.settings.reciter;
    final v = saveVoiceByDefault(w.settings) && r.hasAyahSync && r.alsoReads == null ? w.settings.translationVoice : null;
    await w.downloads.estimateQuranBytes(r, voice: v);
    for (final id in ['ov.sudaisshuraimurdu', 'ar.mahermuaiqly']) {
      await w.downloads.estimateQuranBytes(reciterById(id));
    }
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    w.pb = Playback(repo: w.repo, settings: w.settings, downloads: w.downloads, log: w.log, sync: w.sync, handler: OvAudioHandler(player));
    return w;
  }

  Widget app(Widget home, GlobalKey key) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider<QuranRepository>.value(value: repo),
          ChangeNotifierProvider<Downloads>.value(value: downloads),
          ChangeNotifierProvider.value(value: sync),
          ChangeNotifierProvider.value(value: log),
          ChangeNotifierProvider.value(value: pb),
          ChangeNotifierProvider.value(value: NetworkStatus.instance),
        ],
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(Brightness.dark),
            darkTheme: AppTheme.build(Brightness.dark),
            themeMode: ThemeMode.dark,
            home: home,
          ),
        ),
      );
}

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifest) {
    final loader = FontLoader(f['family'] as String);
    for (final font in f['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

void main() {
  final out = Platform.environment['OUT'];
  final skip = out == null ? 'Set OUT=dir to draw the screens' : null;
  late Directory files;

  setUpAll(() async {
    if (out == null) return;
    HttpOverrides.global = null;
    JustAudioPlatform.instance = _FakeAudio();
    await _loadFonts();
    await Reminders.instance.init();
    DeviceStorage.freeBytes = () async => (41.2 * (1 << 30)).round();
  });

  setUp(() {
    if (out == null) return;
    files = Directory.systemTemp.createTempSync('ov-library');
  });
  tearDown(() {
    if (out == null) return;
    files.deleteSync(recursive: true);
  });

  Future<void> shoot(WidgetTester t, String name, Widget Function() home,
      {double height = 844, bool saved = true, NetKind net = NetKind.unmetered, double scale = 1, Future<void> Function(WidgetTester t)? prepare}) async {
    t.view.physicalSize = Size(780, height * 2);
    t.view.devicePixelRatio = 2;
    t.view.padding = FakeViewPadding.zero;
    t.view.viewPadding = FakeViewPadding.zero;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final w = (await t.runAsync(() => _World.create(files.path, saved: saved, net: net)))!;
    final key = GlobalKey();
    debugDisableShadows = false;
    try {
      await t.pumpWidget(w.app(home(), key));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await t.pump(const Duration(milliseconds: 100));
      }
      if (prepare != null) {
        await prepare(t);
        for (var i = 0; i < 6; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
          await t.pump(const Duration(milliseconds: 100));
        }
      }
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      await t.pumpWidget(const SizedBox());
      // The Shell's own requests (notices, Home) end or time out.
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
        await t.pump(const Duration(seconds: 20));
      }
    } finally {
      debugDisableShadows = true;
      await t.runAsync(() async {
        final paused = w.downloads.pauseQuran();
        w.downloads.hold.complete();
        await paused;
      });
      w.pb.dispose();
    }
  }

  Future<void> library(WidgetTester t) async {
    goToTab(1);
    goToTab(3);
    await t.pump();
  }

  testWidgets('library tab', skip: skip != null, (t) async {
    await shoot(t, 'library', () => const Shell(), prepare: library);
  });

  testWidgets('library tab, text 1.3', skip: skip != null, (t) async {
    await shoot(t, 'library-1.3x', () => const Shell(), height: 1300, scale: 1.3, prepare: library);
  });

  testWidgets('reciter', skip: skip != null, (t) async {
    await shoot(t, 'library-reciter', () => const LibraryReciterScreen('ar.mahermuaiqly'));
  });

  testWidgets('download settings', skip: skip != null, (t) async {
    await shoot(t, 'library-settings', () => const DownloadSettingsScreen());
  });

  testWidgets('select to remove', skip: skip != null, (t) async {
    await shoot(t, 'library-select', () => const LibraryReciterScreen('ar.mahermuaiqly'), prepare: (t) async {
      await t.tap(find.bySemanticsLabel('Select surahs to remove'));
      await t.pump();
      await t.tap(find.text('Al-Kahf'));
      await t.tap(find.text('As-Sajda'));
      await t.pump();
    });
  });

  testWidgets('empty', skip: skip != null, (t) async {
    await shoot(t, 'library-empty', () => const Shell(), saved: false, prepare: library);
  });

  testWidgets('offline', skip: skip != null, (t) async {
    await shoot(t, 'library-offline', () => const Shell(), net: NetKind.offline, prepare: library);
  });
}
