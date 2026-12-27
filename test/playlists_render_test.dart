// Draws the Playlists screens with the app's fonts and real Quran data into
// PNG files, to compare with the Playlists board (390×844 logical px at 2×).
// Skipped unless OUT is set:
//
//   OUT=dir flutter test test/playlists_render_test.dart
//
// Lengths and sizes are real: the ayah timings and file sizes come from the
// network, as in the app. The surah text is fetched once and kept in OUT/data.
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
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/audio_handler.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/playlist_facts.dart';
import 'package:oneverse/state/playlists.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/playlist_add_sheet.dart';
import 'package:oneverse/ui/playlist_screen.dart';
import 'package:oneverse/ui/playlists_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------- fake audio

/// A player that loads anything at once and stays where it is put: the
/// position does not run on while the test draws.
class _FakePlayer extends AudioPlayerPlatform {
  _FakePlayer(super.id);
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();
  int index = 0;
  Duration pos = Duration.zero;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;
  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => _data.stream;

  void _emit() => _events.add(PlaybackEventMessage(
        processingState: ProcessingStateMessage.ready,
        updateTime: DateTime.now(),
        updatePosition: pos,
        bufferedPosition: pos,
        duration: const Duration(minutes: 30),
        icyMetadata: null,
        currentIndex: index,
        androidAudioSessionId: null,
      ));

  @override
  Future<LoadResponse> load(LoadRequest r) async {
    index = r.initialIndex ?? 0;
    pos = r.initialPosition ?? Duration.zero;
    _emit();
    return LoadResponse(duration: const Duration(minutes: 30));
  }

  @override
  Future<PlayResponse> play(PlayRequest r) async {
    _data.add(PlayerDataMessage(playing: true));
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest r) async {
    _data.add(PlayerDataMessage(playing: false));
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest r) async {
    index = r.index ?? index;
    pos = r.position ?? Duration.zero;
    _emit();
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
  @override
  Future<AudioPlayerPlatform> init(InitRequest r) async => _FakePlayer(r.id);
  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest r) async => DisposePlayerResponse();
  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(DisposeAllPlayersRequest r) async => DisposeAllPlayersResponse();
}

// ---------------------------------------------------------------- Quran data

final _words = <int, List<VerseText>>{};

/// Fetches (once) and keeps the words of [surahs] in [dir].
Future<void> _prefetch(String dir, List<int> surahs) async {
  Directory(dir).createSync(recursive: true);
  final live = QuranRepository(store: MemoryCacheStore());
  live.surahs = _surahs;
  for (final n in surahs) {
    final f = File('$dir/words_$n.json');
    if (!f.existsSync()) {
      final v = await live.words(n);
      f.writeAsStringSync(jsonEncode([for (final x in v) x.toJson()]));
    }
    _words[n] = [for (final j in jsonDecode(f.readAsStringSync()) as List) VerseText.fromJson(Map<String, dynamic>.from(j as Map))];
  }
}

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-render';
}

/// The app's repository with the text kept on disk; timings come from the
/// network as in the app.
class _Repo extends QuranRepository {
  _Repo(CacheStore store) : super(store: store) {
    surahs = _surahs;
  }

  @override
  Future<void> init() async {}
  @override
  Future<void> loadProfiles() async {}
  @override
  Future<void> loadTranslationList() async {}

  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async => _words[n] ?? (throw StateError('surah $n not fetched'));

  @override
  Future<List<String>> translation(String edition, int n, {bool force = false}) async => [for (final _ in _words[n] ?? const []) ''];
}

late List<SurahInfo> _surahs;

/// As on the board: Before sleep (saved from the ready list, with the last
/// three surahs three times), Memorise Al-Mulk in six parts, and For the kids,
/// saved offline.
List<Playlist> _lists() => [
      Playlist(id: 'sleep', name: 'Before sleep', ready: 'sleep', repeat: true, remind: true, remindAt: 22 * 60 + 30, items: [
        const PlaylistItem(67, 1, 30),
        const PlaylistItem(32, 1, 30),
        const PlaylistItem(2, 285, 286),
        for (final n in [112, 113, 114]) PlaylistItem(n, 1, _surahs[n - 1].ayahs, reps: 3),
      ]),
      Playlist(id: 'mulk', name: 'Memorise Al-Mulk', remind: true, remindAt: 6 * 60 + 15, days: {1, 2, 3, 4, 5}, items: [
        for (var a = 1; a <= 30; a += 5) PlaylistItem(67, a, a + 4, reps: 5),
      ]),
      Playlist(id: 'kids', name: 'For the kids', items: [for (var n = 105; n <= 114; n++) PlaylistItem(n, 1, _surahs[n - 1].ayahs)]),
    ];

class _World {
  late final Settings settings;
  late final _Repo repo;
  late final Downloads downloads;
  late final OfflineSync sync;
  late final ListeningLog log;
  late final Playback pb;

  static Future<_World> create({bool lists = true}) async {
    final w = _World();
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final store = _FilesStore();
    CacheStore.instance = store;
    w.settings = Settings();
    await w.settings.load();
    w.settings.update((s) {
      s.reciterId = 'ar.alafasy';
      if (lists) s.playlists = _lists();
    });
    w.repo = _Repo(store);
    w.downloads = Downloads(w.repo);
    w.sync = OfflineSync(w.repo);
    w.log = ListeningLog(store: store);
    if (lists) {
      // For the kids is on the phone (what each file weighs is not shown).
      for (var n = 105; n <= 114; n++) {
        w.downloads.debugAddRecord(DownloadRecord(n, 'ar.alafasy', const ['en.sahih'], null, 1 << 20, DateTime.now()));
      }
    }
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    w.pb = Playback(repo: w.repo, settings: w.settings, downloads: w.downloads, log: w.log, sync: w.sync, handler: OvAudioHandler(player));
    return w;
  }

  /// [list] plays from item [index], at [ayah] of it.
  Future<void> playing(Playlist list, {int index = 0, int? ayah}) async {
    NetworkStatus.instance.debugSet(NetKind.metered);
    await pb.playPlaylist(list, index: index);
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    if (ayah != null) await pb.seekToAyah(ayah, autoplay: true);
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    NetworkStatus.instance.debugSet(NetKind.unmetered);
  }

  /// Asks the network for every list's lengths and sizes, as the screens
  /// would, and waits for the answers (up to a minute), so the frames show
  /// them.
  Future<void> warm() async {
    final facts = PlaylistFacts.of(downloads, settings, pb);
    final all = [...settings.playlists, for (final r in readyLists) ReadyPlaylists.of(settings.prefs).list(r)];
    bool known() {
      var done = true;
      for (final p in all) {
        if (facts.totalMs(p) == null) done = false;
        final o = facts.offline(p);
        if (o.saved < o.count && o.leftBytes == null) done = false;
      }
      return done;
    }

    for (var i = 0; i < 120 && !known(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  Future<void> dispose() async {
    pb.dispose();
    await log.flush();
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

// ---------------------------------------------------------------- the frames

void main() {
  final out = Platform.environment['OUT'];
  final skip = out == null ? 'Set OUT=dir to draw the screens' : null;

  setUpAll(() async {
    if (out == null) return;
    HttpOverrides.global = null;
    JustAudioPlatform.instance = _FakeAudio();
    await _loadFonts();
    _surahs = [
      for (final j in jsonDecode(await rootBundle.loadString('assets/data/surahs.json')) as List) SurahInfo.fromJson(j as Map<String, dynamic>),
    ];
    await _prefetch('$out/data', [18, 67]);
  });

  /// Draws [home] at 390×[height] into [name].png. [before] runs before the
  /// screen is up (what plays); [prepare] after it (taps, sheets).
  Future<void> shoot(WidgetTester t, String name, Widget Function() home,
      {double height = 844,
      double scale = 1,
      bool lists = true,
      Future<void> Function(_World w)? before,
      Future<void> Function(WidgetTester t, _World w)? prepare}) async {
    t.view.physicalSize = Size(780, height * 2);
    t.view.devicePixelRatio = 2;
    t.view.padding = FakeViewPadding.zero;
    t.view.viewPadding = FakeViewPadding.zero;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final w = (await t.runAsync(() => _World.create(lists: lists)))!;
    if (before != null) await t.runAsync(() => before(w));
    await t.runAsync(w.warm);
    final key = GlobalKey();
    debugDisableShadows = false;
    try {
      await t.pumpWidget(w.app(home(), key));
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
      if (prepare != null) {
        await prepare(t, w);
        for (var i = 0; i < 12; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await t.pump(const Duration(milliseconds: 100));
        }
      }
      await t.pump();
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      await t.pumpWidget(const SizedBox());
      // The network's idle connections close.
      await t.pump(const Duration(seconds: 20));
    } finally {
      debugDisableShadows = true;
      await t.runAsync(w.dispose);
    }
  }

  Future<void> friday(_World w) => w.playing(ReadyPlaylists.of(w.settings.prefs).list(readyListById('friday')!), ayah: 10);
  Future<void> sleep(_World w) => w.playing(w.settings.playlistById('sleep')!);

  /// The Add sheet of Before sleep, over its page.
  Future<void> addSheet(WidgetTester t, _World w) async {
    unawaited(showAddSheet(t.element(find.byType(PlaylistScreen)), 'sleep'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('playlists', skip: skip != null, (t) async {
    await shoot(t, 'playlists', () => const PlaylistsScreen(), before: friday);
  });

  testWidgets('playlists, whole page', skip: skip != null, (t) async {
    await shoot(t, 'playlists-tall', () => const PlaylistsScreen(), height: 1100, before: friday);
  });

  testWidgets('playlists, text 1.3', skip: skip != null, (t) async {
    await shoot(t, 'playlists-1.3x', () => const PlaylistsScreen(), height: 1300, scale: 1.3, before: friday);
  });

  testWidgets('one playlist', skip: skip != null, (t) async {
    await shoot(t, 'playlist', () => const PlaylistScreen(id: 'sleep'), before: sleep);
  });

  testWidgets('one playlist, whole page', skip: skip != null, (t) async {
    await shoot(t, 'playlist-tall', () => const PlaylistScreen(id: 'sleep'), height: 1100, before: sleep);
  });

  testWidgets('one playlist, text 1.3', skip: skip != null, (t) async {
    await shoot(t, 'playlist-1.3x', () => const PlaylistScreen(id: 'sleep'), height: 1300, scale: 1.3, before: sleep);
  });

  testWidgets('one playlist, swiped to remove', skip: skip != null, (t) async {
    await shoot(t, 'playlist-swipe', () => const PlaylistScreen(id: 'sleep'), height: 1100, before: sleep, prepare: (t, w) async {
      final g = await t.startGesture(t.getCenter(find.text('Al-Falaq')));
      await g.moveBy(const Offset(-40, 0));
      await t.pump();
      await g.moveBy(const Offset(-80, 0));
      await t.pump(const Duration(milliseconds: 100));
      // Held there, as on the board; the gesture ends with the test.
    });
  });

  testWidgets('one playlist, removed with Undo', skip: skip != null, (t) async {
    await shoot(t, 'playlist-undo', () => const PlaylistScreen(id: 'sleep'), before: sleep, prepare: (t, w) async {
      await t.drag(find.text('Al-Falaq'), const Offset(-500, 0));
      await t.pumpAndSettle();
    });
  });

  testWidgets('a ready list', skip: skip != null, (t) async {
    await shoot(t, 'ready-list', () => const PlaylistScreen(id: 'ready:juzamma'), height: 1100);
  });

  testWidgets('add sheet', skip: skip != null, (t) async {
    await shoot(t, 'add-sheet', () => const PlaylistScreen(id: 'sleep'), before: friday, prepare: (t, w) async {
      await addSheet(t, w);
      Finder sheet(Finder f) => find.descendant(of: find.byType(BottomSheet), matching: f);
      await t.tap(sheet(find.text('Al-Faatiha')));
      await t.pump();
      await t.tap(sheet(find.text('Al-Baqara')));
      await t.pump();
      await t.tap(find.bySemanticsLabel('Choose ayahs of Al-Baqara'));
      await t.pump(const Duration(milliseconds: 300));
      final wheels = find.byType(ListWheelScrollView);
      for (final i in [0, 1]) {
        (t.widget<ListWheelScrollView>(wheels.at(i)).controller! as FixedExtentScrollController).jumpToItem(254);
        await t.pump();
      }
      await t.pump(const Duration(milliseconds: 300));
    });
  });

  testWidgets('add sheet, playing now added', skip: skip != null, (t) async {
    await shoot(t, 'add-sheet-added', () => const PlaylistScreen(id: 'sleep'), before: friday, prepare: (t, w) async {
      await addSheet(t, w);
      await t.tap(find.bySemanticsLabel(RegExp('^Add Al-Kahf')));
      await t.pump();
    });
  });

  testWidgets('add sheet, nothing found', skip: skip != null, (t) async {
    await shoot(t, 'empty-search', () => const PlaylistScreen(id: 'sleep'), prepare: (t, w) async {
      await addSheet(t, w);
      await t.enterText(find.byType(TextField), 'tahajjud');
      await t.pump();
    });
  });

  testWidgets('no lists yet', skip: skip != null, (t) async {
    await shoot(t, 'empty-lists', () => const PlaylistsScreen(), lists: false);
  });

  testWidgets('a new list', skip: skip != null, (t) async {
    await shoot(t, 'empty-new', () => const PlaylistScreen(id: 'new'), before: (w) async => w.settings.savePlaylist(Playlist(id: 'new', name: 'My playlist')));
  });
}
