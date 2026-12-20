import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/termine_repository.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

/// Ein Text in der Tabelle – Kennzahlen und Seitenleiste können denselben tragen.
Finder _inTabelle(String text) =>
    find.descendant(of: find.byType(Datentabelle), matching: find.text(text));

/// Ein Text im offenen Dialog – die Liste dahinter kann denselben tragen.
Finder _imDialog(String text) =>
    find.descendant(of: find.byType(Dialog), matching: find.text(text));

/// Stellt die Auswahl „Wiederholen“ im offenen Termindialog um.
Future<void> _wiederholen(WidgetTester tester, String eintrag) async {
  await _tippe(tester, find.byType(DropdownButtonFormField<int?>));
  // Die aufgeklappte Liste liegt über dem Dialog.
  await _tippe(tester, find.text(eintrag).last);
}

Future<List<TerminZeile>> _gespeichert(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.termine).get()))!;

/// Eine monatliche Reihe ab 15.01.2026, wie sie ein Zählerstand braucht.
TermineCompanion _zaehlerreihe({DateTime? bis, String? notiz}) => TermineCompanion.insert(
      datum: DateTime.utc(2026, 1, 15),
      termin: 'Zählerstand notieren',
      bereich: const Value('Zähler'),
      wiederholenMonate: const Value(1),
      wiederholenBis: Value(bis),
      notiz: Value(notiz),
    );

/// Ein eigener Termin „TÜV“ am 20.11.2026, mit Notiz abgehakt.
Future<void> _tuevMitNotiz(AppDatenbank db) async {
  final id = await db.into(db.termine).insert(TermineCompanion.insert(
        datum: DateTime.utc(2026, 11, 20),
        termin: 'TÜV',
        bereich: const Value('Mobilität'),
      ));
  await ErledigteTermineRepository(db).abhaken(
    schluessel: (art: Terminart.eigener, kennung: '$id', anlass: '2026-11-20'),
    erledigtAm: DateTime.utc(2026, 11, 21),
    notiz: 'Prüfer war pünktlich',
    bezeichnung: 'TÜV',
    bereich: 'Mobilität',
  );
}

void main() {
  testWidgets('sammelt die Fristen der Finanzmappe aus allen umgesetzten Modulen', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await _oeffneTermine(tester);

    // 8 Kündigungsfristen, 3 Zählerablesungen, 2 letzte Raten, 3 Sparziele,
    // 5 Abrechnungen, 5 eigene Termine, die Einwendungsfrist der Nebenkosten,
    // die Abgabefrist der Steuererklärung und drei fällige Jahresbeiträge
    // (Kfz-Versicherung am 02.01.2027, Hausrat und Privathaftpflicht am 01.07.2027).
    expect(find.textContaining('31 Termine und Fristen'), findsOneWidget);
    expect(_kennzahlen(tester), [
      ('Dringend', '6', 'davon 1 überfällig'),
      ('Bald', '7', 'in 31 bis 90 Tagen'),
      ('Geplant', '18', 'später als 90 Tage'),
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
    expect(_zeilen, findsNWidgets(6));
    expect(find.text('Kündigungsfrist: Fitnessstudio'), findsNothing);

    await _tippe(tester, _chip('Bald'));
    expect(_zeilen, findsNWidgets(7));
    // Die drei Zähler sind am 05.01.2027 wieder abzulesen.
    expect(find.text('in 33 Tagen'), findsNWidgets(3));
    expect(find.text('in 59 Tagen'), findsOneWidget);
    expect(find.text('in 74 Tagen'), findsNWidgets(2));
    expect(find.text('in 87 Tagen'), findsOneWidget);

    await _tippe(tester, _chip('Geplant'));
    // 18 Termine; die Liste baut nur die sichtbaren Zeilen auf.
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
    expect(find.textContaining('32 Termine und Fristen'), findsOneWidget);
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
    expect(find.textContaining('29 Termine und Fristen'), findsOneWidget);
    expect(_kennzahlen(tester)[2], ('Geplant', '16', 'später als 90 Tage'));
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

  group('Wiederholung im Termindialog', () {
    testWidgets('eine Reihe mit altem Start springt nicht auf Eigene Termine', (tester) async {
      final db = await starteApp(tester);
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Neuer Termin').last);
      expect(_imDialog('einmalig'), findsOneWidget);
      expect(_feld('Bis'), findsNothing);
      expect(_feld('Abstand'), findsNothing);

      await tester.enterText(_feld('Termin'), 'Hauptuntersuchung');
      await tester.enterText(_feld('Datum'), '15.03.2019');
      await _wiederholen(tester, 'alle 2 Jahre');
      expect(_feld('Bis'), findsOneWidget);
      expect(_feld('Abstand'), findsNothing);
      expect(find.text('Leer: ohne Ende'), findsOneWidget);
      expect(find.text('Nächster Termin: 15.03.2027'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));

      // Der Dialog schließt mit dem nächsten Termin, nicht mit dem Start von 2019.
      expect(find.byType(Dialog), findsNothing);
      expect(tester.widget<AuswahlChip>(_chip('Alle')).ausgewaehlt, isTrue);
      // Kennzahl „Nächster Termin“ und Zeile.
      expect(find.text('15.03.2027'), findsNWidgets(2));
      final t = (await _gespeichert(tester, db)).single;
      expect(
        (t.datum, t.wiederholenMonate, t.wiederholenBis, t.notiz),
        (DateTime.utc(2019, 3, 15), 24, null, null),
      );
      await beendeApp(tester);
    });

    testWidgets('eine neue Reihe mit altem Start nennt das Überfällige', (tester) async {
      await starteApp(tester);
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Neuer Termin').last);
      await tester.enterText(_feld('Termin'), 'Zählerstand notieren');
      await tester.enterText(_feld('Datum'), '15.01.2026');
      await _wiederholen(tester, 'monatlich');
      expect(
        find.text('Nächster Termin: 15.12.2026 · dazu überfällig: 15.11.2026'),
        findsOneWidget,
      );

      // Die Hilfszeile folgt dem Datum.
      await tester.enterText(_feld('Datum'), '15.12.2026');
      await tester.pumpAndSettle();
      expect(find.text('Nächster Termin: 15.12.2026'), findsOneWidget);
      await tester.enterText(_feld('Datum'), '15.01.2026');
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Speichern'));

      expect(tester.widget<AuswahlChip>(_chip('Alle')).ausgewaehlt, isTrue);
      // Das überfällige und das nächste Vorkommen.
      expect(find.textContaining('2 Termine und Fristen'), findsOneWidget);
      expect(_zeilen, findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('die Hilfszeile beachtet die Haken des Termins', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        final id = await db.into(db.termine).insert(_zaehlerreihe(notiz: 'Strom und Gas'));
        await ErledigteTermineRepository(db).abhaken(
          schluessel: (art: Terminart.eigener, kennung: '$id', anlass: '2026-11-15'),
          erledigtAm: DateTime.utc(2026, 11, 16),
          bezeichnung: 'Zählerstand notieren',
          bereich: 'Zähler',
        );
      });
      await _oeffneTermine(tester);
      // Der Name steht auch in der Kennzahl „Nächster Termin“; die Zeile ist der zweite Treffer.
      await _tippe(tester, find.text('Zählerstand notieren').last);

      expect(find.text('Termin bearbeiten'), findsOneWidget);
      expect(_imDialog('monatlich'), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Bis')).controller!.text, '');
      expect(tester.widget<TextFormField>(_feld('Notiz')).controller!.text, 'Strom und Gas');
      // Der 15.11.2026 ist abgehakt und deshalb nicht überfällig.
      expect(find.text('Nächster Termin: 15.12.2026'), findsOneWidget);
      expect(find.textContaining('überfällig'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('Löschen einer Reihe fragt nach allen Wiederholungen', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.termine).insert(_zaehlerreihe(bis: DateTime.utc(2027, 12, 15)));
      });
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Zählerstand notieren').last);
      // Maßgeblich ist der gespeicherte Rhythmus, nicht die Auswahl im Formular.
      await _wiederholen(tester, 'einmalig');
      await _tippe(tester, find.text('Löschen'));

      expect(find.text('Termin mit allen Wiederholungen löschen?'), findsOneWidget);
      expect(
        find.text('„Zählerstand notieren“ (monatlich ab 15.01.2026) wird mit allen '
            'Wiederholungen gelöscht. Erledigte Termine bleiben im Verlauf.'),
        findsOneWidget,
      );
      expect(find.text('Termin löschen?'), findsNothing);
      // Die ganze Reihe verschwindet: „Löschen“ ist hier ein gefüllter roter Knopf.
      final loeschen = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Löschen'));
      expect(loeschen.style?.backgroundColor?.resolve({}), AppFarben.statusKritisch);
      await _tippe(tester, find.text('Löschen').last);

      expect(find.byType(Dialog), findsNothing);
      expect(find.textContaining('0 Termine und Fristen'), findsOneWidget);
      expect(await _gespeichert(tester, db), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('alle … Monate prüft den Abstand', (tester) async {
      final db = await starteApp(tester);
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Neuer Termin').last);
      await tester.enterText(_feld('Termin'), 'Personalausweis läuft ab');
      await tester.enterText(_feld('Datum'), '30.06.2017');
      await _wiederholen(tester, 'alle … Monate');

      expect(_feld('Abstand'), findsOneWidget);
      expect(find.text('Monate'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Ganze Zahl von 1 bis 240'), findsOneWidget);

      await tester.enterText(_feld('Abstand'), '1');
      await tester.pumpAndSettle();
      expect(find.text('Monat'), findsOneWidget);
      expect(
        find.text('Nächster Termin: 30.12.2026 · dazu überfällig: 30.11.2026'),
        findsOneWidget,
      );
      // Die Einheit folgt dem gelesenen Wert, nicht dem Text.
      await tester.enterText(_feld('Abstand'), '01');
      await tester.pumpAndSettle();
      expect(find.text('Monat'), findsOneWidget);

      // Die obere Grenze gilt noch.
      await tester.enterText(_feld('Abstand'), '240');
      await tester.pumpAndSettle();
      expect(find.text('Nächster Termin: 30.06.2037'), findsOneWidget);

      // Null, Vorzeichen und Sedezimalzahlen sind keine Abstände.
      for (final falsch in ['0', '+12', '0x0C']) {
        await tester.enterText(_feld('Abstand'), falsch);
        await _tippe(tester, find.text('Speichern'));
        expect(find.text('Ganze Zahl von 1 bis 240'), findsOneWidget, reason: falsch);
        expect(find.textContaining('Nächster Termin:'), findsNothing, reason: falsch);
        expect(find.byType(Dialog), findsOneWidget, reason: falsch);
      }
      expect(await _gespeichert(tester, db), isEmpty);

      await tester.enterText(_feld('Abstand'), '241');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Ganze Zahl von 1 bis 240'), findsOneWidget);
      // Ein unlesbarer Abstand ergibt keine Hilfszeile.
      expect(find.textContaining('Nächster Termin:'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      expect(await _gespeichert(tester, db), isEmpty);

      await tester.enterText(_feld('Abstand'), '120');
      await tester.pumpAndSettle();
      expect(find.text('Nächster Termin: 30.06.2027'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect((await _gespeichert(tester, db)).single.wiederholenMonate, 120);

      // Wieder geöffnet: der freie Abstand mit seiner Zahl.
      await _tippe(tester, find.text('Personalausweis läuft ab').last);
      expect(_imDialog('alle … Monate'), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Abstand')).controller!.text, '120');

      // Zwölf Monate sind ein fester Rhythmus und öffnen als „jährlich“.
      await tester.enterText(_feld('Abstand'), '12');
      await _tippe(tester, find.text('Speichern'));
      expect((await _gespeichert(tester, db)).single.wiederholenMonate, 12);
      await _tippe(tester, find.text('Personalausweis läuft ab').last);
      expect(_imDialog('jährlich'), findsOneWidget);
      expect(_feld('Abstand'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('„Bis“ darf nicht vor dem Datum liegen', (tester) async {
      final db = await starteApp(tester);
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Neuer Termin').last);
      await tester.enterText(_feld('Termin'), 'Abschlag zahlen');
      await tester.enterText(_feld('Datum'), '10.01.2027');
      await _wiederholen(tester, 'monatlich');
      await tester.enterText(_feld('Bis'), '01.01.2027');
      await _tippe(tester, find.text('Speichern'));

      expect(find.text('„Bis“ liegt vor dem Datum'), findsOneWidget);
      // Keine Hilfszeile für eine Reihe, die so nie gespeichert wird.
      expect(find.textContaining('Nächster Termin:'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      expect(await _gespeichert(tester, db), isEmpty);

      // Am Tag des Datums ist erlaubt: eine Reihe mit genau einem Termin.
      await tester.enterText(_feld('Bis'), '10.01.2027');
      await tester.pumpAndSettle();
      expect(find.text('Nächster Termin: 10.01.2027 · danach keiner mehr'), findsOneWidget);
      await _tippe(tester, find.text('Speichern'));
      final t = (await _gespeichert(tester, db)).single;
      expect((t.wiederholenMonate, t.wiederholenBis), (1, DateTime.utc(2027, 1, 10)));
      await beendeApp(tester);
    });

    testWidgets('Enter in der Notiz speichert nicht', (tester) async {
      final db = await starteApp(tester);
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Neuer Termin').last);
      await tester.enterText(_feld('Termin'), 'Hauptuntersuchung');
      await tester.enterText(_feld('Datum'), '15.03.2027');
      await tester.enterText(
        _feld('Notiz'),
        '  Termin bei DEKRA\nUnterlagen im Handschuhfach\n',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(await _gespeichert(tester, db), isEmpty);

      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final t = (await _gespeichert(tester, db)).single;
      expect(
        (t.wiederholenMonate, t.wiederholenBis, t.notiz),
        (null, null, 'Termin bei DEKRA\nUnterlagen im Handschuhfach'),
      );
      await beendeApp(tester);
    });

    testWidgets('einmalig löscht Wiederholung und Ende', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.termine).insert(
              _zaehlerreihe(bis: DateTime.utc(2027, 12, 15), notiz: 'Strom und Gas'),
            );
      });
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Zählerstand notieren').last);
      expect(tester.widget<TextFormField>(_feld('Bis')).controller!.text, '15.12.2027');
      expect(
        find.text('Nächster Termin: 15.12.2026 · letzter am 15.12.2027 · '
            'dazu überfällig: 15.11.2026'),
        findsOneWidget,
      );

      await _wiederholen(tester, 'einmalig');
      expect(_feld('Bis'), findsNothing);
      expect(find.textContaining('Nächster Termin:'), findsNothing);
      // Eine Notiz nur aus Leerraum wird keine.
      await tester.enterText(_feld('Notiz'), '  \n ');
      await _tippe(tester, find.text('Speichern'));

      expect(find.byType(Dialog), findsNothing);
      final t = (await _gespeichert(tester, db)).single;
      expect(
        (t.datum, t.wiederholenMonate, t.wiederholenBis, t.notiz),
        (DateTime.utc(2026, 1, 15), null, null, null),
      );
      await beendeApp(tester);
    });

    testWidgets('verborgene Felder werden weder geprüft noch gespeichert', (tester) async {
      final db = await starteApp(tester);
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Neuer Termin').last);
      await tester.enterText(_feld('Termin'), 'Abschlag zahlen');
      await tester.enterText(_feld('Datum'), '15.03.2027');
      await _wiederholen(tester, 'alle … Monate');
      await tester.enterText(_feld('Abstand'), '999');
      await _wiederholen(tester, 'monatlich');
      await tester.enterText(_feld('Bis'), 'quatsch');
      await _tippe(tester, find.text('Speichern'));

      // Nur das sichtbare „Bis“ meldet sich, der verborgene Abstand nicht.
      expect(find.text('Datum als TT.MM.JJJJ'), findsOneWidget);
      expect(find.text('Ganze Zahl von 1 bis 240'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);

      await _wiederholen(tester, 'einmalig');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final t = (await _gespeichert(tester, db)).single;
      expect((t.wiederholenMonate, t.wiederholenBis), (null, null));
      await beendeApp(tester);
    });

    testWidgets('Enter in „Abstand“ und „Bis“ speichert', (tester) async {
      final db = await starteApp(tester);
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Neuer Termin').last);
      await tester.enterText(_feld('Termin'), 'Abschlag zahlen');
      await tester.enterText(_feld('Datum'), '15.03.2027');
      await _wiederholen(tester, 'alle … Monate');
      await tester.enterText(_feld('Abstand'), '5');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect((await _gespeichert(tester, db)).single.wiederholenMonate, 5);

      await _tippe(tester, find.text('Abschlag zahlen').last);
      await tester.enterText(_feld('Bis'), '10.01.2028');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      final t = (await _gespeichert(tester, db)).single;
      expect((t.wiederholenMonate, t.wiederholenBis), (5, DateTime.utc(2028, 1, 10)));
      await beendeApp(tester);
    });

    testWidgets('ein gespeicherter Abstand über 240 muss berichtigt werden', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 12, 15),
              termin: 'Grabstelle verlängern',
              wiederholenMonate: const Value(300),
            ));
      });
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Grabstelle verlängern').last);
      expect(_imDialog('alle … Monate'), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Abstand')).controller!.text, '300');
      expect(find.textContaining('Nächster Termin:'), findsNothing);

      // Auch wer nur den Namen ändert, muss den Abstand berichtigen.
      await tester.enterText(_feld('Termin'), 'Grabstelle');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Ganze Zahl von 1 bis 240'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      var t = (await _gespeichert(tester, db)).single;
      expect((t.termin, t.wiederholenMonate), ('Grabstelle verlängern', 300));

      await tester.enterText(_feld('Abstand'), '240');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      t = (await _gespeichert(tester, db)).single;
      expect((t.termin, t.wiederholenMonate), ('Grabstelle', 240));
      await beendeApp(tester);
    });

    testWidgets('ein gespeicherter Abstand 0 gilt als einmalig', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 12, 15),
              termin: 'Abschlag zahlen',
              wiederholenMonate: const Value(0),
              wiederholenBis: Value(DateTime.utc(2028, 1, 1)),
            ));
      });
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Abschlag zahlen').last);
      expect(_imDialog('einmalig'), findsOneWidget);
      expect(_feld('Bis'), findsNothing);
      expect(_feld('Abstand'), findsNothing);

      await _tippe(tester, find.text('Löschen'));
      expect(find.text('Termin löschen?'), findsOneWidget);
      expect(find.text('Termin mit allen Wiederholungen löschen?'), findsNothing);
      // Ein einzelner Termin: „Löschen“ bleibt der rote Textknopf aller Löschfragen.
      expect(find.widgetWithText(FilledButton, 'Löschen'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Löschen'), findsWidgets);
      await _tippe(tester, find.text('Abbrechen').last);

      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      final t = (await _gespeichert(tester, db)).single;
      expect((t.wiederholenMonate, t.wiederholenBis), (null, null));
      await beendeApp(tester);
    });

    /// Eine Reihe alle 13 Monate ab 20.11.2026: Ihr Vorkommen am 20.12.2027
    /// liegt in der Vorschau von 24 Monaten, das folgende am 20.01.2029 dahinter.
    Future<void> reiheSpeichern(WidgetTester tester, {required bool abgehakt}) async {
      await starteApp(tester, vorbereiten: (db) async {
        final id = await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 11, 20),
              termin: 'Kaminkehrer bestellen',
              wiederholenMonate: const Value(13),
            ));
        if (!abgehakt) return;
        await ErledigteTermineRepository(db).abhaken(
          schluessel: (art: Terminart.eigener, kennung: '$id', anlass: '2027-12-20'),
          erledigtAm: DateTime.utc(2026, 12, 1),
          bezeichnung: 'Kaminkehrer bestellen',
          bereich: 'Eigene Termine',
        );
      });
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Kaminkehrer bestellen').last);
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
    }

    testWidgets('ist das nächste Vorkommen abgehakt, springt die Ansicht auf Eigene Termine',
        (tester) async {
      await reiheSpeichern(tester, abgehakt: true);
      expect(tester.widget<AuswahlChip>(_chip('Eigene Termine')).ausgewaehlt, isTrue);
      await beendeApp(tester);
    });

    testWidgets('ohne Haken liegt das nächste Vorkommen in der Vorschau', (tester) async {
      await reiheSpeichern(tester, abgehakt: false);
      expect(tester.widget<AuswahlChip>(_chip('Alle')).ausgewaehlt, isTrue);
      await beendeApp(tester);
    });
  });

  group('Abhaken und Verlauf', () {
    testWidgets('ein Termin lässt sich abhaken, rückgängig machen und zurücknehmen',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      final vorher = _kennzahlen(tester);
      const name = 'Freistellungsauftrag & Sparer-Pauschbetrag prüfen';

      await _suchen(tester, 'freistellungsauftrag');
      expect(_zeilen, findsOneWidget);
      await _tippe(tester, find.byTooltip('Abhaken'));
      expect(_imDialog('Termin erledigt'), findsOneWidget);
      expect(_imDialog('„$name“ am 31.12.2026'), findsOneWidget);
      // „Erledigt am“ steht auf heute, hat die Schreibmarke und ist markiert.
      final datum = tester.widget<EditableText>(
        find.descendant(of: _feld('Erledigt am'), matching: find.byType(EditableText)),
      );
      expect(datum.controller.text, '03.12.2026');
      expect(datum.focusNode.hasFocus, isTrue);
      expect(datum.controller.selection, const TextSelection(baseOffset: 0, extentOffset: 10));
      await tester.enterText(_feld('Notiz'), 'Bei beiden Banken');
      await _tippe(tester, find.text('Abhaken'));

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('„$name“ ist erledigt.'), findsOneWidget);
      expect(find.text('Keine Termine für diese Auswahl.'), findsOneWidget);
      final haken = (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!;
      expect(
        haken.map((h) => (h.art, h.anlass, h.erledigtAm, h.notiz, h.bereich)),
        [('eigener', '2026-12-31', DateTime.utc(2026, 12, 3), 'Bei beiden Banken', 'Steuer')],
      );
      await _suchen(tester, '');
      expect(find.textContaining('30 Termine und Fristen'), findsOneWidget);
      expect(_kennzahlen(tester).first.$2, '${int.parse(vorher.first.$2) - 1}');

      // „Rückgängig“ nimmt den Haken ohne weitere Meldung zurück.
      await _tippe(tester, find.text('Rückgängig'));
      expect(_kennzahlen(tester), vorher);
      expect(find.textContaining('ist wieder offen'), findsNothing);
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);

      // Ohne Notiz nimmt „Zurücknehmen“ im Verlauf den Haken ohne Rückfrage zurück.
      await _suchen(tester, 'freistellungsauftrag');
      await _tippe(tester, find.byTooltip('Abhaken'));
      await _tippe(tester, find.text('Abhaken'));
      await _tippe(tester, _chip('Erledigt'));
      expect(find.text(name), findsOneWidget);
      expect(_inTabelle('31.12.2026'), findsOneWidget);
      expect(find.text('–'), findsOneWidget);
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsNothing);
      expect(find.text('„$name“ ist wieder offen.'), findsOneWidget);
      await _suchen(tester, '');
      expect(find.text('Noch keine erledigten Termine.'), findsOneWidget);
      await _tippe(tester, _chip('Alle'));
      expect(_kennzahlen(tester), vorher);
      await beendeApp(tester);
    });

    testWidgets('eine Kündigungsfrist läuft weiter oder führt zum Vertrag', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      Future<DateTime?> geprueft() async => (await tester.runAsync(() =>
              (db.select(db.vertraege)..where((v) => v.name.equals('Strom'))).getSingle()))!
          .fristGeprueftBis;

      await _suchen(tester, 'Kündigungsfrist: Strom');
      expect(_zeilen, findsOneWidget);
      // Strom verlängert sich um zwölf Monate: Das Menü bietet „Läuft weiter“.
      await _tippe(tester, find.byTooltip('Läuft weiter oder gekündigt'));
      expect(find.text('Gekündigt – Enddatum eintragen …'), findsOneWidget);
      await _tippe(tester, find.text('Läuft weiter …'));
      expect(_imDialog('Frist geprüft – läuft weiter'), findsOneWidget);
      expect(_imDialog('„Kündigungsfrist: Strom“ am 30.04.2027'), findsOneWidget);
      expect(
        _imDialog('Der Vertrag verlängert sich bis 31.05.2028. '
            'Am Vertrag steht danach „Verlängert bis 31.05.2028“.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Läuft weiter'));

      expect(find.byType(Dialog), findsNothing);
      expect(
        find.text('„Kündigungsfrist: Strom“: Der Vertrag läuft weiter bis 31.05.2028.'),
        findsOneWidget,
      );
      expect(_zeilen, findsNothing);
      expect(await geprueft(), DateTime.utc(2027, 5, 31));

      // Im Verlauf zurückgenommen, ist auch „Frist geprüft“ wieder weg.
      await _tippe(tester, _chip('Erledigt'));
      expect(find.text('zum 31.05.2027'), findsOneWidget);
      expect(_inTabelle('Verträge'), findsOneWidget);
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(await geprueft(), isNull);
      await _tippe(tester, _chip('Alle'));
      expect(_inTabelle('Kündigungsfrist: Strom'), findsOneWidget);

      // „Gekündigt“ öffnet den Vertrag, damit dort das Ende eingetragen wird.
      await _tippe(tester, find.byTooltip('Läuft weiter oder gekündigt'));
      await _tippe(tester, find.text('Gekündigt – Enddatum eintragen …'));
      expect(find.text('Vertrag bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(await geprueft(), isNull);
      await beendeApp(tester);
    });

    testWidgets('eine Frist ohne Verlängerung wird erledigt und gilt als geprüft',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.vertraege).insert(_vertrag('Handyvertrag', verlaengerung: 0));
      });
      await _oeffneTermine(tester);
      expect(find.text('Kündigungsfrist: Handyvertrag'), findsWidgets);
      expect(find.text('30.11.2026'), findsOneWidget);
      expect(find.text('Überfällig'), findsOneWidget);

      await _tippe(tester, find.byTooltip('Erledigt oder gekündigt'));
      await _tippe(tester, find.text('Erledigt …'));
      expect(_imDialog('Termin erledigt'), findsOneWidget);
      expect(
        _imDialog('Am Vertrag steht danach „Frist geprüft“. Ist der Vertrag gekündigt, '
            'trag stattdessen „Endet am“ ein.'),
        findsOneWidget,
      );
      // Abgehakt wird nur, was schon geschehen ist.
      await tester.enterText(_feld('Erledigt am'), '04.12.2026');
      await _tippe(tester, find.text('Abhaken'));
      expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      await tester.enterText(_feld('Erledigt am'), '01.12.2026');
      await _tippe(tester, find.text('Abhaken'));

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('„Kündigungsfrist: Handyvertrag“ ist erledigt.'), findsOneWidget);
      expect(find.text('Überfällig'), findsNothing);
      final vertrag = (await tester.runAsync(() => db.select(db.vertraege).getSingle()))!;
      final haken = (await tester.runAsync(() => db.select(db.erledigteTermine).getSingle()))!;
      expect((haken.art, haken.kennung), ('kuendigungsfrist', '${vertrag.id}'));
      expect(haken.erledigtAm, DateTime.utc(2026, 12, 1));
      expect(vertrag.fristGeprueftBis, anlassTag(haken.anlass));
      await beendeApp(tester);
    });

    testWidgets('der Verlauf lässt sich durchsuchen, bearbeiten und zurücknehmen',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        final id = await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 11, 20),
              termin: 'TÜV',
              bereich: const Value('Mobilität'),
            ));
        final repo = ErledigteTermineRepository(db);
        await repo.abhaken(
          schluessel: (art: Terminart.eigener, kennung: '$id', anlass: '2026-11-20'),
          erledigtAm: DateTime.utc(2026, 11, 21),
          notiz: 'Prüfer war pünktlich',
          bezeichnung: 'TÜV',
          bereich: 'Mobilität',
        );
        // Ein Haken, dessen Termin es nicht mehr gibt.
        await repo.abhaken(
          schluessel: (art: Terminart.eigener, kennung: '${id + 1}', anlass: '2026-10-01'),
          erledigtAm: DateTime.utc(2026, 10, 2),
          bezeichnung: 'Ölwechsel',
          bereich: 'Mobilität',
        );
      });
      await _oeffneTermine(tester);
      // Nichts ist offen, aber der Verlauf ist erreichbar.
      expect(find.text('Noch keine Termine'), findsNothing);
      await _tippe(tester, _chip('Erledigt'));
      // Der zuletzt erledigte zuerst.
      expect(
        [
          for (final t
              in tester.widgetList<Text>(find.textContaining(RegExp(r'^(TÜV|Ölwechsel)$'))))
            t.data,
        ],
        ['TÜV', 'Ölwechsel'],
      );
      expect(find.widgetWithText(StatusChip, 'Termin gelöscht'), findsOneWidget);
      expect(find.text('Prüfer war pünktlich'), findsOneWidget);

      await _suchen(tester, 'PÜNKTLICH');
      expect(find.text('Ölwechsel'), findsNothing);
      await _tippe(tester, find.text('TÜV'));
      expect(_imDialog('Erledigten Termin bearbeiten'), findsOneWidget);
      expect(_imDialog('„TÜV“ · Mobilität'), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Erledigt am')).controller!.text, '21.11.2026');
      Future<(DateTime, String)> tuev() async {
        final h = (await tester.runAsync(() => (db.select(db.erledigteTermine)
              ..where((h) => h.bezeichnung.equals('TÜV')))
            .getSingle()))!;
        return (h.erledigtAm, h.notiz);
      }

      // Auch hier wird nur abgehakt, was schon geschehen ist.
      await tester.enterText(_feld('Erledigt am'), '04.12.2026');
      await _tippe(tester, find.text('Speichern'));
      expect(find.text('Das Datum liegt in der Zukunft'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(await tuev(), (DateTime.utc(2026, 11, 21), 'Prüfer war pünktlich'));
      await tester.enterText(_feld('Erledigt am'), '25.11.2026');
      await tester.enterText(_feld('Notiz'), 'Plakette bis 11/2028');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      await _suchen(tester, 'plakette');
      expect(find.text('Plakette bis 11/2028'), findsOneWidget);
      expect(_inTabelle('25.11.2026'), findsOneWidget);
      expect(await tuev(), (DateTime.utc(2026, 11, 25), 'Plakette bis 11/2028'));

      // Mit Notiz fragt „Zurücknehmen“ nach.
      await _tippe(tester, find.text('TÜV'));
      await _tippe(tester, find.text('Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsOneWidget);
      await _tippe(tester, find.text('Zurücknehmen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('„TÜV“ ist wieder offen.'), findsOneWidget);
      final rest = (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!;
      expect(rest.map((h) => h.bezeichnung), ['Ölwechsel']);
      await _suchen(tester, '');
      await _tippe(tester, _chip('Alle'));
      expect(find.text('TÜV'), findsOneWidget);
      expect(find.text('Überfällig'), findsOneWidget);
      await beendeApp(tester);
    });

    for (final (filter, ort) in [('Erledigt', 'im Verlauf'), ('Eigene Termine', 'in der Liste')]) {
      testWidgets('mit Notiz fragt das Symbol „Zurücknehmen“ $ort erst nach', (tester) async {
        final db = await starteApp(tester, vorbereiten: _tuevMitNotiz);
        Future<int> haken() async =>
            (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!.length;
        await _oeffneTermine(tester);
        await _tippe(tester, _chip(filter));

        await _tippe(tester, find.byTooltip('Zurücknehmen'));
        expect(find.text('Haken zurücknehmen?'), findsOneWidget);
        await _tippe(tester, find.text('Abbrechen'));
        expect(find.byType(Dialog), findsNothing);
        expect(await haken(), 1);
        expect(find.textContaining('ist wieder offen'), findsNothing);

        await _tippe(tester, find.byTooltip('Zurücknehmen'));
        expect(find.text('Haken zurücknehmen?'), findsOneWidget);
        await _tippe(tester, find.text('Zurücknehmen').last);
        expect(find.byType(Dialog), findsNothing);
        expect(await haken(), 0);
        expect(find.text('„TÜV“ ist wieder offen.'), findsOneWidget);
        await beendeApp(tester);
      });
    }

    testWidgets('nur mit erledigten Terminen bleibt der Verlauf erreichbar', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.vertraege).insert(_vertrag('Internet', verlaengerung: 12));
      });
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Läuft weiter oder gekündigt'));
      await _tippe(tester, find.text('Läuft weiter …'));
      await _tippe(tester, find.text('Läuft weiter'));

      expect(find.textContaining('0 Termine und Fristen'), findsOneWidget);
      expect(find.text('Noch keine Termine'), findsNothing);
      await _tippe(tester, _chip('Erledigt'));
      expect(find.text('Kündigungsfrist: Internet'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('nicht abhakbare Termine haben kein Häkchen', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      for (final suche in ['beitrag fällig', 'zählerablesung', 'abrechnung: nebenkosten']) {
        await _suchen(tester, suche);
        expect(_zeilen, findsWidgets, reason: suche);
        expect(find.byTooltip('Abhaken'), findsNothing, reason: suche);
        expect(find.byTooltip('Erledigt oder gekündigt'), findsNothing, reason: suche);
      }
      // Die Steuererklärung hat Häkchen und Pfeil.
      await _suchen(tester, 'pflichtabgabe');
      expect(find.byTooltip('Abhaken'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Datentabelle), matching: find.byIcon(Icons.chevron_right)),
        findsOneWidget,
      );
      await _tippe(tester, find.byTooltip('Abhaken'));
      expect(
        _imDialog('Das Steuerjahr bleibt dabei stehen – weitergeblättert wird wie bisher '
            'im Modul Steuer.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('Strg+N wirkt nicht, solange ein Zeilenmenü offen ist', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      await _suchen(tester, 'Kündigungsfrist: Strom');
      // Die Schreibmarke darf nicht im Suchfeld stehen: Dort tippte Strg+N nur.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _tippe(tester, find.byTooltip('Läuft weiter oder gekündigt'));
      expect(find.text('Läuft weiter …'), findsOneWidget);

      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(find.byType(Dialog), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Läuft weiter …'), findsNothing);
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(_imDialog('Neuer Termin'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('verschwindet die Zeile mit offenem Menü, wirkt Strg+N wieder', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      await _suchen(tester, 'Kündigungsfrist: Strom');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _tippe(tester, find.byTooltip('Läuft weiter oder gekündigt'));
      expect(find.text('Läuft weiter …'), findsOneWidget);

      // Anderswo als geprüft eingetragen: Die Zeile fällt samt Menü weg.
      await tester.runAsync(() =>
          (db.update(db.vertraege)..where((v) => v.name.equals('Strom'))).write(
            VertraegeCompanion(fristGeprueftBis: Value(DateTime.utc(2027, 5, 31))),
          ));
      await tester.pumpAndSettle();
      expect(_zeilen, findsNothing);
      expect(find.text('Läuft weiter …'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(_imDialog('Neuer Termin'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('rückt ein anderer Vertrag an die Zeile mit offenem Menü, schließt es',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        // Zu kündigen bis 31.12.2026 bzw. bis 28.02.2027.
        for (final (name, beginn) in [
          ('Alpha', DateTime.utc(2025, 2, 1)),
          ('Beta', DateTime.utc(2025, 4, 1)),
        ]) {
          await db
              .into(db.vertraege)
              .insert(_vertrag(name, verlaengerung: 12).copyWith(beginn: Value(beginn)));
        }
      });
      await _oeffneTermine(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final menues = find.byTooltip('Läuft weiter oder gekündigt');
      expect(menues, findsNWidgets(2));
      // Das Menü der zweiten Zeile gehört zu Beta.
      await _tippe(tester, menues.last);
      expect(find.text('Läuft weiter …'), findsOneWidget);

      // Ein früherer Termin schiebt Alpha an die Zeile von Beta.
      await tester.runAsync(() => db.into(db.termine).insert(TermineCompanion.insert(
            datum: DateTime.utc(2026, 12, 4),
            termin: 'Zahnarzt',
          )));
      await tester.pumpAndSettle();
      expect(_inTabelle('Zahnarzt'), findsOneWidget);
      expect(find.text('Läuft weiter …'), findsNothing);

      // Das Menü hat „zu“ gemeldet: Die Kürzel wirken wieder.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _strg(tester, LogicalKeyboardKey.keyN);
      expect(_imDialog('Neuer Termin'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));

      // Neu geöffnet gilt das Menü wieder dem Vertrag seiner Zeile.
      await _tippe(tester, menues.last);
      await _tippe(tester, find.text('Läuft weiter …'));
      expect(_imDialog('„Kündigungsfrist: Beta“ am 28.02.2027'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await beendeApp(tester);
    });

    testWidgets('„Rückgängig“ wirkt auch aus einem anderen Modul', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      final vorher = _kennzahlen(tester);
      Future<DateTime?> geprueft() async => (await tester.runAsync(() =>
              (db.select(db.vertraege)..where((v) => v.name.equals('Strom'))).getSingle()))!
          .fristGeprueftBis;

      await _suchen(tester, 'Kündigungsfrist: Strom');
      await _tippe(tester, find.byTooltip('Läuft weiter oder gekündigt'));
      await _tippe(tester, find.text('Läuft weiter …'));
      await _tippe(tester, find.text('Läuft weiter'));
      expect(await geprueft(), DateTime.utc(2027, 5, 31));

      await _tippe(
        tester,
        find.descendant(of: find.byType(Seitenleiste), matching: find.text('Verträge')),
      );
      expect(find.text('Neuer Vertrag'), findsOneWidget);
      await _tippe(tester, find.text('Rückgängig'));
      expect(await geprueft(), isNull);
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);

      await _oeffneTermine(tester);
      await _suchen(tester, '');
      expect(_kennzahlen(tester), vorher);
      await beendeApp(tester);
    });

    testWidgets('der Verlauf nennt gelöschte Verträge und Zähler', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        final vertrag = await db.into(db.vertraege).insert(_vertrag('Internet', verlaengerung: 0));
        final repo = ErledigteTermineRepository(db);
        Future<void> haken(Terminart art, String kennung, String bezeichnung) => repo.abhaken(
              schluessel: (art: art, kennung: kennung, anlass: '2026-10-01'),
              erledigtAm: DateTime.utc(2026, 10, 2),
              bezeichnung: bezeichnung,
              bereich: 'Verträge',
            );
        await haken(Terminart.sonderkuendigungVertrag, '$vertrag', 'Sonderkündigung: Internet');
        await haken(Terminart.sonderkuendigungVertrag, '${vertrag + 1}', 'Sonderkündigung: Gas');
        await haken(Terminart.sonderkuendigungZaehler, '999', 'Sonderkündigung: Wärme');
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      Finder chipNeben(String name) => find.descendant(
            of: find.ancestor(of: find.text(name), matching: find.byType(Row)).first,
            matching: find.byType(StatusChip),
          );
      expect(chipNeben('Sonderkündigung: Internet'), findsNothing);
      expect(
        tester.widget<StatusChip>(chipNeben('Sonderkündigung: Gas')).text,
        'Vertrag gelöscht',
      );
      expect(
        tester.widget<StatusChip>(chipNeben('Sonderkündigung: Wärme')).text,
        'Zähler gelöscht',
      );
      await beendeApp(tester);
    });

    testWidgets('nach dem letzten Haken zeigt ein neuer Termin die Liste', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        // Ein Haken, dessen Termin es nicht mehr gibt – sonst ist nichts erfasst.
        await ErledigteTermineRepository(db).abhaken(
          schluessel: (art: Terminart.eigener, kennung: '77', anlass: '2026-11-01'),
          erledigtAm: DateTime.utc(2026, 11, 1),
          bezeichnung: 'Ölwechsel',
          bereich: 'Mobilität',
        );
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(find.text('Noch keine Termine'), findsOneWidget);

      await _tippe(tester, find.text('Neuer Termin').first);
      await tester.enterText(_feld('Termin'), 'Zahnarzt');
      await tester.enterText(_feld('Datum'), '10.12.2026');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(tester.widget<AuswahlChip>(_chip('Alle')).ausgewaehlt, isTrue);
      expect(_inTabelle('Zahnarzt'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Fehler beim Abhaken', () {
    testWidgets('ein Haken, der sich nicht speichern lässt, bleibt im Dialog', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.vertraege).insert(_vertrag('Internet', verlaengerung: 12));
        final id = await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 11, 20),
              termin: 'TÜV',
              bereich: const Value('Mobilität'),
            ));
        await ErledigteTermineRepository(db).abhaken(
          schluessel: (art: Terminart.eigener, kennung: '$id', anlass: '2026-11-20'),
          erledigtAm: DateTime.utc(2026, 11, 21),
          bezeichnung: 'TÜV',
          bereich: 'Mobilität',
        );
      });
      await _oeffneTermine(tester);

      // Der Vertrag verschwindet, während „Läuft weiter“ offen ist.
      await _tippe(tester, find.byTooltip('Läuft weiter oder gekündigt'));
      await _tippe(tester, find.text('Läuft weiter …'));
      await tester.runAsync(() => db.delete(db.vertraege).go());
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Läuft weiter'));
      expect(_imDialog('Frist geprüft – läuft weiter'), findsOneWidget);
      expect(find.textContaining('Der Haken ließ sich nicht speichern. ('), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(
        (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!
            .map((h) => h.bezeichnung),
        ['TÜV'],
      );

      // Der Haken verschwindet, während er bearbeitet wird.
      await _tippe(tester, _chip('Erledigt'));
      await _tippe(tester, find.text('TÜV'));
      await tester.runAsync(() => db.delete(db.erledigteTermine).go());
      await tester.pumpAndSettle();
      await tester.enterText(_feld('Notiz'), 'Plakette bis 11/2028');
      await _tippe(tester, find.text('Speichern'));
      expect(_imDialog('Erledigten Termin bearbeiten'), findsOneWidget);
      expect(find.textContaining('Der Haken ließ sich nicht speichern. ('), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein Haken, der sich nicht zurücknehmen lässt, wird gemeldet', (tester) async {
      await starteApp(
        tester,
        vorbereiten: ladeMappe,
        ueberschreiben: [
          erledigteTermineRepositoryProvider
              .overrideWith((ref) => _GesperrtesRepository(ref.watch(datenbankProvider))),
        ],
      );
      await _oeffneTermine(tester);
      const fehler = 'Der Haken ließ sich nicht zurücknehmen. (Bad state: gesperrt)';

      await _suchen(tester, 'freistellungsauftrag');
      await _tippe(tester, find.byTooltip('Abhaken'));
      await _tippe(tester, find.text('Abhaken'));
      await _tippe(tester, find.text('Rückgängig'));
      expect(find.text(fehler), findsOneWidget);

      await _suchen(tester, '');
      await _tippe(tester, _chip('Erledigt'));
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(find.text(fehler), findsOneWidget);
      expect(find.textContaining('ist wieder offen'), findsNothing);

      await _tippe(tester, find.text('Freistellungsauftrag & Sparer-Pauschbetrag prüfen'));
      await _tippe(tester, find.text('Zurücknehmen'));
      expect(_imDialog('Erledigten Termin bearbeiten'), findsOneWidget);
      expect(_imDialog(fehler), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('fehlt der Vertrag beim Klick ins Menü, kommt eine Meldung', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.vertraege).insert(_vertrag('Internet', verlaengerung: 12));
      });
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Läuft weiter oder gekündigt'));
      // Gelöscht, bevor das nächste Bild steht: Das Menü ist noch zu sehen.
      await tester.runAsync(() async {
        await db.delete(db.vertraege).go();
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await _tippe(tester, find.text('Läuft weiter …'));
      expect(find.text('Den Vertrag gibt es nicht mehr.'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('ohne Vertrag ist „Gekündigt – Enddatum eintragen …“ gesperrt', (tester) async {
      // Eine Kündigungsfrist, deren Vertrag die Übersicht nicht kennt.
      final liste = berechneTermine(stichtag: testStichtag, horizontMonate: 12, eintraege: [
        Termineintrag.kuendigungsfrist(
          vertrag: 'Internet',
          aktiv: true,
          kuendigenBis: DateTime.utc(2026, 12, 20),
          vertragId: 42,
          kuendbaresEnde: DateTime.utc(2027, 1, 31),
        ),
      ]);
      await starteApp(
        tester,
        ueberschreiben: [terminlisteProvider.overrideWithValue(AsyncData(liste))],
      );
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Erledigt oder gekündigt'));

      MenuItemButton punkt(String text) =>
          tester.widget<MenuItemButton>(find.widgetWithText(MenuItemButton, text));
      expect(punkt('Erledigt …').onPressed, isNotNull);
      expect(punkt('Gekündigt – Enddatum eintragen …').onPressed, isNull);
      await beendeApp(tester);
    });

    testWidgets('solange eine Quelle lädt, nennt der Verlauf nichts als gelöscht', (tester) async {
      final eigene = StreamController<List<TerminZeile>>();
      addTearDown(() => unawaited(eigene.close()));
      // Verträge und Zähler sind geladen, solange der Schalter steht.
      final geladen = ValueNotifier(true);
      addTearDown(geladen.dispose);
      AsyncValue<List<T>> quelle<T>(Ref ref) {
        void neu() => ref.invalidateSelf();
        geladen.addListener(neu);
        ref.onDispose(() => geladen.removeListener(neu));
        return geladen.value ? AsyncData(<T>[]) : const AsyncLoading();
      }

      await starteApp(
        tester,
        vorbereiten: (db) async {
          final repo = ErledigteTermineRepository(db);
          Future<void> haken(Terminart art, String kennung, String bezeichnung) => repo.abhaken(
                schluessel: (art: art, kennung: kennung, anlass: '2026-10-01'),
                erledigtAm: DateTime.utc(2026, 10, 2),
                bezeichnung: bezeichnung,
                bereich: 'Verträge',
              );
          await haken(Terminart.sonderkuendigungVertrag, '5', 'Sonderkündigung: Gas');
          await haken(Terminart.sonderkuendigungZaehler, '9', 'Sonderkündigung: Wärme');
          await haken(Terminart.eigener, '7', 'Zahnarzt');
        },
        ueberschreiben: [
          terminlisteProvider.overrideWithValue(const AsyncData(Terminliste([]))),
          // Die eigenen Termine laden, bis der Test sie liefert.
          eigeneTermineProvider.overrideWith((ref) => eigene.stream),
          vertragsuebersichtProvider.overrideWith(quelle<VertragMitStand>),
          zaehleruebersichtProvider.overrideWith(quelle<ZaehlerMitStand>),
        ],
      );
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      expect(find.text('Sonderkündigung: Gas'), findsOneWidget);
      expect(find.text('Sonderkündigung: Wärme'), findsOneWidget);
      expect(find.text('Zahnarzt'), findsOneWidget);
      expect(find.text('Vertrag gelöscht'), findsOneWidget);
      expect(find.text('Zähler gelöscht'), findsOneWidget);
      expect(find.text('Termin gelöscht'), findsNothing);

      geladen.value = false;
      await tester.pumpAndSettle();
      expect(find.text('Sonderkündigung: Gas'), findsOneWidget);
      expect(find.textContaining('gelöscht'), findsNothing);

      geladen.value = true;
      eigene.add(const []);
      await tester.pumpAndSettle();
      expect(find.text('Vertrag gelöscht'), findsOneWidget);
      expect(find.text('Zähler gelöscht'), findsOneWidget);
      expect(find.text('Termin gelöscht'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  testWidgets('scheitert das Schreiben, bleibt der Termindialog offen und nennt den Fehler',
      (tester) async {
    late _KlemmendeTermine repo;
    final db = await starteApp(
      tester,
      vorbereiten: (db) async {
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 12, 10),
              termin: 'Zahnarzt',
              bereich: const Value('Gesundheit'),
            ));
      },
      ueberschreiben: [
        termineRepositoryProvider
            .overrideWith((ref) => repo = _KlemmendeTermine(ref.watch(datenbankProvider))),
      ],
    );
    await _oeffneTermine(tester);
    await _tippe(tester, find.text('Zahnarzt').last);
    await tester.enterText(_feld('Notiz'), 'Kontrolle');
    await _tippe(tester, find.text('Speichern'));

    expect(tester.takeException(), isNull);
    expect(_imDialog('Termin bearbeiten'), findsOneWidget);
    expect(_imDialog('Der Termin ließ sich nicht speichern. (Bad state: Platte voll)'),
        findsOneWidget);
    expect(tester.widget<Dialograhmen>(find.byType(Dialograhmen)).onSpeichern, isNotNull);
    expect(tester.widget<Dialograhmen>(find.byType(Dialograhmen)).onLoeschen, isNotNull);

    await _tippe(tester, find.text('Löschen'));
    await _tippe(tester, find.text('Löschen').last);
    expect(tester.takeException(), isNull);
    expect(_imDialog('Termin bearbeiten'), findsOneWidget);
    expect(_imDialog('Der Termin ließ sich nicht löschen. (Bad state: Platte voll)'),
        findsOneWidget);
    expect(find.textContaining('ließ sich nicht speichern'), findsNothing);

    repo.klemmt = false;
    await _tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect((await _gespeichert(tester, db)).single.notiz, 'Kontrolle');
    await beendeApp(tester);
  });

  testWidgets('bei 1100 × 700 steht nach dem letzten Haken der Leertext ganz da', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _oeffneTermine(tester);
    await _suchen(tester, 'freistellungsauftrag');

    // Das Häkchen liegt rechts außen: Die Tabelle rollt dafür waagrecht.
    final haekchen = find.byTooltip('Abhaken');
    await tester.ensureVisible(haekchen);
    await tester.pumpAndSettle();
    final karte = tester.getRect(find.byType(Datentabelle));
    expect(tester.getRect(_inTabelle('Datum')).left, lessThan(karte.left));
    await _tippe(tester, haekchen);
    await _tippe(tester, find.text('Abhaken'));

    expect(tester.takeException(), isNull);
    final leer = tester.getRect(find.text('Keine Termine für diese Auswahl.'));
    expect(leer.left, greaterThanOrEqualTo(karte.left));
    expect(tester.getRect(_inTabelle('Datum')).left, greaterThanOrEqualTo(karte.left));
    await beendeApp(tester);
  });

  group('Zeilen der Liste', () {
    testWidgets('eine Reihe zeigt das überfällige und das nächste Vorkommen', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.termine).insert(_zaehlerreihe());
      });
      await _oeffneTermine(tester);
      expect(find.textContaining('2 Termine und Fristen'), findsOneWidget);
      expect(_kennzahlen(tester), [
        ('Dringend', '2', 'davon 1 überfällig'),
        ('Bald', '0', 'in 31 bis 90 Tagen'),
        ('Geplant', '0', 'später als 90 Tage'),
        ('Nächster Termin', '15.12.2026', 'Zählerstand notieren'),
      ]);
      // Kennzahl und Zeile; das überfällige Vorkommen steht am 15.11.
      expect(find.text('15.12.2026'), findsNWidgets(2));
      expect(find.text('15.11.2026'), findsOneWidget);
      expect(find.text('monatlich'), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('unter „Eigene Termine“ steht jeder Termin einmal', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.termine).insert(_zaehlerreihe());
        final oel = await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 12, 1),
              termin: 'Ölwechsel',
              bereich: const Value('Mobilität'),
            ));
        await ErledigteTermineRepository(db).abhaken(
          schluessel: (art: Terminart.eigener, kennung: '$oel', anlass: '2026-12-01'),
          erledigtAm: DateTime.utc(2026, 12, 1),
          bezeichnung: 'Ölwechsel',
          bereich: 'Mobilität',
        );
        // Am selben Tag wie das nächste Vorkommen der Reihe, aber später erfasst.
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 12, 15),
              termin: 'Abfallkalender',
            ));
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 6, 1),
              termin: 'Zahnarzt',
            ));
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Eigene Termine'));
      List<String?> inTabelle(Pattern muster) => [
            for (final t in tester.widgetList<Text>(find.descendant(
              of: find.byType(Datentabelle),
              matching: find.textContaining(muster),
            )))
              t.data,
          ];
      // Nach Datum, am selben Tag nach der Reihenfolge der Erfassung.
      expect(
        inTabelle(RegExp(r'^(Zahnarzt|Ölwechsel|Zählerstand notieren|Abfallkalender)$')),
        ['Zahnarzt', 'Ölwechsel', 'Zählerstand notieren', 'Abfallkalender'],
      );
      expect(
        inTabelle(RegExp(r'^\d\d\.\d\d\.\d{4}$')),
        ['01.06.2026', '01.12.2026', '15.12.2026', '15.12.2026'],
      );
      expect(
        [for (final c in tester.widgetList<StatusChip>(_zeilen)) c.text],
        ['Vergangen', 'Erledigt', 'Dringend', 'Dringend'],
      );
      // Vergangenes wird nicht mehr abgehakt, Erledigtes zurückgenommen.
      expect(find.byTooltip('Abhaken'), findsNWidgets(2));

      // Der erledigte Termin lässt sich hier zurücknehmen; ohne Notiz ohne Rückfrage.
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsNothing);
      expect(find.text('„Ölwechsel“ ist wieder offen.'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Erledigt'), findsNothing);
      expect(find.widgetWithText(StatusChip, 'Überfällig'), findsOneWidget);
      expect(find.byTooltip('Abhaken'), findsNWidgets(3));
      await beendeApp(tester);
    });

    testWidgets('unter „Eigene Termine“ steht eine Reihe mit ihrem nächsten offenen Vorkommen',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        final id = await db.into(db.termine).insert(_zaehlerreihe());
        await ErledigteTermineRepository(db).abhaken(
          schluessel: (art: Terminart.eigener, kennung: '$id', anlass: '2026-12-15'),
          erledigtAm: DateTime.utc(2026, 12, 2),
          bezeichnung: 'Zählerstand notieren',
          bereich: 'Zähler',
        );
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Eigene Termine'));
      // Das abgehakte 15.12. ist übersprungen.
      expect(_zeilen, findsOneWidget);
      expect(_inTabelle('15.01.2027'), findsOneWidget);
      expect(_inTabelle('15.12.2026'), findsNothing);
      expect(tester.widget<StatusChip>(_zeilen).text, 'Bald');
      expect(find.byTooltip('Abhaken'), findsOneWidget);
      expect(find.byTooltip('Zurücknehmen'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('eigene Termine zeigen Rhythmus und Notiz unter dem Namen', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2027, 3, 15),
              termin: 'Hauptuntersuchung',
              wiederholenMonate: const Value(24),
              notiz: const Value('Termin bei DEKRA\nUnterlagen im Handschuhfach'),
            ));
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2027, 6, 30),
              termin: 'Personalausweis läuft ab',
              wiederholenMonate: const Value(120),
            ));
        await db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2027, 1, 10),
              termin: 'Reisepass',
            ));
      });
      await _oeffneTermine(tester);
      expect(find.text('alle 2 Jahre · Termin bei DEKRA'), findsOneWidget);
      expect(find.text('alle 10 Jahre'), findsOneWidget);
      // Ohne Zusatz bleibt die Zeile einzeilig.
      expect(find.widgetWithText(Zweizeilig, 'Reisepass'), findsNothing);
      // Zeile und Kennzahl „Nächster Termin“.
      expect(_inTabelle('Reisepass'), findsOneWidget);
      // Die ganze Notiz steht im Tooltip.
      expect(
        find.byTooltip('Termin bei DEKRA\nUnterlagen im Handschuhfach'),
        findsOneWidget,
      );

      // Die Suche findet auch die Notiz.
      await _suchen(tester, 'handschuh');
      expect(_zeilen, findsOneWidget);
      expect(find.text('Hauptuntersuchung'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Termine anderer Module führen in ihr Modul', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await (db.update(db.ausgaben)..where((a) => a.bezeichnung.equals('Kfz-Steuer')))
            .write(AusgabenCompanion(beginn: Value(DateTime.utc(2024, 3, 10))));
        await (db.update(db.einnahmen)
              ..where((e) => e.bezeichnung.equals('Weihnachtsgeld (netto)')))
            .write(EinnahmenCompanion(beginn: Value(DateTime.utc(2024, 3, 10))));
      });
      await _oeffneTermine(tester);

      await _suchen(tester, 'pflichtabgabe');
      await _tippe(tester, find.text('Steuererklärung 2026 (Pflichtabgabe)'));
      expect(find.text('Steuer 2026'), findsOneWidget);

      await _oeffneTermine(tester);
      await _suchen(tester, 'beitrag fällig: kfz');
      expect(find.byTooltip('Abhaken'), findsNothing);
      await _tippe(tester, find.textContaining('Beitrag fällig: Kfz-Versicherung'));
      expect(find.text('Neuer Vertrag'), findsOneWidget);

      await _oeffneTermine(tester);
      await _suchen(tester, 'kfz-steuer');
      final kfz = 'Ausgabe fällig: Kfz-Steuer (${euro(168)})';
      expect(find.text(kfz), findsOneWidget);
      expect(find.text('Einnahmen & Ausgaben'), findsWidgets);
      expect(find.text('10.03.2027'), findsOneWidget);
      expect(find.text('in 97 Tagen'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Geplant'), findsOneWidget);
      expect(find.byTooltip('Abhaken'), findsNothing);
      await _tippe(tester, find.text(kfz));
      // „Einnahmen & Ausgaben“ öffnet gleich den Reiter „Ausgaben“.
      expect(find.text('Warmmiete'), findsOneWidget);

      // Eine fällige Einnahme öffnet den Reiter „Einnahmen“.
      await _oeffneTermine(tester);
      await _suchen(tester, 'weihnachtsgeld');
      final geld = 'Einnahme fällig: Weihnachtsgeld (netto) (${euro(1400)})';
      expect(find.byTooltip('Abhaken'), findsNothing);
      await _tippe(tester, find.text(geld));
      expect(find.text('Weihnachtsgeld (netto)'), findsOneWidget);
      expect(find.text('Warmmiete'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('der Leerzustand nennt alle Quellen', (tester) async {
      await starteApp(tester);
      await _oeffneTermine(tester);
      expect(
        find.text('Kündigungsfristen, fällige Beiträge, Einnahmen und Ausgaben mit Zahltag, '
            'Zählerablesungen, letzte Kreditraten, Zinsbindung, Sparziele, Abrechnungen und '
            'Steuerfristen erscheinen hier von selbst, sobald sie erfasst sind. Eigene Termine '
            'wie TÜV oder Ausweis trägst du selbst ein.'),
        findsOneWidget,
      );
      expect(
        find.text('0 Termine und Fristen aus Verträgen, Einnahmen & Ausgaben, Zählern, '
            'Krediten, Baufinanzierung, Sparzielen, Abrechnungen, Steuer und eigenen Einträgen'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });
  });
}

/// Sucht [text] im Suchfeld der Liste.
Future<void> _suchen(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.pumpAndSettle();
}

/// Drückt Strg und [taste].
Future<void> _strg(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(taste);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

/// Ein Repository, das jeden Haken festhält: Zurücknehmen scheitert.
class _GesperrtesRepository extends ErledigteTermineRepository {
  _GesperrtesRepository(super.db);

  @override
  Future<ErledigterTerminZeile?> zuruecknehmen(int id) async => throw StateError('gesperrt');

  @override
  Future<ErledigterTerminZeile?> zuruecknehmenSchluessel(Terminschluessel s) async =>
      throw StateError('gesperrt');
}

/// Eigene Termine, deren Speichern und Löschen scheitern, solange [klemmt] gilt.
class _KlemmendeTermine extends TermineRepository {
  _KlemmendeTermine(super.db);

  bool klemmt = true;

  @override
  Future<void> speichern(TermineCompanion daten, {int? id}) async {
    if (klemmt) throw StateError('Platte voll');
    return super.speichern(daten, id: id);
  }

  @override
  Future<void> loeschen(int id) async {
    if (klemmt) throw StateError('Platte voll');
    return super.loeschen(id);
  }
}

/// Ein monatlicher Vertrag ab 01.01.2025 mit 24 Monaten Mindestlaufzeit und
/// einem Monat Kündigungsfrist: Zu kündigen war er bis 30.11.2026.
VertraegeCompanion _vertrag(String name, {required int verlaengerung}) =>
    VertraegeCompanion.insert(
      name: name,
      kategorie: 'Telefon & Internet',
      betrag: 30,
      intervall: 'monatlich',
      beginn: Value(DateTime.utc(2025, 1, 1)),
      mindestlaufzeitMonate: const Value(24),
      verlaengerungMonate: Value(verlaengerung),
      kuendigungsfristMonate: const Value(1),
    );
