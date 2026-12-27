// Layout smoke tests: every main screen on a small phone (360×640 logical px,
// with a status bar and a gesture bar), in the dark theme, at text scale 1.0
// and 1.3. Each case pumps the screen, scrolls every list in it from start to
// end, and fails with every Flutter error it saw (RenderFlex overflow,
// unbounded constraints, errors in build), each with the line that made the
// widget.
//
// No network: the Quran text, the translations and the word timings are made
// up here, the audio player is a fake, and the app's own fonts are loaded so
// that text is measured as on a phone (the test font is much wider).
//
// Cases that fail because of a bug reported in the QA notes are skipped with
// the reason; remove the entry from [_known] once the bug is fixed.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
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
import 'package:oneverse/ui/listen/listen_screen.dart';
import 'package:oneverse/ui/playlist_add_sheet.dart';
import 'package:oneverse/ui/playlist_screen.dart';
import 'package:oneverse/ui/playlists_screen.dart';
import 'package:oneverse/ui/screens/about_screen.dart';
import 'package:oneverse/ui/screens/download_settings_screen.dart';
import 'package:oneverse/ui/screens/library_reciter_screen.dart';
import 'package:oneverse/ui/share_studio.dart';
import 'package:oneverse/ui/widgets/card_text.dart';
import 'package:oneverse/ui/sheets.dart';
import 'package:oneverse/ui/shell.dart';
import 'package:oneverse/ui/study.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------- known bugs

/// Cases that fail because of a reported bug: every case whose name starts
/// with the first text and ends with the second is skipped with the reason.
/// Remove a line once its bug is fixed.
const _known = <(String, String, String)>[];

String? _knownIssue(String name) {
  for (final (start, end, reason) in _known) {
    if (name.startsWith(start) && name.endsWith(end)) return reason;
  }
  return null;
}

// ---------------------------------------------------------------- fake audio

const _audioLength = Duration(minutes: 14);

/// A player that loads anything at once (as [_audioLength]) and moves only
/// when told to.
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
        duration: _audioLength,
        icyMetadata: null,
        currentIndex: index,
        androidAudioSessionId: null,
      ));

  @override
  Future<LoadResponse> load(LoadRequest r) async {
    index = r.initialIndex ?? 0;
    pos = r.initialPosition ?? Duration.zero;
    state = ProcessingStateMessage.ready;
    _emit();
    return LoadResponse(duration: _audioLength);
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

// ---------------------------------------------------------------- fake Quran data

/// Words of Al-Mulk 1–2, reused for every ayah.
const _arabic = [
  'تَبَٰرَكَ', 'ٱلَّذِي', 'بِيَدِهِ', 'ٱلۡمُلۡكُ', 'وَهُوَ', 'عَلَىٰ', 'كُلِّ', 'شَيۡءٖ', 'قَدِيرٌ', 'ٱلَّذِي', 'خَلَقَ', //
  'ٱلۡمَوۡتَ', 'وَٱلۡحَيَوٰةَ', 'لِيَبۡلُوَكُمۡ', 'أَيُّكُمۡ', 'أَحۡسَنُ', 'عَمَلٗاۚ', 'وَهُوَ', 'ٱلۡعَزِيزُ', 'ٱلۡغَفُورُ',
];

const _english = 'Blessed is He in whose hand is dominion and He is over all things competent who created death and life '
    'to test you as to which of you is best in deed and He is the Exalted in Might the Forgiving';

const _urdu = 'بڑی بابرکت ہے وہ ذات جس کے ہاتھ میں بادشاہی ہے اور وہ ہر چیز پر قادر ہے جس نے موت اور زندگی کو پیدا کیا '
    'تاکہ تمہاری آزمائش کرے کہ تم میں کون اچھے عمل کرتا ہے اور وہ زبردست اور بخشنے والا ہے';

/// The ayah that plays in every case: long, so it scrolls in Focus.
const _currentAyah = 12;

int _wordCount(int a) => a == _currentAyah ? 46 : 5 + (a * 7) % 19;

String _sentence(String pool, int words) {
  final w = pool.split(' ');
  return [for (var i = 0; i < words; i++) w[i % w.length]].join(' ');
}

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-smoke';
}

/// Quran data without the network.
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
        for (var a = 1; a <= surah(n).ayahs; a++)
          VerseText(a, 1, 1, {
            for (final s in QuranScript.values) s: [for (var i = 0; i < _wordCount(a); i++) _arabic[(a + i) % _arabic.length]],
          }),
      ];

  @override
  Future<List<String>> translation(String edition, int n, {bool force = false}) async => [
        for (var a = 1; a <= surah(n).ayahs; a++)
          _sentence(edition.startsWith('ur.') ? _urdu : _english, a == _currentAyah ? 72 : 9 + (a * 11) % 31),
      ];

  /// Word timings for reciters that have them; the others take the app's own
  /// path (a full surah without timings needs no network).
  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async {
    if (!r.hasWordSync) return super.timing(r, n, force: force);
    var t = 3000;
    return SurahTiming('https://example.invalid/${r.id}/$n.mp3', [
      for (var a = 1; a <= surah(n).ayahs; a++)
        () {
          final from = t;
          final segments = <List<int>>[];
          for (var w = 1; w <= _wordCount(a); w++) {
            segments.add([w, t, t + 600]);
            t += 640;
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

// ---------------------------------------------------------------- the app's services

late List<SurahInfo> _surahs;

/// Everything the app builds in main.dart, with fakes underneath.
class _World {
  late final Settings settings;
  late final _Repo repo;
  late final Downloads downloads;
  late final OfflineSync sync;
  late final ListeningLog log;
  late final Playback pb;

  /// [livedIn]: favourites, bookmarks, playlists, saved surahs and weeks of
  /// listening, as after a few months of use. Otherwise a first launch.
  /// [playing]: a surah is loaded and playing (the mini player shows).
  static Future<_World> create(
      {required String reciterId, String? translationId, bool livedIn = true, bool playing = true, int surah = 67, int ayah = _currentAyah}) async {
    final w = _World();
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final store = _FilesStore();
    CacheStore.instance = store;
    w.settings = Settings();
    await w.settings.load();
    w.settings.update((s) {
      s.reciterId = reciterId;
      if (translationId != null) s.translationId = translationId;
    });
    w.repo = _Repo(store, _surahs);
    w.downloads = Downloads(w.repo);
    w.sync = OfflineSync(w.repo);
    w.log = ListeningLog(store: store);
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    w.pb = Playback(repo: w.repo, settings: w.settings, downloads: w.downloads, log: w.log, sync: w.sync, handler: OvAudioHandler(player));
    if (livedIn) w._seed(reciterId);
    if (playing) {
      // On mobile data the player does not save a copy of the stream to disk.
      NetworkStatus.instance.debugSet(NetKind.metered);
      await w.pb.play(surah, startAyah: ayah);
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      NetworkStatus.instance.debugSet(NetKind.unmetered);
    }
    return w;
  }

  void _seed(String reciterId) {
    final now = DateTime.now();
    settings.update((s) {
      s.favSurahs = [2, 18, 36, 60, 67];
      s.favReciters = ['ov.sudaisshuraimurdu', 'ov.badrturki'];
      s.bookmarks = [
        Bookmark(67, 12, note: 'Read this to the family after Maghrib, and ask about the meaning of "the unseen"', at: now),
        Bookmark(2, 255, at: now),
        Bookmark(60, 8, note: 'Kindness', at: now),
        // Tafseer in the same list: chosen lines with a note, and a whole tafseer.
        Bookmark(67, 2, book: 159, lines: 'موت اِک زندگی کا وقفہ ہے\nیعنی آگے چلیں گے دم لے کر', note: 'Remember this when someone we love passes away.', at: now),
        Bookmark(2, 28, book: 169, at: now.subtract(const Duration(days: 1))),
      ];
      s.playlists = [
        for (final (i, (name, items, at)) in playlistTemplates.indexed)
          Playlist(id: 'p$i', name: name, items: List.of(items), remind: i.isEven, remindAt: at, days: i == 1 ? {5} : null),
        Playlist(id: 'long', name: 'Surahs for the long drive to my grandparents', reciterId: 'ov.sudaisshuraimurdu', items: [
          for (final n in [2, 3, 4, 18, 36, 55, 56, 67, 78]) PlaylistItem(n, 1, _surahs[n - 1].ayahs),
        ]),
      ];
    });
    const recent = ['ar.alafasy', 'ov.sudaisshuraimurdu', 'ov.badrturki', 'ar.husary'];
    const surahs = [67, 18, 36, 55, 1, 56, 2];
    for (var i = 0; i <= 50; i++) {
      if (i == 15 || i == 16 || i == 38) continue;
      final day = DateTime(now.year, now.month, now.day - i, 6 + (i * 5) % 16, 10);
      log.add((12 + (i * 7) % 29) * 60, reciterId: recent[i % recent.length], surah: surahs[i % surahs.length], at: day);
      for (var a = 0; a < 9; a++) {
        log.addAyah(at: day);
      }
    }
    // Al-Ikhlas heard to its end: one surah heard in full on Progress.
    for (var a = 1; a <= 4; a++) {
      log.addAyah(at: DateTime(now.year, now.month, now.day - 3, 21), surah: 112, ayah: a);
    }
    for (final n in [1, 2, 18, 36, 55, 67, 112, 113, 114]) {
      downloads.debugAddRecord(DownloadRecord(n, reciterId, [settings.translationId], null, (6 + n % 30) << 20, now));
    }
    downloads.debugAddRecord(DownloadRecord(36, 'ar.husary', const ['en.sahih', 'ur.jalandhry'], 'ur.shamshadalikhan', 21 << 20, now));
    // A complete Quran for another reciter: shown as one row.
    for (final s in _surahs) {
      downloads.debugAddRecord(DownloadRecord(s.number, 'ar.minshawi', const ['en.sahih'], null, 15 << 20, now));
    }
  }

  Future<void> dispose() async {
    pb.dispose();
    await log.flush();
  }

  Widget app(Widget home) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider<QuranRepository>.value(value: repo),
          ChangeNotifierProvider.value(value: downloads),
          ChangeNotifierProvider.value(value: sync),
          ChangeNotifierProvider.value(value: log),
          ChangeNotifierProvider.value(value: pb),
          ChangeNotifierProvider.value(value: NetworkStatus.instance),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(Brightness.dark),
          darkTheme: AppTheme.build(Brightness.dark),
          themeMode: ThemeMode.dark,
          home: home,
        ),
      );
}

// ---------------------------------------------------------------- harness

/// The app's fonts, so text is as wide as on a phone.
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

/// A small Android phone: 360×640 with a 24 px status bar and a 16 px
/// gesture bar.
void _phone(WidgetTester t, double scale) {
  t.view.physicalSize = const Size(1080, 1920);
  t.view.devicePixelRatio = 3;
  t.view.padding = const FakeViewPadding(top: 72, bottom: 48);
  t.view.viewPadding = const FakeViewPadding(top: 72, bottom: 48);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

/// The disposed Shells of earlier cases still listen to the tab index (QA #3,
/// shell.dart); their "setState() called after dispose()" is not a fault of
/// the screen under test.
bool _staleShell(FlutterErrorDetails d) {
  final e = d.exceptionAsString();
  return e.contains('setState() called after dispose()') && e.contains('_ShellState');
}

/// One line per error: what happened and the line that made the widget.
/// Called as the error is reported, while that widget is still in the tree.
String _describe(FlutterErrorDetails d) {
  final first = d.exceptionAsString().trim().split('\n').first;
  String text;
  try {
    text = d.toString();
  } catch (_) {
    return first;
  }
  final i = text.indexOf('relevant error-causing widget');
  final at = RegExp(r'lib/[\w/]+\.dart:\d+:\d+').firstMatch(i < 0 ? text : text.substring(i))?[0];
  return at == null ? first : '$first  [$at]';
}

/// Scrolls every scrollable on screen from its start to its end, and the ones
/// that cross it on the way, so every row is built, laid out and painted.
Future<void> _sweep(WidgetTester t) async {
  final seen = <ScrollableState>{};
  Future<void> run(ScrollableState s, int depth) async {
    if (!s.mounted || !seen.add(s)) return;
    final p = s.position;
    if (!p.hasContentDimensions || p.maxScrollExtent <= p.minScrollExtent) return;
    final step = math.max(p.viewportDimension * 0.6, 80.0);
    var x = p.minScrollExtent;
    for (var guard = 0; guard < 400 && s.mounted; guard++) {
      final max = s.position.maxScrollExtent;
      s.position.jumpTo(math.min(x, max));
      await t.pump();
      if (depth == 0) {
        for (final inner in t.stateList<ScrollableState>(find.byType(Scrollable)).toList()) {
          if (inner.mounted && inner.position.axis != p.axis) await run(inner, depth + 1);
        }
      }
      if (x >= max) break;
      x += step;
    }
    if (s.mounted) {
      s.position.jumpTo(s.position.minScrollExtent);
      await t.pump();
    }
  }

  for (final s in t.stateList<ScrollableState>(find.byType(Scrollable)).toList()) {
    await run(s, 0);
  }
}

typedef _Open = Future<void> Function(WidgetTester t, _World w);

/// One case: a fresh set of services, the screen [open] shows, then every
/// list scrolled through. Fails with every Flutter error seen.
void _case(
  String name, {
  required String reciter,
  required double scale,
  required _Open open,
  String? translation,
  bool livedIn = true,
  bool playing = true,
  int surah = 67,
  int ayah = _currentAyah,
}) {
  final skip = _knownIssue(name);
  group(name, skip: skip, () {
    testWidgets('no layout or build errors', (t) async {
      _phone(t, scale);
      final w = (await t.runAsync(() => _World.create(
          reciterId: reciter, translationId: translation, livedIn: livedIn, playing: playing, surah: surah, ayah: ayah)))!;
      final errors = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) {
        if (!_staleShell(d)) errors.add(_describe(d));
      };
      try {
        await open(t, w);
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await _sweep(t);
        await t.pumpWidget(const SizedBox());
      } finally {
        FlutterError.onError = old;
        await t.runAsync(w.dispose);
      }
      final seen = <String, int>{};
      for (final e in errors) {
        seen[e] = (seen[e] ?? 0) + 1;
      }
      expect([for (final e in seen.entries) e.value > 1 ? '${e.key} (×${e.value})' : e.key], isEmpty,
          reason: '$name: Flutter errors while showing and scrolling the screen');
    });
  });
}

// ---------------------------------------------------------------- how each screen opens

_Open _tab(int i) => (t, w) async {
      await t.pumpWidget(w.app(const Shell()));
      await t.pump();
      // The tab index outlives each Shell: make sure the second line changes it.
      goToTab((i + 1) % 4);
      goToTab(i);
      await t.pump();
    };

/// Progress with the phone's notifications off ("Turn on"), and the
/// calendar a month back.
Future<void> _progressBlocked(WidgetTester t, _World w) async {
  Reminders.instance.debugSetPermission(false);
  addTearDown(() => Reminders.instance.debugSetPermission(null));
  await _tab(2)(t, w);
  await t.pump();
  final list = find.byType(Scrollable).first;
  final back = find.byTooltip('Previous month');
  await t.scrollUntilVisible(back, 200, scrollable: list);
  // Clear of the mini player and the tab bar.
  await Scrollable.ensureVisible(t.element(back), alignment: 0.5);
  await t.pump();
  await t.tap(back);
  await t.pump();
  final next = find.ancestor(of: find.byTooltip('Next month'), matching: find.byType(IconButton)).first;
  expect(t.widget<IconButton>(next).onPressed, isNotNull, reason: 'a month back');
  await t.scrollUntilVisible(find.text('Turn on'), 200, scrollable: list);
}

_Open _home(Widget screen) => (t, w) async {
      await t.pumpWidget(w.app(screen));
      await t.pump();
    };

_Open _listen(ListenView view, {int surah = 67}) => (t, w) async {
      await t.pumpWidget(w.app(ListenScreen(view: view, surah: view == ListenView.list ? surah : null)));
      await t.pump();
      if (view == ListenView.list) {
        // A drag stops the list from following the recitation (and shows
        // "Back to ayah"), so the sweep can reach every ayah.
        await t.drag(find.byType(CustomScrollView), const Offset(0, -200));
        await t.pump();
      }
    };

/// A sheet opened from the player: the screen first, then the sheet over it.
_Open _sheet(void Function(BuildContext context) show) => (t, w) async {
      await t.pumpWidget(w.app(const ListenScreen()));
      await t.pump();
      show(t.element(find.byType(ListenScreen)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    };

/// What has the semantics label [label], found without semantics on.
Finder _labelled(String label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);

/// The share studio, with [steps] tapped in turn (texts on screen, or
/// finders), each brought into view and followed by a short wait.
_Open _studio(List<Object> steps) => (t, w) async {
      await t.pumpWidget(w.app(const ShareStudio(surah: 67, ayah: 2)));
      await t.pump();
      for (final s in steps) {
        final f = s is Finder ? s : find.text(s as String).last;
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
        await t.pump(const Duration(milliseconds: 300));
      }
      // The preview lights the next word.
      await t.pump(const Duration(milliseconds: 700));
    };

/// The Tafseer sheet over the player on Al-Mulk 67:2, with a commentary on
/// ayahs 1–3 in the reader's book (cut from Quran.com: Bayan ul Quran, or
/// Ibn Kathir in English); at full height, or with the book picker open.
_Open _tafseer({bool full = false, bool picker = false}) => (t, w) async {
      const urdu = '<p>آیت 2 { نِ الَّذِیْ خَلَقَ الْمَوْتَ وَالْحَیٰوۃَ لِیَبْلُوَکُمْ اَیُّکُمْ اَحْسَنُ عَمَلًا } '
          '”جس نے موت اور زندگی کو پیدا کیا تاکہ تمہیں آزمائے کہ تم میں سے کون اچھے اعمال کرنے والا ہے۔“ یہ ہے انسانی زندگی اور موت کی تخلیق کا اصل مقصد۔ '
          'جیسا کہ اس آیت میں آیا ہے : { وَکُنْتُمْ اَمْوَاتًا فَاَحْیَاکُمْج ثُمَّ یُمِیْتُکُمْ ثُمَّ یُحْیِیْـکُمْ ثُمَّ اِلَـیْہِ تُرْجَعُوْنَ۔ } البقرۃ '
          '”اور تم مردہ تھے ‘ پھر اس نے تمہیں زندہ کیا“۔ میر تقی میر نے ان الفاظ میں بیان کی ہے : ؎موت اِک زندگی کا وقفہ ہے یعنی آگے چلیں گے دم لے کر !'
          'بہرحال انسان کی دنیوی زندگی ایک وقفہ امتحان ہے اور موت اس وقفے کے اختتام کی گھنٹی ہے۔</p>';
      const english = '<h2>The Virtues of Surat Al-Mulk</h2><p>This is similar to Allah\'s statement,</p>'
          '<p>كَيْفَ تَكْفُرُونَ بِاللَّهِ وَكُنتُمْ أَمْوَتًا فَأَحْيَـكُمْ</p>'
          '<p>(How can you disbelieve in Allah Seeing that you were dead and He gave you life.) (2:28) In this Ayah Allah named the first stage, '
          'non-existence, death, and the next stage, existence, life.</p>';
      final book = w.settings.tafsir;
      await t.runAsync(() => w.repo.store.write(QuranRepository.tafsirKey(book.id, 67, 2), {
            'text': book.urdu ? urdu : english,
            'verses': ['67:1', '67:2', '67:3'],
          }));
      await _sheet((c) => showTafsirSheet(c, 67, 2))(t, w);
      await t.pump(const Duration(milliseconds: 400));
      if (full) await t.tap(find.byTooltip('Open full height'));
      if (picker) await t.tap(find.bySemanticsLabel(RegExp('^Tafseer book:')));
      await t.pump(const Duration(milliseconds: 400));
    };

// ---------------------------------------------------------------- the cases

const _reciters = {
  'ar.alafasy': 'word sync',
  'ov.badrturki': 'no timings',
  'ov.sudaisshuraimurdu': 'with Urdu',
};

void main() {
  setUpAll(() async {
    JustAudioPlatform.instance = _FakeAudio();
    await _loadFonts();
    _surahs = [
      for (final j in jsonDecode(await rootBundle.loadString('assets/data/surahs.json')) as List) SurahInfo.fromJson(j as Map<String, dynamic>),
    ];
    // Without the plugin this only marks reminders as unavailable, so the
    // Shell's launch check does not wait on a timer.
    await Reminders.instance.init();
  });

  // The tab cases below filter this error out ([_staleShell]); this case
  // shows it on its own.
  const shell = 'Shell · a disposed Shell stops listening to the tab index';
  group(shell, skip: _knownIssue(shell), () {
    testWidgets('no setState after dispose', (t) async {
      _phone(t, 1);
      final w = (await t.runAsync(() => _World.create(reciterId: 'ar.alafasy', livedIn: false, playing: false)))!;
      final errors = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString().trim().split('\n').first);
      try {
        await t.pumpWidget(w.app(const Shell()));
        await t.pumpWidget(const SizedBox()); // the first Shell is gone
        await t.pumpWidget(w.app(const Shell()));
        goToTab(2);
        goToTab(0);
        await t.pump();
        await t.pumpWidget(const SizedBox());
      } finally {
        FlutterError.onError = old;
        await t.runAsync(w.dispose);
      }
      expect(errors, isEmpty);
    });
  });

  testWidgets('the studio card takes the Style choices, and word by word follows the reciter', (t) async {
    _phone(t, 1);
    final w = (await t.runAsync(() => _World.create(reciterId: 'ar.alafasy', livedIn: true, playing: false)))!;
    try {
      await t.pumpWidget(w.app(const ShareStudio(surah: 67, ayah: 2)));
      await t.pump();
      ShareCard card() => t.widget<ShareCard>(find.byType(ShareCard));
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.tap(f);
        await t.pump(const Duration(milliseconds: 300));
      }

      await tap(find.text('Style'));
      await tap(find.text('Top'));
      expect(card().text.place, CardPlace.top);
      await tap(find.text('Apart'));
      expect((card().text.layout, card().text.gap), (CardLayout.apart, 40));
      await tap(find.text('Colour'));
      await tap(_labelled('Navy ayah'));
      await tap(find.text('Strong'));
      expect((card().text.ayahInk, card().text.shadow), (CardInk.navy, CardShadow.strong));
      await tap(find.text('Box'));
      await tap(_labelled('Cream box'));
      expect((card().text.box, card().text.boxInk), (60, CardInk.cream));
      await tap(find.text('Backdrop'));
      await tap(find.text('Black'));
      expect(card().text.fade, CardFade.black);
      await tap(find.byTooltip('All to Auto'));
      expect(card().text.isAuto, isTrue);

      await tap(find.text('Video'));
      expect(find.text('Word by word'), findsOneWidget);
      expect(find.text('Glow'), findsOneWidget);
      expect(card().wordStyle, WordStyle.glow);
      await t.pump(const Duration(milliseconds: 1400));
      expect(card().highlight, isNot(-2), reason: 'the preview lights a word');
      await tap(find.byType(Switch));
      expect(find.text('Glow'), findsNothing);
      await t.pump(const Duration(milliseconds: 700));
      expect(card().highlight, -2, reason: 'no word lit with word by word off');
      await t.pumpWidget(const SizedBox());
    } finally {
      await t.runAsync(w.dispose);
    }
  });

  // Sudais has word timings, but not in the recording An-Nisa is played from. (Aal-i-Imraan has QUL's.)
  testWidgets('the studio promises no lit words where the recording of the surah has none', (t) async {
    _phone(t, 1);
    final w = (await t.runAsync(() => _World.create(reciterId: 'ar.abdurrahmaansudais', livedIn: true, playing: false)))!;
    try {
      for (final (surah, lit) in [(4, false), (67, true)]) {
        await t.pumpWidget(w.app(ShareStudio(key: ValueKey(surah), surah: surah, ayah: 2)));
        await t.pump();
        await t.tap(find.text('Video'));
        await t.pump(const Duration(milliseconds: 300));
        expect(t.widget<Switch>(find.byType(Switch)).value, lit, reason: 'surah $surah');
        expect(find.textContaining('recording of this surah has no word timings'), lit ? findsNothing : findsOneWidget);
        expect(find.text('Reciters with word sync'), lit ? findsNothing : findsOneWidget);
        expect(find.textContaining(lit ? 'Word sync ·' : 'Ayah sync ·'), findsOneWidget);
        await t.pump(const Duration(milliseconds: 1400));
        expect(t.widget<ShareCard>(find.byType(ShareCard)).highlight, lit ? isNot(-2) : -2, reason: 'surah $surah');
      }
      await t.pumpWidget(const SizedBox());
    } finally {
      await t.runAsync(w.dispose);
    }
  });

  for (final scale in [1.0, 1.3]) {
    final x = '${scale}x';

    // First launch: nothing saved, nothing playing.
    _case('Home · first launch · $x', reciter: 'ar.alafasy', scale: scale, livedIn: false, playing: false, open: _tab(0));
    _case('Library · first launch · $x', reciter: 'ar.alafasy', scale: scale, livedIn: false, playing: false, open: _tab(3));
    _case('Progress · first launch · $x', reciter: 'ar.alafasy', scale: scale, livedIn: false, playing: false, open: _tab(2));
    _case('Progress · notifications blocked, a month back · $x', reciter: 'ar.alafasy', scale: scale, open: _progressBlocked);
    _case('Playlists · first launch · $x', reciter: 'ar.alafasy', scale: scale, livedIn: false, playing: false, open: _home(const PlaylistsScreen()));
    _case('About · $x', reciter: 'ar.alafasy', scale: scale, livedIn: false, playing: false, open: _home(const AboutScreen()));
    // The Library's own pages, on a phone with surahs of several reciters saved.
    _case('Library: reciter page · $x', reciter: 'ar.alafasy', scale: scale, open: _home(const LibraryReciterScreen('ar.alafasy')));
    _case('Library: complete reciter page · $x', reciter: 'ar.alafasy', scale: scale, open: _home(const LibraryReciterScreen('ar.minshawi')));
    _case('Library: select to remove · $x', reciter: 'ar.alafasy', scale: scale, open: (t, w) async {
      await _home(const LibraryReciterScreen('ar.alafasy'))(t, w);
      await t.tap(find.bySemanticsLabel('Select surahs to remove'));
      await t.pump();
      await t.tap(find.bySemanticsLabel(RegExp(r'^Al-Faatiha, ')));
      await t.pump();
    });
    _case('Library: download settings · $x', reciter: 'ar.alafasy', scale: scale, open: _home(const DownloadSettingsScreen()));
    _case('Library · offline · $x', reciter: 'ar.alafasy', scale: scale, open: (t, w) async {
      NetworkStatus.instance.debugSet(NetKind.offline);
      await _tab(3)(t, w);
    });
    // A long surah far in: three-digit ayah numbers on the card and the strip.
    _case('Listen: player · Al-Baqarah 255 · $x', reciter: 'ar.alafasy', scale: scale, surah: 2, ayah: 255, open: _listen(ListenView.player));
    _case('Listen: ayah list · Al-Baqarah 255 · $x', reciter: 'ar.alafasy', scale: scale, surah: 2, ayah: 255, open: _listen(ListenView.list, surah: 2));

    for (final MapEntry(key: id, value: kind) in _reciters.entries) {
      final r = '${reciterById(id).name} ($kind)';
      // Sudais & Shuraim's recording reads the meaning in Urdu: its listeners
      // read the Urdu translation.
      final tr = id == 'ov.sudaisshuraimurdu' ? 'ur.jalandhry' : null;
      void each(String screen, _Open open) => _case('$screen · $r · $x', reciter: id, translation: tr, scale: scale, open: open);

      each('Home', _tab(0));
      each('Surahs', _tab(1));
      each('Progress', _tab(2));
      each('Library', _tab(3));
      each('Playlists', _home(const PlaylistsScreen()));
      // One playlist: a long list, a ready list and a new empty one, and the
      // Add sheet with ayahs being picked and with a search that finds nothing.
      _Open page(String id, {bool add = false, String? search, String? pick}) => (t, w) async {
            if (id == 'new') w.settings.savePlaylist(Playlist(id: id, name: 'My playlist'));
            await t.pumpWidget(w.app(PlaylistScreen(id: id)));
            await t.pump();
            if (!add) return;
            unawaited(showAddSheet(t.element(find.byType(PlaylistScreen)), id));
            await t.pump();
            await t.pump(const Duration(milliseconds: 400));
            if (search != null) await t.enterText(find.byType(TextField), search);
            await t.pump();
            if (pick == null) return;
            await t.tap(find.text(pick).last);
            await t.pump();
            await t.tap(find.bySemanticsLabel('Choose ayahs of $pick'));
            await t.pump(const Duration(milliseconds: 300));
          };
      each('Playlist page', page('long'));
      each('Playlist page: ready list', page('ready:juzamma'));
      each('Playlist page: new list', page('new'));
      each('Playlist Add sheet: picking ayahs', page('p0', add: true, search: '2', pick: 'Al-Baqara'));
      each('Playlist Add sheet: nothing found', page('p0', add: true, search: 'tahajjud'));
      each('Bookmarks', _home(const BookmarksScreen()));
      each('Listen: player', _listen(ListenView.player));
      each('Listen: ayah list', _listen(ListenView.list));
      each('Listen: focus', _listen(ListenView.focus));
      each('Go to ayah sheet', _sheet((c) => showJumpSheet(c, 67, (_) {})));
      each('Memorise sheet', _sheet(showLoopSheet));
      each('Tafseer sheet', _tafseer());
      each('Tafseer sheet: full height', _tafseer(full: true));
      each('Tafseer sheet: book picker', _tafseer(picker: true));
      each('Share studio: Style, place', _studio(['Style', 'Top']));
      each('Share studio: Style, apart', _studio(['Style', 'Apart']));
      each('Share studio: Style, size', _studio(['Style', find.text('Size').first]));
      each('Share studio: Style, colour', _studio(['Style', 'Colour', _labelled('Navy ayah'), 'Lines', 'Shadow on the surah name too']));
      each('Share studio: Style, box', _studio(['Style', 'Box', _labelled('Cream box')]));
      each('Share studio: Style, backdrop', _studio(['Style', 'Backdrop', 'Black']));
      each('Share studio: video, word by word', _studio(['Video', 'Audio']));
    }
  }
}
