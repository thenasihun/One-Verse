import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/downloads.dart';
import '../data/models.dart' show ListenMode;
import 'analytics_firebase.dart';
import 'listening_log.dart';
import 'playback.dart';
import 'settings.dart';

/// Where the statistics go: Firebase on Android, a list in tests.
abstract class AnalyticsSink {
  /// False when this build has no Firebase config (a fork, a test, the web).
  Future<bool> connect();
  Future<void> collect(bool on);
  void event(String name, Map<String, Object> params);
  void screen(String name);
  void property(String name, String value);
  void crash(Object error, StackTrace? stack, {required bool fatal});

  /// Times one API request; call the result with the answer's status.
  void Function(int? status) request(String url, String method);

  /// The random code this install is known by, needed to delete its data.
  Future<String?> code();

  /// Clears what is on the phone and starts over with a new code.
  Future<void> forget();
}

/// What the person has been told or has chosen about the statistics.
enum StatsChoice {
  /// Not told yet: nothing is collected.
  none,

  /// Told, outside Europe, and did not turn it off.
  told,

  /// Said yes.
  allowed,

  /// Said no, or turned it off later.
  off,
}

/// Statistics about how the app is used, and crash reports.
///
/// Nothing is sent before the person has seen the notice. In the EEA, the UK
/// and Switzerland nothing is sent unless they say yes. It can be turned off
/// at any time in Settings. No name, no account, no advertising ID, and never
/// anything the person typed (notes, playlist names, searches).
class Analytics extends ChangeNotifier {
  Analytics({AnalyticsSink? sink, Future<String?> Function()? timezone})
      : _sink = sink ?? FirebaseSink(),
        _timezone = timezone ?? _phoneTimezone;

  static Analytics instance = Analytics();

  static const _choiceKey = 'stats_choice';
  static const _codesKey = 'stats_codes';

  final AnalyticsSink _sink;
  final Future<String?> Function() _timezone;
  SharedPreferences? _prefs;
  bool _connected = false;
  final _ready = Completer<void>();

  /// Done once the choice is known and Firebase answered (or is not there).
  Future<void> get ready => _ready.future;

  StatsChoice choice = StatsChoice.none;

  /// In a country where the law asks for a yes first. True until known.
  bool askFirst = true;

  bool get available => _connected;
  bool get on => _connected && (choice == StatsChoice.allowed || (choice == StatsChoice.told && !askFirst));

  /// The notice is due: never seen, or seen elsewhere and now in Europe.
  bool get noticeDue => _connected && (choice == StatsChoice.none || (choice == StatsChoice.told && askFirst));

  static Future<String?> _phoneTimezone() async {
    try {
      return (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      return null;
    }
  }

  /// The EEA, the UK and Switzerland, told by the phone's time zone. The
  /// phone's language is no guide: "English (UK)" is common in Pakistan.
  /// European zones are all counted except Turkey's and Russia's main ones;
  /// an unknown zone counts as Europe, so the person is asked.
  static bool isEurope(String? zone) {
    if (zone == null || !zone.contains('/') || zone.startsWith('Etc/')) return true;
    if (const {'Europe/Istanbul', 'Europe/Moscow'}.contains(zone)) return false;
    return zone.startsWith('Europe/') ||
        const {
          'Arctic/Longyearbyen', 'Asia/Nicosia', 'Asia/Famagusta', 'Atlantic/Azores', 'Atlantic/Canary', 'Atlantic/Madeira', //
          'Atlantic/Reykjavik', 'Atlantic/Faroe', 'Africa/Ceuta', 'America/Cayenne', 'America/Guadeloupe', 'America/Martinique',
          'America/Marigot', 'Indian/Reunion', 'Indian/Mayotte',
        }.contains(zone);
  }

  /// Runs after the first frame, so it never slows the app's start.
  Future<void> start() async {
    if (_ready.isCompleted) return;
    try {
      final p = _prefs = await SharedPreferences.getInstance();
      choice = StatsChoice.values.asNameMap()[p.getString(_choiceKey)] ?? StatsChoice.none;
      askFirst = isEurope(await _timezone());
      _connected = await _sink.connect();
      if (_connected) await _sink.collect(on);
    } catch (e) {
      _connected = false;
      debugPrint('Statistics off: $e');
    }
    _ready.complete();
    if (on) _begin();
    notifyListeners();
  }

  Future<void> choose(StatsChoice c) async {
    final was = on;
    choice = c;
    if (was && !on) await _keepCode(); // the last chance to read it
    await _prefs?.setString(_choiceKey, c.name);
    await _follow(was);
  }

  /// The app is in front again, perhaps in another country: someone who was
  /// only told is not counted in Europe.
  Future<void> resumed() async {
    if (!_connected || choice != StatsChoice.told) return;
    final ask = isEurope(await _timezone());
    if (ask == askFirst) return;
    final was = on;
    askFirst = ask;
    await _follow(was);
  }

  Future<void> _follow(bool was) async {
    if (_connected) await _sink.collect(on);
    if (on && !was) _begin();
    notifyListeners();
  }

  /// Google's code for this install is only there while statistics are on, and
  /// a new one comes each time they are turned on again. All are kept on the
  /// phone, so what was sent can be deleted later too.
  Future<void> _keepCode() async {
    final code = await _sink.code().catchError((_) => null);
    final codes = _prefs?.getStringList(_codesKey) ?? const [];
    if (code != null && !codes.contains(code)) await _prefs?.setStringList(_codesKey, [...codes, code]);
  }

  /// Turns the statistics off, clears this phone's part and returns the codes
  /// Google knows the older data by, so that can be deleted too. Null when
  /// nothing was ever sent.
  Future<String?> forgetMe() async {
    await choose(StatsChoice.off);
    final codes = _prefs?.getStringList(_codesKey) ?? const [];
    if (_connected) unawaited(_sink.forget()); // may wait for the internet
    return codes.isEmpty ? null : codes.join(', ');
  }

  // ------------------------------------------------------------------ sending

  void event(String name, [Map<String, Object> params = const {}]) {
    if (on) _sink.event(name, params);
  }

  String? _screen;

  /// The screen now in front. Told again when collecting begins.
  void screen(String name) {
    if (name == _screen) return;
    _screen = name;
    if (on) _sink.screen(name);
  }

  /// A button by its tooltip. Names in it (a surah, a number) are dropped, so
  /// the report has one line per button.
  void tap(String button) => event('tap', {'button': label(button), 'screen': _screen ?? 'home'});

  static String label(String s) {
    if (s.startsWith('Remove ') && s != 'Remove the complete Quran') return 'Remove';
    if (s.startsWith('Download ') && s != 'Download the complete Quran') return 'Download';
    return s.split(' · ').first.replaceAll(RegExp(r'\d+ ?'), '').trim();
  }

  void crash(Object error, StackTrace? stack, {bool fatal = true}) {
    if (on) _sink.crash(error, stack, fatal: fatal);
  }

  /// Collecting starts: from here on, nothing from before.
  void _begin() {
    unawaited(_keepCode());
    final s = _settings;
    if (s != null) _tellChoices(s, first: true);
    if (_screen != null) _sink.screen(_screen!);
    _heard = _total;
    _apis.clear();
    _playing = null;
    _playingKey = null;
    if (_pb != null) _onPlayback(); // may be playing already
  }

  // ----------------------------------------------------------------- watching

  Settings? _settings;
  Playback? _pb;
  Downloads? _downloads;
  ListeningLog? _log;

  /// Follows the app from the outside: the player, the downloads and the
  /// settings know nothing about statistics.
  void watch({required Settings settings, required Playback playback, required Downloads downloads, required ListeningLog log}) {
    _settings = settings..addListener(() => _tellChoices(settings));
    _pb = playback..addListener(_onPlayback);
    _downloads = downloads..addListener(_onDownloads);
    _log = log..addListener(_onMinute);
    _saved = {for (final r in downloads.records) '${r.surah}_${r.reciterId}'};
    _quranState = downloads.quranState;
    _heard = _total;
    _tellChoices(settings, silent: true);
  }

  Map<String, String> _choices = {};

  void _tellChoices(Settings s, {bool first = false, bool silent = false}) {
    final now = {
      'reciter': s.reciterId,
      'translation': s.translationId,
      'script': s.script.name,
      'listen_mode': s.listenMode.name,
      'theme': s.themeMode.name,
    };
    for (final e in now.entries) {
      final changed = _choices[e.key] != e.value;
      if (!on || silent || !(changed || first)) continue;
      _sink.property(e.key, e.value);
      // Not `value`: Google drops one that is no number.
      if (!first) event('setting_change', {'setting': e.key, 'choice': e.value});
    }
    _choices = now;
  }

  String? _playingKey; // surah|reciter|mode of the recitation last reported
  (int, String, String)? _playing;
  String? _lastError;
  final _load = Stopwatch();
  int? _loading, _loadMs; // the surah being loaded, and how long the last took

  /// What was loaded, which is what is heard until the next load.
  ({String reciter, String mode, bool saved})? _loaded;

  void _onPlayback() {
    final pb = _pb!;
    if (pb.loading) {
      if (_loading != pb.surah) {
        _load
          ..reset()
          ..start();
      }
      _loading = pb.surah;
    } else if (_loading != null || _loaded == null) {
      if (_loading != null) _loadMs = _load.elapsedMilliseconds;
      _loading = null;
      final r = _downloads?.recordFor(pb.surah, pb.reciter.id);
      _loaded = (
        reciter: pb.leadVoice.id,
        mode: pb.mode.name,
        saved: r != null && (pb.mode == ListenMode.arabic || r.voiceId == pb.settings.translationVoice.id),
      );
    }
    // Heard to its end: playing it again is another recitation, but not each
    // round of a memorisation loop.
    if (pb.player.processingState == ProcessingState.completed && !pb.looping) _playingKey = null;
    playbackIs(
      surah: pb.surah,
      reciter: _loaded?.reciter ?? pb.leadVoice.id,
      mode: _loaded?.mode ?? pb.mode.name,
      playing: pb.playing && !pb.loading,
      error: pb.error,
      saved: _loaded?.saved ?? false,
    );
  }

  /// One look at the player. A recitation is reported once, when it is heard,
  /// however many times the player announces a change.
  @visibleForTesting
  void playbackIs({required int surah, required String reciter, required String mode, required bool playing, String? error, bool saved = false}) {
    if (error != _lastError) {
      _lastError = error;
      if (error != null) event('recitation_error', {'surah': surah, 'reciter': reciter, 'message': error});
    }
    final key = '$surah|$reciter|$mode';
    if (!playing || key == _playingKey) return;
    flushListening(); // belongs to the one before
    _playingKey = key;
    _playing = (surah, reciter, mode);
    event('recitation_start', {
      'surah': surah,
      'reciter': reciter,
      'listen_mode': mode,
      'play_source': saved ? 'saved' : 'online',
      'load_ms': ?_loadMs,
    });
    _loadMs = null;
  }

  /// All listening ever logged, in seconds. Not by day, so neither midnight
  /// nor a clock that goes back can lose or double any.
  int get _total => _log?.days.values.fold<int>(0, (t, d) => t + d.seconds) ?? 0;
  int _heard = 0; // of [_total], already reported

  /// The log speaks up once a minute while something plays.
  void _onMinute() {
    if (_total - _heard >= 300) flushListening();
  }

  /// Reports the time listened since the last report.
  void flushListening() {
    final seconds = _total - _heard;
    _heard += seconds;
    final p = _playing;
    if (p == null || seconds <= 0) return;
    event('listened', {'surah': p.$1, 'reciter': p.$2, 'listen_mode': p.$3, 'seconds': seconds, 'value': seconds});
  }

  Set<String> _saved = {};
  QuranState _quranState = QuranState.idle;

  void _onDownloads() {
    final d = _downloads!;
    final plan = d.quranPlan;
    // The last surahs may be saved in the step that ends it.
    bool active(QuranState s) => s == QuranState.running || s == QuranState.waitingForNetwork;
    final whole = plan != null && (active(d.quranState) || active(_quranState));
    final now = <String>{};
    for (final r in d.records) {
      final key = '${r.surah}_${r.reciterId}';
      now.add(key);
      // The complete Quran is one download, not 114.
      if (!_saved.contains(key) && !(whole && r.reciterId == plan.reciterId)) {
        event('download_done', {'surah': r.surah, 'reciter': r.reciterId, 'megabytes': (r.bytes / 1048576).round()});
      }
    }
    _saved = now;
    if (d.quranState != _quranState) {
      if (plan != null) event('quran_download', {'state': d.quranState.name, 'reciter': plan.reciterId});
      _quranState = d.quranState;
    }
  }

  // --------------------------------------------------------------------- APIs

  final Map<String, ({int calls, int failed, int ms})> _apis = {};

  /// Counts and times the app's JSON requests. Audio files are left out, and
  /// so are the questions for their size (HEAD).
  late final Interceptor interceptor = InterceptorsWrapper(
    onRequest: (o, next) {
      if (on && o.responseType == ResponseType.json && o.method != 'HEAD') {
        o.extra['stats_at'] = DateTime.now().millisecondsSinceEpoch;
        try {
          // The address without its query, so Firebase groups the same calls.
          o.extra['stats_done'] = _sink.request(Uri(scheme: o.uri.scheme, host: o.uri.host, path: o.uri.path).toString(), o.method);
        } catch (e) {
          debugPrint('Request timing: $e');
        }
      }
      next.next(o);
    },
    onResponse: (r, next) {
      _answered(r.requestOptions, r.statusCode);
      next.next(r);
    },
    onError: (e, next) {
      _answered(e.requestOptions, e.response?.statusCode, failed: true);
      next.next(e);
    },
  );

  void _answered(RequestOptions o, int? status, {bool failed = false}) {
    final at = o.extra.remove('stats_at');
    if (at is! int) return;
    final done = o.extra.remove('stats_done');
    if (done is void Function(int?)) done(status);
    final ms = DateTime.now().millisecondsSinceEpoch - at;
    final a = _apis[o.uri.host] ?? (calls: 0, failed: 0, ms: 0);
    _apis[o.uri.host] = (calls: a.calls + 1, failed: a.failed + (failed ? 1 : 0), ms: a.ms + ms);
  }

  /// The app left the screen: report what was counted.
  void flush() {
    flushListening();
    for (final e in _apis.entries) {
      event('api_use', {'api': e.key, 'calls': e.value.calls, 'failed': e.value.failed, 'average_ms': e.value.ms ~/ e.value.calls});
    }
    _apis.clear();
  }

  /// Reports pages and sheets that were given a name.
  late final NavigatorObserver observer = _Screens(this);
}

class _Screens extends NavigatorObserver {
  _Screens(this.a);
  final Analytics a;

  /// The tab showing under every pushed page.
  static String tab = 'home';

  /// What a page showed when another came over it (the player has views).
  final _under = Expando<String>();

  void _show(Route<dynamic>? r) {
    final name = r?.settings.name;
    if (r != null && r.isFirst) {
      a.screen(tab);
    } else if (name != null) {
      a.screen(name);
    }
  }

  @override
  void didPush(Route route, Route? previous) {
    if (previous != null) _under[previous] = a._screen;
    _show(route);
  }

  @override
  void didPop(Route route, Route? previous) {
    final was = previous == null || previous.isFirst ? null : _under[previous];
    was == null ? _show(previous) : a.screen(was);
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) => _show(newRoute);
}

/// A tab of the first page came to the front.
void showedTab(int i) {
  _Screens.tab = const ['home', 'surahs', 'progress', 'library'][i];
  Analytics.instance.screen(_Screens.tab);
}
