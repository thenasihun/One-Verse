// Draws the Progress tab with the app's fonts into PNG files, to compare with
// the Progress board (390 wide at 2×, as the boards are rendered). Skipped
// unless OUT is set:
//
//   OUT=dir flutter test test/progress_render_test.dart
//
// No network: the history is the board's, made up in progress_world.dart.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/state/reminders.dart';

import 'progress_world.dart';

void main() {
  final out = Platform.environment['OUT'];
  final skip = out == null ? 'Set OUT=dir to draw the Progress tab' : null;

  setUpAll(() async {
    if (out == null) return;
    await loadAppFonts();
    await Reminders.instance.init();
  });
  tearDown(() => Reminders.instance.debugSetPermission(null));

  Future<void> shoot(WidgetTester t, String name,
      {double width = 390, double height = 2262, double scale = 1, Brightness theme = Brightness.dark, bool blocked = true, bool seed = true, Future<void> Function(WidgetTester t)? prepare}) async {
    t.view.physicalSize = Size(width * 2, height * 2);
    t.view.devicePixelRatio = 2;
    t.view.padding = FakeViewPadding.zero;
    t.view.viewPadding = FakeViewPadding.zero;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    Reminders.instance.debugSetPermission(!blocked);
    // The log's save timer runs on the real clock.
    final w = (await t.runAsync(() async {
      final w = await ProgressWorld.create(session: seed);
      if (seed) w.seedBoard();
      return w;
    }))!;
    final key = GlobalKey();
    try {
      await t.pumpWidget(w.progress(theme: theme, key: key));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      if (prepare != null) {
        await prepare(t);
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory(out!).createSync(recursive: true);
        await File('$out/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      });
      await t.pumpWidget(const SizedBox());
    } finally {
      await t.runAsync(w.dispose);
    }
  }

  // The board is 2340 high with the 78-high tab bar under the page.
  testWidgets('progress, whole page as the board', skip: skip != null, (t) => shoot(t, 'progress-tall'));
  testWidgets('progress, first screen', skip: skip != null, (t) => shoot(t, 'progress', height: 766));
  testWidgets('progress, light', skip: skip != null, (t) => shoot(t, 'progress-light', theme: Brightness.light));
  testWidgets('progress, 360 wide at 1.3x', skip: skip != null, (t) => shoot(t, 'progress-360-1.3x', width: 360, height: 2900, scale: 1.3));
  testWidgets('progress, first launch', skip: skip != null, (t) => shoot(t, 'progress-first-launch', seed: false, blocked: false, height: 2000));
  testWidgets('progress, calendar a month back', skip: skip != null, (t) async {
    await shoot(t, 'progress-november', height: 2262, prepare: (t) async {
      await t.tap(find.byTooltip('Previous month'));
    });
  });
}
