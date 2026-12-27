import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'settings.dart';

/// A special day from the Hijri calendar, with the surah suggested for it.
class SpecialDay {
  final DateTime date;
  final String title, body;
  final int surah;
  const SpecialDay(this.date, this.title, this.body, this.surah);
}

/// Special days in the next [days] days (Umm al-Qura calendar).
List<SpecialDay> upcomingSpecialDays(DateTime from, {int days = 400}) {
  final out = <SpecialDay>[];
  for (var i = 0; i < days; i++) {
    final d = DateTime(from.year, from.month, from.day + i);
    final h = HijriCalendar.fromDate(d);
    final m = h.hMonth, day = h.hDay;
    if (m == 9 && day == 1) out.add(SpecialDay(d, 'Ramadan Mubarak', 'A new month with the Quran. Begin with Al-Baqarah.', 2));
    // The odd nights (21st, 23rd…) begin on the evening of the day before.
    if (m == 9 && day >= 20 && day <= 28 && day.isEven) {
      out.add(SpecialDay(d, 'One of the last ten nights', 'Laylat al-Qadr may be tonight. Listen to Surah Al-Qadr.', 97));
    }
    if (m == 10 && day == 1) out.add(SpecialDay(d, 'Eid Mubarak', 'Begin Eid with Surah Al-A\'la.', 87));
    if (m == 12 && day == 9) out.add(SpecialDay(d, 'The Day of Arafah', 'The best day for dua. Listen to Surah Al-Fatihah and Al-Hajj.', 22));
    if (m == 12 && day == 10) out.add(SpecialDay(d, 'Eid al-Adha Mubarak', 'Surah Al-Kawthar for the day of sacrifice.', 108));
    if (m == 1 && day == 10) out.add(SpecialDay(d, 'Day of Ashura', 'Remember the story of Musa. Listen to Surah Taha.', 20));
  }
  return out;
}

/// The special day for [d], if any.
SpecialDay? specialDayOn(DateTime d) {
  final l = upcomingSpecialDays(d, days: 1);
  return l.isEmpty ? null : l.first;
}

/// A reminder the phone is to show: when, and which one ([what] is its name
/// on the Progress screen, or the special day's or the playlist's).
typedef PlannedReminder = ({DateTime when, String what});

/// The special days from a day on, worked out once a day.
(String, List<SpecialDay>)? _specialMemo;

/// The first reminder after [now], by the same rules as
/// [Reminders.reschedule] plans them. Keep the two in step. Null when none
/// is on.
PlannedReminder? nextReminder(Settings s, {required DateTime now, required bool todayCounts, required int streak}) {
  final out = <PlannedReminder>[];
  DateTime at(int hour, int minute, {int? weekday}) {
    var t = DateTime(now.year, now.month, now.day, hour, minute);
    while (t.isBefore(now) || (weekday != null && t.weekday != weekday)) {
      t = DateTime(t.year, t.month, t.day + 1, hour, minute);
    }
    return t;
  }

  final r = s.reminders;
  if (r['daily'] == true) out.add((when: at(s.dailyTime.hour, s.dailyTime.minute), what: 'Daily reminder'));
  if (r['streak'] == true && streak > 0) {
    if (!todayCounts && now.hour < 20) {
      out.add((when: at(20, 0), what: 'Before your streak breaks'));
    } else if (todayCounts) {
      out.add((when: DateTime(now.year, now.month, now.day + 1, 20), what: 'Before your streak breaks'));
    }
  }
  if (r['kahf'] == true) out.add((when: at(7, 15, weekday: DateTime.friday), what: 'Al-Kahf on Friday'));
  if (r['mulk'] == true) out.add((when: at(22, 30), what: 'Al-Mulk before sleep'));
  for (final p in s.playlists) {
    if (!p.remind || p.items.isEmpty) continue;
    final h = p.remindAt ~/ 60, m = p.remindAt % 60;
    for (final int? d in p.daily ? const [null] : p.days.toList()) {
      out.add((when: at(h, m, weekday: d), what: p.name));
    }
  }
  if (r['special'] == true) {
    final day = '${now.year}-${now.month}-${now.day}';
    final memo = _specialMemo?.$1 == day ? _specialMemo!.$2 : (_specialMemo = (day, upcomingSpecialDays(now).take(20).toList())).$2;
    for (final d in memo) {
      final when = DateTime(d.date.year, d.date.month, d.date.day, d.surah == 97 ? 21 : 6, 30);
      if (when.isAfter(now)) {
        out.add((when: when, what: d.title));
        break;
      }
    }
  }
  out.sort((a, b) => a.when.compareTo(b.when));
  return out.firstOrNull;
}

/// Opt-in reminders. Wording is gentle by design: no countdowns. The streak
/// reminder comes only when there is a streak and today has not counted yet.
class Reminders {
  Reminders._();
  static final Reminders instance = Reminders._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  void Function(String payload)? onOpen;

  /// Re-plans every reminder now (set by the shell, which has what it needs).
  void Function()? requestReschedule;

  final Completer<void> _init = Completer<void>();

  /// Done when the plugin is set up (or could not be).
  Future<void> get initialized => _init.future;

  Future<void> init() async {
    if (kIsWeb) {
      if (!_init.isCompleted) _init.complete();
      return;
    }
    try {
      tzdata.initializeTimeZones();
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_ov_notification'),
          iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        ),
        onDidReceiveNotificationResponse: (r) {
          if (r.payload != null) onOpen?.call(r.payload!);
        },
      );
      _ready = true;
      // A plan asked for before the plugin was ready (at launch) runs now.
      requestReschedule?.call();
    } catch (e) {
      debugPrint('Reminders unavailable: $e');
    }
    if (!_init.isCompleted) _init.complete();
  }

  /// What the notification that opened the app carries. Waits for init, so a
  /// cold start from a notification still opens its surah.
  Future<String?> launchPayload() async {
    await initialized.timeout(const Duration(seconds: 5), onTimeout: () {});
    if (!_ready) return null;
    final d = await _plugin.getNotificationAppLaunchDetails();
    return d?.didNotificationLaunchApp == true ? d!.notificationResponse?.payload : null;
  }

  Future<bool> requestPermission() async {
    if (_debugAllowed != null) return _debugAllowed = _debugAllowed! || _debugGrants;
    if (!_ready) return false;
    final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final i = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return (await a?.requestNotificationsPermission()) ?? (await i?.requestPermissions(alert: true, sound: true)) ?? true;
  }

  /// Whether the phone lets One Verse show notifications. Null where that
  /// cannot be known (the web, or the plugin did not start).
  Future<bool?> notificationsAllowed() async {
    if (_debugAllowed != null) return _debugAllowed;
    await initialized;
    if (!_ready) return null;
    if (_android case final a?) return a.areNotificationsEnabled();
    if (_plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>() case final i?) {
      return (await i.checkPermissions())?.isEnabled;
    }
    return null;
  }

  /// "Turn on": asks for the permission; where the phone no longer asks (it
  /// was refused before), opens One Verse's notification settings. True when
  /// notifications are allowed now; after the settings, the caller checks
  /// again when the app comes back.
  Future<bool> allowNotifications() async {
    if (await requestPermission()) return true;
    if (_debugAllowed != null) {
      debugSettingsOpened++;
      return false;
    }
    if (!_ready) return false;
    final i = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    await (_android?.openAppNotificationSettings() ?? i?.openAppNotificationSettings());
    return false;
  }

  bool? _debugAllowed;
  bool _debugGrants = false;

  /// How often [allowNotifications] opened the phone's settings, in tests.
  @visibleForTesting
  int debugSettingsOpened = 0;

  /// Tests: the phone [allowed] notifications or not (null: back to the
  /// plugin), and whether it says yes when asked.
  @visibleForTesting
  void debugSetPermission(bool? allowed, {bool grants = false}) {
    _debugAllowed = allowed;
    _debugGrants = grants;
    debugSettingsOpened = 0;
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails('ov_reminders', 'Reminders',
        channelDescription: 'Daily listening, Friday Al-Kahf, Al-Mulk at night and special days',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        color: Color(0xFFE2BE4F)),
    iOS: DarwinNotificationDetails(),
  );

  /// A channel of its own, so it can be turned off in the phone's settings
  /// without losing the reminders. Its id is also in AndroidManifest.xml and
  /// in the admin panel.
  static const _newsChannel = AndroidNotificationChannel('ov_news', 'News from One Verse', description: 'What is new in the app, now and then');

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Whether the phone would show news. Android draws most news by itself and
  /// needs the channel to be there first, so this also makes it.
  Future<bool> newsAllowed() async {
    await initialized;
    if (!_ready || await _android?.areNotificationsEnabled() != true) return false;
    await _android?.createNotificationChannel(_newsChannel);
    final channels = await _android?.getNotificationChannels() ?? const <AndroidNotificationChannel>[];
    return !channels.any((c) => c.id == _newsChannel.id && c.importance == Importance.none);
  }

  /// News that arrived while the app is in front, looking as Android draws it
  /// otherwise. The same [tag] replaces what is there.
  Future<void> showNews(String title, String body, {required String tag, required String payload, Uint8List? picture}) async {
    if (!_ready) return;
    await _plugin.show(
      id: _newsId,
      title: title,
      body: body,
      payload: payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(_newsChannel.id, _newsChannel.name,
            channelDescription: _newsChannel.description,
            tag: tag,
            styleInformation: picture == null
                ? BigTextStyleInformation(body)
                : BigPictureStyleInformation(ByteArrayAndroidBitmap(picture), largeIcon: ByteArrayAndroidBitmap(picture), hideExpandedLargeIcon: true, summaryText: body),
            color: const Color(0xFFE2BE4F)),
      ),
    );
  }

  static const _downloadId = 900, _newsId = 901;

  /// Progress of the complete Quran download in the notification shade
  /// (Android). [current] is the surah downloading, or null when it stopped.
  Future<void> showDownloadProgress(int done, String? current, [int total = 114]) async {
    if (!_ready) return;
    if (current == null) {
      await _plugin.cancel(id: _downloadId);
      if (done >= total) {
        await _plugin.show(id: _downloadId, title: 'The complete Quran is saved', body: 'All $total surahs now play without internet.',
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails('ov_downloads', 'Downloads',
                  channelDescription: 'Progress of the complete Quran download', importance: Importance.low, color: Color(0xFFE2BE4F)),
              iOS: DarwinNotificationDetails(),
            ));
      }
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) return;
    await _plugin.show(
      id: _downloadId,
      title: 'Downloading the Quran · $done of $total',
      body: current,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails('ov_downloads', 'Downloads',
            channelDescription: 'Progress of the complete Quran download',
            importance: Importance.low,
            priority: Priority.low,
            showProgress: true,
            maxProgress: total,
            progress: done,
            onlyAlertOnce: true,
            ongoing: true,
            silent: true,
            color: const Color(0xFFE2BE4F)),
      ),
    );
  }

  tz.TZDateTime _next(int hour, int minute, {int? weekday, DateTime? day}) {
    final now = tz.TZDateTime.now(tz.local);
    var t = day != null
        ? tz.TZDateTime(tz.local, day.year, day.month, day.day, hour, minute)
        : tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (day != null) return t;
    while (t.isBefore(now) || (weekday != null && t.weekday != weekday)) {
      t = t.add(const Duration(days: 1));
    }
    return t;
  }

  Future<void> _at(int id, tz.TZDateTime when, String title, String body, String payload, {DateTimeComponents? repeat}) =>
      _plugin.zonedSchedule(
        id: id,
        scheduledDate: when,
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: title,
        body: body,
        payload: payload,
        matchDateTimeComponents: repeat,
      );

  /// Re-plans every reminder. Called on launch and after listening.
  Future<void> reschedule(Settings s,
      {required String continueLabel, required String continuePayload, required bool todayCounts, required int streak}) async {
    if (!_ready) return;
    await _plugin.cancelAllPendingNotifications();
    final r = s.reminders;
    if (r['daily'] == true) {
      await _at(1, _next(s.dailyTime.hour, s.dailyTime.minute), 'Time for the Quran', continueLabel, continuePayload,
          repeat: DateTimeComponents.time);
    }
    if (r['streak'] == true && streak > 0) {
      // Today still open: this evening. Today counted already: tomorrow
      // evening, re-planned whenever the app listens or opens again.
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      if (!todayCounts && now.hour < 20) {
        await _at(2, _next(20, 0), 'Keep your $streak-day streak', 'A few minutes before the day ends keeps it going. $continueLabel', continuePayload);
      } else if (todayCounts) {
        await _at(2, _next(20, 0, day: tomorrow), 'Keep your $streak-day streak', 'A few minutes before the day ends keeps it going. $continueLabel',
            continuePayload);
      }
    }
    if (r['kahf'] == true) {
      await _at(3, _next(7, 15, weekday: DateTime.friday), 'Jumu\'ah Mubarak', 'It is Friday. Listen to Surah Al-Kahf.', '18:1',
          repeat: DateTimeComponents.dayOfWeekAndTime);
    }
    if (r['mulk'] == true) {
      await _at(4, _next(22, 30), 'Before you sleep', 'Surah Al-Mulk, recited every night.', '67:1', repeat: DateTimeComponents.time);
    }
    // Playlist reminders: one a day, or one for each chosen weekday.
    for (final (i, p) in s.playlists.indexed) {
      if (!p.remind || p.items.isEmpty) continue;
      final h = p.remindAt ~/ 60, m = p.remindAt % 60;
      final body = '${p.items.length == 1 ? '1 recitation' : '${p.items.length} recitations'} in your list. Tap to listen.';
      if (p.daily) {
        await _at(300 + i * 8, _next(h, m), p.name, body, 'playlist:${p.id}', repeat: DateTimeComponents.time);
      } else {
        for (final d in p.days) {
          await _at(300 + i * 8 + d, _next(h, m, weekday: d), p.name, body, 'playlist:${p.id}', repeat: DateTimeComponents.dayOfWeekAndTime);
        }
      }
    }
    if (r['special'] == true) {
      var id = 100;
      for (final d in upcomingSpecialDays(DateTime.now()).take(20)) {
        final when = _next(d.surah == 97 ? 21 : 6, 30, day: d.date);
        if (when.isAfter(tz.TZDateTime.now(tz.local))) await _at(id++, when, d.title, d.body, '${d.surah}:1');
      }
    }
  }
}
