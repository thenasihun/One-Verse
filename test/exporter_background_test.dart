// The FFmpeg commands of a shared video: unchanged without a moving
// background, and what is done with one. FFmpeg is played by a fake here;
// exporter_background_live_test.dart runs the real one.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/exporter.dart';
import 'package:oneverse/data/ground.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/repository.dart';

class _Repo extends Fake implements QuranRepository {
  _Repo({this.timed = true});
  final bool timed;
  @override
  SurahInfo surah(int n) => const SurahInfo(112, 'الإخلاص', 'Al-Ikhlaas', 'Sincerity', 4, true);
  @override
  Future<List<String>> ayahAudio(String edition, int n) async => ['1', '2', '3', '4'];
  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async => !timed
      ? null
      : const SurahTiming('x', [
          AyahTiming(0, 3000, [
            [1, 500, 1500],
            [2, 1500, 3000],
          ]),
          AyahTiming(3000, 6000, [
            [1, 3000, 6000],
          ]),
        ]);
}

class _Downloads extends Fake implements Downloads {
  @override
  String? ayahFile(String edition, int n, int ayah) => '/audio/$ayah.mp3';
}

void main() {
  late Directory dir;
  late Exporter ex;
  late List<String> ran;

  /// Seconds the background lasts; 0: FFmpeg cannot read it.
  late double length;

  /// Commands with this text in them fail.
  String? broken;

  /// Writes what FFmpeg would, enough for the exporter to go on.
  Future<bool> ffmpeg(List<String> args) async {
    ran.add(args.join(' ').replaceAll(dir.path, '~').replaceAll(RegExp(r'work_\d+'), 'work'));
    if (broken != null && ran.last.contains(broken!)) return false;
    final out = args.last;
    if (out.endsWith('.wav')) File(out).writeAsBytesSync(List.filled(44 + 44100 * 4 * (out.contains('all') ? 6 : 3), 0));
    if (out.endsWith('.mp4')) File(out).writeAsBytesSync(List.filled(200000, 0));
    if (args.contains('framecrc')) {
      final of = args[args.indexOf('-i') + 1].contains('/out/') ? 6.0 : length;
      if (of == 0) return false;
      File(args[args.indexOf('framecrc') + 1]).writeAsStringSync('#tb 0: 1/12800\n#media_type 0: video\n'
          '${[for (var f = 0; f < of * 25; f++) '0, ${f * 512 - 1024}, ${f * 512}, 512, 99, 0x12'].join('\n')}\n');
    }
    return true;
  }

  Future<String> card(int a) async => '/cards/$a.png';
  Future<String> word(int a, AyahTiming t, int ms) async => '/cards/${a}_$ms.png';
  final two = ExportRequest(surah: 112, from: 1, to: 2, reciter: reciterById('ar.alafasy'));
  const back = MovingBackground('/videos/dunes.mp4', 1920);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ov_back_export');
    ran = [];
    length = 14;
    broken = null;
    ex = Exporter(_Repo(), _Downloads(), run: ffmpeg, workDir: () async => dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('without a moving background nothing changed', () {
    test('one card per ayah', () {
      String cmd(List<double> s, String codec) => Exporter.videoArgs([for (var i = 0; i < s.length; i++) '/$i.png'], s, '/a.wav', '/o.mp4', codec: codec).join(' ');
      expect(
          cmd([4.5], 'h264_mediacodec'),
          '-y -hide_banner -loglevel error -loop 1 -framerate 24 -t 4.500 -i /0.png -i /a.wav '
          '-filter_complex [0:v]scale=1080:-2,format=yuv420p,fade=t=in:st=0:d=0.35[v0];[v0]concat=n=1:v=1:a=0[v] -map [v] -map 1:a '
          '-c:v h264_mediacodec -b:v 5M -g 48 -c:a aac -b:a 160k -r 24 -shortest -movflags +faststart /o.mp4');
      expect(
          cmd([4.5, 0.2], 'mpeg4'),
          '-y -hide_banner -loglevel error -loop 1 -framerate 24 -t 4.500 -i /0.png -loop 1 -framerate 24 -t 0.200 -i /1.png -i /a.wav '
          '-filter_complex [0:v]scale=1080:-2,format=yuv420p,fade=t=in:st=0:d=0.35,fade=t=out:st=4.150:d=0.35[v0];'
          '[1:v]scale=1080:-2,format=yuv420p,fade=t=in:st=0:d=0.35,fade=t=out:st=0.000:d=0.35[v1];[v0][v1]concat=n=2:v=1:a=0[v] -map [v] -map 2:a '
          '-c:v mpeg4 -q:v 2 -g 48 -c:a aac -b:a 160k -r 24 -shortest -movflags +faststart /o.mp4');
      expect(cmd([1], 'libx264'), contains(' -c:v libx264 -preset veryfast -crf 20 -c:a aac '));
    });

    test('word by word, from the first command to the last', () async {
      await ex.video(two, card, wordCardFor: word);
      const join = '-y -hide_banner -loglevel error';
      const one = 'aresample=44100,aformat=sample_fmts=s16:channel_layouts=stereo';
      expect(ran, [
        '$join -i /audio/1.mp3 -filter_complex [0:a]$one[s0];[s0]concat=n=1:v=0:a=1[out] -map [out] -c:a pcm_s16le ~/work/ayah_0.wav',
        '$join -i /audio/2.mp3 -filter_complex [0:a]$one[s0];[s0]concat=n=1:v=0:a=1[out] -map [out] -c:a pcm_s16le ~/work/ayah_1.wav',
        '$join -i ~/work/ayah_0.wav -i ~/work/ayah_1.wav -filter_complex [0:a]$one[s0];[1:a]$one[s1];[s0][s1]concat=n=2:v=0:a=1[out] -map [out] -c:a pcm_s16le ~/work/all.wav',
        '$join -f concat -safe 0 -i ~/work/frames.txt -i ~/work/all.wav -vf scale=1080:-2,fps=24,format=yuv420p -map 0:v -map 1:a '
            '-c:v h264_mediacodec -b:v 5M -g 48 -c:a aac -b:a 160k -shortest -movflags +faststart ~/out/${Exporter.fileName(_Repo().surah(112), two)}.mp4',
        '-v error -i ~/out/${Exporter.fileName(_Repo().surah(112), two)}.mp4 -map 0:v:0 -frames:v 1 -f null -',
      ]);
    });
  });

  group('with one', () {
    /// The commands after the audio is joined.
    List<String> picture() => ran.sublist(ran.indexWhere((c) => c.endsWith('/all.wav')) + 1);

    test('longer than the recitation: read once, no round and no seam', () async {
      final f = await ex.video(two, card, wordCardFor: word, background: back);
      expect(f.existsSync(), isTrue);
      final [read, make, look, check] = picture();
      expect(read, '-y -hide_banner -loglevel error -i /videos/dunes.mp4 -map 0:v:0 -c copy -f framecrc ~/work/shown.txt -map 0:v:0 -c copy ~/work/background.mp4');
      expect(
          make,
          '-progress ~/work/progress.txt -y -hide_banner -loglevel error -i ~/work/background.mp4 -f concat -safe 0 -i ~/work/frames.txt -i ~/work/all.wav '
          "-filter_complex [0:v]fps=24,crop='min(iw,ih*1080/1920)':'min(ih,iw*1920/1080)',scale=1080:1920:flags=bilinear:out_color_matrix=bt709:out_range=tv,setsar=1,format=yuv420p[back];"
          '[1:v]scale=1080:1920:out_color_matrix=bt709:out_range=tv,format=yuva420p[card];[back][card]overlay[v] '
          '-map [v] -map 2:a -c:v h264_mediacodec -b:v 5M -g 48 -c:a aac -b:a 160k -t 6.000000 -movflags +faststart ~/out/Al-Ikhlaas 112.1-2 - Mishary Alafasy.mp4');
      expect(look, contains('-frames:v 1'));
      expect(check, contains('framecrc'));
    });

    test('shorter: a film of the seam, then as many rounds as it takes', () async {
      length = 2.6;
      String? rounds, seams, words;
      ex = Exporter(_Repo(), _Downloads(), workDir: () async => dir, run: (args) async {
        if (args.contains('-progress')) {
          final work = Directory(File(args[1]).parent.path);
          String read(String name) => File('${work.path}/$name').readAsStringSync().replaceAll(work.path, '~');
          (rounds, seams, words) = (read('rounds.txt'), read('seams.txt'), read('frames.txt'));
        }
        return ffmpeg(args);
      });
      await ex.video(two, card, wordCardFor: word, background: const MovingBackground('/videos/dunes.mp4', 608));
      // 2.6 s less half a second, on a frame of 1/24 s: 50 frames.
      const round = '2.083333';
      final [_, film, make, ...] = picture();
      expect(film, startsWith('-y -hide_banner -loglevel error -ss $round -i ~/work/background.mp4 -t 0.500000 -i ~/work/background.mp4 -filter_complex [0:v]fps=24,crop='));
      expect(film, endsWith('[a][b]xfade=transition=fade:duration=0.500000:offset=0.000000[v] -map [v] -c:v mpeg4 -q:v 2 ~/work/seam.mp4'));
      expect(film, contains('scale=1080:608:'));
      expect(rounds, 'ffconcat version 1.0\n${"file '~/background.mp4'\noutpoint $round\n" * 3}');
      expect(seams, 'ffconcat version 1.0\n${"file '~/seam.mp4'\nduration $round\n" * 3}');
      expect(make, contains('-f concat -safe 0 -i ~/work/rounds.txt -f concat -safe 0 -i ~/work/frames.txt -i ~/work/all.wav -f concat -safe 0 -i ~/work/seams.txt '));
      expect(make, contains("[3:v]setpts=PTS+$round/TB,format=yuv420p[seams];[rounds][seams]overlay=eof_action=pass:enable='gte(t,2.062500)*lt(mod(t+0.020833,$round),0.500000)'[back];"));
      expect(words, contains("file '/cards/1_499.png'\nduration 0.500\nfile '/cards/1_500.png'\nduration 1.000\n"));
    });

    test('shorter, and it loops by itself: whole rounds one after another, no dissolve', () async {
      length = 2.6;
      String? rounds;
      ex = Exporter(_Repo(), _Downloads(), workDir: () async => dir, run: (args) async {
        if (args.contains('-progress')) {
          final work = Directory(File(args[1]).parent.path);
          rounds = File('${work.path}/rounds.txt').readAsStringSync().replaceAll(work.path, '~');
          expect(File('${work.path}/seams.txt').existsSync(), isFalse);
        }
        return ffmpeg(args);
      });
      await ex.video(two, card, wordCardFor: word, background: const MovingBackground('/videos/dunes.mp4', 1920, loops: true));
      final [_, make, ...] = picture();
      expect(rounds, 'ffconcat version 1.0\n${"file '~/background.mp4'\nduration 2.600000\n" * 3}', reason: '6 seconds of 2.6 each, to the last frame');
      expect(
          make,
          startsWith('-progress ~/work/progress.txt -y -hide_banner -loglevel error -f concat -safe 0 -i ~/work/rounds.txt -f concat -safe 0 -i ~/work/frames.txt -i ~/work/all.wav '
              "-filter_complex [0:v]fps=24,crop='min(iw,ih*1080/1920)':'min(ih,iw*1920/1080)',scale=1080:1920:flags=bilinear:out_color_matrix=bt709:out_range=tv,setsar=1,format=yuv420p[back];[1:v]"));
      expect(ran.where((c) => c.contains('xfade') || c.contains('seam')), isEmpty);
    });

    test('longer than the recitation: whether it loops makes no difference', () async {
      await ex.video(two, card, wordCardFor: word, background: back);
      final once = picture();
      ran.clear();
      await ex.video(two, card, wordCardFor: word, background: const MovingBackground('/videos/dunes.mp4', 1920, loops: true));
      expect(picture(), once);
    });

    test('every shape gets its own height, and audio is joined as always', () async {
      for (final h in [1920, 1350, 1080, 608]) {
        final args = Exporter.backgroundArgs('/b', '/c', '/a', '/o', seconds: 5, height: h, codec: 'mpeg4').join(' ');
        expect(args, contains("crop='min(iw,ih*1080/$h)':'min(ih,iw*$h/1080)',scale=1080:$h:"));
      }
      await ex.video(two, card, wordCardFor: word);
      final without = ran.take(3).toList();
      ran.clear();
      await ex.video(two, card, wordCardFor: word, background: back);
      expect(ran.take(3), without);
    });

    test('no word timings: one card for each ayah; no ayah timings: one for all', () async {
      ex = Exporter(_Repo(timed: false), _Downloads(), run: ffmpeg, workDir: () async => dir);
      final asked = <int>[];
      Future<String> count(int a) {
        asked.add(a);
        return card(a);
      }

      await ex.video(two, count, wordCardFor: word, background: back);
      expect(asked, [1, 2]);
      asked.clear();
      await ex.video(two, count, oneCard: true, background: back);
      expect(asked, [1]);
    });

    test('the progress goes up, by what FFmpeg says too, and ends', () async {
      final seen = <double>[];
      ex = Exporter(_Repo(), _Downloads(), workDir: () async => dir, run: (args) async {
        if (args.contains('-progress')) {
          final said = File(args[1])..writeAsStringSync('frame=0\nout_time_us=N/A\nprogress=continue\n');
          await Future<void>.delayed(const Duration(milliseconds: 700));
          said.writeAsStringSync('frame=72\nout_time_us=3000000\nprogress=continue\n', mode: FileMode.append);
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
        return ffmpeg(args);
      });
      ex.progress.addListener(() => seen.add(ex.progress.value ?? -1));
      await ex.video(two, card, wordCardFor: word, background: back);
      expect(seen.last, -1);
      final up = seen.sublist(0, seen.length - 1);
      expect(up, [...up]..sort());
      expect(up, contains(closeTo(0.48 + 0.49 / 2, 0.001)), reason: '3 of 6 seconds');
      expect(ex.progress.value, isNull);
    });

    test('the phone\'s own encoder fails: the next one', () async {
      broken = 'h264_mediacodec';
      await ex.video(two, card, background: back);
      expect(ran.where((c) => c.contains('-progress')).map((c) => c.contains('mpeg4')), [false, true]);
    });

    test('it cannot be made: a BackgroundException, no file, nothing left behind', () async {
      Future<void> fails(String why) async {
        await expectLater(ex.video(two, card, wordCardFor: word, background: back), throwsA(isA<BackgroundException>()), reason: why);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(Directory('${dir.path}/out').listSync(), isEmpty, reason: why);
        expect([for (final d in dir.listSync()) d.path].where((p) => p.contains('work_')), isEmpty, reason: why);
        expect(ex.progress.value, isNull);
      }

      length = 0;
      await fails('the file is gone, or is not a video');
      length = 0.9;
      await fails('too short to repeat');
      length = 3;
      broken = 'xfade';
      await fails('no seam');
      broken = 'overlay';
      await fails('no encoder can');
      broken = '-frames:v 1';
      await fails('the result does not open');
    });

    test('one that breaks off is refused', () async {
      ex = Exporter(_Repo(), _Downloads(), workDir: () async => dir, run: (args) async {
        final ok = await ffmpeg(args);
        final i = args.indexOf('framecrc');
        if (i > 0 && args.any((a) => a.contains('/out/'))) File(args[i + 1]).writeAsStringSync('#tb 0: 1/24\n0, 0, 0, 1, 9, 0x1\n0, 71, 71, 1, 9, 0x1\n');
        return ok;
      });
      await expectLater(ex.video(two, card, background: back), throwsA(isA<BackgroundException>()));
    });
  });

  test('the flip book dissolves too, but not for a video that loops by itself', () async {
    const pages = 'fps=12,scale=480:-2:flags=bilinear:out_color_matrix=bt601:out_range=pc,setsar=1,format=yuvj420p';
    final into = Directory('${dir.path}/book')..createSync();
    expect(await ex.flipBook('/v.mp4', into, loops: true), isTrue);
    expect(ran.last, '-y -hide_banner -loglevel error -i /v.mp4 -map 0:v:0 -vf $pages -q:v 4 -atomic_writing 1 ~/book/%04d.jpg');
    expect(await ex.flipBook('/v.mp4', into), isTrue);
    expect(
        ran.last,
        '-y -hide_banner -loglevel error -ss 0.500000 -i /v.mp4 -t 0.500000 -i /v.mp4 '
        '-filter_complex [0:v]$pages[a];[1:v]$pages[b];[a][b]xfade=transition=fade:duration=0.500000:offset=13.000000[v] -map [v] -q:v 4 -atomic_writing 1 ~/book/%04d.jpg');
  });

  test('how long a video is, from the times of its frames', () {
    expect(Exporter.lengthOf('#tb 0: 1/15360\n0, -1024, 0, 512, 9, 0x1\n0, 0, 1536, 512, 9, 0x2, F=0x0\n0, 512, 1024, 512, 9, 0x3\n'), closeTo(2048 / 15360, 1e-9));
    expect(Exporter.lengthOf(''), 0);
    expect(Exporter.lengthOf('#tb 0: 1/15360\n'), 0);
    expect(Exporter.roundOf(10), 9.5);
    expect(Exporter.roundOf(3.04), 2.5);
  });

  test('the phone measures a video on eight small pictures, picked as the panel picks them', () async {
    ex = Exporter(_Repo(), _Downloads(), workDir: () async => dir, run: (args) async {
      final ok = await ffmpeg(args);
      if (args.last.endsWith('.rgba')) File(args.last).writeAsBytesSync(List.filled(GroundMap.width * GroundMap.height * 4 * 8, 128));
      return ok;
    });
    final map = await ex.groundOf('/videos/dunes.mp4', seconds: 14);
    // The panel's own choice of pictures (tool/videos/site.mjs), 135 × 240.
    expect(ran, [
      "-y -hide_banner -loglevel error -i /videos/dunes.mp4 -vf select='isnan(prev_selected_t)+gte(t-prev_selected_t,1.958571)',scale=135:240:flags=bicubic "
          '-fps_mode vfr -frames:v 8 -f rawvideo -pix_fmt rgba ~/work/ground.rgba',
    ]);
    expect(map?.pictures, hasLength(8));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(dir.listSync(), isEmpty, reason: 'nothing left behind');

    broken = 'rawvideo';
    expect(await ex.groundOf('/videos/dunes.mp4', seconds: 14), isNull, reason: 'what it cannot read is not measured');
  });
}
