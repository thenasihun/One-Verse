// "Delete my data": what is sent to us, when that counts as asked, and when it
// goes by email instead. The server is played by a fake here;
// tool/rules_test/lists.mjs sends the same request to the real rules.

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/data/deletion.dart';
import 'package:oneverse/state/analytics.dart';
import 'package:oneverse/ui/stats_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _a = '0123456789abcdef0123456789abcdef', _b = 'ffffffffffffffffffffffffffffffff', _c = '00000000000000000000000000000001';

/// Answers each request with the next status; null is no answer at all.
class _Server implements HttpClientAdapter {
  final statuses = <int?>[];
  final sent = <(RequestOptions, Object?)>[];
  Iterable<String> get codes => sent.map((s) => '${(((s.$2 as Map)['writes'] as List).single as Map)['update']['name']}'.split('/').last);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    sent.add((options, jsonDecode(utf8.decode([await for (final part in body!) ...part]))));
    final s = statuses.removeAt(0);
    if (s == null) throw const SocketException('No route to host');
    return ResponseBody.fromString('{}', s, headers: {
      'content-type': ['application/json; charset=UTF-8'],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _Sink implements AnalyticsSink {
  bool collecting = false;
  @override
  Future<bool> connect() async => true;
  @override
  Future<void> collect(bool on) async => collecting = on;
  @override
  void event(String name, Map<String, Object> params) {}
  @override
  void screen(String name) {}
  @override
  void property(String name, String value) {}
  @override
  void crash(Object error, StackTrace? stack, {required bool fatal}) {}
  @override
  void Function(int?) request(String url, String method) => (_) {};
  @override
  Future<String?> code() async => collecting ? _a : null;
  @override
  Future<void> forget() async {}
}

void main() {
  late _Server server;
  final real = Api.instance.dio.httpClientAdapter;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Api.instance.dio.httpClientAdapter = server = _Server();
  });
  tearDown(() => Api.instance.dio.httpClientAdapter = real);

  test('a code is 32 small hex letters', () {
    expect([_a, _b, _c].every(Deletion.isCode), isTrue);
    for (final s in ['', 'abc123', _a.substring(1), '${_a}0', _a.toUpperCase(), _a.replaceFirst('0', 'g'), '$_a\n', ' $_a', '${_a.substring(1)}/']) {
      expect(Deletion.isCode(s), isFalse, reason: jsonEncode(s));
    }
  });

  test('the request has the code and nothing else', () async {
    server.statuses.add(200);
    expect(await Deletion.ask([_a]), isEmpty);
    final (o, body) = server.sent.single;
    expect('${o.method} ${o.uri}', 'POST https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents:commit');
    expect(o.uri.toString(), isNot(contains(_a)), reason: 'addresses end up in logs');
    expect(o.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
    expect(body, {
      'writes': [
        {
          'update': {'name': 'projects/nasihun-one-verse/databases/(default)/documents/deletions/$_a', 'fields': <String, Object?>{}},
          'currentDocument': {'exists': false},
          'updateTransforms': [
            {'fieldPath': 'at', 'setToServerValue': 'REQUEST_TIME'},
          ],
        },
      ],
    });
  });

  test('each code is a request of its own, and one that is there already counts', () async {
    server.statuses.addAll([200, 409, 200]);
    expect(await Deletion.ask([_a, _b, _c]), isEmpty);
    expect(server.codes, [_a, _b, _c]);
  });

  test('what was asked for once is not sent again, also after a restart and offline', () async {
    server.statuses.addAll([200, 200]);
    expect(await Deletion.ask([_a]), isEmpty);
    expect(await Deletion.ask([_a]), isEmpty);
    expect(await Deletion.ask([_a, _b]), isEmpty);
    expect(server.codes, [_a, _b]);
  });

  test('a refusal is not taken for a yes', () async {
    for (final status in [400, 403, 404, 429, 500, 503]) {
      server.statuses.addAll([status, 200]);
      expect(await Deletion.ask([_a, _b]), [_a], reason: '$status');
      SharedPreferences.setMockInitialValues({});
    }
    // And it is tried again the next time.
    server.statuses.addAll([403, 200]);
    expect(await Deletion.ask([_a]), [_a]);
    expect(await Deletion.ask([_a]), isEmpty);
  });

  test('no answer: the others are not tried, and all go the other way', () async {
    server.statuses.addAll([200, null]);
    expect(await Deletion.ask([_a, _b, _c]), [_b, _c]);
    expect(server.codes, [_a, _b]);
  });

  test('a code of another kind goes the other way, unsent', () async {
    server.statuses.add(200);
    expect(await Deletion.ask(['ABC-123', _a]), ['ABC-123']);
    expect(server.codes, [_a]);
  });

  group('in Settings', () {
    const links = MethodChannel('plugins.flutter.io/url_launcher');
    final opened = <Uri>[];
    String? copied;
    var hasEmail = true;

    Future<void> open(WidgetTester t, {StatsChoice choice = StatsChoice.told}) async {
      SharedPreferences.setMockInitialValues({'stats_choice': choice.name});
      opened.clear();
      copied = null;
      hasEmail = true;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(links, (call) async {
        if (call.method == 'launch') opened.add(Uri.parse((call.arguments as Map)['url'] as String));
        return hasEmail;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(links, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final before = Analytics.instance;
      addTearDown(() => Analytics.instance = before);
      Analytics.instance = Analytics(sink: _Sink(), timezone: () async => 'Asia/Karachi');
      await Analytics.instance.start();
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.build(Brightness.dark),
        home: Scaffold(body: Builder(builder: (ctx) => TextButton(onPressed: () => showStatsSheet(ctx), child: const Text('open')))),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete my data'));
      await t.pumpAndSettle();
    }

    testWidgets('the request reaches us', (t) async {
      server.statuses.add(200);
      await open(t);
      expect(find.textContaining('the random code of this install, and nothing else'), findsOneWidget);
      expect(server.sent, isEmpty, reason: 'not before the yes');
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      expect(find.text('We have your request'), findsOneWidget);
      expect(find.textContaining('We ask Google to delete the data within 7 days.'), findsOneWidget);
      expect(server.codes, [_a]);
      expect(opened, isEmpty, reason: 'no email');
      expect(Analytics.instance.on, isFalse);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Delete my data'), findsOneWidget);
    });

    testWidgets('Cancel does nothing', (t) async {
      await open(t);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(server.sent, isEmpty);
      expect(Analytics.instance.on, isTrue);
    });

    testWidgets('it does not: the email opens with the code, after saying so', (t) async {
      server.statuses.add(null);
      await open(t);
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      expect(find.textContaining('your request could not be sent from here'), findsOneWidget);
      expect(find.text('We have your request'), findsNothing);
      expect(opened, isEmpty, reason: 'first it says why');
      await t.tap(find.text('Open email'));
      await t.pumpAndSettle();
      expect(opened.single.scheme, 'mailto');
      expect(opened.single.queryParameters['body'], endsWith('Code: $_a'));
    });

    testWidgets('and without an email app the code is copied', (t) async {
      server.statuses.add(403);
      await open(t);
      hasEmail = false;
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      await t.tap(find.text('Open email'));
      await t.pumpAndSettle();
      expect(find.textContaining('Your code is copied'), findsOneWidget);
      expect(copied, _a);
    });

    testWidgets('nothing was ever sent: no request, no email', (t) async {
      await open(t, choice: StatsChoice.off);
      await t.tap(find.text('Delete'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Statistics are off. Nothing had been sent from this phone.'), findsOneWidget);
      expect(server.sent, isEmpty);
      expect(opened, isEmpty);
      await t.pumpAndSettle();
    });
  });
}
