// What the Progress tests share: the services the Progress screen reads,
// with no network, no audio and no notifications plugin, and a listening
// history like the Progress board's.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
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
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/screens/progress_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The board's day: Friday 25 December 2026, early evening.
final boardNow = DateTime(2026, 12, 25, 18, 40);

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-progress';
}

class _Repo extends QuranRepository {
  _Repo(CacheStore store, List<SurahInfo> surahs) : super(store: store) {
    this.surahs = surahs;
  }
  @override
  Future<void> init() async {}
  @override
  Future<void> loadProfiles() async {}
  @override
  Future<void> loadTranslationList() async {}
}

/// The fonts in the app, so text is as wide as on a phone.
Future<void> loadAppFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in manifest) {
    final loader = FontLoader(f['family'] as String);
    for (final font in f['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

class ProgressWorld {
  late final Settings settings;
  late final QuranRepository repo;
  late final Downloads downloads;
  late final OfflineSync sync;
  late final ListeningLog log;
  late final Playback pb;

  /// [session]: a place to continue from, as after listening.
  static Future<ProgressWorld> create({bool session = true}) async {
    final w = ProgressWorld();
    SharedPreferences.setMockInitialValues(session ? {'session_surah': 67, 'session_ayah': 12} : {});
    NetworkStatus.instance.debugSet(NetKind.unmetered);
    final store = _FilesStore();
    CacheStore.instance = store;
    w.settings = Settings();
    await w.settings.load();
    final surahs = [
      for (final j in jsonDecode(await rootBundle.loadString('assets/data/surahs.json')) as List) SurahInfo.fromJson(j as Map<String, dynamic>),
    ];
    w.repo = _Repo(store, surahs);
    w.downloads = Downloads(w.repo);
    w.sync = OfflineSync(w.repo);
    w.log = ListeningLog(store: store);
    final player = AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
    w.pb = Playback(repo: w.repo, settings: w.settings, downloads: w.downloads, log: w.log, sync: w.sync, handler: OvAudioHandler(player));
    if (session) await w.pb.restore();
    return w;
  }

  /// The board's three months: minutes a day in October, November and
  /// December 2026 (up to the 25th, not yet listened to), mostly at night and
  /// early in the morning, mostly Alafasy and Al-Mulk; 41 surahs heard whole.
  void seedBoard() {
    const months = {
      10: [12, 35, 0, 8, 15, 0, 10, 18, 41, 0, 0, 14, 22, 9, 0, 38, 16, 12, 0, 20, 11, 17, 45, 13, 0, 21, 18, 24, 10, 0, 15],
      11: [18, 22, 0, 25, 14, 55, 20, 0, 26, 21, 19, 33, 50, 24, 11, 22, 28, 7, 23, 47, 20, 16, 0, 29, 12, 22, 44, 0, 19, 26],
      12: [24, 18, 31, 52, 0, 12, 27, 22, 9, 26, 48, 21, 0, 15, 23, 30, 8, 46, 25, 14, 0, 21, 6, 28, 0],
    };
    const reciters = ['ar.alafasy', 'ar.alafasy', 'ov.idreesabkar', 'ar.alafasy', 'ov.faresabbad', 'ov.idreesabkar'];
    const surahs = [67, 18, 67, 36, 18, 67, 55];
    var i = 0;
    for (final MapEntry(key: month, value: mins) in months.entries) {
      for (final (d, m) in mins.indexed) {
        if (m == 0) continue;
        final r = reciters[i % reciters.length], s = surahs[i % surahs.length];
        // About 45% from 9 to 11 at night, 20% from 5 to 7 in the morning.
        final night = (m * 60 * 0.45).round(), dawn = (m * 60 * 0.2).round(), rest = m * 60 - night - dawn;
        log.add(night, reciterId: r, surah: s, at: DateTime(2026, month, d + 1, 21 + i % 2, 5));
        log.add(dawn, reciterId: r, surah: s, at: DateTime(2026, month, d + 1, 5 + i % 2, 10));
        log.add(rest, reciterId: r, surah: s, at: DateTime(2026, month, d + 1, 12 + (i * 5) % 11, 30));
        for (var a = 0; a < m * 7; a++) {
          log.addAyah(at: DateTime(2026, month, d + 1, 21));
        }
        i++;
      }
    }
    // Whole surahs: the last 35, and 1, 18, 36, 55, 56, 67.
    for (final n in [1, 18, 36, 55, 56, 67, for (var n = 80; n <= 114; n++) n]) {
      for (var a = 1; a <= ayahCounts[n - 1]; a++) {
        log.addAyah(surah: n, ayah: a, at: DateTime(2026, 12, 3, 21));
      }
    }
  }

  Future<void> dispose() async {
    pb.dispose();
    await log.flush();
  }

  Widget app(Widget home, {Brightness theme = Brightness.dark, Key? key}) => MultiProvider(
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
            theme: AppTheme.build(theme),
            home: home,
          ),
        ),
      );

  /// The Progress tab on the board's day, as the shell shows it.
  Widget progress({DateTime? now, Brightness theme = Brightness.dark, Key? key}) {
    final at = now ?? boardNow;
    return app(Scaffold(body: ProgressScreen(now: () => at)), theme: theme, key: key);
  }
}
