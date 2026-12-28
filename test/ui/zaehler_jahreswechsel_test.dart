// Rund um den Jahreswechsel: erwartete und fehlende Jahresrechnung, das
// Abrechnen mehrerer Zähler hintereinander, Tausch, Abschläge und der Hinweis
// zur Stromsteuer.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/stromhinweis.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_bereiche.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'test_app.dart';
import 'zaehler_daten.dart';

int _chips(WidgetTester tester, String text) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == text)
    .length;

void main() {
  /// Strom und Wasser, beide mit dem Abrechnungsjahr 2026.
  Future<void> stromUndWasser(AppDatenbank db) async {
    final wohnung = await ersteWohnung(db);
    await legeZaehlerAn(db, wohnung, 'Strom');
    await legeZaehlerAn(db, wohnung, 'Wasser', medium: 'Wasser');
  }

  for (final (heute, erwartet, fehlt) in [
    (tag(2026, 12, 31), 0, 0),
    (tag(2027, 1, 1), 2, 0),
    (tag(2027, 2, 11), 2, 0),
    (tag(2027, 2, 12), 1, 1),
    (tag(2027, 4, 1), 0, 2),
  ]) {
    testWidgets('am ${datumText(heute)}: $erwartet erwartet, $fehlt fehlen', (tester) async {
      await starteZaehler(tester, stromUndWasser, heute: heute);
      await oeffneModul(tester);
      expect(_chips(tester, 'Rechnung erwartet'), erwartet);
      expect(_chips(tester, 'Abrechnung fehlt'), fehlt);
      // Der gewöhnliche Status bleibt daneben stehen.
      expect(find.byType(StatusChip), findsNWidgets(2 + erwartet + fehlt));
      expect(find.byType(FehlendeAbrechnungenBand), fehlt == 0 ? findsNothing : findsOneWidget);
      const gesetzlich = 'Bis zu diesem Tag soll dir der Versorger die Rechnung zur Verfügung '
          'stellen. Rechnerisch ermittelt, ohne Gewähr.';
      const erinnerung = 'Das ist eine Erinnerung der App, keine gesetzliche Frist. Sie kommt '
          '90 Tage nach dem Ende des Abrechnungsjahres.';
      if (erwartet == 2) {
        expect(tooltipMit('bis 11.02.2027\n\n$gesetzlich'), findsOneWidget);
        expect(tooltipMit('bis 31.03.2027\n\n$erinnerung'), findsOneWidget);
      }
      if (fehlt == 2) {
        expect(tooltipMit('erwartet bis 11.02.2027\n\n$gesetzlich'), findsOneWidget);
        expect(tooltipMit('erwartet bis 31.03.2027\n\n$erinnerung'), findsOneWidget);
      }
      await beendeApp(tester);
    });
  }

  test('das Band nennt bis zu drei Zähler', () {
    expect(fehlendeAbrechnungenText(['Strom']), 'Beim Zähler „Strom“ fehlt die Jahresabrechnung.');
    expect(fehlendeAbrechnungenText(['Strom', 'Gas']),
        'Bei 2 Zählern fehlt die Jahresabrechnung: Strom, Gas.');
    expect(fehlendeAbrechnungenText(['Strom', 'Gas', 'Wasser', 'A', 'B']),
        'Bei 5 Zählern fehlt die Jahresabrechnung: Strom, Gas, Wasser und 2 weitere.');
  });

  testWidgets('zwei Zähler hintereinander abrechnen', (tester) async {
    final db = await starteZaehler(tester, ladeEineWohnung, heute: tag(2027, 2, 20));
    await oeffneModul(tester);
    expect(find.text('Bei 2 Zählern fehlt die Jahresabrechnung: Strom, Gas.'), findsOneWidget);
    await tippe(tester, find.text('Jahr abrechnen …'));
    expect(find.text('Abrechnung festhalten (1 von 2)'), findsOneWidget);
    await tester.enterText(feld('Stand am Ende'), '3200');
    await tester.enterText(feld('Kosten laut Abrechnung'), '770');
    await tester.pumpAndSettle();
    expect(find.text('Danach beginnt das Abrechnungsjahr am 01.01.2027 mit 3.200 kWh.'),
        findsOneWidget);

    // Scheitert es, bleibt der erste stehen.
    await inDb(tester, () => db.customStatement('CREATE TRIGGER stoerung BEFORE INSERT ON '
        "zaehlerabrechnungen BEGIN SELECT RAISE(ABORT, 'gestört'); END"));
    await tippe(tester, find.text('Weiter mit Gas'));
    expect(find.textContaining('Das ließ sich nicht speichern. ('), findsOneWidget);
    expect(find.text('Abrechnung festhalten (1 von 2)'), findsOneWidget);
    expect(inhalt(tester, 'Stand am Ende'), '3200');
    await inDb(tester, () => db.customStatement('DROP TRIGGER stoerung'));

    await tippe(tester, find.text('Weiter mit Gas'));
    expect(find.text('Abrechnung festhalten (2 von 2)'), findsOneWidget);
    expect(find.textContaining('Das ließ sich nicht'), findsNothing);
    expect([
      for (final f in ['Zeitraum von', 'bis', 'Stand zu Beginn', 'Stand am Ende',
        'Kosten laut Abrechnung', 'Notiz'])
        inhalt(tester, f),
    ], ['01.01.2026', '31.12.2026', '1.000', '', '', '']);
    final auswahl = tester.widget<DropdownButtonFormField<int>>(
      find.byType(DropdownButtonFormField<int>),
    );
    expect(auswahl.onChanged, isNull, reason: 'der Zähler steht jetzt fest');
    await tester.enterText(feld('Stand am Ende'), '3300');
    await tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(FehlendeAbrechnungenBand), findsNothing);
    expect(zaehlerMit(tester, 'Strom').zeile.standBeiBeginn, 3200);
    expect(zaehlerMit(tester, 'Gas').zeile.standBeiBeginn, 3300);
    await beendeApp(tester);
  });

  testWidgets('wer zuerst einen anderen Zähler wählt, bekommt den ersten danach',
      (tester) async {
    await starteZaehler(tester, ladeEineWohnung, heute: tag(2027, 2, 20));
    await oeffneModul(tester, 'Abrechnungen');
    await tippe(tester, find.text('Jahr abrechnen …'));
    await waehle(tester, 'Zähler', 'Gas');
    expect(find.text('Abrechnung festhalten (1 von 2)'), findsOneWidget);
    await tester.enterText(feld('Stand am Ende'), '3300');
    await tippe(tester, find.text('Weiter mit Strom'));
    expect(find.text('Abrechnung festhalten (2 von 2)'), findsOneWidget);
    await tester.enterText(feld('Stand am Ende'), '3200');
    await tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(FehlendeAbrechnungenBand), findsNothing);
    expect(zaehlerMit(tester, 'Gas').zeile.standBeiBeginn, 3300);
    expect(zaehlerMit(tester, 'Strom').zeile.standBeiBeginn, 3200);
    await beendeApp(tester);
  });

  testWidgets('Tausch am letzten Tag, Rückfragen und langer Zeitraum', (tester) async {
    final db = await starteZaehler(tester, stromUndWasser, heute: tag(2027, 1, 20));
    await inDb(tester, () => ZaehlerRepository(db).speichereStand(
          zaehlerId: zaehlerMit(tester, 'Strom').zeile.id,
          datum: tag(2026, 12, 31),
          stand: 3100,
          neuerStand: 5,
        ));
    await oeffneModul(tester, 'Abrechnungen');
    await tippe(tester, find.widgetWithText(FilledButton, 'Abrechnung festhalten'));
    // Vorbelegt ist der abgelesene Stand, nie der des neuen Zählers.
    expect(inhalt(tester, 'Stand am Ende'), '3.100');
    expect(find.text('Tausch am 31.12.2026: Das neue Jahr beginnt mit 5 kWh.'), findsOneWidget);

    const lang = 'Der Zeitraum ist länger als ein Jahr. Stimmen die beiden Tage?';
    expect(find.text(lang), findsNothing);
    await tester.enterText(feld('bis'), '01.01.2027');
    await tester.pumpAndSettle();
    expect(find.text(lang), findsOneWidget);
    await waehle(tester, 'Zähler', 'Wasser');
    await tester.enterText(feld('bis'), '01.01.2027');
    await tester.pumpAndSettle();
    expect(find.text(lang), findsNothing, reason: 'nur bei Strom und Gas');

    await waehle(tester, 'Zähler', 'Strom');
    await tester.enterText(feld('Stand am Ende'), '3110');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Abrechnung trotzdem speichern?'), findsOneWidget);
    expect(
      find.textContaining('Am 31.12.2026 sind 3.100 kWh abgelesen, hier stehen 3.110 kWh. '
          'Die Ablesung bleibt, wie sie ist.'),
      findsOneWidget,
    );
    await tippe(tester, find.text('Trotzdem speichern'));
    final strom = zaehlerMit(tester, 'Strom');
    expect((strom.zeile.abrechnungsbeginn, strom.zeile.standBeiBeginn), (tag(2027, 1, 1), 5));

    // Unter dem Anfangsstand und über einen schon abgerechneten Zeitraum.
    await tippe(tester, find.widgetWithText(FilledButton, 'Abrechnung festhalten'));
    await tester.enterText(feld('Zeitraum von'), '01.06.2026');
    await tester.enterText(feld('bis'), '30.06.2026');
    await tester.enterText(feld('Stand zu Beginn'), '1500');
    await tester.enterText(feld('Stand am Ende'), '1400');
    await tippe(tester, find.text('Speichern'));
    expect(
      find.textContaining('Der Stand am Ende liegt unter dem Stand zu Beginn.'),
      findsOneWidget,
    );
    expect(find.textContaining('Der Zeitraum überschneidet sich mit der Abrechnung'),
        findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('ein nachgetragener Tausch sagt, womit das Jahr dann beginnt', (tester) async {
    final db = await starteZaehler(tester, stromUndWasser, heute: tag(2027, 1, 20));
    await inDb(tester, () => ZaehlerRepository(db).speichereAbrechnung(
          zaehlerId: zaehlerMit(tester, 'Strom').zeile.id,
          von: tag(2026, 1, 1),
          bis: tag(2026, 12, 31),
          anfangsstand: 1000,
          endstand: 3100,
        ));
    await oeffneModul(tester, 'Ablesungen');
    await tippe(tester, find.text('Jahresabrechnung'));
    const satz = 'Das Abrechnungsjahr beginnt dann mit 5 statt 3.100 kWh.';
    await tippe(tester, find.text('Zähler wurde an diesem Tag getauscht'));
    expect(find.textContaining('Trag den letzten Stand des alten'), findsOneWidget);
    expect(find.text(satz), findsNothing);
    await tester.enterText(feld('Anfangsstand des neuen Zählers'), '5');
    await tester.pumpAndSettle();
    expect(find.text(satz), findsOneWidget);
    await waehle(tester, 'Wer hat abgelesen?', 'Geschätzt');
    await tippe(tester, find.text('Speichern'));
    expect(zaehlerMit(tester, 'Strom').zeile.standBeiBeginn, 5);
    const notiz = 'Zählerwechsel · neu ab 5 kWh · geschätzt · Jahresabrechnung';
    await tippe(tester, find.text(notiz));
    await tippe(tester, find.text('Löschen'));
    expect(
      find.textContaining('Das Abrechnungsjahr beginnt dann mit 3.100 statt 5 kWh.'),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('der Hinweis zur Stromsteuer geht, sobald ein Preis für 2027 da ist',
      (tester) async {
    await starteZaehler(tester, stromUndWasser);
    await oeffneModul(tester, 'Preise');
    expect(find.byType(Stromhinweisband), findsOneWidget);
    expect(find.text(stromhinweisText), findsOneWidget);
    // Ist ein anderer Zähler gefiltert, geht es ihn nichts an.
    await tippe(tester, find.widgetWithText(AuswahlChip, 'Wasser'));
    expect(find.byType(Stromhinweisband), findsNothing);
    await tippe(tester, find.widgetWithText(AuswahlChip, 'Alle Zähler'));
    await tippe(tester, find.widgetWithText(TextButton, 'Neuer Preisstand'));
    expect(inhalt(tester, 'Gültig ab'), '01.01.2027');
    expect(find.text(stromhinweisText), findsNWidgets(2), reason: 'auch im Dialog');
    await tester.enterText(feld('Betrag').first, '0,28');
    await tippe(tester, find.text('Speichern'));
    expect(find.byType(Stromhinweisband), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('elf Abschläge und keiner: Rechenzeile, Anhalt und Preistabelle', (tester) async {
    final db = await starteZaehler(tester, stromUndWasser);
    await oeffneModul(tester, 'Preise');
    await tippe(tester, find.text('Strom').last);
    expect(find.textContaining('Anhalt für den Abschlag: '), findsOneWidget);
    expect(find.textContaining('– nach der Hochrechnung'), findsOneWidget);
    for (final falsch in ['0', '13', '1,5']) {
      await tester.enterText(feld('Zahlungen im Jahr'), falsch);
      await tippe(tester, find.text('Speichern'));
      expect(find.text('1 bis 12, ganze Zahl'), findsOneWidget, reason: falsch);
    }
    await tester.enterText(feld('Zahlungen im Jahr'), '11');
    await tester.pumpAndSettle();
    expect(find.text('11 × ${euro(80)} = ${euro(880)} im Jahr'), findsOneWidget);
    await tippe(tester, find.text('Speichern'));
    expect(find.text('11-mal im Jahr'), findsOneWidget);
    expect(zaehlerMit(tester, 'Strom').stand.abschlaegeJahr, 880);

    await tippe(tester, find.text('Strom').last);
    await tippe(tester, find.text('Ohne Abschlag'));
    expect(find.textContaining('Anhalt für den Abschlag'), findsNothing);
    expect(inhalt(tester, 'Abschlag'), '');
    // Ausgeschaltet steht alles wieder da.
    await tippe(tester, find.text('Ohne Abschlag'));
    expect((inhalt(tester, 'Abschlag'), inhalt(tester, 'Zahlungen im Jahr')), ('80', '11'));
    await tippe(tester, find.text('Ohne Abschlag'));
    await tippe(tester, find.text('Speichern'));
    expect(find.text('ohne Abschlag'), findsOneWidget);
    final zeile = await inDb(
        tester, () async => (await db.select(db.preisstaende).get()).first);
    expect((zeile.abschlagMonat, zeile.abschlaegeJahr), (0, 0));

    // Zwölf gilt als „wie üblich“ und bleibt leer.
    await tippe(tester, find.text('ohne Abschlag'));
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isTrue);
    await tippe(tester, find.text('Ohne Abschlag'));
    await tester.enterText(feld('Abschlag'), '80');
    await tester.enterText(feld('Zahlungen im Jahr'), '12');
    await tippe(tester, find.text('Speichern'));
    final danach = await inDb(
        tester, () async => (await db.select(db.preisstaende).get()).first);
    expect((danach.abschlagMonat, danach.abschlaegeJahr), (80, null));
    await beendeApp(tester);
  });

  testWidgets('tragen alle Zähler „Ohne Abschlag“, gibt es kein Ergebnis', (tester) async {
    await starteZaehler(tester, (db) async {
      await stromUndWasser(db);
      await db.update(db.preisstaende).write(
          const PreisstaendeCompanion(abschlagMonat: Value(0), abschlaegeJahr: Value(0)));
    });
    await oeffneModul(tester);
    final karte = tester.widgetList<KpiKarte>(find.byType(KpiKarte)).elementAt(2);
    expect((karte.wert, karte.zusatz), ('–', 'ohne Abschlag'));
    expect(_chips(tester, 'Ohne Abschlag'), 2);
    await beendeApp(tester);
  });

  testWidgets('ein Ergebnis von null ist ausgeglichen', (tester) async {
    await starteZaehler(tester, (db) async {
      await stromUndWasser(db);
      await ZaehlerRepository(db).speichereAbrechnung(
        zaehlerId: 1,
        von: tag(2025, 1, 1),
        bis: tag(2025, 12, 31),
        anfangsstand: 0,
        endstand: 1000,
        kosten: 600,
        abschlaege: 600,
      );
    });
    await oeffneModul(tester, 'Abrechnungen');
    expect(_chips(tester, 'Ausgeglichen'), 1);
    await tippe(tester, find.text('01.01.2025 – 31.12.2025'));
    expect(find.textContaining('Mit den Beträgen der Abrechnung: ausgeglichen.'), findsOneWidget);
    await beendeApp(tester);
  });
}
