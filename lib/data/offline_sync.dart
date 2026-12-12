import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'catalog.dart';
import 'network.dart';
import 'repository.dart';

/// Keeps a complete offline library on the device: the whole Quran in every
/// script, the chosen translation, word timings for the chosen reciter and
/// reciter photos. Runs on Wi-Fi; anything older than [SyncPolicy.wifiRefresh]
/// is fetched again so the 30-day offline window keeps moving forward.
///
/// It runs on its own only while [enabled] says so (the "Download on Wi-Fi"
/// setting), and at most once every [minGap]; "Sync now" ignores both.
class OfflineSync extends ChangeNotifier {
  OfflineSync(this.repo, {this.translationId, this.reciterId, bool Function()? enabled}) : enabled = enabled ?? (() => true);
  final QuranRepository repo;
  String? translationId, reciterId;
  final bool Function() enabled;

  /// Automatic passes (Wi-Fi joined, app resumed) are at least this far apart.
  static const minGap = Duration(hours: 6);
  DateTime? _lastStart;

  bool running = false;
  int done = 0, total = 0;
  DateTime? lastComplete;
  DateTime? oldestData;
  int textSurahsReady = 0;
  bool _again = false;

  /// Reads only the small sync record; the library stats are counted later
  /// ([refreshStats]), after the first frame.
  Future<void> init() async {
    final e = await repo.store.read('sync_state');
    if (e?.data is Map) {
      final t = (e!.data as Map)['last'] as int?;
      if (t != null) lastComplete = DateTime.fromMillisecondsSinceEpoch(t);
    }
    NetworkStatus.instance.addListener(_onNet);
  }

  void _onNet() {
    if (NetworkStatus.instance.unmetered) run();
  }

  /// Whether an automatic pass may start now.
  bool get _due {
    if (!enabled()) return false;
    final last = [_lastStart, lastComplete].whereType<DateTime>().fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    return last == null || DateTime.now().difference(last) >= minGap;
  }

  /// Date until which everything on the device stays usable offline.
  DateTime? get validUntil => oldestData?.add(SyncPolicy.keep);

  /// Counts the surahs whose text is saved, from the files' dates only (no
  /// file is read or decoded).
  Future<void> refreshStats() async {
    var ready = 0;
    DateTime? oldest;
    for (var n = 1; n <= 114; n++) {
      final at = await repo.store.fetchedAt(QuranRepository.wordsKey(n));
      if (at != null) {
        ready++;
        if (oldest == null || at.isBefore(oldest)) oldest = at;
      }
    }
    textSurahsReady = ready;
    oldestData = oldest;
    notifyListeners();
  }

  /// Runs one pass. [force] ignores Wi-Fi, the setting and the 6-hour gap
  /// (used by the "Sync now" button).
  Future<void> run({bool force = false}) async {
    final net = NetworkStatus.instance;
    if (!net.online || (!net.unmetered && !force)) return;
    if (!force && !_due) return;
    if (running) {
      if (force) _again = true;
      return;
    }
    running = true;
    _lastStart = DateTime.now();
    done = 0;
    final tasks = <Future<void> Function()>[];
    for (var n = 1; n <= 114; n++) {
      tasks.add(() => _ensure(QuranRepository.wordsKey(n), () => repo.words(n, force: true)));
      final tr = translationId;
      if (tr != null) tasks.add(() => _ensure(QuranRepository.trKey(tr, n), () => repo.translation(tr, n, force: true)));
      final r = reciterById(reciterId);
      if (r.timing != null) {
        tasks.add(() => _ensure(QuranRepository.timingKey(r.id, n), () => repo.timing(r, n, force: true)));
      }
    }
    for (final r in reciters) {
      tasks.add(() => cachePhoto(r.id));
    }
    total = tasks.length;
    notifyListeners();
    var i = 0;
    Future<void> worker() async {
      while (i < tasks.length) {
        final t = tasks[i++];
        try {
          await t();
        } catch (e) {
          debugPrint('Offline sync: $e');
        }
        done++;
        if (done % 10 == 0) notifyListeners();
        if (!NetworkStatus.instance.online) return;
      }
    }

    await Future.wait([worker(), worker(), worker()]);
    running = false;
    if (done >= total) {
      lastComplete = DateTime.now();
      await repo.store.write('sync_state', {'last': lastComplete!.millisecondsSinceEpoch});
    }
    await refreshStats();
    if (_again) {
      _again = false;
      unawaited(run(force: true));
    }
  }

  Future<void> _ensure(String key, Future<Object?> Function() fetch) async {
    final at = await repo.store.fetchedAt(key);
    if (at != null && !SyncPolicy.needsRefresh(DateTime.now().difference(at), NetworkStatus.instance.kind)) return;
    await fetch();
  }

  // ---------------------------------------------------------------- photos

  String? photoPath(String reciterId) {
    final root = repo.store.filesRoot;
    if (root == null) return null;
    final f = File('$root/photos/$reciterId.jpg');
    return f.existsSync() ? f.path : null;
  }

  Future<void> cachePhoto(String reciterId) async {
    final root = repo.store.filesRoot;
    final url = repo.profileOf(reciterById(reciterId))?.imageUrl;
    if (root == null || url == null) return;
    final f = File('$root/photos/$reciterId.jpg');
    if (await f.exists()) return;
    await f.parent.create(recursive: true);
    final part = File('${f.path}.part');
    try {
      await Api.instance.dio.download(url, part.path,
          options: Options(receiveTimeout: const Duration(seconds: 20)));
      await part.rename(f.path);
    } catch (_) {
      if (await part.exists()) await part.delete().catchError((_) => part);
      rethrow;
    }
  }

  @override
  void dispose() {
    NetworkStatus.instance.removeListener(_onNet);
    super.dispose();
  }
}
