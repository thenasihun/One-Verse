// Draws the main screens with the app's fonts and real Quran text into PNG
// files, to compare with the design boards (390×844 logical px at 2×, as the
// boards are rendered). Skipped unless OUT is set:
//
//   OUT=dir flutter test test/screens_render_test.dart
//
// The Quran text and translations are fetched once (network) and kept in
// OUT/data; the audio player is a fake that holds still where it is put, so a
// chosen word stays lit.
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
import 'package:oneverse/data/recommend.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/audio_handler.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/reminders.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/listen/listen_screen.dart';
import 'package:oneverse/ui/share_studio.dart';
import 'package:oneverse/ui/shell.dart';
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

/// Every word lasts this long in the made-up timings, so the word lit does
/// not move while a frame is drawn.
const _wordMs = 2000;

final _words = <int, List<VerseText>>{};
final _tr = <String, List<String>>{};

/// Fetches (once) and keeps the text of [surahs] in [dir].
Future<void> _prefetch(String dir, List<int> surahs, List<String> editions) async {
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
    for (final e in editions) {
      final t = File('$dir/tr_${e}_$n.json');
      if (!t.existsSync()) t.writeAsStringSync(jsonEncode(await live.translation(e, n)));
      _tr['$e|$n'] = List<String>.from(jsonDecode(t.readAsStringSync()) as List);
    }
  }
}

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-render';
}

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
  Future<List<String>> translation(String edition, int n, {bool force = false}) async =>
      _tr['$edition|$n'] ?? (throw StateError('$edition $n not fetched'));

  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async {
    if (!r.hasWordSync) return super.timing(r, n, force: force);
    var t = 3000;
    return SurahTiming('https://example.invalid/${r.id}/$n.mp3', [
      for (final v in _words[n]!)
        () {
          final from = t;
          final segments = <List<int>>[];
          for (var w = 1; w <= v.wordCount; w++) {
            segments.add([w, t, t + _wordMs - 50]);
            t += _wordMs;
          }
          t += 400;
          return AyahTiming(from, t, segments);
        }(),
    ]);
  }

  @override
  Future<List<String>> ayahAudio(String edition, int n) async =>
      [for (var a = 1; a <= surah(n).ayahs; a++) 'https://example.invalid/$edition/$n/$a.mp3'];
}

late List<SurahInfo> _surahs;

class _World {
  late final Settings settings;
  late final _Repo repo;
  late final Downloads downloads;
  late final OfflineSync sync;
  late final ListeningLog log;
  late final Playback pb;

  static Future<_World> create({String reciterId = 'ar.alafasy', String translationId = 'en.sahih', int surah = 67, int ayah = 2}) async {
    final w = _World();
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final store = _FilesStore();
    CacheStore.instance = store;
    w.settings = Settings();
    await w.settings.load();
    w.settings.update((s) {
      s.reciterId = reciterId;
      s.translationId = translationId;
      // As on the board: Al-Mulk, Ya-Sin, Ar-Rahman (the last added shows first).
      s.favSurahs = [55, 36, 67];
    });
    w.repo = _Repo(store);
    w.downloads = Downloads(w.repo);
    w.sync = OfflineSync(w.repo);
    w.log = ListeningLog(store: store);
    // 12 minutes today, a five-day streak.
    final now = DateTime.now();
    for (var i = 0; i < 5; i++) {
      w.log.add(i == 0 ? 12 * 60 : 25 * 60, reciterId: reciterId, surah: 67, at: DateTime(now.year, now.month, now.day - i, 7));
    }
    w.downloads.debugAddRecord(DownloadRecord(surah, reciterId, [translationId], null, 6 << 20, now));
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    w.pb = Playback(repo: w.repo, settings: w.settings, downloads: w.downloads, log: w.log, sync: w.sync, handler: OvAudioHandler(player));
    NetworkStatus.instance.debugSet(NetKind.metered);
    await w.pb.play(surah, startAyah: ayah);
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    return w;
  }

  Future<void> dispose() async {
    pb.dispose();
    await log.flush();
  }

  Widget app(Widget home, GlobalKey key) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider<QuranRepository>.value(value: repo),
          ChangeNotifierProvider.value(value: downloads),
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
    final (votd, _) = const Recommender().verseOfTheDay(DateTime.now());
    await _prefetch('$out/data', {67, 13, votd}.toList(), ['en.sahih', 'ur.jalandhry']);
    await Reminders.instance.init();
  });

  /// Draws [home] at 390×[height] into [name].png. [prepare] runs after the
  /// screen is up (taps, scrolls).
  Future<void> shoot(WidgetTester t, String name, Widget Function() home,
      {double height = 844, Future<void> Function(WidgetTester t, _World w)? prepare, int surah = 67, int ayah = 2, int? word = 4, String translation = 'en.sahih'}) async {
    t.view.physicalSize = Size(780, height * 2);
    t.view.devicePixelRatio = 2;
    t.view.padding = FakeViewPadding.zero;
    t.view.viewPadding = FakeViewPadding.zero;
    addTearDown(t.view.reset);
    final w = (await t.runAsync(() => _World.create(surah: surah, ayah: ayah, translationId: translation)))!;
    final key = GlobalKey();
    // Real, blurred shadows, as on a phone; tests draw them hard by default.
    debugDisableShadows = false;
    try {
      await t.pumpWidget(w.app(home(), key));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      if (prepare != null) {
        await prepare(t, w);
        // Let the taps' ink fade.
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }
      if (word != null && w.pb.timing != null) {
        // The word lit, as on the board.
        final count = w.pb.verse?.wordCount ?? 1;
        await t.runAsync(() => w.pb.seekWithinAyah(((word * _wordMs + _wordMs / 2) / (count * _wordMs + 400)).clamp(0.0, 0.99)));
      }
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
      await t.runAsync(() async {
        await precacheImage(const AssetImage('assets/images/logo.png'), key.currentContext!);
      });
      await t.pump();
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    } finally {
      debugDisableShadows = true;
      await t.runAsync(w.dispose);
    }
  }

  testWidgets('home', skip: skip != null, (t) async {
    await shoot(t, 'home', () => const Shell(), prepare: (t, w) async {
      goToTab(1);
      goToTab(0);
      await t.pump();
    });
  });

  testWidgets('home, whole page', skip: skip != null, (t) async {
    await shoot(t, 'home-tall', () => const Shell(), height: 1840, prepare: (t, w) async {
      goToTab(1);
      goToTab(0);
      await t.pump();
    });
  });

  testWidgets('ayah list', skip: skip != null, (t) async {
    await shoot(t, 'ayah-list', () => const ListenScreen(view: ListenView.list, surah: 67));
  });

  testWidgets('ayah list, top', skip: skip != null, (t) async {
    // As the board: the list at its top, the Bismillah and ayah 1 above the
    // ayah playing.
    await shoot(t, 'ayah-list-top', () => const ListenScreen(view: ListenView.list, surah: 67), prepare: (t, w) async {
      await t.drag(find.byType(Scrollable).last, const Offset(0, 1600));
      await t.pump(const Duration(milliseconds: 600));
    });
  });

  testWidgets('ayah list, menu', skip: skip != null, (t) async {
    // Report only: the menu is another file's. Opened on ayah 2, as the board.
    await shoot(t, 'ayah-list-menu', () => const ListenScreen(view: ListenView.list, surah: 67), prepare: (t, w) async {
      await t.drag(find.byType(Scrollable).last, const Offset(0, 1600));
      await t.pump(const Duration(milliseconds: 600));
      await t.tap(find.byTooltip('Ayah 2 actions'));
      await t.pump(const Duration(milliseconds: 400));
    });
  });

  testWidgets('focus', skip: skip != null, (t) async {
    await shoot(t, 'focus', () => const ListenScreen(view: ListenView.focus));
  });

  testWidgets('studio: background', skip: skip != null, (t) async {
    await shoot(t, 'studio-background', () => const ShareStudio(surah: 13, ayah: 28), surah: 13, ayah: 28, word: null);
  });

  testWidgets('studio: size', skip: skip != null, (t) async {
    await shoot(t, 'studio-size', () => const ShareStudio(surah: 13, ayah: 28), surah: 13, ayah: 28, word: null, translation: 'ur.jalandhry',
        prepare: (t, w) async {
      await t.tap(find.bySemanticsLabel('Colour Sand'));
      await t.pump();
      await t.tap(find.text('Size').last);
      await t.pump();
      await t.tap(find.bySemanticsLabel('Post 4:5'));
      await t.pump(const Duration(milliseconds: 300));
    });
  });

  testWidgets('studio: video', skip: skip != null, (t) async {
    await shoot(t, 'studio-video', () => const ShareStudio(surah: 13, ayah: 28), surah: 13, ayah: 28, word: null, prepare: (t, w) async {
      await t.tap(find.bySemanticsLabel('Colour Midnight gold'));
      await t.pump();
      await t.tap(find.text('Video').first);
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text('Arabic + meaning'));
      await t.pump(const Duration(milliseconds: 300));
    });
  });

  // The five parts of Style, as on the board (StudioStyleBox).
  for (final (name, steps) in <(String, List<Object>)>[
    ('place', ['Apart']),
    ('size', <Object>[]),
    ('colour', ['Colour', 'Navy ayah', 'Strong']),
    ('box', ['Box', 'Cream box']),
    ('backdrop', ['Backdrop', 'Black', -0.35]),
  ]) {
    testWidgets('studio: style, $name', skip: skip != null, (t) async {
      await shoot(t, 'studio-style-$name', () => const ShareStudio(surah: 13, ayah: 28), surah: 13, ayah: 28, word: null, prepare: (t, w) async {
        await t.tap(find.text('Style'));
        await t.pump(const Duration(milliseconds: 300));
        if (name == 'size') await t.tap(find.text('Size').first);
        for (final step in steps) {
          if (step is double) {
            await t.drag(find.byType(Slider), Offset(step * t.getSize(find.byType(Slider)).width, 0));
          } else {
            final label = find.bySemanticsLabel(step as String);
            final f = label.evaluate().isNotEmpty && find.text(step).evaluate().isEmpty ? label : find.text(step).last;
            await t.ensureVisible(f);
            await t.tap(f);
          }
          await t.pump(const Duration(milliseconds: 300));
        }
      });
    });
  }

  testWidgets('share cards', skip: skip != null, (t) async {
    t.view.physicalSize = const Size(1080, 1920);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final repo = _Repo(MemoryCacheStore());
    final v = _words[13]![27];
    final cases = [
      ('card-story', CardStyle.emerald, CardSize.story, 'en.sahih', -2),
      ('card-post', CardStyle.sand, CardSize.post, 'ur.jalandhry', -2),
      ('card-square', CardStyle.night, CardSize.square, null, -2),
      ('card-video', CardStyle.midnightGold, CardSize.story, 'en.sahih', 5),
    ];
    for (final (name, style, size, tr, hl) in cases) {
      final key = GlobalKey();
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.build(Brightness.dark),
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: ShareCard(
              info: repo.surah(13),
              verses: [v],
              translations: tr == null ? null : [_tr['$tr|13']![27]],
              edition: repo.translationById(tr ?? 'en.sahih'),
              script: QuranScript.hafs,
              style: style,
              size: size,
              reciter: 'Mishary Alafasy',
              highlight: hl,
            ),
          ),
        ),
      ));
      await t.runAsync(() async {
        await precacheImage(const AssetImage('assets/images/logo.png'), key.currentContext!);
      });
      await t.pump();
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
    }
  });
}
