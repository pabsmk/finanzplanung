import 'dart:async';

import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Öffnet [dialog] über einer leeren Seite im Fenster 1440 × 960.
Future<void> _oeffne(WidgetTester tester, Widget dialog) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(context: context, builder: (_) => dialog),
          child: const Text('Seite dahinter'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Seite dahinter'));
  await tester.pumpAndSettle();
}

VoidCallback? _knopf(WidgetTester tester, String text) =>
    tester.widget<TextButton>(find.widgetWithText(TextButton, text)).onPressed;

void main() {
  testWidgets(
      'die zweite Nebenaktion bricht mit 8 Abstand um und teilt die Sperre; '
      'ohne sie bleibt die Knopfzeile wie bisher', (tester) async {
    var erste = 0;
    var zweite = 0;
    final fertig = Completer<void>();
    await _oeffne(
      tester,
      Dialograhmen(
        titel: 'Importierte Buchung',
        formular: GlobalKey<FormState>(),
        breite: 608,
        aktionsabstand: 8,
        onSpeichern: () {},
        onLoeschen: () {},
        loeschenText: 'Entfernen',
        nebenaktionText: 'Trotzdem übernehmen',
        onNebenaktion: () => erste++,
        zweiteNebenaktionText: 'Als erledigt merken',
        onZweiteNebenaktion: () {
          zweite++;
          return fertig.future;
        },
        kinder: const [],
      ),
    );
    expect(tester.takeException(), isNull);

    final entfernen = tester.getRect(find.widgetWithText(TextButton, 'Entfernen'));
    final trotzdem = tester.getRect(find.widgetWithText(TextButton, 'Trotzdem übernehmen'));
    final erledigt = tester.getRect(find.widgetWithText(TextButton, 'Als erledigt merken'));
    final abbrechen = tester.getRect(find.widgetWithText(TextButton, 'Abbrechen'));
    final speichern = tester.getRect(find.widgetWithText(FilledButton, 'Speichern'));
    // Erste Reihe: „Entfernen“ und „Trotzdem übernehmen“; die dritte rückt in
    // eine zweite Reihe links, mit 8 Abstand.
    expect(trotzdem.top, entfernen.top);
    expect(trotzdem.left - entfernen.right, 8);
    expect(erledigt.left, entfernen.left);
    expect(erledigt.top - trotzdem.bottom, 8);
    // „Abbrechen“ und „Speichern“ stehen unten rechts, bündig mit der zweiten Reihe.
    expect(speichern.bottom, erledigt.bottom);
    expect(abbrechen.left, greaterThan(trotzdem.right));
    expect(speichern.left - abbrechen.right, 8);

    // Ein Klick auf die zweite Nebenaktion sperrt alle Knöpfe, bis sie fertig ist.
    await tester.tap(find.text('Als erledigt merken'));
    await tester.pump();
    expect(zweite, 1);
    expect(_knopf(tester, 'Trotzdem übernehmen'), isNull);
    expect(_knopf(tester, 'Als erledigt merken'), isNull);
    expect(_knopf(tester, 'Entfernen'), isNull);
    expect(_knopf(tester, 'Abbrechen'), isNull);
    await tester.tap(find.text('Als erledigt merken'), warnIfMissed: false);
    await tester.tap(find.text('Trotzdem übernehmen'), warnIfMissed: false);
    await tester.pump();
    expect(zweite, 1);
    expect(erste, 0);

    fertig.complete();
    await tester.pump();
    await tester.pump();
    expect(_knopf(tester, 'Trotzdem übernehmen'), isNotNull);
    expect(_knopf(tester, 'Als erledigt merken'), isNotNull);
    await tester.tap(find.text('Trotzdem übernehmen'));
    await tester.pumpAndSettle();
    expect(erste, 1);

    // Ohne Rückruf ist die zweite Nebenaktion ausgegraut.
    await _oeffne(
      tester,
      Dialograhmen(
        titel: 'Probe',
        formular: GlobalKey<FormState>(),
        onSpeichern: () {},
        zweiteNebenaktionText: 'Als erledigt merken',
        kinder: const [],
      ),
    );
    expect(_knopf(tester, 'Als erledigt merken'), isNull);

    // Ohne zweite Nebenaktion gibt es nur die bisherigen Knöpfe.
    await _oeffne(
      tester,
      Dialograhmen(
        titel: 'Probe',
        formular: GlobalKey<FormState>(),
        breite: 608,
        onSpeichern: () {},
        onLoeschen: () {},
        loeschenText: 'Entfernen',
        nebenaktionText: 'Trotzdem übernehmen',
        onNebenaktion: () {},
        kinder: const [],
      ),
    );
    final knoepfe = find.descendant(
      of: find.byType(Dialograhmen),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    expect(
      tester.widgetList<ButtonStyleButton>(knoepfe).map((k) => (k.child! as Text).data),
      ['Entfernen', 'Trotzdem übernehmen', 'Abbrechen', 'Speichern'],
    );
    final wrap = tester.widget<Wrap>(
      find.descendant(of: find.byType(Dialograhmen), matching: find.byType(Wrap)),
    );
    expect(wrap.runSpacing, 0);
  });
}
