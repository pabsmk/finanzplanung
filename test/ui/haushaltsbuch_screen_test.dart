import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchung_dialog.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontotexte.dart';
import 'package:finanzplanung/ui/steuer/beleg_aus_zahlung.dart';
import 'package:finanzplanung/ui/steuer/steuer_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/kontofilter.dart';
import 'package:finanzplanung/ui/widgets/listenausgabe.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffneHaushaltsbuch(WidgetTester tester) async {
  await tester.tap(find.text('Haushaltsbuch'));
  await tester.pumpAndSettle();
}

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.tap(ziel);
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

  group('Als CSV speichern und Kopieren', () {
    late List<({String name, String text, String titel})> dateien;
    late List<String> kopiert;

    /// Startet mit einem Speicherdialog und einer Zwischenablage, die sich
    /// merken, was sie bekommen, und öffnet das Haushaltsbuch im November.
    Future<void> starte(WidgetTester tester, Future<void> Function(AppDatenbank db) daten) async {
      dateien = [];
      kopiert = [];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (aufruf) async {
        if (aufruf.method == 'Clipboard.setData') {
          kopiert.add((aufruf.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await starteApp(tester, vorbereiten: daten, ueberschreiben: [
        ausgabeordnerProvider.overrideWithValue(() async => null),
        speicherdialogProvider.overrideWithValue(({
          required dateiname,
          required inhalt,
          required titel,
          startordner,
        }) async {
          // Drei Bytes Kennung am Anfang, an der Excel UTF-8 erkennt.
          dateien.add((name: dateiname, text: utf8.decode(inhalt.sublist(3)), titel: titel));
          return null;
        }),
      ]);
      await _oeffneHaushaltsbuch(tester);
      await _tippe(tester, find.byTooltip('Zurück'));
    }

    /// Speichert und liefert Dateiname und Zeilen ohne den Kopf.
    Future<(String, List<String>)> speichere(WidgetTester tester) async {
      dateien.clear();
      await _tippe(tester, find.widgetWithText(OutlinedButton, 'Als CSV speichern'));
      expect(dateien.single.titel, 'Buchungen speichern');
      return (
        dateien.single.name,
        const LineSplitter().convert(dateien.single.text).skip(1).toList(),
      );
    }

    /// Die Beschreibungen der Liste von oben nach unten, wie sie dasteht.
    List<String> gezeigt(WidgetTester tester) {
      final tabelle = tester.widget<Datentabelle>(find.byType(Datentabelle));
      final kontext = tester.element(find.byType(Datentabelle));
      return [
        for (var i = 0; i < tabelle.zeilen; i++)
          switch (tabelle.zellen(kontext, i)[1]) {
            final Text t => t.data!,
            final Column c => (c.children.first as Text).data!,
            _ => throw StateError('unerwartete Zelle'),
          },
      ];
    }

    testWidgets('die Datei enthält genau die gezeigten Buchungen in ihrer Reihenfolge',
        (tester) async {
      await starte(tester, _alleTypen);
      Future<void> pruefe(String name, int anzahl) async {
        final (datei, zeilen) = await speichere(tester);
        expect(datei, name);
        expect([for (final z in zeilen) z.split(';')[1].replaceAll('"', '')], gezeigt(tester));
        expect(zeilen, hasLength(anzahl));
      }

      await pruefe('Haushaltsbuch 2026-11.csv', 10);
      expect(const LineSplitter().convert(dateien.single.text).first,
          'Datum;Beschreibung;Kategorie;Typ;Betrag');
      // Eine Erstattung steht mit Minus wie in der Liste, eine Umbuchung ohne.
      expect(dateien.single.text, contains('Erstattung;-59,95'));
      expect(dateien.single.text, contains('Umbuchung (Abgang);500,00'));

      await _tippe(tester, find.text('Ausgaben'));
      await pruefe('Haushaltsbuch 2026-11 Auswahl.csv', 6);
      await _tippe(tester, find.text('Alle'));
      await tester.enterText(find.byType(TextField).first, 'sporthaus');
      await tester.pumpAndSettle();
      await pruefe('Haushaltsbuch 2026-11 Auswahl.csv', 2);
      // Leerzeichen allein sind keine Suche.
      await tester.enterText(find.byType(TextField).first, '  ');
      await tester.pumpAndSettle();
      await pruefe('Haushaltsbuch 2026-11.csv', 10);
      await _tippe(tester, find.text('Ganzes Jahr'));
      await pruefe('Haushaltsbuch 2026.csv', 11);

      await _tippe(tester, find.widgetWithText(OutlinedButton, 'Kopieren'));
      expect(const LineSplitter().convert(kopiert.single), hasLength(12));
      expect(find.text('11 Buchungen kopiert. Füge sie zum Beispiel in Excel ein.'),
          findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ab zwei Konten mit Konto und Gegenkonto, der Kontofilter gilt', (tester) async {
      await starte(tester, (db) async {
        final tagesgeld = await db.into(db.konten).insert(
              KontenCompanion.insert(name: 'Tagesgeld', art: kontoartTagesgeld),
            );
        await _alleTypen(db);
        await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 2),
              beschreibung: 'Zinsen',
              kategorie: 'Kapitalerträge',
              typ: buchungstypEinnahme,
              betrag: 7,
              kontoId: Value(tagesgeld),
              gegenkontoId: const Value(1),
            ));
      });
      var (name, zeilen) = await speichere(tester);
      expect((name, zeilen.length), ('Haushaltsbuch 2026-11.csv', 11));
      expect(const LineSplitter().convert(dateien.single.text).first,
          'Datum;Beschreibung;Konto;Gegenkonto;Kategorie;Typ;Betrag');
      // Eine Buchung ohne Konto steht auf dem aus der Umstellung.
      expect(zeilen.first, contains(';Girokonto;;'));

      await _tippe(tester, find.byType(Kontofilter));
      await _tippe(tester, find.widgetWithText(MenuItemButton, 'Tagesgeld'));
      (name, zeilen) = await speichere(tester);
      expect(name, 'Haushaltsbuch 2026-11 Auswahl.csv');
      expect(zeilen, ['02.11.2026;Zinsen;Tagesgeld;Girokonto;Kapitalerträge;Einnahme;7,00']);
      await beendeApp(tester);
    });

    testWidgets('die Tooltips nennen Anzahl und Lücke, ohne Treffer sind beide gesperrt',
        (tester) async {
      await starte(tester, _alleTypen);
      const ohne = 'Zahlungen auf Verträge und Kredite sind nicht dabei.';
      Listenausgabe ausgabe() => tester.widget<Listenausgabe>(find.byType(Listenausgabe));
      expect(ausgabe().csvTooltip,
          'Die 10 angezeigten Buchungen. $ohne Die Datei ist nicht verschlüsselt.');
      expect(ausgabe().kopierenTooltip,
          'Die 10 angezeigten Buchungen in die Zwischenablage. $ohne');
      await tester.enterText(find.byType(TextField).first, 'Kindergeld');
      await tester.pumpAndSettle();
      expect(ausgabe().csvTooltip,
          'Die eine angezeigte Buchung. $ohne Die Datei ist nicht verschlüsselt.');
      expect(ausgabe().kopierenTooltip,
          'Die eine angezeigte Buchung in die Zwischenablage. $ohne');
      await tester.enterText(find.byType(TextField).first, 'Fensterputzer');
      await tester.pumpAndSettle();
      const keine = 'Keine Buchung zum Speichern oder Kopieren.';
      expect((ausgabe().csvTooltip, ausgabe().kopierenTooltip), (keine, keine));
      for (final knopf in ['Als CSV speichern', 'Kopieren']) {
        expect(
          tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, knopf)).onPressed,
          isNull,
        );
      }
      await beendeApp(tester);
    });

    testWidgets('viele Buchungen stehen mit Tausenderpunkt da', (tester) async {
      await starte(
        tester,
        (db) => db.batch((b) => b.insertAll(db.buchungen, [
              for (var i = 0; i < 1204; i++)
                BuchungenCompanion.insert(
                  datum: DateTime.utc(2026, 11, 1 + i % 30),
                  beschreibung: 'Einkauf $i',
                  kategorie: 'Lebensmittel',
                  typ: buchungstypAusgabe,
                  betrag: 1,
                ),
            ])),
      );
      expect(tester.widget<Listenausgabe>(find.byType(Listenausgabe)).csvTooltip,
          startsWith('Die 1.204 angezeigten Buchungen. '));
      await beendeApp(tester);
    });

    testWidgets('ohne Buchungen keine Knöpfe', (tester) async {
      await starteApp(tester);
      await _oeffneHaushaltsbuch(tester);
      expect(find.byType(Listenausgabe), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('im kleinsten Fenster stehen die Knöpfe ganz da', (tester) async {
      await starte(tester, _alleTypen);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final csv = tester.getRect(find.widgetWithText(OutlinedButton, 'Als CSV speichern'));
      final kopieren = tester.getRect(find.widgetWithText(OutlinedButton, 'Kopieren'));
      expect(csv.top, kopieren.top);
      expect(kopieren.left - csv.right, 8);
      expect(kopieren.right, lessThanOrEqualTo(1100 - 24));
      await beendeApp(tester);
    });
  });

  group('Kennzeichen „Steuerbeleg“', () {
    Finder zeile(String text) =>
        find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first;
    Finder kennzeichen(String text) =>
        find.descendant(of: zeile(text), matching: find.byType(Belegkennzeichen));

    /// Eine Ausgabe mit Beleg und eine ohne, beide am Stichtag.
    Future<void> daten(AppDatenbank db) async {
      final id = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 12, 2),
            beschreibung: 'Malerarbeiten Flur',
            kategorie: 'Wohnen',
            typ: buchungstypAusgabe,
            betrag: 480,
          ));
      await _eintragen(db, 1, 'Frischmarkt', 'Lebensmittel', buchungstypAusgabe, 64.20,
          monat: 12);
      await _beleg(db, id);
    }

    testWidgets('steht unter der Beschreibung, die Zeile bleibt gleich hoch', (tester) async {
      await starteApp(tester, vorbereiten: daten);
      await _oeffneHaushaltsbuch(tester);
      expect(kennzeichen('Malerarbeiten Flur'), findsOneWidget);
      expect(kennzeichen('Frischmarkt'), findsNothing);
      expect(tester.getSize(zeile('Malerarbeiten Flur')).height,
          tester.getSize(zeile('Frischmarkt')).height);
      final oben = tester.getRect(find.text('Malerarbeiten Flur'));
      final unten = tester.getRect(find.text('Steuerbeleg'));
      expect((unten.left, unten.top), (oben.left, oben.bottom));
      expect(find.byTooltip('Dazu gibt es einen Steuerbeleg vom 02.12.2026 über ${euro(480)}.'),
          findsOneWidget);
      // Kein eigener Klick: Es öffnet sich die Buchung.
      await _tippe(tester, find.text('Steuerbeleg'));
      expect(find.byType(BuchungDialog), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Steuerbeleg öffnen'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('eine lange Beschreibung endet mit „…“, das Kennzeichen steht ganz da',
        (tester) async {
      final lang = 'Malerarbeiten in Flur und Treppenhaus ' * 8;
      await starteApp(tester, vorbereiten: (db) async {
        await daten(db);
        await (db.update(db.buchungen)
              ..where((b) => b.beschreibung.equals('Malerarbeiten Flur')))
            .write(BuchungenCompanion(beschreibung: Value(lang)));
      });
      tester.view.physicalSize = const Size(1100, 700);
      await _oeffneHaushaltsbuch(tester);
      expect(tester.takeException(), isNull);
      expect(tester.renderObject<RenderParagraph>(find.text(lang)).didExceedMaxLines, isTrue);
      expect(kennzeichen(lang), findsOneWidget);
      expect(tester.renderObject<RenderParagraph>(find.text('Steuerbeleg')).didExceedMaxLines,
          isFalse);
      expect(tester.getTopLeft(find.text('Steuerbeleg')),
          tester.getBottomLeft(find.text(lang)));
      await beendeApp(tester);
    });

    testWidgets('eine Umbuchung, die ein Beleg noch nennt, trägt keines', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await daten(db);
        final id = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 12, 2),
              beschreibung: 'Auf Tagesgeld',
              kategorie: buchungskategorieUmbuchung,
              typ: buchungstypUmbuchungAbgang,
              betrag: 480,
            ));
        await _beleg(db, id);
      });
      await _oeffneHaushaltsbuch(tester);
      expect(find.text('Auf Tagesgeld'), findsOneWidget);
      expect(kennzeichen('Auf Tagesgeld'), findsNothing);
      expect(kennzeichen('Malerarbeiten Flur'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('steht neben „Gegenbuchung fehlt“', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await (db.update(db.konten)..where((k) => k.id.equals(1))).write(KontenCompanion(
          anfangsstand: const Value(1000),
          anfangsstandAm: Value(DateTime.utc(2026)),
        ));
        final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
              name: 'Tagesgeld',
              art: kontoartTagesgeld,
              anfangsstand: const Value(0),
              anfangsstandAm: Value(DateTime.utc(2026)),
            ));
        final id = await db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, 2),
              beschreibung: 'Altersvorsorge Beitrag',
              kategorie: 'Sparen & Vorsorge',
              typ: buchungstypAusgabe,
              betrag: 150,
              kontoId: const Value(1),
              gegenkontoId: Value(tagesgeld),
            ));
        await _beleg(db, id);
      });
      tester.view.physicalSize = const Size(1100, 700);
      await _oeffneHaushaltsbuch(tester);
      await _tippe(tester, find.byTooltip('Zurück'));
      expect(kennzeichen('Altersvorsorge Beitrag'), findsOneWidget);
      expect(
        find.descendant(
            of: zeile('Altersvorsorge Beitrag'), matching: find.text('Gegenbuchung fehlt')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await beendeApp(tester);
    });

    for (final (fall, wert) in [
      ('laden', () => const AsyncLoading<Never>()),
      ('nicht lesbar', () => AsyncError<Never>(StateError('kaputt'), StackTrace.empty)),
    ]) {
      testWidgets('Belege $fall: Die Liste steht ohne Kennzeichen da', (tester) async {
        await starteApp(tester, vorbereiten: daten, ueberschreiben: [
          belegquellenProvider.overrideWith((ref) => wert()),
        ]);
        await _oeffneHaushaltsbuch(tester);
        expect(find.text('Malerarbeiten Flur'), findsOneWidget);
        expect(find.byType(Belegkennzeichen), findsNothing);
        await beendeApp(tester);
      });
    }
  });
}

/// Ein Steuerbeleg zur Buchung [buchung].
Future<void> _beleg(AppDatenbank db, int buchung) =>
    db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
          datum: DateTime.utc(2026, 12, 2),
          beschreibung: 'Maler',
          steuerkategorie: 'Handwerkerleistungen (Arbeitskosten)',
          betrag: 480,
          buchungId: Value(buchung),
        ));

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
