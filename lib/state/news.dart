import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show Options, ResponseType;
import 'package:firebase_app_installations/firebase_app_installations.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api.dart';
import '../data/board.dart' show NoticeTarget;
import 'analytics.dart';
import 'reminders.dart';

/// One notification from the admin panel, as it arrives in the app.
typedef NewsMessage = ({String title, String body, String picture, String tag, Map<String, Object?> data});

/// How news gets here: Firebase Cloud Messaging on Android, a fake in tests.
abstract class NewsLine {
  /// False when this build has no Firebase config (a fork, a test, the web).
  Future<bool> connect();

  /// Whether the phone would show news now. Gets its channel ready too.
  Future<bool> allowed();

  /// Asks for the permission, as the reminders do.
  Future<bool> ask();

  /// Google's code for this install. Another one means that Google has
  /// forgotten what this phone followed.
  Future<String> id();
  Future<void> follow(String topic);
  Future<void> unfollow(String topic);

  /// The address of this phone, made when there is none.
  Future<String?> code();
  Future<void> dropCode();

  /// Arrived while the app is in front, where Android leaves it to the app.
  Stream<NewsMessage> get arrived;
  Future<void> show(NewsMessage m);

  /// What the tapped notification carries, while the app was running.
  Stream<Map<String, Object?>> get tapped;

  /// The same for the tap that started the app.
  Future<Map<String, Object?>?> startedBy();
}

/// "News from One Verse": the notifications the admin panel sends to everyone.
///
/// Google is told nothing about this phone until notifications are allowed and
/// the switch is on. It starts on outside Europe and off in Europe. Turned
/// off, the phone stops following and its address at Google is deleted.
class News extends ChangeNotifier {
  News({NewsLine? line, bool Function()? readsUrdu, Future<String?> Function()? timezone, DateTime Function()? now})
      : _line = line ?? FirebaseNews(),
        _readsUrdu = readsUrdu ?? (() => false),
        _timezone = timezone ?? _phoneTimezone,
        _now = now ?? DateTime.now;

  static News instance = News();

  /// Every phone follows [everyone] and one of the other two, because Google
  /// knows no "everyone but": admin/public/pages/notifications.js sends to them.
  static const everyone = 'news', english = 'news_en', urdu = 'news_ur';

  static const _choiceKey = 'news', _topicsKey = 'news_topics', _idKey = 'news_id', _atKey = 'news_at';

  /// Followed again after this long: it also renews the phone's address.
  static const _renew = Duration(days: 7);

  final NewsLine _line;
  final bool Function() _readsUrdu;
  final Future<String?> Function() _timezone;
  final DateTime Function() _now;
  late SharedPreferences _prefs;

  /// Opens what a tapped notification leads to. Set by the shell.
  void Function(NoticeTarget to)? onOpen;

  /// This build can receive news at all. Without it there is no switch.
  bool available = false;

  /// The switch.
  bool on = false;

  bool _listening = false;
  int _moves = 0;
  bool? _urduBefore;

  static Future<String?> _phoneTimezone() async {
    try {
      return (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      return null;
    }
  }

  /// Runs once the app is on screen. The result is what the tap that started
  /// the app leads to, null when it was started in another way.
  Future<NoticeTarget?> start() async {
    if (available) return null;
    try {
      _prefs = await SharedPreferences.getInstance();
      if (!await _line.connect()) return null;
      available = true;
      notifyListeners();
      Map<String, Object?>? tap;
      if (_topics != null) {
        _listen();
        tap = await _line.startedBy();
      }
      unawaited(check());
      return tap == null ? null : target(tap);
    } catch (e) {
      debugPrint('News: $e');
      return null;
    }
  }

  /// The switch was moved. False when the phone does not allow news: it stays
  /// off then.
  Future<bool> turn(bool v) async {
    final move = ++_moves;
    if (v && !(await _line.ask() && await _line.allowed())) return false;
    if (move != _moves) return true; // moved again while the phone asked
    on = v;
    notifyListeners();
    await _prefs.setBool(_choiceKey, v);
    // Off also ends an address that was only made for [code].
    if (!v && (_topics?.isEmpty ?? false)) await _save({everyone});
    unawaited(check());
    return true;
  }

  /// The translation may have changed, and with it the language of the news.
  void languageMayHaveChanged() {
    if (_urduBefore != null && _readsUrdu() != _urduBefore) unawaited(check());
  }

  /// The address of this phone, to try a notification on it from the admin
  /// page. Also works while news is off.
  Future<String?> code() async {
    if (!available) return null;
    if (_topics == null) await _save({});
    _listen();
    await _line.allowed();
    return _line.code();
  }

  // ------------------------------------------------------------------ targets

  /// What a notification opens. Google carries only text, so numbers come as
  /// text. Anything wrong or unknown just opens the app.
  static NoticeTarget target(Map<String, Object?> data) => NoticeTarget.fromMap({
        ...data,
        for (final k in ['surah', 'ayah']) k: int.tryParse('${data[k]}'),
      });

  static const _mark = 'news:';

  /// [data] as the payload of a notification the app itself shows.
  static String payload(Map<String, Object?> data) => '$_mark${jsonEncode(data)}';

  /// Null when [payload] belongs to a reminder.
  static NoticeTarget? targetOf(String payload) {
    if (!payload.startsWith(_mark)) return null;
    try {
      return target(jsonDecode(payload.substring(_mark.length)) as Map<String, Object?>);
    } catch (_) {
      return const NoticeTarget.none();
    }
  }

  // ---------------------------------------------------------------- following

  /// What Google may know this phone follows. Null: it knows nothing of the
  /// phone. Empty: only its address, from [code].
  Set<String>? get _topics => _prefs.getStringList(_topicsKey)?.toSet();

  /// [id] only when Google has confirmed all of it.
  Future<void> _save(Set<String>? topics, {String? id}) async {
    await (id == null ? _prefs.remove(_atKey) : _prefs.setInt(_atKey, _now().millisecondsSinceEpoch));
    if (id != null) await _prefs.setString(_idKey, id);
    await (topics == null ? _prefs.remove(_topicsKey) : _prefs.setStringList(_topicsKey, [...topics]..sort()));
  }

  bool _again = false;
  Future<void>? _work;

  /// Brings Google in line with the switch, the permission and the language.
  /// Runs when the app opens or comes to the front, and after a change. What
  /// does not work, without internet for example, is done the next time.
  Future<void> check() {
    _again = true;
    return _work ??= _bring();
  }

  Future<void> _bring() async {
    while (_again) {
      _again = false;
      try {
        if (available) await _follow();
      } catch (e) {
        debugPrint('News: $e');
      }
      await null; // [_work] is set before it is cleared
    }
    _work = null;
  }

  Future<void> _follow() async {
    final europe = Analytics.isEurope(await _timezone());
    final now = _prefs.getBool(_choiceKey) ?? !europe;
    if (now != on) {
      on = now;
      notifyListeners();
    }
    final ur = _urduBefore = _readsUrdu();
    final want = on && await _line.allowed() ? {everyone, ur ? urdu : english} : <String>{};
    final had = _topics;
    if (want.isEmpty) {
      if (had == null || had.isEmpty) return;
      await _save(had);
      for (final t in had) {
        await _line.unfollow(t);
      }
      await _line.dropCode();
      return _save(null);
    }

    final id = await _line.id(), before = _prefs.getString(_idKey), at = _prefs.getInt(_atKey);
    final age = at == null ? null : _now().difference(DateTime.fromMillisecondsSinceEpoch(at));
    _listen();
    if (setEquals(had, want) && id == before && age != null && !age.isNegative && age < _renew) return;
    // Written first: the app may be closed before Google answers.
    await _save({...?had, ...want});
    if (before != null && id != before) {
      // "Delete my data", or a new phone set up from a backup. The old address
      // no longer works; if it cannot be deleted, the renewal replaces it.
      await _line.dropCode().catchError((Object e) => debugPrint('News: $e'));
    }
    for (final t in {...?had}.difference(want)) {
      await _line.unfollow(t);
    }
    for (final t in want) {
      await _line.follow(t);
    }
    await _save(want, id: id);
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    _line.arrived.listen((m) => unawaited(_line.show(m).catchError((Object e) => debugPrint('News: $e'))));
    _line.tapped.listen((data) => onOpen?.call(target(data)));
  }
}

/// Firebase Cloud Messaging. The manifest keeps it from starting by itself.
class FirebaseNews implements NewsLine {
  /// Google answers in a second or two, and without internet not at all.
  static const _patience = Duration(seconds: 30);
  static const _largest = 1024 * 1024;

  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  @override
  Future<bool> connect() async {
    await Analytics.instance.ready; // it starts Firebase
    return Analytics.instance.available;
  }

  @override
  Future<bool> allowed() => Reminders.instance.newsAllowed();

  @override
  Future<bool> ask() => Reminders.instance.requestPermission();

  @override
  Future<String> id() => FirebaseInstallations.instance.getId().timeout(_patience);

  @override
  Future<void> follow(String topic) => _fcm.subscribeToTopic(topic).timeout(_patience);

  @override
  Future<void> unfollow(String topic) => _fcm.unsubscribeFromTopic(topic).timeout(_patience);

  // Google wants apps to move from this code to the installation ID, which is
  // off by default and ends these two. The panel's list of phones has the code.
  @override
  // ignore: deprecated_member_use
  Future<String?> code() => _fcm.getToken().timeout(_patience);

  @override
  // ignore: deprecated_member_use
  Future<void> dropCode() => _fcm.deleteToken().timeout(_patience);

  @override
  Stream<NewsMessage> get arrived => FirebaseMessaging.onMessage.where((m) => m.notification != null).map((m) {
        final n = m.notification!;
        return (title: n.title ?? '', body: n.body ?? '', picture: n.android?.imageUrl ?? '', tag: n.android?.tag ?? '', data: m.data);
      });

  @override
  Future<void> show(NewsMessage m) async {
    Uint8List? picture;
    if (m.picture.isNotEmpty) {
      try {
        final r = await Api.instance.dio.get<List<int>>(m.picture, options: Options(responseType: ResponseType.bytes)).timeout(const Duration(seconds: 10));
        final bytes = r.data;
        if (bytes != null && bytes.length <= _largest) picture = Uint8List.fromList(bytes);
      } catch (e) {
        debugPrint('News without its picture: $e');
      }
    }
    await Reminders.instance.showNews(m.title, m.body, tag: m.tag, payload: News.payload(m.data), picture: picture);
  }

  @override
  Stream<Map<String, Object?>> get tapped => FirebaseMessaging.onMessageOpenedApp.map((m) => m.data);

  @override
  Future<Map<String, Object?>?> startedBy() async => (await _fcm.getInitialMessage())?.data;
}
