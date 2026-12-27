import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:oneverse/data/recommend.dart';

/// Runs around each test file here. Home's own suggestions are there from the
/// start, as in the app, where they are loaded before the first screen.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  HomeLists.builtIn = HomeLists.fromJson(jsonDecode(File(HomeLists.asset).readAsStringSync()));
  await testMain();
}
