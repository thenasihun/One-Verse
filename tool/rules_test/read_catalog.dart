// Reads board/catalog with the app's own code, for catalog.mjs and
// admin/test/catalog.mjs: Firestore's answer as JSON on stdin, what the app
// makes of it on stdout.

import 'dart:convert';
import 'dart:io';

import 'package:oneverse/data/catalog_choices.dart';

Future<void> main() async {
  final c = CatalogChoices.fromFirestore(jsonDecode(await stdin.transform(utf8.decoder).join()));
  stdout.writeln(jsonEncode({
    'hiddenReciters': [...c.hiddenReciters]..sort(),
    'hiddenVoices': [...c.hiddenVoices]..sort(),
    'hiddenTranslations': [...c.hiddenTranslations]..sort(),
    'hiddenTafsir': [...c.hiddenTafsir]..sort(),
    'recordings': {
      for (final e in c.uses.entries) e.key: {for (final s in e.value.entries) '${s.key}': s.value.wire},
    },
  }));
}
