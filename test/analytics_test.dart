import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/state/analytics.dart';
import 'package:oneverse/ui/stats_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sink implements AnalyticsSink {
  _Sink({this.config = true});
  final bool config;
  bool collecting = false;
  int forgotten = 0;
  String codeNow = 'abc123';
  final events = <(String, Map<String, Object>)>[];
  final screens = <String>[];
  Iterable<String> get names => events.map((e) => e.$1);

  @override
  Future<bool> connect() async => config;
  @override
  Future<void> collect(bool on) async => collecting = on;
  @override
  void event(String name, Map<String, Object> params) => events.add((name, params));
  @override
  void screen(String name) => screens.add(name);
  @override
  void property(String name, String value) {}
  @override
  void crash(Object error, StackTrace? stack, {required bool fatal}) => events.add(('crash', {'fatal': '$fatal'}));
  @override
  void Function(int?) request(String url, String method) => (_) {};
  @override
  Future<String?> code() async => collecting ? codeNow : null; // as Google's: gone while off
  @override
  Future<void> forget() async => forgotten++;
}

void main() {
  late _Sink sink;
  Future<Analytics> open(String? zone, {Map<String, Object> saved = const {}, bool config = true}) async {
    SharedPreferences.setMockInitialValues(saved);
    sink = _Sink(config: config);
    final a = Analytics(sink: sink, timezone: () async => zone);
    await a.start();
    return a;
  }

  test('Europe is told by the time zone', () {
    for (final z in ['Europe/London', 'Europe/Berlin', 'Europe/Zurich', 'Atlantic/Reykjavik', 'Asia/Nicosia', 'Indian/Reunion', null, 'UTC', 'Etc/UTC']) {
      expect(Analytics.isEurope(z), isTrue, reason: '$z');
    }
    for (final z in ['Asia/Karachi', 'Asia/Kolkata', 'Asia/Riyadh', 'America/New_York', 'Europe/Istanbul', 'Africa/Cairo']) {
      expect(Analytics.isEurope(z), isFalse, reason: z);
    }
  });

  test('nothing is sent before the notice, then it is', () async {
    final a = await open('Asia/Karachi');
    a.event('x');
    a.screen('home');
    a.crash('boom', null);
    expect(a.noticeDue, isTrue);
    expect(sink.collecting, isFalse);
    expect(sink.events, isEmpty);
    expect(sink.screens, isEmpty);

    await a.choose(StatsChoice.told);
    a.event('x');
    expect(sink.collecting, isTrue);
    expect(sink.names, ['x']);
    expect(sink.screens, ['home'], reason: 'the screen in front is reported once collecting begins');
  });

  test('in the UK being told is not enough: it takes a yes', () async {
    final a = await open('Europe/London', saved: {'stats_choice': 'told'});
    a.event('x');
    expect(a.on, isFalse);
    expect(a.noticeDue, isTrue);
    expect(sink.collecting, isFalse);
    expect(sink.events, isEmpty);
    await a.choose(StatsChoice.allowed);
    a.event('x');
    expect(sink.names, ['x']);
  });

  test('off stays off after a restart', () async {
    final a = await open('Asia/Karachi', saved: {'stats_choice': 'off'});
    a.event('x');
    expect(a.noticeDue, isFalse);
    expect(sink.collecting, isFalse);
    expect(sink.events, isEmpty);
  });

  test('deleting turns it off, clears the phone and gives the code to delete by', () async {
    final a = await open('Asia/Karachi', saved: {'stats_choice': 'told'});
    expect(await a.forgetMe(), 'abc123');
    a.event('x');
    expect(sink.forgotten, 1);
    expect(sink.collecting, isFalse);
    expect(sink.events, isEmpty);
  });

  test('what was sent can be deleted after turning it off, also when it was on twice', () async {
    final a = await open('Asia/Karachi');
    expect(await a.forgetMe(), isNull, reason: 'nothing was sent yet');
    await a.choose(StatsChoice.allowed);
    await a.choose(StatsChoice.off);
    expect(await a.forgetMe(), 'abc123');
    sink.codeNow = 'def456';
    await a.choose(StatsChoice.allowed);
    await a.choose(StatsChoice.off);
    expect(await a.forgetMe(), 'abc123, def456');
    // The app was closed in between.
    final later = Analytics(sink: sink, timezone: () async => 'Asia/Karachi');
    await later.start();
    expect(await later.forgetMe(), 'abc123, def456');
  });

  test('someone who was only told is not counted once in Europe', () async {
    var zone = 'Asia/Karachi';
    SharedPreferences.setMockInitialValues({'stats_choice': 'told'});
    sink = _Sink();
    final a = Analytics(sink: sink, timezone: () async => zone);
    await a.start();
    expect(sink.collecting, isTrue);
    zone = 'Europe/London';
    await a.resumed();
    a.event('x');
    expect(sink.collecting, isFalse);
    expect(sink.events, isEmpty);
    expect(a.noticeDue, isTrue, reason: 'asked at the next start');
    zone = 'Asia/Karachi';
    await a.resumed();
    a.event('x');
    expect(sink.names, ['x']);
  });

  test('a build without the Firebase config sends and asks nothing', () async {
    final a = await open('Asia/Karachi', config: false);
    a.event('x');
    expect(a.available, isFalse);
    expect(a.noticeDue, isFalse);
    expect(sink.events, isEmpty);
    expect(await a.forgetMe(), isNull);
  });

  test('a recitation is reported once, when it is heard', () async {
    final a = await open('Asia/Karachi', saved: {'stats_choice': 'told'});
    void look(int s, bool playing, [String? error]) => a.playbackIs(surah: s, reciter: 'ar.alafasy', mode: 'arabic', playing: playing, error: error);
    look(67, false);
    look(67, true);
    look(67, true);
    look(67, false);
    look(67, true);
    look(68, true);
    expect(sink.names, ['recitation_start', 'recitation_start']);
    expect(sink.events.map((e) => e.$2['surah']), [67, 68]);
    look(68, false, 'You are offline.');
    look(68, false, 'You are offline.');
    expect(sink.names.where((n) => n == 'recitation_error'), hasLength(1));
  });

  test('buttons are reported without the names and numbers in them', () {
    expect(Analytics.label('Remove Al-Mulk'), 'Remove');
    expect(Analytics.label('Download Al-Mulk'), 'Download');
    expect(Analytics.label('Download the complete Quran'), 'Download the complete Quran');
    expect(Analytics.label('Ayah 12 actions'), 'Ayah actions');
    expect(Analytics.label('Bookmark · Al-Mulk 67:2'), 'Bookmark');
  });

  Future<void> notice(WidgetTester t, String zone) async {
    Analytics.instance = await open(zone);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.build(Brightness.dark),
      home: Builder(builder: (c) => TextButton(onPressed: () => showStatsNoticeIfDue(c), child: const Text('go'))),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
  }

  testWidgets('outside Europe the notice informs, and closing it is fine', (t) async {
    await notice(t, 'Asia/Karachi');
    expect(find.text('Turn off'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(Analytics.instance.choice, StatsChoice.told);
    expect(Analytics.instance.on, isTrue);
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Turn off'), findsNothing, reason: 'shown once');
  });

  testWidgets('in Europe closing the question means no', (t) async {
    await notice(t, 'Europe/Paris');
    expect(find.text('Allow'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(Analytics.instance.choice, StatsChoice.off);
    expect(sink.events, isEmpty);
  });
}
