import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fixtures/finanzmappe.dart';
import 'mappe_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _oeffne(WidgetTester tester, [String? bereich]) async {
  await _tippe(tester, find.text('Zähler & Nebenkosten'));
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

int _status(WidgetTester tester, String text) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == text)
    .length;

void main() {
  final mappe = Finanzmappe.laden();
  final zaehler = mappe.zeilen('tblZaehler');
  double zahl(Object? wert) => (wert as num).toDouble();
  double summe(String spalte) => zaehler.fold(0, (s, z) => s + zahl(z[spalte]));

  testWidgets('zeigt die Zähler der Mappe mit Prognose und Status', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(_kennzahlen(tester), [
      ('Abschläge im Jahr', euro(summe('Abschläge Jahr')), '3 Zähler'),
      ('Kosten laut Prognose', euro(summe('Prognose Jahreskosten')), 'Verbrauch hochgerechnet'),
      ('Erwartetes Ergebnis', euroMitVorzeichen(summe('Prognose Ergebnis')), 'Nachzahlung'),
      ('Nächste Ablesung', '05.01.2027', 'Strom Haushalt'),
    ]);
    // 2.880 € Abschläge gegen 3.066,48 € Kosten: 186,48 € Nachzahlung.
    expect(euroMitVorzeichen(summe('Prognose Ergebnis')), startsWith('-186,48'));

    final strom = zaehler.first;
    expect(find.text('Strom · 1EBZ0100123456'), findsOneWidget);
    expect(find.text('46.585 kWh'), findsOneWidget);
    expect(find.text('am 01.12.2026'), findsNWidgets(3));
    expect(find.text('2.742 kWh'), findsOneWidget);
    expect(find.text(euro(zahl(strom['Prognose Jahreskosten']))), findsOneWidget);
    expect(find.text('Abschläge ${euro(1140)}'), findsOneWidget);
    expect(find.text(euroMitVorzeichen(zahl(strom['Prognose Ergebnis']))), findsOneWidget);
    expect(_status(tester, 'Guthaben erwartet'), 1);
    expect(_status(tester, 'Nachzahlung erwartet'), 2);

    // Verbrauch je Monat mit Jahressumme und Verbrauchskosten.
    expect(find.text('Verbrauch je Monat 2026'), findsOneWidget);
    expect(find.text('Strom Haushalt (kWh)'), findsOneWidget);
    expect(find.text('1.375'), findsOneWidget);
    expect(find.text(euroGanz(440)), findsOneWidget);
    expect(find.text('1.050'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Ablesungen: Verbrauch seit der vorherigen, Filter und neue Ablesung', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Ablesungen');

    // Ablesung vom 01.07.: 208 kWh in 30 Tagen zu 0,32 €.
    expect(find.text('45.418 kWh'), findsOneWidget);
    expect(find.text('208 kWh'), findsOneWidget);
    expect(find.text(euro(66.56)), findsOneWidget);
    expect(find.text('Zählerstand bei Abrechnungsbeginn'), findsWidgets);

    // Nur Gas: Die anderen Namen stehen dann nur noch auf ihren Filtern.
    await _tippe(tester, _chip('Gas Heizung'));
    expect(find.text('Kaltwasser'), findsOneWidget);
    expect(find.text('16.370 m³'), findsOneWidget);
    await _tippe(tester, _chip('Alle Zähler'));

    await _tippe(tester, find.text('Neue Ablesung'));
    expect(find.text('Ablesung erfassen'), findsOneWidget);
    // Vorbelegt mit dem Stichtag und dem ersten Zähler.
    expect(tester.widget<TextFormField>(_feld('Datum')).controller!.text, '03.12.2026');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await tester.enterText(_feld('Zählerstand'), '46.600');
    await _tippe(tester, find.text('Speichern'));

    // 15 kWh in zwei Tagen seit dem 01.12.
    expect(find.text('46.600 kWh'), findsOneWidget);
    expect(find.text('15 kWh'), findsOneWidget);
    expect(find.text('7,5 kWh'), findsOneWidget);
    // Die nächste Ablesung des Stromzählers rückt auf den 07.01.; früher dran ist jetzt Kaltwasser.
    expect(_kennzahlen(tester).last, ('Nächste Ablesung', '05.01.2027', 'Kaltwasser'));

    await _tippe(tester, find.text('Neue Ablesung'));
    await tester.enterText(_feld('Zählerstand'), '46.610');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Für diesen Tag gibt es schon eine Ablesung'), findsOneWidget);
    await _tippe(tester, find.text('Abbrechen'));

    await _tippe(tester, find.text('46.600 kWh'));
    expect(find.text('Ablesung bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('46.600 kWh'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Zähler anlegen und löschen; die Ablesung steht bei den Terminen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Neuer Zähler'));
    await tester.enterText(_feld('Zähler'), 'Kaltwasser');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Diesen Zähler gibt es schon'), findsOneWidget);

    await tester.enterText(_feld('Zähler'), 'Warmwasser');
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Medium'));
    await _tippe(tester, find.text('Wasser').last);
    // Die Einheit folgt dem Medium.
    expect(tester.widget<TextFormField>(_feld('Einheit')).controller!.text, 'm³');
    await tester.enterText(_feld('Abschlag pro Monat'), '20');
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('Warmwasser'), findsOneWidget);
    expect(_status(tester, 'Noch keine Ablesung'), 1);
    expect(_kennzahlen(tester).first,
        ('Abschläge im Jahr', euro(summe('Abschläge Jahr') + 240), '4 Zähler'));

    await _tippe(tester, find.text('Warmwasser'));
    expect(find.text('Zähler bearbeiten'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Zähler löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Warmwasser'), findsNothing);

    await _tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Zählerablesung');
    await tester.pumpAndSettle();
    expect(find.text('Zählerablesung: Strom Haushalt'), findsOneWidget);
    expect(find.text('05.01.2027'), findsNWidgets(3));
    // Ein Klick auf den Termin führt zum Modul.
    await _tippe(tester, find.text('Zählerablesung: Strom Haushalt'));
    expect(find.text('Neuer Zähler'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ohne Zähler: Leerhinweise, keine Ablesung möglich, Nebenkosten leer',
      (tester) async {
    await starteApp(tester);
    await _oeffne(tester);

    expect(find.text('Noch keine Zähler erfasst.'), findsOneWidget);
    expect(_kennzahlen(tester).last, ('Nächste Ablesung', '–', 'noch keine Ablesung erfasst'));
    expect(find.textContaining('Verbrauch je Monat'), findsNothing);

    await _tippe(tester, _chip('Ablesungen'));
    expect(find.text('Noch keine Ablesungen erfasst.'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Neue Ablesung')).onPressed,
      isNull,
    );

    await _tippe(tester, _chip('Nebenkosten'));
    expect(find.text('Noch keine Kostenpositionen'), findsOneWidget);
    expect(find.text('Neue Kostenart'), findsOneWidget);
    await beendeApp(tester);
  });
}
