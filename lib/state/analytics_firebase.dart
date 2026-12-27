import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_app_installations/firebase_app_installations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart';

import 'analytics.dart';

/// Firebase Analytics, Crashlytics and Performance, on Android. The manifest
/// keeps all three off until [collect] turns them on.
class FirebaseSink implements AnalyticsSink {
  FirebaseAnalytics get _analytics => FirebaseAnalytics.instance;

  @override
  Future<bool> connect() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      // Reads android/app/google-services.json, compiled into the app. A build
      // without that file has no statistics.
      await Firebase.initializeApp();
      return true;
    } catch (e) {
      debugPrint('No Firebase in this build: $e');
      return false;
    }
  }

  @override
  Future<void> collect(bool on) {
    Future<void> consent() => _analytics.setConsent(
          analyticsStorageConsentGranted: on,
          adStorageConsentGranted: false,
          adUserDataConsentGranted: false,
          adPersonalizationSignalsConsentGranted: false,
        );
    return _each([
      if (on) consent,
      () => _analytics.setAnalyticsCollectionEnabled(on),
      () => FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(on),
      () => FirebasePerformance.instance.setPerformanceCollectionEnabled(on),
      // Consent goes last: taken back while collecting is still on, Analytics
      // may send pings without a code.
      if (!on) consent,
      // Crashes from while it was off are not kept for later.
      if (!on) () => FirebaseCrashlytics.instance.deleteUnsentReports(),
    ]);
  }

  /// One that fails does not keep the others from being done.
  static Future<void> _each(List<Future<void> Function()> steps) async {
    for (final step in steps) {
      try {
        await step();
      } catch (e) {
        debugPrint('Statistics: $e');
      }
    }
  }

  void _quietly(Future<void> f) => unawaited(f.catchError((Object e) => debugPrint('Statistics: $e')));

  /// Firebase takes values up to 100 characters.
  static Object _fit(Object v) => v is String && v.length > 100 ? v.substring(0, 100) : v;

  @override
  void event(String name, Map<String, Object> params) =>
      _quietly(_analytics.logEvent(name: name, parameters: {for (final e in params.entries) e.key: _fit(e.value)}));

  @override
  void screen(String name) {
    _quietly(_analytics.logScreenView(screenName: name, screenClass: name));
    _quietly(FirebaseCrashlytics.instance.setCustomKey('screen', name));
  }

  @override
  void property(String name, String value) =>
      _quietly(_analytics.setUserProperty(name: name, value: value.length > 36 ? value.substring(0, 36) : value));

  @override
  void crash(Object error, StackTrace? stack, {required bool fatal}) =>
      _quietly(FirebaseCrashlytics.instance.recordError(error, stack, fatal: fatal));

  @override
  void Function(int?) request(String url, String method) {
    final m = FirebasePerformance.instance.newHttpMetric(url, method == 'POST' ? HttpMethod.Post : HttpMethod.Get);
    final started = m.start();
    return (status) {
      m.httpResponseCode = status;
      _quietly(started.then((_) => m.stop()));
    };
  }

  @override
  Future<String?> code() => _analytics.appInstanceId;

  /// The Analytics code and the installation ID, which crash reports and
  /// speed data go by. The second is deleted at Google, so it needs internet.
  @override
  Future<void> forget() => _each([() => _analytics.resetAnalyticsData(), () => FirebaseInstallations.instance.delete()]);
}
