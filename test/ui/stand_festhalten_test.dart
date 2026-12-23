import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_dialoge.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/status_chip.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_hilfen.dart';
import 'mappe_daten.dart';
import 'stand_daten.dart';
import 'test_app.dart';

const _bandFesthalten = 'Jahresende 2026: Für den 31.12. ist noch kein Stand festgehalten. Trag '
    'die Stände deiner Konten und Depots vom Jahresende ein und halte ihn fest.';
const _bandPruefen = 'Die App hat den Stand zum 31.12.2026 am 02.01.2027 selbst festgehalten. '
    'Prüfe die Werte gegen deine Auszüge, bevor du das Jahr abschließt.';
const _dialogbandPruefen = 'Die App hat diesen Stand am 02.01.2027 selbst festgehalten. Prüfe die '
    'Werte gegen deine Auszüge zum 31.12. – mit „Speichern“ gilt er als geprüft.';
const _vorbelegt = 'Vorbelegt mit den heutigen Ständen deiner Positionen und Sparziele. Hast du '
    'seit dem Monatsende neuere Werte eingetragen, trag hier die Werte vom Monatsende ein.';
const _uebernehmenErklaert = '„Aktuelle Werte übernehmen“ setzt Vermögen, liquide Mittel, '
    'Kontostand und Sparziele auf den Stand von heute; die Schulden bleiben zum Monatsende '
    'gerechnet.';
const _schuldenHeute = 'Schulden: Restschuld der Kredite von heute.';
String _schuldenZum(String datum) =>
    'Schulden: Restschuld der Kredite zum $datum – gerechnet, nicht der Stand von heute.';

/// Ein Betrag, wie er über das Feld gespeichert wird: auf Cent.
double _wieEingetragen(double betrag) => zahlAusText(zahlText(betrag))!;

final _zeitAm31 = DateTime(2026, 12, 31, 8);
final _zeitAm02 = DateTime(2027, 1, 2, 8);

Future<void> _oeffne(WidgetTester tester) =>
    tippeAuf(tester, find.text('Vermögen & Sparziele'));

/// Wie viele Zeilen des Verlaufs „automatisch“ tragen.
int _automatisch(WidgetTester tester) => tester
    .widgetList<StatusChip>(find.byType(StatusChip))
    .where((c) => c.text == 'automatisch')
    .length;

/// Die vier Felder, die „Aktuelle Werte übernehmen“ setzt, und die Schulden.
List<String> _betraege(WidgetTester tester) => [
      for (final f in [
        'Vermögen',
        'Schulden',
        'Davon liquide',
        'Kontostand Girokonto',
        'Sparziele angespart',
      ])
        standFeldText(tester, f),
    ];

void main() {
  group('Dialog „Stand festhalten“', () {
    final sondertilgungen = {
      DateTime.utc(2026, 11, 15): 1000.0,
      // Nach dem vorgeschlagenen Monatsende, vor dem Stichtag 03.12.2026.
      DateTime.utc(2026, 12, 1): 500.0,
    };

    testWidgets('vorbelegt mit den Werten von jetzt und den Schulden zum Monatsende',
        (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) => legeStandDatenAn(db, sondertilgungen: sondertilgungen),
      );
      await _oeffne(tester);
      // Vor dem 31.12. erinnert nichts.
      expect(find.byType(Hinweisband), findsNothing);

      await tippeAuf(tester, find.text('Stand festhalten'));
      final ende = await restschuldAm(tester, DateTime.utc(2026, 11, 30));
      final heute = await restschuldAm(tester, testStichtag);
      // Die Zahlung am 01.12. zählt für den 30.11. nicht.
      expect(ende - heute, closeTo(500, 0.005));
      expect(standFeldText(tester, 'Monatsende'), '30.11.2026');
      expect(_betraege(tester), [
        zahlText(standVermoegen),
        zahlText(ende),
        zahlText(standLiquide),
        zahlText(standKontostand),
        zahlText(standSparziele),
      ]);
      expect(find.text(_schuldenZum('30.11.2026')), findsOneWidget);
      expect(find.text(_vorbelegt), findsOneWidget);
      expect(find.text('Löschen'), findsNothing);

      await tippeAuf(tester, find.text('Speichern'));
      final s = (await staendeIn(tester, db)).single;
      expect(
        (s.monat, s.vermoegen, s.schulden, s.liquide, s.kontostand, s.sparziele, s.automatischAm),
        (
          DateTime.utc(2026, 11, 30),
          standVermoegen,
          _wieEingetragen(ende),
          standLiquide,
          standKontostand,
          standSparziele,
          null,
        ),
      );
      expect(find.text('November 2026'), findsOneWidget);
      expect(_automatisch(tester), 0);
      await beendeApp(tester);
    });

    testWidgets('am Monatsletzten schlägt er diesen Monat vor', (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2026, 11, 30, 8),
        vorbereiten: legeStandDatenAn,
      );
      await _oeffne(tester);
      await tippeAuf(tester, find.text('Stand festhalten'));
      expect(standFeldText(tester, 'Monatsende'), '30.11.2026');
      expect(find.text(_schuldenHeute), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ohne Kredite kein Hilfetext zu den Schulden', (tester) async {
      await starteApp(tester, vorbereiten: (db) => legeStandDatenAn(db, kredit: false));
      await _oeffne(tester);
      await tippeAuf(tester, find.text('Stand festhalten'));
      expect(standFeldText(tester, 'Schulden'), zahlText(0));
      expect(find.textContaining('Schulden: Restschuld'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('die Schulden folgen dem Monatsende, bis du sie selbst änderst', (tester) async {
      final db = await starteApp(
        tester,
        vorbereiten: (db) => legeStandDatenAn(db, sondertilgungen: sondertilgungen),
      );
      await _oeffne(tester);
      await tippeAuf(tester, find.text('Stand festhalten'));
      final oktober = await restschuldAm(tester, DateTime.utc(2026, 10, 31));
      final november = await restschuldAm(tester, DateTime.utc(2026, 11, 30));
      final heute = await restschuldAm(tester, testStichtag);
      expect({oktober, november, heute}, hasLength(3));
      expect(standFeldText(tester, 'Schulden'), zahlText(november));

      Future<void> monatsende(String text) async {
        await tester.enterText(standFeld('Monatsende'), text);
        await tester.pumpAndSettle();
      }

      await monatsende('31.10.2026');
      expect(standFeldText(tester, 'Schulden'), zahlText(oktober));
      expect(find.text(_schuldenZum('31.10.2026')), findsOneWidget);

      // Halb getippt, unlesbar oder zu spät: Es bleibt beim Oktober.
      for (final text in ['3', '31.', '31.12.202', '31.01.2027']) {
        await monatsende(text);
        expect(standFeldText(tester, 'Schulden'), zahlText(oktober), reason: text);
        expect(find.text(_schuldenZum('31.10.2026')), findsOneWidget, reason: text);
      }
      await tippeAuf(tester, find.text('Speichern'));
      expect(find.text('Höchstens das Ende des laufenden Monats'), findsOneWidget);
      expect(find.byType(StandDialog), findsOneWidget);
      expect(await staendeIn(tester, db), isEmpty);

      // Das Ende des laufenden Monats ist erlaubt; die Schulden sind die von heute.
      await monatsende('31.12.2026');
      expect(standFeldText(tester, 'Schulden'), zahlText(heute));
      expect(find.text(_schuldenHeute), findsOneWidget);

      // Selbst eingetragen, bleibt der Betrag stehen.
      await tester.enterText(standFeld('Schulden'), '9.999');
      await monatsende('31.10.2026');
      expect(standFeldText(tester, 'Schulden'), '9.999');
      expect(find.text(_schuldenZum('31.10.2026')), findsOneWidget);

      await tippeAuf(tester, find.text('Speichern'));
      final s = (await staendeIn(tester, db)).single;
      expect((s.monat, s.schulden), (DateTime.utc(2026, 10, 31), 9999.0));
      await beendeApp(tester);
    });

    testWidgets('leere freiwillige Felder bleiben leer, Vermögen und Schulden sind Pflicht',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: legeStandDatenAn);
      await _oeffne(tester);
      await tippeAuf(tester, find.text('Stand festhalten'));

      await tester.enterText(standFeld('Vermögen'), '');
      await tester.enterText(standFeld('Schulden'), '');
      await tester.enterText(standFeld('Davon liquide'), 'viel');
      await tester.enterText(standFeld('Kontostand Girokonto'), '');
      await tester.enterText(standFeld('Sparziele angespart'), '');
      await tippeAuf(tester, find.text('Speichern'));
      expect(find.text('Betrag angeben, z. B. 1.250,00'), findsNWidgets(3));
      expect(await staendeIn(tester, db), isEmpty);

      await tester.enterText(standFeld('Vermögen'), '30.000');
      await tester.enterText(standFeld('Schulden'), '0');
      await tester.enterText(standFeld('Davon liquide'), '');
      await tippeAuf(tester, find.text('Speichern'));
      final s = (await staendeIn(tester, db)).single;
      expect(
        (s.vermoegen, s.schulden, s.liquide, s.kontostand, s.sparziele, s.automatischAm),
        (30000.0, 0.0, null, null, null, null),
      );
      await beendeApp(tester);
    });
  });

  group('Dialog „Stand bearbeiten“', () {
    testWidgets('zeigt die gespeicherten Werte, führt nichts nach und zieht mit allen Werten um',
        (tester) async {
      final db = await starteApp(tester, vorbereiten: (db) async {
        await legeStandDatenAn(db, sondertilgungen: {DateTime.utc(2026, 11, 15): 1000});
        await db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
              monat: DateTime.utc(2026, 10, 31),
              vermoegen: 25000,
              schulden: 12000,
              liquide: const Value(6000),
              sparziele: const Value(700),
            ));
      });
      await _oeffne(tester);
      await tippeAuf(tester, find.text('Oktober 2026'));
      expect(find.text('Stand bearbeiten'), findsOneWidget);
      expect(standFeldText(tester, 'Monatsende'), '31.10.2026');
      expect(
        _betraege(tester),
        [zahlText(25000), zahlText(12000), zahlText(6000), '', zahlText(700)],
      );
      expect(find.byType(Hinweisband), findsNothing);
      expect(find.text(_vorbelegt), findsNothing);
      expect(find.text(_uebernehmenErklaert), findsNothing);
      expect(find.text('Löschen'), findsOneWidget);
      // Woher die Schulden stammen, weiß der Dialog nicht – er behauptet nichts.
      expect(find.textContaining('Schulden: Restschuld'), findsNothing);

      await tester.enterText(standFeld('Monatsende'), '30.11.2026');
      await tester.pumpAndSettle();
      expect(standFeldText(tester, 'Schulden'), zahlText(12000));
      expect(find.textContaining('Schulden: Restschuld'), findsNothing);

      await tippeAuf(tester, find.text('Speichern'));
      expect(find.text('Oktober 2026'), findsNothing);
      final s = (await staendeIn(tester, db)).single;
      expect(
        (s.monat, s.vermoegen, s.schulden, s.liquide, s.kontostand, s.sparziele, s.automatischAm),
        (DateTime.utc(2026, 11, 30), 25000.0, 12000.0, 6000.0, null, 700.0, null),
      );
      await beendeApp(tester);
    });

    testWidgets('ein von Hand festgehaltener Stand mit Kredit: kein Hilfetext zu den Schulden',
        (tester) async {
      await starteApp(tester, uhr: () => _zeitAm31, vorbereiten: (db) async {
        await legeStandDatenAn(db);
        await db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
              monat: DateTime.utc(2026, 12, 31),
              vermoegen: 25000,
              schulden: 12000,
            ));
      });
      await _oeffne(tester);
      await tippeAuf(tester, find.text('Dezember 2026'));
      expect(find.text('Stand bearbeiten'), findsOneWidget);
      expect(standFeldText(tester, 'Schulden'), zahlText(12000));
      expect(find.textContaining('Schulden: Restschuld'), findsNothing);

      await tester.enterText(standFeld('Monatsende'), '30.11.2026');
      await tester.pumpAndSettle();
      expect(find.textContaining('Schulden: Restschuld'), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('ein automatischer Stand: Hilfetext zum 31.12., solange der Monat bleibt',
        (tester) async {
      final db = await starteApp(tester, uhr: () => _zeitAm02, vorbereiten: legeStandDatenAn);
      await _oeffne(tester);
      final schulden = (await staendeIn(tester, db)).single.schulden;
      await tippeAuf(tester, find.text('Stand prüfen'));
      expect(find.text('Stand bearbeiten'), findsOneWidget);
      expect(find.text(_schuldenZum('31.12.2026')), findsOneWidget);

      Future<void> monatsende(String text) async {
        await tester.enterText(standFeld('Monatsende'), text);
        await tester.pumpAndSettle();
      }

      // Die Schulden gehören weiter zum 31.12. – zum 30.11. sind sie nicht gerechnet.
      await monatsende('30.11.2026');
      expect(standFeldText(tester, 'Schulden'), zahlText(schulden));
      expect(find.textContaining('Schulden: Restschuld'), findsNothing);

      await monatsende('31.12.2026');
      expect(standFeldText(tester, 'Schulden'), zahlText(schulden));
      expect(find.text(_schuldenZum('31.12.2026')), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('ein automatischer Stand des laufenden Monats: nie „… von heute.“',
        (tester) async {
      // Die Uhr steht wieder vor dem Tag, an dem die App den Stand festhielt.
      await starteApp(tester, uhr: () => _zeitAm31, vorbereiten: (db) async {
        await legeStandDatenAn(db);
        await db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
              monat: DateTime.utc(2026, 12, 31),
              vermoegen: 25000,
              schulden: 12000,
              automatischAm: Value(DateTime.utc(2027, 1, 2)),
            ));
      });
      await _oeffne(tester);
      await tippeAuf(tester, find.text('Dezember 2026'));
      expect(find.text('Stand bearbeiten'), findsOneWidget);
      expect(find.text(_schuldenZum('31.12.2026')), findsOneWidget);
      expect(find.text(_schuldenHeute), findsNothing);
      await beendeApp(tester);
    });
  });

  group('Jahresende in Vermögen & Sparziele', () {
    testWidgets('am 31.12. ohne Stand: Band in beiden Bereichen, der Knopf hält ihn fest',
        (tester) async {
      final db = await starteApp(tester, uhr: () => _zeitAm31, vorbereiten: legeStandDatenAn);
      await _oeffne(tester);
      expect(find.text(_bandFesthalten), findsOneWidget);
      await tippeAuf(tester, find.widgetWithText(AuswahlChip, 'Sparziele'));
      expect(find.text(_bandFesthalten), findsOneWidget);

      await tippeAuf(tester, find.text('Stand zum 31.12. festhalten'));
      expect(find.byType(StandDialog), findsOneWidget);
      expect(find.text('Stand festhalten'), findsOneWidget);
      expect(standFeldText(tester, 'Monatsende'), '31.12.2026');
      expect(find.text(_schuldenHeute), findsOneWidget);
      await tippeAuf(tester, find.text('Speichern'));

      expect(find.byType(Hinweisband), findsNothing);
      final s = (await staendeIn(tester, db)).single;
      expect((s.monat, s.automatischAm), (DateTime.utc(2026, 12, 31), null));
      await beendeApp(tester);
    });

    testWidgets('im März ohne Stand zum 31.12.: der Knopf öffnet den 31.12., nicht den Vormonat',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2027, 3, 15, 8),
        vorbereiten: (db) async {
          await legeStandDatenAn(db, sondertilgungen: {DateTime.utc(2027, 1, 15): 500});
          // Den automatischen Stand hat der Nutzer gelöscht.
          await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
        },
      );
      await _oeffne(tester);
      expect(find.text(_bandFesthalten), findsOneWidget);

      await tippeAuf(tester, find.text('Stand zum 31.12. festhalten'));
      final jahresende = await restschuldAm(tester, DateTime.utc(2026, 12, 31));
      final februar = await restschuldAm(tester, DateTime.utc(2027, 2, 28));
      expect(jahresende, isNot(closeTo(februar, 0.005)));
      expect(
        find.descendant(of: find.byType(StandDialog), matching: find.text('Stand festhalten')),
        findsOneWidget,
      );
      expect(standFeldText(tester, 'Monatsende'), '31.12.2026');
      expect(standFeldText(tester, 'Schulden'), zahlText(jahresende));
      expect(find.text(_schuldenZum('31.12.2026')), findsOneWidget);
      await tippeAuf(tester, find.text('Speichern'));

      expect(find.byType(Hinweisband), findsNothing);
      final s = (await staendeIn(tester, db)).single;
      expect((s.monat, s.automatischAm), (DateTime.utc(2026, 12, 31), null));
      await beendeApp(tester);
    });

    testWidgets('ein automatischer Stand: Band und Chip, bis er geprüft ist', (tester) async {
      final db = await starteApp(tester, uhr: () => _zeitAm02, vorbereiten: legeStandDatenAn);
      await _oeffne(tester);
      expect(find.text(_bandPruefen), findsOneWidget);
      expect(_automatisch(tester), 1);
      final schulden = (await staendeIn(tester, db)).single.schulden;
      await tippeAuf(tester, find.widgetWithText(AuswahlChip, 'Sparziele'));
      expect(find.text(_bandPruefen), findsOneWidget);

      // Seit dem Festhalten ist das Girokonto gewachsen.
      await tester.runAsync(() => (db.update(db.vermoegenspositionen)
            ..where((p) => p.art.equals('Girokonto')))
          .write(const VermoegenspositionenCompanion(stand: Value(3000))));
      await tester.pumpAndSettle();

      await tippeAuf(tester, find.text('Stand prüfen'));
      expect(find.text('Stand bearbeiten'), findsOneWidget);
      expect(find.text(_dialogbandPruefen), findsOneWidget);
      expect(find.text(_uebernehmenErklaert), findsOneWidget);
      expect(find.text('Löschen'), findsOneWidget);
      expect(_betraege(tester), [
        zahlText(standVermoegen),
        zahlText(schulden),
        zahlText(standLiquide),
        zahlText(standKontostand),
        zahlText(standSparziele),
      ]);

      await tippeAuf(tester, find.text('Aktuelle Werte übernehmen'));
      expect(_betraege(tester), [
        zahlText(28000),
        zahlText(schulden),
        zahlText(8000),
        zahlText(3000),
        zahlText(standSparziele),
      ]);

      await tippeAuf(tester, find.text('Speichern'));
      expect(find.byType(Hinweisband), findsNothing);
      await tippeAuf(tester, find.widgetWithText(AuswahlChip, 'Vermögen'));
      expect(find.byType(Hinweisband), findsNothing);
      expect(find.text('Dezember 2026'), findsOneWidget);
      expect(_automatisch(tester), 0);
      final s = (await staendeIn(tester, db)).single;
      expect(
        (s.vermoegen, s.schulden, s.liquide, s.kontostand, s.automatischAm),
        (28000.0, _wieEingetragen(schulden), 8000.0, 3000.0, null),
      );
      await beendeApp(tester);
    });

    testWidgets('nach einem geprüften Stand kein Band', (tester) async {
      await starteApp(tester, uhr: () => _zeitAm02, vorbereiten: (db) async {
        await legeStandDatenAn(db);
        await db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
              monat: DateTime.utc(2026, 12, 31),
              vermoegen: 1,
              schulden: 0,
            ));
      });
      await _oeffne(tester);
      expect(find.text('Dezember 2026'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      expect(_automatisch(tester), 0);
      await beendeApp(tester);
    });

    testWidgets('ohne Daten kein Band', (tester) async {
      await starteApp(tester, uhr: () => _zeitAm02, vorbereiten: (db) async {
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
      });
      await _oeffne(tester);
      expect(find.byType(Hinweisband), findsNothing);
      await beendeApp(tester);
    });
  });

  group('Jahresende im Dashboard', () {
    const festhalten = 'Jahresende: Stand zum 31.12.2026 festhalten';
    const pruefen = 'Jahresende: automatisch festgehaltenen Stand prüfen';
    final bisherErste = find.textContaining('Kündigungsfristen in den nächsten');

    /// Die Zeile [text] steht ganz oben, trägt [status] und führt ins Vermögen.
    Future<void> zeileGanzOben(WidgetTester tester, String text, String status) async {
      final zeile = find.text(text);
      expect(zeile, findsOneWidget);
      expect(tester.getTopLeft(zeile).dy, lessThan(tester.getTopLeft(bisherErste).dy));
      // Erste Zeile unter „Zu erledigen“, noch vor allem Roten.
      expect(
        tester.getTopLeft(find.text('Zu erledigen')).dy,
        lessThan(tester.getTopLeft(zeile).dy),
      );
      expect(hinweisChips(tester).first, status);
      final chip = find.descendant(
        of: find.ancestor(of: zeile, matching: find.byType(InkWell)).first,
        matching: find.byType(StatusChip),
      );
      final c = tester.widget<StatusChip>(chip);
      expect((c.typ, c.text), (StatusTyp.warnung, status));
      await tippeAuf(tester, zeile);
      expect(find.text('Neue Position'), findsOneWidget);
    }

    testWidgets('am 31.12. ohne Stand: „festhalten“ ganz oben', (tester) async {
      await starteApp(tester, uhr: () => _zeitAm31, vorbereiten: ladeMappe);
      expect(find.text(pruefen), findsNothing);
      await zeileGanzOben(tester, festhalten, 'offen');
      expect(find.text(_bandFesthalten), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('nach dem Festhalten von selbst: „prüfen“ ganz oben', (tester) async {
      await starteApp(tester, uhr: () => _zeitAm02, vorbereiten: (db) async {
        await ladeMappe(db);
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
      });
      expect(find.text(festhalten), findsNothing);
      await zeileGanzOben(tester, pruefen, 'prüfen');
      expect(find.text(_bandPruefen), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('vor dem 31.12. keine Zeile zum Jahresende', (tester) async {
      await starteApp(tester, vorbereiten: ladeMappe);
      expect(bisherErste, findsOneWidget);
      expect(find.textContaining('Jahresende:'), findsNothing);
      await beendeApp(tester);
    });
  });
}
