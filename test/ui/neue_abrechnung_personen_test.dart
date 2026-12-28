// Eine neue Abrechnung beginnt mit den Personen der Wohnung und zählt nie mehr als
// die Kosten des ganzen Hauses – bis in Kennzahl, Startseite und Rückfrage.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/ui/widgets/modulkopf.dart';
import 'package:finanzplanung/ui/zaehler/wohnung_dialoge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_hilfen.dart';
import 'nebenkosten_helfer.dart';
import 'test_app.dart';
import 'wohnungsrahmen.dart' hide stoere;

String _inhalt(WidgetTester tester, String feld) =>
    tester.widget<TextFormField>(eingabefeld(feld)).controller!.text;

void main() {
  testWidgets('Müllbeseitigung über 240,00 € zählt bei drei Personen 240,00 €', (tester) async {
    final db = await starteApp(
      tester,
      uhr: () => DateTime(2026, 12, 3, 8),
      vorbereiten: (db) async {
        await setzeErste(
          db,
          const ObjekteCompanion(wohnflaeche: Value(85), personen: Value(3)),
        );
        // Ohne Einnahmen zeigt die Startseite noch keine Hinweise.
        await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
              bezeichnung: 'Gehalt',
              betrag: 3000,
              kategorie: 'Gehalt',
              intervall: 'monatlich',
            ));
      },
    );
    await oeffneNebenkosten(tester);
    await tippe(
      tester,
      find.descendant(of: find.byType(Leerzustand), matching: find.text('Neue Abrechnung')),
    );
    await tippe(tester, find.text('Anlegen').last);

    // Gleich danach stehen die Eckdaten offen; unverändert lassen sie sich speichern.
    await tippe(tester, find.text('Nutzung und Größe'));
    expect(_inhalt(tester, 'Personen im Haushalt'), '3');
    expect(_inhalt(tester, 'Personen im Haus'), '3');
    final vorher = await leseEckdaten(tester, db);
    await tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);
    expect(await leseEckdaten(tester, db), vorher);
    expect(zeilen(tester)['Personen'], '3 von 3');

    await tippe(tester, find.text('Müllbeseitigung'));
    await tester.enterText(eingabefeld('Kosten Haus'), '240');
    await tester.pumpAndSettle();
    expect(find.textContaining('× 3 / 3 Personen'), findsOneWidget);
    expect(find.textContaining(euro(720)), findsNothing);
    await tippe(tester, find.text('Speichern'));
    expect(find.byType(Dialog), findsNothing);

    final [kosten, _, ergebnis, _] = kennzahlen(tester);
    expect((kosten.$1, kosten.$2), ('Abrechenbare Kosten', euro(240)));
    expect((ergebnis.$1, ergebnis.$2), ('Ergebnis', 'Nachzahlung ${euro(240)}'));

    await tippe(tester, find.text('Dashboard').first);
    await klappeHinweiseAuf(tester);
    expect(
      hinweisChips(tester).where((t) => t.startsWith('Nachzahlung')),
      ['Nachzahlung ${euro(240)}'],
    );
    await beendeApp(tester);
  });

  testWidgets('eine zu kleine Fläche des Hauses fehlt an der Kostenart', (tester) async {
    await starteApp(
      tester,
      uhr: () => DateTime(2027, 12, 3, 8),
      vorbereiten: (db) async {
        final wohnung = await setzeErste(db, const ObjekteCompanion(wohnflaeche: Value(85)));
        final repo = NebenkostenRepository(db);
        Future<int> lege(int jahr) => repo.legeAbrechnungAn(
              wohnungId: wohnung,
              art: Abrechnungsart.beides,
              zeitraum: (von: tag(jahr, 1, 1), bis: tag(jahr, 12, 31)),
              kostenarten: Kostenartenwahl.uebliche,
              am: tag(2027, 12, 3),
            );
        await repo.speichereEckdaten(
          await lege(2025),
          const NebenkosteneckdatenCompanion(wohnflaecheHaus: Value(60)),
        );
        await lege(2026);
      },
    );
    await oeffneNebenkosten(tester);
    expect(zeilen(tester)['Zeitraum'], '01.01.2026 – 31.12.2026');
    expect(zeilen(tester)['Wohnfläche'], '85\u00A0m² von 0\u00A0m²');
    await tippe(tester, find.text('Grundsteuer'));
    expect(
      find.textContaining('Die Angabe zum Haus fehlt in den Eckdaten. '),
      findsOneWidget,
    );
    await beendeApp(tester);
  });

  testWidgets('„Beides“ ist erst gesperrt, wenn der Haushalt über das Haus hinauswächst',
      (tester) async {
    final r = await starteWohnungsrahmen(tester, vorbereiten: (db) async {
      final wohnung = await setzeErste(
        db,
        const ObjekteCompanion(wohnflaeche: Value(85), personen: Value(3)),
      );
      await NebenkostenRepository(db).legeAbrechnungAn(
        wohnungId: wohnung,
        art: Abrechnungsart.beides,
        zeitraum: (von: tag(2025, 1, 1), bis: tag(2025, 12, 31)),
        kostenarten: Kostenartenwahl.uebliche,
        am: wohnungstag,
      );
    });

    Future<void> tippeAuf(Finder ziel) async {
      await tester.ensureVisible(ziel);
      await tester.pumpAndSettle();
      await tester.tap(ziel);
      await r.warte();
    }

    Future<void> setzePersonen(String anzahl) async {
      await r.zeige((c, ref) => zeigeWohnung(c, ref, bisher: r.mit('Wohnung')));
      await tester.enterText(wohnungsfeld('Personen im Haushalt'), anzahl);
      await tester.pumpAndSettle();
      await tippeAuf(find.text('Speichern'));
    }

    Future<(int, int)> gespeichert() async {
      final e = await leseEckdaten(tester, r.db);
      return (e.personen, e.personenHaus);
    }

    const grund = 'In der Abrechnung stehen 3 Personen im Haus. Ändere zuerst dort die Angaben.';
    expect(await gespeichert(), (3, 3));

    await setzePersonen('4');
    expect(find.text(grund), findsOneWidget);
    // Die gesperrte Zeile lässt sich nicht wählen.
    await tippeAuf(find.text('Beides'));
    await tippeAuf(find.text('Speichern').last);
    expect(await gespeichert(), (3, 3));

    await setzePersonen('2');
    expect(find.text(grund), findsNothing);
    await tippeAuf(find.text('Beides'));
    await tippeAuf(find.text('Speichern').last);
    expect(await gespeichert(), (2, 3));

    // Drei von drei passen wieder.
    await setzePersonen('3');
    expect(find.text(grund), findsNothing);
    await tippeAuf(find.text('Beides'));
    await tippeAuf(find.text('Speichern').last);
    expect(await gespeichert(), (3, 3));
    await beendeWohnungsrahmen(tester);
  });
}
