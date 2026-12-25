// "News from One Verse": when Google is told about this phone and when it is
// not, the switch, and where a tapped notification leads. Google and the phone
// are played by a fake here.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/board.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/news.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/screens/about_screen.dart';
import 'package:oneverse/ui/screens/progress_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Line implements NewsLine {
  bool config = true, permitted = true, saysYes = true, online = true;
  String install = 'id1';
  Map<String, Object?>? start;

  /// Everything Google was asked, in order.
  final google = <String>[];
  final topics = <String>{};
  final shown = <NewsMessage>[];
  int asked = 0;
  Completer<void>? slowly;
  final arriving = StreamController<NewsMessage>.broadcast(sync: true), taps = StreamController<Map<String, Object?>>.broadcast(sync: true);

  Future<void> _ask(String what) async {
    google.add(what);
    if (!online) throw TimeoutException(what);
  }

  @override
  Future<bool> connect() async => config;
  @override
  Future<bool> allowed() async => permitted;
  @override
  Future<bool> ask() async {
    asked++;
    await slowly?.future;
    return permitted = saysYes;
  }

  @override
  Future<String> id() async {
    google.add('id');
    return install;
  }

  @override
  Future<void> follow(String topic) => _ask('+$topic').then((_) => topics.add(topic));
  @override
  Future<void> unfollow(String topic) => _ask('-$topic').then((_) => topics.remove(topic));
  @override
  Future<String?> code() => _ask('code').then((_) => 'c0de');
  @override
  Future<void> dropCode() => _ask('drop');
  @override
  Stream<NewsMessage> get arrived => arriving.stream;
  @override
  Future<void> show(NewsMessage m) async => shown.add(m);
  @override
  Stream<Map<String, Object?>> get tapped => taps.stream;
  @override
  Future<Map<String, Object?>?> startedBy() async => start;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Line line;
  late News news;
  var urdu = false;
  var now = DateTime(2026, 12, 25);
  String? zone;

  setUp(() {
    line = _Line();
    urdu = false;
    now = DateTime(2026, 12, 25);
    zone = 'Asia/Karachi';
    SharedPreferences.setMockInitialValues({});
  });

  /// The app is opened. What is saved on the phone stays from the last time.
  Future<NoticeTarget?> open() async {
    news = News(line: line, readsUrdu: () => urdu, timezone: () async => zone, now: () => now);
    final to = await news.start();
    await news.check();
    return to;
  }

  List<String> asked() {
    final l = [...line.google];
    line.google.clear();
    return l;
  }

  group('Who gets news', () {
    test('outside Europe it is on by itself', () async {
      await open();
      expect(news.on, isTrue);
      expect(line.topics, {'news', 'news_en'});
      expect(line.asked, 0, reason: 'the permission is asked for once, for the reminders');
    });

    test('in Europe, or where the zone is unknown, nothing happens before it is turned on', () async {
      for (final z in ['Europe/Berlin', 'Europe/London', null, 'UTC']) {
        zone = z;
        await open();
        expect((news.available, news.on), (true, false), reason: '$z');
        expect(asked(), isEmpty, reason: '$z');
      }
      expect(await news.turn(true), isTrue);
      await news.check();
      expect(line.topics, {'news', 'news_en'});
      await open();
      expect(news.on, isTrue, reason: 'a yes is kept');
    });

    test('nothing happens while the phone does not allow notifications, and it starts when it does', () async {
      line.permitted = false;
      await open();
      expect(asked(), isEmpty);
      expect(line.asked, 0);
      line.permitted = true; // the reminders asked
      await news.check(); // back in front
      expect(line.topics, {'news', 'news_en'});
    });

    test('notifications blocked later: Google forgets the phone', () async {
      await open();
      asked();
      line.permitted = false;
      await news.check();
      expect(line.topics, isEmpty);
      expect(asked().last, 'drop');
      await news.check();
      expect(asked(), isEmpty, reason: 'once is enough');
    });

    test('a move to Europe turns it off for who never chose, and only for them', () async {
      await open();
      zone = 'Europe/Paris';
      await news.check();
      expect((news.on, line.topics.length), (false, 0));

      zone = 'Asia/Karachi';
      await news.check();
      await news.turn(true);
      zone = 'Europe/Paris';
      await news.check();
      expect((news.on, line.topics.length), (true, 2));
    });

    test('a build without Firebase does nothing', () async {
      line.config = false;
      expect(await open(), isNull);
      news.languageMayHaveChanged();
      expect(news.available, isFalse);
      expect(await news.code(), isNull);
      expect(asked(), isEmpty);
    });
  });

  group('The switch', () {
    test('off: the phone stops following and its address is deleted, also after a restart', () async {
      await open();
      asked();
      await news.turn(false);
      await news.check();
      expect(asked(), ['-news', '-news_en', 'drop']);
      await open();
      expect(news.on, isFalse);
      expect(asked(), isEmpty);
    });

    test('on without the permission asks for it; a no leaves it off', () async {
      zone = 'Europe/Berlin';
      line
        ..permitted = false
        ..saysYes = false;
      await open();
      expect(await news.turn(true), isFalse);
      expect((line.asked, news.on, asked().length), (1, false, 0));
      line.saysYes = true;
      expect(await news.turn(true), isTrue);
      await news.check();
      expect((news.on, line.topics.length), (true, 2));
    });

    test('moved quickly: the last position counts', () async {
      await open();
      line.slowly = Completer();
      unawaited(news.turn(false));
      unawaited(news.turn(true));
      await news.turn(false);
      line.slowly!.complete(); // the phone's question is answered only now
      await pumpEventQueue();
      expect((news.on, line.topics.length), (false, 0));
      await open();
      expect(news.on, isFalse);
    });
  });

  group('The language', () {
    test('Urdu readers get the Urdu, and a change moves them', () async {
      urdu = true;
      await open();
      expect(line.topics, {'news', 'news_ur'});
      asked();
      news.languageMayHaveChanged(); // another setting changed
      await pumpEventQueue();
      expect(asked(), isEmpty);
      urdu = false;
      news.languageMayHaveChanged();
      await news.check();
      expect(line.topics, {'news', 'news_en'});
      final l = asked();
      expect(l.indexOf('-news_ur'), lessThan(l.indexOf('+news_en')), reason: 'never both, or a message comes twice');
    });
  });

  group('Without internet', () {
    test('following is done the next time', () async {
      line.online = false;
      await open();
      expect(line.topics, isEmpty);
      line.online = true;
      await open();
      expect(line.topics, {'news', 'news_en'});
      asked();
      await news.check();
      expect(asked(), ['id'], reason: 'and then not again');
    });

    test('turning off is done the next time too', () async {
      await open();
      line.online = false;
      await news.turn(false);
      await news.check();
      expect(line.topics, hasLength(2));
      line.online = true;
      await open();
      expect(line.topics, isEmpty);
      expect(asked().last, 'drop');
    });

    test('turned off again before it ever got through: nothing stays behind', () async {
      line.online = false;
      await open();
      await news.turn(false);
      await news.check();
      line.online = true;
      asked();
      await open();
      expect(asked(), ['-news', '-news_en', 'drop'], reason: 'Google may have heard the first try');
    });

    test('a language change that did not get through', () async {
      await open();
      line.online = false;
      urdu = true;
      await news.check();
      line.online = true;
      await open();
      expect(line.topics, {'news', 'news_ur'});
    });
  });

  test('it is renewed once a week, and after the clock went back', () async {
    await open();
    asked();
    now = now.add(const Duration(days: 6));
    await open();
    expect(asked().toSet(), {'id'});
    now = now.add(const Duration(days: 1));
    await open();
    expect(asked().toSet(), {'id', '+news', '+news_en'});
    now = now.subtract(const Duration(days: 40));
    await open();
    expect(asked().toSet(), {'id', '+news', '+news_en'});
  });

  test('"Delete my data" or a new phone: another install follows anew', () async {
    await open();
    asked();
    line
      ..install = 'id2'
      ..topics.clear();
    await news.check();
    expect(asked(), ['id', 'drop', '+news', '+news_en']);
    expect(line.topics, hasLength(2));
  });

  group('A tapped notification', () {
    test('leads where the notice\'s button would, or just to the app', () {
      final s = News.target({'kind': 'surah', 'surah': '18', 'ayah': '10'});
      expect(s.place, (surah: 18, ayah: 10));
      expect(News.target({'kind': 'screen', 'screen': 'playlists'}).screen, NoticeScreen.playlists);
      expect(News.target({'kind': 'web', 'url': 'https://nasihun.com/x'}).link, Uri.parse('https://nasihun.com/x'));
      for (final wrong in <Map<String, Object?>>[
        {},
        {'kind': 'none'},
        {'kind': 'surah'},
        {'kind': 'surah', 'surah': '115', 'ayah': '1'},
        {'kind': 'surah', 'surah': 'x', 'ayah': '1'},
        {'kind': 'surah', 'surah': '2', 'ayah': '0'},
        {'kind': 'screen', 'screen': 'a new one'},
        {'kind': 'web', 'url': 'http://nasihun.com'},
        {'kind': 'web', 'url': 'intent://x#Intent;end'},
        {'kind': 'something new', 'surah': '2', 'ayah': '1'},
      ]) {
        expect(News.target(wrong).isNone, isTrue, reason: '$wrong');
      }
    });

    test('shown by the app itself, it carries the same; a reminder is not taken for one', () {
      final data = {'kind': 'surah', 'surah': '36', 'ayah': '1'};
      expect(News.targetOf(News.payload(data))?.place, (surah: 36, ayah: 1));
      expect(News.targetOf('news:{broken')?.isNone, isTrue);
      for (final p in ['18:1', '67:1', 'playlist:abc', '']) {
        expect(News.targetOf(p), isNull, reason: p);
      }
    });

    test('opens with the app closed and in the background; in front it is shown first', () async {
      await open();
      line.start = {'kind': 'surah', 'surah': '18', 'ayah': '1'};
      expect((await open())?.place, (surah: 18, ayah: 1));
      final opened = <NoticeTarget>[];
      news.onOpen = opened.add;
      line.taps.add({'kind': 'screen', 'screen': 'library'});
      expect(opened.last.screen, NoticeScreen.library);

      line.shown.clear();
      const m = (title: 'T', body: 'B', picture: '', tag: 't1', data: <String, Object?>{'kind': 'none'});
      line.arriving.add(m);
      expect(line.shown.last, m);
      expect(opened, hasLength(1));
    });

    test('nobody listens before Google knows the phone', () async {
      zone = 'Europe/Berlin';
      line.start = {'kind': 'screen', 'screen': 'library'};
      expect(await open(), isNull);
      expect(line.arriving.hasListener || line.taps.hasListener, isFalse);
    });
  });

  group('The code for the admin page', () {
    test('works while news is off, and stays until news is turned off', () async {
      zone = 'Europe/Berlin';
      await open();
      expect(await news.code(), 'c0de');
      await news.check();
      await open();
      expect(asked(), ['code'], reason: 'the code is not deleted again at the next opening');
      expect(line.arriving.hasListener, isTrue, reason: 'a try also shows in front');
      await news.turn(false);
      await news.check();
      expect(asked().last, 'drop');
    });
  });

  group('On screen', () {
    Future<void> pump(WidgetTester t, Widget page) async {
      final store = MemoryCacheStore();
      CacheStore.instance = store;
      final settings = Settings(), log = ListeningLog();
      await settings.load();
      await log.init();
      await t.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: log),
          ChangeNotifierProvider<QuranRepository>.value(value: QuranRepository(store: store)),
        ],
        child: MaterialApp(theme: AppTheme.build(Brightness.dark), home: Scaffold(body: page)),
      ));
      await t.pump();
    }

    testWidgets('the switch is next to the reminders, and says when the phone blocks it', (t) async {
      zone = 'Europe/Berlin';
      line
        ..permitted = false
        ..saysYes = false;
      await open();
      News.instance = news;
      await pump(t, const ProgressScreen());
      await t.scrollUntilVisible(find.text('News from One Verse'), 300, scrollable: find.byType(Scrollable).first);
      final row = find.ancestor(of: find.text('News from One Verse'), matching: find.byType(InkWell)).first;
      Switch sw() => t.widget(find.descendant(of: row, matching: find.byType(Switch)));
      expect(sw().value, isFalse);
      await t.ensureVisible(row);
      await t.pump();
      await t.tap(find.descendant(of: row, matching: find.byType(Switch)));
      await t.pump();
      await t.pump();
      expect(sw().value, isFalse);
      expect(find.textContaining('The phone blocks news'), findsOneWidget);
      line.saysYes = true;
      sw().onChanged!(true);
      await t.pump();
      await t.pump();
      expect(sw().value, isTrue);
      expect(line.topics, hasLength(2));
    });

    testWidgets('a build without Firebase has no switch', (t) async {
      line.config = false;
      await open();
      News.instance = news;
      await pump(t, const ProgressScreen());
      await t.scrollUntilVisible(find.text('Special days'), 300, scrollable: find.byType(Scrollable).first);
      await t.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await t.pump();
      expect(find.text('News from One Verse'), findsNothing);
    });

    testWidgets('a long press on the version gives the code, to copy', (t) async {
      zone = 'Europe/Berlin';
      await open();
      News.instance = news;
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
        return null;
      });
      await pump(t, const AboutScreen());
      expect(line.google, isEmpty);
      await t.longPress(find.textContaining('by Nasihun'));
      await t.pumpAndSettle();
      expect(find.text('This phone\'s code for the admin page'), findsOneWidget);
      expect(find.text('c0de'), findsOneWidget);
      await t.tap(find.text('Copy'));
      await t.pumpAndSettle();
      expect(copied, 'c0de');

      line.online = false;
      await t.longPress(find.textContaining('by Nasihun'));
      await t.pumpAndSettle();
      expect(find.textContaining('Google gave no code'), findsOneWidget);
      expect(find.text('Copy'), findsNothing);
      expect(t.takeException(), isNull);
    });
  });
}
