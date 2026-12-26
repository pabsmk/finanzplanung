import 'package:finanzplanung/ui/design/thema.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/personentabelle.dart';
import 'package:finanzplanung/ui/widgets/wertetabelle.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart' show tooltipMit;

const _zeilen = [
  Personenzeile(
    'Einkommensteuer lt. Tarif',
    person1: '7.651,00 €',
    person2: '120,00 €',
    haushalt: '7.771,00 €',
    hinweis: 'Grundtarif je Person',
  ),
  Personenzeile(
    'Steuer gesamt',
    person1: '7.922,67 €',
    person2: '130,00 €',
    haushalt: '8.052,67 €',
    summe: true,
  ),
];

Future<void> _zeige(WidgetTester tester, Personentabelle tabelle) async {
  tester.view.physicalSize = const Size(1100, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: appThema(),
    home: Scaffold(body: SingleChildScrollView(child: tabelle)),
  ));
}

List<String> _koepfe(WidgetTester tester) => [
      for (final s in tester.widget<Datentabelle>(find.byType(Datentabelle)).spalten) s.titel,
    ];

List<List<String>> _werte(WidgetTester tester) => [
      for (final z in tester.widget<Wertetabelle>(find.byType(Wertetabelle)).zeilen) z.werte,
    ];

void main() {
  testWidgets('ohne weitere Angaben stehen beide Personen und „Haushalt“ da', (tester) async {
    await _zeige(
      tester,
      const Personentabelle(
        titel: 'Steuerberechnung',
        zusammenfassung: '1 Kind mit Kindergeld',
        namen: ('Markus', 'Petra'),
        zeilen: _zeilen,
      ),
    );
    expect(_koepfe(tester), ['Position', 'Markus', 'Petra', 'Haushalt', 'Hinweis']);
    expect(_werte(tester), [
      ['7.651,00 €', '120,00 €', '7.771,00 €'],
      ['7.922,67 €', '130,00 €', '8.052,67 €'],
    ]);
    expect(find.text('Haushalt'), findsOneWidget);
    expect(find.text('120,00 €'), findsOneWidget);
  });

  testWidgets('die dritte Wertspalte trägt die eigene Überschrift', (tester) async {
    await _zeige(
      tester,
      const Personentabelle(
        titel: 'Steuerberechnung',
        zusammenfassung: '1 Kind mit Kindergeld',
        namen: ('Markus', 'Petra'),
        zeilen: _zeilen,
        summentitel: 'Summe',
      ),
    );
    expect(_koepfe(tester), ['Position', 'Markus', 'Petra', 'Summe', 'Hinweis']);
    expect(find.text('Summe'), findsOneWidget);
    expect(find.text('Haushalt'), findsNothing);
    // Nur die Überschrift ändert sich: Breite und betonte Schrift bleiben.
    final spalte = tester.widget<Wertetabelle>(find.byType(Wertetabelle)).spalten.last;
    expect(spalte.breite, 124);
    expect(spalte.betont, isTrue);
  });

  testWidgets('ohne Person 2 entfallen ihre Spalte und ihr Wert in jeder Zeile', (tester) async {
    await _zeige(
      tester,
      const Personentabelle(
        titel: 'Steuerberechnung',
        zusammenfassung: 'Eine Person',
        namen: ('Markus', 'Petra'),
        zeilen: _zeilen,
        ohnePerson2: true,
      ),
    );
    expect(_koepfe(tester), ['Position', 'Markus', 'Haushalt', 'Hinweis']);
    expect(_werte(tester), [
      ['7.651,00 €', '7.771,00 €'],
      ['7.922,67 €', '8.052,67 €'],
    ]);
    expect(find.text('Petra'), findsNothing);
    expect(find.text('120,00 €'), findsNothing);
    expect(find.text('130,00 €'), findsNothing);
    // Der Betrag des Haushalts steht unter seiner Überschrift.
    expect(
      tester.getTopRight(find.text('7.771,00 €')).dx,
      moreOrLessEquals(tester.getTopRight(find.text('Haushalt')).dx, epsilon: 1),
    );
  });

  testWidgets('nur eine gekürzte Position trägt den ganzen Text als Tooltip', (tester) async {
    const lang = 'Voraussichtliche Erstattung (+) / Nachzahlung (–) nach allen Abzügen und '
        'Freibeträgen beider Personen';
    await _zeige(
      tester,
      const Personentabelle(
        titel: 'Steuerberechnung',
        zusammenfassung: 'Zwei Erklärungen',
        namen: ('Markus', 'Petra'),
        zeilen: [
          ..._zeilen,
          Personenzeile(lang, haushalt: '1,00 €'),
          Personenzeile(lang, haushalt: '2,00 €', summe: true),
        ],
      ),
    );
    // In normaler wie in betonter Schrift, und jede Zeile bleibt 40 hoch.
    expect(tooltipMit(lang), findsNWidgets(2));
    expect(find.byType(Tooltip), findsNWidgets(2));
    double mitte(String wert) => tester.getCenter(find.text(wert)).dy;
    expect(mitte('1,00 €') - mitte('8.052,67 €'), moreOrLessEquals(40, epsilon: 0.5));
    expect(mitte('2,00 €') - mitte('1,00 €'), moreOrLessEquals(40, epsilon: 0.5));
  });
}
