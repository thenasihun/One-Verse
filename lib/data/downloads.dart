import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'catalog_choices.dart';
import 'cache_store.dart';
import 'catalog.dart';
import 'models.dart';
import 'network.dart';
import 'repository.dart';

/// One downloaded surah.
class DownloadRecord {
  final int surah;
  final String reciterId;
  final List<String> translations;
  final String? voiceId;
  final int bytes;
  final DateTime at;
  const DownloadRecord(this.surah, this.reciterId, this.translations, this.voiceId, this.bytes, this.at);

  Map<String, dynamic> toJson() =>
      {'s': surah, 'r': reciterId, 't': translations, 'v': voiceId, 'b': bytes, 'at': at.millisecondsSinceEpoch};
  factory DownloadRecord.fromJson(Map j) => DownloadRecord(j['s'] as int, j['r'] as String, List<String>.from(j['t'] as List),
      j['v'] as String?, j['b'] as int, DateTime.fromMillisecondsSinceEpoch(j['at'] as int));
}

class DownloadJob {
  final int surah;
  final String reciterId;
  final ValueNotifier<double> progress = ValueNotifier(0);
  final ValueNotifier<String> step = ValueNotifier('Preparing');
  final CancelToken cancel = CancelToken();
  final Set<String> taskIds = {}; // native downloads in flight
  bool cancelled = false;
  DownloadJob(this.surah, this.reciterId);
}

/// Thrown when a download was cancelled (pause, cancel, or the network left).
class DownloadCancelled implements Exception {
  const DownloadCancelled();
}

/// Thrown when a surah has no recitation to save: nothing is recorded.
class NoAudioToSave implements Exception {
  final String message;
  const NoAudioToSave(this.message);
  @override
  String toString() => message;
}

/// What "Download complete Quran" saves: every surah with one reciter.
class QuranPlan {
  final String reciterId;
  final List<String> translations;
  final String? voiceId;
  final bool wifiOnly;
  const QuranPlan(this.reciterId, this.translations, this.voiceId, {this.wifiOnly = true});

  Map<String, dynamic> toJson() => {'r': reciterId, 't': translations, 'v': voiceId, 'w': wifiOnly};
  factory QuranPlan.fromJson(Map j) =>
      QuranPlan(j['r'] as String, List<String>.from(j['t'] as List), j['v'] as String?, wifiOnly: j['w'] as bool? ?? true);
}

enum QuranState { idle, running, waitingForNetwork, paused, done }

/// A reciter on the Library tab: how many of their surahs are saved, in how
/// many bytes, and whether every surah they recorded is.
class SavedReciter {
  final String id;
  final int surahs, bytes;
  const SavedReciter(this.id, this.surahs, this.bytes);

  Reciter get reciter => reciterById(id);
  bool get complete => surahs >= reciter.surahCount;
}

/// Saves recitations, text in every script and the chosen translations so a
/// surah plays and reads with no connection.
class Downloads extends ChangeNotifier {
  Downloads(this.repo, {NetworkStatus? net}) : net = net ?? NetworkStatus.instance;
  final QuranRepository repo;
  final NetworkStatus net;
  final Map<String, DownloadRecord> _records = {};

  /// Downloads in progress, keyed by surah and reciter ([jobKey]), so one
  /// surah can be saved with two reciters at once.
  final Map<String, DownloadJob> jobs = {};
  static String jobKey(int surah, String reciterId) => '${surah}_$reciterId';

  /// The download of [surah] in progress, with [reciterId] when given.
  DownloadJob? jobFor(int surah, [String? reciterId]) {
    if (reciterId != null) return jobs[jobKey(surah, reciterId)];
    for (final j in jobs.values) {
      if (j.surah == surah) return j;
    }
    return null;
  }

  /// Ayah files fetched at the same time (the files are small, so the time
  /// goes on round trips rather than bandwidth).
  @visibleForTesting
  int ayahParallel = 10;

  // Audio files known to be on the phone, so the player and the screens never
  // touch the file system on the UI thread. Filled in the background at
  // start; until then the file is checked directly.
  final Set<String> _files = {};
  bool _filesReady = false;

  /// Called with null when the complete-Quran download stops, to tell the
  /// user when it has finished. (Progress is in the downloader's notification.)
  void Function(int done, String? current, int total)? onQuranProgress;

  /// Files go through the system downloader on phones (Android WorkManager,
  /// iOS URLSession): they keep going in the background, several at a time.
  @visibleForTesting
  bool useNativeDownloader = true;
  bool get _native => !kIsWeb && useNativeDownloader && (Platform.isAndroid || Platform.isIOS);
  static const _group = 'oneverse';

  bool get supported => !kIsWeb && repo.store.filesRoot != null;
  Iterable<DownloadRecord> get records => _records.values;

  DownloadRecord? recordFor(int surah, [String? reciterId]) {
    for (final r in _records.values) {
      if (r.surah == surah && (reciterId == null || r.reciterId == reciterId)) return r;
    }
    return null;
  }

  /// Every reciter this surah is saved with.
  List<DownloadRecord> recordsForSurah(int surah) => [for (final r in _records.values) if (r.surah == surah) r];

  /// Reciters with at least one saved surah, most surahs first.
  List<(String, int, int)> reciterSummary() {
    final m = <String, (int, int)>{};
    for (final r in _records.values) {
      final e = m[r.reciterId] ?? (0, 0);
      m[r.reciterId] = (e.$1 + 1, e.$2 + r.bytes);
    }
    return [for (final e in m.entries) (e.key, e.value.$1, e.value.$2)]..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// The Library's reciters: everyone with a saved surah, and the reciter the
  /// complete-Quran download is saving, who may have none saved yet. Most
  /// bytes first.
  ///
  /// The Library builds its list only from here, so a filter (reciters the
  /// admin hides) can be added in this one place. A reciter with saved files
  /// must stay listed whatever such a filter says, so the files can always
  /// be found and removed.
  List<SavedReciter> get savedReciters {
    final list = [for (final (id, n, bytes) in reciterSummary()) SavedReciter(id, n, bytes)];
    final p = quranPlan;
    if (p != null && quranState != QuranState.idle && !list.any((x) => x.id == p.reciterId)) list.add(SavedReciter(p.reciterId, 0, 0));
    return list;
  }

  /// How long the saved recitation of [rec] plays, from what is on the phone
  /// only: its timings, the length the player measured, or the sizes of its
  /// ayah files. Null when none of these is known; it never waits for the
  /// network.
  Future<Duration?> savedLength(DownloadRecord rec) async {
    final r = reciterById(rec.reciterId);
    final n = rec.surah;
    try {
      final t = r.timingFor(n);
      if (t != null && t.kind == TimingKind.measured) return Duration(milliseconds: t.ends!.last);
      if (t != null && t.kind != TimingKind.ayahFiles && chapterFile(r.id, n) != null) {
        final e = await repo.store.read(QuranRepository.timingKey(r, n));
        if (e?.data is Map) {
          final timing = SurahTiming.fromJson(Map<String, dynamic>.from(e!.data as Map));
          if (timing.ayahs.isNotEmpty) return Duration(milliseconds: timing.ayahs.last.to);
        }
        final len = (await repo.store.read('len_${r.id}_$n'))?.data;
        return len is int && len > 0 ? Duration(milliseconds: len) : null;
      }
      // Ayah files: only when they are on the phone, with the list of them
      // kept when the surah was saved (so the list is not fetched).
      final ed = r.ayahEdition;
      if (ed == null || ayahFile(ed, n, 1) == null) return null;
      if (!ayahFilePatterns.containsKey(ed) && await repo.store.read(QuranRepository.ayahAudioKey(ed, n)) == null) return null;
      final each = await ayahDurations(ed, n, localOnly: true);
      if (each.isEmpty || each.contains(null)) return null;
      return Duration(milliseconds: each.fold<int>(0, (a, b) => a + b!));
    } catch (e) {
      debugPrint('Saved length ${r.id} $n: $e');
      return null;
    }
  }

  /// Whether the files of [r] are all on the phone (read from the disk).
  Future<bool> isComplete(DownloadRecord r) async {
    if (!supported) return true;
    final reciter = reciterById(r.reciterId);
    final count = repo.surahs.isEmpty ? 0 : repo.surah(r.surah).ayahs;
    Future<bool> ayahs(String ed) async {
      final d = Directory('${_audioDir(ed)}/${r.surah}');
      if (!await d.exists()) return false;
      var n = 0;
      await for (final f in d.list()) {
        if (f is File && f.path.endsWith('.mp3') && await f.length() > 0) n++;
      }
      return n >= count;
    }

    final chapter = File(_chapterPath(reciter.id, r.surah));
    final arabicOk = (await chapter.exists() && await chapter.length() > 0) || (reciter.ayahEdition != null && await ayahs(reciter.ayahEdition!));
    final voice = r.voiceId == null ? null : reciterById(r.voiceId).ayahEdition;
    return arabicOk && (voice == null || await ayahs(voice));
  }

  /// Checks every saved surah (of [reciterId] only, when given) against the
  /// files on the phone and forgets the ones whose files are gone or cut
  /// short (they can be downloaded again). Returns how many were removed.
  Future<int> verify({String? reciterId}) async {
    if (!supported) return 0;
    final broken = [
      for (final r in _records.values.toList())
        if ((reciterId == null || r.reciterId == reciterId) && !await isComplete(r)) r,
    ];
    for (final r in broken) {
      await remove(r);
    }
    await _indexFiles();
    return broken.length;
  }

  /// Lists the audio folder once, off the UI thread.
  Future<void> _indexFiles() async {
    final found = <String>{};
    try {
      final d = Directory('${repo.store.filesRoot}/audio');
      if (await d.exists()) {
        await for (final f in d.list(recursive: true)) {
          if (f is File && f.path.endsWith('.mp3')) found.add(f.path);
        }
      }
    } catch (e) {
      debugPrint('Audio index: $e');
      return;
    }
    _files
      ..clear()
      ..addAll(found);
    _filesReady = true;
  }

  bool _has(String path) => _filesReady ? _files.contains(path) : File(path).existsSync();

  Future<void> init() async {
    final e = await repo.store.read('downloads_index');
    if (e?.data is Map) {
      for (final v in (e!.data as Map).values) {
        final r = DownloadRecord.fromJson(v as Map);
        _records['${r.surah}_${r.reciterId}'] = r;
      }
    }
    await dropUnchosen();
    final plan = await repo.store.read(_planKey);
    if (supported && plan?.data is Map) {
      quranPlan = QuranPlan.fromJson(plan!.data as Map);
      quranState = quranDone >= quranTotal ? QuranState.done : QuranState.paused;
      // It was stopped by the app closing, not by the user: carry on.
      if ((plan.data as Map)['active'] == true && quranState != QuranState.done) {
        unawaited(Future.delayed(const Duration(seconds: 6), resumeQuran));
      }
    }
    net.addListener(_onNetwork);
    if (_native) await _configureNative();
    if (supported) unawaited(_indexFiles());
    notifyListeners();
  }

  /// Forgets saved copies that are not of the recording now chosen for their
  /// surah ([Reciter.recordingName]): the catalog's replacements and our own
  /// timings, and what the admin panel chose ([CatalogChoices]). Their sound
  /// does not match the timings that play now. The surah shows as not saved
  /// and can be saved again. Runs at start and after the panel's choices
  /// change.
  Future<void> dropUnchosen() async {
    if (!supported) return;
    var changed = false;
    for (final r in reciters) {
      for (final n in {...r.replaced.keys, ...r.hosted, ...?CatalogChoices.current.uses[r.id]?.keys}) {
        if (jobs.containsKey(jobKey(n, r.id))) continue; // being saved now, under the name it had
        final chosen = r.recordingName(n);
        for (final name in {for (final use in AudioUse.values) r.nameOf(n, use)}.difference({chosen})) {
          final old = File(_chapterPath(r.id, n, name));
          try {
            if (await old.exists()) await _toStreamCache(old, r.id, n, name);
          } catch (e) {
            debugPrint('Saved recording ${r.id} $n: $e');
          }
          _files.remove(old.path);
        }
        if (_records.containsKey('${n}_${r.id}') && !await _savedAsChosen(r, n)) {
          _records.remove('${n}_${r.id}');
          changed = true;
        }
      }
    }
    if (changed) await _saveIndex();
  }

  /// A full-surah file no longer saved goes to the stream cache: offline it
  /// still plays, as the recording before ours ([Reciter.fallbackIn]), with
  /// the timings kept for it.
  Future<void> _toStreamCache(File f, String reciterId, int n, String recording) async {
    final to = File(streamCacheFile(reciterId, n, recording: recording)!);
    if (await to.exists()) {
      await f.delete();
      return;
    }
    await to.parent.create(recursive: true);
    await f.rename(to.path);
    await to.setLastModified(DateTime.now()); // not the first to go when the cache is trimmed
  }

  /// Whether the copy of surah [n] on the phone is of the recording chosen:
  /// its full-surah file, or its ayah files where it has no full-surah file.
  /// Other ayah files (Abdul Basit's Al-Baqarah, saved before our timings)
  /// are deleted.
  Future<bool> _savedAsChosen(Reciter r, int n) async {
    final t = r.timingFor(n), ayahs = r.ayahEdition == null ? null : Directory('${_audioDir(r.ayahEdition!)}/$n');
    if (t == null || t.kind == TimingKind.ayahFiles) return ayahs != null && await ayahs.exists();
    if (ayahs != null && await ayahs.exists()) {
      await ayahs.delete(recursive: true).catchError((Object e) {
        debugPrint('Saved ayahs ${r.id} $n: $e');
        return ayahs;
      });
      _files.removeWhere((p) => p.startsWith('${ayahs.path}/'));
    }
    return File(_chapterPath(r.id, n)).exists();
  }

  Future<void> _configureNative() async {
    try {
      await FileDownloader().configure(
        globalConfig: [
          (Config.holdingQueue, (6, 6, null)), // full-surah files, six at once
          (Config.checkAvailableSpace, 150), // fail rather than fill the phone
        ],
        androidConfig: [(Config.runInForeground, Config.always)], // no 9-minute limit in the background
      );
      FileDownloader().configureNotificationForGroup(
        _group,
        running: const TaskNotification('Downloading recitations', '{numFinished} of {numTotal} files'),
        complete: const TaskNotification('Recitations saved', 'Ready to play offline'),
        error: const TaskNotification('A download stopped', 'Open One Verse to try again'),
        progressBar: true,
        groupNotificationId: 'ov-downloads',
      );
      // Tasks left over from a closed app; finished files are kept and the
      // plan carries on from them.
      await FileDownloader().cancelAll(group: _group);
    } catch (e) {
      debugPrint('Native downloader unavailable: $e');
      useNativeDownloader = false;
    }
  }

  Future<void> _saveIndex() =>
      repo.store.write('downloads_index', {for (final e in _records.entries) e.key: e.value.toJson()});

  String _audioDir(String folder) => '${repo.store.filesRoot}/audio/$folder';

  String _chapterPath(String reciterId, int n, [String? recording]) =>
      '${_audioDir(reciterId)}/${recording ?? reciterById(reciterId).recordingName(n)}.mp3';

  /// Local file for a full-surah recording, if downloaded: the one chosen
  /// now, or [recording] ([SurahTiming.recording]).
  String? chapterFile(String reciterId, int n, {String? recording}) {
    if (!supported) return null;
    final p = _chapterPath(reciterId, n, recording);
    return _has(p) ? p : null;
  }

  /// Local file for one ayah of an edition, if downloaded.
  String? ayahFile(String edition, int n, int ayah) {
    if (!supported) return null;
    final p = '${_audioDir(edition)}/$n/$ayah.mp3';
    return _has(p) ? p : null;
  }

  // ---------------------------------------------------------------- stream cache

  /// Where a streamed full-surah file is kept, so playing it again does not
  /// download it again. Not a download: it is not listed in the library and
  /// is trimmed to [streamCacheLimit].
  String? streamCacheFile(String reciterId, int n, {String? recording}) {
    final root = repo.store.filesRoot;
    return root == null ? null : '$root/stream/${reciterId}_${recording ?? reciterById(reciterId).recordingName(n)}.mp3';
  }

  /// The cached copy of a streamed file, once it is complete.
  String? cachedStream(String reciterId, int n, {String? recording}) {
    final p = streamCacheFile(reciterId, n, recording: recording);
    return p != null && File(p).existsSync() ? p : null;
  }

  static const streamCacheLimit = 400 << 20;
  String? _streaming;

  /// Saves a full-surah file that is being streamed into the stream cache,
  /// in the background, one at a time. The player uses the copy from the
  /// next play on (and Arabic + translation then cuts its clips from the
  /// file instead of reopening the remote one for every ayah).
  Future<void> cacheStream(String reciterId, int n, String url, {String? recording}) async {
    final p = streamCacheFile(reciterId, n, recording: recording);
    if (p == null || _streaming != null || chapterFile(reciterId, n, recording: recording) != null) return;
    _streaming = p;
    final part = File('$p.part');
    try {
      if (await File(p).exists()) return;
      await part.parent.create(recursive: true);
      await Api.instance.dio.download(url, part.path);
      if (await part.length() > 0) await part.rename(p);
      await trimStreamCache();
    } catch (e) {
      debugPrint('Stream cache $reciterId $n: $e');
    } finally {
      if (await part.exists()) await part.delete().catchError((_) => part);
      _streaming = null;
    }
  }

  /// Keeps the stream cache under [streamCacheLimit], oldest played first.
  Future<void> trimStreamCache() async {
    final root = repo.store.filesRoot;
    if (root == null) return;
    try {
      final d = Directory('$root/stream');
      if (!await d.exists()) return;
      final files = <(File, DateTime, int)>[];
      await for (final f in d.list()) {
        if (f is File && !f.path.endsWith('.part')) {
          final st = await f.stat();
          files.add((f, st.accessed.isAfter(st.modified) ? st.accessed : st.modified, st.size));
        }
      }
      files.sort((a, b) => b.$2.compareTo(a.$2)); // newest first
      var total = 0;
      for (final (f, _, size) in files) {
        total += size;
        if (total > streamCacheLimit) await f.delete().catchError((_) => f);
      }
    } catch (e) {
      debugPrint('Stream cache: $e');
    }
  }

  /// Bytes the stream cache holds now.
  Future<int> streamCacheBytes() async {
    final root = repo.store.filesRoot;
    if (root == null) return 0;
    var total = 0;
    try {
      final d = Directory('$root/stream');
      if (!await d.exists()) return 0;
      await for (final f in d.list()) {
        if (f is File && !f.path.endsWith('.part')) total += await f.length();
      }
    } catch (e) {
      debugPrint('Stream cache size: $e');
    }
    return total;
  }

  /// Deletes every kept stream, except the one being saved now.
  Future<void> clearStreamCache() async {
    final root = repo.store.filesRoot;
    if (root == null) return;
    try {
      final d = Directory('$root/stream');
      if (!await d.exists()) return;
      await for (final f in d.list()) {
        if (f is File && f.path != _streaming && f.path != '$_streaming.part') await f.delete().catchError((_) => f);
      }
    } catch (e) {
      debugPrint('Stream cache: $e');
    }
    notifyListeners();
  }

  Future<DownloadRecord?> download({
    required int surah,
    required Reciter reciter,
    required List<String> translations,
    Reciter? voice,
  }) async {
    final key = jobKey(surah, reciter.id);
    if (!supported || jobs.containsKey(key)) return null;
    final job = DownloadJob(surah, reciter.id);
    jobs[key] = job;
    notifyListeners();
    try {
      // Text, translations, timings and ayah lists come together.
      job.step.value = 'Quran text and translations';
      final timingF = repo.timing(reciter, surah);
      final arabicUrlsF = reciter.ayahEdition == null ? null : repo.ayahAudio(reciter.ayahEdition!, surah);
      final voiceUrlsF = voice?.ayahEdition == null ? null : repo.ayahAudio(voice!.ayahEdition!, surah);
      await Future.wait<Object?>([
        repo.words(surah),
        for (final t in translations) repo.translation(t, surah),
        timingF,
        ?voiceUrlsF,
      ]);
      final timing = await timingF;
      // What plays when our own timings cannot be had is not saved: a saved
      // copy is always of the recording chosen.
      final chosen = reciter.recordingName(surah);
      if (reciter.fallbackIn(surah) != null && (timing == null || (timing.recording ?? chosen) != chosen)) {
        throw const NetworkException('Could not reach the server');
      }
      final count = repo.surah(surah).ayahs;
      var audio = 0;
      if (timing != null) {
        job.step.value = 'Recitation · full surah';
        audio += await _fetch(timing.audioUrl, _chapterPath(reciter.id, surah, timing.recording), job, 0.15, voice == null ? 1 : 0.7);
      } else if (arabicUrlsF != null) {
        audio += await _fetchAyahs(await arabicUrlsF, _audioDir(reciter.ayahEdition!), surah, job, 0.15, voice == null ? 1 : 0.7,
            (i) => 'Recitation · ayah $i of $count');
      } else {
        throw NoAudioToSave('${reciter.name} has no recording of this surah to save.');
      }
      if (audio <= 0) throw const NoAudioToSave('The recitation came back empty. Try again later.');
      var bytes = audio;
      if (voiceUrlsF != null) {
        final v = await _fetchAyahs(await voiceUrlsF, _audioDir(voice!.ayahEdition!), surah, job, 0.7, 1, (i) => 'Translation audio · ayah $i of $count');
        if (v <= 0) throw const NoAudioToSave('The translation audio came back empty. Try again later.');
        bytes += v;
      }
      final rec = DownloadRecord(surah, reciter.id, translations, voice?.id, bytes, DateTime.now());
      _records['${surah}_${reciter.id}'] = rec;
      await _saveIndex();
      job.progress.value = 1;
      return rec;
    } finally {
      jobs.remove(key);
      notifyListeners();
    }
  }

  /// Fetches one file. Full-surah files go through the system downloader on
  /// phones ([native]); ayah files, which are small and many, through a Dio
  /// pool. A file that arrives empty is deleted and reported.
  Future<int> _fetch(String url, String path, DownloadJob job, double from, double to, {bool native = true}) async {
    if (job.cancelled) throw const DownloadCancelled();
    final f = File(path);
    if (await f.exists()) {
      final n = await f.length();
      if (n > 0) {
        _files.add(path);
        job.progress.value = to;
        return n;
      }
      await f.delete();
    }
    await f.parent.create(recursive: true);
    void progress(double p) {
      if (p >= 0) job.progress.value = from + (to - from) * p;
    }

    if (native && _native) {
      await _fetchNative(url, path, job, progress);
    } else {
      final tmp = File('$path.part');
      try {
        await Api.instance.dio.download(url, tmp.path, cancelToken: job.cancel, onReceiveProgress: (r, t) {
          if (t > 0) progress(r / t);
        });
        await tmp.rename(path);
      } on DioException catch (e) {
        if (await tmp.exists()) await tmp.delete().catchError((_) => tmp);
        if (e.type == DioExceptionType.cancel) throw const DownloadCancelled();
        rethrow;
      }
    }
    final n = await File(path).length();
    if (n <= 0) {
      await File(path).delete().catchError((_) => File(path));
      throw Exception('Empty file from $url');
    }
    _files.add(path);
    job.progress.value = to;
    return n;
  }

  Future<void> _fetchNative(String url, String path, DownloadJob job, void Function(double) progress) async {
    // The downloader takes a folder relative to the app support folder,
    // where the store keeps its files ('oneverse/files').
    final root = repo.store.filesRoot!;
    final i = path.lastIndexOf('/');
    final task = DownloadTask(
      url: url,
      filename: path.substring(i + 1),
      directory: 'oneverse/files${path.substring(root.length, i)}',
      baseDirectory: BaseDirectory.applicationSupport,
      group: _group,
      updates: Updates.statusAndProgress,
      retries: 3,
      displayName: repo.surah(job.surah).nameEn,
    );
    job.taskIds.add(task.taskId);
    try {
      final r = await FileDownloader().download(task, onProgress: progress);
      switch (r.status) {
        case TaskStatus.complete:
          return;
        case TaskStatus.canceled:
          throw const DownloadCancelled();
        default:
          if (r.exception is TaskFileSystemException) throw FileSystemException(r.exception!.description, path);
          throw Exception('Download ${r.status.name}${r.responseStatusCode != null ? ' (${r.responseStatusCode})' : ''}');
      }
    } finally {
      job.taskIds.remove(task.taskId);
    }
  }

  /// Ayah files, [ayahParallel] at a time; progress counts finished files.
  Future<int> _fetchAyahs(List<String> urls, String dir, int surah, DownloadJob job, double from, double to,
      String Function(int done) step) async {
    var next = 0, done = 0, bytes = 0;
    Future<void> worker() async {
      while (next < urls.length) {
        if (job.cancelled) throw const DownloadCancelled();
        final i = next++;
        // Await first: `bytes += await …` would read bytes before the await and
        // lose what the other workers added meanwhile.
        final n = await _fetch(urls[i], '$dir/$surah/${i + 1}.mp3', job, job.progress.value, job.progress.value, native: false);
        bytes += n;
        done++;
        job.step.value = step(done);
        job.progress.value = from + (to - from) * done / urls.length;
      }
    }

    await Future.wait([for (var w = 0; w < ayahParallel; w++) worker()]);
    return bytes;
  }

  /// Cancels the download of [surah] (with [reciterId], or every reciter).
  void cancel(int surah, [String? reciterId]) {
    for (final j in [for (final j in jobs.values) if (j.surah == surah && (reciterId == null || j.reciterId == reciterId)) j]) {
      _cancelJob(j);
    }
  }

  void _cancelJob(DownloadJob j) {
    j.cancelled = true;
    j.cancel.cancel();
    if (j.taskIds.isNotEmpty) unawaited(FileDownloader().cancelTasksWithIds(j.taskIds.toList()));
  }

  /// Length in ms of each ayah file of [edition] in surah [n], worked out from
  /// the file sizes: alquran.cloud files are constant bitrate, named in the URL.
  /// Null where a size could not be read. With [localOnly], only files on the
  /// phone are measured: no request is made (the player uses this).
  Future<List<int?>> ayahDurations(String edition, int n, {bool localOnly = false}) async {
    final key = 'dur_${edition}_$n';
    final e = await repo.store.read(key);
    if (e?.data is List) return [for (final x in e!.data as List) (x as num?)?.toInt()];
    final urls = await repo.ayahAudio(edition, n);
    final out = List<int?>.filled(urls.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < urls.length) {
        final i = next++;
        try {
          final local = ayahFile(edition, n, i + 1);
          if (local == null && localOnly) continue;
          final bytes = local != null ? await File(local).length() : await _headSize(urls[i]);
          if (bytes > 0) out[i] = bytes * 8 ~/ _kbps(urls[i]);
        } catch (e) {
          debugPrint('Ayah length $edition $n:${i + 1}: $e');
        }
      }
    }

    await Future.wait([for (var w = 0; w < 6; w++) worker()]);
    if (!out.contains(null)) await repo.store.write(key, out);
    return out;
  }

  /// The bit rate in an address (everyayah's `/audio/64/`), else known per
  /// host: mp3quran's Hausa set is 192 kbps; everything else 128.
  static int _kbps(String url) {
    final n = int.tryParse(RegExp(r'/audio/(\d+)/').firstMatch(url)?.group(1) ?? '');
    if (n != null) return n;
    if (url.contains('mp3quran.net/translation/ha/')) return 192;
    return 128;
  }

  // ---------------------------------------------------------------- complete Quran

  static const _planKey = 'quran_download';
  QuranPlan? quranPlan;
  QuranState quranState = QuranState.idle;
  int? quranCurrent;
  String? quranError;
  final Set<int> quranFailed = {};
  bool _stop = false;
  Future<void>? _run;

  /// Surahs downloaded at the same time.
  @visibleForTesting
  int quranParallel = 3;
  final Set<int> _quranActive = {};

  void _cancelActive() {
    for (final n in _quranActive.toList()) {
      cancel(n, quranPlan?.reciterId);
    }
  }

  /// First wait before retrying a surah that failed; doubles each attempt.
  @visibleForTesting
  Duration retryDelay = const Duration(seconds: 2);

  /// Completes when the complete-Quran run in progress has stopped.
  @visibleForTesting
  Future<void> get quranIdle => _run ?? Future.value();

  @visibleForTesting
  void debugAddRecord(DownloadRecord r) => _records['${r.surah}_${r.reciterId}'] = r;

  /// Surahs of the plan's reciter that are fully saved.
  int get quranDone => quranPlan == null ? 0 : _quranRecords(quranPlan!).length;

  /// Surahs the complete Quran download saves: those its reciter recorded.
  int get quranTotal => quranPlan == null ? 114 : reciterById(quranPlan!.reciterId).surahCount;

  int get quranBytes => _quranRecords(quranPlan).fold(0, (t, r) => t + r.bytes);

  Iterable<DownloadRecord> _quranRecords(QuranPlan? p) =>
      p == null ? const [] : _records.values.where((r) => r.reciterId == p.reciterId && (p.voiceId == null || r.voiceId == p.voiceId));

  /// Reciters with every surah they recorded saved.
  Set<String> get completeReciters {
    final count = <String, int>{};
    for (final r in _records.values) {
      count[r.reciterId] = (count[r.reciterId] ?? 0) + 1;
    }
    return {for (final e in count.entries) if (e.value >= reciterById(e.key).surahCount) e.key};
  }

  bool _networkAllows(QuranPlan p) => p.wifiOnly ? net.unmetered : net.online;

  /// Starts (or restarts with new options) the complete Quran download.
  Future<void> startQuran(QuranPlan plan) async {
    if (!supported) return;
    if (_run != null) await pauseQuran();
    quranPlan = plan;
    quranFailed.clear();
    quranError = null;
    await resumeQuran();
  }

  Future<void> resumeQuran({bool allowMobileData = false}) async {
    final p = quranPlan;
    if (p == null || _run != null || !supported) return;
    if (allowMobileData && p.wifiOnly) quranPlan = QuranPlan(p.reciterId, p.translations, p.voiceId, wifiOnly: false);
    quranError = null;
    _stop = false;
    await _savePlan(active: true);
    _run = _runQuran().whenComplete(() => _run = null);
  }

  /// Changes whether the complete-Quran download waits for Wi-Fi (the
  /// "Wi-Fi only" download setting). On mobile data it stops the surahs in
  /// progress and waits, or carries on if it was waiting for Wi-Fi.
  Future<void> setWifiOnly(bool on) async {
    final p = quranPlan;
    if (p == null || p.wifiOnly == on) return;
    quranPlan = QuranPlan(p.reciterId, p.translations, p.voiceId, wifiOnly: on);
    if (quranState == QuranState.running || quranState == QuranState.waitingForNetwork) {
      await _savePlan(active: true);
      _onNetwork();
    } else {
      await _savePlan(active: false);
    }
    notifyListeners();
  }

  /// Stops after cancelling the surah in progress; what is saved stays.
  Future<void> pauseQuran() async {
    _stop = true;
    _cancelActive();
    await _run;
    if (quranPlan != null && quranState != QuranState.done) quranState = QuranState.paused;
    await _savePlan(active: false);
    notifyListeners();
  }

  /// Stops and forgets the plan. Surahs already saved stay downloaded.
  Future<void> cancelQuran() async {
    await pauseQuran();
    quranPlan = null;
    quranState = QuranState.idle;
    quranFailed.clear();
    await repo.store.delete(_planKey);
    notifyListeners();
  }

  Future<void> _savePlan({required bool active}) async {
    final p = quranPlan;
    if (p != null) await repo.store.write(_planKey, {...p.toJson(), 'active': active});
  }

  void _onNetwork() {
    final p = quranPlan;
    if (p == null) return;
    if (quranState == QuranState.running && !_networkAllows(p)) {
      _cancelActive();
    } else if (quranState == QuranState.waitingForNetwork && _networkAllows(p) && _run == null) {
      resumeQuran();
    }
  }

  Future<void> _runQuran() async {
    final p = quranPlan!;
    final reciter = reciterById(p.reciterId);
    final voice = p.voiceId == null ? null : reciterById(p.voiceId);
    // The plan's Wi-Fi rule can change while it runs (the download setting).
    bool allowed() => _networkAllows(quranPlan ?? p);
    quranState = QuranState.running;
    notifyListeners();
    var next = 1;

    int? take() {
      while (next <= 114) {
        final n = next++;
        if (!reciter.has(n)) continue; // not recorded by this reciter
        final have = recordFor(n, p.reciterId);
        if (have == null || (voice != null && have.voiceId != voice.id)) return n;
      }
      return null;
    }

    Future<void> worker() async {
      while (!_stop && quranState == QuranState.running) {
        if (!allowed()) {
          quranState = QuranState.waitingForNetwork;
          return;
        }
        final n = take();
        if (n == null) return;
        _quranActive.add(n);
        quranCurrent = _quranActive.reduce((a, b) => a < b ? a : b);
        notifyListeners();
        var ok = false;
        for (var attempt = 0; attempt < 3 && !ok && !_stop && allowed(); attempt++) {
          try {
            ok = await download(surah: n, reciter: reciter, translations: p.translations, voice: voice) != null;
          } on DownloadCancelled {
            break;
          } on FileSystemException catch (e) {
            quranError = 'Not enough storage on this device (${e.osError?.message ?? e.message}).';
            _stop = true;
          } catch (_) {
            await Future.delayed(retryDelay * (1 << attempt));
          }
        }
        _quranActive.remove(n);
        quranCurrent = _quranActive.isEmpty ? null : _quranActive.reduce((a, b) => a < b ? a : b);
        if (!ok && !_stop && allowed()) quranFailed.add(n);
        if (ok) quranFailed.remove(n);
        notifyListeners();
      }
    }

    await Future.wait([for (var w = 0; w < quranParallel; w++) worker()]);
    if (quranState == QuranState.running && !allowed()) quranState = QuranState.waitingForNetwork;
    quranCurrent = null;
    if (quranState == QuranState.running) {
      quranState = _stop ? QuranState.paused : quranDone >= reciter.surahCount ? QuranState.done : QuranState.paused;
      if (quranState == QuranState.paused && !_stop && quranFailed.isNotEmpty) {
        quranError = '${quranFailed.length} surah${quranFailed.length == 1 ? '' : 's'} could not be downloaded. Tap Resume to try again.';
      }
    }
    await _savePlan(active: quranState == QuranState.waitingForNetwork);
    onQuranProgress?.call(quranDone, null, reciter.surahCount);
    notifyListeners();
  }

  /// Bytes of the whole Quran for [r], and for the translation voice when
  /// given: exact for Quran.com recitations, otherwise measured on Surah
  /// Ya-Sin and scaled to the whole Quran.
  Future<int?> estimateQuranBytes(Reciter r, {Reciter? voice}) async {
    final key = '${r.id}|${voice?.id}';
    final cached = _estimates[key];
    if (cached != null) return cached;
    try {
      var total = await _estimateFor(r);
      if (voice != null) total += await _estimateFor(voice, ayahOnly: true);
      return _estimates[key] = total;
    } catch (_) {
      return null;
    }
  }

  final Map<String, int> _estimates = {};

  /// Bytes to save surah [n] with [r] (and the translation [voice]): exact
  /// for Quran.com recitations and full-surah files (one HEAD request);
  /// otherwise the reciter's whole-Quran size times this surah's share of the
  /// recitation time. Null when it cannot be worked out (offline).
  Future<int?> estimateSurahBytes(Reciter r, int n, {Reciter? voice}) async {
    try {
      var total = 0;
      final t = r.timingFor(n);
      if (t != null && (t.kind == TimingKind.qdc || t.kind == TimingKind.hosted)) {
        total += (await _qdcSizes(t.qdcId!))[n] ?? 0; // our timings are for Quran.com's file
      } else if (t != null) {
        final timing = await repo.timing(r, n);
        if (timing != null) total += await _headSize(timing.audioUrl);
      }
      if (total == 0 && r.ayahEdition != null) total += ((await _estimateFor(r, ayahOnly: true)) * await _share(n)).round();
      if (total == 0) return null;
      if (voice?.ayahEdition != null) total += ((await _estimateFor(voice!, ayahOnly: true)) * await _share(n)).round();
      return total;
    } catch (e) {
      debugPrint('Size estimate: $e');
      return null;
    }
  }

  final Map<int, Map<int, int>> _qdcCache = {};

  /// File size of each surah of a Quran.com recitation.
  Future<Map<int, int>> _qdcSizes(int qdcId) async {
    final c = _qdcCache[qdcId];
    if (c != null) return c;
    final d = await repo.api.getJson('${Endpoints.qdc}/audio/reciters/$qdcId/audio_files');
    return _qdcCache[qdcId] = {
      for (final f in d['audio_files'] as List) (f['chapter_id'] as num).toInt(): (f['file_size'] as num? ?? 0).toInt(),
    };
  }

  /// Surah [n]'s share of the whole Quran's recitation time, from the sizes
  /// of a constant-bitrate Quran.com recitation (Alafasy).
  Future<double> _share(int n) async {
    final sizes = await _qdcSizes(7);
    final all = sizes.values.fold<int>(0, (a, b) => a + b);
    return all == 0 ? 1 / 114 : (sizes[n] ?? 0) / all;
  }

  /// Surah Ya-Sin is about 1/101 of the whole Quran's recitation time.
  static const _yasinShare = 101.5;

  /// What surah [n]'s size is multiplied by for every surah [r] recorded.
  Future<double> _scaleFrom(Reciter r, int n) async {
    if (n == 36 && r.surahs == null) return _yasinShare;
    final sizes = await _qdcSizes(7);
    final part = sizes[n] ?? 0;
    if (part == 0) return r.surahCount.toDouble();
    return sizes.entries.where((e) => r.has(e.key)).fold<int>(0, (a, e) => a + e.value) / part;
  }

  final Map<String, Future<int>> _perReciter = {};

  /// Whole-Quran bytes for one reciter or voice, worked out once a session.
  Future<int> _estimateFor(Reciter r, {bool ayahOnly = false}) {
    final key = '${r.id}|$ayahOnly';
    final f = _perReciter[key] ??= _measureFor(r, ayahOnly: ayahOnly);
    f.catchError((_) {
      _perReciter.remove(key); // try again next time
      return 0;
    });
    return f;
  }

  Future<int> _measureFor(Reciter r, {bool ayahOnly = false}) async {
    final t = r.timing;
    if (!ayahOnly && t != null && t.kind == TimingKind.qdc) {
      return (await _qdcSizes(t.qdcId!)).values.fold<int>(0, (a, b) => a + b);
    }
    if (!ayahOnly && t != null) {
      // Measured on Ya-Sin, or on another surah when it was not recorded.
      final n = r.has(36) ? 36 : r.has(67) ? 67 : r.surahs!.first;
      final timing = await repo.timing(r, n);
      if (timing != null) return ((await _headSize(timing.audioUrl)) * await _scaleFrom(r, n)).round();
    }
    final urls = await repo.ayahAudio(r.ayahEdition!, 36);
    var sum = 0, next = 0;
    Future<void> worker() async {
      while (next < urls.length) {
        final n = await _headSize(urls[next++]);
        sum += n;
      }
    }

    await Future.wait([for (var w = 0; w < 6; w++) worker()]);
    return (sum * _yasinShare).round();
  }

  /// File size from a HEAD request, or from a one-byte range request when the
  /// server leaves the length out of HEAD replies.
  Future<int> _headSize(String url) async {
    final plain = Options(headers: {'accept-encoding': 'identity'});
    final r = await repo.api.dio.head<void>(url, options: plain);
    final n = int.tryParse(r.headers.value(Headers.contentLengthHeader) ?? '') ?? 0;
    if (n > 0) return n;
    final g = await repo.api.dio.get<List<int>>(url,
        options: Options(headers: {'accept-encoding': 'identity', 'range': 'bytes=0-0'}, responseType: ResponseType.bytes));
    return int.tryParse((g.headers.value('content-range') ?? '').split('/').last) ?? 0;
  }

  /// Removes every saved surah of one reciter.
  Future<void> removeReciter(String reciterId) async {
    if (quranPlan?.reciterId == reciterId) await cancelQuran();
    for (final r in _records.values.where((r) => r.reciterId == reciterId).toList()) {
      await remove(r);
    }
  }

  /// Removes every saved recitation, and the complete-Quran download with
  /// them: the audio folder is emptied, files of unfinished downloads too.
  /// The Quran text, timings and the stream cache stay.
  Future<void> removeAll() async {
    await cancelQuran();
    for (final j in jobs.values.toList()) {
      _cancelJob(j);
    }
    for (final r in _records.values.toList()) {
      await remove(r);
    }
    if (supported) {
      final d = Directory('${repo.store.filesRoot}/audio');
      try {
        if (await d.exists()) await d.delete(recursive: true);
      } catch (e) {
        debugPrint('Remove all downloads: $e');
      }
      _files.clear();
    }
    notifyListeners();
  }

  Future<void> remove(DownloadRecord r) async {
    final reciter = reciterById(r.reciterId);
    for (final dir in [
      _chapterPath(reciter.id, r.surah),
      if (reciter.ayahEdition != null) '${_audioDir(reciter.ayahEdition!)}/${r.surah}',
      if (r.voiceId != null) '${_audioDir(reciterById(r.voiceId).ayahEdition!)}/${r.surah}',
    ]) {
      final t = await FileSystemEntity.type(dir);
      if (t == FileSystemEntityType.file) await File(dir).delete();
      if (t == FileSystemEntityType.directory) await Directory(dir).delete(recursive: true);
      _files.removeWhere((p) => p == dir || p.startsWith('$dir/'));
    }
    _records.remove('${r.surah}_${r.reciterId}');
    await _saveIndex();
    notifyListeners();
  }

  Future<int> audioBytes() async {
    if (!supported) return 0;
    final d = Directory('${repo.store.filesRoot}/audio');
    if (!await d.exists()) return 0;
    var t = 0;
    await for (final f in d.list(recursive: true)) {
      if (f is File) t += await f.length();
    }
    return t;
  }

  Future<int> textBytes() => CacheStore.instance.sizeOf('');
}
