// Zähler und Vorräte abschließen, wieder öffnen und nachtragen.
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_dialoge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'test_app.dart';
import 'zaehler_daten.dart';

const _lang = 'Der Zeitraum ist länger als ein Jahr. Stimmen die beiden Tage?';

Finder get _abschliessen => find.widgetWithText(FilledButton, 'Abschließen');

/// Öffnet aus dem Zähler heraus den Dialog zum Abschließen.
Future<void> _oeffneAbschluss(WidgetTester tester, String name) async {
  await tippe(tester, find.text(name).last);
  await tippe(tester, find.text('Abschließen …'));
  expect(find.byType(ZaehlerAbschlussDialog), findsOneWidget);
  expect(find.byType(ZaehlerDialog), findsNothing);
}

void main() {
  testWidgets('abschließen mit Schlussabrechnung, ansehen und wieder öffnen', (tester) async {
    final db = await starteZaehler(tester, ladeEineWohnung);
    await oeffneModul(tester);
    expect(find.textContaining('Abgeschlossene'), findsNothing);
    await _oeffneAbschluss(tester, 'Strom');
    expect(inhalt(tester, 'Letzter Tag'), '03.12.2026');
    expect(inhalt(tester, 'Name danach'), 'Strom (bis 03.12.2026)');
    expect(find.textContaining('Vom 01.01.2026 bis zum letzten Tag.'), findsOneWidget);

    // Name und Stand folgen dem Tag, bis jemand sie ändert.
    await tester.enterText(feld('Letzter Tag'), '01.12.2026');
    await tester.pumpAndSettle();
    expect(inhalt(tester, 'Name danach'), 'Strom (bis 01.12.2026)');
    expect(inhalt(tester, 'Stand an diesem Tag'), '3.000');
    await tester.enterText(feld('Letzter Tag'), '02.12.2026');
    await tester.pumpAndSettle();
    expect(inhalt(tester, 'Stand an diesem Tag'), '');
    await tester.enterText(feld('Name danach'), 'Alter Strom');
    await tester.enterText(feld('Letzter Tag'), '03.12.2026');
    await tester.pumpAndSettle();
    expect(inhalt(tester, 'Name danach'), 'Alter Strom');

    // Mit Haken braucht es den Stand.
    await tippe(tester, _abschliessen);
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await tester.enterText(feld('Stand an diesem Tag'), '-1');
    await tippe(tester, _abschliessen);
    expect(find.text('Der Wert darf nicht negativ sein'), findsOneWidget);
    await tester.enterText(feld('Stand an diesem Tag'), '3012');
    await tester.enterText(feld('Name danach'), 'Strom (bis 03.12.2026)');
    await tippe(tester, _abschliessen);
    expect(find.text('„Strom“ ist abgeschlossen.'), findsOneWidget);

    final zu = zaehlerMit(tester, 'Strom (bis 03.12.2026)');
    expect(zu.zeile.abgeschlossenAm, tag(2026, 12, 3));
    expect(zu.abrechnungen.single.zeile.endstand, 3012);
    expect(tester.widgetList<KpiKarte>(find.byType(KpiKarte)).first.zusatz,
        '1 Zähler · 1 Vorrat');

    expect(find.text('am 03.12.2026'), findsNothing);
    await tippe(tester, find.text('Abgeschlossene anzeigen (1)'));
    expect(find.text('Abgeschlossen'), findsOneWidget);
    expect(find.text('am 03.12.2026'), findsNWidgets(2), reason: 'letzter Stand und Status');
    await tippe(tester, find.text('Abgeschlossene ausblenden'));
    expect(find.text('Abgeschlossen'), findsNothing);
    await tippe(tester, find.text('Abgeschlossene anzeigen (1)'));

    // Alles ist erledigt: kein Knopf unter dem Band.
    await tippe(tester, find.text('Strom (bis 03.12.2026)').first);
    expect(find.text('Abgeschlossen am 03.12.2026.'), findsOneWidget);
    expect(find.text('Letzten Stand eintragen …'), findsNothing);
    expect(find.text('Schlussabrechnung festhalten …'), findsNothing);
    expect(find.text('Abschließen …'), findsNothing);

    // Geändertes geht nicht still verloren.
    await tester.enterText(feld('Zählernummer'), '4711');
    await tippe(tester, find.text('Wieder öffnen'));
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tippe(tester, find.text('Abbrechen').last);
    expect(inhalt(tester, 'Zählernummer'), '4711');
    await tippe(tester, find.text('Wieder öffnen'));
    await tippe(tester, find.text('Verwerfen'));
    expect(find.text('„Strom“ läuft wieder.'), findsOneWidget);
    final offen = zaehlerMit(tester, 'Strom').zeile;
    expect(
      (offen.abgeschlossenAm, offen.abrechnungsbeginn, offen.standBeiBeginn),
      (null, tag(2026, 12, 4), 3012),
    );
    expect(offen.zaehlernummer, '1EBZ0100123456');
    expect(find.textContaining('Abgeschlossene'), findsNothing);
    expect(await inDb(tester, () => db.select(db.zaehlerabrechnungen).get()), hasLength(1));
    await beendeApp(tester);
  });

  testWidgets('jeder Grund, aus dem der Tag oder der Name nicht geht', (tester) async {
    await starteZaehler(tester, (db) async {
      await ladeEineWohnung(db);
      final wohnung = await ersteWohnung(db);
      await legeZaehlerAn(db, wohnung, 'Neu', beginn: tag(2025, 12, 1));
      await db.customStatement(
          "UPDATE zaehler SET abrechnungsbeginn = '2026-12-01' WHERE name = 'Neu'");
      await db.customStatement('DELETE FROM zaehlerstaende WHERE zaehler_id = 4');
    });
    await oeffneModul(tester);

    Future<void> versuche(String text, String fehler) async {
      await tester.enterText(feld('Letzter Tag'), text);
      await tippe(tester, _abschliessen);
      expect(find.text(fehler), findsOneWidget, reason: text);
    }

    await _oeffneAbschluss(tester, 'Strom');
    await tester.enterText(feld('Stand an diesem Tag'), '2900');
    await versuche('', 'Bitte ein Datum angeben');
    await versuche('04.12.2026', 'Höchstens heute');
    await versuche('30.11.2026', 'Danach gibt es noch eine Ablesung (01.12.2026)');
    expect(find.byType(ZaehlerAbschlussDialog), findsOneWidget);
    await tester.enterText(feld('Letzter Tag'), '03.12.2026');
    await tester.enterText(feld('Stand an diesem Tag'), '3010');
    await tester.enterText(feld('Name danach'), '');
    await tippe(tester, _abschliessen);
    expect(find.text('Pflichtfeld'), findsOneWidget);
    await tester.enterText(feld('Name danach'), 'Gas');
    await tippe(tester, _abschliessen);
    expect(find.text('Diesen Namen gibt es schon'), findsOneWidget);
    await tippe(tester, find.text('Abbrechen'));

    await _oeffneAbschluss(tester, 'Heizöl');
    expect(find.text('Vorrat abschließen'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.textContaining('keine Hochrechnung'), findsNothing);
    await versuche('01.01.2026', 'Danach gibt es noch eine Ablesung (01.11.2026)');
    await tippe(tester, find.text('Abbrechen'));

    await _oeffneAbschluss(tester, 'Neu');
    await tester.enterText(feld('Stand an diesem Tag'), '1000');
    await versuche('29.11.2026', 'Das Abrechnungsjahr beginnt erst am 01.12.2026');
    await tester.enterText(feld('Letzter Tag'), '30.11.2026');
    await tester.pumpAndSettle();
    expect(find.text('Bis zu diesem Tag ist schon abgerechnet.'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein Vorrat mit späterer Lieferung lässt sich nicht früher abschließen',
      (tester) async {
    final db = await starteZaehler(tester, ladeEineWohnung);
    await inDb(tester, () => ZaehlerRepository(db).speichereLieferung(
          zaehlerId: 3,
          datum: tag(2026, 11, 20),
          menge: 100,
          betrag: 90,
        ));
    await oeffneModul(tester);
    await _oeffneAbschluss(tester, 'Heizöl');
    await tester.enterText(feld('Letzter Tag'), '10.11.2026');
    await tippe(tester, _abschliessen);
    expect(find.text('Danach gibt es noch eine Lieferung (20.11.2026)'), findsOneWidget);
    // Ohne Restbestand entsteht keine Ablesung.
    await tester.enterText(feld('Letzter Tag'), '30.11.2026');
    await tippe(tester, _abschliessen);
    expect(find.text('„Heizöl“ ist abgeschlossen.'), findsOneWidget);
    expect(zaehlerMit(tester, 'Heizöl (bis 30.11.2026)').ablesungen, hasLength(2));
    await beendeApp(tester);
  });

  testWidgets('Hinweis zum langen Zeitraum bei Strom, nicht bei Wasser; ohne Beginn kein Haken',
      (tester) async {
    await starteZaehler(tester, (db) async {
      final wohnung = await ersteWohnung(db);
      await legeZaehlerAn(db, wohnung, 'Strom');
      await legeZaehlerAn(db, wohnung, 'Wasser', medium: 'Wasser');
      await legeZaehlerAn(db, wohnung, 'Garten', ohneBeginn: true);
    }, heute: tag(2027, 1, 20));
    await oeffneModul(tester);
    await _oeffneAbschluss(tester, 'Strom');
    expect(find.text(_lang), findsOneWidget);
    await tippe(tester, find.text('Schlussabrechnung festhalten'));
    expect(find.text(_lang), findsNothing);
    await tippe(tester, find.text('Schlussabrechnung festhalten'));
    await tester.enterText(feld('Letzter Tag'), '31.12.2026');
    await tester.pumpAndSettle();
    expect(find.text(_lang), findsNothing);
    await tippe(tester, find.text('Abbrechen'));

    await _oeffneAbschluss(tester, 'Wasser');
    expect(find.text(_lang), findsNothing);
    await tippe(tester, find.text('Abbrechen'));

    await _oeffneAbschluss(tester, 'Garten');
    expect(
      find.text('Für eine Schlussabrechnung fehlen Abrechnungsbeginn oder Stand bei Beginn.'),
      findsOneWidget,
    );
    await tippe(tester, _abschliessen);
    expect(find.text('„Garten“ ist abgeschlossen.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein gesunkener Stand wird nachgefragt', (tester) async {
    await starteZaehler(tester, ladeEineWohnung);
    await oeffneModul(tester);
    await _oeffneAbschluss(tester, 'Strom');
    await tester.enterText(feld('Stand an diesem Tag'), '2500');
    await tippe(tester, _abschliessen);
    expect(find.text('Trotzdem abschließen?'), findsOneWidget);
    await tippe(tester, find.text('Abbrechen').last);
    expect(find.byType(ZaehlerAbschlussDialog), findsOneWidget);
    await tippe(tester, _abschliessen);
    await tippe(tester, find.text('Trotzdem abschließen'));
    expect(find.text('„Strom“ ist abgeschlossen.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein abgeschlossener fehlt in jeder Auswahl, seine Einträge bleiben bearbeitbar',
      (tester) async {
    final db = await starteZaehler(tester, ladeEineWohnung);
    await oeffneModul(tester);
    await schliesseAb(tester, db, 'Strom', tag(2026, 12, 2));
    await schliesseAb(tester, db, 'Heizöl', tag(2026, 12, 2));
    expect(find.text('Abgeschlossene anzeigen (2)'), findsOneWidget);

    Future<void> nurGas(String bereich, String knopf) async {
      await zeigeBereich(tester, bereich);
      await tippe(tester, find.widgetWithText(FilledButton, knopf));
      final auswahl = tester
          .widget<DropdownButton<int>>(find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(DropdownButton<int>),
          ))
          .items!;
      expect(auswahl, hasLength(1), reason: bereich);
      await tippe(tester, find.text('Abbrechen'));
    }

    await nurGas('Preise', 'Neuer Preisstand');
    await nurGas('Ablesungen', 'Neue Ablesung');
    await nurGas('Abrechnungen', 'Abrechnung festhalten');
    await zeigeBereich(tester, 'Lieferungen');
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Neue Lieferung')).onPressed,
      isNull,
      reason: 'es gibt keinen laufenden Vorrat',
    );

    // Die Lieferung lässt sich ändern, aber nicht über den letzten Tag hinaus.
    await tippe(tester, find.text('01.02.2026'));
    await tester.enterText(feld('Datum'), '03.12.2026');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Höchstens der 02.12.2026, der letzte Tag'), findsOneWidget);
    await tester.enterText(feld('Datum'), '05.02.2026');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('05.02.2026'), findsOneWidget);

    await zeigeBereich(tester, 'Ablesungen');
    await tippe(tester, find.widgetWithText(AuswahlChip, 'Strom'));
    await tippe(tester, find.text('01.07.2026'));
    await tester.enterText(feld('Datum'), '03.12.2026');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Höchstens der 02.12.2026, der letzte Tag'), findsOneWidget);
    await tester.enterText(feld('Datum'), '02.07.2026');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('02.07.2026'), findsOneWidget);

    await zeigeBereich(tester, 'Preise');
    expect(find.text('bis 02.12.2026'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('sind alle abgeschlossen, sagt es die Tabelle', (tester) async {
    final db = await starteZaehler(tester, (db) async {
      await legeZaehlerAn(db, await ersteWohnung(db), 'Strom');
    });
    await oeffneModul(tester);
    await schliesseAb(tester, db, 'Strom', tag(2026, 12, 2));
    expect(find.text('Kein laufender Zähler.'), findsOneWidget);
    expect(find.text('Abgeschlossene anzeigen (1)'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('den letzten Stand und die Schlussabrechnung nachtragen', (tester) async {
    final db = await starteZaehler(tester, (db) async {
      await ladeEineWohnung(db);
      await legeZaehlerAn(db, await ersteWohnung(db), 'Garten', ohneBeginn: true);
    });
    // Wie nach dem Beenden der Wohnung: nur der letzte Tag, kein Stand.
    await inDb(
      tester,
      () => db.transaction(() =>
          ZaehlerRepository(db).schliesseZaehlerMitWohnung([1, 3, 4], tag(2026, 12, 2))),
    );
    await oeffneModul(tester);
    await tippe(tester, find.text('Abgeschlossene anzeigen (3)'));

    await tippe(tester, find.text('Strom').last);
    expect(find.text('Schlussabrechnung festhalten …'), findsOneWidget);
    await tippe(tester, find.text('Letzten Stand eintragen …'));
    expect(find.text('Letzten Stand eintragen'), findsOneWidget);
    expect((inhalt(tester, 'Datum'), inhalt(tester, 'Notiz')), ('02.12.2026', 'letzter Stand'));
    await tester.enterText(feld('Zählerstand'), '3006');
    await tester.enterText(feld('Datum'), '03.12.2026');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Höchstens der 02.12.2026, der letzte Tag'), findsOneWidget);
    await tester.enterText(feld('Datum'), '02.12.2026');
    await tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);

    await tippe(tester, find.text('Strom').last);
    expect(find.text('Letzten Stand eintragen …'), findsNothing, reason: 'er ist da');
    await tippe(tester, find.text('Schlussabrechnung festhalten …'));
    expect((inhalt(tester, 'bis'), inhalt(tester, 'Stand am Ende')), ('02.12.2026', '3.006'));
    expect(find.text('Strom ist abgeschlossen. Es beginnt kein neues Abrechnungsjahr.'),
        findsOneWidget);
    await tippe(tester, find.text('Speichern'));
    final strom = zaehlerMit(tester, 'Strom');
    expect(strom.zeile.abrechnungsbeginn, tag(2026, 1, 1));
    expect(strom.abrechnungen.single.zeile.bis, tag(2026, 12, 2));
    await tippe(tester, find.text('Strom').last);
    expect(find.text('Schlussabrechnung festhalten …'), findsNothing);
    await tippe(tester, find.text('Abbrechen'));

    // Ein Vorrat und ein Zähler ohne Beginn haben nur den letzten Stand.
    for (final (name, stand) in [('Heizöl', 'Bestand'), ('Garten', 'Zählerstand')]) {
      await tippe(tester, find.text(name).last);
      expect(find.text('Schlussabrechnung festhalten …'), findsNothing, reason: name);
      await tippe(tester, find.text('Letzten Stand eintragen …'));
      await tester.enterText(feld(stand), name == 'Heizöl' ? '880' : '3004');
      await tippe(tester, find.text('Speichern'));
      expect(find.byType(Dialog), findsNothing, reason: name);
      expect(zaehlerMit(tester, name).ablesungen.last.zeile.datum, tag(2026, 12, 2));
    }
    await beendeApp(tester);
  });

  testWidgets('die Schlussabrechnung eines abgeschlossenen Zählers löschen', (tester) async {
    await starteZaehler(tester, ladeEineWohnung);
    await oeffneModul(tester);
    await _oeffneAbschluss(tester, 'Strom');
    await tester.enterText(feld('Stand an diesem Tag'), '3012');
    await tippe(tester, _abschliessen);
    await zeigeBereich(tester, 'Abrechnungen');
    await tippe(tester, find.text('01.01.2026 – 03.12.2026'));
    expect(
      find.text('Strom (bis 03.12.2026) ist abgeschlossen. Es beginnt kein neues '
          'Abrechnungsjahr.'),
      findsOneWidget,
    );
    await tippe(tester, find.text('Löschen'));
    expect(find.text('Die Abrechnung 01.01.2026 – 03.12.2026 wird gelöscht.'), findsOneWidget);
    await tippe(tester, find.text('Löschen').last);
    expect(find.text('Noch keine Abrechnung festgehalten.'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('der Zähler nennt den Verbrauch eines abgeschlossenen im Monat weiter',
      (tester) async {
    final db = await starteZaehler(tester, ladeEineWohnung);
    await oeffneModul(tester);
    await schliesseAb(tester, db, 'Strom', tag(2026, 12, 2));
    expect(find.text('Strom (kWh)'), findsOneWidget);
    expect(find.text(zahlKurz(2000)), findsWidgets);
    await beendeApp(tester);
  });

  /// Was in „Ablesungen“ bei „Strom“ am 01.07.2026 neben dem Stand steht, und in
  /// „Verbrauch je Monat“ als Summe des Jahres.
  Future<void> pruefeStrom(
    WidgetTester tester, {
    required double summe,
    required double kosten,
  }) async {
    await zeigeBereich(tester, 'Zähler');
    expect(find.text('Verbrauch je Monat 2026'), findsOneWidget);
    expect(find.text(zahlKurz(summe)), findsOneWidget);
    expect(find.text(euroGanz(kosten)), findsOneWidget);
    await zeigeBereich(tester, 'Ablesungen');
    // Vom 01.01. mit 1.000 bis 2.000: 300 € und 181 von 365 Tagen zu 120 €.
    expect(find.text('181'), findsOneWidget);
    expect(find.text(euro(359.51)), findsOneWidget);
  }

  /// Nur der Zähler „Strom“.
  Future<void> nurStrom(AppDatenbank db) async =>
      legeZaehlerAn(db, await ersteWohnung(db), 'Strom');

  testWidgets('nach dem Wiederöffnen bleibt der Verbrauch bis zur ersten Ablesung stehen',
      (tester) async {
    await starteZaehler(tester, nurStrom, heute: tag(2026, 12, 15));
    await oeffneModul(tester);
    await _oeffneAbschluss(tester, 'Strom');
    await tester.enterText(feld('Stand an diesem Tag'), '3100');
    await tippe(tester, _abschliessen);
    await tippe(tester, find.text('Abgeschlossene anzeigen (1)'));
    await tippe(tester, find.text('Strom (bis 15.12.2026)').first);
    await tippe(tester, find.text('Wieder öffnen'));
    final strom = zaehlerMit(tester, 'Strom');
    expect(strom.zeile.abrechnungsbeginn, tag(2026, 12, 16));
    expect(strom.abrechnungen.single.vergleich.verbrauch, 2100);
    // 2.100 kWh zu 0,30 € und 348 Tage: 744,41 €.
    await pruefeStrom(tester, summe: 2100, kosten: 744.41);
    await beendeApp(tester);
  });

  testWidgets('nach der Jahresabrechnung bleibt der Verbrauch bis zur ersten Ablesung stehen',
      (tester) async {
    await starteZaehler(tester, nurStrom, heute: tag(2026, 12, 31));
    await oeffneModul(tester, 'Abrechnungen');
    await tippe(tester, find.widgetWithText(FilledButton, 'Abrechnung festhalten'));
    await tester.enterText(feld('Stand am Ende'), '3200');
    await tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    final strom = zaehlerMit(tester, 'Strom');
    expect(strom.zeile.abrechnungsbeginn, tag(2027, 1, 1));
    expect(strom.abrechnungen.single.vergleich.verbrauch, 2200);
    // 2.200 kWh zu 0,30 € und 364 Tage: 779,67 €.
    await pruefeStrom(tester, summe: 2200, kosten: 779.67);
    await beendeApp(tester);
  });
}
