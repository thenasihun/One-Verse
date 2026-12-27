// The Progress board: what the listening log keeps for it, the next
// reminder, the wording of each part, and the screen.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/cache_store_memory.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/state/listening_log.dart';
import 'package:oneverse/state/playlists.dart';
import 'package:oneverse/state/reminders.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/screens/progress_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'progress_world.dart';

void main() {
  group('the listening log keeps the ayahs heard', () {
    test('as short ranges', () {
      expect(ayahRanges({8, 1, 2, 3, 5, 7}), '1-3,5,7-8');
      expect(ayahRanges(const []), '');
      expect(parseAyahRanges('1-3,5,7-8'), {1, 2, 3, 5, 7, 8});
      expect(parseAyahRanges(''), isEmpty);
    });

    test('a surah counts once each of its ayahs was heard, on any days', () {
      final log = ListeningLog(store: MemoryCacheStore());
      for (var a = 1; a <= 4; a++) {
        log.addAyah(surah: 112, ayah: a, at: DateTime(2026, 12, a)); // four days
      }
      for (var a = 1; a < 7; a++) {
        log.addAyah(surah: 1, ayah: a, at: DateTime(2026, 12, 5));
      }
      expect(log.surahsHeard, 1, reason: 'Al-Ikhlas, not Al-Fatihah without its 7th ayah');
      log.addAyah(surah: 1, ayah: 7, at: DateTime(2026, 12, 6));
      expect(log.surahsHeard, 2);
      expect(log.totalAyahs, 11);
    });

    test('a count without an ayah, or an ayah the surah has not, is only counted', () {
      final log = ListeningLog(store: MemoryCacheStore());
      log.addAyah(at: DateTime(2026, 12, 1));
      log.addAyah(surah: 112, ayah: 5, at: DateTime(2026, 12, 1));
      log.addAyah(surah: 115, ayah: 1, at: DateTime(2026, 12, 1));
      expect(log.totalAyahs, 3);
      expect(log.days.values.single.heard, isEmpty);
    });

    test('survive a restart, in the month documents, and old days still read', () async {
      final store = MemoryCacheStore();
      // A day saved before this version: no ayahs kept.
      await store.write('listen_log_2026-11', {
        '2026-11-30': {'s': 600, 'h': List.filled(24, 0), 'r': {'ar.alafasy': 600}, 'q': {'67': 600}, 'a': 9},
        // A day whose ayahs cannot be read keeps the rest.
        '2026-11-29': {'s': 120, 'a': 2, 'v': 'not a map'},
      });
      final log = ListeningLog(store: store);
      await log.init();
      for (var a = 1; a <= 4; a++) {
        log.addAyah(surah: 112, ayah: a, at: DateTime(2026, 12, 2));
      }
      await log.flush();
      final again = ListeningLog(store: store);
      await again.init();
      expect(again.secondsOn(DateTime(2026, 11, 30)), 600);
      expect(again.secondsOn(DateTime(2026, 11, 29)), 120);
      expect(again.days['2026-11-30']!.heard, isEmpty);
      expect(((await store.read('listen_log_2026-12'))!.data as Map)['2026-12-02']['v'], {'112': '1-4'});
      expect(again.surahsHeard, 1);
      expect(again.totalAyahs, 15);
    });

    test('hours of the last 30 days, goal days, month totals and the first day', () {
      final log = ListeningLog(store: MemoryCacheStore());
      final now = DateTime(2026, 12, 25, 18);
      log.add(600, reciterId: 'a', surah: 1, at: DateTime(2026, 12, 25, 21));
      log.add(1500, reciterId: 'a', surah: 1, at: DateTime(2026, 12, 10, 5));
      log.add(300, reciterId: 'a', surah: 1, at: DateTime(2026, 11, 10, 21)); // 45 days back
      final h = log.hourTotals(now: now);
      expect((h[21], h[5], h.reduce((a, b) => a + b)), (600, 1500, 2100));
      expect(log.daysWithHours(now: now), 2);
      expect(log.goalDays(now, 20), 1, reason: '25 minutes on the 10th');
      expect(log.goalDays(now, 10), 2);
      expect(log.monthSeconds(DateTime(2026, 11, 3)), 300);
      expect(log.firstDay, DateTime(2026, 11, 10));
      expect(ListeningLog(store: MemoryCacheStore()).firstDay, isNull);
    });
  });

  group('the next reminder', () {
    late Settings s;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      s = Settings();
      await s.load();
    });
    final friday = DateTime(2026, 12, 25, 18, 40); // a Friday

    PlannedReminder? next(DateTime now, {bool counts = false, int streak = 3}) => nextReminder(s, now: now, todayCounts: counts, streak: streak);

    test('with all on: before the streak breaks this evening, while today has not counted', () {
      expect(next(friday), (when: DateTime(2026, 12, 25, 20), what: 'Before your streak breaks'));
      expect(next(friday, streak: 0)!.what, 'Daily reminder', reason: 'no streak to keep');
      expect(next(friday, counts: true)!.when, DateTime(2026, 12, 25, 21, 30), reason: 'the streak one waits for tomorrow');
    });

    test('later in the night: Al-Mulk, then tomorrow', () {
      expect(next(DateTime(2026, 12, 25, 21, 45)), (when: DateTime(2026, 12, 25, 22, 30), what: 'Al-Mulk before sleep'));
      s.update((x) => x.reminders = {...x.reminders, 'mulk': false});
      expect(next(DateTime(2026, 12, 25, 23)), (when: DateTime(2026, 12, 26, 21, 30), what: 'Daily reminder'), reason: 'after 8 PM no streak one today');
    });

    test('Al-Kahf on the next Friday', () {
      s.update((x) => x.reminders = {for (final k in x.reminders.keys) k: k == 'kahf'});
      expect(next(friday), (when: DateTime(2027, 1, 1, 7, 15), what: 'Al-Kahf on Friday'));
      expect(next(DateTime(2026, 12, 25, 6))!.when, DateTime(2026, 12, 25, 7, 15));
    });

    test('a playlist on its own days, and nothing when all are off', () {
      s.update((x) {
        x.reminders = {for (final k in x.reminders.keys) k: false};
        x.playlists = [Playlist(id: 'p', name: 'Before sleep', items: [const PlaylistItem(67, 1, 30)], remind: true, remindAt: 22 * 60, days: {DateTime.monday})];
      });
      expect(next(friday), (when: DateTime(2026, 12, 28, 22), what: 'Before sleep'));
      s.update((x) => x.playlists = []);
      expect(next(friday), isNull);
    });

    test('a special day, at its own hour', () {
      s.update((x) => x.reminders = {for (final k in x.reminders.keys) k: k == 'special'});
      final r = next(friday)!;
      final day = upcomingSpecialDays(friday).first;
      expect(r.what, day.title);
      expect(r.when, DateTime(day.date.year, day.date.month, day.date.day, day.surah == 97 ? 21 : 6, 30));
    });
  });

  group('words', () {
    test('how much is left to hear today', () {
      expect(streakLine(streak: 3, heardSeconds: 0, goalMinutes: 20), 'Listen 1 minute today to keep your 3-day streak.');
      expect(streakLine(streak: 3, heardSeconds: 25, goalMinutes: 20), 'Listen 35 more seconds today to keep your 3-day streak.');
      expect(streakLine(streak: 0, heardSeconds: 59, goalMinutes: 20), 'Listen 1 more second today to start a streak.');
      expect(streakLine(streak: 4, heardSeconds: 12 * 60 + 30, goalMinutes: 20), 'Today counts for your streak. 8 more minutes for your daily goal.');
      expect(streakLine(streak: 4, heardSeconds: 19 * 60 + 30, goalMinutes: 20), 'Today counts for your streak. 1 more minute for your daily goal.');
      expect(streakLine(streak: 4, heardSeconds: 20 * 60, goalMinutes: 20), 'Today counts, and your daily goal is met.');
    });

    test('the two hours with the most listening, and the next most apart from them', () {
      final h = List.filled(24, 0);
      h[21] = 500;
      h[22] = 520;
      h[5] = 200;
      h[6] = 150;
      h[23] = 300; // overlaps 22–23, so it is not "next"
      h[12] = 10;
      final p = listeningPeak(h);
      expect((p.start, p.next), (21, 5));
      expect(p.share, (1020 * 100 / 1680).round());
      // Across midnight.
      final m = List.filled(24, 0)..[23] = 100..[0] = 100;
      expect(listeningPeak(m), (start: 23, share: 100, next: null));
    });

    test('the part of the day, and the hours', () {
      expect(dayPart(21), ('at night', 'night'));
      expect(dayPart(5).$2, 'early morning');
      expect(dayPart(1).$1, 'late at night');
      expect(dayPart(14).$1, 'in the afternoon');
      expect(hourSpan(21), '9 to 11 PM');
      expect(hourSpan(5), '5 to 7 AM');
      expect(hourSpan(11), '11 AM to 1 PM');
      expect(hourSpan(23), '11 PM to 1 AM');
      expect(hourSpan(0), '12 to 2 AM');
      expect(hourSpan(21, h24: true), '21:00 to 23:00');
    });
  });

  group('on screen', () {
    setUpAll(() async {
      await loadAppFonts();
      await Reminders.instance.init(); // no plugin here: marks it unavailable
    });
    tearDown(() {
      Reminders.instance.debugSetPermission(null);
      Reminders.instance.requestReschedule = null;
    });

    Future<ProgressWorld> open(WidgetTester t, {bool seed = true, bool session = true, bool? allowed, bool grants = false}) async {
      t.view.physicalSize = const Size(390 * 3, 844 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      Reminders.instance.debugSetPermission(allowed, grants: grants);
      final w = (await t.runAsync(() async {
        final w = await ProgressWorld.create(session: session);
        if (seed) w.seedBoard();
        return w;
      }))!;
      addTearDown(() => t.runAsync(w.dispose));
      await t.pumpWidget(w.progress());
      await t.pump();
      return w;
    }

    Future<void> show(WidgetTester t, Finder f) async {
      await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
      await t.pump();
    }

    testWidgets('the week: missed, counted, today still open, days to come', (t) async {
      final sem = t.ensureSemantics();
      await open(t);
      for (final l in ['Monday, missed', 'Tuesday, counted', 'Wednesday, counted', 'Thursday, counted', 'Today, not counted yet', 'Saturday', 'Sunday']) {
        expect(find.bySemanticsLabel(l), findsOneWidget, reason: l);
      }
      expect(find.text('Listen 1 minute today to keep your 3-day streak.'), findsOneWidget);
      expect(find.text('14 days'), findsOneWidget, reason: 'best streak: 4 to 17 December');
      expect(find.text('Continue Al-Mulk'), findsOneWidget);
      sem.dispose();
    });

    testWidgets('a first week: no "missed" before the first listen, and no place to continue yet', (t) async {
      final sem = t.ensureSemantics();
      final w = await open(t, seed: false, session: false);
      await t.runAsync(() async => w.log.add(90, reciterId: 'ar.alafasy', surah: 67, at: DateTime(2026, 12, 24, 21)));
      await t.pump();
      expect(find.bySemanticsLabel('Wednesday'), findsOneWidget);
      expect(find.bySemanticsLabel('Thursday, counted'), findsOneWidget);
      expect(find.text('Choose a surah'), findsOneWidget);
      sem.dispose();
    });

    testWidgets('the goal: days met this month, and a new goal', (t) async {
      final w = await open(t);
      expect(find.text('20 minutes to go today'), findsOneWidget);
      expect(find.text('14'), findsWidgets);
      expect(find.text('in December so far'), findsOneWidget);
      await t.tap(find.text('Change goal'));
      await t.pumpAndSettle();
      await t.tap(find.text('30 min'));
      await t.pumpAndSettle();
      expect(w.settings.goalMinutes, 30);
      expect(find.text('30 minutes to go today'), findsOneWidget);
      expect(find.text('${w.log.goalDays(boardNow, 30)}'), findsWidgets);
    });

    testWidgets('all time, from the log', (t) async {
      final sem = t.ensureSemantics();
      final w = await open(t);
      await show(t, find.text('hours listened'));
      expect(find.text((w.log.totalSeconds / 3600).toStringAsFixed(1)), findsOneWidget);
      expect(find.text(w.log.totalAyahs.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')), findsOneWidget);
      expect(find.bySemanticsLabel('41 of 114 surahs heard in full'), findsOneWidget);
      expect(find.textContaining('A surah counts here'), findsNothing);
      sem.dispose();
    });

    testWidgets('before there is enough: short, honest lines', (t) async {
      await open(t, seed: false);
      await show(t, find.text('A surah counts here once you have heard each of its ayahs.'));
      await show(t, find.textContaining('reciters and surahs you listen to most'));
      await show(t, find.text('Listen for a few days to see when you listen.'));
      expect(find.text('0 days goal met · 0 min'), findsOneWidget);
    });

    testWidgets('most listened and when you listen', (t) async {
      await open(t);
      await show(t, find.text('Most listened'));
      expect(find.text('Mishary Alafasy'), findsOneWidget);
      expect(find.text('Al-Mulk'), findsOneWidget);
      await show(t, find.text('Most at night, 9 to 11 PM'));
      expect(find.textContaining('Next most: early morning, 5 to 7 AM.'), findsOneWidget);
    });

    testWidgets('a reciter no longer in the app is left out of the list', (t) async {
      final w = await open(t, seed: false);
      await t.runAsync(() async {
        w.log.add(3600, reciterId: 'gone.reciter', surah: 2, at: DateTime(2026, 12, 20, 9));
        w.log.add(60, reciterId: 'ar.husary', surah: 2, at: DateTime(2026, 12, 20, 10));
      });
      await t.pump();
      await show(t, find.text('Most listened'));
      expect(find.text(reciterById('ar.husary').name), findsOneWidget);
      expect(find.text(reciters.first.name), findsNothing, reason: 'not shown as the first reciter');
    });

    testWidgets('the calendar goes back to the first month with listening, and forward to this one', (t) async {
      await open(t);
      await show(t, find.text('December 2026'));
      IconButton arrow(String tip) => t.widget<IconButton>(find.ancestor(of: find.byTooltip(tip), matching: find.byType(IconButton)).first);
      expect(arrow('Next month').onPressed, isNull);
      await t.tap(find.byTooltip('Previous month'));
      await t.pump();
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.textContaining('days goal met · '), findsOneWidget);
      await t.tap(find.byTooltip('Previous month'));
      await t.pump();
      expect(find.text('October 2026'), findsOneWidget);
      expect(arrow('Previous month').onPressed, isNull, reason: 'nothing before October');
      await t.tap(find.byTooltip('Next month'));
      await t.pump();
      expect(find.text('November 2026'), findsOneWidget);
    });

    testWidgets('a day says what was heard', (t) async {
      final sem = t.ensureSemantics();
      await open(t);
      await show(t, find.text('December 2026'));
      expect(find.bySemanticsLabel('24 December: 28 minutes, 196 ayahs, goal met'), findsOneWidget);
      expect(find.bySemanticsLabel('25 December: no listening so far'), findsOneWidget);
      expect(find.bySemanticsLabel('26 December'), findsOneWidget);
      sem.dispose();
    });

    testWidgets('notifications off: "Turn on" asks, then opens the phone\'s settings', (t) async {
      await open(t, allowed: false);
      await show(t, find.text('Turn on'));
      expect(find.text('Notifications blocked'), findsOneWidget);
      await t.tap(find.text('Turn on'));
      await t.pump();
      await t.pump();
      expect(Reminders.instance.debugSettingsOpened, 1, reason: 'the phone said no: its settings open');
      expect(find.text('Notifications blocked'), findsOneWidget);
      // Back from the settings with them allowed.
      Reminders.instance.debugSetPermission(true);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.pump();
      expect(find.text('Notifications blocked'), findsNothing);
    });

    testWidgets('notifications off: allowed when asked, the reminders are planned again', (t) async {
      var planned = 0;
      Reminders.instance.requestReschedule = () => planned++;
      await open(t, allowed: false, grants: true);
      await show(t, find.text('Turn on'));
      await t.tap(find.text('Turn on'));
      await t.pump();
      await t.pump();
      expect(find.text('Notifications blocked'), findsNothing);
      expect(planned, 1);
      expect(Reminders.instance.debugSettingsOpened, 0);
    });

    testWidgets('no strip when no reminder is on', (t) async {
      final w = await open(t, allowed: false);
      w.settings.update((x) => x.reminders = {for (final k in x.reminders.keys) k: false});
      await t.pump();
      await show(t, find.text('Next reminder'));
      expect(find.text('Notifications blocked'), findsNothing);
      expect(find.text('No reminders are on'), findsOneWidget);
      expect(find.text('Turn one on above'), findsOneWidget);
    });

    testWidgets('the next reminder follows the switches', (t) async {
      await open(t, allowed: true);
      await show(t, find.text('Next reminder'));
      expect(find.text('Today at 8:00 PM'), findsOneWidget);
      expect(find.text('Before your streak breaks'), findsWidgets);
      final row = find.ancestor(of: find.text('Before your streak breaks').first, matching: find.byType(InkWell)).first;
      await t.tap(find.descendant(of: row, matching: find.byType(Switch)));
      await t.pump();
      expect(find.text('Today at 9:30 PM'), findsOneWidget);
      expect(find.text('Daily reminder'), findsNWidgets(2));
    });

    testWidgets('every control is labelled and at least 44 high', (t) async {
      final sem = t.ensureSemantics();
      await open(t, allowed: false);
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      for (final f in [find.text('Continue Al-Mulk'), find.text('Change goal'), find.byTooltip('Previous month'), find.text('Turn on'), find.bySemanticsLabel('Daily reminder time, 9:30 PM')]) {
        await show(t, f);
        final box = t.getRect(find.ancestor(of: f, matching: find.byWidgetPredicate((w) => w is InkWell || w is IconButton)).first);
        expect(box.height, greaterThanOrEqualTo(44), reason: '$f');
      }
      sem.dispose();
    });
  });
}
