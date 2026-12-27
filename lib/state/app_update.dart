import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/board.dart' show olderThan;
import 'analytics.dart';
import 'notice_board.dart';

enum UpdateState {
  /// No newer version, or this copy is not from Google Play.
  none,
  available,
  downloading,

  /// Downloaded: Play installs it when the app is restarted.
  ready,
  failed,
}

/// The reminder that Google Play has a newer version of the app.
///
/// Shown once a day, on the first opening of that day, until the app is
/// updated. Google Play is asked, nothing of ours: it knows which version this
/// phone can have, asks the person in its own window, and downloads. The
/// Android half is PlayUpdates.kt.
///
/// Versions the admin panel calls too old also get Play's full-screen update,
/// over the card. Whoever refuses it finds the card under it.
class AppUpdate extends ChangeNotifier {
  /// [playing]: whether a recitation plays now. Without it the full screen
  /// never opens, because it could interrupt one.
  AppUpdate({
    DateTime Function()? now,
    Future<bool> Function()? openStore,
    bool Function()? playing,
    Future<String> Function()? version,
    Future<String> Function()? importantBelow,
  })  : _now = now ?? DateTime.now,
        _openStore = openStore ?? _playPage,
        _playing = playing ?? (() => true),
        _version = version ?? _installed,
        _importantBelow = importantBelow ?? _fromPanel {
    _play.setMethodCallHandler(_onProgress);
  }

  static AppUpdate instance = AppUpdate();

  static const _play = MethodChannel('oneverse/update');
  static const _seenKey = 'update_seen_day', _laterKey = 'update_later_day', _fullKey = 'update_full_screen';

  final DateTime Function() _now;
  final Future<bool> Function() _openStore;
  final bool Function() _playing;
  final Future<String> Function() _version, _importantBelow;

  UpdateState state = UpdateState.none;

  /// Whether Home has the card on it now.
  bool visible = false;

  /// How much is downloaded, 0 to 1. Null until Play says.
  double? progress;

  /// Play has it, but only its own page can install it.
  bool _onlyInStore = false;

  /// Play's window is open.
  bool _asking = false;

  /// The full screen was opened: once is enough until the app starts again.
  bool _fullOpened = false;

  /// When Play last answered. Just after that its state is still the old one,
  /// and closing its window brings the app to the front, which checks again.
  DateTime? _answered;

  static Future<bool> _playPage() => launchUrl(
        Uri.parse('https://play.google.com/store/apps/details?id=com.nasihun.oneverse'),
        mode: LaunchMode.externalApplication,
      );

  static Future<String> _installed() async => (await PackageInfo.fromPlatform()).version;

  /// The notice board looks for news at the same time. It waits a few seconds
  /// at most, then the last answer counts.
  static Future<String> _fromPanel() async {
    await NoticeBoard.instance.check();
    return NoticeBoard.instance.importantBelow;
  }

  String get _today {
    final d = _now();
    return '${d.year}-${d.month}-${d.day}';
  }

  void _show(UpdateState s, {required bool visible}) {
    if (s == state && visible == this.visible) return;
    state = s;
    this.visible = visible;
    if (s != UpdateState.downloading) progress = null;
    notifyListeners();
  }

  /// Asks Google Play. Runs when the app opens and when it comes to the front.
  Future<void> check() async {
    if (_asking) return;
    final String? found;
    final SharedPreferences prefs;
    try {
      found = await _play.invokeMethod<String>('check');
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return; // no Google Play here, or it has no answer now
    }
    if (_asking || _justAnswered) return;
    final day = _today;
    // Play gives the same answer for both kinds while one is under way: only
    // the app knows that it was the full screen, also after a restart.
    final half = prefs.getBool(_fullKey) ?? false;
    if (half && found != 'downloading' && found != 'ready') unawaited(prefs.remove(_fullKey));
    switch (found) {
      case 'available' || 'store':
        _onlyInStore = found == 'store';
        _show(UpdateState.available, visible: visible || prefs.getString(_seenKey) != day);
        // Much can happen while this waits: look again after it.
        if (await _isImportant() && !_fullOpened && state == UpdateState.available && !_justAnswered) await _openFull(prefs);
      case 'downloading':
        _show(UpdateState.downloading, visible: true);
        if (half) await _openFull(prefs);
      case 'ready':
        _show(UpdateState.ready, visible: prefs.getString(_laterKey) != day);
        if (half) await _openFull(prefs);
      default:
        _show(UpdateState.none, visible: false);
    }
  }

  bool get _justAnswered {
    final at = _answered;
    return at != null && _now().difference(at).abs() < const Duration(seconds: 5);
  }

  Future<bool> _isImportant() async {
    try {
      return olderThan(await _version(), await _importantBelow());
    } catch (_) {
      return false;
    }
  }

  /// Play's full-screen update, or the rest of one that was left half way. Not
  /// for someone who listens, or who has left the app meanwhile: the next
  /// time the app comes to the front will do.
  Future<void> _openFull(SharedPreferences prefs) async {
    final life = WidgetsBinding.instance.lifecycleState;
    if (_asking || _playing() || (life != null && life != AppLifecycleState.resumed)) return;
    _asking = _fullOpened = true;
    String? answer;
    try {
      await prefs.setBool(_fullKey, true); // before: Play closes the app to install
      answer = await _play.invokeMethod<String>('important');
    } catch (e) {
      debugPrint('Update: $e'); // most often: Play does not allow this kind now
    }
    _asking = false;
    _answered = _now();
    if (answer == 'accepted') return; // Play installs it and opens the app again
    await prefs.remove(_fullKey);
    // Half way and then refused: it can start again from the card.
    if (answer == 'declined' && state != UpdateState.available) _show(UpdateState.available, visible: true);
  }

  /// The card is in front of the person: that was today's reminder.
  Future<void> seen() async {
    if (state != UpdateState.available || !visible) return;
    final prefs = await SharedPreferences.getInstance();
    final day = _today;
    if (prefs.getString(_seenKey) == day) return;
    await prefs.setString(_seenKey, day);
    _count('shown');
  }

  /// "Tomorrow" and "Later".
  Future<void> later() async {
    final wasReady = state == UpdateState.ready;
    _show(state, visible: false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_seenKey, _today);
    if (wasReady) await prefs.setString(_laterKey, _today);
    _count('later');
  }

  Future<void> update() async {
    if (_asking) return;
    if (_onlyInStore || state == UpdateState.failed) return openStore();
    _count('update');
    _asking = true;
    String? answer;
    try {
      await (await SharedPreferences.getInstance()).remove(_fullKey); // this is the other kind
      answer = await _play.invokeMethod<String>('start');
    } catch (e) {
      debugPrint('Update: $e');
    }
    _asking = false;
    _answered = _now();
    switch (answer) {
      case 'accepted':
        // Play may have told of the download already.
        if (state == UpdateState.available) _show(UpdateState.downloading, visible: true);
      case 'declined':
        await later();
      default:
        _fail();
    }
  }

  /// Closes the app, installs, and opens it again.
  Future<void> install() async {
    _count('restart');
    try {
      await _play.invokeMethod<void>('install');
    } catch (e) {
      debugPrint('Update: $e');
      _answered = _now();
      _fail();
    }
  }

  Future<void> openStore() async {
    _count('store');
    await _openStore().catchError((_) => false);
  }

  void _fail() {
    _count('failed');
    _show(UpdateState.failed, visible: true);
  }

  Future<void> _onProgress(MethodCall call) async {
    if (call.method != 'progress') return;
    final a = call.arguments as Map;
    switch (a['state']) {
      case 'downloading':
        final total = a['total'] as int;
        final p = total > 0 ? ((a['done'] as int) / total).clamp(0.0, 1.0) : null;
        final moved = p != progress;
        progress = p;
        if (state == UpdateState.downloading && visible) {
          if (moved) notifyListeners();
        } else {
          _show(UpdateState.downloading, visible: true);
        }
      case 'ready':
        if (state != UpdateState.ready) _count('downloaded');
        _show(UpdateState.ready, visible: true);
      case 'cancelled': // in Play's own notification
        _answered = _now();
        _show(UpdateState.available, visible: false);
        await later();
      case 'failed':
        _answered = _now();
        _fail();
    }
  }

  void _count(String step) => Analytics.instance.event('app_update_card', {'step': step});
}
