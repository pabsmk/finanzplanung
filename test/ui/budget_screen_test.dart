import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Öffnet das Budget und blättert vom Dezember (Stichtag) in den November,
/// den Auswertungsmonat der Mappe.
Future<void> _oeffneNovember(WidgetTester tester) async {
  await _tippe(tester, find.text('Budget'));
  expect(find.text('Dezember 2026'), findsWidgets);
  await _tippe(tester, find.byTooltip('Zurück'));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Texte der Status-Chips: zwölf Kategorien und die Summe.
List<String> _status(WidgetTester tester) =>
    [for (final c in tester.widgetList<StatusChip>(find.byType(StatusChip))) c.text];

int _anzahl(WidgetTester tester, String status) => _status(tester).where((s) => s == status).length;

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('budget') as Map<String, dynamic>;
  final summe = soll['summe'] as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();

  testWidgets('zeigt den Soll/Ist-Vergleich der Mappe für November', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneNovember(tester);

    expect(_kennzahlen(tester), [
      ('Budget', euro(zahl(summe['budget'])), 'November 2026'),
      ('Ist-Ausgaben', euro(zahl(summe['ist'])), '${prozent(zahl(soll['genutzt']))} des Budgets'),
      ('Rest', euro(zahl(summe['rest'])), 'noch verfügbar'),
      ('Über Budget', '${soll['ueberBudget']}', 'von 12 Kategorien'),
    ]);
    // 4.360 € Budget, davon 3.526,99 € (81 %) verbraucht.
    expect(prozent(zahl(soll['genutzt'])), startsWith('81'));

    // Energie, Gesundheit & Pflege und Sonstiges liegen über dem Budget,
    // die Kreditraten knapp darunter.
    expect(_anzahl(tester, 'Überschritten'), 3);
    expect(_anzahl(tester, 'Knapp'), 1);
    expect(_anzahl(tester, 'Im Rahmen'), 9);
    expect(_status(tester).last, 'Im Rahmen');

    // Ist aus Buchungen und Zahlungen, z. B. Mobilität 157,60 € und der
    // Stromabschlag von 105 € als Vertragszahlung.
    for (final betrag in [157.6, 483.9, 91.15, 233.9, 105.0]) {
      expect(find.text(euro(betrag)), findsOneWidget, reason: '$betrag');
    }
    // Rest von Sonstiges: 200 € Budget, 233,90 € ausgegeben.
    expect(find.text(euro(-33.9)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Jahrestabelle verteilt die Ist-Ausgaben auf die Monate', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneNovember(tester);

    expect(find.text('Ist-Ausgaben je Kategorie und Monat 2026'), findsOneWidget);
    final gesamt = (soll['matrix'] as List).cast<Map<String, dynamic>>().last;
    // Summenzeile: Oktober, November, Dezember, Jahr und Durchschnitt.
    final monate = (gesamt['monate'] as List).cast<num>();
    for (final wert in [monate[9], monate[10], gesamt['summe'], gesamt['durchschnitt']]) {
      expect(find.text(betragGanz(zahl(wert))), findsOneWidget, reason: '$wert');
    }
    expect(betragGanz(zahl(gesamt['summe'])), '8.093');
    await beendeApp(tester);
  });

  testWidgets('ein geändertes Budget wirkt auf Status und Kennzahlen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneNovember(tester);

    await _tippe(tester, find.text('Energie').first);
    expect(find.text('Budget für Energie'), findsOneWidget);
    expect(find.textContaining('Laut Plan fallen im Monat'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Monatsbudget'), '-5');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Wert zwischen 0 und 1.000.000'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Monatsbudget'), '120');
    await _tippe(tester, find.text('Speichern'));

    // 105 € von 120 €: wieder im Rahmen.
    expect(_anzahl(tester, 'Überschritten'), 2);
    expect(_kennzahlen(tester)[0].$2, euro(zahl(summe['budget']) + 20));
    expect(_kennzahlen(tester)[3].$2, '2');

    await _tippe(tester, find.text('Energie').first);
    await tester.enterText(find.widgetWithText(TextFormField, 'Monatsbudget'), '0');
    await _tippe(tester, find.text('Speichern'));
    expect(_anzahl(tester, 'Kein Budget'), 1);
    await beendeApp(tester);
  });

  testWidgets('ohne Budgets steht jede Kategorie auf „Kein Budget“', (tester) async {
    await starteApp(tester);
    await _tippe(tester, find.text('Budget'));

    final kennzahlen = _kennzahlen(tester);
    expect(kennzahlen[0], ('Budget', euro(0), 'Dezember 2026'));
    expect(kennzahlen[1].$3, 'kein Budget festgelegt');
    expect(kennzahlen[3], ('Über Budget', '0', 'von 12 Kategorien'));
    // Elf Kategorien der Liste, die Kreditraten und die Summe.
    expect(_status(tester), List.filled(13, 'Kein Budget'));
    await beendeApp(tester);
  });
}
