// The moving backgrounds: the list from the admin panel, and the download and
// care of a video. The server is played by a fake here.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/data/backgrounds.dart';
import 'package:oneverse/data/cache_store.dart';
import 'package:oneverse/data/cache_store_memory.dart';

const _link = 'https://github.com/x/releases/download/v/dunes.mp4';

/// A video as the panel writes it, with some fields changed.
Map<String, Object?> _item([Map<String, Object?> change = const {}]) =>
    {'id': 'dunes', 'name': 'Dunes at dusk', 'url': _link, 'seconds': 14, 'bytes': 4000, 'on': true, 'thumb': Uint8List.fromList([1, 2, 3]), ...change};

/// A value as Firestore's REST API writes it.
Object? _fs(Object? v) => switch (v) {
      String() => {'stringValue': v},
      bool() => {'booleanValue': v},
      int() => {'integerValue': '$v'},
      double() => {'doubleValue': v},
      Uint8List() => {'bytesValue': base64Encode(v)},
      List() => {
          'arrayValue': {if (v.isNotEmpty) 'values': [for (final x in v) _fs(x)]},
        },
      Map() => {
          'mapValue': {'fields': {for (final e in v.entries) '${e.key}': _fs(e.value)}},
        },
      _ => {'nullValue': null},
    };

Map<String, Object?> _document(Object? items) => {
      'name': 'projects/nasihun-one-verse/databases/(default)/documents/board/videos',
      'fields': {'items': _fs(items)},
    };

List<String> _ids(Object? items) => [for (final v in BackgroundVideo.listFrom(_document(items))) v.id];

/// [n] bytes that begin like an MP4.
Uint8List _mp4(int n) => Uint8List(n)..setRange(4, 8, 'ftyp'.codeUnits);

/// Answers by address, and notes what was asked.
class _Server implements HttpClientAdapter {
  final answers = <String, FutureOr<ResponseBody> Function(RequestOptions o)>{};
  final asked = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    asked.add('${o.uri}');
    expect(o.followRedirects, isFalse, reason: 'each step is looked at first');
    final a = answers['${o.uri}'];
    if (a == null) throw const SocketException('Failed host lookup');
    return a(o);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _file(Uint8List b, {bool length = true}) =>
    ResponseBody(Stream.fromIterable([for (var i = 0; i < b.length; i += 1000) b.sublist(i, (i + 1000).clamp(0, b.length))]), 200,
        headers: {if (length) 'content-length': ['${b.length}']});
ResponseBody _sentTo(String to, [int status = 302]) => ResponseBody.fromString('', status, headers: {'location': [to]});

void main() {
  group('the list', () {
    test('a whole one, in the panel\'s order, without those that are off', () {
      final list = BackgroundVideo.listFrom(_document([
        _item({'id': 'sea', 'name': ' Calm sea '}),
        _item({'id': 'rain', 'on': false}),
        _item(),
      ]));
      expect([for (final v in list) (v.id, v.name)], [('sea', 'Calm sea'), ('dunes', 'Dunes at dusk')]);
      final v = list.last;
      expect((v.url.toString(), v.seconds, v.bytes), (_link, 14, 4000));
      expect(v.thumb, [1, 2, 3]);
    });

    test('an odd video is left out, the others stay', () {
      final odd = <String, List<Object?>>{
        'id': [null, 5, '', 'a/b', '../x', 'a b', 'a' * 65],
        'name': [null, 5, '', '   ', 'n' * 41],
        'url': [null, 5, '', 'http://x.org/a.mp4', 'https://', 'https:///a.mp4', 'file:///a.mp4', 'ftp://x.org/a', 'nothing', 'https://x.org/${'a' * 500}', '::'],
        'seconds': [null, '14', 14.5, 0, -1, 21],
        'bytes': [null, '4000', 0, -5, 8000001],
        'on': [null, false, 'true', 1],
        'thumb': [null, 'abc', Uint8List(0), Uint8List(20 * 1024 + 1)],
      };
      for (final e in odd.entries) {
        for (final value in e.value) {
          expect(_ids([_item({'id': 'a'}), _item({'id': 'odd', e.key: value}), _item({'id': 'b'})]), ['a', 'b'], reason: '${e.key}: $value');
        }
        expect(_ids([_item({'id': 'odd'})..remove(e.key)]), isEmpty, reason: 'without ${e.key}');
      }
      expect(_ids(['x', 5, null, [_item()], <String, Object?>{}, _item()]), ['dunes']);
    });

    test('what is just allowed is allowed', () {
      expect(_ids([_item({'id': 'aZ9_-' * 12, 'name': 'n' * 40, 'seconds': 20, 'bytes': 8000000, 'thumb': Uint8List(20 * 1024)}), _item({'id': 'b', 'seconds': 1, 'bytes': 1})]), hasLength(2));
    });

    test('doubles are left out, and no more than 24 are read', () {
      expect(_ids([_item(), _item({'name': 'Again'}), _item({'id': 'sea'})]), ['dunes', 'sea']);
      expect(_ids([for (var i = 0; i < 40; i++) _item({'id': 'v$i'})]), [for (var i = 0; i < 24; i++) 'v$i']);
    });

    test('anything else is an empty list', () {
      for (final d in [null, 'x', 5, const <Object?>[], const <String, Object?>{}, _document(null), _document('x'), _document(const <Object?>[]), _document(_item())]) {
        expect(BackgroundVideo.listFrom(d), isEmpty, reason: '$d');
      }
    });
  });

  group('looking for the list', () {
    late MemoryCacheStore store;
    setUp(() => CacheStore.instance = store = MemoryCacheStore());

    Backgrounds app(Future<Object?> Function(String) get) => Backgrounds(get: get, dir: () async => throw StateError('no file was asked for'));

    test('is one question to a public address, and the answer is kept', () async {
      final asked = <String>[];
      Future<Object?> get(String url) async {
        asked.add(url);
        return _document([_item()]);
      }

      final b = app(get);
      expect(b.videos, isEmpty);
      expect(asked, isEmpty, reason: 'nothing before someone opens the choice');
      await b.look();
      expect(asked, [Backgrounds.listUrl]);
      expect(b.videos.single.id, 'dunes');

      // The next visit has it at once, and does not ask again so soon.
      final next = app(get);
      await next.look();
      expect(next.videos.single.id, 'dunes');
      expect(asked, hasLength(1));

      // Later it does.
      await store.write('board_videos', _document([_item()]), fetchedAt: DateTime.now().subtract(Backgrounds.fresh * 2));
      await app(get).look();
      expect(asked, hasLength(2));
    });

    test('offline the last list stays; without one there is none', () async {
      Future<Object?> none(String _) async => throw const SocketException('offline');
      final first = app(none);
      await first.look();
      expect(first.videos, isEmpty);
      await store.write('board_videos', _document([_item()]), fetchedAt: DateTime(2020));
      final b = app(none);
      await b.look();
      expect(b.videos.single.id, 'dunes');
    });

    test('taken away in the panel (404), it is gone here too, also offline later', () async {
      await store.write('board_videos', _document([_item()]), fetchedAt: DateTime(2020));
      final b = app((_) async => null);
      await b.look();
      expect(b.videos, isEmpty);
      final later = app((_) async => throw const SocketException('offline'));
      await later.look();
      expect(later.videos, isEmpty);
    });

    test('a page from a hotel\'s Wi-Fi is not a list, and a full phone is no error', () async {
      await store.write('board_videos', _document([_item()]), fetchedAt: DateTime(2020));
      final b = app((_) async => '<html>Sign in</html>');
      await b.look();
      expect(b.videos.single.id, 'dunes');
      CacheStore.instance = _Full();
      final full = app((_) async => _document([_item()]));
      await full.look();
      expect(full.videos.single.id, 'dunes');
    });
  });

  group('a video', () {
    late Directory dir;
    late _Server server;
    late Backgrounds b;
    var told = 0;

    BackgroundVideo video(String id, {int bytes = 4000, String? url}) => BackgroundVideo.listFrom(_document([_item({'id': id, 'bytes': bytes, 'url': url ?? 'https://x.org/$id.mp4'})])).single;
    List<String> files() => [for (final f in dir.listSync()) f.uri.pathSegments.last]..sort();
    Backgrounds open({int cap = 1 << 20}) => Backgrounds(get: (_) async => null, dir: () async => dir, dio: Dio()..httpClientAdapter = server, cap: cap)..addListener(() => told++);

    setUp(() {
      dir = Directory.systemTemp.createTempSync('ov_back');
      server = _Server();
      b = open();
      told = 0;
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('comes once, with its progress, and is kept', () async {
      server.answers['https://x.org/dunes.mp4'] = (_) => _file(_mp4(4000));
      final seen = <double>[];
      b.progress.addListener(() => seen.add(b.progress.value));
      final v = video('dunes');
      final work = b.pick(v);
      expect((b.picked, b.getting, b.shown), (v, true, null));
      await work;
      expect(seen, [0.25, 0.5, 0.75, 1.0]);
      expect((b.getting, b.problem, b.shown?.video), (false, null, v));
      expect(told, 2);
      expect(File(b.shown!.path).lengthSync(), 4000);
      expect(files(), ['dunes-4000.mp4']);

      // From the phone the next time, also on another visit.
      await b.pick(v);
      final next = open();
      await next.pick(v);
      expect(next.shown?.path, b.shown?.path);
      expect(server.asked, hasLength(1));
    });

    test('a video changed in the panel is another file', () async {
      server.answers['https://x.org/dunes.mp4'] = (_) => _file(_mp4(4000));
      await b.pick(video('dunes'));
      server.answers['https://x.org/dunes.mp4'] = (_) => _file(_mp4(5000));
      await b.pick(video('dunes', bytes: 5000));
      expect(b.shown?.path, endsWith('dunes-5000.mp4'));
    });

    test('is followed to where GitHub keeps it', () async {
      server.answers[_link] = (_) => _sentTo('/moved?a=1');
      server.answers['https://github.com/moved?a=1'] = (_) => _sentTo('https://files.example.com/d.mp4?key=2', 307);
      server.answers['https://files.example.com/d.mp4?key=2'] = (_) => _file(_mp4(4000));
      await b.pick(video('dunes', url: _link));
      expect(b.shown, isNotNull);
      expect(server.asked, hasLength(3));
    });

    test('is not followed to http, in circles, or to nowhere', () async {
      Future<void> refused(int questions) async {
        server.asked.clear();
        await b.pick(video('dunes', url: _link));
        expect((b.shown, b.getting), (null, false));
        expect(b.problem, 'Could not get “Dunes at dusk” right now. Try again, or pick another.');
        expect(files(), isEmpty);
        expect(server.asked, hasLength(questions));
      }

      server.answers['http://files.example.com/d.mp4'] = (_) => fail('http must not be asked');
      server.answers[_link] = (_) => _sentTo('http://files.example.com/d.mp4');
      await refused(1);
      server.answers[_link] = (_) => _sentTo(_link);
      await refused(6);
      server.answers[_link] = (_) => ResponseBody.fromString('', 302);
      await refused(1);
    });

    test('offline: says so, and works after "Try again"', () async {
      final v = video('dunes');
      await b.pick(v);
      expect(b.problem, 'Could not get “Dunes at dusk”. Check the connection and try again.');
      expect((b.picked, b.shown, b.getting), (v, null, false));
      expect(files(), isEmpty);
      server.answers['https://x.org/dunes.mp4'] = (_) => _file(_mp4(4000));
      await b.pick(v);
      expect((b.problem, b.shown?.video), (null, v));
    });

    test('a connection that breaks in the middle leaves nothing', () async {
      server.answers['https://x.org/dunes.mp4'] = (_) => ResponseBody(() async* {
            yield _mp4(1000);
            throw const SocketException('Connection reset');
          }(), 200);
      await b.pick(video('dunes'));
      expect(b.problem, contains('Check the connection'));
      expect(files(), isEmpty);
    });

    test('what is not the video is refused', () async {
      for (final (what, answer) in [
        ('a page', _file(Uint8List.fromList('<!DOCTYPE html>${' ' * 4000}'.codeUnits))),
        ('far too small', _file(_mp4(500))),
        ('empty', _file(Uint8List(0))),
        ('not found', ResponseBody.fromString('Not found', 404)),
      ]) {
        server.answers['https://x.org/dunes.mp4'] = (_) => answer;
        await b.pick(video('dunes'));
        expect(b.problem, contains('right now'), reason: what);
        expect(b.shown, isNull, reason: what);
        expect(files(), isEmpty, reason: what);
      }
    });

    test('more than the list said stops the download', () async {
      var sent = 0;
      server.answers['https://x.org/dunes.mp4'] = (_) => ResponseBody(() async* {
            while (sent < 1000) {
              sent++;
              yield _mp4(1000);
              await Future<void>.delayed(Duration.zero);
            }
          }(), 200);
      await b.pick(video('dunes'));
      expect(sent, lessThan(10));
      expect(b.shown, isNull);
      expect(files(), isEmpty);
      // A little more is fine: 10%.
      server.answers['https://x.org/dunes.mp4'] = (_) => _file(_mp4(4300), length: false);
      await b.pick(video('dunes'));
      expect(b.shown, isNotNull);
    });

    /// A video that comes half, and then waits.
    (StreamController<Uint8List>, Future<void>) half(String id) {
      final body = StreamController<Uint8List>();
      final began = Completer<void>();
      server.answers['https://x.org/$id.mp4'] = (_) => ResponseBody(body.stream, 200, headers: {'content-length': ['4000']});
      late void Function() on;
      b.progress.addListener(on = () {
        if (b.progress.value < 0.5) return;
        b.progress.removeListener(on);
        began.complete();
      });
      body.add(_mp4(2000));
      return (body, began.future);
    }

    test('cancelled: nothing is left, and what was there stays', () async {
      server.answers['https://x.org/sea.mp4'] = (_) => _file(_mp4(4000));
      await b.pick(video('sea'));
      final (_, began) = half('dunes');
      final work = b.pick(video('dunes'));
      await began;
      expect(files(), hasLength(2));
      expect(b.shown?.video.id, 'sea', reason: 'until the new one is there');
      b.cancel();
      expect((b.getting, b.picked?.id, b.problem), (false, 'sea', null));
      await work;
      expect((b.shown?.video.id, b.problem), ('sea', null));
      expect(files(), ['sea-4000.mp4']);
    });

    test('another one picked meanwhile wins', () async {
      final (_, began) = half('dunes');
      final first = b.pick(video('dunes'));
      await began;
      server.answers['https://x.org/sea.mp4'] = (_) => _file(_mp4(4000));
      await Future.wait([first, b.pick(video('sea'))]);
      expect((b.shown?.video.id, b.picked?.id, b.getting), ('sea', 'sea', false));
      expect(files(), ['sea-4000.mp4']);
    });

    test('leaving the studio stops it', () async {
      final (_, began) = half('dunes');
      final work = b.pick(video('dunes'));
      await began;
      b.dispose();
      await work;
      expect(files(), isEmpty);
    });

    test('the one used longest ago goes first, never the one in use', () async {
      b = open(cap: 10000);
      for (final id in ['a', 'b', 'c', 'd']) {
        server.answers['https://x.org/$id.mp4'] = (_) => _file(_mp4(4000));
      }
      void used(String id, int day) => File('${dir.path}/$id-4000.mp4').setLastModifiedSync(DateTime(2026, 1, day));
      await b.pick(video('a'));
      used('a', 1);
      await b.pick(video('b'));
      used('b', 2);
      expect(files(), ['a-4000.mp4', 'b-4000.mp4']);
      await b.pick(video('a')); // used again: b is now the oldest
      await b.pick(video('c'));
      expect(files(), ['a-4000.mp4', 'c-4000.mp4']);

      // Larger than the whole room, and still there while it is used.
      b = open(cap: 1000);
      await b.pick(video('d'));
      expect(files(), ['d-4000.mp4']);
    });

    test('what an app closed in the middle left is cleared', () async {
      File('${dir.path}/x-1.mp4.0.part')
        ..writeAsBytesSync([1])
        ..setLastModifiedSync(DateTime(2026));
      server.answers['https://x.org/dunes.mp4'] = (_) => _file(_mp4(4000));
      await b.pick(video('dunes'));
      expect(files(), ['dunes-4000.mp4']);
    });

    test('taken off the list while it shows: the colour is back', () async {
      CacheStore.instance = MemoryCacheStore();
      final list = [_document([_item({'id': 'sea', 'url': 'https://x.org/sea.mp4'})]), null];
      b = Backgrounds(get: (_) async => list.removeAt(0), dir: () async => dir, dio: Dio()..httpClientAdapter = server);
      server.answers['https://x.org/sea.mp4'] = (_) => _file(_mp4(4000));
      await b.look();
      await b.pick(b.videos.single);
      expect(b.shown, isNotNull);
      await CacheStore.instance.delete('board_videos');
      await b.look();
      expect(b.videos, isEmpty);
      expect((b.shown, b.picked), (null, null));
    });
  });
}

class _Full extends Fake implements CacheStore {
  @override
  Future<CacheEntry?> read(String key) async => throw const FileSystemException('read');
  @override
  Future<void> write(String key, Object? data, {DateTime? fetchedAt}) async => throw const FileSystemException('No space left');
}
