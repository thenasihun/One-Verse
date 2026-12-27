// The admin panel's build (admin/build.mjs) reads the app's own Dart files:
// the reciters, voices, translations and tafseer books. It runs before each
// deploy of the panel, so a change to how those files are written must not
// break it. This runs it, so the app's tests find that first.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final node = Process.runSync('which', ['node']).exitCode == 0;
  test('the admin panel still builds from the app\'s files', () {
    final r = Process.runSync('node', ['admin/build.mjs']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }, skip: node ? false : 'node is not installed');
}
