import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart' show datenbankProvider;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart' show textKabel;
import 'package:finanzplanung/ui/design/tokens.dart';
import 'package:finanzplanung/ui/widgets/angabenkarte.dart';
import 'package:finanzplanung/ui/widgets/betragsfeld.dart';
import 'package:finanzplanung/ui/widgets/datentabelle.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/abrechnungsliste.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/nebenkosten_bereich.dart';
import 'package:finanzplanung/ui/zaehler/nebenkostenabrechnung_dialoge.dart' show Tastentooltip;
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/wohnungsleiste.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import '../fixtures/finanzmappe.dart';
import 'abrechnungen_daten.dart';
import 'kostenarten_daten.dart';
import 'mappe_daten.dart';
import 'nebenkosten_helfer.dart';
import 'test_app.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('nebenkosten')['ergebnis'] as Map<String, dynamic>;
  double zahl(String name) => (soll[name] as num).toDouble();

  testWidgets('zeigt die geprüfte Abrechnung der Mappe', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await oeffneNebenkosten(tester);

    expect(kennzahlen(tester), [
      ('Abrechenbare Kosten', euro(zahl('abrechenbar')), 'dein Anteil ohne Herausgerechnetes'),
      ('Vorauszahlungen', euro(zahl('vorauszahlungen')), '12 Monate × ${euro(340)}'),
      ('Ergebnis', 'Nachzahlung ${euro(-zahl('ergebnis'))}', 'nachgerechnet'),
      (
        'Rechnerische Vorauszahlung',
        euro(zahl('empfohleneVorauszahlung')),
        'pro Monat, auf 5\u00A0€ aufgerundet',
      ),
    ]);
    // Testfall 15: 242,25 € Nachzahlung nach Abzug der nicht umlagefähigen Posten.
    expect(euroMitVorzeichen(zahl('ergebnis')), startsWith('-242,25'));

    expect(zeilen(tester), {
      'Nutzung': 'Gemietet',
      'Art': 'Betriebs- und Heizkosten zusammen',
      'Zeitraum': '01.01.2025 – 31.12.2025',
      'Muss zugehen bis': '31.12.2026',
      'Abrechnung erhalten am': '15.10.2026 · innerhalb der gerechneten Frist',
      'Einwendungen beim Vermieter bis': '15.10.2027',
      'Wohnfläche': '85\u00A0m² von 640\u00A0m²',
      'Personen': '3 von 19',
      'Wohneinheiten im Haus': '8',
      'Vergleichswert pro m² und Monat': euro(zahl('vergleichswert')),
      'Nachgerechnet': 'Nachzahlung ${euro(-zahl('ergebnis'))}',
      'Ohne Herausrechnen': 'Nachzahlung ${euro(420 - zahl('ergebnis'))}',
      'Vereinbarte Vorauszahlungen': euro(zahl('vorauszahlungen')),
      'Kosten (dein Anteil)': euro(zahl('kostenGesamt')),
      'Davon herausgerechnet': euro(zahl('nichtUmlagefaehig')),
      'Kosten pro m² und Monat': '${euro(zahl('proQmMonat'))} · über Vergleichswert',
      'Stand': 'Noch nicht abgeschlossen',
      'Haushaltsnahe Dienstleistungen': euro(zahl('haushaltsnah')),
      'Handwerkerleistungen': euro(zahl('handwerker')),
      'Steuerjahr': '2026 · Zugang am 15.10.2026',
      'Rechnerische Ermäßigung, ohne Höchstbetrag': euro(zahl('steuerermaessigung')),
    });

    // 16 Positionen: Kabel-TV und Verwaltung zählen beim Nachrechnen nicht mit, die
    // Hausreinigung ist um 13 % gestiegen.
    expect(kennzeichen(tester, 'Herausgerechnet'), 2);
    expect(kennzeichen(tester, '+13 % ggü. Vorjahr'), 1);
    expect(kennzeichen(tester, 'Kein Hinweis'), 13);
    expect(find.text('16 Positionen'), findsOneWidget);
    expect(find.text(euro(26174)), findsOneWidget);
    expect(find.text('Davon mitgezählt'), findsOneWidget);
    expect(find.text('14 Positionen'), findsOneWidget);
    // Testfall 5: Grundsteuer 3.200 € bei 85 von 640 m².
    expect(find.text('§ 2 Nr. 1 · Wohnfläche'), findsOneWidget);
    expect(find.text(euro(425)), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('Positionen ändern und anlegen wirkt auf das Ergebnis', (tester) async {
    await starteApp(tester, vorbereiten: ladeMappe);
    await oeffneNebenkosten(tester);

    // Der Vermieter belegt, dass der Kabelanschluss doch mitzählt.
    await tippe(tester, find.text('Kabel-TV (Sammelvertrag)'));
    expect(find.text('Kostenart bearbeiten'), findsOneWidget);
    await tippe(
      tester,
      find.widgetWithText(DropdownButtonFormField<bool>, 'Beim Nachrechnen mitzählen'),
    );
    await tippe(tester, find.text('Ja').last);
    await tippe(tester, find.text('Speichern'));
    expect(kennzeichen(tester, 'Herausgerechnet'), 1);
    expect(kennzahlen(tester).first.$2, euro(zahl('abrechenbar') + 120));

    await tippe(tester, find.text('Neue Kostenart'));
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Pflichtfeld'), findsOneWidget);
    expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
    await tester.enterText(eingabefeld('Kostenart'), 'Aufzug');
    await tester.enterText(eingabefeld('Kosten Haus'), '800');
    await tippe(
      tester,
      find.descendant(of: find.byType(Dialog), matching: find.text('Schlüssel')),
    );
    await tippe(tester, find.text('Wohneinheiten').last);
    await tippe(tester, find.text('Speichern'));

    // 800 € auf acht Wohneinheiten.
    expect(find.text('Aufzug'), findsOneWidget);
    expect(find.text(euro(100)), findsOneWidget);
    expect(find.text('17 Positionen'), findsOneWidget);
    expect(zeilen(tester)['Kosten (dein Anteil)'], euro(zahl('kostenGesamt') + 100));

    await tippe(tester, find.text('Aufzug'));
    await tippe(tester, find.text('Löschen'));
    expect(find.text('Kostenart löschen?'), findsOneWidget);
    await tippe(tester, find.text('Löschen').last);
    expect(find.text('Aufzug'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('zu große Eckdaten meldet ihr Feld, bei der Vorauszahlung in beiden Einheiten',
      (tester) async {
    final db = await starteMappe(tester);
    final vorher = await leseEckdaten(tester, db);
    const flaechen = ['Meine Wohnfläche', 'Gesamtwohnfläche Haus', 'Vergleichswert pro m²'];
    const vorauszahlung = 'Vorauszahlung pro Monat';
    await tippe(tester, find.text('Eckdaten ändern'));
    for (final zahl in ['1${'0' * 15}', '9' * 307, '9' * 320]) {
      for (final feld in [...flaechen, vorauszahlung]) {
        await tester.enterText(eingabefeld(feld), zahl);
      }
      await tippe(tester, find.text('Speichern'));
      expect(find.text('Die Zahl ist zu groß'), findsNWidgets(4));
    }
    for (final feld in flaechen) {
      await tester.enterText(eingabefeld(feld), '999.999.999.999.999');
    }
    // Im Monat noch erlaubt, im Jahr zu groß.
    await tester.enterText(eingabefeld(vorauszahlung), '100.000.000.000.000');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Die Zahl ist zu groß'), findsOneWidget);
    // „pro Monat“ heißt auch die Vereinbarung darüber.
    await tester.tap(
      find.descendant(of: find.byType(Betragsfeld), matching: find.text('pro Monat')),
    );
    await tester.pumpAndSettle();
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Die Zahl ist zu groß'), findsOneWidget);
    expect(await leseEckdaten(tester, db), vorher);

    await tester.enterText(eingabefeld(vorauszahlung), '999.999.999.999.999');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Eckdaten ändern'), findsOneWidget);
    expect((await leseEckdaten(tester, db)).wohnflaeche, 999999999999999);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('∞'), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('eine winzige Wohnfläche des Hauses lässt den Bereich zeichnen', (tester) async {
    await starteMappe(tester);
    await tippe(tester, find.text('Eckdaten ändern'));
    await tester.enterText(eingabefeld('Gesamtwohnfläche Haus'), '0,${'0' * 304}1');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Größer als das ganze Haus'), findsOneWidget);
    // Auch die eigene Wohnung ist winzig: Dann ist nichts daran falsch.
    await tester.enterText(eingabefeld('Meine Wohnfläche'), '0,${'0' * 304}1');
    await tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(find.textContaining('∞'), findsNothing);
    expect(find.text('Schornsteinfeger'), findsOneWidget);
    await beendeApp(tester);
  });

  testWidgets('zu viele Personen oder Wohneinheiten melden ihr Feld', (tester) async {
    final db = await starteMappe(tester);
    final vorher = await leseEckdaten(tester, db);
    const felder = ['Personen im Haushalt', 'Personen im Haus', 'Wohneinheiten im Haus'];
    await tippe(tester, find.text('Eckdaten ändern'));
    for (final (zahl, meldung) in [
      ('1${'0' * 15}', 'Die Zahl ist zu groß'),
      ('9223372036854775807', 'Die Zahl ist zu groß'),
      ('9' * 307, 'Die Zahl ist zu groß'),
      ('9' * 320, 'Die Zahl ist zu groß'),
      ('0', 'Ganze Zahl ab 1'),
      ('1,5', 'Ganze Zahl ab 1'),
      ('', 'Ganze Zahl ab 1'),
    ]) {
      for (final feld in felder) {
        await tester.enterText(eingabefeld(feld), zahl);
      }
      await tippe(tester, find.text('Speichern'));
      expect(find.text(meldung), findsNWidgets(3), reason: zahl);
    }
    expect(await leseEckdaten(tester, db), vorher);
    for (final feld in felder) {
      await tester.enterText(eingabefeld(feld), '9' * 15);
    }
    await tippe(tester, find.text('Speichern'));
    expect((await leseEckdaten(tester, db)).personen, 999999999999999);
    expect(tester.takeException(), isNull);
    await beendeApp(tester);
  });

  testWidgets('Eckdaten steuern Fristen und Umlage', (tester) async {
    await starteApp(tester, uhr: () => DateTime(2027, 1, 20, 8), vorbereiten: ladeMappe);
    await oeffneNebenkosten(tester);

    await tippe(tester, find.text('Eckdaten ändern'));
    await tester.enterText(eingabefeld('Zeitraum bis'), '31.12.2024');
    await tester.enterText(eingabefeld('Personen im Haus'), '0');
    await tippe(tester, find.text('Speichern'));
    expect(find.text('Liegt vor dem Beginn'), findsOneWidget);
    expect(find.text('Ganze Zahl ab 1'), findsOneWidget);

    await tester.enterText(eingabefeld('Zeitraum bis'), '31.12.2025');
    await tester.enterText(eingabefeld('Personen im Haus'), '19');
    // Zugang erst nach dem 31.12.2026: zu spät.
    await tester.enterText(eingabefeld('Abrechnung erhalten am'), '15.01.2027');
    await tippe(tester, find.text('Speichern'));
    expect(
      zeilen(tester)['Abrechnung erhalten am'],
      '15.01.2027 · nach Ablauf der gerechneten Frist',
    );
    expect(zeilen(tester)['Einwendungen beim Vermieter bis'], '15.01.2028');

    // Die neue Frist steht auch bei den Terminen und führt zurück ins Modul.
    await tippe(tester, find.text('Termine & Fristen'));
    await tester.enterText(find.byType(TextField).first, 'Einwendungsfrist');
    await tester.pumpAndSettle();
    expect(find.text('15.01.2028'), findsOneWidget);
    await tippe(tester, find.text('Einwendungsfrist Nebenkostenabrechnung'));
    await tippe(tester, find.widgetWithText(AuswahlChip, 'Nebenkosten'));

    // Im eigenen Haus gibt es weder Fristen noch Herausgerechnetes.
    await tippe(tester, find.text('Eckdaten ändern'));
    await tippe(tester, find.widgetWithText(DropdownButtonFormField<Wohnform>, 'Nutzung'));
    expect(find.text('Eigentumswohnung'), findsOneWidget);
    await tippe(tester, find.text('Eigenes Haus').last);
    await tippe(tester, find.text('Speichern'));
    final gezeigt = zeilen(tester);
    expect(gezeigt['Nutzung'], 'Eigenes Haus');
    expect(gezeigt.containsKey('Abrechnung erhalten am'), isFalse);
    expect(gezeigt.containsKey('Muss zugehen bis'), isFalse);
    expect(gezeigt['Kosten'], euro(26174));
    expect(kennzeichen(tester, 'Herausgerechnet'), 0);
    await beendeApp(tester);
  });

  testWidgets('ohne Positionen bietet der Leerzustand die üblichen Kostenarten an', (tester) async {
    await starteApp(tester);
    await oeffneNebenkosten(tester);

    expect(find.text('Noch keine Abrechnung'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Leerzustand),
        matching: find.widgetWithText(FilledButton, 'Neue Abrechnung'),
      ),
      findsOneWidget,
    );
    expect(kennzahlen(tester), isEmpty);

    await tippe(tester, find.text('Übliche Kostenarten anlegen'));
    expect(find.text('Noch keine Abrechnung'), findsNothing);
    expect(zeilen(tester)['Abrechnung erhalten am'], 'noch offen');
    expect(kennzahlen(tester), [
      ('Abrechenbare Kosten', '–', 'noch nicht eingetragen'),
      ('Vorauszahlungen', '–', 'keine eingetragen'),
      ('Ergebnis', '–', 'noch kein Ergebnis'),
      ('Rechnerische Vorauszahlung', '–', 'noch nicht zu rechnen'),
    ]);
    expect(find.text('16 Positionen'), findsOneWidget);
    expect(find.text('Grundsteuer'), findsOneWidget);
    // Ohne Vorjahreswerte gibt es nur die Hinweise auf Herausgerechnetes.
    expect(kennzeichen(tester, 'Steht nicht im Katalog'), 1);
    expect(kennzeichen(tester, 'Herausgerechnet'), 1);
    expect(find.text('Herausgerechnet'), findsNWidgets(2));
    expect(kennzeichen(tester, 'Kein Hinweis'), 14);
    expect(find.text('Gut zu wissen'), findsOneWidget);
    expect(baender(tester), [
      (StatusTyp.info, 'Zeitraum fehlt noch.'),
      (
        StatusTyp.info,
        'Die Kosten der Abrechnung fehlen noch. Bis du sie einträgst, sagt das Ergebnis nichts '
            'aus.',
      ),
    ]);
    await beendeApp(tester);
  });

  group('Kennzahl der Vorauszahlungen ohne Zeitraum', () {
    for (final (nutzung, laden, bezeichnung) in [
      ('gemietet', ladeMietwohnung, 'Vorauszahlungen'),
      ('Eigentumswohnung', ladeHausgeld, 'Vorschüsse'),
      ('eigenes Haus', ladeHauskosten, 'Vorauszahlungen'),
    ]) {
      for (final (fall, monat, zusatz) in [
        ('ein monatlicher Betrag nennt seine Rechnung', 160.0, '0 Monate × ${euro(160)}'),
        ('ohne monatlichen Betrag ist keine eingetragen', 0.0, 'keine eingetragen'),
      ]) {
        testWidgets('$nutzung: $fall', (tester) async {
          await starteApp(
            tester,
            uhr: () => DateTime(2028, 1, 5, 8),
            vorbereiten: (db) => laden(
              db,
              mehr: NebenkosteneckdatenCompanion(
                von: const Value(null),
                bis: const Value(null),
                vorauszahlungMonat: Value(monat),
                vorauszahlungSumme: const Value(null),
                vorauszahlungAngerechnet: const Value(null),
                vorauszahlungRuecklage: const Value(null),
              ),
            ),
          );
          await oeffneNebenkosten(tester);
          final karten = kennzahlen(tester);
          expect(karten[1], (bezeichnung, '–', zusatz));
          if (nutzung != 'Eigentumswohnung') {
            expect(karten[3], ('Rechnerische Vorauszahlung', '–', 'noch nicht zu rechnen'));
          }
          await beendeApp(tester);
        });
      }
    }
  });

  group('Eckdaten ändern', () {
    testWidgets('ein anderer Zeitraum überschreibt weder Kosten noch Belege', (tester) async {
      final db = await starteMappe(tester);
      await halteFest(tester);
      final vorher = await leseEckdaten(tester, db);
      final positionen = await lesePositionen(tester, db);
      final belege = await festgehalteneBelege(tester, db);
      await aendereZeitraum(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(
        await leseEckdaten(tester, db),
        vorher.copyWith(bis: Value(tag(2025, 12, 30)), art: const Value('beides')),
      );
      expect(await lesePositionen(tester, db), positionen);
      expect(await festgehalteneBelege(tester, db), belege);
      await beendeApp(tester);
    });

    testWidgets('ein eingetragener Zeitraum lässt sich nicht leeren', (tester) async {
      final db = await starteMappe(tester);
      final vorher = await leseEckdaten(tester, db);
      await aendereZeitraum(tester, '');
      expect(find.text('Bitte ein Datum angeben'), findsOneWidget);
      expect(await leseEckdaten(tester, db), vorher);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Schreiben, bleibt der Dialog offen und sagt es', (tester) async {
      final db = await starteMappe(tester);
      await tester.runAsync(() => db.customStatement(
            'CREATE TRIGGER stoerung BEFORE UPDATE ON nebenkosteneckdaten '
            "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
          ));
      await aendereZeitraum(tester);
      erwarteSchreibfehler(tester);
      expect(find.text('30.12.2025'), findsOneWidget);
      expect((await leseEckdaten(tester, db)).bis, tag(2025, 12, 31));
      await tester.runAsync(() => db.customStatement('DROP TRIGGER stoerung'));
      await tippe(tester, find.text('Speichern'));
      await tippe(tester, find.text('Nur Tage ändern'));
      expect((await leseEckdaten(tester, db)).bis, tag(2025, 12, 30));
      await beendeApp(tester);
    });

    testWidgets('ein beim Speichern geöffneter Kalender hält den Dialog nicht offen',
        (tester) async {
      final frei = Completer<void>();
      await starteMappe(tester, ueberschreiben: [
        nebenkostenRepositoryProvider
            .overrideWith((ref) => LangsameEckdaten(ref.watch(datenbankProvider), frei)),
      ]);
      await tippe(tester, find.text('Eckdaten ändern'));
      await tippe(tester, find.text('Speichern'));
      await tippe(tester, find.byTooltip('Kalender öffnen').first);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      frei.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('scheitert erst das Schließen, meldet er kein gescheitertes Speichern',
        (tester) async {
      final frei = Completer<void>();
      await starteMappe(tester, ueberschreiben: [
        nebenkostenRepositoryProvider
            .overrideWith((ref) => LangsameEckdaten(ref.watch(datenbankProvider), frei)),
      ]);
      await tippe(tester, find.text('Eckdaten ändern'));
      final fehler = druecke(tester, 'Speichern');
      await tester.pumpAndSettle();
      await legeStoerendeSeiteDarueber(tester);
      frei.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Das ließ sich nicht speichern.'), findsNothing);
      expect(fehler, hasLength(1));
      await beendeApp(tester);
    });
  });

  group('Neue Kostenart', () {
    testWidgets('gilt der gewählten Abrechnung, nicht der zuletzt beendeten', (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        final wohnung = await ersteWohnung(db);
        await trageAbrechnungEin(db, 1, wohnung: wohnung, jahr: 2024);
        await trageAbrechnungEin(db, 2, wohnung: wohnung, jahr: 2025, handwerker: 90);
      });
      await oeffneNebenkosten(tester);
      // Die erste Kostenart einer Abrechnung ohne Tabelle, dann die nächste.
      waehleAbrechnung(tester, 1);
      await tester.pumpAndSettle();
      expect(find.text('Noch keine Kostenpositionen'), findsOneWidget);
      for (final art in ['Aufzug', 'Gartenpflege']) {
        await tippe(tester, find.widgetWithText(OutlinedButton, 'Neue Kostenart'));
        await tester.enterText(eingabefeld('Kostenart'), art);
        await tester.enterText(eingabefeld('Kosten Haus'), '1200');
        await tippe(tester, find.text('Speichern'));
        expect(find.text('Noch keine Kostenpositionen'), findsNothing);
        expect(find.text(art), findsOneWidget);
      }
      expect(
        [for (final p in await lesePositionen(tester, db)) (p.kostenart, p.eckdatenId)],
        [('Schornsteinfeger', 2), ('Aufzug', 1), ('Gartenpflege', 1)],
      );

      waehleAbrechnung(tester, null);
      await tester.pumpAndSettle();
      expect(find.byType(Abrechnungsuebersicht), findsOneWidget);
      expect(find.text('Neue Kostenart'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('behält nach dem Speichern den Fokus, und die gehaltene Taste öffnet nichts',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await trageAbrechnungEin(db, 1, wohnung: await ersteWohnung(db), jahr: 2025);
      });
      await oeffneNebenkosten(tester);
      expect(find.text('Noch keine Kostenpositionen'), findsOneWidget);
      final knopf = find.text('Neue Kostenart');
      await tester.ensureVisible(knopf);
      Focus.of(tester.element(knopf)).requestFocus();
      await tester.pumpAndSettle();
      // Mit der ersten Kostenart weicht der Leerzustand der Tabelle.
      for (final art in ['Aufzug', 'Gartenpflege']) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget, reason: art);
        await tester.enterText(eingabefeld('Kostenart'), art);
        await tester.enterText(eingabefeld('Kosten Haus'), '1200');
        await tester.pumpAndSettle();
        Focus.of(tester.element(find.text('Speichern'))).requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing, reason: art);
        expect(find.text(art), findsOneWidget);
        expect(Focus.of(tester.element(knopf)).hasPrimaryFocus, isTrue, reason: art);
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.byType(Dialog), findsNothing, reason: art);
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      }
      expect(
        [for (final p in await lesePositionen(tester, db)) p.kostenart],
        ['Aufzug', 'Gartenpflege'],
      );
      await beendeApp(tester);
    });

    testWidgets('bleibt im schmalen Fenster stehen, wenn die Tabelle rollt', (tester) async {
      await starteMappe(tester, fenster: const Size(1100, 700));
      final knopf = find.widgetWithText(OutlinedButton, 'Neue Kostenart');
      await tester.ensureVisible(knopf);
      await tester.pumpAndSettle();
      final vorher = tester.getRect(knopf);
      expect(vorher.right, lessThan(1100 - Mass.abstand24));
      final spalte = tester.getRect(find.text('Kosten Haus'));
      await tester.drag(find.text('Kosten Haus'), const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('Kosten Haus')).left, lessThan(spalte.left - 50));
      expect(tester.getRect(knopf), vorher);
      await beendeApp(tester);
    });
  });

  group('Kostenpositionen', () {
    const wartung = 'Wartung der gemeinsamen Heizungs- und Warmwasseranlage im Nebengebäude';

    /// Der Tooltip des Kennzeichens [text].
    String tooltip(WidgetTester tester, String text) => tester
        .widget<Tastentooltip>(find.ancestor(
          of: find.byWidgetPredicate((w) => w is StatusChip && w.text == text),
          matching: find.byType(Tastentooltip),
        ))
        .text
        .replaceAll('\u00A0', ' ');

    testWidgets('ein bei großer Schrift gekürzter Spaltenkopf steht ganz im Tooltip',
        (tester) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final hinweis =
          find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Veränderung');
      await starteApp(tester, vorbereiten: ladeMietwohnung);
      await oeffneNebenkosten(tester);
      expect(hinweis, findsNothing);
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      await tester.pumpAndSettle();
      expect(hinweis, findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('jedes Kennzeichen nennt im Tooltip seinen ganzen Text und alles Weitere',
        (tester) async {
      await starteApp(tester, uhr: () => DateTime(2026, 12, 3, 8), vorbereiten: (db) async {
        await ladeMietwohnung(db);
        await db.delete(db.nebenkostenpositionen).go();
        await trageKostenartEin(
          db, wartung, 97600,
          schluessel: 'Wohnfläche',
          mehr: const NebenkostenpositionenCompanion(
            betrkv: Value('§ 2 Nr. 4a'),
            anteilLautAbrechnung: Value(12412),
            vorjahrAnteil: Value(10000),
          ),
        );
        for (final (name, katalog, mitzaehlen, schluessel) in [
          ('Kabel-TV', 'kabel_grundgebuehr', false, 'Direkt / Verbrauch'),
          ('Verwaltung', 'verwaltung', true, 'Direkt / Verbrauch'),
          ('Glasfaser', 'glasfaser', true, 'Direkt / Verbrauch'),
          ('Alarmanlage', null, false, 'Direkt / Verbrauch'),
          ('Stellplatz', null, true, 'Eigener Schlüssel'),
        ]) {
          await trageKostenartEin(
            db, name, 120,
            schluessel: schluessel,
            mehr: NebenkostenpositionenCompanion(
              katalog: Value(katalog),
              umlagefaehig: Value(mitzaehlen),
            ),
          );
        }
        await trageKostenartEin(
          db, 'Hausreinigung', 456,
          mehr: const NebenkostenpositionenCompanion(vorjahrAnteil: Value(400)),
        );
      });
      await oeffneNebenkosten(tester);
      final chips = [
        for (final c in tester.widgetList<StatusChip>(
          find.descendant(of: find.byType(Datentabelle), matching: find.byType(StatusChip)),
        ))
          (c.typ, c.text.replaceAll('\u00A0', ' ')),
      ];
      final abweichung = chips.first.$2;
      expect(abweichung, startsWith('Weicht ab: '));
      expect(chips.skip(1), [
        (StatusTyp.warnung, 'Kabel: nicht mehr im Katalog'),
        (StatusTyp.info, 'Steht nicht im Katalog'),
        (StatusTyp.info, 'Glasfaser: über 60 €'),
        (StatusTyp.warnung, 'Herausgerechnet'),
        (StatusTyp.warnung, 'Schlüssel unvollständig'),
        (StatusTyp.warnung, '+14 % ggü. Vorjahr'),
      ]);

      String voll(String text) => tooltip(
            tester,
            tester
                .widgetList<StatusChip>(find.byType(StatusChip))
                .map((c) => c.text)
                .firstWhere((t) => t.replaceAll('\u00A0', ' ') == text),
          );
      final erster = voll(abweichung).split('\n\n');
      expect(erster, [
        abweichung,
        'Laut Abrechnung 12.412,00 €, nachgerechnet 11.971,25 €.',
        '+20 % ggü. Vorjahr',
        'Vorjahr 10.000,00 €, jetzt 11.971,25 €.',
      ]);
      expect(voll('Kabel: nicht mehr im Katalog').split('\n\n'), [
        'Kabel: nicht mehr im Katalog · herausgerechnet',
        textKabel.replaceAll('\u00A0', ' '),
        'Zählt beim Nachrechnen nicht mit.',
      ]);
      expect(
        voll('Herausgerechnet'),
        'Herausgerechnet\n\nZählt beim Nachrechnen nicht mit.',
      );
      expect(
        voll('Schlüssel unvollständig'),
        'Schlüssel unvollständig\n\nOhne vollständigen Schlüssel ist dein Anteil 0 €.',
      );

      // Gekürztes steht ganz im Tooltip.
      expect(tooltipMit(wartung), findsOneWidget);
      final laut = 'Laut Abrechnung ${euro(12412)}';
      final text = tester.renderObject<RenderParagraph>(find.text(laut));
      expect(text.didExceedMaxLines ? tooltipMit(laut) : find.text(laut), findsOneWidget);
      // Ein eigener Vorjahreswert braucht keine Herkunft.
      expect(find.text(euro(10000)), findsOneWidget);
      expect(tooltipMit('aus der Abrechnung 2024'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ein übernommener Vorjahreswert nennt seine Abrechnung', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMietwohnung(db);
        await trageAbrechnungEin(db, 2, wohnung: await ersteWohnung(db), jahr: 2024);
        await trageKostenartEin(db, 'Hausreinigung', 200, eckdaten: 2);
      });
      await oeffneNebenkosten(tester);
      waehleAbrechnung(tester, 1);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: tooltipMit('aus der Abrechnung 2024'),
          matching: find.text(euro(200)),
        ),
        findsOneWidget,
      );
      expect(find.text('+57 % ggü. Vorjahr'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Herausgerechnetes gibt es nur die Summe', (tester) async {
      await starteApp(tester, vorbereiten: (db) async {
        await ladeMietwohnung(db);
        await db.update(db.nebenkostenpositionen).write(
              const NebenkostenpositionenCompanion(umlagefaehig: Value(true)),
            );
      });
      await oeffneNebenkosten(tester);
      expect(find.text('6 Positionen'), findsOneWidget);
      expect(find.text('Davon mitgezählt'), findsNothing);
      await tippe(tester, find.text('6 Positionen'));
      expect(find.byType(Dialog), findsNothing);
      await beendeApp(tester);
    });

    for (final (laden, text) in [
      (ladeMietwohnung, 'Trag die Positionen deiner Abrechnung ein.'),
      (ladeHausgeld, 'Trag die Positionen deiner Abrechnung ein.'),
      (ladeHauskosten, 'Trag deine Hauskosten ein.'),
    ]) {
      testWidgets('ohne Kostenart: $text', (tester) async {
        await starteApp(tester, vorbereiten: (db) async {
          await laden(
            db,
            mehr: const NebenkosteneckdatenCompanion(ergebnisLautAbrechnung: Value(null)),
          );
          await db.delete(db.nebenkostenpositionen).go();
        });
        await oeffneNebenkosten(tester);
        expect(find.text('Noch keine Kostenpositionen'), findsOneWidget);
        expect(find.textContaining(text), findsOneWidget);
        await tippe(tester, find.text('Übliche Kostenarten anlegen'));
        expect(find.byType(Datentabelle), findsOneWidget);
        await beendeApp(tester);
      });
    }
  });

  group('Zeile der Wohnung', () {
    Future<AppDatenbank> starte(
      WidgetTester tester,
      Future<void> Function(AppDatenbank db) vorbereiten, {
      List<Override> ueberschreiben = const [],
    }) async {
      final db = await starteApp(
        tester,
        vorbereiten: vorbereiten,
        ueberschreiben: ueberschreiben,
      );
      await oeffneNebenkosten(tester);
      return db;
    }

    Future<void> eine(AppDatenbank db) async =>
        trageAbrechnungEin(db, 1, wohnung: await ersteWohnung(db), jahr: 2026);

    Future<void> macheUnlesbar(AppDatenbank db) => db.customUpdate(
          "UPDATE nebenkosteneckdaten SET von = 'kaputt'",
          updates: {db.nebenkosteneckdaten},
        );

    final bereiche = find.widgetWithText(AuswahlChip, 'Nebenkosten');
    final zeile = find.byType(Wohnungszeile);

    for (final (fall, vorbereiten, ziel, abstand) in [
      ('über einer Abrechnung', eine, find.byType(Card), 24.0),
      ('im Leerzustand', (AppDatenbank db) async {}, find.byType(Leerzustand), 24.0),
      (
        'bei einer Pauschale',
        (AppDatenbank db) => db
            .update(db.objekte)
            .write(const ObjekteCompanion(nebenkostenPauschale: Value(true))),
        find.textContaining('Bei einer Pauschale'),
        24.0,
      ),
      (
        'über der Auswahl',
        (AppDatenbank db) async {
          await eine(db);
          await trageAbrechnungEin(db, 2, wohnung: await ersteWohnung(db), jahr: 2025);
        },
        find.byType(Abrechnungsauswahl),
        16.0,
      ),
      (
        'über einer nicht lesbaren',
        (AppDatenbank db) async {
          await eine(db);
          await macheUnlesbar(db);
        },
        find.textContaining('konnte nicht berechnet werden'),
        24.0,
      ),
    ]) {
      testWidgets('steht $fall', (tester) async {
        await starte(tester, vorbereiten);
        expect(zeile, findsOneWidget);
        final lage = tester.getRect(zeile);
        expect(lage.height, greaterThanOrEqualTo(40));
        expect(lage.top, moreOrLessEquals(tester.getRect(bereiche).bottom + 24, epsilon: 4.1));
        final darunter = tester.getRect(
          find.descendant(of: find.byType(NebenkostenBereich), matching: ziel).first,
        );
        expect(darunter.top, moreOrLessEquals(lage.bottom + abstand, epsilon: 0.1));
        await beendeApp(tester);
      });
    }

    testWidgets('steht über der Liste, auch wenn sich keine lesen lässt', (tester) async {
      final db = await starte(tester, (db) async {
        await eine(db);
        await trageAbrechnungEin(db, 2, wohnung: await ersteWohnung(db), jahr: 2025);
      });
      waehleAbrechnung(tester, null);
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        final liste = tester.getRect(find.byType(Abrechnungsuebersicht));
        expect(liste.top, moreOrLessEquals(tester.getRect(zeile).bottom + 16, epsilon: 0.1));
        await schreibe(tester, () => macheUnlesbar(db));
      }
      expect(find.text('Abrechnung nicht lesbar'), findsNWidgets(2));
      await beendeApp(tester);
    });

    testWidgets('was fehlt, folgt ihr ohne Abstand', (tester) async {
      await starteApp(tester, uhr: () => DateTime(2028, 1, 5, 8), vorbereiten: eine);
      await oeffneNebenkosten(tester);
      final satz = find.text('Für 2027 ist noch keine Abrechnung angelegt.');
      final unter = tester.getRect(zeile).bottom;
      expect(tester.getRect(satz).center.dy, moreOrLessEquals(unter + 20, epsilon: 4.1));
      await beendeApp(tester);
    });

    testWidgets('gibt es nur im Bereich „Nebenkosten“ und nur bei einer Wohnung', (tester) async {
      await starte(tester, eine);
      expect(zeile, findsOneWidget);
      await tippe(tester, find.widgetWithText(AuswahlChip, 'Abrechnungen'));
      expect(zeile, findsNothing);
      await beendeApp(tester);

      final db = await starte(tester, ladeVierAbrechnungen);
      for (final id in [null, 2]) {
        ProviderScope.containerOf(tester.element(find.byType(NebenkostenBereich)))
            .read(wohnungsspeicherProvider.notifier)
            .zeige(id);
        await tester.pumpAndSettle();
        expect(zeile, findsNothing);
        expect(find.byType(Wohnungsleiste), findsOneWidget);
      }
      // Ohne Zeile und ohne Fehlendes beginnt der Inhalt gleich 24 unter den Bereichen.
      await schreibe(tester, () => db.delete(db.nebenkostenpositionen).go());
      await schreibe(tester, () => db.delete(db.nebenkosteneckdaten).go());
      await schreibe(
        tester,
        () => db.update(db.objekte).write(const ObjekteCompanion(wohnform: Value('Miete'))),
      );
      expect(
        tester.getRect(find.byType(Leerzustand)).top,
        moreOrLessEquals(tester.getRect(bereiche).bottom + 24, epsilon: 4.1),
      );
      await beendeApp(tester);
    });

    testWidgets('ändert die Wohnung und legt die zweite an', (tester) async {
      final db = await starte(tester, eine);
      await tippe(
        tester,
        find.descendant(of: zeile, matching: find.widgetWithText(TextButton, 'Angaben ergänzen')),
      );
      expect(find.text('Wohnung bearbeiten'), findsOneWidget);
      await tester.enterText(eingabefeld('Personen im Haushalt'), '2');
      await tippe(tester, find.text('Speichern'));
      // Der Dialog fragt noch, ob die Abrechnung das übernehmen soll.
      expect(find.text('Auch für die Abrechnung übernehmen?'), findsOneWidget);
      await tippe(tester, find.text('Speichern').last);
      expect(find.descendant(of: zeile, matching: find.text('Ändern')), findsOneWidget);
      expect(
        find.descendant(of: zeile, matching: find.textContaining('2 Personen')),
        findsOneWidget,
      );

      await tippe(
        tester,
        find.descendant(of: zeile, matching: find.byTooltip('Weitere Aktionen')),
      );
      await tippe(tester, find.text('Weitere Wohnung oder Haus'));
      await tester.enterText(eingabefeld('Name'), 'Ferienhaus');
      await tippe(tester, find.text('Speichern'));
      expect(await tester.runAsync(() => db.select(db.objekte).get()), hasLength(2));
      // Ab jetzt wählt die Leiste; die Zeile gibt es nicht mehr.
      expect(zeile, findsNothing);
      expect(find.byType(Wohnungsleiste), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('sind die Wohnungen nicht lesbar, sind beide Knöpfe im Leerzustand gesperrt',
        (tester) async {
      final db = await starte(tester, (_) async {}, ueberschreiben: [
        wohnungenProvider.overrideWith((ref) => Stream.error(Exception('Datei ist gesperrt'))),
      ]);
      expect(zeile, findsNothing);
      for (final text in ['Neue Abrechnung', 'Übliche Kostenarten anlegen']) {
        final knopf = find.descendant(
          of: find.byType(Leerzustand),
          matching: find.ancestor(
            of: find.text(text),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );
        expect(tester.widget<ButtonStyleButton>(knopf).onPressed, isNull, reason: text);
        expect(
          find.ancestor(of: knopf, matching: tooltipMit(wohnungenUnlesbarText)),
          findsOneWidget,
          reason: text,
        );
      }
      expect(await tester.runAsync(() => db.select(db.nebenkosteneckdaten).get()), isEmpty);
      await beendeApp(tester);
    });

    testWidgets('ohne Kennzahlen bleibt über den Bereichen nur ein Abstand', (tester) async {
      double abstand() =>
          tester.getRect(bereiche).top - tester.getRect(find.byType(Modulkopf)).bottom;
      await starte(tester, (_) async {});
      expect(find.byType(KpiKarte), findsNothing);
      expect(abstand(), moreOrLessEquals(24, epsilon: 4.1));
      await beendeApp(tester);

      await starte(tester, eine);
      final karte = tester.getRect(
        find.ancestor(of: find.byType(KpiKarte).first, matching: find.byType(IntrinsicHeight)),
      );
      expect(abstand(), moreOrLessEquals(24 + karte.height + 24, epsilon: 4.1));
      await beendeApp(tester);
    });

    testWidgets('passt mit langem Namen und großer Schrift in 1100 × 700', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await starteApp(tester, vorbereiten: (db) async {
        await eine(db);
        await db.update(db.objekte).write(const ObjekteCompanion(
              name: Value('Ferienwohnung Müritz mit Bootssteg, Gartenhaus und Stellplatz am See'),
              wohnflaeche: Value(78.5),
              personen: Value(2),
            ));
      });
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      await oeffneNebenkosten(tester);
      expect(tester.takeException(), isNull);
      final menue = find.descendant(of: zeile, matching: find.byTooltip('Weitere Aktionen'));
      expect(tester.getRect(menue).right, lessThanOrEqualTo(1100 - 24));
      await beendeApp(tester);
    });
  });

  testWidgets('bei 1100 × 700 sind alle Knöpfe erreichbar und die Zeilen vollständig',
      (tester) async {
    final db = await starteMappe(
      tester,
      eckdaten: ohneZugang,
      abgegeben: {2025},
      fenster: const Size(1100, 700),
    );
    await tippe(tester, find.text('§ 35a festhalten'));
    await waehleJahr(tester, '2025 – Zeitraum der Abrechnung');
    await tippe(tester, find.widgetWithText(FilledButton, 'Festhalten'));
    await schreibe(
      tester,
      () => (db.delete(db.steuerbelege)..where((b) => b.herkunft.equals('nebenkosten'))).go(),
    );
    // Der Wert braucht zwei Zeilen; keine Bezeichnung endet mit „…“.
    final wert = find.text('am 03.12.2026 · keine Belege mehr da');
    expect(tester.getSize(wert).height, greaterThan(30));
    final texte = find.descendant(of: find.byType(Angabenkarte), matching: find.byType(Text));
    expect(zeilen(tester), isNotEmpty);
    expect(texte, findsWidgets);
    // Nur das Kennzeichen hält seinen Text in einer Zeile.
    for (final element in texte.evaluate()) {
      if (element.findAncestorWidgetOfExactType<StatusChip>() != null) continue;
      final text = element.widget as Text;
      expect(text.overflow, isNull);
    }
    await tippe(tester, find.text('Festhalten lösen'));
    await tippe(tester, find.widgetWithText(FilledButton, 'Lösen'));
    await beendeApp(tester);
  });
}
