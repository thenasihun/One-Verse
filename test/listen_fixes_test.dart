import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/catalog.dart';
import 'package:oneverse/data/models.dart';
import 'package:oneverse/state/settings.dart';
import 'package:oneverse/ui/player_controls.dart';
import 'package:oneverse/ui/screens/surahs_screen.dart' show shortReciterName;
import 'package:oneverse/ui/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('toast', () {
    Future<BuildContext> host(WidgetTester t) async {
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.build(Brightness.dark),
        home: Scaffold(body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox.expand();
        })),
      ));
      return ctx;
    }

    EdgeInsetsGeometry? marginOf(WidgetTester t) => t.widget<SnackBar>(find.byType(SnackBar)).margin;

    tearDown(() => toastClearance = null);

    testWidgets('sits where it did when no screen asks for room', (t) async {
      toast(await host(t), 'Hello');
      await t.pump();
      expect(marginOf(t), isNull);
    });

    testWidgets('floats above the controls a listen screen keeps', (t) async {
      toastClearance = () => 120;
      toast(await host(t), 'Hello');
      await t.pump();
      expect(marginOf(t), const EdgeInsets.fromLTRB(15, 5, 15, 120));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets('an explicit bottom wins', (t) async {
      toastClearance = () => 120;
      toast(await host(t), 'Hello', bottom: 40);
      await t.pump();
      expect(marginOf(t), const EdgeInsets.fromLTRB(15, 5, 15, 40));
    });
  });

  group('listen mode', () {
    test('Arabic + meaning is off, with a short reason', () {
      expect(pairingOff(reciterById('ov.sudaisshuraimurdu')), 'the Urdu is already in the recording');
      final plain = reciterById('ov.muhaisany');
      expect(plain.hasAyahSync, isFalse);
      expect(pairingOff(plain), '${plain.name} has no ayah timings');
    });

    test('a recording without ayah timings shows Arabic as what is heard', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings();
      await s.load();
      s.update((x) {
        x.reciterId = 'ov.sudaisshuraimurdu';
        x.listenMode = ListenMode.arabicTranslation;
      });
      expect(shownMode(s), ListenMode.arabic);
      s.update((x) => x.reciterId = 'ar.husary');
      expect(shownMode(s), ListenMode.arabicTranslation);
    });
  });

  test('a stand-in is named in one word in the surah list', () {
    expect(shortReciterName('Abdur-Rahman As-Sudais'), 'Sudais');
    expect(shortReciterName('Saud Ash-Shuraym'), 'Shuraym');
    expect(shortReciterName('Mishary Alafasy'), 'Alafasy');
  });
}
