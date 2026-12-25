// The update reminder: when the card is on Home, once a day, and what each
// answer from Google Play does. Play itself is played by a fake here.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/state/app_update.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/notice_board.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/ui/widgets/update_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('oneverse/update');

/// Google Play: what it finds, what the person answers, what it was asked.
class _Play {
  String? found = 'available';
  FutureOr<String?> Function() answer = () => 'accepted', fullAnswer = () => 'declined';
  bool installs = true;
  final calls = <String>[];

  _Play(TestDefaultBinaryMessenger messenger) {
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'check' => found ?? (throw PlatformException(code: 'play', message: 'not from Google Play')),
        'start' => await answer(),
        'important' => await fullAnswer(),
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

class _FakeBoard extends Fake with ChangeNotifier implements NoticeBoard {
  bool looked = false;
  @override
  Future<void> check() async => looked = true;
  @override
  String get importantBelow => looked ? '2.4.0' : '';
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
  late bool listening;
  late FutureOr<String> Function() importantBelow;

  Future<bool> openStore() async {
    storeOpened++;
    return true;
  }

  AppUpdate start() => AppUpdate.instance = AppUpdate(
        now: () => now,
        openStore: openStore,
        playing: () => listening,
        version: () async => '2.3.0',
        importantBelow: () async => await importantBelow(),
      );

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
    listening = false;
    importantBelow = () => '';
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

  group('important update', () {
    int opened() => play.calls.where((c) => c == 'important').length;
    setUp(() => importantBelow = () => '2.4.0');

    test('an older version: the full screen, and the card as usual when it is refused', () async {
      final u = await open();
      expect(opened(), 1);
      expect((u.state, u.visible), (UpdateState.available, true));
      await u.update(); // the card still works, in the usual way
      expect(play.calls.last, 'start');
    });

    test('once in each start of the app', () async {
      final u = await open();
      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(hours: 1));
        await u.check();
      }
      expect(opened(), 1);
      await open(const Duration(hours: 1));
      expect(opened(), 2);
    });

    for (final below in ['', '2.3.0', '2.2.9', 'x']) {
      test('not for this version when it is for those below "$below"', () async {
        importantBelow = () => below;
        expect((await open()).visible, isTrue);
        expect(opened(), 0);
      });
    }

    test('no newer version: nothing opens', () async {
      play.found = 'none';
      expect((await open()).visible, isFalse);
      expect(opened(), 0);
    });

    test('the panel gives no answer: the card as usual', () async {
      importantBelow = () => throw Exception('offline');
      expect((await open()).visible, isTrue);
      expect(opened(), 0);
    });

    test('someone who listens gets the card, and the full screen when nothing plays', () async {
      listening = true;
      final u = await open();
      expect((u.visible, opened()), (true, 0));
      listening = false;
      now = now.add(const Duration(minutes: 1));
      await u.check();
      expect(opened(), 1);
    });

    test('a recitation that starts while the panel is asked is not interrupted', () async {
      importantBelow = () {
        listening = true;
        return '2.4.0';
      };
      await open();
      expect(opened(), 0);
    });

    test('nobody said how to know that something plays: only the card', () async {
      final u = AppUpdate(now: () => now, openStore: openStore, version: () async => '2.3.0', importantBelow: () async => '2.4.0');
      await u.check();
      expect((u.visible, opened()), (true, 0));
    });

    test('Google Play does not allow this kind: the card as usual', () async {
      play.fullAnswer = () => throw PlatformException(code: 'play');
      var u = await open();
      expect((u.state, u.visible), (UpdateState.available, true));
      await u.update();
      play.found = 'downloading';
      u = await open(const Duration(minutes: 1)); // that is the usual kind
      expect((u.state, opened()), (UpdateState.downloading, 1));
    });

    test('only the store page can do the usual kind: the full screen still opens', () async {
      play.found = 'store';
      final u = await open();
      expect(opened(), 1);
      await u.update();
      expect(storeOpened, 1);
    });

    test('left before the panel answered: not over another app, but at the next opening', () async {
      final binding = TestWidgetsFlutterBinding.instance;
      addTearDown(() => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final u = await open();
      expect(opened(), 0);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await u.check();
      expect(opened(), 1);
    });

    test('two checks at once, refused quickly: it opens once', () async {
      final panel = [Completer<String>(), Completer<String>()];
      var asked = 0;
      importantBelow = () => panel[asked++].future;
      final u = start();
      final checks = [u.check(), u.check()];
      await pumpEventQueue();
      panel[0].complete('2.4.0');
      await pumpEventQueue();
      expect(opened(), 1);
      now = now.add(const Duration(seconds: 10));
      panel[1].complete('2.4.0');
      await Future.wait(checks);
      expect((asked, opened()), (2, 1));
    });

    test('"Update" or "No thanks" while the panel is asked: no second window', () async {
      for (final answer in ['accepted', 'declined']) {
        SharedPreferences.setMockInitialValues({});
        final panel = Completer<String>();
        importantBelow = () => panel.future;
        play.answer = () => answer;
        final u = start();
        final check = u.check();
        await pumpEventQueue();
        expect(u.visible, isTrue, reason: 'the card does not wait for the panel');
        await u.update();
        panel.complete('2.4.0');
        await check;
        expect(opened(), 0, reason: answer);
      }
    });

    test('the panel is the notice board, which looks for news first', () async {
      NoticeBoard.instance = _FakeBoard();
      addTearDown(() => NoticeBoard.instance = NoticeBoard());
      await AppUpdate(now: () => now, playing: () => false, version: () async => '2.3.0').check();
      expect(opened(), 1);
    });
  });

  group('important update, left half way', () {
    int opened() => play.calls.where((c) => c == 'important').length;

    /// The person accepts, and the app is closed before Play has finished.
    Future<void> leave() async {
      importantBelow = () => '2.4.0';
      play
        ..found = 'available'
        ..fullAnswer = () => Completer<String>().future;
      unawaited(start().check());
      await pumpEventQueue();
      expect(opened(), 1);
      play
        ..found = 'downloading'
        ..fullAnswer = () => 'accepted';
      importantBelow = () => ''; // no longer matters
    }

    for (final found in ['downloading', 'ready']) {
      test('the next opening goes on with it ($found)', () async {
        await leave();
        play.found = found;
        final u = await open(const Duration(minutes: 1));
        expect(opened(), 2);
        // And again, as long as it is not finished. Not at once: closing
        // Play's screen brings the app to the front too.
        await u.check();
        expect(opened(), 2);
        now = now.add(const Duration(minutes: 1));
        await u.check();
        expect(opened(), 3);
      });
    }

    test('not over a recitation: the card shows the progress', () async {
      await leave();
      listening = true;
      final u = await open(const Duration(minutes: 1));
      expect((u.state, u.visible, opened()), (UpdateState.downloading, true, 1));
      listening = false;
      now = now.add(const Duration(minutes: 1));
      await u.check();
      expect(opened(), 2);
    });

    test('refused then: the card offers it, and nothing opens by itself any more', () async {
      await leave();
      play.fullAnswer = () => 'declined';
      final u = await open(const Duration(minutes: 1));
      expect((u.state, u.visible, opened()), (UpdateState.available, true, 2));
      now = now.add(const Duration(minutes: 1));
      await u.check(); // Play is still busy with it
      expect(opened(), 2);
    });

    test('finished, or given up by Play: a later download of the usual kind is not taken for it', () async {
      for (final then in ['none', 'available']) {
        play.calls.clear();
        await leave();
        play.found = then;
        await open(const Duration(minutes: 1));
        play.found = 'downloading';
        expect((await open(const Duration(minutes: 1))).state, UpdateState.downloading);
        expect(opened(), 1, reason: then);
      }
    });

    test('the usual kind is never taken for it', () async {
      final u = await open();
      await u.update();
      importantBelow = () => '2.4.0';
      for (final found in ['downloading', 'ready']) {
        play.found = found;
        now = now.add(const Duration(minutes: 1));
        await u.check();
        await open(const Duration(minutes: 1));
      }
      expect(opened(), 0);
    });

    test('accepted, but the card is used before Play begins: the usual kind from then on', () async {
      importantBelow = () => '2.4.0';
      play.fullAnswer = () => 'accepted';
      final u = await open();
      await u.update();
      play.found = 'downloading';
      await open(const Duration(minutes: 1));
      expect(opened(), 1);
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
