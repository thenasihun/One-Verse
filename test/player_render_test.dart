// Draws the Player screen with the app's real fonts, at a 390×844 phone
// (and the small and large phones the band must hold on), and fails on any
// Flutter error: overflow, unbounded constraints, errors in build.
//
// With OUT set, each case is also written to OUT/<name>.png at 2×, the
// scale of the design boards, to compare with them:
// `OUT=dir flutter test test/player_render_test.dart`
//
// No network: the words and meaning of Al-Mulk 1–2 are written out here, the
// other ayahs reuse them, the word timings are made up and the audio player
// is a fake.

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
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/listen/ayah_seek.dart';
import 'package:oneverse/ui/listen/listen_screen.dart';
import 'package:oneverse/ui/widgets/surah_band.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------- fake audio

const _audioLength = Duration(minutes: 7, seconds: 23);

class _FakePlayer extends AudioPlayerPlatform {
  _FakePlayer(super.id);
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();
  int index = 0;
  Duration pos = Duration.zero;
  ProcessingStateMessage state = ProcessingStateMessage.idle;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;
  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => _data.stream;

  void _emit() => _events.add(PlaybackEventMessage(
        processingState: state,
        updateTime: DateTime.now(),
        updatePosition: pos,
        bufferedPosition: pos,
        duration: length,
        icyMetadata: null,
        currentIndex: index,
        androidAudioSessionId: null,
      ));

  Duration length = _audioLength;
  List<Duration> lengths = const [];

  /// One ayah's file lasts seconds, a whole surah minutes, a clip of the
  /// surah as long as the clip.
  static Duration _lengthOf(AudioSourceMessage m) {
    if (m is ClippingAudioSourceMessage && m.start != null && m.end != null) return m.end! - m.start!;
    final uri = m is UriAudioSourceMessage ? m.uri : '';
    final ayah = RegExp(r'/\d+/(\d+)\.mp3$').firstMatch(uri);
    return ayah != null ? Duration(milliseconds: 5000 + int.parse(ayah[1]!) * 1700 % 6000) : _audioLength;
  }

  void _pick() => length = index < lengths.length ? lengths[index] : _audioLength;

  @override
  Future<LoadResponse> load(LoadRequest r) async {
    index = r.initialIndex ?? 0;
    pos = r.initialPosition ?? Duration.zero;
    state = ProcessingStateMessage.ready;
    final m = r.audioSourceMessage;
    lengths = [for (final c in m is ConcatenatingAudioSourceMessage ? m.children : [m]) _lengthOf(c)];
    _pick();
    _emit();
    return LoadResponse(duration: length);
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
    _pick();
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

/// Al-Mulk 1 and 2 in the Hafs script (Quran.com text_qpc_hafs).
const _ayah1 = ['تَبَٰرَكَ', 'ٱلَّذِي', 'بِيَدِهِ', 'ٱلۡمُلۡكُ', 'وَهُوَ', 'عَلَىٰ', 'كُلِّ', 'شَيۡءٖ', 'قَدِيرٌ'];
const _ayah2 = ['ٱلَّذِي', 'خَلَقَ', 'ٱلۡمَوۡتَ', 'وَٱلۡحَيَوٰةَ', 'لِيَبۡلُوَكُمۡ', 'أَيُّكُمۡ', 'أَحۡسَنُ', 'عَمَلٗاۚ', 'وَهُوَ', 'ٱلۡعَزِيزُ', 'ٱلۡغَفُورُ'];

/// Saheeh International.
const _en1 = 'Blessed is He in whose hand is dominion, and He is over all things competent -';
const _en2 = '[He] who created death and life to test you [as to] which of you is best in deed - and He is the Exalted in Might, the Forgiving -';

List<String> _words(int a) => a.isOdd ? _ayah1 : _ayah2;

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-render';
}

class _Repo extends QuranRepository {
  _Repo(CacheStore store, List<SurahInfo> list) : super(store: store) {
    surahs = list;
  }

  @override
  Future<void> init() async {}
  @override
  Future<void> loadProfiles() async {}
  @override
  Future<void> loadTranslationList() async {}

  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async => [
        for (var a = 1; a <= surah(n).ayahs; a++) VerseText(a, 1, 1, {for (final s in QuranScript.values) s: _words(a)}),
      ];

  @override
  Future<List<String>> translation(String edition, int n, {bool force = false}) async => [
        for (var a = 1; a <= surah(n).ayahs; a++) a.isOdd ? _en1 : _en2,
      ];

  /// Ayahs of uneven length, as a real recording has.
  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async {
    if (!r.hasWordSync) return super.timing(r, n, force: force);
    var t = 1200;
    return SurahTiming('https://example.invalid/${r.id}/$n.mp3', [
      for (var a = 1; a <= surah(n).ayahs; a++)
        () {
          final from = t;
          final words = _words(a).length;
          final per = 500 + (a * 37) % 400;
          final segments = <List<int>>[];
          for (var w = 1; w <= words; w++) {
            segments.add([w, t, t + per - 40]);
            t += per;
          }
          t += 500;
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

  static Future<_World> create({required String reciterId, String? translationId, ListenMode? mode, int surah = 67, int ayah = 2}) async {
    final w = _World();
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.metered);
    final store = _FilesStore();
    CacheStore.instance = store;
    w.settings = Settings();
    await w.settings.load();
    w.settings.update((s) {
      s.reciterId = reciterId;
      if (translationId != null) s.translationId = translationId;
      if (mode != null) s.listenMode = mode;
      s.favSurahs = [67];
    });
    w.repo = _Repo(store, _surahs);
    w.downloads = Downloads(w.repo);
    w.sync = OfflineSync(w.repo);
    w.log = ListeningLog(store: store);
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    w.pb = Playback(repo: w.repo, settings: w.settings, downloads: w.downloads, log: w.log, sync: w.sync, handler: OvAudioHandler(player));
    w.downloads.debugAddRecord(DownloadRecord(surah, reciterId, [w.settings.translationId], null, 6 << 20, DateTime.now()));
    await w.pb.play(surah, startAyah: ayah);
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
    }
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

// ---------------------------------------------------------------- harness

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

final _out = Platform.environment['OUT'];

Future<void> _shot(WidgetTester t, GlobalKey key, String name) async {
  final out = _out;
  if (out == null) return;
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    await Directory(out).create(recursive: true);
    await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

typedef _Act = Future<void> Function(WidgetTester t, _World w, GlobalKey shot);

/// One render: the player on a phone [width] wide, then [act] (which may
/// take more pictures), failing with every Flutter error seen.
void _case(
  String name, {
  required String reciter,
  String? translation,
  ListenMode? mode,
  int surah = 67,
  int ayah = 2,
  double width = 390,
  double height = 844,
  double scale = 1,
  _Act? act,
}) {
  testWidgets(name, (t) async {
    t.view.physicalSize = Size(width * 2, height * 2);
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final w = (await t.runAsync(() => _World.create(reciterId: reciter, translationId: translation, mode: mode, surah: surah, ayah: ayah)))!;
    final errors = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString().trim().split('\n').first);
    final key = GlobalKey();
    // Real, blurred shadows, as on a phone; tests draw them hard by default.
    debugDisableShadows = false;
    try {
      await t.pumpWidget(w.app(const ListenScreen(), key));
      await t.pump();
      // The fifth word lit, as on the board.
      w.pb.word.value = 4;
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await _shot(t, key, name);
      if (act != null) await act(t, w, key);
      await t.pumpWidget(const SizedBox());
    } finally {
      debugDisableShadows = true;
      FlutterError.onError = old;
      await t.runAsync(w.dispose);
    }
    expect(errors, isEmpty, reason: '$name: Flutter errors');
  });
}

// ---------------------------------------------------------------- the cases

void main() {
  setUpAll(() async {
    JustAudioPlatform.instance = _FakeAudio();
    await _loadFonts();
    _surahs = [
      for (final j in jsonDecode(await rootBundle.loadString('assets/data/surahs.json')) as List) SurahInfo.fromJson(j as Map<String, dynamic>),
    ];
  });

  const alafasy = 'ar.alafasy', sudais = 'ov.sudaisshuraimurdu';

  _case('mulk-alafasy', reciter: alafasy, mode: ListenMode.arabicTranslation, act: (t, w, key) async {
    // The slider held on ayah 5: its bubble above the finger. Let go back
    // on ayah 2, so nothing is sought (a lost pointer would seek too).
    Future<void> holdOn5(String name) async {
      final box = t.getRect(find.byType(AyahSeek));
      final total = w.pb.ayahSpans.fold<int>(0, (a, b) => a + b);
      Offset middleOf(int a) => Offset(box.left + box.width * (w.pb.ayahSpans.take(a).fold<int>(0, (x, y) => x + y) - w.pb.ayahSpans[a - 1] / 2) / total, box.top + 15);
      final g = await t.startGesture(middleOf(2));
      await g.moveBy(const Offset(30, 0));
      await t.pump();
      await g.moveTo(middleOf(5));
      await t.pump();
      await _shot(t, key, name);
      await g.moveTo(middleOf(2));
      await g.up();
      await t.pump();
      expect(w.pb.ayah, 2);
    }

    await holdOn5('mulk-alafasy-drag');
    // Scrolled up: the card folds into the small tile, and the ayah grows.
    await t.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await t.pumpAndSettle(const Duration(milliseconds: 50));
    await _shot(t, key, 'mulk-alafasy-folded');
    // Held there too, as on the PlayerMini board.
    await holdOn5('mulk-alafasy-folded-drag');
  });
  _case('mulk-alafasy-menu', reciter: alafasy, act: (t, w, key) async {
    // Folded first, as on the board, so the menu opens under the ayah.
    await t.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await t.pumpAndSettle(const Duration(milliseconds: 50));
    await t.tap(find.byTooltip('Ayah 2 actions'));
    // Open, and the tap's ink faded.
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _shot(t, key, 'mulk-alafasy-menu-open');
  });
  _case('mulk-sudais', reciter: sudais, translation: 'ur.jalandhry', act: (t, w, key) async {
    // A long press on Ayah list names it.
    final g = await t.startGesture(t.getCenter(find.bySemanticsLabel('Ayah list')));
    // The press is a tap down only after 100 ms (the top bar also takes
    // drags), then held 420 ms.
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 450));
    await t.pump();
    expect(find.text('Ayah list'), findsOneWidget);
    await _shot(t, key, 'mulk-sudais-tip');
    await g.up();
    await t.pump(const Duration(seconds: 1));
  });
  // A Madani surah far in: three-digit ayah count, two-digit rukus.
  _case('baqarah-alafasy', reciter: alafasy, surah: 2, ayah: 255);
  // The longest names, on the small and the large phone, text 1.3×.
  _case('mutaffifin-360-1.3x', reciter: alafasy, surah: 83, ayah: 2, width: 360, height: 640, scale: 1.3);
  _case('imran-430-1.3x', reciter: sudais, translation: 'ur.jalandhry', surah: 3, ayah: 2, width: 430, height: 932, scale: 1.3);
  _case('mulk-sudais-360-1.3x', reciter: sudais, translation: 'ur.jalandhry', width: 360, height: 640, scale: 1.3);

  // The band centres each word on its ink, from tables measured once: they
  // must still be what the bundled fonts draw.
  testWidgets("the band's ink tables match the fonts", (t) async {
    // Where the ink of [s] reaches, in units of the font size: left and
    // right from the box's left, top and foot above the drawn baseline.
    Future<(double, double, double, double)> ink(String s, String family, FontWeight w) async {
      // Hamzas and descenders reach far outside the line box.
      const size = 400.0, padX = 120.0, padY = 200.0;
      final tp = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: family, fontSize: size, height: 1, fontWeight: w, color: Colors.white)),
        textDirection: TextDirection.rtl,
      )..layout();
      final rec = ui.PictureRecorder();
      tp.paint(Canvas(rec), const Offset(padX, padY));
      final W = (tp.width + 2 * padX).ceil(), H = (tp.height + 2 * padY).ceil();
      final img = await rec.endRecording().toImage(W, H);
      final px = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      var minX = W, minY = H, maxX = -1, maxY = -1;
      for (var y = 0; y < H; y++) {
        for (var x = 0; x < W; x++) {
          if (px[(y * W + x) * 4 + 3] > 100) {
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic).roundToDouble();
      expect(minY > 0 && minX > 0 && maxY < H - 1 && maxX < W - 1, isTrue, reason: '$s: ink clipped');
      return ((minX - padX) / size, (maxX + 1 - padX) / size, (base - (minY - padY)) / size, (base - (maxY + 1 - padY)) / size);
    }

    // Within a pixel and a half at 400 px.
    const tol = 0.004;
    final off = <String>[];
    void near(String what, double got, double want) {
      if ((got - want).abs() > tol) off.add('$what: ${got.toStringAsFixed(4)}, table ${want.toStringAsFixed(4)}');
    }

    await t.runAsync(() async {
      for (final s in _surahs) {
        final (_, _, top, foot) = await ink(s.nameArPlain, AppFonts.kufi, FontWeight.w700);
        near('${s.number} top', top, surahNameInkTop[s.number - 1] / 1000);
        near('${s.number} foot', foot, surahNameInkFoot[s.number - 1] / 1000);
      }
      for (var d = 0; d < 10; d++) {
        final (l, r, top, foot) = await ink('٠١٢٣٤٥٦٧٨٩'[d], 'AmiriQuran', FontWeight.w400);
        final (wl, wr, wt, wf) = digitInk[d];
        near('digit $d left', l, wl / 1000);
        near('digit $d right', r, wr / 1000);
        near('digit $d top', top, wt / 1000);
        near('digit $d foot', foot, wf / 1000);
      }
      for (final makki in [true, false]) {
        final (_, _, top, foot) = await ink(makki ? 'مكية' : 'مدنية', 'AmiriQuran', FontWeight.w400);
        near('${makki ? 'Makki' : 'Madani'} top', top, placeInkTop[makki]!);
        near('${makki ? 'Makki' : 'Madani'} foot', foot, placeInkFoot[makki]!);
      }
      final (l, r, top, foot) = await ink('ع', AppFonts.urdu, FontWeight.w700);
      const a = SurahBandPainter.ainInk;
      near('ain left', l, a.left);
      near('ain right', r, a.right);
      near('ain top', top, a.top);
      near('ain foot', foot, a.bottom);
    });
    expect(off, isEmpty);
  });

  testWidgets('the band keeps its proportions from 280 to 400 wide', (t) async {
    for (final w in [280.0, 310.0, 330.0, 390.0]) {
      await t.pumpWidget(MaterialApp(
        home: Center(child: SizedBox(width: w, child: SurahBand(info: _surahs[66]))),
      ));
      expect(t.getSize(find.byType(SurahBand)), Size(w, w * 76 / 310));
    }
  });
}
