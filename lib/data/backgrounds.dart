import 'dart:async';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'background_pictures.dart';
import 'board.dart';
import 'cache_store.dart';

/// A video that can move behind an ayah, as the admin panel's list has it.
class BackgroundVideo {
  final String id, name;
  final Uri url;
  final int seconds, bytes;

  /// A small upright picture: the id of a document in `pictures/`, for [BackgroundPictures].
  final String picture;

  /// Mountains, Sky and so on, as the panel calls them; '' without one.
  final String group;

  /// The last frame runs into the first by itself.
  final bool loops;

  /// Where a card's text reads best on it, as the list has it: one entry for
  /// each card size by its name, which CardFit.fromJson reads.
  final Map<String, Object?> fit;

  const BackgroundVideo({
    required this.id,
    required this.name,
    required this.url,
    required this.seconds,
    required this.bytes,
    required this.picture,
    this.group = '',
    this.loops = false,
    this.fit = const {},
  });

  static const most = 100;

  /// The group of videos without one, when others have one.
  static const more = 'More';

  /// [videos] by group, the groups in the order in which they first appear and
  /// [more] last. Empty when no video has a group.
  static List<({String name, List<BackgroundVideo> videos})> groups(List<BackgroundVideo> videos) {
    final by = <String, List<BackgroundVideo>>{};
    for (final v in videos) {
      if (v.group.isNotEmpty) (by[v.group] ??= []).add(v);
    }
    if (by.isEmpty) return const [];
    final rest = [...?by.remove(more), ...videos.where((v) => v.group.isEmpty)];
    if (rest.isNotEmpty) by[more] = rest;
    return [for (final e in by.entries) (name: e.key, videos: e.value)];
  }

  /// The videos that are on, in the panel's order, from the document as
  /// Firestore's REST API sends it. The rules there check only that it is a list
  /// of at most [most], so each video is checked here. An odd one is left out,
  /// but never for its group, its loops or its fit: it can do without them.
  static List<BackgroundVideo> listFrom(Object? document) {
    final items = Board.fields(document)['items'];
    final values = items is Map ? items['values'] : null;
    if (values is! List) return const [];
    final ids = <String>{};
    return [
      for (final v in values.take(most))
        if (_from(v) case final video? when ids.add(video.id)) video,
    ];
  }

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,64}$'); // it is in a file's name, or in an address

  static BackgroundVideo? _from(Object? value) {
    final m = Board.fields(value is Map ? value['mapValue'] : null);
    final id = m['id'], name = m['name'], link = m['url'], seconds = m['seconds'], bytes = m['bytes'], picture = m['picture'], group = m['group'], fit = m['fit'];
    if (m['on'] != true) return null;
    if (id is! String || !_id.hasMatch(id) || picture is! String || !_id.hasMatch(picture)) return null;
    if (name is! String || name.trim().isEmpty || name.trim().length > 40) return null;
    if (seconds is! int || seconds < 1 || seconds > 30) return null;
    if (bytes is! int || bytes < 1 || bytes > 8000000) return null;
    final url = link is String && link.length <= 500 ? Uri.tryParse(link) : null;
    if (url == null || !url.isScheme('https') || url.host.isEmpty) return null;
    return BackgroundVideo(
      id: id,
      name: name.trim(),
      url: url,
      seconds: seconds,
      bytes: bytes,
      picture: picture,
      group: group is String && group.trim().length <= 20 ? group.trim() : '',
      loops: m['loops'] == true,
      fit: fit is Map<String, Object?> ? fit : const {},
    );
  }
}

/// The moving backgrounds for one visit to the share studio: the list, the video
/// the person picked, and its download.
///
/// Nothing is asked for before [look] and [pick]: the list when the person opens
/// Background for a video, a file when they tap it.
class Backgrounds extends ChangeNotifier {
  Backgrounds({Future<Object?> Function(String url)? get, Future<Directory> Function()? dir, Dio? dio, this.cap = 60 * 1024 * 1024})
      : _get = get ?? _document,
        _dir = dir ?? (() async => Directory('${(await getTemporaryDirectory()).path}/oneverse_share/backgrounds')),
        _dio = dio ?? Api.instance.dio;

  static const listUrl = 'https://firestore.googleapis.com/v1/projects/nasihun-one-verse/databases/(default)/documents/board/videos';
  static const _key = 'board_videos'; // in CacheStore

  /// The last list is not asked for again sooner than this.
  static const fresh = Duration(minutes: 15);

  /// Gives the document at an address, null when there is none (404), and
  /// throws when there is no answer.
  final Future<Object?> Function(String url) _get;
  final Future<Directory> Function() _dir;
  final Dio _dio;

  /// The videos' small pictures. Each is asked for when it is to be seen.
  late final pictures = BackgroundPictures(_get);

  /// How many bytes of videos stay on the phone. The one used longest ago goes first.
  final int cap;

  List<BackgroundVideo> _videos = const [];
  ({BackgroundVideo video, String path})? _shown;
  BackgroundVideo? _picked;
  CancelToken? _getting;
  String? _problem;
  Future<void>? _looking;
  bool _gone = false;

  /// What there is to choose from. Empty: no list, or nothing on it is on.
  List<BackgroundVideo> get videos => _videos;

  /// The video behind the ayah now: it is on the phone.
  ({BackgroundVideo video, String path})? get shown => _shown;

  /// The one tapped last. While [getting], and after a [problem], it is not [shown].
  BackgroundVideo? get picked => _picked;
  bool get getting => _getting != null;

  /// Why [picked] is not here, in words for the person.
  String? get problem => _problem;

  /// How much of [picked] has come, 0 to 1.
  final ValueNotifier<double> progress = ValueNotifier(0);

  static Future<Object?> _document(String url) async {
    try {
      return await Api.instance.getJson(url);
    } on NetworkException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// Shows the list kept on the phone, then asks for a newer one.
  Future<void> look() => _looking ??= _look().whenComplete(() => _looking = null);

  Future<void> _look() async {
    CacheEntry? kept;
    try {
      kept = await CacheStore.instance.read(_key);
      if (kept != null) _list(kept.data);
    } catch (e) {
      debugPrint('Backgrounds: $e');
    }
    if (kept != null && !kept.age.isNegative && kept.age < fresh) return;
    try {
      final document = await _get(listUrl);
      // Something else on the way may have answered, such as a hotel's Wi-Fi.
      if (document != null && !(document is Map && document['name'] is String)) throw const FormatException('Not a Firestore document');
      _list(document);
      await CacheStore.instance.write(_key, document);
      if (!_gone) await pictures.keepOnly({for (final v in _videos) v.picture});
    } catch (e) {
      debugPrint('Backgrounds: $e');
    }
  }

  void _list(Object? document) {
    if (_gone) return;
    _videos = BackgroundVideo.listFrom(document);
    BackgroundVideo? on(BackgroundVideo? v) => _videos.where((x) => x.id == v?.id).firstOrNull;
    if (on(_picked) == null) _stop();
    if (_shown case final s?) {
      final now = on(s.video);
      // The same file may have another fit now. Another file is only another choice.
      _shown = now == null ? null : (video: now.bytes == s.video.bytes ? now : s.video, path: s.path);
    }
    if (!getting && _problem == null) _picked = _shown?.video;
    notifyListeners();
  }

  /// Puts [v] behind the ayah: at once when it is on the phone, or after its
  /// download. Until then what was there stays.
  Future<void> pick(BackgroundVideo v) async {
    if (getting && _picked?.id == v.id) return;
    _stop();
    _picked = v;
    final token = _getting = CancelToken();
    progress.value = 0;
    notifyListeners();
    String? path, problem;
    try {
      path = await _file(v, token);
    } catch (e) {
      debugPrint('Background ${v.id}: $e');
      problem = switch (e) {
        SocketException() || HttpException() || DioException(type: != DioExceptionType.badResponse) => 'Could not get “${v.name}”. Check the connection and try again.',
        _ => 'Could not get “${v.name}” right now. Try again, or pick another.',
      };
    }
    if (_gone || _getting != token) return; // cancelled, or another one was picked
    _getting = null;
    _problem = problem;
    if (path != null) _shown = (video: v, path: path);
    notifyListeners();
  }

  /// Stops the download. What was behind the ayah stays.
  void cancel() {
    if (!getting) return;
    _stop();
    notifyListeners();
  }

  void _stop() {
    _getting?.cancel();
    _getting = null;
    _problem = null;
    _picked = _shown?.video;
  }

  @override
  void dispose() {
    _gone = true;
    _getting?.cancel();
    pictures.stop();
    progress.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------- files

  static int _parts = 0;

  /// The file of [v], from the phone or else from its address.
  Future<String> _file(BackgroundVideo v, CancelToken token) async {
    final dir = await _dir();
    await dir.create(recursive: true);
    // With its size: a video replaced in the panel is another file.
    final f = File('${dir.path}/${v.id}-${v.bytes}.mp4');
    if (await f.exists()) {
      await f.setLastModified(DateTime.now()); // when it was last used
      return f.path;
    }
    final part = File('${f.path}.${_parts++}.part');
    try {
      await _download(v, part, token);
      if (token.isCancelled) throw token.cancelError!;
      await part.rename(f.path);
    } catch (_) {
      await part.delete().catchError((_) => part);
      rethrow;
    }
    await _tidy(dir, keep: {f.path, ?_shown?.path});
    return f.path;
  }

  Future<void> _download(BackgroundVideo v, File to, CancelToken token) async {
    final most = v.bytes + v.bytes ~/ 10; // so a wrong size cannot fill the phone
    var url = v.url;
    // GitHub sends the phone on to another address. Each step is looked at first.
    for (var step = 0; step < 6; step++) {
      if (!url.isScheme('https')) throw FormatException('Not https', '$url');
      final r = await _dio.getUri<ResponseBody>(
        url,
        cancelToken: token,
        options: Options(responseType: ResponseType.stream, followRedirects: false, validateStatus: (s) => s == 200 || (s != null && s >= 300 && s < 400)),
      );
      final body = r.data!;
      if (r.statusCode != 200) {
        unawaited(body.stream.listen(null, onError: (_) {}).cancel());
        url = url.resolve(r.headers.value('location') ?? (throw const FormatException('Sent on to nowhere')));
        continue;
      }
      final total = int.tryParse(r.headers.value('content-length') ?? '') ?? v.bytes;
      final start = BytesBuilder();
      final out = to.openWrite();
      var got = 0;
      try {
        await for (final chunk in body.stream) {
          got += chunk.length;
          if (got > most) throw FormatException('More than the ${v.bytes} bytes on the list');
          if (start.length < 8) start.add(chunk);
          out.add(chunk);
          if (!_gone && _getting == token) progress.value = (got / total).clamp(0.0, 1.0);
        }
      } catch (_) {
        token.cancel(); // else dio reads what is still on its way to its end
        rethrow;
      } finally {
        await out.close();
      }
      // An MP4 says so in its first bytes; a page saying "not found" does not.
      final s = start.takeBytes();
      if (got < v.bytes ~/ 2 || s.length < 8 || String.fromCharCodes(s, 4, 8) != 'ftyp') throw FormatException('Not the video: $got bytes');
      return;
    }
    throw const FormatException('Sent on too often');
  }

  /// Keeps the folder under [cap].
  Future<void> _tidy(Directory dir, {required Set<String> keep}) async {
    try {
      final files = <(File, FileStat)>[];
      await for (final f in dir.list()) {
        if (f is! File) continue;
        final stat = await f.stat();
        // Left by an app that was closed in the middle of a download.
        if (f.path.endsWith('.part') && DateTime.now().difference(stat.modified) > const Duration(hours: 1)) {
          await f.delete();
        } else {
          files.add((f, stat));
        }
      }
      files.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      var total = files.fold(0, (sum, f) => sum + f.$2.size);
      for (final (f, stat) in files) {
        if (total <= cap) break;
        if (keep.contains(f.path)) continue;
        await f.delete();
        total -= stat.size;
      }
    } on FileSystemException catch (e) {
      debugPrint('Backgrounds: $e');
    }
  }
}
