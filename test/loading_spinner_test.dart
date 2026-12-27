import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneverse/core/theme.dart';
import 'package:oneverse/data/api.dart';
import 'package:oneverse/ui/widgets/common.dart';

void main() {
  testWidgets('the spinner says it is still loading after 8 s', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.build(Brightness.dark),
      home: const Scaffold(body: Center(child: LoadingSpinner())),
    ));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('Still loading'), findsNothing);
    await t.pump(const Duration(seconds: 7));
    expect(find.textContaining('Still loading'), findsNothing);
    await t.pump(const Duration(seconds: 2));
    expect(find.textContaining('Still loading'), findsOneWidget);
    // Gone before its timer fires: no setState after dispose.
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a spinner removed early leaves no timer behind', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.build(Brightness.dark),
      home: const Scaffold(body: LoadingSpinner()),
    ));
    await t.pump(const Duration(seconds: 2));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  test('the connect limit outlasts a 30 s private-DNS fallback', () {
    expect(Api.instance.dio.options.connectTimeout, greaterThan(const Duration(seconds: 30)));
  });
}
