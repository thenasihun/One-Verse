import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'downloads.dart';
import 'ground.dart';
import 'models.dart';
import 'repository.dart';

/// Runs one ffmpeg command; true when it succeeded. On the phone this is
/// ffmpeg-kit, in tests the system ffmpeg.
typedef FfmpegRunner = Future<bool> Function(List<String> args);

/// What to export: ayahs [from]..[to] of [surah] recited by [reciter], with the
/// translation read by [voice] after each ayah when it is set.
class ExportRequest {
  final int surah, from, to;
  final Reciter reciter;
  final Reciter? voice;
  final bool arabic; // false: only the translation is heard
  const ExportRequest({required this.surah, required this.from, required this.to, required this.reciter, this.voice, this.arabic = true});

  int get count => to - from + 1;
}

/// A piece of audio: a whole file, or the part of it between [start] and [end]
/// seconds.
class AudioPiece {
  final String path;
  final double? start, end;
  final int ayah;
  const AudioPiece(this.path, this.ayah, {this.start, this.end});
}

class ExportException implements Exception {
  final String message;
  const ExportException(this.message);
  @override
  String toString() => message;
}

/// The export with a moving background failed. One with a colour may still work.
class BackgroundException extends ExportException {
  const BackgroundException() : super('This phone could not make the video with the moving background.');
}

/// A video behind the ayah: an MP4 on the phone, cut to 1080 × [height].
class MovingBackground {
  final String path;
  final int height;

  /// Its last frame runs into its first by itself.
  final bool loops;
  const MovingBackground(this.path, this.height, {this.loops = false});
}

/// Builds shareable audio and video from recitations, on the phone.
///
/// Every input becomes 44.1 kHz stereo PCM first, so ayah files, cuts of a
/// full-surah file and translation audio (which come at different rates) join
/// cleanly; the result is AAC in an .m4a (audio) or H.264/MPEG-4 in an .mp4
/// (video).
class Exporter {
  Exporter(this.repo, this.downloads, {FfmpegRunner? run, Future<Directory> Function()? workDir, Dio? dio})
      : _run = run,
        _workDir = workDir ?? (() async => Directory('${(await getTemporaryDirectory()).path}/oneverse_share')),
        _dio = dio ?? Api.instance.dio;

  final QuranRepository repo;
  final Downloads downloads;
  final FfmpegRunner? _run;
  final Future<Directory> Function() _workDir;
  final Dio _dio;

  /// 0..1 while an export runs, null otherwise.
  final ValueNotifier<double?> progress = ValueNotifier(null);

  static const chunkSize = 40; // inputs per ffmpeg call
  static const maxVideoAyahs = 20;

  Future<bool> _ffmpeg(List<String> args) {
    final run = _run;
    if (run == null) throw const ExportException('Audio tools are not available here');
    return run(args);
  }

  Future<Directory> _dir(String sub) async {
    final d = Directory('${(await _workDir()).path}/$sub');
    await d.create(recursive: true);
    return d;
  }

  /// Where finished files go, ready to share.
  Future<Directory> outDir() => _dir('out');

  /// A fresh folder for one export's working files (video frames).
  Future<Directory> newWorkDir(String prefix) => _dir('${prefix}_${DateTime.now().microsecondsSinceEpoch}');

  /// Removes what earlier shares left: finished files and work folders older
  /// than [outAge], downloads in the cache older than [cacheAge].
  Future<void> clearOld({Duration outAge = const Duration(hours: 1), Duration cacheAge = const Duration(days: 1)}) async {
    final root = await _workDir();
    if (!await root.exists()) return;
    final now = DateTime.now();
    Future<void> drop(FileSystemEntity e, Duration age) async {
      try {
        if (now.difference((await e.stat()).modified) > age) await e.delete(recursive: true);
      } catch (e) {
        debugPrint('Share cleanup: $e');
      }
    }

    Future<void> sweep(String sub, Duration age) async {
      final d = Directory('${root.path}/$sub');
      if (!await d.exists()) return;
      await for (final e in d.list()) {
        await drop(e, age);
      }
    }

    await sweep('out', outAge);
    await sweep('cache', cacheAge);
    await for (final e in root.list()) {
      final name = e.uri.pathSegments.where((p) => p.isNotEmpty).last;
      if (e is Directory && (name.startsWith('work_') || name.startsWith('frames_'))) await drop(e, outAge);
    }
  }

  /// Downloads [url] once into the share cache.
  Future<String> _fetch(String url, String name) async {
    final f = File('${(await _dir('cache')).path}/$name');
    if (await f.exists() && await f.length() > 0) return f.path;
    final tmp = File('${f.path}.part');
    try {
      await _dio.download(url, tmp.path, options: Options(receiveTimeout: const Duration(minutes: 3)));
    } on DioException {
      throw const ExportException('Could not download the recitation. Check the connection and try again.');
    }
    await tmp.rename(f.path);
    return f.path;
  }

  /// The audio pieces for [r], in order: each ayah, and its translation after
  /// it when a voice is chosen.
  Future<List<List<AudioPiece>>> piecesByAyah(ExportRequest r) async {
    final out = <List<AudioPiece>>[for (var a = r.from; a <= r.to; a++) <AudioPiece>[]];
    if (!r.arabic && r.voice == null) throw const ExportException('Choose a translation that has audio.');
    final ed = r.reciter.ayahEdition;
    if (!r.arabic) {
      // Translation only: the reciter is not needed.
    } else if (ed != null) {
      final urls = await repo.ayahAudio(ed, r.surah);
      for (var a = r.from; a <= r.to; a++) {
        final local = downloads.ayahFile(ed, r.surah, a);
        out[a - r.from].add(AudioPiece(local ?? await _fetch(urls[a - 1], '${ed}_${r.surah}_$a.mp3'), a));
        _tick(a - r.from + 1, r.count * (r.voice == null ? 1 : 2) + 2);
      }
    } else {
      final t = await repo.timing(r.reciter, r.surah);
      if (t == null) throw ExportException('${r.reciter.name} has no recording of this surah.');
      final whole = r.from == 1 && r.to == repo.surah(r.surah).ayahs;
      if (t.ayahs.isEmpty && !whole) {
        throw ExportException('${r.reciter.name} has no ayah timings, so only the whole surah can be shared. Choose the whole surah or another reciter.');
      }
      final recording = t.recording ?? r.reciter.recordingName(r.surah);
      final file = downloads.chapterFile(r.reciter.id, r.surah, recording: recording) ?? await _fetch(t.audioUrl, '${r.reciter.id}_$recording.mp3');
      for (var a = r.from; a <= r.to; a++) {
        if (t.ayahs.isEmpty) {
          out[0].add(AudioPiece(file, a));
          break;
        }
        final at = t.ayahs[a - 1];
        if (at.to <= at.from) continue;
        // The first ayah keeps the opening (isti'adha, basmala) when the
        // whole surah is taken.
        final start = a == 1 && whole ? 0.0 : at.from / 1000;
        out[a - r.from].add(AudioPiece(file, a, start: start, end: at.to / 1000));
      }
    }
    final v = r.voice;
    if (v != null) {
      final ved = v.ayahEdition!;
      final urls = await repo.ayahAudio(ved, r.surah);
      for (var a = r.from; a <= r.to; a++) {
        final local = downloads.ayahFile(ved, r.surah, a);
        out[a - r.from].add(AudioPiece(local ?? await _fetch(urls[a - 1], '${ved}_${r.surah}_$a.mp3'), a));
        _tick(r.count + a - r.from + 1, r.count * 2 + 2);
      }
    }
    return out;
  }

  /// Neighbouring cuts of one file become a single cut, so a passage from a
  /// full-surah recording plays without seams.
  static List<AudioPiece> mergeContiguous(List<AudioPiece> pieces) {
    final out = <AudioPiece>[];
    for (final p in pieces) {
      final last = out.isEmpty ? null : out.last;
      if (last != null && last.path == p.path && last.end != null && p.start != null && (p.start! - last.end!).abs() < 0.05) {
        out[out.length - 1] = AudioPiece(p.path, last.ayah, start: last.start, end: p.end);
      } else {
        out.add(p);
      }
    }
    return out;
  }

  /// How much of the progress bar the audio takes: all of it, or less when
  /// the video's word frames are drawn afterwards.
  double _audioShare = 0.95;
  void _tick(int done, int total) => progress.value = (done / total * _audioShare).clamp(0.0, 0.95);

  /// The ffmpeg arguments that join [pieces] into one PCM WAV at [out].
  static List<String> joinArgs(List<AudioPiece> pieces, String out) {
    final args = <String>['-y', '-hide_banner', '-loglevel', 'error'];
    for (final p in pieces) {
      if (p.start != null) args.addAll(['-ss', p.start!.toStringAsFixed(3)]);
      if (p.end != null) args.addAll(['-to', p.end!.toStringAsFixed(3)]);
      args.addAll(['-i', p.path]);
    }
    final f = StringBuffer();
    for (var i = 0; i < pieces.length; i++) {
      f.write('[$i:a]aresample=44100,aformat=sample_fmts=s16:channel_layouts=stereo[s$i];');
    }
    for (var i = 0; i < pieces.length; i++) {
      f.write('[s$i]');
    }
    f.write('concat=n=${pieces.length}:v=0:a=1[out]');
    args.addAll(['-filter_complex', f.toString(), '-map', '[out]', '-c:a', 'pcm_s16le', out]);
    return args;
  }

  static List<String> _meta(String title, String artist) =>
      ['-metadata', 'title=$title', '-metadata', 'artist=$artist', '-metadata', 'album=One Verse', '-metadata', 'comment=Shared from One Verse'];

  /// Joins [pieces] (any number) into [wav], in chunks so that a whole surah
  /// does not open hundreds of inputs at once.
  Future<void> _join(List<AudioPiece> pieces, String wav, Directory tmp) async {
    if (pieces.length <= chunkSize) {
      if (!await _ffmpeg(joinArgs(pieces, wav))) throw const ExportException('Could not join the audio.');
      return;
    }
    final parts = <AudioPiece>[];
    for (var i = 0; i < pieces.length; i += chunkSize) {
      final part = '${tmp.path}/part_${i ~/ chunkSize}.wav';
      final slice = pieces.sublist(i, (i + chunkSize).clamp(0, pieces.length));
      if (!await _ffmpeg(joinArgs(slice, part))) throw const ExportException('Could not join the audio.');
      parts.add(AudioPiece(part, slice.first.ayah));
    }
    await _join(parts, wav, tmp);
  }

  static String fileTitle(SurahInfo s, ExportRequest r) =>
      r.from == 1 && r.to == s.ayahs ? 'Surah ${s.nameEn}' : r.from == r.to ? '${s.nameEn} ${r.surah}:${r.from}' : '${s.nameEn} ${r.surah}:${r.from}-${r.to}';

  static String safeName(String s) => s.replaceAll(RegExp(r'[^\w\-:. ]'), '').replaceAll(':', '.').trim();

  /// The shared file's name, without extension: what is in it and who reads.
  static String fileName(SurahInfo s, ExportRequest r) {
    final title = fileTitle(s, r);
    final v = r.voice;
    if (v == null) return safeName('$title - ${r.reciter.name}');
    if (!r.arabic) return '${safeName('$title - ${v.name}')} (translation only)';
    return '${safeName('$title - ${r.reciter.name}')} (with translation)';
  }

  /// One audio file with the request's ayahs (and translation), ready to share.
  Future<File> audio(ExportRequest r) async {
    progress.value = 0;
    try {
      final info = repo.surah(r.surah);
      final title = fileTitle(info, r);
      final artist = r.voice == null ? r.reciter.name : !r.arabic ? r.voice!.name : '${r.reciter.name} · ${r.voice!.name}';
      final tmp = await _dir('work_${DateTime.now().microsecondsSinceEpoch}');
      final pieces = mergeContiguous([for (final a in await piecesByAyah(r)) ...a]);
      if (pieces.isEmpty) throw const ExportException('Nothing to share for these ayahs.');
      final wav = '${tmp.path}/all.wav';
      await _join(pieces, wav, tmp);
      progress.value = 0.97;
      final out = '${(await outDir()).path}/${fileName(info, r)}.m4a';
      final ok = await _ffmpeg(['-y', '-hide_banner', '-loglevel', 'error', '-i', wav, '-c:a', 'aac', '-b:a', '160k', ..._meta(title, artist), out]);
      if (!ok) throw const ExportException('Could not make the audio file.');
      unawaited(tmp.delete(recursive: true).catchError((_) => tmp));
      return File(out);
    } finally {
      progress.value = null;
    }
  }

  /// Seconds of audio in a 44.1 kHz stereo 16-bit WAV written by [joinArgs].
  static Future<double> wavSeconds(String path) async => ((await File(path).length()) - 44) / (44100 * 2 * 2);

  static List<String> _encoder(String codec, int fps) => codec == 'h264_mediacodec'
      ? ['-c:v', 'h264_mediacodec', '-b:v', '5M', '-g', '${fps * 2}']
      : codec == 'libx264'
          ? ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20']
          : ['-c:v', 'mpeg4', '-q:v', '2', '-g', '${fps * 2}'];

  /// The ffmpeg arguments for a video that shows [cards] (PNG, one per ayah)
  /// for [seconds] each over [audio].
  static List<String> videoArgs(List<String> cards, List<double> seconds, String audio, String out, {required String codec, int fps = 24}) {
    final args = <String>['-y', '-hide_banner', '-loglevel', 'error'];
    for (var i = 0; i < cards.length; i++) {
      args.addAll(['-loop', '1', '-framerate', '$fps', '-t', seconds[i].toStringAsFixed(3), '-i', cards[i]]);
    }
    args.addAll(['-i', audio]);
    final f = StringBuffer();
    for (var i = 0; i < cards.length; i++) {
      final fadeOut = (seconds[i] - 0.35).clamp(0.0, 1e9);
      f.write('[$i:v]scale=1080:-2,format=yuv420p,fade=t=in:st=0:d=0.35'
          '${cards.length > 1 ? ',fade=t=out:st=${fadeOut.toStringAsFixed(3)}:d=0.35' : ''}[v$i];');
    }
    for (var i = 0; i < cards.length; i++) {
      f.write('[v$i]');
    }
    f.write('concat=n=${cards.length}:v=1:a=0[v]');
    args.addAll(['-filter_complex', f.toString(), '-map', '[v]', '-map', '${cards.length}:a']);
    args.addAll(_encoder(codec, fps));
    args.addAll(['-c:a', 'aac', '-b:a', '160k', '-r', '$fps', '-shortest', '-movflags', '+faststart', out]);
    return args;
  }

  /// Smallest believable video: a still card with sound is still tens of
  /// kilobytes per second (the audio alone is 20 KB/s at 160 kb/s).
  static int minVideoBytes(double seconds) => 16 * 1024 + (seconds * 8 * 1024).round();

  /// Whether [path] is a real video of about [seconds]: big enough, and its
  /// first video frame decodes.
  Future<bool> videoLooksRight(String path, double seconds) async {
    final f = File(path);
    if (!await f.exists() || await f.length() < minVideoBytes(seconds)) return false;
    return _ffmpeg(['-v', 'error', '-i', path, '-map', '0:v:0', '-frames:v', '1', '-f', 'null', '-']);
  }

  /// Video codecs to try in order: the phone's hardware encoder, then
  /// ffmpeg's own MPEG-4 encoder.
  List<String> videoCodecs = const ['h264_mediacodec', 'mpeg4'];

  /// Most word frames a video draws; a longer passage gets one card per ayah.
  static const maxWordFrames = 240;

  /// The frames that light each word of ayah [t] as it is recited, for an
  /// ayah whose audio starts at [startMs] in the recording and lasts
  /// [seconds] (translation audio after it included). Each frame is the file
  /// time it shows (-2: every word lit) and how long it stays.
  static List<(int ms, double seconds)> wordFrames(AyahTiming t, int startMs, double seconds) {
    final segs = [for (final s in t.segments) if (s.length == 3 && s[2] >= s[1]) s]..sort((a, b) => a[1].compareTo(b[1]));
    if (segs.isEmpty) return [(-2, seconds)];
    double at(int ms) => ((ms - startMs) / 1000).clamp(0.0, seconds);
    final out = <(int, double)>[];
    void add(int ms, double from, double to) {
      if (to - from < 0.02) return;
      out.add((ms, to - from));
    }
    add(segs.first[1] - 1, 0, at(segs.first[1]));
    for (var i = 0; i < segs.length; i++) {
      final end = i + 1 < segs.length ? segs[i + 1][1] : segs[i][2];
      add(segs[i][1], at(segs[i][1]), at(end));
    }
    add(-2, at(segs.last[2]), seconds);
    return out;
  }

  /// The ffmpeg arguments for a video of the frames in an ffconcat [list]
  /// over [audio].
  static List<String> frameVideoArgs(String list, String audio, String out, {required String codec, int fps = 24}) => [
        '-y', '-hide_banner', '-loglevel', 'error',
        '-f', 'concat', '-safe', '0', '-i', list,
        '-i', audio,
        '-vf', 'scale=1080:-2,fps=$fps,format=yuv420p',
        '-map', '0:v', '-map', '1:a',
        ..._encoder(codec, fps),
        '-c:a', 'aac', '-b:a', '160k', '-shortest', '-movflags', '+faststart', out,
      ];

  static String _quoted(String path) => "'${path.replaceAll("'", r"'\''")}'";

  /// An ffconcat list showing each of [frames] (PNG path, seconds) in turn.
  static String concatList(List<(String, double)> frames) {
    final b = StringBuffer('ffconcat version 1.0\n');
    for (final (i, (path, secs)) in frames.indexed) {
      // The last frame is held a little longer so the picture outlasts the sound.
      b.write('file ${_quoted(path)}\nduration ${(i == frames.length - 1 ? secs + 0.5 : secs).toStringAsFixed(3)}\n');
    }
    // ffmpeg ignores the last duration unless the file is listed again.
    b.write('file ${_quoted(frames.last.$1)}\n');
    return b.toString();
  }

  /// A video of the request: [cardFor] draws the card for each ayah (or for
  /// all of them when [oneCard] is true) and returns its PNG path. With
  /// [wordCardFor], and a recitation with word timings, each word lights up
  /// as it is recited: it draws ayah [ayah] at file time [ms] of timing [t]
  /// (ms -2: every word lit). [onNote] hears when words cannot light up and
  /// each ayah gets one card instead. Over a [background] the cards must be
  /// see-through; [BackgroundException] when it cannot be made with it.
  Future<File> video(ExportRequest r, Future<String> Function(int ayah) cardFor,
      {bool oneCard = false, Future<String> Function(int ayah, AyahTiming t, int ms)? wordCardFor, void Function(String note)? onNote, MovingBackground? background}) async {
    if (r.count > maxVideoAyahs) throw const ExportException('A video can hold up to $maxVideoAyahs ayahs. Choose fewer, or share audio.');
    progress.value = 0;
    try {
      final info = repo.surah(r.surah);
      SurahTiming? words;
      if (wordCardFor != null && !oneCard && r.arabic) {
        try {
          final t = await repo.timing(r.reciter, r.surah);
          if (t != null && t.ayahs.length >= r.to && [for (var a = r.from; a <= r.to; a++) t.ayahs[a - 1]].any((a) => a.segments.isNotEmpty)) words = t;
        } catch (e) {
          debugPrint('Word timings for the video: $e');
        }
      }
      _audioShare = background != null ? 0.2 : words != null ? 0.4 : 0.95;
      final tmp = await _dir('work_${DateTime.now().microsecondsSinceEpoch}');
      final byAyah = (await piecesByAyah(r)).where((l) => l.isNotEmpty).toList();
      final wavs = <String>[];
      final secs = <double>[];
      for (final (i, pieces) in byAyah.indexed) {
        final w = '${tmp.path}/ayah_$i.wav';
        if (!await _ffmpeg(joinArgs(pieces, w))) throw const ExportException('Could not join the audio.');
        wavs.add(w);
        secs.add(await wavSeconds(w));
      }
      final all = '${tmp.path}/all.wav';
      await _join([for (final w in wavs) AudioPiece(w, 0)], all, tmp);
      final out = '${(await outDir()).path}/${fileName(info, r)}.mp4';
      final seconds = secs.fold(0.0, (a, b) => a + b);

      // Word by word, when the recitation is timed and the passage short enough.
      final plan = <(int ayah, AyahTiming t, int ms, double seconds)>[];
      if (words != null) {
        for (final (i, l) in byAyah.indexed) {
          final a = l.first.ayah;
          final t = words.ayahs[a - 1];
          // An ayah file starts where its ayah starts in the surah recording
          // (as the player assumes); a cut of a surah file starts at its cut.
          final startMs = r.reciter.ayahEdition != null ? t.from : ((l.first.start ?? 0) * 1000).round();
          for (final (ms, s) in wordFrames(t, startMs, secs[i])) {
            plan.add((a, t, ms, s));
          }
        }
        if (plan.length > maxWordFrames) {
          plan.clear();
          onNote?.call('This passage is too long for each word to light up, so every ayah gets one card. Choose fewer ayahs for word by word.');
        }
      }
      if (background != null) {
        final cards = <(String, double)>[];
        void add(String card, double s, int of) {
          cards.add((card, s));
          progress.value = 0.2 + 0.25 * cards.length / of;
        }

        if (plan.isNotEmpty) {
          for (final (a, t, ms, s) in plan) {
            add(await wordCardFor!(a, t, ms), s, plan.length);
          }
        } else if (oneCard) {
          add(await cardFor(r.from), seconds, 1);
        } else {
          for (final (i, l) in byAyah.indexed) {
            add(await cardFor(l.first.ayah), secs[i], byAyah.length);
          }
        }
        try {
          await _overBackground(background, cards, all, seconds, out, tmp);
        } finally {
          unawaited(tmp.delete(recursive: true).catchError((_) => tmp));
        }
        return File(out);
      }
      if (plan.isNotEmpty) {
        progress.value = 0.4;
        final frames = <(String, double)>[];
        for (final (i, (a, t, ms, s)) in plan.indexed) {
          frames.add((await wordCardFor!(a, t, ms), s));
          progress.value = 0.4 + 0.52 * (i + 1) / plan.length;
        }
        final list = File('${tmp.path}/frames.txt');
        await list.writeAsString(concatList(frames));
        progress.value = 0.94;
        for (final codec in videoCodecs) {
          if (await _ffmpeg(frameVideoArgs(list.path, all, out, codec: codec)) && await videoLooksRight(out, seconds)) {
            unawaited(tmp.delete(recursive: true).catchError((_) => tmp));
            return File(out);
          }
          debugPrint('Word video with $codec failed the output check');
          await File(out).delete().catchError((_) => File(out));
        }
        debugPrint('Word video failed: one card per ayah instead');
      }

      progress.value = 0.96;
      final cards = <String>[];
      final cardSecs = <double>[];
      if (oneCard) {
        cards.add(await cardFor(r.from));
        cardSecs.add(seconds);
      } else {
        for (final (i, l) in byAyah.indexed) {
          cards.add(await cardFor(l.first.ayah));
          cardSecs.add(secs[i]);
        }
      }
      for (final codec in videoCodecs) {
        // A hardware encoder can "succeed" and write an empty file: the
        // output is checked, and the next codec tried when it is not a video.
        if (await _ffmpeg(videoArgs(cards, cardSecs, all, out, codec: codec)) && await videoLooksRight(out, seconds)) {
          unawaited(tmp.delete(recursive: true).catchError((_) => tmp));
          return File(out);
        }
        debugPrint('Video with $codec failed the output check');
        await File(out).delete().catchError((_) => File(out));
      }
      throw const ExportException('Could not make the video on this phone.');
    } finally {
      _audioShare = 0.95;
      progress.value = null;
    }
  }

  // ------------------------------------------------------- moving backgrounds

  /// A recitation longer than the video plays it again. So that nobody sees it
  /// start over, its last half second dissolves into its first: that half
  /// second is made once, as a small film, and laid over the start of every
  /// further round. The rest is read straight from the video's own file.
  /// One that loops by itself has no dissolve, which would show two pictures at
  /// once: its rounds follow one another at full length.
  static const seam = 0.5;

  /// When the next round starts, in a video of [length] seconds: on a frame.
  static double roundOf(double length, {int fps = 24}) => ((length - seam) * fps).floor() / fps;

  static String _s(double seconds) => seconds.toStringAsFixed(6);

  /// The background at [fps] and cut from its middle to [w] × [h]. Cut first:
  /// a wide card needs a third of an upright video, and only that is scaled.
  static String _cut(int w, int h, int fps) => "fps=$fps,crop='min(iw,ih*$w/$h)':'min(ih,iw*$h/$w)',"
      'scale=$w:$h:flags=bilinear:out_color_matrix=bt709:out_range=tv,setsar=1,format=yuv420p';

  /// Writes when each frame of [video] shows to [frames], and the picture
  /// without its sound to [copy].
  static List<String> readArgs(String video, String frames, {String? copy}) => [
        '-y', '-hide_banner', '-loglevel', 'error', '-i', video,
        '-map', '0:v:0', '-c', 'copy', '-f', 'framecrc', frames,
        if (copy != null) ...['-map', '0:v:0', '-c', 'copy', copy],
      ];

  /// The end of the last frame, from what [readArgs] wrote; 0 when there is none.
  static double lengthOf(String frames) {
    final base = RegExp(r'^#tb 0: (\d+)/(\d+)', multiLine: true).firstMatch(frames);
    if (base == null) return 0;
    var end = 0;
    for (final line in frames.split('\n')) {
      if (line.isEmpty || line.startsWith('#')) continue;
      final [_, _, at, long, ...] = [for (final x in line.split(',')) int.tryParse(x.trim()) ?? 0];
      end = math.max(end, at + long);
    }
    return end * int.parse(base[1]!) / int.parse(base[2]!);
  }

  /// [video] from [from] seconds to its end, which dissolves into its first
  /// half second. [cut] is what is done to each picture.
  static List<String> _dissolve(String video, double length, {required double from, required String cut}) => [
        '-y', '-hide_banner', '-loglevel', 'error',
        '-ss', _s(from), '-i', video,
        '-t', _s(seam), '-i', video,
        '-filter_complex',
        '[0:v]$cut[a];[1:v]$cut[b];[a][b]xfade=transition=fade:duration=${_s(seam)}:offset=${_s(roundOf(length) - from)}[v]',
        '-map', '[v]',
      ];

  static List<String> seamArgs(String video, double length, String out, {required int height, int fps = 24}) =>
      [..._dissolve(video, length, from: roundOf(length), cut: _cut(1080, height, fps)), '-c:v', 'mpeg4', '-q:v', '2', out];

  /// An ffconcat list playing [path] [rounds] times, each [seconds] after the one
  /// before. [cut]: it goes on for longer than that, and stops there.
  static String roundsList(String path, double seconds, int rounds, {required bool cut}) =>
      'ffconcat version 1.0\n${'file ${_quoted(path)}\n${cut ? 'outpoint' : 'duration'} ${_s(seconds)}\n' * rounds}';

  /// The ffmpeg arguments for a video of the see-through cards in the ffconcat
  /// list [cards] over [video] and with [audio], [seconds] long. With [round],
  /// [video] is a list from [roundsList], and so is [seams]: the dissolve at the
  /// start of each round, null for a video that loops by itself.
  static List<String> backgroundArgs(String video, String cards, String audio, String out,
      {required double seconds, required int height, required String codec, double? round, String? seams, int fps = 24}) {
    const list = ['-f', 'concat', '-safe', '0'];
    final half = 0.5 / fps; // so that a time just before or after its frame still counts as that frame
    return [
      '-y', '-hide_banner', '-loglevel', 'error',
      if (round != null) ...list, '-i', video,
      ...list, '-i', cards,
      '-i', audio,
      if (seams != null) ...[...list, '-i', seams],
      '-filter_complex',
      '[0:v]${_cut(1080, height, fps)}[${seams == null ? 'back' : 'rounds'}];'
          '${seams == null ? '' : '[3:v]setpts=PTS+${_s(round!)}/TB,format=yuv420p[seams];'
              "[rounds][seams]overlay=eof_action=pass:enable='gte(t,${_s(round - half)})*lt(mod(t+${_s(half)},${_s(round)}),${_s(seam)})'[back];"}'
          // A card is turned into video colours once, however long it shows.
          '[1:v]scale=1080:$height:out_color_matrix=bt709:out_range=tv,format=yuva420p[card];'
          '[back][card]overlay[v]',
      '-map', '[v]', '-map', '2:a',
      ..._encoder(codec, fps),
      '-c:a', 'aac', '-b:a', '160k', '-t', _s(seconds), '-movflags', '+faststart', out,
    ];
  }

  /// Runs [args], which make [seconds] of video, and moves [progress] from
  /// [from] to [to] by what ffmpeg says it has done.
  Future<bool> _watched(List<String> args, double seconds, Directory tmp, {required double from, required double to}) async {
    progress.value = from;
    final said = File('${tmp.path}/progress.txt');
    final timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      try {
        final at = RegExp(r'out_time_us=(\d+)').allMatches(said.readAsStringSync()).lastOrNull;
        if (at != null) progress.value = from + (to - from) * math.min(1.0, int.parse(at[1]!) / 1e6 / seconds);
      } on FileSystemException {
        // Nothing said yet.
      }
    });
    try {
      return await _ffmpeg(['-progress', said.path, ...args]);
    } finally {
      timer.cancel();
    }
  }

  /// How long the picture of [video] is, in seconds; 0 when it cannot be read.
  /// Puts a [copy] of it without sound there.
  Future<double> _read(String video, Directory tmp, {String? copy}) async {
    final frames = File('${tmp.path}/shown.txt');
    if (!await _ffmpeg(readArgs(video, frames.path, copy: copy))) return 0;
    return lengthOf(await frames.readAsString());
  }

  /// Writes the video [out]: [cards] over [b].
  Future<void> _overBackground(MovingBackground b, List<(String, double)> cards, String audio, double seconds, String out, Directory tmp) async {
    var video = '${tmp.path}/background.mp4';
    final length = await _read(b.path, tmp, copy: video);
    if (length < 2 * seam) throw const BackgroundException();
    final list = File('${tmp.path}/frames.txt');
    await list.writeAsString(concatList(cards));
    double? round;
    String? seams;
    if (length < seconds) {
      round = b.loops ? length : roundOf(length);
      final rounds = (seconds / round).ceil();
      if (!b.loops) {
        final film = '${tmp.path}/seam.mp4';
        if (!await _ffmpeg(seamArgs(video, length, film, height: b.height))) throw const BackgroundException();
        await File(seams = '${tmp.path}/seams.txt').writeAsString(roundsList(film, round, rounds, cut: false));
      }
      final again = roundsList(video, round, rounds, cut: !b.loops);
      await File(video = '${tmp.path}/rounds.txt').writeAsString(again);
    }
    for (final codec in videoCodecs) {
      final args = backgroundArgs(video, list.path, audio, out, seconds: seconds, height: b.height, codec: codec, round: round, seams: seams);
      // Also its length: a background that breaks off would leave the ayah on a still picture.
      if (await _watched(args, seconds, tmp, from: 0.48, to: 0.97) &&
          await videoLooksRight(out, seconds) &&
          await _read(out, tmp) > seconds - 0.5) {
        return;
      }
      debugPrint('Video over a background with $codec failed the output check');
      await File(out).delete().catchError((_) => File(out));
    }
    throw const BackgroundException();
  }

  /// Eight small pictures of [video], [seconds] long, from its first moment
  /// to its last, to measure where a card's text reads on it: the same
  /// pictures the panel measures each video's `fit` on (tool/videos/site.mjs).
  /// Null when they cannot be had.
  Future<GroundMap?> groundOf(String video, {required int seconds}) async {
    Directory? tmp;
    try {
      tmp = await newWorkDir('work');
      final file = '${tmp.path}/ground.rgba';
      if (!await _ffmpeg(groundArgs(video, seconds, file))) return null;
      return GroundMap.fromRgba(await File(file).readAsBytes());
    } catch (e) {
      debugPrint('Measuring the background: $e');
      return null;
    } finally {
      unawaited(tmp?.delete(recursive: true).then((_) {}, onError: (Object e) => debugPrint('Measuring the background: $e')));
    }
  }

  /// The pictures are picked before they are made small: the same ones, sooner.
  static List<String> groundArgs(String video, int seconds, String out) => [
        '-y', '-hide_banner', '-loglevel', 'error', '-i', video,
        '-vf', "select='isnan(prev_selected_t)+gte(t-prev_selected_t,${_s((seconds - 0.15) / 7 - 0.02)})',scale=${GroundMap.width}:${GroundMap.height}:flags=bicubic",
        '-fps_mode', 'vfr', '-frames:v', '8', '-f', 'rawvideo', '-pix_fmt', 'rgba', out,
      ];

  /// Pages a second in a [flipBook], and how wide they are.
  static const flipRate = 12, _flipWidth = 480;

  /// Draws [video] as numbered pictures into [into], for the studio's preview:
  /// `0001.jpg`, `0002.jpg` and so on, each there only once it is whole. They
  /// repeat without a jump, as in the finished video.
  Future<bool> flipBook(String video, Directory into, {bool loops = false}) async {
    final length = await _read(video, into);
    return length >= 2 * seam && await _ffmpeg(flipBookArgs(video, length, into.path, loops: loops));
  }

  static List<String> flipBookArgs(String video, double length, String into, {bool loops = false}) {
    const cut = 'fps=$flipRate,scale=$_flipWidth:-2:flags=bilinear:out_color_matrix=bt601:out_range=pc,setsar=1,format=yuvj420p';
    return [
      if (loops) ...['-y', '-hide_banner', '-loglevel', 'error', '-i', video, '-map', '0:v:0', '-vf', cut] else ..._dissolve(video, length, from: seam, cut: cut),
      '-q:v', '4', '-atomic_writing', '1', '$into/%04d.jpg',
    ];
  }
}
