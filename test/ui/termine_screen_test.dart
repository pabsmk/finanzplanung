import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mappe_daten.dart';
import 'test_app.dart';

Future<void> _oeffneTermine(WidgetTester tester) async {
  await tester.tap(find.text('Termine & Fristen'));
  await tester.pumpAndSettle();
}

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

/// Bezeichnung, Wert und Zusatz der vier Kennzahlen.
List<(String, String, String)> _kennzahlen(WidgetTester tester) => [
      for (final k in tester.widgetList<KpiKarte>(find.byType(KpiKarte)))
        (k.bezeichnung, k.wert, k.zusatz),
    ];

/// Jede Tabellenzeile trägt genau einen Status-Chip.
Finder get _zeilen => find.byType(StatusChip);

void main() {
  testWidgets('sammelt die Fristen der Finanzmappe aus allen umgesetzten Modulen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneTermine(tester);

    // 8 Kündigungsfristen, 3 Zählerablesungen, 2 letzte Raten, 3 Sparziele,
    // 5 Abrechnungen, 5 eigene Termine, die Einwendungsfrist der Nebenkosten
    // und die Abgabefrist der Steuererklärung.
    expect(find.textContaining('28 Termine und Fristen'), findsOneWidget);
    expect(_kennzahlen(tester), [
      ('Dringend', '5', 'davon 1 überfällig'),
      ('Bald', '7', 'in 31 bis 90 Tagen'),
      ('Geplant', '16', 'später als 90 Tage'),
      ('Nächster Termin', '31.12.2026', 'Kündigungsfrist: Internet & Festnetz'),
    ]);

    // Die Nachzahlung vom 14.11. ist seit 19 Tagen fällig.
    expect(find.text('Abrechnung: Nebenkostenabrechnung'), findsOneWidget);
    expect(find.text('vor 19 Tagen'), findsOneWidget);
    expect(find.text('Überfällig'), findsOneWidget);
    // Vier Termine am 31.12.: zwei Kündigungsfristen und zwei eigene.
    expect(find.text('in 28 Tagen'), findsNWidgets(4));
    expect(find.text('Freistellungsauftrag & Sparer-Pauschbetrag prüfen'), findsOneWidget);
    // Die nicht berücksichtigte Abrechnung und der gekündigte Vertrag fehlen.
    expect(find.textContaining('Kfz-Steuer-Nachforderung'), findsNothing);
    expect(find.textContaining('Zeitschriften-Abo'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('Filter und Suche grenzen die Liste ein', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneTermine(tester);

    await _tippe(tester, _chip('Dringend'));
    expect(_zeilen, findsNWidgets(5));
    expect(find.text('Kündigungsfrist: Fitnessstudio'), findsNothing);

    await _tippe(tester, _chip('Bald'));
    expect(_zeilen, findsNWidgets(7));
    // Die drei Zähler sind am 05.01.2027 wieder abzulesen.
    expect(find.text('in 33 Tagen'), findsNWidgets(3));
    expect(find.text('in 59 Tagen'), findsOneWidget);
    expect(find.text('in 74 Tagen'), findsNWidgets(2));
    expect(find.text('in 87 Tagen'), findsOneWidget);

    await _tippe(tester, _chip('Geplant'));
    // 16 Termine; die Liste baut nur die sichtbaren Zeilen auf.
    expect(_zeilen, findsAtLeastNWidgets(11));
    expect(
      tester.widgetList<StatusChip>(_zeilen).every((chip) => chip.text == 'Geplant'),
      isTrue,
    );

    await _tippe(tester, _chip('Alle'));
    await tester.enterText(find.byType(TextField).first, 'kredit');
    await tester.pumpAndSettle();
    expect(_zeilen, findsNWidgets(2));
    expect(find.text('Letzte Rate: Küchenfinanzierung'), findsOneWidget);

    // Die Abgabefrist der Steuererklärung kommt aus dem Modul Steuer.
    await tester.enterText(find.byType(TextField).first, 'pflichtabgabe');
    await tester.pumpAndSettle();
    expect(_zeilen, findsOneWidget);
    expect(find.text('Steuererklärung 2026 (Pflichtabgabe)'), findsOneWidget);
    expect(find.text('in 240 Tagen'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'gibt es nicht');
    await tester.pumpAndSettle();
    expect(find.text('Keine Termine für diese Auswahl.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein neuer Termin erscheint mit Bereich und Fälligkeit', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneTermine(tester);

    await _tippe(tester, find.text('Neuer Termin'));
    await _tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Bitte ein Datum angeben'), findsOneWidget);

    await tester.enterText(_feld('Termin'), 'Reisepass verlängern');
    await tester.enterText(_feld('Datum'), '10.01.2027');
    // Der Bereich ist frei; beim Tippen kommen Vorschläge.
    await tester.enterText(_feld('Bereich'), 'Mob');
    await tester.pumpAndSettle();
    // Hinter dem Dialog steht „Mobilität“ schon in der Tabelle; der Vorschlag liegt obenauf.
    await _tippe(tester, find.text('Mobilität').last);
    expect(tester.widget<TextFormField>(_feld('Bereich')).controller!.text, 'Mobilität');
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('Reisepass verlängern'), findsOneWidget);
    expect(find.text('in 38 Tagen'), findsOneWidget);
    expect(find.textContaining('29 Termine und Fristen'), findsOneWidget);
    expect(_kennzahlen(tester)[1], ('Bald', '8', 'in 31 bis 90 Tagen'));

    await tester.enterText(find.byType(TextField).first, 'mobilität');
    await tester.pumpAndSettle();
    // Der neue Termin und die Hauptuntersuchung aus der Mappe.
    expect(_zeilen, findsNWidgets(2));
    await beendeApp(tester);
  });

  testWidgets('eigene Termine bleiben auch außerhalb der Vorschau erreichbar', (tester) async {
    await starteApp(tester, vorbereiten: (db) async {
      await ladeMappe(db);
      await db.into(db.termine).insert(TermineCompanion.insert(
            datum: DateTime.utc(2026, 6, 1),
            termin: 'Zahnarzt',
            bereich: const Value('Gesundheit'),
          ));
    });
    await _oeffneTermine(tester);
    // Länger als 30 Tage her: nicht mehr in der Liste.
    expect(find.text('Zahnarzt'), findsNothing);

    await _tippe(tester, _chip('Eigene Termine'));
    expect(_zeilen, findsNWidgets(6));
    expect(find.text('Zahnarzt'), findsOneWidget);
    expect(find.text('Vergangen'), findsOneWidget);
    expect(find.text('vor 185 Tagen'), findsOneWidget);

    // Ein Termin, der hinter die Vorschau rückt, bleibt unter „Eigene Termine“ sichtbar.
    await _tippe(tester, _chip('Alle'));
    // Die Liste baut nur sichtbare Zeilen auf: den Termin über die Suche holen.
    await tester.enterText(find.byType(TextField).first, 'TÜV');
    await tester.pumpAndSettle();
    await _tippe(tester, find.text('Hauptuntersuchung (TÜV) Auto'));
    expect(find.text('Termin bearbeiten'), findsOneWidget);
    await tester.enterText(_feld('Datum'), '01.02.2030');
    await _tippe(tester, find.text('Speichern'));
    expect(tester.widget<AuswahlChip>(_chip('Eigene Termine')).ausgewaehlt, isTrue);
    expect(find.text('01.02.2030'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();

    await _tippe(tester, find.text('Zahnarzt'));
    await _tippe(tester, find.text('Löschen'));
    expect(find.text('Termin löschen?'), findsOneWidget);
    await _tippe(tester, find.text('Löschen').last);
    expect(find.text('Zahnarzt'), findsNothing);
    expect(_zeilen, findsNWidgets(5));
    await beendeApp(tester);
  });

  testWidgets('eine Frist aus einem anderen Modul führt dorthin', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneTermine(tester);

    // Der Name steht auch in der Kennzahl „Nächster Termin“; die Zeile ist der zweite Treffer.
    await _tippe(tester, find.text('Kündigungsfrist: Internet & Festnetz').last);
    expect(find.text('Neuer Vertrag'), findsOneWidget);

    await _oeffneTermine(tester);
    await _tippe(tester, find.text('Abrechnung: Nebenkostenabrechnung'));
    expect(find.text('Jahresplan 2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('die Vorschau legt fest, wie weit die Liste reicht', (tester) async {
    final db = await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneTermine(tester);

    await _tippe(tester, find.text('Vorschau: 24 Monate'));
    await _tippe(tester, find.text('12 Monate'));

    expect(find.text('Vorschau: 12 Monate'), findsOneWidget);
    // Die letzte Rate der Küche am 01.06.2028 und das Sparziel zum 31.12.2027
    // liegen jetzt hinter der Vorschau.
    expect(find.textContaining('26 Termine und Fristen'), findsOneWidget);
    expect(_kennzahlen(tester)[2], ('Geplant', '14', 'später als 90 Tage'));
    final gespeichert =
        await tester.runAsync(() => db.einstellung(Einstellung.terminVorschauMonate));
    expect(gespeichert, '12');
    await beendeApp(tester);
  });

  testWidgets('ohne Termine erklärt der Leerzustand, woher sie kommen', (tester) async {
    await starteApp(tester);
    await _oeffneTermine(tester);

    expect(find.text('Noch keine Termine'), findsOneWidget);
    expect(find.textContaining('0 Termine und Fristen'), findsOneWidget);

    await _tippe(tester, find.text('Neuer Termin').last);
    await tester.enterText(_feld('Termin'), 'Steuererklärung abgeben');
    await tester.enterText(_feld('Datum'), '03.12.2026');
    await _tippe(tester, find.text('Speichern'));

    expect(find.text('Noch keine Termine'), findsNothing);
    expect(find.text('heute'), findsOneWidget);
    expect(find.text('Sonstiges'), findsOneWidget);
    expect(_kennzahlen(tester).first, ('Dringend', '1', 'in den nächsten 30 Tagen'));
    await beendeApp(tester);
  });

  testWidgets('Enter im Bereich übernimmt erst den Vorschlag und speichert dann',
      (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneTermine(tester);
    await _tippe(tester, find.text('Neuer Termin'));
    await tester.enterText(_feld('Termin'), 'Reisepass verlängern');
    await tester.enterText(_feld('Datum'), '10.01.2027');
    await tester.enterText(_feld('Bereich'), 'Mob');
    await tester.pumpAndSettle();

    // Die Taste allein überlässt der Rahmen dem Feld; abgeschickt wird erst
    // über die Eingabeaktion.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.widget<TextFormField>(_feld('Bereich')).controller!.text, 'Mobilität');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Reisepass verlängern'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Enter im Feld „Termin“ speichert', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneTermine(tester);
    await _tippe(tester, find.text('Neuer Termin'));
    await tester.enterText(_feld('Datum'), '10.01.2027');
    await tester.enterText(_feld('Termin'), 'Reisepass verlängern');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Reisepass verlängern'), findsOneWidget);
    await beendeApp(tester);
  });
}
