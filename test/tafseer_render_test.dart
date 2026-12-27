// Draws the Tafseer board's phones with the app's fonts, real Quran text and
// the real Quran.com tafseer into PNG files, to compare with the board
// (390×844 logical px at 2×). Skipped unless OUT is set:
//
//   OUT=dir flutter test test/tafseer_render_test.dart
//
// The Quran text, translations and tafseer are fetched once (network) and
// kept in OUT/data; the audio player is a fake that holds still.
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
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/data/tafsir.dart';
import 'package:oneverse/state/audio_handler.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/reminders.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/listen/listen_screen.dart';
import 'package:oneverse/ui/study.dart';
import 'package:oneverse/ui/tafseer_sheet.dart';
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
final _tr = <String, List<String>>{};

/// The tafseer the board shows, by "book s:a".
const _tafsirs = ['169 67:2', '159 67:2', '169 2:28'];

/// Fetches (once) and keeps the text of [surahs] and the tafseer in [dir].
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
  for (final k in _tafsirs) {
    final [book, at] = k.split(' ');
    final [s, a] = at.split(':');
    final f = File('$dir/tafsir_${book}_${s}_$a.json');
    if (!f.existsSync()) {
      final key = QuranRepository.tafsirKey(int.parse(book), int.parse(s), int.parse(a));
      await live.tafsir(int.parse(book), int.parse(s), int.parse(a));
      f.writeAsStringSync(jsonEncode((await live.store.read(key))!.data));
    }
  }
}

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-render';
}

/// The app's repository on the fetched text; the tafseer goes through the
/// app's own cache and reading. [hold] keeps the tafseer loading; [fail]
/// makes it fail.
class _Repo extends QuranRepository {
  _Repo(CacheStore store) : super(store: store) {
    surahs = _surahs;
  }

  bool hold = false;
  NetworkException? fail;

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
  Future<TafsirEntry> tafsir(int book, int n, int a) {
    if (hold) return Completer<TafsirEntry>().future;
    if (fail != null) return Future.error(fail!);
    return super.tafsir(book, n, a);
  }

  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async => null;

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

  static Future<_World> create(String dir, {required String translationId, required int book, List<Bookmark> bookmarks = const []}) async {
    final w = _World();
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final store = _FilesStore();
    CacheStore.instance = store;
    w.settings = Settings();
    await w.settings.load();
    w.settings.update((s) {
      s.reciterId = 'ar.alafasy';
      s.translationId = translationId;
      s.tafsirId = book;
      s.bookmarks = List.of(bookmarks);
    });
    w.repo = _Repo(store);
    for (final k in _tafsirs) {
      final [b, at] = k.split(' ');
      final [s, a] = at.split(':');
      await store.write(QuranRepository.tafsirKey(int.parse(b), int.parse(s), int.parse(a)),
          jsonDecode(File('$dir/tafsir_${b}_${s}_$a.json').readAsStringSync()));
    }
    w.downloads = Downloads(w.repo);
    w.sync = OfflineSync(w.repo);
    w.log = ListeningLog(store: store);
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    w.pb = Playback(repo: w.repo, settings: w.settings, downloads: w.downloads, log: w.log, sync: w.sync, handler: OvAudioHandler(player));
    NetworkStatus.instance.debugSet(NetKind.metered);
    await w.pb.play(67, startAyah: 2);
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
    await _prefetch('$out/data', [67, 2, 13, 56], ['en.sahih', 'ur.jalandhry']);
    await Reminders.instance.init();
  });

  /// Draws [home] (the player when null, with the tafseer over it) into
  /// [name].png. [prepare] runs after the screen is up.
  Future<void> shoot(WidgetTester t, String name,
      {Widget? home,
      String translation = 'en.sahih',
      int book = 169,
      double scale = 1,
      List<Bookmark> bookmarks = const [],
      void Function(_World w)? before,
      Future<void> Function(WidgetTester t, _World w)? prepare}) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    t.view.padding = const FakeViewPadding(top: 94, bottom: 68);
    t.view.viewPadding = const FakeViewPadding(top: 94, bottom: 68);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final w = (await t.runAsync(() => _World.create('$out/data', translationId: translation, book: book, bookmarks: bookmarks)))!;
    before?.call(w);
    final key = GlobalKey();
    debugDisableShadows = false;
    try {
      await t.pumpWidget(w.app(home ?? const ListenScreen(), key));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      if (home == null) {
        unawaited(showTafsirSheet(t.element(find.byType(ListenScreen)), 67, 2));
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }
      if (prepare != null) {
        await prepare(t, w);
        for (var i = 0; i < 12; i++) {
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
      await t.pump(const Duration(seconds: 1));
    } finally {
      debugDisableShadows = true;
      await t.runAsync(w.dispose);
    }
  }

  Future<void> full(WidgetTester t) async {
    await t.tap(find.byTooltip('Open full height'));
    await t.pump(const Duration(milliseconds: 500));
  }

  /// Scrolls the commentary until [text] is near the top.
  Future<void> scrollTo(WidgetTester t, Finder text) async {
    await t.scrollUntilVisible(text, 120, scrollable: find.descendant(of: find.byType(TafsirSheet), matching: find.byType(Scrollable)).last);
    await t.pump(const Duration(milliseconds: 200));
    final box = t.getRect(text);
    final list = t.getRect(find.descendant(of: find.byType(TafsirSheet), matching: find.byType(Scrollable)).last);
    await t.drag(find.descendant(of: find.byType(TafsirSheet), matching: find.byType(Scrollable)).last, Offset(0, -(box.top - list.top - 8)));
    await t.pump(const Duration(milliseconds: 600));
  }

  /// Chooses the couplet's two lines, as the board.
  Future<void> chooseCouplet(WidgetTester t) async {
    final first = find.text('موت اِک زندگی کا وقفہ ہے');
    final second = find.text('یعنی آگے چلیں گے دم لے کر');
    await scrollTo(t, find.textContaining('زندگی کے اس تسلسل'));
    final g = await t.startGesture(t.getTopRight(first) + const Offset(-4, 14));
    await t.pump(const Duration(milliseconds: 700));
    await g.moveTo(t.getBottomLeft(second) + const Offset(4, -14));
    await t.pump();
    await g.up();
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('half open', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-1-half-open');
  });

  testWidgets('full height, Urdu', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-2-full-height', translation: 'ur.jalandhry', book: 159, prepare: (t, w) async {
      await full(t);
      await scrollTo(t, find.textContaining('انسان کی دنیوی زندگی ‘ موت'));
    });
  });

  testWidgets('full height, the start', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-2b-full-height-start', translation: 'ur.jalandhry', book: 159, prepare: (t, w) async => full(t));
  });

  testWidgets('selection', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-3-selection', translation: 'ur.jalandhry', book: 159, prepare: (t, w) async {
      await full(t);
      await chooseCouplet(t);
    });
  });

  testWidgets('note', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-3b-note', translation: 'ur.jalandhry', book: 159, prepare: (t, w) async {
      await full(t);
      await chooseCouplet(t);
      await t.tap(find.text('Note'));
      await t.pump(const Duration(milliseconds: 400));
      // As the board: the box without the keyboard.
      FocusManager.instance.primaryFocus?.unfocus();
    });
  });

  testWidgets('saved toast', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-3c-saved', translation: 'ur.jalandhry', book: 159, prepare: (t, w) async {
      await full(t);
      await chooseCouplet(t);
      await t.tap(find.text('Save'));
      await t.pump(const Duration(milliseconds: 300));
    });
  });

  testWidgets('book picker', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-4-book-picker', translation: 'ur.jalandhry', book: 159, prepare: (t, w) async {
      await t.tap(find.bySemanticsLabel(RegExp('^Tafseer book:')));
      await t.pump(const Duration(milliseconds: 500));
    });
  });

  testWidgets('bookmarks', skip: skip != null, (t) async {
    final now = DateTime.now();
    await shoot(t, 'tafseer-5-bookmarks',
        home: const BookmarksScreen(),
        bookmarks: [
          Bookmark(67, 2, book: 159, lines: 'موت اِک زندگی کا وقفہ ہے\nیعنی آگے چلیں گے دم لے کر', note: 'Remember this when someone we love passes away.', at: now),
          Bookmark(67, 2, at: now.subtract(const Duration(minutes: 30))),
          Bookmark(2, 28, book: 169, at: now.subtract(const Duration(days: 1))),
          Bookmark(13, 28, at: now.subtract(const Duration(days: 2))),
        ]);
  });

  testWidgets('loading', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-6-loading', before: (w) => w.repo.hold = true);
  });

  testWidgets('offline', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-7-offline', before: (w) => w.repo.fail = const NetworkException('offline', offline: true));
  });

  testWidgets('error', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-8-error', before: (w) => w.repo.fail = const NetworkException('server', status: 503));
  });

  testWidgets('full height at text 1.3', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-9-full-height-text-1.3', translation: 'ur.jalandhry', book: 159, scale: 1.3, prepare: (t, w) async => full(t));
  });

  testWidgets('half open at text 1.3', skip: skip != null, (t) async {
    await shoot(t, 'tafseer-9b-half-open-text-1.3', scale: 1.3);
  });
}
