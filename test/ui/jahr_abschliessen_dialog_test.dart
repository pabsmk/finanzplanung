// Dialoge des Jahresabschlusses: „Jahr abschließen“, „Jahr bearbeiten“, „Aus
// dem Ist neu berechnen“ und die Rücknahme.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/ui/haushaltsbuch/haushaltsbuch_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_anbieter.dart';
import 'package:finanzplanung/ui/jahresabschluss/jahresabschluss_dialoge.dart';
import 'package:finanzplanung/ui/vermoegen/vermoegen_anbieter.dart';
import 'package:finanzplanung/ui/widgets/hinweisband.dart';
import 'package:finanzplanung/ui/widgets/kennzahlen.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'stand_daten.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);
Finder _chip(String text) => find.widgetWithText(AuswahlChip, text);
Finder _imDialog(Finder finder) =>
    find.descendant(of: find.byType(JahrAbschliessenDialog), matching: finder);

String _text(WidgetTester tester, String bezeichnung) =>
    tester.widget<TextFormField>(_feld(bezeichnung).first).controller!.text;

bool _gesperrt(WidgetTester tester, String bezeichnung) =>
    !tester.widget<TextFormField>(_feld(bezeichnung).first).enabled;

Future<void> _tippe(WidgetTester tester, Finder ziel) async {
  await tester.ensureVisible(ziel);
  await tester.pumpAndSettle();
  await tester.tap(ziel);
  await tester.pumpAndSettle();
}

Future<void> _eintragen(WidgetTester tester, String bezeichnung, String text) async {
  await tester.ensureVisible(_feld(bezeichnung).first);
  await tester.enterText(_feld(bezeichnung).first, text);
  await tester.pumpAndSettle();
}

/// Wählt im Auswahlfeld, das [bisher] zeigt, den Eintrag [neu].
Future<void> _waehle(WidgetTester tester, String bisher, String neu) async {
  await _tippe(tester, find.text(bisher).first);
  await _tippe(tester, find.text(neu).last);
}

/// Öffnet den Abschlussdialog über den Knopf des Bildschirms.
Future<void> _oeffneAbschluss(WidgetTester tester) async {
  await _tippe(tester, find.text('Jahresabschluss'));
  await _tippe(tester, find.widgetWithText(FilledButton, 'Jahr abschließen'));
  expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
}

Finder get _abschliessen => find.descendant(
      of: find.byType(Dialog),
      matching: find.widgetWithText(FilledButton, 'Jahr abschließen'),
    );

Future<JahrZeile?> _zeile(WidgetTester tester, AppDatenbank db, int jahr) async =>
    tester.runAsync<JahrZeile?>(
      () => (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingleOrNull(),
    );

Future<String> _einstellung(WidgetTester tester, AppDatenbank db, Einstellung e) async =>
    (await tester.runAsync(() => db.einstellung(e)))!;

/// Eine Seite mit einem `Consumer`, der [bauen] aufruft – so öffnen die Tests
/// die Dialoge direkt, wie es das Jahresblatt tut.
Future<void> _testseite(
  WidgetTester tester,
  Widget Function(BuildContext context, WidgetRef ref) bauen,
) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  navigator.push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(body: Consumer(builder: (context, ref, _) => bauen(context, ref))),
  ));
  await tester.pumpAndSettle();
}

/// Ein Knopf der Testseite, der [dialog] öffnet.
Widget _oeffner(BuildContext context, Widget dialog) => Center(
      child: TextButton(
        onPressed: () => showDialog<void>(context: context, builder: (_) => dialog),
        child: const Text('Öffnen'),
      ),
    );

Future<void> _buchung(AppDatenbank db, DateTime datum, String typ, double betrag) =>
    db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: datum,
          beschreibung: typ,
          kategorie: typ == 'Einnahme' ? 'Gehalt' : 'Lebensmittel',
          typ: typ,
          betrag: betrag,
        ));

/// Buchungen Januar bis September, Oktober bis Dezember nur Kreditraten.
Future<void> _neunMonateBuchungen(AppDatenbank db, {int jahr = 2026}) async {
  for (var m = 1; m <= 9; m++) {
    await _buchung(db, DateTime.utc(jahr, m, 5), 'Einnahme', 4100);
    await _buchung(db, DateTime.utc(jahr, m, 6), 'Ausgabe', 3200);
  }
  for (var m = 10; m <= 12; m++) {
    await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: DateTime.utc(jahr, m, 1),
          zahlungsart: 'Kreditrate',
          zuordnung: 'Auto',
          betrag: 800,
        ));
  }
}

Future<void> _standZumJahresende(AppDatenbank db) => VermoegenRepository(db).speichereStand(
      monat: DateTime.utc(2026, 12, 31),
      vermoegen: 71900,
      schulden: 11320.15,
      liquide: 18900,
      kontostand: 2480.30,
      sparziele: 6550,
    );

Future<void> _nurPlanjahr(AppDatenbank db) => db.setzeEinstellung(Einstellung.planjahr, '2026');

DateTime _uhr14022027() => DateTime(2027, 2, 14, 10);

/// Ein Repository, dessen Neuberechnung und Rücknahme an der Datenbank scheitern.
class _ScheiterndesRepository extends JahresabschlussRepository {
  _ScheiterndesRepository(super.db);

  @override
  Future<void> ausIstNeuBerechnen(int jahr, {required Istjahr ist, VermoegensstandZeile? stand}) =>
      Future.error(Exception('Datei gesperrt'));

  @override
  Future<Abschlussvorher> abschlussZuruecknehmen() => Future.error(Exception('Datei gesperrt'));
}

final _scheitert = jahresabschlussRepositoryProvider
    .overrideWith((ref) => _ScheiterndesRepository(ref.watch(datenbankProvider)));

void main() {
  group('Jahr abschließen', () {
    testWidgets('mit geprüftem Stand: seine Werte, „Laut Auszug“ und ein folgender Anfangssaldo',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await _standZumJahresende(db);
        },
      );
      final saldoVorher = await _einstellung(tester, db, Einstellung.anfangssaldo);
      await _oeffneAbschluss(tester);

      expect(_imDialog(find.byType(Hinweisband)), findsNothing);
      expect(find.text('Aus dem festgehaltenen Stand zum 31.12.2026.'), findsOneWidget);
      final zeilen = {
        for (final z in tester.widgetList<Kennzahlzeile>(_imDialog(find.byType(Kennzahlzeile))))
          z.bezeichnung: z.wert,
      };
      expect(zeilen['Gesamtvermögen'], euro(71900));
      expect(zeilen['Davon liquide'], euro(18900));
      expect(zeilen['Schulden'], euro(11320.15));
      expect(zeilen['Sparziele angespart'], euro(6550));
      final plan = zahlAusText(zeilen['Laut Plan']!)!;

      expect(_text(tester, 'Laut Auszug'), '2.480,30');
      expect(find.text('Aus dem Stand zum 31.12. – Summe deiner Girokonten'), findsOneWidget);
      expect(
        tester.widget<TextFormField>(_feld('Abweichung')).initialValue,
        euroMitVorzeichen(2480.30 - plan),
      );
      expect(_text(tester, 'Anfangssaldo Girokonto 2027'), '2.480,30');
      expect(find.text('Vorbelegt mit dem Kontostand laut Auszug'), findsOneWidget);

      // Der Anfangssaldo folgt dem Auszug, bis er selbst geändert wird.
      await _eintragen(tester, 'Laut Auszug', '2.500');
      expect(_text(tester, 'Anfangssaldo Girokonto 2027'), '2.500,00');
      expect(
        tester.widget<TextFormField>(_feld('Abweichung')).initialValue,
        euroMitVorzeichen(2500 - plan),
      );
      await _eintragen(tester, 'Anfangssaldo Girokonto 2027', '3.000');
      await _eintragen(tester, 'Laut Auszug', '2.600');
      expect(_text(tester, 'Anfangssaldo Girokonto 2027'), '3.000');

      await _tippe(tester, _abschliessen);
      expect(find.byType(JahrAbschliessenDialog), findsNothing);

      final z = (await _zeile(tester, db, 2026))!;
      expect((z.kontostandIst, z.gesamtvermoegen, z.schulden), (2600.0, 71900.0, 11320.15));
      expect((z.liquide, z.sparzieleAngespart), (18900.0, 6550.0));
      expect(z.standZum, DateTime.utc(2026, 12, 31));
      expect(datumText(z.abgeschlossenAm!), '14.02.2027');
      expect((z.quelle, z.istMaske, z.werteVonHand), ('plan', 0, false));
      expect((z.istEinnahmen, z.istAusgaben, z.istMonate), (null, null, 0));
      expect((z.steuerVorlaeufig, z.nebenkostenVorlaeufig), (true, false));
      expect(z.kontostandPlan, closeTo(plan, 0.005));
      // Der Anfangssaldo des abgeschlossenen Jahres ist der bisher eingetragene.
      expect(z.anfangssaldo, double.tryParse(saldoVorher));
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), '3000.0');
      expect(await _einstellung(tester, db, Einstellung.abschlussVorher), isNot(''));
      await beendeApp(tester);
    });

    testWidgets('automatischer Stand: „Stand prüfen“ und danach seine neuen Werte',
        (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2027, 1, 5, 10),
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          await VermoegenRepository(db).halteJahresendstandFest(
            jahr: 2026,
            vermoegen: 71640,
            schulden: 11320.15,
            liquide: 18640,
            kontostand: 2395.10,
            sparziele: 6550,
            am: DateTime.utc(2027, 1, 2),
          );
        },
      );
      await _oeffneAbschluss(tester);

      expect(
        find.text('Den Stand zum 31.12.2026 hat die App am 02.01.2027 selbst festgehalten. '
            'Prüfe ihn gegen deine Auszüge, bevor du abschließt.'),
        findsOneWidget,
      );
      expect(find.text('Von der App am 02.01.2027 festgehalten – noch nicht geprüft.'),
          findsOneWidget);
      expect(_text(tester, 'Laut Auszug'), '2.395,10');

      await _tippe(tester, find.widgetWithText(TextButton, 'Stand prüfen'));
      expect(find.text('Stand bearbeiten'), findsOneWidget);
      await _eintragen(tester, 'Kontostand Girokonto', '2.500');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));

      expect(find.text('Stand bearbeiten'), findsNothing);
      expect(find.textContaining('selbst festgehalten. Prüfe ihn'), findsNothing);
      expect(find.text('Aus dem festgehaltenen Stand zum 31.12.2026.'), findsOneWidget);
      expect(_text(tester, 'Laut Auszug'), '2.500,00');
      expect(_text(tester, 'Anfangssaldo Girokonto 2027'), '2.500,00');
      await beendeApp(tester);
    });

    testWidgets('kein Stand: die Warnung öffnet „Stand festhalten“ zum 31.12.', (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await legeStandDatenAn(db);
          // Den Stand der App hat jemand gelöscht.
          await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2026');
        },
      );
      await _oeffneAbschluss(tester);

      expect(
        find.text('Für den 31.12.2026 ist kein Stand festgehalten – Vermögen, liquide Mittel '
            'und Sparziele wären die von heute.'),
        findsOneWidget,
      );
      expect(
        find.text('Kein Stand zum 31.12. – Vermögen, liquide Mittel und Sparziele von heute '
            '(14.02.2027), Schulden zum 31.12.2026 gerechnet.'),
        findsOneWidget,
      );
      expect(_text(tester, 'Laut Auszug'), '');
      expect(find.text('Trag den Kontostand laut Auszug vom 31.12. ein'), findsOneWidget);
      expect(tester.widget<TextFormField>(_feld('Abweichung')).initialValue, '–');
      expect(find.text('Vorbelegt mit dem Kontostand laut Plan'), findsOneWidget);

      await _tippe(tester, find.widgetWithText(TextButton, 'Stand zum 31.12. festhalten'));
      expect(find.text('Stand festhalten'), findsOneWidget);
      expect(_text(tester, 'Monatsende'), '31.12.2026');
      await _tippe(tester, find.text('Abbrechen').last);
      expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('leere Datenbank: nur „Plan“, kein Band, keine Nebenkosten, Fehler und Esc',
        (tester) async {
      final db = await starteApp(tester, uhr: _uhr14022027, vorbereiten: _nurPlanjahr);
      await _oeffneAbschluss(tester);

      expect(_imDialog(find.byType(Hinweisband)), findsNothing);
      expect(_chip('Plan'), findsOneWidget);
      expect(_chip('Ist'), findsNothing);
      expect(_chip('Ist + Plan'), findsNothing);
      expect(find.text('12 Monate ohne Ist-Daten'), findsOneWidget);
      expect(
        find.text('Einnahmen und Ausgaben laut Plan, Abrechnungen eingerechnet. Vorgeschlagen: '
            'Plan – noch kein Monat hat Ist-Daten.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Januar 2026: keine Ist-Daten'), findsOneWidget);
      expect(find.text('Keine Nebenkostenabrechnung erfasst'), findsOneWidget);
      expect(_gesperrt(tester, 'Nebenkosten: Guthaben (+)'), isTrue);
      expect(find.text('keine Abrechnung'), findsOneWidget);

      // „laut Bescheid“ verlangt einen Betrag.
      await _waehle(tester, 'vorläufig', 'laut Bescheid');
      await _tippe(tester, _abschliessen);
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      // „keine Erklärung“ leert und sperrt das Feld.
      await _eintragen(tester, 'Steuer: Erstattung (+)', '12');
      await _waehle(tester, 'laut Bescheid', 'keine Erklärung');
      expect((_text(tester, 'Steuer: Erstattung (+)'), _gesperrt(tester, 'Steuer: Erstattung (+)')),
          ('', true));

      // Enter schließt nicht ab, Esc schließt ohne Änderung.
      await tester.enterText(_feld('Notiz'), 'Test');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(JahrAbschliessenDialog), findsNothing);
      expect(await _zeile(tester, db, 2026), isNull);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2026');
      await beendeApp(tester);
    });

    for (final auchZurueck in [true, false]) {
      testWidgets(
          'scheitert der Wechsel des Planjahrs, sagt die Fehlerzeile, was geändert ist'
          '${auchZurueck ? '' : ' – auch das Zurückstellen scheitert'}', (tester) async {
        final db = await starteApp(
          tester,
          uhr: _uhr14022027,
          vorbereiten: _nurPlanjahr,
          ueberschreiben: [
            jahresabschlussRepositoryProvider.overrideWith((ref) {
              final db = ref.watch(datenbankProvider);
              // Nach der Archivkopie sperrt die Datenbank das Planjahr – und
              // auf Wunsch auch das Zurückstellen der Zeile.
              return JahresabschlussRepository(db, archivkopie: (_) async {
                await db.customStatement('CREATE TRIGGER IF NOT EXISTS sperre BEFORE UPDATE ON '
                    "einstellungen WHEN NEW.schluessel = 'planjahr' "
                    "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
                if (!auchZurueck) {
                  await db.customStatement('CREATE TRIGGER IF NOT EXISTS halt BEFORE DELETE ON '
                      "jahre BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
                }
                return null;
              });
            }),
          ],
        );
        await _oeffneAbschluss(tester);
        await _tippe(tester, _abschliessen);

        expect(find.byType(JahrAbschliessenDialog), findsOneWidget);
        expect(find.textContaining('Die Archivkopie konnte nicht angelegt werden'), findsNothing);
        expect(
          find.textContaining('es wurde nichts geändert'),
          auchZurueck ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining(auchZurueck
              ? 'Der Jahreswechsel konnte nicht gespeichert werden – es wurde nichts geändert. ('
              : 'Der Abschluss ist nur zum Teil gespeichert: Die Zeile 2026 steht schon in der '
                  'Mehrjahresübersicht, das Planjahr ist noch 2026. Schließ das Jahr noch einmal '
                  'ab. ('),
          findsOneWidget,
        );
        expect(await _zeile(tester, db, 2026), auchZurueck ? isNull : isNotNull);
        expect(await _einstellung(tester, db, Einstellung.planjahr), '2026');
        await beendeApp(tester);
      });
    }

    testWidgets('Gleichstand mit dem Plan zeigt die Abweichung ohne Vorzeichen', (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          // Kleine Beträge, deren Summe als Gleitkommazahl nicht genau 2,50 ist.
          await db.setzeEinstellung(Einstellung.anfangssaldo, '0.1');
          await db.into(db.einnahmen).insert(EinnahmenCompanion.insert(
                bezeichnung: 'Zinsen',
                kategorie: 'Zinsen',
                betrag: 0.2,
                intervall: 'monatlich',
              ));
        },
      );
      await _oeffneAbschluss(tester);
      final plan = tester
          .widgetList<Kennzahlzeile>(_imDialog(find.byType(Kennzahlzeile)))
          .singleWhere((z) => z.bezeichnung == 'Laut Plan')
          .wert;
      expect(plan, euro(2.5));
      await _eintragen(tester, 'Laut Auszug', '2,50');
      expect(tester.widget<TextFormField>(_feld('Abweichung')).initialValue, euro(0));
      await beendeApp(tester);
    });

    testWidgets('ein einziger Monat mit Ist-Daten steht in der Einzahl', (tester) async {
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _buchung(db, DateTime.utc(2026, 1, 5), 'Einnahme', 4100);
        },
      );
      await _oeffneAbschluss(tester);
      expect(find.textContaining('Plan – erst 1 von 12 Monaten hat Ist-Daten.'), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('Quellen, Monatsleiste, Warnung „nur Zahlungen“ und von Hand geänderte Werte',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db);
        },
      );
      await _oeffneAbschluss(tester);

      expect(
        find.text('3 Monate haben nur Zahlungen und keine Buchungen – „Ist + Plan“ nimmt für '
            'sie den Plan.'),
        findsOneWidget,
      );
      expect(find.text('9 Monate mit Buchungen · 3 nur mit Zahlungen'), findsOneWidget);
      expect(find.byTooltip('September 2026: Buchungen'), findsOneWidget);
      expect(find.byTooltip('Oktober 2026: nur Zahlungen'), findsOneWidget);
      // Alle zwölf Monate haben Ist-Daten: vorgeschlagen ist das Ist.
      expect(find.textContaining('Vorgeschlagen: Ist – alle zwölf Monate'), findsOneWidget);
      expect((_text(tester, 'Einnahmen'), _text(tester, 'Ausgaben')), ('36.900,00', '31.200,00'));
      expect(tester.widget<Monatsleiste>(find.byType(Monatsleiste)).istMaske, isNull);

      await _tippe(tester, _chip('Ist + Plan'));
      // Der Plan ist leer: Oktober bis Dezember zählen mit 0 €.
      expect((_text(tester, 'Einnahmen'), _text(tester, 'Ausgaben')), ('36.900,00', '28.800,00'));
      expect(tester.widget<Monatsleiste>(find.byType(Monatsleiste)).istMaske, 511);

      await _eintragen(tester, 'Einnahmen', '37.000');
      expect(
        find.text('Saldo: ${euro(37000 - 28800)} · von Hand geändert (laut Ist + Plan: '
            '${euro(36900)} / ${euro(28800)})'),
        findsOneWidget,
      );
      // Ein Wechsel der Quelle setzt beide Felder neu.
      await _tippe(tester, _chip('Plan'));
      expect((_text(tester, 'Einnahmen'), _text(tester, 'Ausgaben')), ('0,00', '0,00'));
      expect(find.text('Saldo: ${euro(0)}'), findsOneWidget);

      await _tippe(tester, _chip('Ist + Plan'));
      await _eintragen(tester, 'Ausgaben', '29.000');
      await _tippe(tester, _abschliessen);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.einnahmen, z.ausgaben), (36900.0, 29000.0));
      expect((z.quelle, z.istMaske, z.werteVonHand, z.istMonate), ('ist_plus_plan', 511, true, 12));
      expect((z.istEinnahmen, z.istAusgaben), (36900.0, 31200.0));
      await beendeApp(tester);
    });

    testWidgets('Nebenkosten des Jahres: Betrag und „laut Abrechnung“; „keine Abrechnung“',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          final nk = NebenkostenRepository(db);
          await nk.speichereEckdaten(NebenkosteneckdatenCompanion(
            von: Value(DateTime.utc(2026)),
            bis: Value(DateTime.utc(2026, 12, 31)),
            vorauszahlungMonat: const Value(50),
          ));
          await nk.speicherePosition(NebenkostenpositionenCompanion.insert(
            kostenart: 'Grundsteuer',
            schluessel: 'Direkt / Verbrauch',
            kostenHaus: const Value(480),
          ));
        },
      );
      await _oeffneAbschluss(tester);

      expect(find.text('Abrechnung 01.01.2026–31.12.2026 aus „Nebenkosten“'), findsOneWidget);
      expect(find.text('laut Abrechnung'), findsOneWidget);
      final betrag = _text(tester, 'Nebenkosten: Guthaben (+)');
      expect(betrag, isNotEmpty);

      await _waehle(tester, 'laut Abrechnung', 'keine Abrechnung');
      expect(_text(tester, 'Nebenkosten: Guthaben (+)'), '');
      expect(_gesperrt(tester, 'Nebenkosten: Guthaben (+)'), isTrue);
      await _waehle(tester, 'keine Abrechnung', 'laut Abrechnung');
      await _tippe(tester, _abschliessen);
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      await _eintragen(tester, 'Nebenkosten: Guthaben (+)', betrag);
      await _tippe(tester, _abschliessen);

      final z = (await _zeile(tester, db, 2026))!;
      expect((z.nebenkostenErgebnis, z.nebenkostenVorlaeufig), (zahlAusText(betrag), false));
      expect((z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig), (null, null, true));
      await beendeApp(tester);
    });

    testWidgets('scheitert eine Quelle nach dem ersten Laden, steht der Fehler da',
        (tester) async {
      final fehler = StreamController<List<VermoegensstandZeile>>.broadcast();
      addTearDown(fehler.close);
      await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: _nurPlanjahr,
        ueberschreiben: [
          vermoegensstaendeProvider.overrideWith((ref) async* {
            yield const <VermoegensstandZeile>[];
            yield* fehler.stream;
          }),
        ],
      );
      await _oeffneAbschluss(tester);
      expect(find.text('Einnahmen und Ausgaben'), findsOneWidget);

      fehler.addError(StateError('kaputt'));
      await tester.pumpAndSettle();
      expect(
        find.text('Die Werte für den Abschluss konnten nicht geladen werden: Bad state: kaputt'),
        findsOneWidget,
      );
      expect(find.text('Einnahmen und Ausgaben'), findsNothing);
      expect(tester.widget<FilledButton>(_abschliessen).onPressed, isNull);
      await beendeApp(tester);
    });

    testWidgets('vor dem Jahresende und im schmalen Fenster', (tester) async {
      await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 20, 10),
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db);
        },
      );
      tester.view.physicalSize = const Size(1000, 921);
      await tester.pumpAndSettle();
      await _oeffneAbschluss(tester);

      expect(
        find.text('Das Jahr 2026 ist noch nicht zu Ende. Schließt du jetzt ab, gehen Vermögen '
            'und Schulden von heute ins Archiv, und die App hält den Stand zum 31.12. nicht '
            'mehr von selbst fest.'),
        findsOneWidget,
      );
      expect(find.text('Noch kein Stand zum 31.12. – Werte und Schulden von heute (20.12.2026).'),
          findsOneWidget);
      final flaeche = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(SingleChildScrollView),
      );
      expect(tester.getSize(flaeche.first).width, 608);
      // Ein Überlauf ließe den Test scheitern – auch ganz unten im Dialog.
      await tester.ensureVisible(find.text('Neues Jahr 2027'));
      await tester.pumpAndSettle();
      await beendeApp(tester);
    });
  });

  group('Jahr bearbeiten', () {
    JahreCompanion nachgetragen(int jahr) => JahreCompanion.insert(
          jahr: Value(jahr),
          einnahmen: 61250,
          ausgaben: 54980,
          gesamtvermoegen: 50000,
          schulden: 12000,
          planEinnahmen: const Value(60000),
          quelle: const Value('plan'),
          istMaske: const Value(0),
          steuerSchaetzung: const Value(500),
          steuerVorlaeufig: const Value(true),
          standZum: Value(DateTime.utc(jahr, 12, 31)),
        );

    testWidgets('eine nachgetragene Zeile zieht mit allen Spalten in ein anderes Jahr um',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.jahre).insert(nachgetragen(2024));
        },
      );
      final bisher = (await _zeile(tester, db, 2024))!;
      await _testseite(tester, (context, ref) => _oeffner(context, JahrDialog(bisher: bisher)));
      await _tippe(tester, find.text('Öffnen'));

      expect(_gesperrt(tester, 'Jahr'), isFalse);
      expect(find.text('Ein abgeschlossenes Jahr behält seine Jahreszahl'), findsNothing);
      expect(find.text('Nachzahlung mit Minus · vorläufig – den Bescheid trägst du im '
          'Jahresblatt ein'), findsOneWidget);
      expect(find.text('Girokonto'), findsNWidgets(2));
      await _eintragen(tester, 'Jahr', '2023');
      await _eintragen(tester, 'Kontostand 31.12. laut Auszug', '-12,50');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));

      expect(await _zeile(tester, db, 2024), isNull);
      final z = (await _zeile(tester, db, 2023))!;
      expect((z.planEinnahmen, z.quelle, z.istMaske), (60000.0, 'plan', 0));
      expect((z.steuerSchaetzung, z.steuerVorlaeufig), (500.0, true));
      expect(z.standZum, DateTime.utc(2024, 12, 31));
      expect((z.kontostandIst, z.anfangssaldo, z.werteVonHand), (-12.5, null, null));
      await beendeApp(tester);
    });

    testWidgets('eine abgeschlossene Zeile behält ihr Jahr; geänderte Summen sind von Hand',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.jahre).insert(nachgetragen(2025).copyWith(
                abgeschlossenAm: Value(DateTime.utc(2026, 1, 10)),
                kontostandIst: const Value(2480.30),
                anfangssaldo: const Value(2100),
                nebenkostenVorlaeufig: const Value(true),
              ));
        },
      );
      final bisher = (await _zeile(tester, db, 2025))!;
      await _testseite(tester, (context, ref) => _oeffner(context, JahrDialog(bisher: bisher)));
      await _tippe(tester, find.text('Öffnen'));

      expect(_gesperrt(tester, 'Jahr'), isTrue);
      expect(find.text('Ein abgeschlossenes Jahr behält seine Jahreszahl'), findsOneWidget);
      expect(_text(tester, 'Kontostand 31.12. laut Auszug'), '2.480,30');
      expect(_text(tester, 'Anfangssaldo 01.01.'), '2.100,00');
      expect(find.text('Nachzahlung mit Minus · vorläufig – die Abrechnung trägst du im '
          'Jahresblatt ein'), findsOneWidget);

      await _eintragen(tester, 'Einnahmen', '61.300');
      await _tippe(tester, find.widgetWithText(FilledButton, 'Speichern'));
      final z = (await _zeile(tester, db, 2025))!;
      expect((z.einnahmen, z.werteVonHand), (61300.0, true));
      // Schätzung und Kennzeichen schreibt nur das Jahresblatt.
      expect(
        (z.steuerSchaetzung, z.steuerVorlaeufig, z.nebenkostenVorlaeufig),
        (500.0, true, true),
      );
      expect(z.abgeschlossenAm, DateTime.utc(2026, 1, 10));
      await beendeApp(tester);
    });
  });

  group('Aus dem Ist neu berechnen', () {
    testWidgets('abgeschlossene Zeile: Vergleich, Stand übernehmen und Übernehmen',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db);
          await _standZumJahresende(db);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2026),
                einnahmen: 58200,
                ausgaben: 51900,
                gesamtvermoegen: 71480,
                schulden: 11402.30,
                quelle: const Value('plan'),
                istMonate: const Value(11),
                notiz: const Value('bleibt'),
                abgeschlossenAm: Value(DateTime.utc(2026, 12, 20)),
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2026))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));

      expect(find.text('2026 aus dem Ist neu berechnen'), findsOneWidget);
      expect(find.text('9 Monate mit Buchungen · 3 nur mit Zahlungen'), findsOneWidget);
      expect(find.byType(Hinweisband), findsNothing);
      for (final text in [
        euro(58200), euro(36900), euro(51900), euro(31200), 'Plan', 'Ist', '11', '12',
        euro(71480), euro(71900), euro(11402.30), euro(11320.15),
      ]) {
        expect(find.descendant(of: find.byType(Table), matching: find.text(text)), findsOneWidget,
            reason: text);
      }
      final haken = find.byType(CheckboxListTile);
      expect(tester.widget<CheckboxListTile>(haken).value, isTrue);
      expect(find.text('Vermögen und Schulden aus dem Stand zum 31.12.2026 übernehmen'),
          findsOneWidget);

      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
      expect(find.byType(JahrNeuBerechnenDialog), findsNothing);
      final z = (await _zeile(tester, db, 2026))!;
      expect((z.einnahmen, z.ausgaben, z.istMonate), (36900.0, 31200.0, 12));
      expect((z.quelle, z.istMaske, z.werteVonHand), ('ist', 4095, false));
      expect((z.gesamtvermoegen, z.schulden, z.kontostandIst), (71900.0, 11320.15, 2480.30));
      expect((z.standZum, z.notiz), (DateTime.utc(2026, 12, 31), 'bleibt'));
      await beendeApp(tester);
    });

    testWidgets('nachgetragene Zeile: Haken aus, Warnung bei wenigen Monaten', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          for (var m = 4; m <= 12; m++) {
            await _buchung(db, DateTime.utc(2025, m, 5), 'Einnahme', 1000);
          }
          await VermoegenRepository(db).speichereStand(
            monat: DateTime.utc(2025, 12, 31),
            vermoegen: 60000,
            schulden: 1000,
          );
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));

      expect(find.text('Nur 9 von 12 Monaten haben Ist-Daten – die übrigen zählen mit 0 €.'),
          findsOneWidget);
      expect(find.text('9 Monate mit Buchungen · 3 ohne Ist-Daten'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);
      // Ohne Haken keine Zeilen für Vermögen und Schulden.
      expect(find.descendant(of: find.byType(Table), matching: find.text('Gesamtvermögen')),
          findsNothing);
      await _tippe(tester, find.byType(CheckboxListTile));
      expect(find.descendant(of: find.byType(Table), matching: find.text(euro(60000))),
          findsOneWidget);
      await _tippe(tester, find.byType(CheckboxListTile));

      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
      final z = (await _zeile(tester, db, 2025))!;
      expect((z.einnahmen, z.ausgaben, z.istMonate, z.gesamtvermoegen), (9000.0, 0.0, 9, 50000.0));
      await beendeApp(tester);
    });

    testWidgets('ein einziger Monat mit Ist-Daten steht in der Einzahl', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _buchung(db, DateTime.utc(2025, 3, 5), 'Einnahme', 1000);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
      expect(find.text('Nur 1 von 12 Monaten hat Ist-Daten – die übrigen zählen mit 0 €.'),
          findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('während die Buchungen neu laden, ist „Übernehmen“ gesperrt', (tester) async {
      var buchungen = Stream<List<BuchungZeile>>.value(const []);
      final neuGeladen = StreamController<List<BuchungZeile>>.broadcast();
      addTearDown(neuGeladen.close);
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        ueberschreiben: [buchungenProvider.overrideWith((ref) => buchungen)],
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
                datum: DateTime.utc(2025, 3, 1),
                zahlungsart: 'Kreditrate',
                zuordnung: 'Auto',
                betrag: 800,
              ));
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 1,
                ausgaben: 2,
                gesamtvermoegen: 3,
                schulden: 4,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
      VoidCallback? knopf() =>
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen')).onPressed;
      expect(knopf(), isNotNull);

      buchungen = neuGeladen.stream;
      ProviderScope.containerOf(tester.element(find.byType(JahrNeuBerechnenDialog)))
          .invalidate(buchungenProvider);
      await tester.pump();
      expect(knopf(), isNull);

      neuGeladen.add(const []);
      await tester.pumpAndSettle();
      expect(knopf(), isNotNull);
      await beendeApp(tester);
    });

    testWidgets('ist die Zeile inzwischen gelöscht, schließt „Übernehmen“ mit einer Meldung',
        (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db, jahr: 2025);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
      await tester.runAsync(() => (db.delete(db.jahre)..where((j) => j.jahr.equals(2025))).go());
      await tester.pumpAndSettle();

      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));
      expect(find.byType(JahrNeuBerechnenDialog), findsNothing);
      expect(find.text('Das Jahr 2025 steht nicht mehr in der Mehrjahresübersicht.'),
          findsOneWidget);
      expect(await _zeile(tester, db, 2025), isNull);
      await beendeApp(tester);
    });

    testWidgets('scheitert das Speichern, bleibt der Dialog offen und sagt es', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        ueberschreiben: [_scheitert],
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await _neunMonateBuchungen(db, jahr: 2025);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2025),
                einnahmen: 61250,
                ausgaben: 54980,
                gesamtvermoegen: 50000,
                schulden: 2000,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2025))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));
      await _tippe(tester, find.widgetWithText(FilledButton, 'Übernehmen'));

      expect(tester.takeException(), isNull);
      expect(find.byType(JahrNeuBerechnenDialog), findsOneWidget);
      expect(
        find.text('Das Jahr konnte nicht neu berechnet werden – es wurde nichts geändert. '
            '(Exception: Datei gesperrt)'),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen')).onPressed,
        isNotNull,
      );
      expect((await _zeile(tester, db, 2025))!.einnahmen, 61250);
      await beendeApp(tester);
    });

    testWidgets('ohne Buchungen und Zahlungen lässt sich nichts übernehmen', (tester) async {
      final db = await starteApp(
        tester,
        uhr: _uhr14022027,
        vorbereiten: (db) async {
          await _nurPlanjahr(db);
          await db.into(db.jahre).insert(JahreCompanion.insert(
                jahr: const Value(2024),
                einnahmen: 1,
                ausgaben: 2,
                gesamtvermoegen: 3,
                schulden: 4,
              ));
        },
      );
      final zeile = (await _zeile(tester, db, 2024))!;
      await _testseite(
        tester,
        (context, ref) => _oeffner(context, JahrNeuBerechnenDialog(zeile: zeile)),
      );
      await _tippe(tester, find.text('Öffnen'));

      expect(find.text('Für 2024 gibt es keine Buchungen und keine Zahlungen.'), findsOneWidget);
      expect(find.text('12 Monate ohne Ist-Daten'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Übernehmen')).onPressed,
        isNull,
      );
      await beendeApp(tester);
    });
  });

  group('Abschluss zurücknehmen', () {
    testWidgets('ohne Abschluss: „lässt sich nicht mehr zurücknehmen“', (tester) async {
      await starteApp(tester, uhr: _uhr14022027, vorbereiten: _nurPlanjahr);
      await _testseite(tester, (context, ref) {
        ref.watch(zuruecknehmbaresJahrProvider);
        return Center(
          child: TextButton(
            onPressed: () => abschlussZuruecknehmen(context, ref),
            child: const Text('Zurücknehmen testen'),
          ),
        );
      });
      await _tippe(tester, find.text('Zurücknehmen testen'));
      expect(find.text('Der Abschluss lässt sich nicht mehr zurücknehmen.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await beendeApp(tester);
    });

    testWidgets('scheitert die Rücknahme, sagt eine Meldung es', (tester) async {
      final db = await starteApp(
        tester,
        uhr: () => DateTime(2026, 12, 20, 10),
        ueberschreiben: [_scheitert],
        vorbereiten: legeStandDatenAn,
      );
      await _oeffneAbschluss(tester);
      await _tippe(tester, _abschliessen);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');
      // Die Meldung zum Abschluss läuft ab.
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();

      bool? zurueckgenommen;
      await _testseite(tester, (context, ref) {
        ref.watch(zuruecknehmbaresJahrProvider);
        return Center(
          child: TextButton(
            onPressed: () async => zurueckgenommen = await abschlussZuruecknehmen(context, ref),
            child: const Text('Zurücknehmen testen'),
          ),
        );
      });
      await _tippe(tester, find.text('Zurücknehmen testen'));
      await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));

      expect(tester.takeException(), isNull);
      expect(
        find.text('Der Abschluss konnte nicht zurückgenommen werden – es wurde nichts '
            'geändert. (Exception: Datei gesperrt)'),
        findsOneWidget,
      );
      expect(zurueckgenommen, isFalse);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');
      await beendeApp(tester);
    });

    testWidgets('von Ende zu Ende: danach hält der Wächter den Stand zum 31.12. fest',
        (tester) async {
      var jetzt = DateTime(2026, 12, 20, 10);
      final db = await starteApp(
        tester,
        uhr: () => jetzt,
        // `starteApp` stellt das Planjahr auf das Jahr der Uhr; hier steht es
        // ausdrücklich auf 2026.
        vorbereiten: legeStandDatenAn,
      );
      final saldoVorher = await _einstellung(tester, db, Einstellung.anfangssaldo);
      await _oeffneAbschluss(tester);
      await _eintragen(tester, 'Anfangssaldo Girokonto 2027', '13.002,10');
      await _tippe(tester, _abschliessen);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2027');

      // Über Mitternacht in den Januar.
      jetzt = DateTime(2027, 1, 5, 10);
      await tester.pump(const Duration(hours: 15));
      await tester.pumpAndSettle();

      int? jahr;
      await _testseite(tester, (context, ref) {
        jahr = ref.watch(zuruecknehmbaresJahrProvider);
        return Center(
          child: TextButton(
            onPressed: () => abschlussZuruecknehmen(context, ref),
            child: const Text('Zurücknehmen testen'),
          ),
        );
      });
      expect(jahr, 2026);
      await _tippe(tester, find.text('Zurücknehmen testen'));

      expect(find.text('Abschluss 2026 zurücknehmen?'), findsOneWidget);
      final alt = euro(double.tryParse(saldoVorher) ?? 0);
      expect(
        find.text('Das Planjahr wird wieder 2026 und der Anfangssaldo wieder $alt – den '
            'Anfangssaldo ${euro(13002.10)} für 2027 trägst du beim nächsten Abschluss neu ein. '
            'Die Zeile 2026 verschwindet aus der Mehrjahresübersicht, auch mit dem, was du '
            'seither dort eingetragen hast. Die Archivkopie vom 20.12.2026 bleibt liegen. Was du '
            'seit dem Abschluss an Einnahmen, Ausgaben und Verträgen geändert hast, zählt danach '
            'im Plan 2026. Danach hält die App den Stand zum 31.12.2026 mit den Werten von heute '
            'fest – prüfe ihn dann unter „Vermögen & Sparziele“.'),
        findsOneWidget,
      );
      // Enter bestätigt nicht.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Abschluss 2026 zurücknehmen?'), findsOneWidget);
      await _tippe(tester, find.widgetWithText(TextButton, 'Zurücknehmen'));

      expect(find.text('Abschluss 2026 zurückgenommen – das Planjahr ist wieder 2026.'),
          findsOneWidget);
      expect(await _einstellung(tester, db, Einstellung.planjahr), '2026');
      expect(await _einstellung(tester, db, Einstellung.anfangssaldo), saldoVorher);
      expect(await _zeile(tester, db, 2026), isNull);
      expect(jahr, isNull);

      // Der Wächter hält den Stand zum 31.12.2026 jetzt fest – zum Prüfen.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final stand = (await staendeIn(tester, db)).single;
      expect(
        (stand.monat, stand.automatischAm),
        (DateTime.utc(2026, 12, 31), DateTime.utc(2027, 1, 5)),
      );
      expect(await _einstellung(tester, db, Einstellung.jahresendstandJahr), '2026');
      await beendeApp(tester);
    });
  });
}
