import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'data/api.dart';
import 'data/cache_store.dart';
import 'data/downloads.dart';
import 'data/models.dart';
import 'data/network.dart';
import 'data/offline_sync.dart';
import 'data/repository.dart';
import 'state/analytics.dart';
import 'state/app_update.dart';
import 'state/catalog_board.dart';
import 'state/audio_handler.dart';
import 'state/home_picks.dart';
import 'state/listening_log.dart';
import 'state/news.dart';
import 'state/playback.dart';
import 'state/reminders.dart';
import 'state/settings.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent));
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Lets browser-based UI tests find widgets by their labels (web only).
  if (kIsWeb && Uri.base.queryParameters['a11y'] == '1') SemanticsBinding.instance.ensureSemantics();

  // The app carries on after either of these, so neither counts as a crash.
  final present = FlutterError.onError;
  FlutterError.onError = (d) {
    present?.call(d);
    Analytics.instance.crash(d.exception, d.stack, fatal: false);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (e, s) {
    Analytics.instance.crash(e, s, fatal: false);
    return false; // and print it as usual
  };

  final services = await AppServices.create();
  runApp(OneVerseApp(services: services));
  services.afterFirstFrame();
}

/// Every long-lived object, created once at start-up.
class AppServices {
  final Settings settings;
  final QuranRepository repo;
  final Downloads downloads;
  final OfflineSync sync;
  final ListeningLog log;
  final Playback playback;

  AppServices._(this.settings, this.repo, this.downloads, this.sync, this.log, this.playback);

  static Future<AppServices> create({OvAudioHandler? handler}) async {
    await CacheStore.instance.init().catchError((Object e) => debugPrint('Storage: $e'));
    await NetworkStatus.instance.init();
    final settings = Settings();
    await settings.load();
    // The admin panel's changes to the catalog, as last heard: the saved
    // copies and the person's choices follow them from the start.
    await CatalogBoard.instance.load();
    final repo = QuranRepository();
    await repo.init();
    await HomePicks.instance.load();
    CatalogBoard.instance.keepShown(settings, repo);
    final downloads = Downloads(repo)..onQuranProgress = Reminders.instance.showDownloadProgress;
    await downloads.init();
    final sync = OfflineSync(repo, translationId: settings.translationId, reciterId: settings.reciterId, enabled: () => settings.wifiPrefetch);
    await sync.init();
    final log = ListeningLog();
    await log.init();
    if (kIsWeb && Uri.base.queryParameters['demo'] == '1') _seedDemo(settings, log);

    var h = handler;
    if (h == null) {
      // Large buffers so a weak connection does not stop the recitation.
      final player = AudioPlayer(
        audioLoadConfiguration: const AudioLoadConfiguration(
          androidLoadControl: AndroidLoadControl(
            minBufferDuration: Duration(seconds: 60),
            maxBufferDuration: Duration(minutes: 4),
            bufferForPlaybackDuration: Duration(milliseconds: 1500),
            bufferForPlaybackAfterRebufferDuration: Duration(seconds: 4),
            prioritizeTimeOverSizeThresholds: true,
            backBufferDuration: Duration(seconds: 30),
          ),
          darwinLoadControl: DarwinLoadControl(preferredForwardBufferDuration: Duration(minutes: 2)),
        ),
      );
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
        // Headphones unplugged: pause instead of playing out loud.
        session.becomingNoisyEventStream.listen((_) => player.pause());
        h = await AudioService.init(
          builder: () => OvAudioHandler(player),
          config: const AudioServiceConfig(
            androidNotificationChannelId: 'com.nasihun.oneverse.playback',
            androidNotificationChannelName: 'Recitation',
            androidNotificationIcon: 'drawable/ic_ov_notification',
            androidNotificationOngoing: true,
            androidStopForegroundOnPause: true,
            notificationColor: Color(0xFF064E3B),
            artDownscaleWidth: 512,
            artDownscaleHeight: 512,
          ),
        );
      } catch (e) {
        debugPrint('Audio service unavailable: $e');
        h = OvAudioHandler(player);
      }
    }

    final playback = Playback(repo: repo, settings: settings, downloads: downloads, log: log, sync: sync, handler: h);
    await playback.restore(); // reads the saved place only; the text loads later
    CatalogBoard.instance.onChange = () {
      unawaited(downloads.dropUnchosen());
      CatalogBoard.instance.keepShown(settings, repo);
      // A recitation that plays goes on; one that is paused gets the reciter now chosen.
      if (!playback.playing) unawaited(playback.reload());
    };

    settings.addListener(() {
      sync.translationId = settings.translationId;
      sync.reciterId = settings.reciterId;
      News.instance.languageMayHaveChanged();
    });
    unawaited(Reminders.instance.init());
    Analytics.instance.watch(settings: settings, playback: playback, downloads: downloads, log: log);
    AppUpdate.instance = AppUpdate(playing: () => playback.playing);
    News.instance = News(readsUrdu: () => repo.translationById(settings.translationId).urdu);
    Api.instance.dio.interceptors.add(Analytics.instance.interceptor);
    return AppServices._(settings, repo, downloads, sync, log, playback);
  }

  /// Work that can wait until the app is on screen.
  void afterFirstFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(Analytics.instance.start());
      unawaited(sync.refreshStats());
      unawaited(downloads.trimStreamCache());
      // run() checks the "Download on Wi-Fi" setting and the 6-hour gap.
      unawaited(Future.delayed(const Duration(seconds: 4), sync.run));
    });
  }
}

class OneVerseApp extends StatelessWidget {
  final AppServices services;
  const OneVerseApp({super.key, required this.services});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: services.settings),
        ChangeNotifierProvider.value(value: services.repo),
        ChangeNotifierProvider.value(value: services.downloads),
        ChangeNotifierProvider.value(value: services.sync),
        ChangeNotifierProvider.value(value: services.log),
        ChangeNotifierProvider.value(value: services.playback),
        ChangeNotifierProvider.value(value: NetworkStatus.instance),
        ChangeNotifierProvider.value(value: HomePicks.instance),
      ],
      child: Selector<Settings, ThemeMode>(
        selector: (_, s) => s.themeMode,
        builder: (context, mode, _) => MaterialApp(
          title: 'One Verse',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(Brightness.light),
          darkTheme: AppTheme.build(Brightness.dark),
          themeMode: mode,
          navigatorObservers: [Analytics.instance.observer],
          home: const Shell(),
        ),
      ),
    );
  }
}

/// Sample listening history for store screenshots taken from the web build
/// (`?demo=1`). Never runs on phones.
void _seedDemo(Settings settings, ListeningLog log) {
  settings.prefs
    ..setInt('session_surah', 67)
    ..setInt('session_ayah', 12);
  final q = Uri.base.queryParameters;
  final script = QuranScript.values.where((s) => s.name == q['script']).firstOrNull;
  if (script != null) settings.update((x) => x.script = script);
  if (q['tr'] != null) settings.setTranslation(q['tr']!);
  final now = DateTime.now();
  const reciters = ['ar.alafasy', 'ar.alafasy', 'ar.abdurrahmaansudais', 'ov.luhaidan', 'ar.mahermuaiqly'];
  const surahs = [67, 18, 36, 55, 1, 56, 67];
  for (var i = 1; i <= 46; i++) {
    if (i == 15 || i == 16 || i == 38) continue;
    final day = DateTime(now.year, now.month, now.day - i, 6 + (i * 5) % 16, 10);
    final minutes = 12 + (i * 7) % 29;
    log.add(minutes * 60, reciterId: reciters[i % reciters.length], surah: surahs[i % surahs.length], at: day);
    for (var a = 0; a < minutes; a++) {
      log.addAyah(at: day);
    }
  }
  log.add(14 * 60, reciterId: 'ar.alafasy', surah: 67, at: DateTime(now.year, now.month, now.day, now.hour > 7 ? 7 : 0, 20));
  for (var a = 0; a < 11; a++) {
    log.addAyah(at: now);
  }
}
