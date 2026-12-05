import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
  await _tippe(tester, find.text('Einstellungen'));
  if (bereich != null) await _tippe(tester, _chip(bereich));
}

/// Trägt [wert] in das Feld [bezeichnung] ein und speichert den Dialog.
Future<void> _speichere(WidgetTester tester, String bezeichnung, String wert) async {
  await tester.enterText(_feld(bezeichnung), wert);
  await _tippe(tester, find.text('Speichern'));
}

void main() {
  testWidgets('zeigt die Vorgaben; eine neue Warnfrist wirkt auf das Dashboard', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    expect(find.text('2026'), findsOneWidget);
    expect(find.text(euro(2500)), findsOneWidget);
    expect(find.text(euro(500)), findsOneWidget);
    expect(find.text('60 Tage'), findsOneWidget);
    expect(find.text('7 Tage'), findsOneWidget);
    expect(find.text('24 Monate'), findsOneWidget);

    await _tippe(tester, find.text('Warnfrist Kündigung'));
    await _speichere(tester, 'Warnfrist Kündigung', 'bald');
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await _speichere(tester, 'Warnfrist Kündigung', '400');
    expect(find.text('Wert zwischen 0 und 365'), findsOneWidget);
    await _speichere(tester, 'Warnfrist Kündigung', '60,5');
    expect(find.text('Bitte eine ganze Zahl angeben'), findsOneWidget);
    await _speichere(tester, 'Warnfrist Kündigung', '90');
    expect(find.text('90 Tage'), findsOneWidget);

    // Mit 90 Tagen fällt auch das Fitnessstudio (87 Tage) unter die Warnung.
    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Kündigungsfristen in den nächsten 90 Tagen'), findsOneWidget);
    expect(find.text('3 Verträge'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die angenommene Inflation wirkt auf die Mehrjahresübersicht', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);
    expect(find.text(prozent(0.022, nachkommastellen: 1)), findsOneWidget);

    await _tippe(tester, find.text('Inflation (Annahme)'));
    await _speichere(tester, 'Inflation (Annahme)', '30');
    expect(find.text('Wert zwischen -5 und 25'), findsOneWidget);
    await _speichere(tester, 'Inflation (Annahme)', '3,5');
    expect(find.text(prozent(0.035, nachkommastellen: 1)), findsOneWidget);

    await _tippe(tester, find.text('Jahresabschluss'));
    await _tippe(tester, _chip('Mehrjahresübersicht'));
    expect(find.text(prozent(0.035, nachkommastellen: 2)), findsOneWidget);
    // Die Einnahmen wachsen um 3,73 % pro Jahr, real bleiben davon 0,22 %.
    expect(find.text(prozent(1.0372866 / 1.035 - 1, nachkommastellen: 2)), findsOneWidget);
    expect(prozent(1.0372866 / 1.035 - 1, nachkommastellen: 2), startsWith('0,22'));
    await beendeApp(tester);
  });

  testWidgets('Planjahr, Anfangssaldo und Sparziel steuern Jahresplan und Dashboard',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester);

    await _tippe(tester, find.text('Sparziel pro Monat'));
    await _speichere(tester, 'Sparziel pro Monat', '3.000');
    expect(find.text(euro(3000)), findsOneWidget);
    await _tippe(tester, find.text('Dashboard'));
    // Frei verfügbar sind 2.642,10 € – weniger als das neue Ziel.
    expect(find.text('Sparziel ${euroGanz(3000)} verfehlt'), findsOneWidget);

    await _oeffne(tester);
    await _tippe(tester, find.text('Anfangssaldo Girokonto'));
    await _speichere(tester, 'Anfangssaldo', '4.000');
    expect(find.text(euro(4000)), findsOneWidget);

    await _tippe(tester, find.text('Planjahr'));
    await _speichere(tester, 'Planjahr', '2027');
    expect(find.text('2027'), findsOneWidget);
    await _tippe(tester, find.text('Jahresplan'));
    expect(find.text('Jahresplan 2027'), findsOneWidget);
    expect(find.textContaining('Anfangssaldo 4.000,00'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Personen lassen sich bearbeiten; der Name erscheint in den Modulen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Personen');

    expect(
      find.text('Person 1 · geboren 20.08.1972 · Arbeitnehmer · Kirchensteuer: Ja'),
      findsOneWidget,
    );
    await _tippe(tester, find.text('Markus'));
    expect(find.text('Person 1 bearbeiten'), findsOneWidget);

    await tester.enterText(_feld('Name'), '');
    await tester.enterText(_feld('Geburtsdatum'), '20.08.2030');
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);

    await tester.enterText(_feld('Name'), 'Max');
    await tester.enterText(_feld('Geburtsdatum'), '21.08.1971');
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<bool>, 'Kirchensteuer'));
    await _tippe(tester, find.text('Nein').last);
    await _tippe(tester, find.widgetWithText(DropdownButtonFormField<String>, 'Status'));
    await _tippe(tester, find.text('Rentner').last);
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('Max'), findsOneWidget);
    expect(
      find.text('Person 1 · geboren 21.08.1971 · Rentner · Kirchensteuer: Nein'),
      findsOneWidget,
    );
    expect(find.text('Petra'), findsOneWidget);

    await _tippe(tester, find.text('Dashboard'));
    expect(find.text('Kredite: Ausgleich zwischen Max und Petra'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Kategorien anlegen, umbenennen und löschen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Auswahllisten');

    expect(find.text('Kategorien Einnahmen'), findsOneWidget);
    expect(find.text('Kategorien Ausgaben'), findsOneWidget);

    // Neu in der Liste der Ausgaben (zweite Karte).
    await _tippe(tester, find.text('Neue Kategorie').last);
    await _speichere(tester, 'Bezeichnung', 'Wohnen');
    expect(find.text('Diese Kategorie gibt es schon'), findsOneWidget);
    await _speichere(tester, 'Bezeichnung', 'Haustier');
    expect(find.text('Haustier'), findsOneWidget);

    // Unbenutzt: lässt sich löschen.
    await _tippe(tester, find.text('Haustier'));
    expect(find.text('Wird noch nicht verwendet.'), findsOneWidget);
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Kategorie löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Haustier'), findsNothing);

    // Benutzt: nur umbenennen, die Einträge ziehen mit.
    await _tippe(tester, find.text('Energie'));
    expect(find.textContaining('mit umbenannt'), findsOneWidget);
    expect(find.text('Löschen'), findsNothing);
    await _speichere(tester, 'Bezeichnung', 'Strom & Wärme');
    expect(find.text('Energie'), findsNothing);
    expect(find.text('Strom & Wärme'), findsOneWidget);

    await _tippe(tester, find.text('Verträge'));
    // Der Stromvertrag trägt jetzt die umbenannte Kategorie.
    expect(find.text('Strom & Wärme'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Steuerparameter: ein neuer Stand gilt ab seinem Jahr', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffne(tester, 'Steuerparameter');

    expect(find.textContaining('Stand für das Planjahr 2026'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'grundfrei');
    await tester.pumpAndSettle();
    expect(find.text('Grundfreibetrag'), findsOneWidget);
    expect(find.text(euroGanz(12348)), findsOneWidget);

    await _tippe(tester, find.text('Grundfreibetrag'));
    expect(find.textContaining('bisher ${euroGanz(12348)} seit 2026'), findsOneWidget);
    // Nur ein Stand vorhanden: Er lässt sich nicht löschen.
    expect(find.textContaining('löschen'), findsNothing);
    await tester.enterText(_feld('Gültig ab Jahr'), '27');
    await _speichere(tester, 'Wert', 'viel');
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    expect(find.text('Jahr von 2000 bis 2100'), findsOneWidget);
    await tester.enterText(_feld('Gültig ab Jahr'), '2027');
    await _speichere(tester, 'Wert', '12.600');

    // Für 2026 gilt weiter der alte Stand.
    expect(find.text(euroGanz(12348)), findsOneWidget);

    await _tippe(tester, _chip('Allgemein'));
    await _tippe(tester, find.text('Planjahr'));
    await _speichere(tester, 'Planjahr', '2027');
    await _tippe(tester, _chip('Steuerparameter'));
    expect(find.text(euroGanz(12600)), findsOneWidget);
    expect(find.text('2027'), findsOneWidget);

    await _tippe(tester, find.text('Grundfreibetrag'));
    await _tippe(tester, find.text('Stand 2027 löschen'));
    expect(find.text(euroGanz(12348)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Prozentwerte werden als Prozent gezeigt und eingegeben', (tester) async {
    final db = await starteApp(tester);
    await _oeffne(tester, 'Steuerparameter');

    await tester.enterText(find.byType(TextField).first, 'KV allgemeiner');
    await tester.pumpAndSettle();
    expect(find.text('14,6\u00A0%'), findsOneWidget);

    await _tippe(tester, find.text('KV allgemeiner Beitragssatz'));
    expect(tester.widget<TextFormField>(_feld('Wert')).controller!.text, '14,6');
    await _speichere(tester, 'Wert', '14,75');
    expect(find.text('14,75\u00A0%'), findsOneWidget);

    final satz = await tester.runAsync(() => db.parametersatz(DateTime.now().year));
    expect(satz!.wert('P_KV'), closeTo(0.1475, 1e-12));

    await tester.enterText(find.byType(TextField).first, 'gibt es nicht');
    await tester.pumpAndSettle();
    expect(find.text('Kein Parameter passt zur Suche.'), findsOneWidget);
    await beendeApp(tester);
  });
}
