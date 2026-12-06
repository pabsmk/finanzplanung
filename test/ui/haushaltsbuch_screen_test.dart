import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffneHaushaltsbuch(WidgetTester tester) async {
  await tester.tap(find.text('Haushaltsbuch'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

void main() {
  testWidgets('zeigt den laufenden Monat und blättert zu den Buchungen der Finanzmappe',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneHaushaltsbuch(tester);

    // Stichtag 03.12.2026: Im Dezember ist in der Mappe noch nichts gebucht.
    expect(find.textContaining('Dezember 2026 · Einnahmen 0,00'), findsOneWidget);
    expect(find.text('Keine Buchungen in diesem Zeitraum.'), findsOneWidget);

    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    // November laut Jahresplan: Ist-Einnahmen 5.359 €; Ausgaben ohne Zahlungen 2.636,55 €.
    expect(find.textContaining('November 2026 · Einnahmen 5.359,00'), findsOneWidget);
    expect(find.textContaining('Ausgaben 2.636,55'), findsOneWidget);
    expect(find.textContaining('Saldo 2.722,45'), findsOneWidget);
    expect(find.text('Miete November'), findsOneWidget);

    await tester.tap(find.text('Ganzes Jahr'));
    await tester.pumpAndSettle();
    // Jahressumme der Ist-Einnahmen im Jahresplan.
    expect(find.textContaining('2026 · Einnahmen 10.718,00'), findsOneWidget);
    expect(find.textContaining('Ausgaben 5.421,33'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Typfilter und Suche schränken die Liste ein, nicht die Summen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Einnahmen'));
    await tester.pumpAndSettle();
    expect(find.text('Miete November'), findsNothing);
    expect(find.text('Gehalt Person 1'), findsOneWidget);
    expect(find.textContaining('Ausgaben 2.636,55'), findsOneWidget);

    await tester.tap(find.text('Alle'));
    await tester.enterText(find.byType(TextField).first, 'wohnen');
    await tester.pumpAndSettle();
    expect(find.text('Miete November'), findsOneWidget);
    expect(find.text('Gehalt Person 1'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('eine neue Buchung zählt in ihrem Monat mit', (tester) async {
    await starteApp(tester);
    await _oeffneHaushaltsbuch(tester);
    expect(find.text('Noch keine Buchungen'), findsOneWidget);

    await tester.tap(find.text('Neue Buchung').first);
    await tester.pumpAndSettle();
    // Vorbelegt mit dem Stichtag und dem Typ Ausgabe.
    expect(find.widgetWithText(TextFormField, '03.12.2026'), findsOneWidget);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Pflichtfeld'), findsNWidgets(2)); // Beschreibung und Kategorie
    expect(find.text('Betrag angeben, z. B. 42,90'), findsOneWidget);

    await tester.enterText(_feld('Beschreibung'), 'Wocheneinkauf');
    await tester.enterText(_feld('Betrag'), '142,30');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await tester.pumpAndSettle();
    // Ausgaben-Kategorien samt „Kreditraten“; Einnahmen-Kategorien fehlen.
    expect(find.text('Kreditraten'), findsWidgets);
    expect(find.text('Gehalt'), findsNothing);
    await tester.tap(find.text('Lebensmittel').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Wocheneinkauf'), findsOneWidget);
    expect(find.textContaining('Dezember 2026 · Einnahmen 0,00'), findsOneWidget);
    expect(find.textContaining('Ausgaben 142,30'), findsOneWidget);
    expect(find.textContaining('Saldo -142,30'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('beim Wechsel des Typs wechseln die Kategorien', (tester) async {
    await starteApp(tester);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.text('Neue Buchung').first);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Typ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Einnahme').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await tester.pumpAndSettle();
    expect(find.text('Gehalt'), findsWidgets);
    expect(find.text('Lebensmittel'), findsNothing);
    await tester.tap(find.text('Gehalt').last);
    await tester.pumpAndSettle();

    await tester.enterText(_feld('Beschreibung'), 'Gehalt Dezember');
    await tester.enterText(_feld('Betrag'), '3.250');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Gehalt Dezember'), findsOneWidget);
    expect(find.text('Einnahme'), findsOneWidget);
    expect(find.textContaining('Einnahmen 3.250,00'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('eine Buchung lässt sich ändern und löschen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Miete November'));
    await tester.pumpAndSettle();
    expect(find.text('Buchung bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Betrag'), '1.200');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    // 50 € mehr als die 1.150 € der Mappe.
    expect(find.textContaining('Ausgaben 2.686,55'), findsOneWidget);

    await tester.tap(find.text('Miete November'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('Buchung löschen?'), findsOneWidget);
    await tester.tap(find.text('Löschen').last);
    await tester.pumpAndSettle();

    expect(find.text('Miete November'), findsNothing);
    expect(find.textContaining('Ausgaben 1.486,55'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein Datum ohne Jahr bekommt das laufende Jahr', (tester) async {
    await starteApp(tester);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.text('Neue Buchung').first);
    await tester.pumpAndSettle();

    await tester.enterText(_feld('Datum'), '5.12.');
    await tester.enterText(_feld('Beschreibung'), 'Wocheneinkauf');
    await tester.enterText(_feld('Betrag'), '42,90');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lebensmittel').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    // Stichtag 03.12.2026: „5.12.“ ist der 05.12.2026.
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Wocheneinkauf'), findsOneWidget);
    expect(find.text('05.12.2026'), findsOneWidget);
    expect(find.textContaining('Ausgaben 42,90'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('beim Verlassen steht das Datum ausgeschrieben da, Unlesbares bleibt stehen',
      (tester) async {
    await starteApp(tester);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.text('Neue Buchung').first);
    await tester.pumpAndSettle();
    String datum() => tester.widget<TextFormField>(_feld('Datum')).controller!.text;

    await tester.enterText(_feld('Datum'), '5.12.');
    await tester.pump();
    expect(datum(), '5.12.'); // Während der Eingabe bleibt die Kurzform stehen.
    await tester.tap(_feld('Beschreibung'));
    await tester.pumpAndSettle();
    expect(datum(), '05.12.2026');

    await tester.enterText(_feld('Datum'), '7.1.27');
    await tester.tap(_feld('Beschreibung'));
    await tester.pumpAndSettle();
    expect(datum(), '07.01.2027');

    await tester.enterText(_feld('Datum'), '5.13.');
    await tester.tap(_feld('Beschreibung'));
    await tester.pumpAndSettle();
    expect(datum(), '5.13.');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Datum als TT.MM.JJJJ'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Enter im Betragsfeld speichert die Buchung', (tester) async {
    await starteApp(tester);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.text('Neue Buchung').first);
    await tester.pumpAndSettle();

    await tester.enterText(_feld('Beschreibung'), 'Wocheneinkauf');
    await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lebensmittel').last);
    await tester.pumpAndSettle();
    await tester.enterText(_feld('Betrag'), '142,30');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Wocheneinkauf'), findsOneWidget);
    expect(find.textContaining('Ausgaben 142,30'), findsOneWidget);
    await beendeApp(tester);
  });

  group('Hinweis, wenn die gespeicherte Buchung nicht im gezeigten Zeitraum steht', () {
    Future<void> eineBuchung(AppDatenbank db) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 12, 5),
              beschreibung: 'Weihnachtsmarkt',
              kategorie: 'Lebensmittel',
              typ: 'Ausgabe',
              betrag: 35,
            ));

    /// Füllt „Neue Buchung“ mit [datum] und speichert.
    Future<void> neueBuchung(WidgetTester tester, String datum) async {
      await tester.tap(find.text('Neue Buchung').first);
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Datum'), datum);
      await tester.enterText(_feld('Beschreibung'), 'Wocheneinkauf');
      await tester.enterText(_feld('Betrag'), '42,90');
      await tester.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Kategorie'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lebensmittel').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
    }

    testWidgets('im Januar in den Dezember geblättert: „30.12.“ steht im Dezember davor',
        (tester) async {
      await starteApp(tester, vorbereiten: eineBuchung, uhr: () => DateTime(2027, 1, 15, 10));
      await _oeffneHaushaltsbuch(tester);
      await tester.tap(find.byTooltip('Zurück'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Dezember 2026 · Einnahmen'), findsOneWidget);

      await neueBuchung(tester, '30.12.');

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Wocheneinkauf'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('im Januar in den Dezember geblättert: ein Datum im neuen Jahr meldet sich',
        (tester) async {
      await starteApp(tester, vorbereiten: eineBuchung, uhr: () => DateTime(2027, 1, 15, 10));
      await _oeffneHaushaltsbuch(tester);
      await tester.tap(find.byTooltip('Zurück'));
      await tester.pumpAndSettle();

      await neueBuchung(tester, '30.12.27');

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Die Buchung steht im Dezember 2027.'), findsOneWidget);
      expect(find.text('Wocheneinkauf'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('eine Buchung im gezeigten Monat meldet nichts', (tester) async {
      await starteApp(tester, vorbereiten: eineBuchung);
      await _oeffneHaushaltsbuch(tester);

      await neueBuchung(tester, '5.12.');
      expect(find.text('Wocheneinkauf'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      // Auch Ändern innerhalb des Monats meldet nichts.
      await tester.tap(find.text('Weihnachtsmarkt'));
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Betrag'), '40');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('eine geänderte Buchung außerhalb des Jahres meldet Monat und Jahr',
        (tester) async {
      await starteApp(tester, vorbereiten: eineBuchung);
      await _oeffneHaushaltsbuch(tester);
      await tester.tap(find.text('Ganzes Jahr'));
      await tester.pumpAndSettle();

      // In einen anderen Monat desselben Jahres: In der Jahresansicht bleibt
      // sie sichtbar.
      await tester.tap(find.text('Weihnachtsmarkt'));
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Datum'), '05.11.2026');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);

      await tester.tap(find.text('Weihnachtsmarkt'));
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Datum'), '3.1.27');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Die Buchung steht im Januar 2027.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Abbrechen und Löschen melden nichts', (tester) async {
      await starteApp(tester, vorbereiten: eineBuchung, uhr: () => DateTime(2027, 1, 15, 10));
      await _oeffneHaushaltsbuch(tester);
      await tester.tap(find.byTooltip('Zurück'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Weihnachtsmarkt'));
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Datum'), '30.12.');
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);

      await tester.tap(find.text('Weihnachtsmarkt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen').last);
      await tester.pumpAndSettle();
      expect(find.text('Weihnachtsmarkt'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await beendeApp(tester);
    });
  });
}
