// Die Zählerbereiche und ihre Dialoge im kleinsten Fenster mit langen Namen, auch
// mit größerer Schrift: Ein Überlauf ließe den Test scheitern.
import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/widgets/zweizeilig.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';
import 'zaehler_daten.dart';

const _name = 'Allgemeinstrom Treppenhaus und Tiefgarage';
const _wohnung = 'Ferienhaus an der Müritz';

Future<void> _daten(AppDatenbank db) async {
  await ladeZweiWohnungen(db, wohnung: _wohnung, zaehler: _name);
  final repo = ZaehlerRepository(db);
  final erste = (await db.select(db.objekte).get()).first.id;
  for (final name in ['$_name alt', 'Altes Gas']) {
    final id = await legeZaehlerAn(db, erste, name, medium: 'Gas');
    await repo.schliesseZaehlerAb(
        id: id, am: tag(2026, 12, 5), name: '$name (bis 05.12.2026)');
  }
  await repo.speichereGutschrift(
    zaehlerId: 4,
    datum: tag(2026, 3, 1),
    bezeichnung: 'Neukundenbonus des Versorgers für das erste Jahr',
    betrag: 1234.56,
  );
  await repo.speichereStand(
    zaehlerId: 4,
    datum: tag(2026, 12, 10),
    stand: 3050,
    neuerStand: 5,
    ablesart: const Value('geschaetzt'),
    notiz: 'im Keller hinten links abgelesen',
  );
}

void main() {
  /// Der Knopf lässt sich ins Bild holen und trifft dort auch.
  Future<void> erreichbar(WidgetTester tester, String text) async {
    final knopf = find.widgetWithText(FilledButton, text);
    await tester.ensureVisible(knopf);
    await tester.pumpAndSettle();
    expect(knopf.hitTestable(), findsOneWidget, reason: text);
  }

  for (final schrift in [1.0, 1.25]) {
    final zusatz = schrift == 1 ? '' : ' mit größerer Schrift';

    Future<AppDatenbank> starte(WidgetTester tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = schrift;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = await starteZaehler(
        tester, _daten,
        heute: tag(2027, 2, 20), fenster: const Size(1100, 700), //
      );
      await oeffneModul(tester);
      await tippe(tester, find.widgetWithText(AuswahlChip, 'Alle'));
      return db;
    }

    testWidgets('alle Bereiche$zusatz', (tester) async {
      await starte(tester);
      expect(find.text('Abrechnung fehlt'), findsNWidgets(3));
      expect(find.text('Jahr abrechnen …').hitTestable(), findsOneWidget);
      await tippe(tester, find.text('Abgeschlossene anzeigen (2)'));
      // Ein gekürzter Name steht ganz im Tooltip.
      expect(
        find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith(_name)),
        findsWidgets,
      );
      for (final bereich in ['Preise', 'Ablesungen', 'Lieferungen', 'Abrechnungen']) {
        await zeigeBereich(tester, bereich);
        expect(tester.takeException(), isNull, reason: bereich);
        // Beträge und ihre Zusätze werden eher kleiner, als dass etwas fehlt.
        final gekuerzt = [
          for (final z in tester.widgetList<Zweizeilig>(find.byType(Zweizeilig)))
            if (!z.ganz) z.unten,
        ];
        expect(gekuerzt, everyElement(endsWith(' Tage')), reason: bereich);
      }
      await beendeApp(tester);
    });

    testWidgets('alle Dialoge$zusatz', (tester) async {
      await starte(tester);
      Future<void> zu(String knopf) async {
        await erreichbar(tester, knopf);
        await tippe(tester, find.text('Abbrechen').last);
        expect(find.byType(Dialog), findsNothing);
      }

      await tippe(tester, find.text(_name).last);
      await zu('Speichern');
      await tippe(tester, find.text(_name).last);
      await tippe(tester, find.text('Abschließen …'));
      await zu('Abschließen');
      await tippe(tester, find.text('Abgeschlossene anzeigen (2)'));
      await tippe(tester, find.text('$_name alt (bis 05.12.2026)'));
      expect(find.text('Letzten Stand eintragen …'), findsOneWidget);
      expect(find.text('Schlussabrechnung festhalten …'), findsOneWidget);
      await tippe(tester, find.text('Schlussabrechnung festhalten …'));
      await tester.enterText(feld('Stand am Ende'), '3020');
      await tester.pumpAndSettle();
      await zu('Speichern');

      await tippe(tester, find.text('Jahr abrechnen …'));
      await tester.enterText(feld('bis'), '31.01.2027');
      await tester.enterText(feld('Stand am Ende'), '3200');
      await tester.enterText(feld('Kosten laut Abrechnung'), '900');
      await tester.pumpAndSettle();
      await erreichbar(tester, 'Weiter mit Gas');
      await tippe(tester, find.text('Weiter mit Gas'));
      await tester.enterText(feld('Stand am Ende'), '3200');
      await tester.pumpAndSettle();
      // Der lange Name steht gekürzt im Knopf.
      await tippe(tester, find.text('Weiter mit Allgemeinstrom Treppenha…'));
      await tester.enterText(feld('Stand am Ende'), '3200');
      await tester.pumpAndSettle();
      expect(find.textContaining('Unser Anteil (½)'), findsOneWidget);
      await zu('Speichern');

      await zeigeBereich(tester, 'Preise');
      await tippe(tester, find.widgetWithText(TextButton, 'Neuer Preisstand'));
      await tester.enterText(feld('Zahlungen im Jahr'), '11');
      await tester.pumpAndSettle();
      await zu('Speichern');
      await tippe(tester, find.text('Gutschrift erfassen'));
      await zu('Speichern');
      await zeigeBereich(tester, 'Ablesungen');
      await tippe(tester, find.text('10.12.2026'));
      await zu('Speichern');
      await zeigeBereich(tester, 'Lieferungen');
      await tippe(tester, find.text('01.02.2026'));
      await zu('Speichern');
      await beendeApp(tester);
    });
  }
}
