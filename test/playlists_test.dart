import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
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
import 'package:oneverse/ui/playlist_screen.dart';
import 'package:oneverse/ui/playlists_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Playlists, bookmarks and the surah picker: what a listener makes, keeps and
// finds survives a restart, plays as made, and is found however it is typed.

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

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-test';
}

/// Saves at once and remembers who each surah was saved with.
class _FakeDownloads extends Downloads {
  _FakeDownloads(super.repo) : super(net: NetworkStatus.instance);
  final saved = <String>[];

  @override
  Future<DownloadRecord?> download({required int surah, required Reciter reciter, required List<String> translations, Reciter? voice}) async {
    saved.add('$surah:${reciter.id}');
    final r = DownloadRecord(surah, reciter.id, translations, voice?.id, 1 << 20, DateTime(2026));
    debugAddRecord(r);
    return r;
  }

  /// Every surah takes 3 MB to save.
  @override
  Future<int?> estimateSurahBytes(Reciter r, int n, {Reciter? voice}) async => 3 << 20;
}

/// Surahs without the network: every ayah of a recording with timings runs
/// 10 s; a recording without them has none.
class _Repo extends QuranRepository {
  _Repo(CacheStore store) : super(store: store);

  @override
  Future<List<VerseText>> words(int n, {bool force = false}) async => [
        for (var a = 1; a <= surah(n).ayahs; a++) VerseText(a, 1, 1, {QuranScript.hafs: ['s$n', '$a'], QuranScript.simple: const ['abc']}),
      ];

  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async {
    final t = r.timingFor(n);
    if (t == null || !r.has(n)) return null;
    if (t.kind == TimingKind.mp3quran && t.read == null) return SurahTiming(QuranRepository.mp3quranUrl(t, n), const []);
    return SurahTiming('https://example.invalid/${r.id}/$n.mp3', [
      for (var a = 0; a < surah(n).ayahs; a++) AyahTiming(a * 10000, (a + 1) * 10000, const []),
    ]);
  }

  @override
  Future<List<String>> ayahAudio(String edition, int n) async => [for (var a = 1; a <= surah(n).ayahs; a++) 'https://example.invalid/$edition/$n/$a.mp3'];
}

/// The real surah list, as the app ships it.
final _surahs = [
  for (final j in jsonDecode(File('assets/data/surahs.json').readAsStringSync()) as List) SurahInfo.fromJson(j as Map<String, dynamic>),
];

List<int> _found(String q) => [for (final s in _surahs) if (surahMatches(s, q)) s.number];

String _items(Playlist p) => [for (final it in p.items) '${it.surah}:${it.from}-${it.to}'].join(' ');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Settings settings;
  late QuranRepository repo;
  late _FakeDownloads dl;
  late Playback pb;

  setUp(() async {
    JustAudioPlatform.instance = _FakeAudio();
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final store = _FilesStore();
    CacheStore.instance = store;
    settings = Settings();
    await settings.load();
    repo = _Repo(store)..surahs = _surahs;
    dl = _FakeDownloads(repo);
    await dl.init();
    pb = Playback(
      repo: repo,
      settings: settings,
      downloads: dl,
      log: ListeningLog(store: MemoryCacheStore()),
      sync: OfflineSync(repo),
      handler: OvAudioHandler(AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false)),
    );
  });

  tearDown(() => pb.dispose());

  Widget app(Widget home) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: repo),
          ChangeNotifierProvider<Downloads>.value(value: dl),
          ChangeNotifierProvider.value(value: OfflineSync(repo)),
          ChangeNotifierProvider.value(value: pb),
          ChangeNotifierProvider.value(value: NetworkStatus.instance),
        ],
        child: MaterialApp(theme: AppTheme.build(Brightness.dark), home: home),
      );

  /// A page with one button that runs [onTap], so what it opens can close.
  Widget launcher(void Function(BuildContext context) onTap) =>
      app(Builder(builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => onTap(context), child: const Text('Go'))))));

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(1179, 4500);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  Finder inSheet(Finder f) => find.descendant(of: find.byType(BottomSheet), matching: f);

  group('playlists are kept', () {
    test('new lists get names of their own, never empty and never too long', () {
      expect(settings.uniquePlaylistName('My playlist'), 'My playlist');
      settings.savePlaylist(Playlist(id: 'a', name: 'My playlist'));
      expect(settings.uniquePlaylistName('My playlist'), 'My playlist 2');
      settings.savePlaylist(Playlist(id: 'b', name: 'My playlist 2'));
      expect(settings.uniquePlaylistName('my playlist'), 'my playlist 3', reason: 'names differing only in case look the same');

      expect(Settings.playlistName('   '), 'My playlist');
      expect(Settings.playlistName('  Night \n  prayer '), 'Night prayer');
      expect(Settings.playlistName('x' * 200), hasLength(Settings.playlistNameMax));
      final long = 'y' * 80;
      settings.savePlaylist(Playlist(id: 'c', name: long));
      expect(settings.playlistById('c')!.name, hasLength(Settings.playlistNameMax), reason: 'cut when saved');
      final next = settings.uniquePlaylistName(long);
      expect(next, hasLength(Settings.playlistNameMax));
      expect(next, endsWith(' 2'));
    });

    test('ids never clash, even made in the same instant', () {
      final ids = <String>{};
      for (var i = 0; i < 200; i++) {
        final id = settings.newPlaylistId();
        settings.savePlaylist(Playlist(id: id, name: 'L$i'));
        ids.add(id);
      }
      expect(ids, hasLength(200));
      expect(settings.playlists, hasLength(200));
    });

    test('create, rename, reorder, add, remove and delete survive a restart', () async {
      final p = Playlist(id: 'a', name: 'Night', items: [const PlaylistItem(67, 1, 30), const PlaylistItem(32, 1, 30), const PlaylistItem(2, 285, 286)]);
      settings.savePlaylist(p);
      settings.savePlaylist(Playlist(id: 'b', name: 'Morning', items: [const PlaylistItem(36, 1, 83)]));
      p.name = '  Night   prayers ';
      settings.savePlaylist(p);
      p.items.insert(0, p.items.removeAt(2)); // drag the last to the top
      settings.savePlaylist(p);
      p.items.removeAt(1);
      settings.savePlaylist(p);
      p.items.add(const PlaylistItem(112, 1, 4));
      settings.savePlaylist(p);
      settings.removePlaylist('b');

      final again = Settings();
      await again.load();
      expect([for (final x in again.playlists) x.id], ['a']);
      final q = again.playlistById('a')!;
      expect(q.name, 'Night prayers');
      expect(_items(q), '2:285-286 32:1-30 112:1-4');
    });

    test('one unreadable list or bookmark does not lose the others', () async {
      SharedPreferences.setMockInitialValues({
        'playlists': jsonEncode([
          {'id': 'broken'}, // no name, no items
          Playlist(id: 'a', name: 'Night', items: [const PlaylistItem(67, 1, 30)]).toJson(),
          Playlist(id: 'a', name: 'Night again').toJson(), // the same id twice
          {
            'id': 'c',
            'n': '  ',
            'i': [
              {'s': 0, 'f': 1, 't': 1}, // no such surah
              {'s': 2, 'f': 5, 't': 3}, // ends before it starts
              {'s': 2, 'f': 1, 't': 5},
            ],
          },
        ]),
        'bookmarks': jsonEncode([
          {'s': 2, 'a': 255, 'n': 'Kursi', 't': 2000},
          {'s': 2}, // no ayah
          {'s': 200, 'a': 1, 't': 1500}, // no such surah
          {'s': 18, 'a': 10, 't': 1000},
        ]),
      });
      final s = Settings();
      await s.load();
      expect([for (final p in s.playlists) p.id], ['a', 'c']);
      expect(s.playlistById('a')!.name, 'Night');
      expect(s.playlistById('c')!.name, 'My playlist');
      expect(_items(s.playlistById('c')!), '2:1-5');
      expect([for (final b in s.bookmarks) '${b.surah}:${b.ayah}'], ['2:255', '18:10']);

      // The next save keeps them.
      s.saveBookmark(1, 1);
      final again = Settings();
      await again.load();
      expect([for (final b in again.bookmarks) '${b.surah}:${b.ayah}'], ['1:1', '2:255', '18:10']);
      expect(again.bookmarkOf(2, 255)!.note, 'Kursi');
    });

    test('bookmarks: newest first, a note keeps the place, removed ones stay removed', () async {
      settings.saveBookmark(2, 255);
      settings.saveBookmark(18, 10);
      settings.saveBookmark(67, 1);
      settings.saveBookmark(18, 10, note: 'The cave');
      settings.removeBookmark(2, 255);
      settings.saveBookmark(18, 10); // tapped again: still one, note kept
      final again = Settings();
      await again.load();
      expect([for (final b in again.bookmarks) '${b.surah}:${b.ayah}'], ['67:1', '18:10']);
      expect(again.bookmarkOf(18, 10)!.note, 'The cave');
      expect(again.bookmarkOf(2, 255), isNull);
    });
  });

  group('passages', () {
    SurahInfo s(int n) => _surahs[n - 1];

    test('labels: whole surah, one ayah, a range; a range past the surah is kept inside it', () {
      expect(itemLabel(s(1), const PlaylistItem(1, 1, 7)), 'Whole surah');
      expect(itemLabel(s(2), const PlaylistItem(2, 255, 255)), 'Ayah 255');
      expect(itemLabel(s(2), const PlaylistItem(2, 285, 286)), 'Ayahs 285–286');
      expect(itemLabel(s(67), const PlaylistItem(67, 0, 99)), 'Whole surah');
      expect(itemRange(s(67), const PlaylistItem(67, 40, 50)), (30, 30));
      expect(itemRange(s(2), const PlaylistItem(2, 9, 3)), (9, 9));
    });

    test('every ready list is a valid passage: 1 ≤ from ≤ to ≤ ayahs', () {
      for (final (name, items, _) in playlistTemplates) {
        for (final it in items) {
          final info = s(it.surah);
          expect(it.from >= 1 && it.from <= it.to && it.to <= info.ayahs, isTrue, reason: '$name: ${it.surah}:${it.from}-${it.to}');
        }
      }
    });
  });

  group('surah search', () {
    test('by number: only that surah, also as 067, 2:255 or in Arabic and Urdu digits', () {
      expect(_found('67'), [67]);
      expect(_found(' 067 '), [67]);
      expect(_found('٦٧'), [67]);
      expect(_found('۶۷'), [67]);
      expect(_found('2:255'), [2]);
      expect(_found('115'), isEmpty);
    });

    test('by name however it is spelt, with or without "Surah"', () {
      expect(_found('mulk'), [67]);
      expect(_found('yasin'), [36]);
      expect(_found('Surah Yaseen'), [36]);
      expect(_found('kahf'), contains(18)); // with Qaf and Al-Kafirun: the spellings meet
      expect(_found('The Cow'), contains(2));
    });

    test('Arabic names with or without harakat, also typed on an Urdu keyboard', () {
      expect(_found('الملك'), [67]);
      expect(_found('ملك'), contains(67));
      expect(_found('الفاتحة'), [1]);
      expect(_found('فاتحہ'), [1], reason: 'Urdu heh for ta marbuta');
      expect(_found('يس'), contains(36));
      expect(_found('سورہ یس'), contains(36), reason: 'Urdu yeh, and "Surah" in Urdu');
      expect(_found('سورة الكهف'), [18]);
      expect(_found('آل عمران'), [3]);
    });

    test('a query of signs alone finds nothing, an empty one everything', () {
      expect(_found('!!'), isEmpty);
      expect(_found('-'), isEmpty);
      expect(_found(''), hasLength(114));
    });
  });

  group('a playing list being edited', () {
    test('the run stays on the item playing when items move, change or go', () {
      final a = const PlaylistItem(1, 1, 7), b = PlaylistItem(67, 1, 30), c = PlaylistItem(112, 1, 4);
      final p = Playlist(id: 'p', name: 'Night', items: [a, b, c]);
      pb
        ..run = p
        ..runIndex = 1;

      p.items.insert(0, p.items.removeAt(1)); // Al-Mulk dragged to the top
      keepRunOnItem(pb, p, b, 3);
      expect(pb.runIndex, 0);
      expect(pb.runItem, same(b));

      p.items.insert(0, p.items.removeAt(2)); // another item moved above it
      keepRunOnItem(pb, p, b, 3);
      expect(pb.runIndex, 1);

      p.items[1] = const PlaylistItem(67, 10, 20); // its range changed in place
      keepRunOnItem(pb, p, b, 3);
      expect(pb.runIndex, 1);
      expect(pb.run, same(p));

      final now = p.items[1];
      p.items.removeAt(1); // the item playing removed
      keepRunOnItem(pb, p, now, 3);
      expect(pb.run, isNull, reason: 'the run leaves the list; the recitation plays on');
    });

    testWidgets('removing items on the playlist page keeps the run on what plays', (t) async {
      phone(t);
      final p = Playlist(id: 'p', name: 'Night', items: [const PlaylistItem(1, 1, 7), PlaylistItem(67, 1, 30), PlaylistItem(112, 1, 4)]);
      settings.savePlaylist(p);
      pb
        ..run = p
        ..runIndex = 1;
      await t.pumpWidget(launcher((context) => PlaylistScreen.open(context, 'p')));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();

      await t.tap(find.bySemanticsLabel('More for Al-Faatiha: change ayahs, remove'));
      await t.pumpAndSettle();
      await t.tap(inSheet(find.text('Remove')));
      await t.pumpAndSettle();
      expect(pb.runIndex, 0);
      expect(pb.runItem!.surah, 67, reason: 'Al-Mulk still plays, and Al-Ikhlaas comes next');
      expect(pb.run!.items[pb.runIndex + 1].surah, 112);

      await t.tap(find.bySemanticsLabel('More for Al-Mulk: change ayahs, remove'));
      await t.pumpAndSettle();
      await t.tap(inSheet(find.text('Remove')));
      await t.pumpAndSettle();
      expect(pb.run, isNull);
      await t.pump(const Duration(seconds: 5)); // the Undo bar goes
      await t.pumpAndSettle();
    });
  });

  /// Lets the player load: files are looked for on the disk, which takes
  /// real time.
  Future<void> loaded(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Back from the page on top.
  Future<void> back(WidgetTester t) async {
    await t.state<NavigatorState>(find.byType(Navigator).first).maybePop();
    await t.pumpAndSettle();
  }

  group('ready lists', () {
    testWidgets('play at once, without making a copy', (t) async {
      phone(t);
      await t.pumpWidget(app(const PlaylistsScreen()));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Play Friday'));
      await t.pump();
      expect(pb.run?.id, 'ready:friday');
      expect(pb.runItem!.surah, 18);
      expect(settings.playlists, isEmpty, reason: 'playing a ready list does not copy it');
      await loaded(t);
      expect(find.bySemanticsLabel('Pause Friday'), findsOneWidget);
    });

    testWidgets('Memorise Juz Amma repeats each surah 3 times', (t) async {
      final r = readyListById('juzamma')!;
      expect([for (final it in r.items) it.surah], [for (var n = 78; n <= 114; n++) n]);
      expect(r.items.every((it) => it.reps == 3), isTrue);
      for (final it in r.items) {
        expect((it.from, it.to), (1, _surahs[it.surah - 1].ayahs), reason: 'surah ${it.surah} whole');
      }
    });

    testWidgets('Save a copy makes it yours; Edit opens that copy, not a second one', (t) async {
      phone(t);
      await t.pumpWidget(app(const PlaylistsScreen()));
      await t.tap(find.bySemanticsLabel(RegExp('^Open Before sleep')));
      await t.pumpAndSettle();
      expect(find.text('Before sleep'), findsOneWidget);
      expect(find.text('Reminder'), findsNothing, reason: 'a ready list has no reminder of its own until it is yours');

      await t.tap(find.text('Save a copy'));
      await t.pump();
      expect(settings.playlists, hasLength(1));
      final copy = settings.playlists.single;
      expect(copy.name, 'Before sleep');
      expect(copy.ready, 'sleep');
      expect(copy.remind, isFalse, reason: 'its reminder waits until it is turned on');
      expect(_items(copy), '67:1-30 32:1-30 2:285-286');
      expect(find.text('Saved as yours'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();

      await t.tap(find.bySemanticsLabel('Edit: saves a copy of Before sleep'));
      await t.pumpAndSettle();
      expect(settings.playlists, hasLength(1));
      expect(find.bySemanticsLabel('Add surahs or ayahs'), findsOneWidget, reason: 'the copy opened, to edit');
      expect(find.text('Reminder'), findsOneWidget);

      await back(t);
      expect(find.text('Saved'), findsOneWidget, reason: 'the ready card says a copy is kept');
    });

    testWidgets('Shuffle and Repeat stay on until turned off, and are kept', (t) async {
      phone(t);
      await t.pumpWidget(launcher((context) => PlaylistScreen.openReady(context, readyListById('morning')!)));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      expect(find.text('Stops after Ar-Rahmaan.'), findsOneWidget);

      await t.tap(find.bySemanticsLabel('Shuffle'));
      await t.pump();
      expect(find.text('A new order, then it stops.'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Repeat the playlist'));
      await t.pump();
      expect(find.text('A new order every round, and it keeps going.'), findsOneWidget);
      final ready = ReadyPlaylists.of(settings.prefs).byPlaylistId('ready:morning')!;
      expect((ready.shuffle, ready.repeat), (true, true));
      expect(jsonDecode(settings.prefs.getString('ready_modes')!), {
        'morning': {'rp': true, 'sh': true},
      });

      await t.tap(find.bySemanticsLabel('Shuffle'));
      await t.pump();
      expect(find.text('Starts again after Ar-Rahmaan.'), findsOneWidget);
      expect(ready.shuffle, isFalse);
    });
  });

  group('the playlist page', () {
    testWidgets('a new list left empty is not kept; a filled one is, with a name of its own', (t) async {
      phone(t);
      await t.pumpWidget(app(const PlaylistsScreen()));
      expect(find.text('Make your first playlist'), findsOneWidget);
      await t.tap(find.text('New playlist'));
      await t.pumpAndSettle();
      expect(find.text('Nothing here yet'), findsOneWidget);
      expect(find.text('My playlist'), findsOneWidget);
      expect(settings.playlists, hasLength(1));
      await back(t);
      expect(settings.playlists, isEmpty, reason: 'nothing was added: no empty "My playlist" left behind');

      await t.tap(find.text('New playlist'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add surahs or ayahs'));
      await t.pumpAndSettle();
      expect(find.text('Add to My playlist'), findsOneWidget);
      expect(find.bySemanticsLabel('Pick surahs to add'), findsOneWidget);
      await t.enterText(inSheet(find.byType(TextField)), '67');
      await t.pumpAndSettle();
      await t.tap(inSheet(find.text('Al-Mulk')));
      await t.pump();
      await t.tap(find.bySemanticsLabel('Add 1 to My playlist'));
      await t.pumpAndSettle();
      expect(find.text('Al-Mulk'), findsOneWidget);
      await back(t);
      expect(settings.playlists, hasLength(1));
      expect(settings.playlists.single.name, 'My playlist');
      expect(_items(settings.playlists.single), '67:1-30');
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();

      await t.tap(find.text('New playlist'));
      await t.pumpAndSettle();
      expect(find.text('My playlist 2'), findsOneWidget);
    });

    testWidgets('deleting asks first, leaves a run of that list, and the page closes on the list', (t) async {
      phone(t);
      final p = Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30), PlaylistItem(32, 1, 30)]);
      settings.savePlaylist(p);
      pb
        ..run = p
        ..runIndex = 0;
      await t.pumpWidget(app(const PlaylistsScreen()));
      await t.tap(find.bySemanticsLabel(RegExp('^Open Night')));
      await t.pumpAndSettle();

      Future<void> delete() async {
        await t.tap(find.bySemanticsLabel('More: rename, duplicate, delete'));
        await t.pumpAndSettle();
        await t.tap(inSheet(find.text('Delete')));
        await t.pumpAndSettle();
      }

      await delete();
      expect(find.text('Delete Night?'), findsOneWidget);
      await t.tap(find.text('Keep'));
      await t.pumpAndSettle();
      expect(settings.playlistById('p'), isNotNull);
      expect(pb.run, same(p));

      await delete();
      await t.tap(find.text('Delete'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(find.text('Night'), findsOneWidget, reason: 'the closing page shows the list, not a blank page');
      await t.pumpAndSettle();
      expect(settings.playlistById('p'), isNull);
      expect(pb.run, isNull, reason: 'the deleted list is not played on');
      expect(find.text('Night'), findsNothing);
    });

    testWidgets('a long name is cut to ${Settings.playlistNameMax} letters', (t) async {
      phone(t);
      settings.savePlaylist(Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30)]));
      await t.pumpWidget(launcher((context) => PlaylistScreen.open(context, 'p')));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('More: rename, duplicate, delete'));
      await t.pumpAndSettle();
      await t.tap(inSheet(find.text('Rename')));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Night'), 'n' * 150);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(settings.playlistById('p')!.name, hasLength(Settings.playlistNameMax));
    });

    testWidgets('a surah the reciter did not record is saved and shown with its stand-in', (t) async {
      phone(t);
      expect(reciterById('ov.sudaisshuraimurdu').has(2), isFalse);
      settings.savePlaylist(Playlist(
          id: 'p', name: 'Night', reciterId: 'ov.sudaisshuraimurdu', items: [PlaylistItem(2, 285, 286), PlaylistItem(67, 1, 30)]));
      await t.pumpWidget(launcher((context) => PlaylistScreen.open(context, 'p')));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      // Sudais recites Al-Baqarah for the pair, with ayah timings: the passage
      // plays as chosen.
      expect(find.textContaining('Ayahs 285–286'), findsOneWidget);
      expect(find.textContaining('the surahs it recorded play as a whole surah'), findsOneWidget);
      expect(find.text('6.0 MB'), findsOneWidget, reason: 'two surahs still to save');

      await t.tap(find.text('Save offline'));
      await t.pumpAndSettle();
      expect(dl.saved, ['2:ar.abdurrahmaansudais', '67:ov.sudaisshuraimurdu']);
      expect(find.text('Night is saved on this phone'), findsOneWidget);
      expect(find.text('Saved offline'), findsOneWidget);
      expect(find.text('2.0 MB'), findsOneWidget, reason: 'what the two downloads took');
      await t.pump(const Duration(seconds: 3)); // the toast goes
    });

    testWidgets('the length and the size are real, or not shown', (t) async {
      phone(t);
      settings.savePlaylist(Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30), PlaylistItem(112, 1, 4)]));
      settings.savePlaylist(Playlist(id: 'q', name: 'Untimed', reciterId: 'ov.badrturki', items: [PlaylistItem(67, 1, 30)]));
      await t.pumpWidget(app(const PlaylistsScreen()));
      await t.pumpAndSettle();
      // 30 ayahs of 10 s, then 4.
      expect(find.text('2 items · 6 min'), findsOneWidget);
      expect(find.text('1 item'), findsOneWidget, reason: 'a recording not played yet has no length to show');

      await t.tap(find.bySemanticsLabel(RegExp('^Open Night')));
      await t.pumpAndSettle();
      expect(find.text('Whole surah · 5 min'), findsOneWidget);
      expect(find.text('Whole surah · 40 sec'), findsOneWidget);
      expect(find.text('6.0 MB'), findsOneWidget);

      await back(t);
      await t.tap(find.bySemanticsLabel(RegExp('^Open Untimed')));
      await t.pumpAndSettle();
      expect(find.text('Whole surah'), findsOneWidget, reason: 'no length for a recording not played yet');
      expect(find.text('3.0 MB'), findsOneWidget);
      await back(t);

      NetworkStatus.instance.debugSet(NetKind.offline);
      settings.savePlaylist(Playlist(id: 'r', name: 'Offline', items: [PlaylistItem(36, 1, 83)]));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^Open Offline')));
      await t.pumpAndSettle();
      expect(find.text('1 surah'), findsOneWidget, reason: 'offline, the size is not known: the count is shown instead');
    });

    testWidgets('each item repeats as often as it is set to, and that is kept', (t) async {
      phone(t);
      settings.savePlaylist(Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30)]));
      await t.pumpWidget(launcher((context) => PlaylistScreen.open(context, 'p')));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      final seen = <int>[];
      for (var i = 0; i < 5; i++) {
        await t.tap(find.bySemanticsLabel(RegExp('^Repeat Al-Mulk')));
        await t.pump();
        seen.add(settings.playlistById('p')!.items.single.reps);
      }
      expect(seen, [2, 3, 5, 7, 1]);
      await t.tap(find.bySemanticsLabel(RegExp('^Repeat Al-Mulk')));
      await t.pump();
      expect(find.text('×2'), findsOneWidget);
      expect(find.text('1 item, each ×2 · 10 min'), findsOneWidget);

      final again = Settings();
      await again.load();
      expect(again.playlistById('p')!.items.single.reps, 2);
    });

    testWidgets('swipe left removes an item, Undo puts it back in its place', (t) async {
      phone(t);
      settings.savePlaylist(Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30), PlaylistItem(32, 1, 30), PlaylistItem(112, 1, 4)]));
      await t.pumpWidget(launcher((context) => PlaylistScreen.open(context, 'p')));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      await t.drag(find.text('As-Sajda'), const Offset(-600, 0));
      await t.pumpAndSettle();
      expect(_items(settings.playlistById('p')!), '67:1-30 112:1-4');
      expect(find.text('Removed As-Sajda'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(_items(settings.playlistById('p')!), '67:1-30 32:1-30 112:1-4');
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
    });

    testWidgets('tap an item to play from it; tap it again for the player', (t) async {
      phone(t);
      final p = Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30), PlaylistItem(32, 1, 30)]);
      settings.savePlaylist(p);
      await t.pumpWidget(launcher((context) => PlaylistScreen.open(context, 'p')));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^Play from As-Sajda')));
      await t.pump();
      expect(pb.run, same(p));
      expect(pb.runIndex, 1);
      await loaded(t);
      expect(find.text('Playing now'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause Night'), findsOneWidget);
    });

    testWidgets('a reminder is turned on only with notifications allowed', (t) async {
      phone(t);
      final ask = PlaylistScreen.askForNotifications;
      final reschedule = Reminders.instance.requestReschedule;
      addTearDown(() {
        PlaylistScreen.askForNotifications = ask;
        Reminders.instance.requestReschedule = reschedule;
      });
      var allowed = false, asked = 0, rescheduled = 0;
      PlaylistScreen.askForNotifications = () async {
        asked++;
        return allowed;
      };
      Reminders.instance.requestReschedule = () => rescheduled++;
      settings.savePlaylist(Playlist(id: 'p', name: 'Night', remindAt: 22 * 60 + 30, items: [PlaylistItem(67, 1, 30)]));
      await t.pumpWidget(launcher((context) => PlaylistScreen.open(context, 'p')));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);

      await t.tap(find.text('Reminder'));
      await t.pumpAndSettle();
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(asked, 1);
      expect(settings.playlistById('p')!.remind, isFalse);
      expect(find.textContaining('Notifications are blocked'), findsOneWidget);

      allowed = true;
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(settings.playlistById('p')!.remind, isTrue);
      expect(inSheet(find.text('10:30 PM every night')), findsOneWidget);
      expect(rescheduled, greaterThan(0));

      await t.tap(find.bySemanticsLabel('Saturday'));
      await t.tap(find.bySemanticsLabel('Sunday'));
      await t.pumpAndSettle();
      expect(settings.playlistById('p')!.days, {1, 2, 3, 4, 5});
      expect(inSheet(find.text('Weekdays at 10:30 PM')), findsOneWidget);
      Navigator.of(t.element(find.byType(Switch))).pop();
      await t.pumpAndSettle();
      expect(find.text('10:30 PM nightly'), findsNothing, reason: 'not every night now');
      expect(find.bySemanticsLabel('Reminder: Weekdays at 10:30 PM. Change'), findsOneWidget);
    });
  });

  group('the Add sheet', () {
    Future<void> open(WidgetTester t, Playlist p) async {
      settings.savePlaylist(p);
      await t.pumpWidget(launcher((context) => PlaylistScreen.open(context, p.id)));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Add surahs or ayahs'));
      await t.pumpAndSettle();
    }

    testWidgets('several surahs at once, in the order picked, one of them only some ayahs', (t) async {
      phone(t);
      await open(t, Playlist(id: 'p', name: 'Night', items: [PlaylistItem(1, 1, 7)]));
      final field = inSheet(find.byType(TextField));
      await t.enterText(field, 'mulk');
      await t.pumpAndSettle();
      await t.tap(inSheet(find.text('Al-Mulk')));
      await t.pump();
      await t.enterText(field, '2');
      await t.pumpAndSettle();
      await t.tap(inSheet(find.text('Al-Baqara')));
      await t.pump();
      expect(find.text('2 picked'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Choose ayahs of Al-Baqara'));
      await t.pumpAndSettle();
      expect(find.text('Whole surah, 286 ayahs'), findsOneWidget);

      // Turned far up, From takes To along with it.
      await t.drag(find.bySemanticsLabel('From ayah'), const Offset(0, -12000));
      await t.pumpAndSettle();
      expect(find.text('1 ayah'), findsOneWidget);
      expect(inSheet(find.text('Ayah 286')), findsOneWidget);

      // One step at a time: the ayah above To, then the one above From.
      final to = t.getRect(find.bySemanticsLabel('To ayah'));
      await t.tapAt(Offset(to.center.dx, to.top + 10));
      await t.pumpAndSettle();
      expect(inSheet(find.text('Ayahs 286')), findsNothing);
      expect(inSheet(find.text('Ayah 285')), findsOneWidget, reason: 'To one less takes From with it');
      await t.tap(inSheet(find.text('Whole surah')).last);
      await t.pumpAndSettle();
      final from = t.getRect(find.bySemanticsLabel('From ayah'));
      await t.tapAt(Offset(from.center.dx, from.bottom - 10));
      await t.pumpAndSettle();
      expect(find.text('285 ayahs'), findsOneWidget);
      expect(inSheet(find.text('Ayahs 2–286')), findsOneWidget);

      await t.tap(find.bySemanticsLabel('Add 2 to Night'));
      await t.pumpAndSettle();
      expect(_items(settings.playlistById('p')!), '1:1-7 67:1-30 2:2-286');
      expect(find.text('Added 2 to Night'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('what is playing now goes in with one tap, and out with another', (t) async {
      phone(t);
      pb
        ..hasSession = true
        ..surah = 18
        ..ayah = 10;
      await open(t, Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30)]));
      expect(find.text('Al-Kahf · ayah 10'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Add Al-Kahf, paused'));
      await t.pump();
      expect(_items(settings.playlistById('p')!), '67:1-30 18:1-110');
      expect(find.text('Added'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Al-Kahf added. Tap to undo'));
      await t.pump();
      expect(_items(settings.playlistById('p')!), '67:1-30');

      // A passage in the list already is not added twice.
      pb.surah = 67;
      settings.update((_) {});
      await t.pump();
      expect(find.text('In the list'), findsOneWidget);
      await t.tap(find.text('In the list'));
      await t.pump();
      expect(_items(settings.playlistById('p')!), '67:1-30');
    });

    testWidgets('a search that finds nothing says so and clears', (t) async {
      phone(t);
      await open(t, Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30)]));
      await t.enterText(inSheet(find.byType(TextField)), 'tahajjud');
      await t.pumpAndSettle();
      expect(find.text('No surah matches “tahajjud”'), findsOneWidget);
      await t.tap(find.text('Clear search'));
      await t.pumpAndSettle();
      expect(find.text('All 114 surahs'), findsOneWidget);
      expect(inSheet(find.text('Al-Faatiha')), findsOneWidget);
    });
  });

  group('adding from the player', () {
    testWidgets('the same passage added twice from the player is refused', (t) async {
      phone(t);
      settings.savePlaylist(Playlist(id: 'p', name: 'Night', items: [PlaylistItem(67, 1, 30)]));
      await t.pumpWidget(launcher((context) => showAddToPlaylist(context, const PlaylistItem(67, 1, 30))));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      expect(find.text('1 item'), findsOneWidget);
      await t.tap(find.text('Night'));
      await t.pumpAndSettle();
      expect(find.text('Al-Mulk is in Night already'), findsOneWidget);
      expect(settings.playlistById('p')!.items, hasLength(1));
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();

      await t.pumpWidget(launcher((context) => showAddToPlaylist(context, const PlaylistItem(2, 255, 255))));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      await t.tap(find.text('Night'));
      await t.pumpAndSettle();
      expect(find.text('Added to Night'), findsOneWidget);
      expect(_items(settings.playlistById('p')!), '67:1-30 2:255-255');
      await t.pump(const Duration(seconds: 3));
    });
  });

  group('the surah picker', () {
    testWidgets('number and Arabic search, the open surah marked, a missing surah with its stand-in', (t) async {
      phone(t);
      await t.pumpWidget(launcher((context) => showSurahPicker(context, title: 'Play a surah', reciter: reciterById('ov.sudaisshuraimurdu'), current: 67)));
      await t.tap(find.text('Go'));
      await t.pumpAndSettle();
      final field = inSheet(find.byType(TextField));

      await t.enterText(field, '67');
      await t.pumpAndSettle();
      expect(inSheet(find.byType(ListTile)), findsOneWidget);
      expect(find.text('Open now · 30 ayahs'), findsOneWidget, reason: 'marked, and not "playing" when nothing plays');

      await t.enterText(field, 'الملك');
      await t.pumpAndSettle();
      expect(inSheet(find.text('Al-Mulk')), findsOneWidget);
      expect(inSheet(find.byType(ListTile)), findsOneWidget);

      await t.enterText(field, '2');
      await t.pumpAndSettle();
      expect(inSheet(find.text('Al-Baqara')), findsOneWidget);
      expect(find.textContaining('recites it, without Urdu'), findsOneWidget, reason: 'the pair did not record it; Sudais recites it');
    });
  });
}
