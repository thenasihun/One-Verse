import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'analytics.dart';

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
class AppUpdate extends ChangeNotifier {
  AppUpdate({DateTime Function()? now, Future<bool> Function()? openStore})
      : _now = now ?? DateTime.now,
        _openStore = openStore ?? _playPage {
    _play.setMethodCallHandler(_onProgress);
  }

  static AppUpdate instance = AppUpdate();

  static const _play = MethodChannel('oneverse/update');
  static const _seenKey = 'update_seen_day', _laterKey = 'update_later_day';

  final DateTime Function() _now;
  final Future<bool> Function() _openStore;

  UpdateState state = UpdateState.none;

  /// Whether Home has the card on it now.
  bool visible = false;

  /// How much is downloaded, 0 to 1. Null until Play says.
  double? progress;

  /// Play has it, but only its own page can install it.
  bool _onlyInStore = false;

  /// Play's window is open.
  bool _asking = false;

  /// When Play last answered. Just after that its state is still the old one,
  /// and closing its window brings the app to the front, which checks again.
  DateTime? _answered;

  static Future<bool> _playPage() => launchUrl(
        Uri.parse('https://play.google.com/store/apps/details?id=com.nasihun.oneverse'),
        mode: LaunchMode.externalApplication,
      );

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
    final at = _answered;
    if (_asking || (at != null && _now().difference(at).abs() < const Duration(seconds: 5))) return;
    final day = _today;
    switch (found) {
      case 'available' || 'store':
        _onlyInStore = found == 'store';
        _show(UpdateState.available, visible: visible || prefs.getString(_seenKey) != day);
      case 'downloading':
        _show(UpdateState.downloading, visible: true);
      case 'ready':
        _show(UpdateState.ready, visible: prefs.getString(_laterKey) != day);
      default:
        _show(UpdateState.none, visible: false);
    }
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
