// The update reminder: when the card is on Home, once a day, and what each
// answer from Google Play does. Play itself is played by a fake here.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/state/app_update.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/ui/widgets/update_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('oneverse/update');

/// Google Play: what it finds, what the person answers, what it was asked.
class _Play {
  String? found = 'available';
  FutureOr<String?> Function() answer = () => 'accepted';
  bool installs = true;
  final calls = <String>[];

  _Play(TestDefaultBinaryMessenger messenger) {
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'check' => found ?? (throw PlatformException(code: 'play', message: 'not from Google Play')),
        'start' => await answer(),
        _ => installs ? null : throw PlatformException(code: 'play'),
      };
    });
  }

  Future<void> tells(String state, {int done = 0, int total = 0}) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(MethodCall('progress', {'state': state, 'done': done, 'total': total})),
        (_) {},
      );
}

class _FakePlayback extends Fake with ChangeNotifier implements Playback {
  int saved = 0;
  @override
  void saveSession() => saved++;
}

class _FakeLog extends Fake with ChangeNotifier implements ListeningLog {
  int flushed = 0;
  @override
  Future<void> flush() async => flushed++;
}

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late _Play play;
  late DateTime now;
  late int storeOpened;

  AppUpdate start() => AppUpdate.instance = AppUpdate(now: () => now, openStore: () async {
        storeOpened++;
        return true;
      });

  /// The app is closed and opened again, some time later.
  Future<AppUpdate> open([Duration later = Duration.zero]) async {
    now = now.add(later);
    final u = start();
    await u.check();
    return u;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    play = _Play(messenger);
    now = DateTime(2026, 12, 25, 9);
    storeOpened = 0;
  });

  group('once a day', () {
    test('no newer version, or a copy that is not from Google Play: no card', () async {
      play.found = 'none';
      expect((await open()).visible, isFalse);
      play.found = null;
      final u = await open();
      expect((u.visible, u.state), (false, UpdateState.none));
    });

    test('without the Android part (tests, iOS): no card and no error', () async {
      messenger.setMockMethodCallHandler(_channel, null);
      expect((await open()).visible, isFalse);
    });

    test('shown on the first opening of a day, not on the next, and again tomorrow', () async {
      var u = await open();
      expect(u.visible, isTrue);
      await u.seen();
      expect((await open(const Duration(hours: 3))).visible, isFalse);
      u = await open(const Duration(hours: 12)); // after midnight
      expect(u.visible, isTrue);
    });

    test('not seen yet (the app opened on another page): the next opening still shows it', () async {
      await open();
      expect((await open(const Duration(hours: 1))).visible, isTrue);
    });

    test('left on screen, it stays when the app comes back to the front', () async {
      final u = await open();
      await u.seen();
      now = now.add(const Duration(minutes: 20));
      await u.check();
      expect(u.visible, isTrue);
    });

    test('"Tomorrow" hides it for today, also when the app stays open until the next day', () async {
      final u = await open();
      await u.seen();
      await u.later();
      expect(u.visible, isFalse);
      now = now.add(const Duration(hours: 1));
      await u.check();
      expect(u.visible, isFalse);
      now = DateTime(2026, 12, 26, 0, 5);
      await u.check();
      expect(u.visible, isTrue);
    });

    test('updated: the card is gone', () async {
      final u = await open();
      play.found = 'none';
      now = now.add(const Duration(minutes: 1));
      await u.check();
      expect((u.visible, u.state), (false, UpdateState.none));
    });
  });

  group('updating', () {
    test('accepted, downloading, ready, restart', () async {
      final u = await open();
      await u.update();
      expect((u.state, u.progress), (UpdateState.downloading, null));

      // Play's window closing brings the app to the front, and Play may still
      // give the old answer for a moment.
      now = now.add(const Duration(seconds: 1));
      await u.check();
      expect(u.state, UpdateState.downloading);

      await play.tells('downloading', done: 5, total: 20);
      expect(u.progress, 0.25);
      await play.tells('ready', done: 20, total: 20);
      expect((u.state, u.visible, u.progress), (UpdateState.ready, true, null));
      await u.install();
      expect(play.calls.last, 'install');
      expect(u.state, UpdateState.ready);
    });

    test('two quick taps open one window of Google Play', () async {
      final u = await open();
      final window = Completer<String>();
      play.answer = () => window.future;
      final first = u.update();
      final second = u.update();
      await u.check(); // the window covers the app: nothing changes meanwhile
      window.complete('accepted');
      await Future.wait([first, second]);
      expect(play.calls.where((c) => c == 'start'), hasLength(1));
    });

    test('"No thanks" in Google Play counts as tomorrow', () async {
      final u = await open();
      play.answer = () => 'declined';
      await u.update();
      expect(u.visible, isFalse);
      expect((await open(const Duration(hours: 2))).visible, isFalse);
      expect((await open(const Duration(days: 1))).visible, isTrue);
    });

    test('the download is cancelled in the notification: tomorrow', () async {
      final u = await open();
      await u.update();
      await play.tells('downloading', done: 1, total: 9);
      await play.tells('cancelled');
      expect((u.visible, u.progress), (false, null));
      expect((await open(const Duration(days: 1))).state, UpdateState.available);
    });

    for (final (name, fail) in <(String, void Function(_Play))>[
      ('Google Play says so', (p) => p.answer = () => 'failed'),
      ('Google Play throws', (p) => p.answer = () => throw PlatformException(code: 'play')),
    ]) {
      test('it cannot start ($name): Google Play itself is offered', () async {
        final u = await open();
        fail(play);
        await u.update();
        expect((u.state, u.visible), (UpdateState.failed, true));
        now = now.add(const Duration(seconds: 1));
        await u.check(); // back from Play's window
        expect(u.state, UpdateState.failed);
        await u.openStore();
        expect(storeOpened, 1);
        now = now.add(const Duration(minutes: 5));
        await u.check(); // came back without updating: may try again
        expect((u.state, u.visible), (UpdateState.available, true));
      });
    }

    test('the download fails half way', () async {
      final u = await open();
      await u.update();
      await play.tells('downloading', done: 1, total: 9);
      await play.tells('failed');
      expect((u.state, u.visible, u.progress), (UpdateState.failed, true, null));
    });

    test('installing fails', () async {
      play.found = 'ready';
      final u = await open();
      play.installs = false;
      await u.install();
      expect(u.state, UpdateState.failed);
    });

    test('only the store page can install it: that is opened, with no window of Play', () async {
      play.found = 'store';
      final u = await open();
      expect(u.state, UpdateState.available);
      await u.update();
      expect(storeOpened, 1);
      expect(play.calls, isNot(contains('start')));
    });

    test('closed while downloading: goes on, and is ready at the next opening of the same day', () async {
      var u = await open();
      await u.seen();
      await u.update();
      play.found = 'downloading';
      u = await open(const Duration(minutes: 2));
      expect((u.state, u.visible), (UpdateState.downloading, true));
      play.found = 'ready';
      u = await open(const Duration(minutes: 2));
      expect((u.state, u.visible), (UpdateState.ready, true));
      await u.later();
      expect((await open(const Duration(hours: 1))).visible, isFalse);
      expect((await open(const Duration(days: 1))).visible, isTrue);
    });
  });

  group('the card', () {
    late _FakePlayback playback;
    late _FakeLog log;

    Widget app(Widget home, {Brightness brightness = Brightness.dark, double text = 1}) => MultiProvider(
          providers: [
            ChangeNotifierProvider<Playback>.value(value: playback = _FakePlayback()),
            ChangeNotifierProvider<ListeningLog>.value(value: log = _FakeLog()),
          ],
          child: MaterialApp(
            theme: AppTheme.build(brightness),
            builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
            home: home,
          ),
        );
    Widget page() => Scaffold(body: ListView(children: const [UpdateCard(), Text('Verse of the day')]));

    Future<String?> seenDay() async => (await SharedPreferences.getInstance()).getString('update_seen_day');

    testWidgets('takes no room without a newer version', (t) async {
      play.found = 'none';
      await open();
      await t.pumpWidget(app(page()));
      expect(t.getTopLeft(find.text('Verse of the day')).dy, 0);
    });

    testWidgets('Update, the progress, Restart now: the place and the minutes are saved first', (t) async {
      await open();
      await t.pumpWidget(app(page()));
      await t.pumpAndSettle();
      expect(find.text('A new version is ready'), findsOneWidget);
      expect(await seenDay(), '2026-12-25');
      await t.tap(find.text('Update'));
      await t.pump();
      await play.tells('downloading', done: 1, total: 2);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Downloading the update'), findsOneWidget);
      expect(t.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.5);
      await play.tells('ready');
      await t.pumpAndSettle();
      await t.tap(find.text('Restart now'));
      await t.pumpAndSettle();
      expect((playback.saved, log.flushed, play.calls.last), (1, 1, 'install'));
    });

    testWidgets('Tomorrow takes it away', (t) async {
      await open();
      await t.pumpWidget(app(page()));
      await t.pumpAndSettle();
      await t.tap(find.text('Tomorrow'));
      await t.pumpAndSettle();
      expect(find.text('A new version is ready'), findsNothing);
      expect(t.getTopLeft(find.text('Verse of the day')).dy, 0);
    });

    testWidgets('behind another tab or page it does not count as shown', (t) async {
      await open();
      Widget tabs(int i) => app(IndexedStack(index: i, children: [page(), const Text('Surahs')]));
      await t.pumpWidget(tabs(1));
      await t.pumpAndSettle();
      expect(await seenDay(), isNull);

      final nav = t.state<NavigatorState>(find.byType(Navigator));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('A surah')))));
      await t.pumpAndSettle();
      await t.pumpWidget(tabs(0));
      await t.pumpAndSettle();
      expect(await seenDay(), isNull);

      nav.pop();
      await t.pumpAndSettle();
      expect(await seenDay(), '2026-12-25');
    });

    for (final text in [1.0, 1.3, 2.0]) {
      for (final brightness in Brightness.values) {
        testWidgets('every state fits a small phone, ${brightness.name}, text $text', (t) async {
          t.view
            ..physicalSize = const Size(320, 640)
            ..devicePixelRatio = 1;
          addTearDown(t.view.reset);
          final u = await open();
          await t.pumpWidget(app(page(), brightness: brightness, text: text));
          await t.pump(const Duration(milliseconds: 300));
          expect(find.text('Update'), findsOneWidget);
          await play.tells('downloading');
          await t.pump(const Duration(milliseconds: 300));
          expect(t.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, isNull);
          await play.tells('failed');
          await t.pump(const Duration(milliseconds: 300));
          expect(find.text('Open Google Play'), findsOneWidget);
          await play.tells('ready');
          await t.pump(const Duration(milliseconds: 300));
          expect(find.text('Restart now'), findsOneWidget);
          expect(u.visible, isTrue);
          expect(t.takeException(), isNull);
        });
      }
    }
  });
}
