// Reads board/audio with the app's own code, for audio.mjs: Firestore's answer
// as JSON on stdin, what the app makes of it on stdout.

import 'dart:convert';
import 'dart:io';

import 'package:oneverse/data/audio_choices.dart';

Future<void> main() async {
  final c = AudioChoices.fromFirestore(jsonDecode(await stdin.transform(utf8.decoder).join()));
  stdout.writeln(jsonEncode({
    'hidden': [...c.hidden]..sort(),
    'recordings': {
      for (final e in c.uses.entries) e.key: {for (final s in e.value.entries) '${s.key}': s.value.wire},
    },
  }));
}
