import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontotexte.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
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

  testWidgets('Kennzahlen mit allen Typen', (tester) async {
    await starteApp(tester, vorbereiten: _alleTypen);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();

    // Erstattungen mindern die Ausgaben, die Umbuchungen über 500 und 200 zählen nicht.
    expect(
      find.text('November 2026 · Einnahmen ${euro(4105)} · Ausgaben ${euro(1315.25)} · '
          'Saldo ${euro(2789.75)}'),
      findsOneWidget,
    );

    // Typfilter und Suche ändern die Kennzahlen nicht.
    await tester.tap(find.text('Umbuchungen'));
    await tester.enterText(find.byType(TextField).first, 'tagesgeld');
    await tester.pumpAndSettle();
    expect(find.textContaining('Ausgaben ${euro(1315.25)}'), findsOneWidget);

    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    expect(
      find.text('Oktober 2026 · Einnahmen ${euro(0)} · Ausgaben ${euro(-3.10)} · '
          'Saldo ${euro(3.10)}'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('Typfilter, Chips und Beträge', (tester) async {
    await starteApp(tester, vorbereiten: _alleTypen);
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();

    for (final chip in ['Alle', 'Einnahmen', 'Ausgaben', 'Umbuchungen']) {
      expect(find.widgetWithText(AuswahlChip, chip), findsOneWidget);
    }
    expect(_sichtbar(), _november.map((b) => b.beschreibung).toSet());

    // Der Chip folgt der Wirkung, der Text ist der gespeicherte Typ.
    for (final b in _november) {
      final zeile = find.ancestor(
        of: find.text(b.beschreibung),
        matching: find.byType(InkWell),
      );
      final chip = tester.widget<StatusChip>(
        find.descendant(of: zeile.first, matching: find.byType(StatusChip)),
      );
      expect(chip.text, b.typ, reason: b.beschreibung);
      expect(chip.typ, b.chip, reason: b.beschreibung);
    }

    // Eine Erstattung mit Minus, eine Umbuchung gedämpft – nur ihr Betrag.
    expect(find.text(euro(-59.95)), findsOneWidget);
    expect(find.text(euro(-3.10)), findsOneWidget);
    expect(_farbe(tester, euro(500)), AppFarben.textSekundaer);
    expect(_farbe(tester, euro(200)), AppFarben.textSekundaer);
    expect(_farbe(tester, 'Übertrag auf Tagesgeld'), AppFarben.textPrimaer);
    expect(_farbe(tester, euro(-59.95)), AppFarben.textPrimaer);
    expect(_farbe(tester, euro(86.40)), AppFarben.textPrimaer);
    expect(find.text(euro(-59.95).replaceAll('-', '−')), findsNothing);

    await tester.tap(find.text('Ausgaben'));
    await tester.pumpAndSettle();
    expect(_sichtbar(), {
      'Supermarkt Musterstadt',
      'Rücksendung Sporthaus Beispiel',
      'Sporthaus Beispiel',
      'Pfand Getränkemarkt',
      'Tankstelle Musterweg',
      'Miete Wohnung Lindenstraße',
    });
    // Die Zeilen ergeben mit ihren Vorzeichen die Kennzahl „Ausgaben“ im Kopf.
    final betraege = [
      for (final b in _november)
        if (find.text(b.beschreibung).evaluate().isNotEmpty)
          b.betrag * buchungswirkung(b.typ).ausgabenfaktor,
    ];
    expect(betraege.fold(0.0, (a, b) => a + b), closeTo(1315.25, 0.001));
    expect(find.textContaining('Ausgaben ${euro(1315.25)}'), findsOneWidget);

    await tester.tap(find.text('Einnahmen'));
    await tester.pumpAndSettle();
    expect(_sichtbar(), {'Gehalt Muster GmbH', 'Kindergeld'});

    await tester.tap(find.text('Umbuchungen'));
    await tester.pumpAndSettle();
    expect(_sichtbar(), {'Übertrag auf Tagesgeld', 'Übertrag vom Tagesgeld'});

    // Im Oktober gibt es nur die Erstattung.
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    expect(find.text('Keine Buchungen in diesem Zeitraum.'), findsOneWidget);
    expect(find.widgetWithText(AuswahlChip, 'Umbuchungen'), findsOneWidget);

    // Die Suche sieht nur Beschreibung und Kategorie, nicht den Typ.
    await tester.tap(find.byTooltip('Weiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alle'));
    await tester.enterText(find.byType(TextField).first, 'Erstattung');
    await tester.pumpAndSettle();
    expect(_sichtbar(), isEmpty);
    expect(find.text('Keine Buchungen in diesem Zeitraum.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'umbuchung');
    await tester.pumpAndSettle();
    expect(_sichtbar(), {'Übertrag auf Tagesgeld', 'Übertrag vom Tagesgeld'});
    await beendeApp(tester);
  });

  testWidgets('unbekannter Typ', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _eintragen(db, 30, 'Gutschrift Bonusprogramm', 'Sonstiges', 'Bonus', 15);
      await _eintragen(db, 25, 'Supermarkt Musterstadt', 'Lebensmittel', buchungstypAusgabe,
          86.40);
    });
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();

    final chip = tester.widget<StatusChip>(find.widgetWithText(StatusChip, 'Bonus'));
    expect(chip.typ, StatusTyp.warnung);
    // Ein unbekannter Typ zählt wie eine Ausgabe.
    expect(find.textContaining('Ausgaben ${euro(101.40)}'), findsOneWidget);
    expect(_farbe(tester, euro(15)), AppFarben.textPrimaer);

    await tester.tap(find.text('Ausgaben'));
    await tester.pumpAndSettle();
    expect(_sichtbar(), {'Gutschrift Bonusprogramm', 'Supermarkt Musterstadt'});

    await tester.tap(find.text('Einnahmen'));
    await tester.pumpAndSettle();
    expect(_sichtbar(), isEmpty);
    await beendeApp(tester);
  });

  testWidgets('Spalte Typ ist 160 breit', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await _eintragen(db, 25, 'Supermarkt Musterstadt', 'Lebensmittel', buchungstypAusgabe,
          86.40);
    });
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();

    // 160 für den Typ, 16 Spaltenabstand, 120 für den Betrag.
    expect(
      tester.getTopRight(find.text('Betrag')).dx - tester.getTopLeft(find.text('Typ')).dx,
      296,
    );
    await beendeApp(tester);
  });

  testWidgets('im Jahresmodus zurückgeblättert folgt die Vorgabe dem Jahreswechsel',
      (tester) async {
    var jetzt = DateTime(2026, 12, 31, 23, 59, 30);
    await starteApp(
      tester,
      vorbereiten: (db) => _eintragen(
          db, 25, 'Supermarkt Musterstadt', 'Lebensmittel', buchungstypAusgabe, 86.40),
      uhr: () => jetzt,
    );
    await _oeffneHaushaltsbuch(tester);
    await tester.tap(find.text('Ganzes Jahr'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Zurück'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2025 · Einnahmen'), findsOneWidget);
    await tester.tap(find.byTooltip('Weiter'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026 · Einnahmen'), findsOneWidget);

    jetzt = DateTime(2027, 1, 1, 0, 0, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();

    // Die Ansicht bleibt beim gezeigten Jahr; die Vorgabe ist der neue Tag.
    expect(find.textContaining('2026 · Einnahmen'), findsOneWidget);
    await tester.tap(find.text('Neue Buchung').first);
    await tester.pumpAndSettle();
    expect(_datumImDialog(tester), '01.01.2027');
    await beendeApp(tester);
  });

  testWidgets('der Knopf „Konten“ öffnet die Kontenliste, „Haushaltsbuch“ führt zurück',
      (tester) async {
    await starteApp(tester);
    await _oeffneHaushaltsbuch(tester);

    // Auch im Leerzustand und mit einem Konto steht „Konten“ vor „Kontoimport“.
    expect(find.text('Noch keine Buchungen'), findsOneWidget);
    final konten = find.widgetWithText(OutlinedButton, 'Konten');
    expect(konten, findsOneWidget);
    expect(
      tester.getTopLeft(konten).dx,
      lessThan(tester.getTopLeft(find.widgetWithText(OutlinedButton, 'Kontoimport')).dx),
    );
    final icon = tester.widget<Icon>(find.descendant(of: konten, matching: find.byType(Icon)));
    expect((icon.icon, icon.size), (Icons.account_balance_outlined, 20));

    await tester.tap(konten);
    await tester.pumpAndSettle();
    expect(find.text('Girokonto · Gemeinsam · Hauptkonto'), findsOneWidget);
    expect(find.text(umstellungskontoText('Girokonto')), findsOneWidget);
    expect(find.text('Noch keine Buchungen'), findsNothing);

    await tester.tap(find.widgetWithText(TextButton, 'Haushaltsbuch'));
    await tester.pumpAndSettle();
    expect(find.text('Noch keine Buchungen'), findsOneWidget);
    expect(konten, findsOneWidget);
    await beendeApp(tester);
  });
}

String _datumImDialog(WidgetTester tester) =>
    tester.widget<TextFormField>(_feld('Datum')).controller!.text;

/// Eine Buchung am [tag] des Monats [monat] 2026.
Future<void> _eintragen(AppDatenbank db, int tag, String beschreibung, String kategorie,
        String typ, double betrag, {int monat = 11}) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: DateTime.utc(2026, monat, tag),
          beschreibung: beschreibung,
          kategorie: kategorie,
          typ: typ,
          betrag: betrag,
        ));

typedef _Beispiel = ({
  int tag,
  String beschreibung,
  String kategorie,
  String typ,
  double betrag,
  StatusTyp chip,
});

/// Zehn Buchungen im November 2026 mit allen bekannten Typen.
const List<_Beispiel> _november = [
  (
    tag: 28,
    beschreibung: 'Übertrag auf Tagesgeld',
    kategorie: buchungskategorieUmbuchung,
    typ: buchungstypUmbuchungAbgang,
    betrag: 500,
    chip: StatusTyp.neutral,
  ),
  (
    tag: 27,
    beschreibung: 'Gehalt Muster GmbH',
    kategorie: 'Gehalt',
    typ: buchungstypEinnahme,
    betrag: 3850,
    chip: StatusTyp.positiv,
  ),
  (
    tag: 25,
    beschreibung: 'Supermarkt Musterstadt',
    kategorie: 'Lebensmittel',
    typ: buchungstypAusgabe,
    betrag: 86.40,
    chip: StatusTyp.neutral,
  ),
  (
    tag: 21,
    beschreibung: 'Rücksendung Sporthaus Beispiel',
    kategorie: 'Freizeit & Urlaub',
    typ: buchungstypErstattung,
    betrag: 59.95,
    chip: StatusTyp.info,
  ),
  (
    tag: 18,
    beschreibung: 'Sporthaus Beispiel',
    kategorie: 'Freizeit & Urlaub',
    typ: buchungstypAusgabe,
    betrag: 129.90,
    chip: StatusTyp.neutral,
  ),
  (
    tag: 15,
    beschreibung: 'Übertrag vom Tagesgeld',
    kategorie: buchungskategorieUmbuchung,
    typ: buchungstypUmbuchungZugang,
    betrag: 200,
    chip: StatusTyp.neutral,
  ),
  (
    tag: 12,
    beschreibung: 'Pfand Getränkemarkt',
    kategorie: 'Lebensmittel',
    typ: buchungstypErstattung,
    betrag: 3.10,
    chip: StatusTyp.info,
  ),
  (
    tag: 5,
    beschreibung: 'Tankstelle Musterweg',
    kategorie: 'Mobilität',
    typ: buchungstypAusgabe,
    betrag: 62,
    chip: StatusTyp.neutral,
  ),
  (
    tag: 3,
    beschreibung: 'Miete Wohnung Lindenstraße',
    kategorie: 'Wohnen',
    typ: buchungstypAusgabe,
    betrag: 1100,
    chip: StatusTyp.neutral,
  ),
  (
    tag: 1,
    beschreibung: 'Kindergeld',
    kategorie: 'Kindergeld & Zuschüsse',
    typ: buchungstypEinnahme,
    betrag: 255,
    chip: StatusTyp.positiv,
  ),
];

/// Die zehn Novemberbuchungen und im Oktober nur eine Erstattung über 3,10.
Future<void> _alleTypen(AppDatenbank db) async {
  for (final b in _november) {
    await _eintragen(db, b.tag, b.beschreibung, b.kategorie, b.typ, b.betrag);
  }
  await _eintragen(db, 9, 'Flaschenpfand Wochenmarkt', 'Lebensmittel', buchungstypErstattung,
      3.10, monat: 10);
}

/// Die Beschreibungen der sichtbaren Zeilen.
Set<String> _sichtbar() => {
      for (final b in [
        ..._november.map((b) => b.beschreibung),
        'Flaschenpfand Wochenmarkt',
        'Gutschrift Bonusprogramm',
      ])
        if (find.text(b).evaluate().isNotEmpty) b,
    };

Color? _farbe(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;
