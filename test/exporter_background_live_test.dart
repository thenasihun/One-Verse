@Tags(['live'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/exporter.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/ui/share_studio.dart';

/// Real cards over a real video, through the system ffmpeg with the arguments
/// the phone gives to ffmpeg-kit. No network. Pictures to look at and the
/// commands go into OUT: `OUT=dir flutter test --tags live test/exporter_background_live_test.dart`
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Directory(Platform.environment['OUT'] ?? Directory.systemTemp.createTempSync('ov_back_live').path);

  // Ar-Ra'd 13:28.
  const words = ['ٱلَّذِينَ', 'ءَامَنُواْ', 'وَتَطۡمَئِنُّ', 'قُلُوبُهُم', 'بِذِكۡرِ', 'ٱللَّهِۗ', 'أَلَا', 'بِذِكۡرِ', 'ٱللَّهِ', 'تَطۡمَئِنُّ', 'ٱلۡقُلُوبُ'];
  const meaning = 'Those who have believed and whose hearts are assured by the remembrance of Allāh. Unquestionably, by the remembrance of Allāh hearts are assured."';
  final ayah = VerseText(28, 1, 1, {for (final s in QuranScript.values) s: words});

  final commands = StringBuffer();
  Future<bool> ffmpeg(List<String> args) async {
    commands.writeln('ffmpeg ${args.map((a) => "'${a.replaceAll("'", r"'\''")}'").join(' ')}');
    final r = await Process.run('ffmpeg', args);
    if (r.exitCode != 0) printOnFailure('${r.stderr}');
    return r.exitCode == 0;
  }

  Future<List<double>> brightness(String path) async {
    final r = await Process.run('ffprobe', ['-v', 'error', '-f', 'lavfi', '-i', "movie='$path',signalstats", '-show_entries', 'frame_tags=lavfi.signalstats.YAVG', '-of', 'csv=p=0']);
    return [for (final l in '${r.stdout}'.split('\n')) ?double.tryParse(l.replaceAll(',', ''))];
  }

  Future<String> probe(String path, String what) async =>
      '${(await Process.run('ffprobe', ['-v', 'error', '-select_streams', 'v', '-show_entries', what, '-of', 'csv=p=0', path])).stdout}'.trim();

  testWidgets('real cards over a video, in every shape', (t) async {
    t.view.physicalSize = const Size(1200, 2400); // room for the tallest card
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      out.createSync(recursive: true);
      for (final (family, files) in const [
        ('Figtree', ['Figtree-400.ttf', 'Figtree-500.ttf', 'Figtree-600.ttf', 'Figtree-700.ttf']),
        ('Bricolage', ['BricolageGrotesque-700.ttf', 'BricolageGrotesque-800.ttf']),
        ('ReemKufi', ['ReemKufi-500.ttf', 'ReemKufi-700.ttf']),
        ('UthmanicHafs', ['UthmanicHafs1Ver18.ttf']),
      ]) {
        final l = FontLoader(family);
        for (final f in files) {
          l.addFont(rootBundle.load('assets/fonts/$f'));
        }
        await l.load();
      }
      // Clouds, the hardest to read on, and a dark evening. 30 pictures a second, with B-frames and sound, as from a stock site.
      for (final (name, look) in const [
        ('clouds', "perlin=s=360x640:r=30:octaves=4:persistence=0.6:xscale=0.012:yscale=0.016:tscale=0.25,format=gbrp,lutrgb=r='clip(70+(val-70)*1.6,60,255)':g='clip(120+(val-70)*1.2,110,255)':b='clip(170+(val-70)*0.8,165,255)'"),
        ('dusk', 'gradients=s=360x640:r=30:n=4:c0=0x2C2B55:c1=0xA8566A:c2=0xEFAE72:c3=0x3B1A1C:speed=0.03'),
      ]) {
        expect(
            await ffmpeg(['-y', '-loglevel', 'error', '-f', 'lavfi', '-i', '$look,scale=720:1280,format=yuv420p', '-f', 'lavfi', '-i', 'sine=f=200', '-t', '6.3', '-c:v', 'libx264', '-preset', 'veryfast', '-bf', '3', '-b:v', '3M', '-c:a', 'aac', '${out.path}/$name.mp4']),
            isTrue);
      }
      expect(await ffmpeg(['-y', '-loglevel', 'error', '-f', 'lavfi', '-i', 'sine=f=440:r=44100', '-t', '15', '-ac', '2', '${out.path}/ayah.wav']), isTrue);
    });

    for (final (size, video) in [(CardSize.story, 'clouds'), (CardSize.story, 'dusk'), (CardSize.post, 'clouds'), (CardSize.square, 'dusk'), (CardSize.wide, 'clouds')]) {
      final name = '${size.name}-$video';
      final key = GlobalKey();
      Future<String> draw(int lit, {bool over = true}) async {
        await t.pumpWidget(MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: ShareCard(
                info: const SurahInfo(13, 'الرعد', "Ar-Ra'd", 'The Thunder', 43, true),
                verses: [ayah],
                translations: const [meaning],
                edition: const TranslationEdition('en.sahih', 'Saheeh International', 'Saheeh International', 'en'),
                script: QuranScript.hafs,
                style: CardStyle.sand, // light, so over a video it must turn to light ink
                size: size,
                overVideo: over,
                highlight: lit,
                reciter: 'Mishary Alafasy',
              ),
            ),
          ),
        ));
        final f = File('${out.path}/$name-${over ? 'over' : 'plain'}-$lit.png');
        await t.runAsync(() async {
          await precacheImage(const AssetImage('assets/images/logo.png'), key.currentContext!);
        });
        await t.pump();
        await t.runAsync(() async {
          final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 3);
          await f.writeAsBytes((await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
        return f.path;
      }

      final cards = {for (var w = -2; w < words.length; w++) w: await draw(w), -1: await draw(-1)};
      final today = {if (name == 'story-clouds') for (var w = -2; w < words.length; w++) w: await draw(w, over: false)};
      await t.runAsync(() async {
        final ex = Exporter(_Repo(), _Downloads('${out.path}/ayah.wav'), run: ffmpeg, workDir: () async => Directory('${out.path}/$name'))..videoCodecs = const ['mpeg4'];
        final r = ExportRequest(surah: 13, from: 28, to: 28, reciter: reciterById('ar.alafasy'));
        Future<File> make(Map<int, String> cards, {MovingBackground? background}) => ex.video(r, (_) async => fail('word by word'),
            wordCardFor: (a, timing, ms) async => cards[ms == -2 ? -2 : wordAt(timing, ms, words.length)]!, background: background);
        if (today.isNotEmpty) {
          commands.writeln('# today, $name');
          (await make(today)).renameSync('${out.path}/$name-today.mp4');
        }
        commands.writeln('# $name');
        final f = await make(cards, background: MovingBackground('${out.path}/$video.mp4', ShareCard.pixelHeight(size)));
        expect(await probe(f.path, 'stream=width,height,r_frame_rate'), '1080,${ShareCard.pixelHeight(size)},24/1');
        expect(double.parse(await probe(f.path, 'stream=duration')), closeTo(15, 0.05));
        final shown = await brightness(f.path);
        expect(shown, hasLength(closeTo(360, 1)));
        // The video starts again at 5.79 and 11.58 s, and nobody sees it. A flash or a black picture would show too.
        var step = 0.0;
        for (var i = 1; i < shown.length; i++) {
          step = step > (shown[i] - shown[i - 1]).abs() ? step : (shown[i] - shown[i - 1]).abs();
        }
        expect(step, lessThan(4), reason: '$name: the largest change from one picture to the next');
        for (final at in ['0.3', '6.0', '13.5']) {
          await ffmpeg(['-y', '-loglevel', 'error', '-ss', at, '-i', f.path, '-frames:v', '1', '-vf', 'scale=540:-2', '${out.path}/$name-at-$at.png']);
        }
        f.renameSync('${out.path}/$name.mp4');
      });
    }
  });

  test('the flip book for the preview', () async {
    final book = await Directory('${out.path}/book').create(recursive: true);
    final ex = Exporter(_Repo(), _Downloads(''), run: ffmpeg, workDir: () async => out);
    commands.writeln('# flip book');
    expect(await ex.flipBook('${out.path}/clouds.mp4', book), isTrue);
    final pages = [for (final f in book.listSync()) if (f.path.endsWith('.jpg')) f.uri.pathSegments.last]..sort();
    expect(pages.first, '0001.jpg');
    expect(pages.length, closeTo((6.3 - 0.5) * Exporter.flipRate, 2));
    File('${out.path}/commands.txt').writeAsStringSync('$commands');
  });
}

class _Repo extends Fake implements QuranRepository {
  @override
  SurahInfo surah(int n) => const SurahInfo(13, 'الرعد', "Ar-Ra'd", 'The Thunder', 43, true);
  @override
  Future<List<String>> ayahAudio(String edition, int n) async => List.filled(43, '');
  @override
  Future<SurahTiming?> timing(Reciter r, int n, {bool force = false}) async =>
      SurahTiming('', [for (var a = 1; a <= 43; a++) AyahTiming(0, 15000, [for (var w = 0; w < 11; w++) [w + 1, 400 + w * 1300, 1700 + w * 1300]])]);
}

class _Downloads extends Fake implements Downloads {
  _Downloads(this.file);
  final String file;
  @override
  String? ayahFile(String edition, int n, int ayah) => file;
}
