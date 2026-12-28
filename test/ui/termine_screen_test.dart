import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/termine_repository.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/zuschuesse/bewilligung.dart' show Bewilligung;
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/shell/seitenleiste.dart';
import 'package:finanzplanung/ui/steuer/vorauszahlungen_anbieter.dart';
import 'package:finanzplanung/ui/termine/termine_anbieter.dart';
import 'package:finanzplanung/ui/termine/titelhinweis.dart';
import 'package:finanzplanung/ui/vertraege/vertraege_anbieter.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/dialograhmen.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/bewilligungen_anbieter.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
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
    // die Abgabefrist der Steuererklärung, das Ende der Abrechnungsjahre von drei
    // Zählern und drei fällige Jahresbeiträge
    // (Kfz-Versicherung am 02.01.2027, Hausrat und Privathaftpflicht am 01.07.2027).
    expect(find.textContaining('34 Termine und Fristen'), findsOneWidget);
    expect(_kennzahlen(tester), [
      ('Dringend', '8', 'davon 1 überfällig'),
      ('Bald', '7', 'in 31 bis 90 Tagen'),
      ('Geplant', '19', 'später als 90 Tage'),
      ('Nächster Termin', '31.12.2026', 'Kündigungsfrist: Internet & Festnetz'),
    ]);

    // Die Nachzahlung vom 14.11. ist seit 19 Tagen fällig.
    expect(find.text('Abrechnung: Nebenkostenabrechnung'), findsOneWidget);
    expect(find.text('vor 19 Tagen'), findsOneWidget);
    expect(find.text('Überfällig'), findsOneWidget);
    // Sechs Termine am 31.12.: zwei Kündigungsfristen, zwei Abrechnungsjahre und
    // zwei eigene.
    expect(find.text('in 28 Tagen'), findsNWidgets(6));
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
    expect(_zeilen, findsNWidgets(8));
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
    expect(
      find.text('Steuererklärung 2026 (Pflichtabgabe – Renten neben dem Lohn)'),
      findsOneWidget,
    );
    expect(find.text('02.08.2027'), findsOneWidget);
    expect(find.text('in 242 Tagen'), findsOneWidget);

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
    expect(find.textContaining('35 Termine und Fristen'), findsOneWidget);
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
    expect(find.textContaining('32 Termine und Fristen'), findsOneWidget);
    expect(_kennzahlen(tester)[2], ('Geplant', '17', 'später als 90 Tage'));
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
      expect(find.textContaining('33 Termine und Fristen'), findsOneWidget);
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
      for (final suche in ['beitrag fällig', 'zählerablesung']) {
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
      // Abgehakt wird die Erklärung selbst, nicht der Termin.
      expect(_imDialog('Steuererklärung 2026 abgegeben'), findsOneWidget);
      expect(_imDialog('Termin erledigt'), findsNothing);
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

    // Unter „Eigene Termine“ bleibt die Zeile stehen: Wo eben „Abhaken“ war,
    // liegt der Fokus danach auf „Zurücknehmen“ und umgekehrt.
    testWidgets('eine gehaltene Eingabetaste hakt einen eigenen Termin ab und lässt den Haken',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) => _termin(db, 'TÜV'));
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Eigene Termine'));
      await _tabBis(tester, 'Abhaken');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_imDialog('Termin erledigt'), findsOneWidget);

      await _halten(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsNothing);
      expect(_knopfImFokus(), 'Zurücknehmen');
      expect(await _terminhaken(tester, db), 1);
      await beendeApp(tester);
    });

    testWidgets('eine gehaltene Eingabetaste nimmt den Haken eines eigenen Termins zurück und '
        'öffnet nichts', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) => _abgehakterTermin(db, 'TÜV'));
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Eigene Termine'));
      await _tabBis(tester, 'Zurücknehmen');

      await _halten(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsNothing);
      expect(_knopfImFokus(), 'Abhaken');
      expect(await _terminhaken(tester, db), 0);
      await beendeApp(tester);
    });

    // Der abgehakte Posten verschwindet aus der Liste; der Fokus liegt danach
    // auf „Abhaken“ der nächsten Zeile.
    testWidgets('eine gehaltene Eingabetaste hakt einen einmaligen Posten ab und öffnet nicht den '
        'nächsten', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');
        for (final name in ['Müllgebühren', 'Hundesteuer', 'Heizöl']) {
          await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
                name: name,
                faelligAm: Value(DateTime.utc(2026, 12, 1)),
                betrag: -80,
              ));
        }
      });
      await _oeffneTermine(tester);
      expect(find.byTooltip('Abhaken'), findsNWidgets(3));
      await _tabBis(tester, 'Abhaken');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_imDialog('Einmaligen Posten abhaken'), findsOneWidget);

      await _halten(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsNothing);
      expect(_knopfImFokus(), 'Abhaken');
      expect(find.byTooltip('Abhaken'), findsNWidgets(2));
      final posten = (await tester.runAsync(() => db.select(db.abrechnungen).get()))!;
      expect(posten.where((a) => a.bezahltAm != null), hasLength(1));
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

  // Die Mappe setzt den Tag „offen ab“ auf den 01.01.2026: Die Nachzahlung vom
  // 14.11.2026 ist am Stichtag 03.12.2026 überfällig und steht als Termin da.
  group('Einmalige Posten', () {
    testWidgets('das Häkchen hakt den Posten ab, „Rückgängig“ nimmt den Haken zurück',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      final vorher = _kennzahlen(tester);

      await _suchen(tester, 'abrechnung: nebenkosten');
      expect(_zeilen, findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Überfällig'), findsOneWidget);
      // Häkchen und Pfeil wie bei anderen Terminen aus Modulen.
      expect(find.byTooltip('Abhaken'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(Datentabelle), matching: find.byIcon(Icons.chevron_right)),
        findsOneWidget,
      );
      await _tippe(tester, find.byTooltip('Abhaken'));
      expect(_imDialog('Einmaligen Posten abhaken'), findsOneWidget);
      expect(_imDialog('Termin erledigt'), findsNothing);
      expect(
        _imDialog('„Nebenkostenabrechnung“ · fällig am 14.11.2026 · geplant -242,25\u00A0€'),
        findsOneWidget,
      );
      expect(_inhalt(tester, 'Bezahlt am'), '03.12.2026');
      expect(_inhalt(tester, 'Tatsächlicher Betrag'), '');
      await _tippe(tester, find.text('Abhaken'));

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('„$_nebenkosten“ ist erledigt.'), findsOneWidget);
      // Der Haken steht am Posten – ohne Betrag heißt „wie geplant“ –, nie
      // unter den erledigten Terminen.
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'),
          (DateTime.utc(2026, 12, 3), null));
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);
      expect(find.text('Keine Termine für diese Auswahl.'), findsOneWidget);
      await _suchen(tester, '');
      expect(find.textContaining('33 Termine und Fristen'), findsOneWidget);
      expect(_kennzahlen(tester).first, ('Dringend', '7', 'in den nächsten 30 Tagen'));

      await _tippe(tester, find.text('Rückgängig'));
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'), (null, null));
      expect(_kennzahlen(tester), vorher);
      expect(_inTabelle(_nebenkosten), findsOneWidget);
      expect(find.textContaining('nicht mehr abgehakt'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('der Verlauf zeigt den Posten mit abweichendem Betrag und bearbeitet ihn',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      final vorher = _kennzahlen(tester);
      await _suchen(tester, 'abrechnung: nebenkosten');
      await _tippe(tester, find.byTooltip('Abhaken'));
      await tester.enterText(_feld('Tatsächlicher Betrag'), '260');
      await _tippe(tester, find.text('Abhaken'));
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'),
          (DateTime.utc(2026, 12, 3), -260.0));

      await _suchen(tester, '');
      await _tippe(tester, _chip('Erledigt'));
      const notiz = 'Tatsächlich -260,00\u00A0€ statt -242,25\u00A0€';
      for (final text in ['03.12.2026', _nebenkosten, '14.11.2026', 'Abrechnungen', notiz]) {
        expect(_inTabelle(text), findsOneWidget, reason: text);
      }
      // Gefunden über Termin, Bereich und Notiz – den Betrag auch mit dem
      // Leerzeichen, das man tippt.
      for (final suche in ['nebenkosten', 'abrechnungen', 'TATSÄCHLICH', '-260,00 €']) {
        await _suchen(tester, suche);
        expect(_inTabelle(_nebenkosten), findsOneWidget, reason: suche);
      }
      await _suchen(tester, 'stromzähler');
      expect(find.text('Keine Termine für diese Auswahl.'), findsOneWidget);
      await _suchen(tester, '');

      // Ein Klick auf die Zeile bearbeitet den Haken; gemeldet wird nichts.
      await _tippe(tester, _inTabelle(_nebenkosten));
      expect(_imDialog('Abgehakten Posten bearbeiten'), findsOneWidget);
      expect(_inhalt(tester, 'Bezahlt am'), '03.12.2026');
      expect(_inhalt(tester, 'Tatsächlicher Betrag'), '260,00');
      await tester.enterText(_feld('Bezahlt am'), '01.12.2026');
      await _tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing);
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'),
          (DateTime.utc(2026, 12, 1), -260.0));
      expect(_inTabelle('01.12.2026'), findsOneWidget);
      expect(find.textContaining('nicht mehr abgehakt'), findsNothing);

      // „Zurücknehmen“ im Dialog fragt mit dem Namen des Postens nach.
      await _tippe(tester, _inTabelle(_nebenkosten));
      await _tippe(tester, find.text('Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsOneWidget);
      expect(
        find.text('„Nebenkostenabrechnung“ ist danach nicht mehr abgehakt. Datum und '
            'tatsächlicher Betrag gehen verloren.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Abbrechen').last);
      expect(_imDialog('Abgehakten Posten bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.byType(Dialog), findsNothing);
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'),
          (DateTime.utc(2026, 12, 1), -260.0));

      // Mit abweichendem Betrag fragt das Symbol erst nach – auch hier mit
      // dem Namen des Postens, nicht mit dem Termintext „Abrechnung: …“.
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsOneWidget);
      expect(
        find.text('„Nebenkostenabrechnung“ ist danach nicht mehr abgehakt. Datum und '
            'tatsächlicher Betrag gehen verloren.'),
        findsOneWidget,
      );
      await _tippe(tester, find.text('Abbrechen'));
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'),
          (DateTime.utc(2026, 12, 1), -260.0));
      expect(find.textContaining('nicht mehr abgehakt'), findsNothing);

      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      await _tippe(tester, find.text('Zurücknehmen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('„$_nebenkosten“ ist nicht mehr abgehakt.'), findsOneWidget);
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'), (null, null));
      expect(find.text('Noch keine erledigten Termine.'), findsOneWidget);
      await _tippe(tester, _chip('Alle'));
      expect(_kennzahlen(tester), vorher);
      await beendeApp(tester);
    });

    testWidgets('im Jahresplan abgehakte Posten fehlen in der Liste und stehen im Verlauf',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await ladeMappe(db);
        await _abhakenAm(db, 'Nebenkostenabrechnung', DateTime.utc(2026, 11, 20));
        // Wie geplant, einmal mit und einmal ohne festgehaltenen Betrag.
        await _abhakenAm(db, 'Jahresabrechnung Kaltwasser', DateTime.utc(2026, 12, 3),
            wieGeplant: true);
        await _abhakenAm(db, 'Jahresabrechnung Gas Heizung', DateTime.utc(2026, 12, 3));
        // Ein abgehakter Termin am selben Tag, dessen Termin es nicht mehr gibt.
        await ErledigteTermineRepository(db).abhaken(
          schluessel: (art: Terminart.eigener, kennung: '999', anlass: '2026-12-01'),
          erledigtAm: DateTime.utc(2026, 12, 3),
          bezeichnung: 'Ölwechsel',
          bereich: 'Mobilität',
        );
      });
      await _oeffneTermine(tester);
      expect(find.text(_nebenkosten), findsNothing);
      expect(find.textContaining('31 Termine und Fristen'), findsOneWidget);
      expect(_kennzahlen(tester).take(2), [
        ('Dringend', '7', 'in den nächsten 30 Tagen'),
        ('Bald', '5', 'in 31 bis 90 Tagen'),
      ]);

      await _tippe(tester, _chip('Erledigt'));
      // Der zuletzt erledigte zuerst; am selben Tag erst die Termine, dann die
      // Posten, der zuletzt erfasste zuerst.
      expect(
        [
          for (final t in tester.widgetList<Text>(find.descendant(
            of: find.byType(Datentabelle),
            matching: find.textContaining(RegExp(r'^(Ölwechsel|Abrechnung: .*)$')),
          )))
            t.data,
        ],
        [
          'Ölwechsel',
          'Abrechnung: Jahresabrechnung Gas Heizung',
          'Abrechnung: Jahresabrechnung Kaltwasser',
          _nebenkosten,
        ],
      );
      // Ohne abweichenden Betrag steht keine Notiz da – auch nicht beim Ölwechsel.
      expect(_inTabelle('–'), findsNWidgets(4));
      expect(find.textContaining('Tatsächlich'), findsNothing);

      // Ohne abweichenden Betrag nimmt das Symbol den Haken ohne Rückfrage zurück.
      await _tippe(
        tester,
        find.descendant(
          of: _verlaufszeile('Abrechnung: Jahresabrechnung Kaltwasser'),
          matching: find.byTooltip('Zurücknehmen'),
        ),
      );
      expect(find.text('Haken zurücknehmen?'), findsNothing);
      expect(
        find.text('„Abrechnung: Jahresabrechnung Kaltwasser“ ist nicht mehr abgehakt.'),
        findsOneWidget,
      );
      expect(await _postenhaken(tester, db, 'Jahresabrechnung Kaltwasser'), (null, null));

      // „Zurücknehmen“ im Dialog meldet mit dem Termintext.
      await _tippe(tester, _inTabelle(_nebenkosten));
      expect(_imDialog('Abgehakten Posten bearbeiten'), findsOneWidget);
      expect(_inhalt(tester, 'Bezahlt am'), '20.11.2026');
      await _tippe(tester, find.text('Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('„$_nebenkosten“ ist nicht mehr abgehakt.'), findsOneWidget);
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'), (null, null));

      await _tippe(tester, _chip('Alle'));
      expect(find.text(_nebenkosten), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Überfällig'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('die Notiz im Verlauf vergleicht die Beträge, wie sie dastehen; ohne Unterschied '
        'fragt das Symbol nicht nach', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');
        await _bezahlterPosten(db, 'Wasserdreier', plan: -100.005, ist: -100);
        await _bezahlterPosten(db, 'Portoachtel', plan: -1.125, ist: -1.12);
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      expect(
        [
          for (final t in tester.widgetList<Text>(find.textContaining('Tatsächlich'))) t.data,
        ],
        ['Tatsächlich -1,12\u00A0€ statt -1,13\u00A0€'],
      );

      await _tippe(
        tester,
        find.descendant(
          of: _verlaufszeile('Abrechnung: Wasserdreier'),
          matching: find.byTooltip('Zurücknehmen'),
        ),
      );
      expect(find.text('Haken zurücknehmen?'), findsNothing);
      expect(await _postenhaken(tester, db, 'Wasserdreier'), (null, null));
      await beendeApp(tester);
    });

    for (final abstand in [80, 300, 450]) {
      testWidgets('ein Doppelklick auf „Zurücknehmen“ im Verlauf ($abstand ms) nimmt nur einen '
          'Haken zurück', (tester) async {
        final db = await starteApp(tester, vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');
          for (final name in ['Müllgebühren', 'Hundesteuer', 'Heizöl']) {
            await _bezahlterPosten(db, name, plan: -80);
          }
        });
        await _oeffneTermine(tester);
        await _tippe(tester, _chip('Erledigt'));
        // Der zuletzt erfasste steht oben.
        final stelle = tester.getCenter(find.byTooltip('Zurücknehmen').first);
        await tester.tapAt(stelle);
        for (var i = 0; i < abstand ~/ 10; i++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(find.byTooltip('Zurücknehmen'), findsNWidgets(2));
        await tester.tapAt(stelle);
        await tester.pumpAndSettle();
        expect(find.text('„Abrechnung: Heizöl“ ist nicht mehr abgehakt.'), findsOneWidget);
        expect(await _postenhaken(tester, db, 'Heizöl'), (null, null));
        expect(await _postenhaken(tester, db, 'Hundesteuer'), (DateTime.utc(2026, 12, 2), null));

        // Danach wirkt ein neuer Klick auf dieselbe Stelle.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tapAt(stelle);
        await tester.pumpAndSettle();
        expect(await _postenhaken(tester, db, 'Hundesteuer'), (null, null));
        expect(await _postenhaken(tester, db, 'Müllgebühren'), (DateTime.utc(2026, 12, 2), null));
        await beendeApp(tester);
      });
    }

    testWidgets('ein Doppelklick auf „Zurücknehmen“ im Verlauf nimmt auch bei eigenen Terminen nur '
        'einen Haken zurück', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        for (final name in ['TÜV', 'Ölwechsel', 'Reifen wechseln']) {
          await _abgehakterTermin(db, name);
        }
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      expect(find.byTooltip('Zurücknehmen'), findsNWidgets(3));
      await _zweiKlicks(tester, find.byTooltip('Zurücknehmen').first, abstand: 300);
      expect(await _terminhaken(tester, db), 2);
      expect(find.byTooltip('Zurücknehmen'), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('ein Doppelklick auf einen Termin im Verlauf lässt den Posten darunter abgehakt',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');
        await _abgehakterTermin(db, 'TÜV');
        await _bezahlterPosten(db, 'Hundesteuer', plan: -80);
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      // Am selben Tag steht der Termin über dem Posten.
      await _zweiKlicks(tester, find.byTooltip('Zurücknehmen').first, abstand: 300);
      expect(await _terminhaken(tester, db), 0);
      expect(await _postenhaken(tester, db, 'Hundesteuer'), (DateTime.utc(2026, 12, 2), null));
      await beendeApp(tester);
    });

    testWidgets('zwei Klicks auf „Zurücknehmen“ im Verlauf nach 600 ms nehmen zwei Haken zurück',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');
        for (final name in ['Müllgebühren', 'Hundesteuer', 'Heizöl']) {
          await _bezahlterPosten(db, name, plan: -80);
        }
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      await _zweiKlicks(tester, find.byTooltip('Zurücknehmen').first, abstand: 600);
      expect(await _postenhaken(tester, db, 'Heizöl'), (null, null));
      expect(await _postenhaken(tester, db, 'Hundesteuer'), (null, null));
      expect(await _postenhaken(tester, db, 'Müllgebühren'), (DateTime.utc(2026, 12, 2), null));
      await beendeApp(tester);
    });

    testWidgets('ein übergangener Klick auf „Zurücknehmen“ im Verlauf verlängert die Sperre nicht',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        for (final name in ['TÜV', 'Ölwechsel', 'Reifen wechseln', 'Ausweis']) {
          await _abgehakterTermin(db, name);
        }
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      // Klicks bei 0, 300 und 600 ms: Der zweite fällt in die Sperre, der
      // dritte liegt nach ihrem Ende.
      final stelle = tester.getCenter(find.byTooltip('Zurücknehmen').first);
      await tester.tapAt(stelle);
      for (var klick = 0; klick < 2; klick++) {
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        await tester.tapAt(stelle);
      }
      await tester.pumpAndSettle();
      expect(await _terminhaken(tester, db), 2);
      await beendeApp(tester);
    });

    testWidgets('eine gehaltene Eingabetaste nimmt im Verlauf auch bei eigenen Terminen nur einen '
        'Haken zurück', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        for (final name in ['TÜV', 'Ölwechsel', 'Reifen wechseln']) {
          await _abgehakterTermin(db, name);
        }
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      await _tabBis(tester, 'Zurücknehmen');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(await _terminhaken(tester, db), 2);
      for (var i = 0; i < 3; i++) {
        // Länger als die Sperre nach einem Klick: Nur die Taste selbst zählt.
        await tester.pump(const Duration(milliseconds: 600));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(await _terminhaken(tester, db), 2);
      await beendeApp(tester);
    });

    for (final (name, taste) in [
      ('Eingabetaste', LogicalKeyboardKey.enter),
      ('Eingabetaste des Ziffernblocks', LogicalKeyboardKey.numpadEnter),
      ('Leertaste', LogicalKeyboardKey.space),
    ]) {
      testWidgets('eine gehaltene $name nimmt im Verlauf nur einen Haken zurück', (tester) async {
        final db = await starteApp(tester, vorbereiten: (db) async {
          await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');
          for (final name in ['Müllgebühren', 'Hundesteuer', 'Heizöl']) {
            await _bezahlterPosten(db, name, plan: -80);
          }
        });
        await _oeffneTermine(tester);
        await _tippe(tester, _chip('Erledigt'));
        await _tabBis(tester, 'Zurücknehmen');

        await tester.sendKeyDownEvent(taste);
        await tester.pumpAndSettle();
        expect(await _postenhaken(tester, db, 'Heizöl'), (null, null));
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 600));
          await tester.sendKeyRepeatEvent(taste);
          await tester.pumpAndSettle();
        }
        await tester.sendKeyUpEvent(taste);
        expect(await _postenhaken(tester, db, 'Hundesteuer'), (DateTime.utc(2026, 12, 2), null));
        expect(await _postenhaken(tester, db, 'Müllgebühren'), (DateTime.utc(2026, 12, 2), null));
        await beendeApp(tester);
      });
    }

    testWidgets('ein abgehakter Posten ohne Fälligkeit und außerhalb des Plans steht im Verlauf',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');
        await db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
              name: 'Kaution',
              betrag: 500,
              beruecksichtigen: const Value(false),
              bezahltAm: Value(DateTime.utc(2019, 2, 28)),
            ));
      });
      await _oeffneTermine(tester);
      // Sonst gibt es nichts – der Verlauf bleibt trotzdem erreichbar.
      expect(find.text('Noch keine Termine'), findsNothing);
      expect(find.textContaining('0 Termine und Fristen'), findsOneWidget);
      await _tippe(tester, _chip('Erledigt'));
      expect(_zeilen, findsNothing);
      for (final text in ['28.02.2019', 'Abrechnung: Kaution', 'Abrechnungen']) {
        expect(_inTabelle(text), findsOneWidget, reason: text);
      }
      // „Zum Termin“ und „Notiz“.
      expect(_inTabelle('–'), findsNWidgets(2));

      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsNothing);
      expect(find.text('„Abrechnung: Kaution“ ist nicht mehr abgehakt.'), findsOneWidget);
      expect(await _postenhaken(tester, db, 'Kaution'), (null, null));
      expect(find.text('Noch keine Termine'), findsOneWidget);
      await beendeApp(tester);
    });

    for (final (offenAb, mitTermin) in [('2026-11-14', true), ('2026-11-15', false)]) {
      testWidgets('mit „offen ab“ $offenAb ist die Nachzahlung vom 14.11. '
          '${mitTermin ? 'überfällig' : 'vergangen und kein Termin'}', (tester) async {
        await starteApp(tester, vorbereiten: (db) async {
          await ladeMappe(db);
          await db.setzeEinstellung(Einstellung.einmaligOffenAb, offenAb);
        });
        await _oeffneTermine(tester);
        if (mitTermin) {
          expect(find.textContaining('34 Termine und Fristen'), findsOneWidget);
          expect(_kennzahlen(tester).first, ('Dringend', '8', 'davon 1 überfällig'));
          await _suchen(tester, 'abrechnung: nebenkosten');
          expect(find.text('vor 19 Tagen'), findsOneWidget);
          // Überfällig steht rot da.
          expect(tester.widget<StatusChip>(_zeilen).text, 'Überfällig');
          expect(tester.widget<StatusChip>(_zeilen).typ, StatusTyp.kritisch);
          expect(find.byTooltip('Abhaken'), findsOneWidget);
        } else {
          // Was vor dem Update fällig war, gilt als erledigt.
          expect(find.textContaining('33 Termine und Fristen'), findsOneWidget);
          expect(_kennzahlen(tester).first, ('Dringend', '7', 'in den nächsten 30 Tagen'));
          expect(find.text(_nebenkosten), findsNothing);
          await _tippe(tester, _chip('Erledigt'));
          expect(find.text(_nebenkosten), findsNothing);
        }
        await beendeApp(tester);
      });
    }

    testWidgets('gibt es den Posten nicht mehr, öffnet das Häkchen nichts', (tester) async {
      final liste = berechneTermine(stichtag: testStichtag, horizontMonate: 24, eintraege: [
        Termineintrag.abrechnung(
          name: 'Nebenkostenabrechnung',
          beruecksichtigen: true,
          faelligAm: DateTime.utc(2026, 11, 14),
          abrechnungId: 4711,
        ),
      ]);
      final db = await starteApp(
        tester,
        ueberschreiben: [terminlisteProvider.overrideWithValue(AsyncData(liste))],
      );
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Abhaken'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Den einmaligen Posten gibt es nicht mehr.'), findsOneWidget);
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('wird der Posten gelöscht, während der Dialog offen ist, sagt der Dialog es',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      await _suchen(tester, 'abrechnung: nebenkosten');
      await _tippe(tester, find.byTooltip('Abhaken'));
      await tester.runAsync(() => (db.delete(db.abrechnungen)
            ..where((a) => a.name.equals('Nebenkostenabrechnung')))
          .go());
      await tester.pumpAndSettle();
      await _tippe(tester, find.text('Abhaken'));
      expect(_imDialog('Einmaligen Posten abhaken'), findsOneWidget);
      expect(_imDialog('Den einmaligen Posten gibt es nicht mehr.'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      expect(find.text('Keine Termine für diese Auswahl.'), findsOneWidget);
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('mit der Tastatur: Tab zum Häkchen, Enter öffnet, Enter hakt ab', (tester) async {
      final db = await starteApp(tester, vorbereiten: ladeMappe);
      await _oeffneTermine(tester);
      await _suchen(tester, 'abrechnung: nebenkosten');

      bool imHaekchen() {
        final knopf = FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<IconButton>();
        return knopf?.tooltip == 'Abhaken';
      }

      for (var i = 0; i < 100 && !imHaekchen(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(imHaekchen(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_imDialog('Einmaligen Posten abhaken'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('„$_nebenkosten“ ist erledigt.'), findsOneWidget);
      expect(await _postenhaken(tester, db, 'Nebenkostenabrechnung'),
          (DateTime.utc(2026, 12, 3), null));
      await beendeApp(tester);
    });
  });

  group('„Beitrag fällig“ mit Toleranz', () {
    for (final (tag, abstand, status) in [
      (9, 'vor 7 Tagen', 'Dringend'),
      (10, 'vor 8 Tagen', 'Überfällig'),
    ]) {
      testWidgets('„Beitrag fällig“ heißt am $tag.01.2027 „$status“', (tester) async {
        await starteApp(tester, vorbereiten: ladeMappe, uhr: () => DateTime(2027, 1, tag, 8));
        await _oeffneTermine(tester);
        await _suchen(tester, 'beitrag fällig: kfz');
        expect(_zeilen, findsOneWidget);
        expect(_inTabelle(abstand), findsOneWidget);
        expect(find.widgetWithText(StatusChip, status), findsOneWidget);
        // Auch innerhalb der Toleranz gibt es kein Häkchen.
        expect(find.byTooltip('Abhaken'), findsNothing);
        await beendeApp(tester);
      });
    }

    testWidgets('die Kachel „Dringend“ zählt beide, „davon … überfällig“ nur die roten',
        (tester) async {
      // Stichtag 03.12.2026; die Toleranz ist 7 Tage, beim Handy 0.
      Termineintrag beitrag(int id, String vertrag, int monat, int tag, {int toleranz = 7}) =>
          Termineintrag.beitragFaellig(
            vertragId: id,
            vertrag: vertrag,
            betrag: 50,
            datum: DateTime.utc(2026, monat, tag),
            toleranzTage: toleranz,
          );
      final liste = berechneTermine(stichtag: testStichtag, horizontMonate: 24, eintraege: [
        beitrag(1, 'Hausrat', 11, 25),
        beitrag(2, 'Haftpflicht', 11, 26),
        beitrag(3, 'Kfz', 11, 30),
        beitrag(4, 'Handy', 12, 2, toleranz: 0),
        beitrag(5, 'Rechtsschutz', 12, 3),
      ]);
      await starteApp(
        tester,
        ueberschreiben: [terminlisteProvider.overrideWithValue(AsyncData(liste))],
      );
      await _oeffneTermine(tester);
      expect(_kennzahlen(tester).first, ('Dringend', '5', 'davon 2 überfällig'));
      await _tippe(tester, _chip('Dringend'));
      expect(_zeilen, findsNWidgets(5));
      expect(
        [
          for (final t in tester.widgetList<Text>(find.descendant(
            of: find.byType(Datentabelle),
            matching: find.textContaining(RegExp(r'^(vor \d+ Tagen|gestern|heute)$')),
          )))
            t.data,
        ],
        ['vor 8 Tagen', 'vor 7 Tagen', 'vor 3 Tagen', 'gestern', 'heute'],
      );
      expect(
        [for (final c in tester.widgetList<StatusChip>(_zeilen)) (c.text, c.typ)],
        [
          ('Überfällig', StatusTyp.kritisch),
          ('Dringend', StatusTyp.warnung),
          ('Dringend', StatusTyp.warnung),
          ('Überfällig', StatusTyp.kritisch),
          ('Dringend', StatusTyp.warnung),
        ],
      );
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

  group('ein beim Schreiben geöffneter Kalender hält den Dialog nicht offen:', () {
    /// Öffnet während des Schreibens den Kalender und gibt dann frei.
    Future<void> kalenderUndFrei(WidgetTester tester, Completer<void> frei) async {
      await _tippe(tester, find.byTooltip('Kalender öffnen').first);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      frei.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('ließ sich nicht'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
    }

    testWidgets('Termin erledigt', (tester) async {
      final frei = Completer<void>();
      final db = await starteApp(
        tester,
        vorbereiten: (db) => db.into(db.termine).insert(TermineCompanion.insert(
              datum: DateTime.utc(2026, 11, 20),
              termin: 'TÜV',
              bereich: const Value('Mobilität'),
            )),
        ueberschreiben: [
          erledigteTermineRepositoryProvider
              .overrideWith((ref) => _LangsameHaken(ref.watch(datenbankProvider), frei)),
        ],
      );
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Abhaken'));
      await _tippe(tester, find.text('Abhaken'));
      await kalenderUndFrei(tester, frei);

      expect(find.text('„TÜV“ ist erledigt.'), findsOneWidget);
      expect(await tester.runAsync(() => db.select(db.erledigteTermine).get()), hasLength(1));
      await beendeApp(tester);
    });

    for (final zurueck in [false, true]) {
      testWidgets('Erledigten Termin bearbeiten, ${zurueck ? 'Zurücknehmen' : 'Speichern'}',
          (tester) async {
        final frei = Completer<void>();
        final db = await starteApp(tester, vorbereiten: _tuevMitNotiz, ueberschreiben: [
          erledigteTermineRepositoryProvider
              .overrideWith((ref) => _LangsameHaken(ref.watch(datenbankProvider), frei)),
        ]);
        await _oeffneTermine(tester);
        await _tippe(tester, _chip('Erledigt'));
        await _tippe(tester, find.text('TÜV'));
        if (zurueck) {
          await _tippe(tester, find.text('Zurücknehmen'));
          await _tippe(tester, find.text('Zurücknehmen').last);
        } else {
          await tester.enterText(_feld('Notiz'), 'neu');
          await _tippe(tester, find.text('Speichern'));
        }
        await kalenderUndFrei(tester, frei);

        final haken = (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!;
        expect([for (final h in haken) h.notiz], zurueck ? isEmpty : ['neu']);
        expect(find.text('„TÜV“ ist wieder offen.'), zurueck ? findsOneWidget : findsNothing);
        await beendeApp(tester);
      });
    }
  });

  for (final kalender in [true, false]) {
    testWidgets(
        '${kalender ? 'ein beim Speichern geöffneter Kalender' : 'eine beim Speichern geöffnete '
            'Auswahl'} hält den Termindialog nicht offen', (tester) async {
      final frei = Completer<void>();
      final db = await starteApp(tester, ueberschreiben: [
        termineRepositoryProvider
            .overrideWith((ref) => _LangsameTermine(ref.watch(datenbankProvider), frei)),
      ]);
      await _oeffneTermine(tester);
      await _tippe(tester, find.text('Neuer Termin').last);
      await tester.enterText(_feld('Termin'), 'Reisepass verlängern');
      await tester.enterText(_feld('Datum'), '15.01.2035');
      await _tippe(tester, find.text('Speichern'));
      await _tippe(
        tester,
        kalender
            ? find.byTooltip('Kalender öffnen').first
            : find.byType(DropdownButtonFormField<int?>),
      );
      expect(ModalRoute.of(tester.element(_feld('Termin')))!.isCurrent, isFalse);

      frei.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(DropdownMenuItem<int?>), findsNothing);
      expect((await _gespeichert(tester, db)).single.datum, DateTime.utc(2035, 1, 15));
      // Der Tag liegt hinter der Vorschau: Die Übersicht springt zu ihm.
      expect(tester.widget<AuswahlChip>(_chip('Eigene Termine')).ausgewaehlt, isTrue);
      await beendeApp(tester);
    });
  }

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
      await _tippe(
        tester,
        find.text('Steuererklärung 2026 (Pflichtabgabe – Renten neben dem Lohn)'),
      );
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
            'Zählerablesungen, letzte Kreditraten, Zinsbindung, Sparziele, Abrechnungen, '
            'Steuerfristen, Vorauszahlungen und Weiteranträge erscheinen hier von selbst, sobald '
            'sie erfasst sind. Eigene Termine wie TÜV oder Ausweis trägst du selbst ein.'),
        findsOneWidget,
      );
      expect(
        find.text('0 Termine und Fristen aus Verträgen, Einnahmen & Ausgaben, Zählern, '
            'Krediten, Baufinanzierung, Sparzielen, Abrechnungen, Steuer, Zuschüssen und '
            'eigenen Einträgen'),
        findsOneWidget,
      );
      await beendeApp(tester);
    });
  });

  group('Vorauszahlungen', () {
    testWidgets('das Häkchen trägt den Tag an der Rate ein und sonst nichts, „Rückgängig“ wirkt '
        'auch aus einem anderen Modul', (tester) async {
      late int id;
      final db = await _starteAm(tester, vorbereiten: (db) async {
        id = await _rate(db, _tag(2027, 3, 10), notiz: 'Lastschrift');
        await _rate(db, _tag(2027, 6, 10));
      });
      await _oeffneTermine(tester);
      expect(find.textContaining('2 Termine und Fristen'), findsOneWidget);
      expect(_kennzahlen(tester).first, ('Dringend', '1', 'davon 1 überfällig'));
      final vorher = (await _raten(tester, db)).map((r) => r.toJson()).toList();

      await _tippe(tester, find.byTooltip('Abhaken').first);
      expect(_imDialog('Vorauszahlung bezahlt'), findsOneWidget);
      expect(_imDialog('Termin erledigt'), findsNothing);
      expect(_inhalt(tester, 'Bezahlt am'), '15.03.2027');
      await tester.enterText(_feld('Bezahlt am'), '09.03.2027');
      await _tippe(tester, find.text('Abhaken'));

      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Die Vorauszahlung vom 10.03.2027 ist als bezahlt eingetragen.'),
          findsOneWidget);
      expect(find.textContaining('1 Termin aus Verträgen'), findsOneWidget);
      final nachher = (await _raten(tester, db)).map((r) => r.toJson()).toList();
      expect((await _raten(tester, db)).firstWhere((r) => r.id == id).bezahltAm,
          _tag(2027, 3, 9));
      expect(nachher[1], vorher[1]);
      expect({...nachher[0]}..remove('bezahltAm'), {...vorher[0]}..remove('bezahltAm'));
      expect(await _terminhaken(tester, db), 0);

      await _tippe(
        tester,
        find.descendant(of: find.byType(Seitenleiste), matching: find.text('Verträge')),
      );
      await _tippe(tester, find.text('Rückgängig'));
      expect((await _raten(tester, db)).map((r) => r.toJson()), vorher);
      expect(await _terminhaken(tester, db), 0);
      await beendeApp(tester);
    });

    testWidgets('gibt es die Rate nicht mehr, öffnet das Häkchen nichts', (tester) async {
      final liste = berechneTermine(stichtag: testStichtag, horizontMonate: 24, eintraege: [
        Termineintrag.steuervorauszahlung(
          vorauszahlungId: 4711,
          steuerjahr: 2026,
          bezeichnung: 'Steuervorauszahlung 2026 (${euro(275)})',
          tag: _tag(2026, 12, 10),
        ),
      ]);
      final db = await starteApp(
        tester,
        ueberschreiben: [terminlisteProvider.overrideWithValue(AsyncData(liste))],
      );
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Abhaken'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Diese Vorauszahlung gibt es nicht mehr.'), findsOneWidget);
      expect(await _terminhaken(tester, db), 0);
      await beendeApp(tester);
    });

    testWidgets('zwei Klicks auf das Häkchen, bevor der Dialog steht, öffnen einen',
        (tester) async {
      final db = await _starteAm(tester, vorbereiten: (db) => _rate(db, _tag(2027, 3, 10)));
      await _oeffneTermine(tester);
      final stelle = tester.getCenter(find.byTooltip('Abhaken'));
      await tester.tapAt(stelle);
      await tester.tapAt(stelle);
      await tester.pumpAndSettle();
      expect(_imDialog('Vorauszahlung bezahlt'), findsOneWidget);
      await _tippe(tester, find.text('Abhaken'));
      expect(find.byType(Dialog), findsNothing);
      expect((await _raten(tester, db)).single.bezahltAm, _tag(2027, 3, 15));
      await beendeApp(tester);
    });

    testWidgets('der Verlauf zeigt vier Raten mit ihrem Termin, dort lassen sie sich öffnen und '
        'zurücknehmen', (tester) async {
      final db = await _starteAm(tester, heute: DateTime(2028, 1, 10, 8), vorbereiten: (db) async {
        await _rate(db, _tag(2027, 3, 10), bezahltAm: _tag(2027, 3, 9));
        await _rate(db, _tag(2027, 6, 10), bezahltAm: _tag(2027, 6, 10), notiz: ' Lastschrift ');
        await _rate(db, _tag(2027, 9, 10), bezahltAm: _tag(2027, 9, 10));
        await _rate(db, _tag(2027, 12, 10), bezahltAm: _tag(2028, 1, 5));
      });
      await _oeffneTermine(tester);
      // Nur Bezahltes: Der Verlauf bleibt erreichbar.
      expect(find.text('Noch keine Termine'), findsNothing);
      expect(find.textContaining('0 Termine und Fristen'), findsOneWidget);
      await _tippe(tester, _chip('Erledigt'));
      final name = 'Steuervorauszahlung 2027 (${euro(275)})';
      expect(_tabellentexte(tester), [
        for (final (am, termin, notiz) in [
          ('05.01.2028', '10.12.2027', '–'),
          ('10.09.2027', '10.09.2027', '–'),
          ('10.06.2027', '10.06.2027', 'Lastschrift'),
          ('09.03.2027', '10.03.2027', '–'),
        ])
          [am, name, termin, 'Steuer', notiz],
      ]);

      await _suchen(tester, 'lastschrift');
      expect(_tabellentexte(tester), hasLength(1));
      await _tippe(tester, _inTabelle(name));
      expect(_imDialog('Vorauszahlung bezahlt'), findsOneWidget);
      expect(_inhalt(tester, 'Bezahlt am'), '10.06.2027');
      expect(_imDialog('Zurücknehmen'), findsOneWidget);
      await tester.enterText(_feld('Bezahlt am'), '11.06.2027');
      await _tippe(tester, find.text('Speichern'));
      expect(_tabellentexte(tester).single.first, '11.06.2027');

      final vorher = (await _raten(tester, db))[1].toJson();
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Die Vorauszahlung vom 10.06.2027 ist wieder offen.'), findsOneWidget);
      final raten = await _raten(tester, db);
      expect(raten[1].toJson(), {...vorher, 'bezahltAm': null});
      expect([for (final r in raten) r.bezahltAm == null], [false, true, false, false]);
      expect(await _terminhaken(tester, db), 0);
      expect(find.text('Keine Termine für diese Auswahl.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('der gezeigte Tag im Verlauf ist der Werktag, an dem die Rate fällig war',
        (tester) async {
      // Der 10.12.2028 ist ein Sonntag.
      await _starteAm(tester, heute: DateTime(2028, 12, 20, 8), vorbereiten: (db) async {
        await _rate(db, _tag(2028, 12, 10), bezahltAm: _tag(2028, 12, 8));
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      expect(_tabellentexte(tester).single[2], '11.12.2028');
      await beendeApp(tester);
    });

    testWidgets('am selben Tag: Termin, Erklärung, Raten, Posten', (tester) async {
      final am = _tag(2026, 12, 2);
      await starteApp(tester, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.einmaligOffenAb, '2026-01-01');
        await _bezahlterPosten(db, 'Hundesteuer', plan: -80);
        await _rate(db, _tag(2026, 9, 10), bezahltAm: am);
        await _rate(db, _tag(2026, 6, 10), bezahltAm: am, wer: 'Person 2');
        await _rate(db, _tag(2026, 3, 10), bezahltAm: _tag(2026, 12, 3));
        await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
              steuerjahr: 2025,
              person: 'Gemeinsam',
              abgegebenAm: Value(am),
            ));
        await _abgehakterTermin(db, 'TÜV');
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      final zeilen = _tabellentexte(tester);
      expect(zeilen.map((z) => z.first), ['03.12.2026', ...List.filled(5, '02.12.2026')]);
      expect(zeilen.map((z) => z[1]), [
        'Steuervorauszahlung 2026 (${euro(275)})',
        'TÜV',
        startsWith('Steuererklärung 2025'),
        'Steuervorauszahlung 2026 – Person 2 (${euro(275)})',
        'Steuervorauszahlung 2026 (${euro(275)})',
        'Abrechnung: Hundesteuer',
      ]);
      expect([zeilen[3][2], zeilen[4][2]], ['10.06.2026', '10.09.2026']);
      await beendeApp(tester);
    });

    testWidgets('ein Doppelklick auf „Zurücknehmen“ im Verlauf öffnet nur eine Rate',
        (tester) async {
      final db = await _starteAm(tester, vorbereiten: (db) async {
        for (final monat in [3, 6, 9]) {
          await _rate(db, _tag(2027, monat, 10), bezahltAm: _tag(2027, 3, 1));
        }
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      await _zweiKlicks(tester, find.byTooltip('Zurücknehmen').first, abstand: 300);
      expect([for (final r in await _raten(tester, db)) r.bezahltAm == null],
          [false, false, true]);
      await tester.pump(const Duration(milliseconds: 600));
      await _tippe(tester, find.byTooltip('Zurücknehmen').first);
      expect([for (final r in await _raten(tester, db)) r.bezahltAm == null],
          [false, true, true]);

      // Die beiden stehen wieder als Termine in der Liste, die dritte nicht.
      await _tippe(tester, _chip('Alle'));
      expect(find.textContaining('2 Termine und Fristen'), findsOneWidget);
      final name = 'Steuervorauszahlung 2027 (${euro(275)})';
      expect(
        [for (final z in _tabellentexte(tester)) (z.contains(name), z.contains('10.06.2027'))],
        [(true, true), (true, false)],
      );
      expect(_tabellentexte(tester).last, contains('10.09.2027'));
      await beendeApp(tester);
    });

    testWidgets('eine bezahlte Rate ohne Betrag steht im Verlauf, eine mit beschädigtem nicht',
        (tester) async {
      await _starteAm(tester, vorbereiten: (db) async {
        await _rate(db, _tag(2027, 3, 10),
            bezahltAm: _tag(2027, 3, 9), einkommensteuer: double.infinity);
        final ohne = await _rate(db, _tag(2027, 6, 10), bezahltAm: _tag(2027, 3, 8));
        await (db.update(db.steuervorauszahlungen)..where((r) => r.id.equals(ohne))).write(
          const SteuervorauszahlungenCompanion(
            einkommensteuer: Value(0),
            soli: Value(0),
            kirchensteuer: Value(0),
          ),
        );
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      expect(_tabellentexte(tester), [
        ['08.03.2027', 'Steuervorauszahlung 2027 (${euro(0)})', '10.06.2027', 'Steuer', '–'],
      ]);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('mit der Tastatur: Eingabe öffnet den Dialog, Escape schließt ihn und lässt den '
        'Fokus auf dem Häkchen', (tester) async {
      final db = await _starteAm(tester, vorbereiten: (db) => _rate(db, _tag(2027, 3, 10)));
      await _oeffneTermine(tester);
      await _tabBis(tester, 'Abhaken');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_imDialog('Vorauszahlung bezahlt'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(_knopfImFokus(), 'Abhaken');
      expect((await _raten(tester, db)).single.bezahltAm, isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect((await _raten(tester, db)).single.bezahltAm, _tag(2027, 3, 15));
      expect(await _terminhaken(tester, db), 0);
      await beendeApp(tester);
    });

    testWidgets('ein fremder Haken verdeckt die Rate nicht und lässt sich entfernen',
        (tester) async {
      final db = await _starteAm(tester, vorbereiten: (db) async {
        final id = await _rate(db, _tag(2027, 6, 10));
        await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
              art: 'steuervorauszahlung',
              kennung: Value('$id'),
              erledigtAm: _tag(2027, 3, 1),
              bezeichnung: 'Fremder Haken',
              bereich: 'Steuer',
            ));
      });
      await _oeffneTermine(tester);
      expect(_inTabelle('Steuervorauszahlung 2027 (${euro(275)})'), findsOneWidget);
      await _tippe(tester, _chip('Erledigt'));
      expect(_tabellentexte(tester), [
        ['01.03.2027', 'Fremder Haken', '–', 'Steuer', '–'],
      ]);
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(await _terminhaken(tester, db), 0);
      expect((await _raten(tester, db)).single.bezahltAm, isNull);
      await beendeApp(tester);
    });

    testWidgets('eine Rate öffnet das Steuerjahr, für das sie gezahlt wird', (tester) async {
      await _starteAm(tester, vorbereiten: (db) => _rate(db, _tag(2028, 4, 18), steuerjahr: 2027));
      await _oeffneTermine(tester);
      await _tippe(tester, _inTabelle('Steuervorauszahlung 2027 (${euro(275)})'));
      expect(find.text('Steuer 2027'), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Weiterantrag', () {
    const schluss = 'Kommt der neue Bescheid, trag ihn in „Zuschüsse“ ein.';
    const wohngeld = 'Weiterantrag Wohngeld – bewilligt bis 30.06.2027';

    testWidgets('der Dialog nennt je Leistung, was zu tun ist', (tester) async {
      await _starteAm(tester, vorbereiten: (db) async {
        await _bewilligung(db, _tag(2027, 6, 30));
        await _bewilligung(db, _tag(2027, 8, 31), art: 'kinderzuschlag');
        await _bewilligung(db, _tag(2027, 3, 31), art: 'grundsicherungsgeld');
        await _bewilligung(db, _tag(2027, 12, 31), art: 'grundsicherung_alter');
      });
      await _oeffneTermine(tester);
      for (final (bezeichnung, tag, hinweis) in [
        (
          wohngeld,
          '01.05.2027',
          'Das Bundesbauministerium empfiehlt den neuen Antrag etwa zwei Monate vor Ablauf. Damit '
              'keine Lücke entsteht, muss er spätestens am 31.07.2027 gestellt sein; danach fehlt '
              'grundsätzlich für jeden Monat Verspätung ein Monat Wohngeld. Maßgeblich sind dein '
              'Bescheid und die Wohngeldstelle.',
        ),
        (
          'Weiterantrag Kinderzuschlag – bewilligt bis 31.08.2027',
          '01.08.2027',
          'Für jeden Zeitraum ist ein neuer Antrag nötig, für einen Anschluss ohne Lücke '
              'spätestens am 30.09.2027. Rückwirkend wird nur in Ausnahmefällen gezahlt. '
              'Maßgeblich sind dein Bescheid und die Familienkasse.',
        ),
        (
          'Weiterantrag Grundsicherungsgeld – bewilligt bis 31.03.2027',
          '31.03.2027',
          'Stelle den neuen Antrag vor Ablauf, damit die Zahlung nicht unterbrochen wird. Für '
              'einen Anschluss ohne Lücke muss er spätestens am 30.04.2027 gestellt sein. '
              'Maßgeblich sind dein Bescheid und das Jobcenter.',
        ),
        (
          'Grundsicherung beim Sozialamt klären – bewilligt bis 31.12.2027',
          '01.11.2027',
          'Kläre vor Ablauf mit dem Sozialamt, ob du einen neuen Antrag stellen musst. '
              'Maßgeblich sind dein Bescheid und das Sozialamt.',
        ),
      ]) {
        await _suchen(tester, bezeichnung);
        expect(_inTabelle('Zuschüsse'), findsOneWidget);
        await _tippe(tester, find.byTooltip('Abhaken'));
        expect(_imDialog('Termin erledigt'), findsOneWidget);
        expect(_imDialog('„$bezeichnung“ am $tag'), findsOneWidget);
        expect(_imDialog('$hinweis $schluss'), findsOneWidget, reason: bezeichnung);
        await _tippe(tester, find.text('Abbrechen'));
      }
      await beendeApp(tester);
    });

    testWidgets('ohne Hinweis fehlt der Absatz', (tester) async {
      final liste = berechneTermine(stichtag: testStichtag, horizontMonate: 24, eintraege: [
        Termineintrag.weiterantrag(
          bewilligungId: 3,
          bezeichnung: wohngeld,
          tag: _tag(2027, 5, 1),
          bewilligtBis: _tag(2027, 6, 30),
        ),
      ]);
      await starteApp(
        tester,
        ueberschreiben: [terminlisteProvider.overrideWithValue(AsyncData(liste))],
      );
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Abhaken'));
      expect(
        [for (final h in tester.widgetList<Dialoghinweis>(find.byType(Dialoghinweis))) h.text],
        ['„$wohngeld“ am 01.05.2027'],
      );
      await beendeApp(tester);
    });

    testWidgets('abhaken, rückgängig, Verlauf und Zurücknehmen mit Rückfrage', (tester) async {
      final db = await _starteAm(tester, vorbereiten: (db) => _bewilligung(db, _tag(2027, 6, 30)));
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Abhaken'));
      await _tippe(tester, find.text('Abhaken'));
      expect(find.text('„$wohngeld“ ist erledigt.'), findsOneWidget);
      expect(find.textContaining('0 Termine und Fristen'), findsOneWidget);
      await _tippe(tester, find.text('Rückgängig'));
      expect(await _terminhaken(tester, db), 0);
      expect(_inTabelle(wohngeld), findsOneWidget);

      await _tippe(tester, find.byTooltip('Abhaken'));
      await tester.enterText(_feld('Notiz'), 'Antrag abgegeben');
      await _tippe(tester, find.text('Abhaken'));
      final haken = (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!.single;
      expect(
        (haken.art, haken.kennung, haken.anlass, haken.bereich),
        ('weiterantrag', '1', '2027-06-30', 'Zuschüsse'),
      );
      await _tippe(tester, _chip('Erledigt'));
      expect(_tabellentexte(tester), [
        ['15.03.2027', wohngeld, 'bewilligt bis 30.06.2027', 'Zuschüsse', 'Antrag abgegeben'],
      ]);
      await _tippe(tester, _inTabelle(wohngeld));
      expect(_imDialog('Erledigten Termin bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await _tippe(tester, find.byTooltip('Zurücknehmen'));
      expect(find.text('Haken zurücknehmen?'), findsOneWidget);
      await _tippe(tester, find.text('Zurücknehmen'));
      expect(find.text('„$wohngeld“ ist wieder offen.'), findsOneWidget);
      await _tippe(tester, _chip('Alle'));
      expect(_inTabelle(wohngeld), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein Tag in der Zukunft und ein Fehler beim Speichern halten den Dialog offen',
        (tester) async {
      final db = await _starteAm(
        tester,
        vorbereiten: (db) => _bewilligung(db, _tag(2027, 6, 30)),
        ueberschreiben: [
          erledigteTermineRepositoryProvider
              .overrideWith((ref) => _GesperrtesAbhaken(ref.watch(datenbankProvider))),
        ],
      );
      await _oeffneTermine(tester);
      await _tippe(tester, find.byTooltip('Abhaken'));
      await tester.enterText(_feld('Erledigt am'), '01.05.2027');
      await tester.enterText(_feld('Notiz'), 'Antrag abgegeben');
      await _tippe(tester, find.text('Abhaken'));
      expect(_imDialog('Das Datum liegt in der Zukunft'), findsOneWidget);
      await tester.enterText(_feld('Erledigt am'), '14.03.2027');
      await _tippe(tester, find.text('Abhaken'));
      expect(_imDialog('Der Haken ließ sich nicht speichern. (Bad state: gesperrt)'),
          findsOneWidget);
      expect(_inhalt(tester, 'Erledigt am'), '14.03.2027');
      expect(_inhalt(tester, 'Notiz'), 'Antrag abgegeben');
      expect(await _terminhaken(tester, db), 0);
      await _tippe(tester, find.text('Abbrechen'));
      expect(_inTabelle(wohngeld), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('gibt es die Bewilligung nicht mehr, sagt es der Verlauf', (tester) async {
      final db = await _starteAm(tester, vorbereiten: (db) async {
        final id = await _bewilligung(db, _tag(2027, 6, 30));
        for (final (nummer, name) in [(id, 'Vorhanden'), (id + 7, 'Verschwunden')]) {
          await _weiterantraghaken(db, nummer, name);
        }
      });
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      Finder chip(String name) =>
          find.descendant(of: _verlaufszeile(name), matching: find.byType(StatusChip));
      expect(chip('Vorhanden'), findsNothing);
      expect(tester.widget<StatusChip>(chip('Verschwunden')).text, 'Bewilligung gelöscht');

      // Bearbeiten und Zurücknehmen gehen weiter.
      await _tippe(tester, _inTabelle('Verschwunden'));
      expect(_imDialog('Erledigten Termin bearbeiten'), findsOneWidget);
      await _tippe(tester, find.text('Abbrechen'));
      await _tippe(
        tester,
        find.descendant(
          of: _verlaufszeile('Verschwunden'),
          matching: find.byTooltip('Zurücknehmen'),
        ),
      );
      expect(_inTabelle('Verschwunden'), findsNothing);
      expect(await _terminhaken(tester, db), 1);
      await beendeApp(tester);
    });

    testWidgets('solange die Bewilligungen laden oder nicht lesbar sind, gilt keine als gelöscht',
        (tester) async {
      var strom = StreamController<List<Bewilligung>>();
      addTearDown(() => unawaited(strom.close()));
      await _starteAm(
        tester,
        vorbereiten: (db) => _weiterantraghaken(db, 8, wohngeld),
        ueberschreiben: [
          terminlisteProvider.overrideWithValue(const AsyncData(Terminliste([]))),
          bewilligungenProvider.overrideWith((_) => strom.stream),
        ],
      );
      await _oeffneTermine(tester);
      await _tippe(tester, _chip('Erledigt'));
      expect(_inTabelle(wohngeld), findsOneWidget);
      expect(find.byType(StatusChip), findsNothing);

      strom.add(const []);
      await tester.pumpAndSettle();
      expect(find.text('Bewilligung gelöscht'), findsOneWidget);

      // Ebenso wenig zählt der alte Stand, während die Quelle neu lädt.
      unawaited(strom.close());
      strom = StreamController<List<Bewilligung>>();
      final container = ProviderScope.containerOf(tester.element(find.byType(Datentabelle)));
      container.invalidate(bewilligungenProvider);
      await tester.pumpAndSettle();
      final laedt = container.read(bewilligungenProvider);
      expect(laedt.isLoading, isTrue);
      expect(laedt.value, isEmpty);
      expect(_inTabelle(wohngeld), findsOneWidget);
      expect(find.byType(StatusChip), findsNothing);
      strom.add(const []);
      await tester.pumpAndSettle();
      expect(find.text('Bewilligung gelöscht'), findsOneWidget);

      // Der alte Stand neben einem Fehler zählt nicht.
      strom.addError(StateError('gesperrt'));
      await tester.pumpAndSettle();
      expect(_inTabelle(wohngeld), findsOneWidget);
      expect(find.byType(StatusChip), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ein Klick öffnet „Zuschüsse“', (tester) async {
      await _starteAm(tester, vorbereiten: (db) => _bewilligung(db, _tag(2027, 6, 30)));
      await _oeffneTermine(tester);
      await _tippe(tester, _inTabelle(wohngeld));
      expect(find.byType(ZuschuesseScreen), findsOneWidget);
      await beendeApp(tester);
    });
  });

  group('Nicht lesbare Quellen', () {
    final ohneRaten = vorauszahlungenProvider
        .overrideWith((_) => Stream<List<SteuervorauszahlungZeile>>.error(StateError('gesperrt')));
    final ohneBewilligungen = bewilligungenProvider
        .overrideWith((_) => Stream<List<Bewilligung>>.error(StateError('gesperrt')));

    Future<void> daten(AppDatenbank db) async {
      await _termin(db, 'TÜV');
      await _rate(db, _tag(2026, 12, 10));
      await _rate(db, _tag(2026, 9, 10), bezahltAm: _tag(2026, 9, 9));
      await _bewilligung(db, _tag(2027, 6, 30));
    }

    final rate = 'Steuervorauszahlung 2026 (${euro(275)})';
    const antrag = 'Weiterantrag Wohngeld – bewilligt bis 30.06.2027';

    for (final (fall, quellen, text, raten, bewilligungen) in [
      ('alles lesbar', <Override>[], null, true, true),
      (
        'nur die Vorauszahlungen',
        [ohneRaten],
        'Die Vorauszahlungen ließen sich nicht lesen. Die Termine dazu fehlen hier, auch '
            'Abgabefristen der Steuererklärung können fehlen.',
        false,
        true,
      ),
      (
        'nur die Bewilligungen',
        [ohneBewilligungen],
        'Die Bewilligungen ließen sich nicht lesen. Die Termine dazu fehlen hier.',
        true,
        false,
      ),
      (
        'beide',
        [ohneRaten, ohneBewilligungen],
        'Vorauszahlungen und Bewilligungen ließen sich nicht lesen. Die Termine dazu fehlen '
            'hier, auch Abgabefristen der Steuererklärung können fehlen.',
        false,
        false,
      ),
    ]) {
      testWidgets('$fall: höchstens ein Band, das Übrige bleibt benutzbar', (tester) async {
        final db = await starteApp(tester, vorbereiten: daten, ueberschreiben: quellen);
        await _oeffneTermine(tester);
        final baender = tester.widgetList<Hinweisband>(find.byType(Hinweisband)).toList();
        expect([for (final b in baender) (b.typ, b.text)],
            [if (text != null) (StatusTyp.warnung, text)]);
        expect(_inTabelle(rate), raten ? findsOneWidget : findsNothing);
        expect(_inTabelle(antrag), bewilligungen ? findsOneWidget : findsNothing);
        if (text != null) {
          // Unter dem Kopf und über den Kennzahlen.
          final band = tester.getRect(find.byType(Hinweisband));
          expect(tester.getTopLeft(find.byType(KpiKarte).first).dy - band.bottom, Mass.abstand24);
          expect(tester.getRect(find.textContaining('eigenen Einträgen')).bottom,
              lessThan(band.top));
        }

        await _suchen(tester, 'tüv');
        await _tippe(tester, find.byTooltip('Abhaken'));
        await _tippe(tester, find.text('Abhaken'));
        expect(await _terminhaken(tester, db), 1);
        await _suchen(tester, '');
        await _tippe(tester, _chip('Erledigt'));
        expect([for (final z in _tabellentexte(tester)) z[1]], ['TÜV', if (raten) rate]);
        expect([for (final b in tester.widgetList<Hinweisband>(find.byType(Hinweisband))) b.text],
            [?text]);
        await beendeApp(tester);
      });
    }

    testWidgets('werden die Vorauszahlungen bei offener Liste unlesbar, zählt der alte Stand '
        'nicht; danach steht alles wieder da', (tester) async {
      final strom = StreamController<List<SteuervorauszahlungZeile>>();
      addTearDown(() => unawaited(strom.close()));
      final db = await starteApp(tester, vorbereiten: daten, ueberschreiben: [
        vorauszahlungenProvider.overrideWith((ref) {
          final abo =
              ref.watch(vorauszahlungenRepositoryProvider).beobachte().listen(strom.add);
          ref.onDispose(abo.cancel);
          return strom.stream;
        }),
      ]);
      await _oeffneTermine(tester);
      final band = find.text('Die Vorauszahlungen ließen sich nicht lesen. Die Termine dazu '
          'fehlen hier, auch Abgabefristen der Steuererklärung können fehlen.');
      Future<void> pruefe({required bool lesbar}) async {
        await _tippe(tester, _chip('Alle'));
        expect(_inTabelle(rate), lesbar ? findsOneWidget : findsNothing);
        expect(_inTabelle('TÜV'), findsOneWidget);
        expect(band, lesbar ? findsNothing : findsOneWidget);
        await _tippe(tester, _chip('Erledigt'));
        expect([for (final z in _tabellentexte(tester)) z[1]], [if (lesbar) rate]);
        expect(band, lesbar ? findsNothing : findsOneWidget);
      }

      await pruefe(lesbar: true);
      final zeilen = await _raten(tester, db);
      strom.addError(StateError('gesperrt'));
      await tester.pumpAndSettle();
      await pruefe(lesbar: false);
      strom.add(zeilen);
      await tester.pumpAndSettle();
      await pruefe(lesbar: true);
      await beendeApp(tester);
    });

    testWidgets('auch über dem Leerzustand steht das Band', (tester) async {
      await starteApp(tester, ueberschreiben: [ohneRaten, ohneBewilligungen]);
      await _oeffneTermine(tester);
      expect(find.text('Noch keine Termine'), findsOneWidget);
      expect(tester.getRect(find.byType(Hinweisband)).bottom,
          lessThan(tester.getRect(find.text('Noch keine Termine')).top));
      await beendeApp(tester);
    });

    testWidgets('ist die ganze Liste ein Fehler, steht nur der Fehler da', (tester) async {
      await starteApp(tester, ueberschreiben: [
        ohneRaten,
        ohneBewilligungen,
        terminlisteProvider.overrideWithValue(
          const AsyncError<Terminliste>('Datei beschädigt', StackTrace.empty),
        ),
      ]);
      await _oeffneTermine(tester);
      expect(find.text('Termine konnten nicht geladen werden: Datei beschädigt'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('1100 × 700 mit dem Band für beide: Kopf, Kennzahlen, Filter und zwei Zeilen',
        (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        for (var i = 0; i < 12; i++) {
          await _termin(db, 'Ein eigener Termin mit einem sehr langen Namen, der nicht passt $i');
        }
      }, ueberschreiben: [ohneRaten, ohneBewilligungen]);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await _oeffneTermine(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(Hinweisband), findsOneWidget);
      final karte = tester.getRect(find.byType(Datentabelle));
      expect(karte.bottom, lessThanOrEqualTo(700));
      final ganz = [
        for (final z in _zeilen.evaluate())
          if (tester.getRect(find.byWidget(z.widget)).bottom <= karte.bottom) z,
      ];
      expect(ganz.length, greaterThanOrEqualTo(2));
      await beendeApp(tester);
    });
  });

  testWidgets('1100 × 700: Eine Rate mit langem Namen endet mit „…“, der Tooltip nennt sie ganz',
      (tester) async {
    const petra = 'Petra Alexandra von und zu Musterhausen-Beispielstadt';
    await starteApp(tester, vorbereiten: (db) async {
      await (db.update(db.personen)..where((p) => p.person.equals('Person 2')))
          .write(const PersonenCompanion(name: Value(petra)));
      await _rate(db, _tag(2026, 12, 10), wer: 'Person 2');
      await _rate(db, _tag(2026, 9, 10), wer: 'Person 2', bezahltAm: _tag(2026, 9, 9));
    });
    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    await _oeffneTermine(tester);
    final name = 'Steuervorauszahlung 2026 – $petra (${euro(275)})';
    for (final filter in ['Alle', 'Erledigt']) {
      await _tippe(tester, _chip(filter));
      expect(tester.takeException(), isNull);
      final text = tester.widget<Text>(_inTabelle(name));
      expect((text.maxLines, text.overflow), (1, TextOverflow.ellipsis));
      // Die Karte „Nächster Termin“ kürzt den Namen auch.
      expect(find.descendant(of: find.byType(Datentabelle), matching: tooltipMit(name)),
          findsOneWidget);
    }
    await beendeApp(tester);
  });
}

/// Der Termin der Nachzahlung aus der Mappe.
const _nebenkosten = 'Abrechnung: Nebenkostenabrechnung';

/// Was im Feld [bezeichnung] des offenen Dialogs steht.
String _inhalt(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung)).controller!.text;

/// „Bezahlt am“ und tatsächlicher Betrag des einmaligen Postens [name].
Future<(DateTime?, double?)> _postenhaken(
  WidgetTester tester,
  AppDatenbank db,
  String name,
) async {
  final a = (await tester.runAsync(() =>
      (db.select(db.abrechnungen)..where((a) => a.name.equals(name))).getSingle()))!;
  return (a.bezahltAm, a.istBetrag);
}

/// Hakt den einmaligen Posten [name] am [tag] ab, wie es der Jahresplan tut;
/// mit [wieGeplant] ist der geplante Betrag als tatsächlicher festgehalten.
Future<void> _abhakenAm(
  AppDatenbank db,
  String name,
  DateTime tag, {
  bool wieGeplant = false,
}) async {
  final posten =
      await (db.select(db.abrechnungen)..where((a) => a.name.equals(name))).getSingle();
  await (db.update(db.abrechnungen)..where((a) => a.id.equals(posten.id)))
      .write(AbrechnungenCompanion(
    bezahltAm: Value(tag),
    istBetrag: Value(wieGeplant ? posten.betrag : null),
  ));
}

/// Legt einen Posten an, der am 01.12.2026 fällig war und am 02.12.2026
/// bezahlt ist.
Future<void> _bezahlterPosten(AppDatenbank db, String name, {required double plan, double? ist}) =>
    db.into(db.abrechnungen).insert(AbrechnungenCompanion.insert(
          name: name,
          faelligAm: Value(DateTime.utc(2026, 12, 1)),
          betrag: plan,
          bezahltAm: Value(DateTime.utc(2026, 12, 2)),
          istBetrag: Value(ist),
        ));

/// Legt den eigenen Termin [name] am 20.11.2026 ohne Notiz an.
Future<int> _termin(AppDatenbank db, String name) =>
    db.into(db.termine).insert(TermineCompanion.insert(
          datum: DateTime.utc(2026, 11, 20),
          termin: name,
          bereich: const Value('Mobilität'),
        ));

/// Wie [_termin], am 02.12.2026 abgehakt.
Future<void> _abgehakterTermin(AppDatenbank db, String name) async {
  final id = await _termin(db, name);
  await ErledigteTermineRepository(db).abhaken(
    schluessel: (art: Terminart.eigener, kennung: '$id', anlass: '2026-11-20'),
    erledigtAm: DateTime.utc(2026, 12, 2),
    bezeichnung: name,
    bereich: 'Mobilität',
  );
}

DateTime _tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

/// Startet die App mit der Uhr auf [heute].
Future<AppDatenbank> _starteAm(
  WidgetTester tester, {
  DateTime? heute,
  Future<void> Function(AppDatenbank db)? vorbereiten,
  List<Override> ueberschreiben = const [],
}) =>
    starteApp(
      tester,
      uhr: () => heute ?? DateTime(2027, 3, 15, 8),
      vorbereiten: vorbereiten,
      ueberschreiben: ueberschreiben,
    );

/// Legt eine Vorauszahlung an, ohne andere Angabe über 275 €.
Future<int> _rate(
  AppDatenbank db,
  DateTime faelligAm, {
  int? steuerjahr,
  String wer = 'Gemeinsam',
  DateTime? bezahltAm,
  String notiz = '',
  double einkommensteuer = 250,
}) =>
    db.into(db.steuervorauszahlungen).insert(SteuervorauszahlungenCompanion.insert(
          steuerjahr: steuerjahr ?? faelligAm.year,
          person: wer,
          faelligAm: faelligAm,
          einkommensteuer: Value(einkommensteuer),
          soli: const Value(5),
          kirchensteuer: const Value(20),
          bezahltAm: Value(bezahltAm),
          notiz: Value(notiz),
        ));

/// Alle gespeicherten Raten nach Nummer.
Future<List<SteuervorauszahlungZeile>> _raten(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.steuervorauszahlungen).get()))!
      ..sort((a, b) => a.id.compareTo(b.id));

/// Legt eine Bewilligung an, die am 01.01.2027 beginnt und am [bis] endet.
Future<int> _bewilligung(AppDatenbank db, DateTime bis, {String art = 'wohngeld'}) =>
    db.into(db.bewilligungen).insert(BewilligungenCompanion.insert(
          art: art,
          von: Value(_tag(2027, 1, 1)),
          bis: Value(bis),
          betragMonat: const Value(180),
        ));

/// Hakt den Weiterantrag der Bewilligung [nummer] bis 30.06.2027 ab.
Future<void> _weiterantraghaken(AppDatenbank db, int nummer, String name) =>
    ErledigteTermineRepository(db).abhaken(
      schluessel: (art: Terminart.weiterantrag, kennung: '$nummer', anlass: '2027-06-30'),
      erledigtAm: _tag(2027, 3, 1),
      bezeichnung: name,
      bereich: 'Zuschüsse',
    );

/// Die Texte jeder Zeile des Verlaufs, von oben nach unten.
List<List<String>> _tabellentexte(WidgetTester tester) => [
      for (final t in find
          .descendant(of: find.byType(Datentabelle), matching: find.byType(Titelhinweis))
          .evaluate())
        [
          for (final text in tester.widgetList<Text>(find.descendant(
            of: find
                .ancestor(
                  of: find.byElementPredicate((e) => e == t),
                  matching: find.byType(InkWell),
                )
                .first,
            matching: find.byType(Text),
          )))
            text.data!,
        ],
    ];

/// Wie viele Termine abgehakt sind.
Future<int> _terminhaken(WidgetTester tester, AppDatenbank db) async =>
    (await tester.runAsync(() => db.select(db.erledigteTermine).get()))!.length;

/// Klickt zweimal auf die Stelle, an der [ziel] jetzt steht, der zweite Klick
/// genau [abstand] Millisekunden nach dem ersten.
Future<void> _zweiKlicks(WidgetTester tester, Finder ziel, {required int abstand}) async {
  final stelle = tester.getCenter(ziel);
  await tester.tapAt(stelle);
  for (var i = 0; i < abstand ~/ 10; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  await tester.tapAt(stelle);
  await tester.pumpAndSettle();
}

/// Der Tooltip des Symbols, auf dem der Fokus liegt.
String? _knopfImFokus() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<IconButton>()
    ?.tooltip;

/// Wechselt mit Tab zum Symbol [tooltip].
Future<void> _tabBis(WidgetTester tester, String tooltip) async {
  for (var i = 0; i < 100 && _knopfImFokus() != tooltip; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  expect(_knopfImFokus(), tooltip);
}

/// Drückt [taste] und hält sie für drei Wiederholungen.
Future<void> _halten(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyDownEvent(taste);
  await tester.pumpAndSettle();
  for (var i = 0; i < 3; i++) {
    await tester.sendKeyRepeatEvent(taste);
    await tester.pumpAndSettle();
  }
  await tester.sendKeyUpEvent(taste);
  await tester.pumpAndSettle();
}

/// Die Zeile des Verlaufs mit dem Termin [bezeichnung].
Finder _verlaufszeile(String bezeichnung) => find
    .ancestor(of: _inTabelle(bezeichnung), matching: find.byType(InkWell))
    .first;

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

/// Hält Abhaken, Ändern und Zurücknehmen an, bis [frei] fertig ist.
class _LangsameHaken extends ErledigteTermineRepository {
  _LangsameHaken(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<int> abhaken({
    required Terminschluessel schluessel,
    required DateTime erledigtAm,
    String notiz = '',
    required String bezeichnung,
    required String bereich,
  }) async {
    await frei.future;
    return super.abhaken(
      schluessel: schluessel,
      erledigtAm: erledigtAm,
      notiz: notiz,
      bezeichnung: bezeichnung,
      bereich: bereich,
    );
  }

  @override
  Future<void> aendern(int id, {required DateTime erledigtAm, required String notiz}) async {
    await frei.future;
    await super.aendern(id, erledigtAm: erledigtAm, notiz: notiz);
  }

  @override
  Future<ErledigterTerminZeile?> zuruecknehmen(int id) async {
    await frei.future;
    return super.zuruecknehmen(id);
  }
}

/// Hält das Speichern eines eigenen Termins an, bis [frei] fertig ist.
class _LangsameTermine extends TermineRepository {
  _LangsameTermine(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> speichern(TermineCompanion daten, {int? id}) async {
    await frei.future;
    await super.speichern(daten, id: id);
  }
}

/// Ein Repository, in dem sich nichts abhaken lässt.
class _GesperrtesAbhaken extends ErledigteTermineRepository {
  _GesperrtesAbhaken(super.db);

  @override
  Future<int> abhaken({
    required Terminschluessel schluessel,
    required DateTime erledigtAm,
    String notiz = '',
    required String bezeichnung,
    required String bereich,
  }) async =>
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
