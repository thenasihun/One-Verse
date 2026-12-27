// Reads Firestore's answer with the app's own code, for rules_test.mjs:
// JSON on stdin, what the app makes of it on stdout.

import 'dart:convert';
import 'dart:io';

import 'package:oneverse/data/board.dart';

Future<void> main(List<String> args) async {
  final json = jsonDecode(await stdin.transform(utf8.decoder).join());
  if (args.contains('picture')) {
    final p = Board.fields(json);
    return stdout.writeln(jsonEncode({'type': p['type'], 'bytes': (p['data'] as List<int>?)?.length}));
  }
  final b = Board.fromFirestore(json);
  final n = b.notice;
  stdout.writeln(jsonEncode({
    'every': b.every.inMinutes,
    'importantBelow': b.importantBelow,
    'id': n?.id,
    'title': n?.en.title,
    'button': n?.en.button,
    'urdu': n?.ur?.title,
    'picture': n?.picture,
    'surah': n?.opens.place?.surah,
    'ayah': n?.opens.place?.ayah,
    'from': n?.from.millisecondsSinceEpoch,
    'until': n?.until.millisecondsSinceEpoch,
    'below': n?.below,
    'closable': n?.closable,
    'stamps': b.stamps,
  }));
}
