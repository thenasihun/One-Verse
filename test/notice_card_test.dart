// The notice card at the top of Home: what is on it, when it counts as seen,
// where its button leads, and that the longest texts fit. The notice board
// itself is played by a fake here.

import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/board.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/downloads.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/data/network.dart';
import 'package:oneverse/data/offline_sync.dart';
import 'package:oneverse/data/repository.dart';
import 'package:oneverse/state/app_update.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/notice_board.dart';
import 'package:oneverse/state/playback.dart';
import 'package:oneverse/state/playlists.dart';
import 'package:oneverse/state/reminders.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/listen/listen_screen.dart';
import 'package:oneverse/ui/playlists_screen.dart';
import 'package:oneverse/ui/screens/home_screen.dart';
import 'package:oneverse/ui/shell.dart';
import 'package:oneverse/ui/study.dart';
import 'package:oneverse/ui/widgets/common.dart';
import 'package:oneverse/ui/widgets/notice_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Board extends NoticeBoard {
  Notice? notice;
  Uint8List? bytes;
  int checks = 0, sights = 0, taps = 0, closes = 0;

  @override
  Notice? get showing => notice;
  @override
  Uint8List? get picture => bytes;
  @override
  Future<void> check() async => checks++;
  @override
  void seen() => sights++;
  @override
  void tapped() => taps++;
  @override
  Future<void> close() async {
    closes++;
    show(null);
  }

  void show(Notice? n, {Uint8List? picture}) {
    notice = n;
    bytes = picture;
    notifyListeners();
  }
}

class _Update extends AppUpdate {
  int checks = 0;
  @override
  Future<void> check() async => checks++;

  void show(bool on) {
    state = on ? UpdateState.available : UpdateState.none;
    visible = on;
    notifyListeners();
  }
}

class _FilesStore extends MemoryCacheStore {
  @override
  String? get filesRoot => '/nonexistent/oneverse-notice';
}

/// The 114 surahs, without text: the network is never asked.
class _Repo extends QuranRepository {
  _Repo(CacheStore store) : super(store: store) {
    surahs = _surahs;
  }
  @override
  Future<List<VerseText>> words(int n, {bool force = false}) => Completer<List<VerseText>>().future;
  @override
  Future<List<String>> translation(String edition, int n, {bool force = false}) => Completer<List<String>>().future;
}

class _FakePlayback extends Fake with ChangeNotifier implements Playback {
  @override
  final notice = ValueNotifier<String?>(null);
  @override
  bool get hasSession => false;
  @override
  bool get playing => false;
  @override
  bool get ayahWise => true;
  @override
  bool ayahWiseWith(Reciter r) => true;
  @override
  Reciter get reciter => reciterById('ar.alafasy');
  @override
  int get surah => 1;
  @override
  int get ayah => 1;
  @override
  Playlist? get run => null;
  @override
  void saveSession() {}
}

/// The last page opened. Not built: the listen screen has its own tests.
class _Pages extends NavigatorObserver {
  Route<dynamic>? last;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => last = route;
}

late List<SurahInfo> _surahs;
late Uint8List _png;

const _en = (title: 'The whole Quran, without internet', subtitle: 'Save all 114 surahs on Wi-Fi once, then listen anywhere.', button: 'Open Library');
const _ur = (title: 'پورا قرآن، انٹرنیٹ کے بغیر', subtitle: 'ایک بار وائی فائی پر تمام 114 سورتیں محفوظ کریں، پھر کہیں بھی سنیں۔', button: 'لائبریری کھولیں');

/// As long as the admin panel lets them be: 40, 120 and 24.
const _longEn = (
  title: 'Listen to all of the Quran in Ramadan 48',
  subtitle: 'Save every surah on Wi-Fi once and keep listening on the road, in the mountains and wherever there is no internet at all',
  button: 'Open my complete Library',
);
const _longUr = (
  title: 'رمضان المبارک میں پورا قرآن مجید سنیے گا',
  subtitle: 'تمام سورتیں ایک بار وائی فائی پر محفوظ کر لیجیے، پھر سفر میں، پہاڑوں میں اور ہر اس جگہ سنیے جہاں انٹرنیٹ بالکل نہیں ملتا',
  button: 'اب سب سورتیں محفوظ کیجیے',
);

Notice _notice({NoticeText en = _en, NoticeText? ur = _ur, NoticeTarget opens = const NoticeTarget.screen(NoticeScreen.library), bool closable = true}) =>
    Notice(id: 'n1', en: en, ur: ur, opens: opens, closable: closable, from: DateTime(2026), until: DateTime(2030));

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late _Board board;
  late _Update update;
  late Settings settings;
  late _Repo repo;

  setUpAll(() async {
    // The app's fonts, so text is as wide and as tall as on a phone.
    for (final f in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List) {
      final loader = FontLoader(f['family'] as String);
      for (final font in f['fonts'] as List) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
    _surahs = [
      for (final j in jsonDecode(await rootBundle.loadString('assets/data/surahs.json')) as List) SurahInfo.fromJson(j as Map<String, dynamic>),
    ];
    final drawing = ui.PictureRecorder();
    Canvas(drawing).drawColor(const Color(0xFF0E6B4F), BlendMode.src);
    final image = await drawing.endRecording().toImage(960, 288);
    _png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    // Without the plugin this only marks reminders as unavailable, so the
    // Shell's launch check does not wait on a timer.
    await Reminders.instance.init();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    NetworkStatus.instance.debugSet(NetKind.offline);
    CacheStore.instance = _FilesStore();
    NoticeBoard.instance = board = _Board();
    AppUpdate.instance = update = _Update();
    settings = Settings();
    await settings.load();
    settings.update((s) => s.wifiPrefetch = false);
    repo = _Repo(CacheStore.instance);
  });

  /// The card alone, above the verse of the day.
  Widget app(Widget home, {Brightness brightness = Brightness.dark, double text = 1}) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider<QuranRepository>.value(value: repo),
        ],
        child: MaterialApp(
          theme: AppTheme.build(brightness),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
          home: home,
        ),
      );
  Widget page() => Scaffold(body: ListView(children: const [NoticeCard(), Text('Verse of the day')]));

  void phone(WidgetTester t, [Size size = const Size(320, 640)]) {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> decode(WidgetTester t, Uint8List bytes) async {
    await t.runAsync(() => precacheImage(MemoryImage(bytes), t.element(find.byType(NoticeCard)), onError: (_, _) {}));
    await t.pumpAndSettle();
  }

  final close = find.byTooltip('Close this notice');
  final card = find.descendant(of: find.byType(NoticeCard), matching: find.byType(Material)).first;
  void readUrdu() => settings.update((s) => s.translationId = 'ur.jalandhry');

  group('the card', () {
    testWidgets('takes no room without a notice', (t) async {
      await t.pumpWidget(app(page()));
      expect(t.getTopLeft(find.text('Verse of the day')).dy, 0);
      expect(board.sights, 0);
    });

    testWidgets('picture, title, subtitle, button; closing takes it away', (t) async {
      phone(t);
      board.show(_notice(), picture: _png);
      await t.pumpWidget(app(page()));
      await decode(t, _png);
      final all = t.getRect(card), picture = t.getRect(find.byType(RawImage));
      expect(all.width, 280);
      expect((picture.left, picture.top, picture.width, picture.height), (all.left, all.top, 280, 84));
      expect(t.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      expect(t.getTopLeft(find.text(_en.title)).dy, greaterThan(picture.bottom));
      expect(t.getTopLeft(find.text(_en.subtitle)).dy, greaterThan(t.getBottomLeft(find.text(_en.title)).dy));
      expect(find.text(_en.button), findsOneWidget);
      expect(picture.contains(t.getCenter(close)), isTrue);
      expect(t.getCenter(close).dx, greaterThan(all.center.dx));

      await t.tap(close);
      await t.pumpAndSettle();
      expect((board.closes, board.taps), (1, 0));
      expect(find.text(_en.title), findsNothing);
      expect(t.getTopLeft(find.text('Verse of the day')).dy, 0);
    });

    testWidgets('without a picture there is no empty place, and the title keeps clear of the close button', (t) async {
      phone(t);
      board.show(_notice(en: _longEn));
      await t.pumpWidget(app(page()));
      await t.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(t.getTopLeft(find.text(_longEn.title)).dy - t.getTopLeft(card).dy, 13);
      expect(t.getRect(find.text(_longEn.title)).overlaps(t.getRect(find.byIcon(Icons.close_rounded))), isFalse);

      readUrdu();
      board.show(_notice(ur: _longUr));
      await t.pumpAndSettle();
      expect(t.getRect(find.text(_longUr.title)).overlaps(t.getRect(find.byIcon(Icons.close_rounded))), isFalse);
    });

    testWidgets('a picture that cannot be drawn leaves the star pattern', (t) async {
      final broken = Uint8List.fromList(utf8.encode('not a picture'));
      board.show(_notice(), picture: broken);
      await t.pumpWidget(app(page()));
      await decode(t, broken);
      expect(find.descendant(of: find.byType(NoticeCard), matching: find.byType(Art)), findsOneWidget);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('only what the notice has is there', (t) async {
      final gold = AppTheme.build(Brightness.dark).extension<OvColors>()!.gold;
      final button = find.descendant(of: find.byType(NoticeCard), matching: find.byWidgetPredicate((w) => w is Material && w.color == gold));
      board.show(_notice());
      await t.pumpWidget(app(page()));
      await t.pumpAndSettle();
      expect(button, findsOneWidget);
      expect(close, findsOneWidget);

      board.show(_notice(opens: const NoticeTarget.none()));
      await t.pumpAndSettle();
      expect(button, findsNothing);
      expect(find.text(_en.button), findsNothing);

      board.show(_notice(en: (title: 'Eid Mubarak', subtitle: '', button: ''), closable: false));
      await t.pumpAndSettle();
      expect(button, findsNothing);
      expect(close, findsNothing);
      expect(find.descendant(of: find.byType(NoticeCard), matching: find.byType(Text)), findsOneWidget);
    });

    testWidgets('a screen reader hears one group with two buttons, and no picture', (t) async {
      final handle = t.ensureSemantics();
      board.show(_notice(), picture: _png);
      await t.pumpWidget(app(page()));
      await decode(t, _png);
      final group = t.getSemantics(find.text(_en.title));
      expect(group.label, '${_en.title}\n${_en.subtitle}');
      final parts = <SemanticsNode>[];
      group.visitChildren((n) {
        parts.add(n);
        return true;
      });
      expect(parts, hasLength(2));
      expect(t.getSemantics(find.text(_en.button)), matchesSemantics(label: _en.button, isButton: true, isFocusable: true, hasTapAction: true, hasFocusAction: true));
      expect(t.getSemantics(close), isSemantics(tooltip: 'Close this notice', isButton: true, hasTapAction: true));
      handle.dispose();
    });
  });

  group('the language', () {
    testWidgets('Urdu for people who read an Urdu translation, from right to left', (t) async {
      phone(t);
      board.show(_notice(), picture: _png);
      await t.pumpWidget(app(page()));
      await decode(t, _png);
      expect(find.text(_en.title), findsOneWidget);
      expect(find.text(_ur.title), findsNothing);

      readUrdu();
      await t.pumpAndSettle();
      final all = t.getRect(card);
      for (final s in [_ur.title, _ur.subtitle, _ur.button]) {
        expect(t.widget<Text>(find.text(s)).style!.fontFamily, AppFonts.urdu);
        expect(t.renderObject<RenderParagraph>(find.text(s)).textDirection, TextDirection.rtl);
      }
      expect(find.text(_en.title), findsNothing);
      expect(t.getCenter(close).dx, lessThan(all.center.dx));
      expect(t.getRect(find.text(_ur.button)).right, all.right - 16 - 20);
    });

    testWidgets('English when the notice has no Urdu, and for every other language', (t) async {
      readUrdu();
      board.show(_notice(ur: null));
      await t.pumpWidget(app(page()));
      await t.pumpAndSettle();
      expect(t.renderObject<RenderParagraph>(find.text(_en.title)).textDirection, TextDirection.ltr);
      expect(t.widget<Text>(find.text(_en.title)).style!.fontFamily, AppFonts.ui);

      settings.update((s) => s.translationId = 'fa.makarem');
      board.show(_notice());
      await t.pumpAndSettle();
      expect(find.text(_en.title), findsOneWidget);
    });
  });

  group('seen', () {
    testWidgets('only when Home is in front', (t) async {
      board.show(_notice());
      Widget tabs(int i) => app(IndexedStack(index: i, children: [page(), const Text('Surahs')]));
      await t.pumpWidget(tabs(1));
      await t.pumpAndSettle();
      expect(board.sights, 0);

      final nav = t.state<NavigatorState>(find.byType(Navigator));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('A surah')))));
      await t.pumpAndSettle();
      await t.pumpWidget(tabs(0));
      await t.pumpAndSettle();
      expect(board.sights, 0);

      nav.pop();
      await t.pumpAndSettle();
      expect(board.sights, greaterThan(0));
    });

    testWidgets('it waits behind the update card, and is not seen meanwhile', (t) async {
      update.show(true);
      board.show(_notice());
      await t.pumpWidget(app(page()));
      await t.pumpAndSettle();
      expect(find.text(_en.title), findsNothing);
      expect(t.getTopLeft(find.text('Verse of the day')).dy, 0);
      expect(board.sights, 0);

      update.show(false);
      await t.pumpAndSettle();
      expect(find.text(_en.title), findsOneWidget);
      expect(board.sights, greaterThan(0));
    });
  });

  group('the longest texts fit', () {
    test('and are as long as they may be', () {
      for (final x in [_longEn, _longUr]) {
        expect((x.title.length, x.subtitle.length, x.button.length), (40, 120, 24));
      }
    });

    for (final width in [320.0, 412.0]) {
      for (final text in [1.0, 1.3, 2.0]) {
        for (final brightness in Brightness.values) {
          testWidgets('${width.round()} px, text $text, ${brightness.name}', (t) async {
            phone(t, Size(width, 1600));
            for (final urdu in [false, true]) {
              settings.update((s) => s.translationId = urdu ? 'ur.jalandhry' : 'en.sahih');
              final words = urdu ? _longUr : _longEn;
              for (final picture in [_png, null]) {
                board.show(_notice(en: _longEn, ur: _longUr), picture: picture);
                await t.pumpWidget(app(page(), brightness: brightness, text: text));
                if (picture != null) await decode(t, picture);
                await t.pumpAndSettle();
                expect(t.takeException(), isNull);

                final all = t.getRect(card);
                var above = all.top;
                for (final s in [words.title, words.subtitle, words.button]) {
                  final r = t.getRect(find.text(s));
                  expect(r.top, greaterThanOrEqualTo(above), reason: 'below what comes before it: $s');
                  expect(r.left, greaterThanOrEqualTo(all.left + 16));
                  expect(r.right, lessThanOrEqualTo(all.right - 16));
                  expect(r.bottom, lessThanOrEqualTo(all.bottom - 16));
                  final p = t.renderObject<RenderParagraph>(find.text(s));
                  expect(p.didExceedMaxLines, isFalse, reason: 'not cut: $s');
                  above = r.bottom;
                }
                final button = t.getSize(find.ancestor(of: find.text(words.button), matching: find.byType(InkWell)).first);
                expect(button.height, greaterThanOrEqualTo(48));
                // 44 px to touch: 21 px away from its middle still closes.
                expect(all.contains(t.getRect(close).topLeft) && all.contains(t.getRect(close).bottomRight), isTrue);
                for (final off in const [Offset(21, 0), Offset(-21, 0), Offset(0, 21), Offset(0, -21)]) {
                  board.closes = 0;
                  board.show(board.notice ?? _notice(en: _longEn, ur: _longUr), picture: picture);
                  await t.pumpAndSettle();
                  await t.tapAt(t.getCenter(close) + off);
                  expect(board.closes, 1, reason: 'touched $off from the middle');
                }
              }
            }
          });
        }
      }
    }
  });

  group('on Home', () {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    late _Pages pages;
    late ListeningLog log;

    Future<void> openApp(WidgetTester t, {NoticeTarget? opens}) async {
      phone(t, const Size(412, 900));
      if (opens != null) board.show(_notice(opens: opens));
      log = ListeningLog(store: CacheStore.instance);
      final downloads = Downloads(repo);
      await t.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider<QuranRepository>.value(value: repo),
          ChangeNotifierProvider.value(value: downloads),
          ChangeNotifierProvider.value(value: OfflineSync(repo)),
          ChangeNotifierProvider.value(value: log),
          ChangeNotifierProvider<Playback>.value(value: _FakePlayback()),
          ChangeNotifierProvider.value(value: NetworkStatus.instance),
        ],
        child: MaterialApp(theme: AppTheme.build(Brightness.dark), navigatorObservers: [pages = _Pages()], home: const Shell()),
      ));
      goToTab(1);
      goToTab(0);
      // The verse of the day never loads here, so its spinner never settles.
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    Future<void> tapButton(WidgetTester t) async {
      await t.tap(find.text(_en.button));
      expect(board.taps, 1);
    }

    int tab(WidgetTester t) => t.widget<IndexedStack>(find.byType(IndexedStack).first).index!;

    tearDown(() {
      goToTab(0);
      messenger.setMockMethodCallHandler(channel, null);
    });

    testWidgets('the first thing on Home, above the verse of the day', (t) async {
      await openApp(t, opens: const NoticeTarget.none());
      expect(find.descendant(of: find.byType(HomeScreen), matching: find.byType(NoticeCard)), findsOneWidget);
      expect(t.getBottomLeft(card).dy + 14, moreOrLessEquals(t.getTopLeft(find.text('VERSE OF THE DAY')).dy, epsilon: 24));
      expect(board.sights, greaterThan(0));
    });

    testWidgets('looks for news when the app opens and when it comes back to the front', (t) async {
      await openApp(t);
      expect((board.checks, update.checks), (1, 1));
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      expect(board.checks, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect((board.checks, update.checks), (2, 2));
    });

    for (final (screen, index) in [(NoticeScreen.surahs, 1), (NoticeScreen.progress, 2), (NoticeScreen.library, 3)]) {
      testWidgets('opens the ${screen.name} tab', (t) async {
        await openApp(t, opens: NoticeTarget.screen(screen));
        expect(tab(t), 0);
        await tapButton(t);
        await t.pump();
        expect(tab(t), index);
        // The Library, now on screen, asks the size of a whole download: let it answer.
        await t.pump(const Duration(seconds: 1));
      });
    }

    for (final (screen, type) in [(NoticeScreen.playlists, PlaylistsScreen), (NoticeScreen.bookmarks, BookmarksScreen)]) {
      testWidgets('opens the ${screen.name}', (t) async {
        await openApp(t, opens: NoticeTarget.screen(screen));
        await tapButton(t);
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
        expect(find.byType(type), findsOneWidget);
      });
    }

    for (final (surah, ayah, opened) in [(18, 10, 10), (18, 110, 110), (18, 400, 110), (114, 7, 6)]) {
      testWidgets('opens surah $surah at ayah $ayah${opened == ayah ? '' : ', which it does not have: at $opened'}', (t) async {
        await openApp(t, opens: NoticeTarget.surah(surah, ayah));
        await tapButton(t);
        final route = pages.last! as MaterialPageRoute<dynamic>;
        final screen = route.builder(t.element(find.byType(HomeScreen))) as ListenScreen;
        expect((screen.view, screen.surah, screen.scrollToAyah), (ListenView.list, surah, opened));
      });
    }

    for (final (name, answer) in <(String, Future<Object?> Function())>[
      ('opens', () async => true),
      ('has no app for it', () async => false),
      ('fails', () async => throw PlatformException(code: 'none')),
    ]) {
      testWidgets('a link outside the app: $name', (t) async {
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (c) {
          calls.add(c);
          return answer();
        });
        await openApp(t, opens: NoticeTarget.web(Uri.parse('https://nasihun.com/ramadan?from=app')));
        await tapButton(t);
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        final a = calls.single.arguments as Map;
        expect((calls.single.method, a['url'], a['useWebView']), ('launch', 'https://nasihun.com/ramadan?from=app', false));
        expect(find.text('Could not open the link'), name == 'opens' ? findsNothing : findsOneWidget);
        expect(tab(t), 0);
        await t.pump(const Duration(seconds: 3)); // the message goes away
      });
    }
  });
}
