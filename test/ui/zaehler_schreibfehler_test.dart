// Scheitert das Schreiben, bleibt jeder Dialog der Zähler mit seinen Eingaben
// offen und nennt den Grund; der zweite Versuch gelingt.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/ui/zaehler/abrechnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/preis_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_dialoge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';
import 'zaehler_daten.dart';

typedef _Fall = ({
  String name,
  Widget Function(WidgetTester tester, bool neu) dialog,
  String tabelle,

  /// Feld und Eingabe, die nach dem Fehler noch dastehen muss.
  Map<String, String> eingaben,
  String knopf,
});

void main() {
  final faelle = <_Fall>[
    (
      name: 'Zähler oder Vorrat',
      dialog: (t, neu) => ZaehlerDialog(bisher: neu ? null : zaehlerMit(t, 'Strom').zeile),
      tabelle: 'zaehler',
      eingaben: {'Zähler oder Vorrat': 'Wärme'},
      knopf: 'Speichern',
    ),
    (
      name: 'Ablesung',
      dialog: (t, neu) => AblesungDialog(
            zaehler: [zaehlerMit(t, 'Strom')],
            bisher: neu ? null : zaehlerMit(t, 'Strom').ablesungen.last.zeile,
          ),
      tabelle: 'zaehlerstaende',
      eingaben: {'Zählerstand': '3005', 'Notiz': 'abends'},
      knopf: 'Speichern',
    ),
    (
      name: 'Preisstand',
      dialog: (t, neu) => PreisstandDialog(
            zaehler: [zaehlerMit(t, 'Strom')],
            bisher: neu ? null : zaehlerMit(t, 'Strom').preisstaende.single,
          ),
      tabelle: 'preisstaende',
      eingaben: {'Abschlag': '95', 'Notiz': 'neu'},
      knopf: 'Speichern',
    ),
    (
      name: 'Gutschrift',
      dialog: (t, neu) => GutschriftDialog(
            zaehler: [zaehlerMit(t, 'Strom').zeile],
            bisher: neu ? null : zaehlerMit(t, 'Strom').gutschriften.single,
          ),
      tabelle: 'zaehlergutschriften',
      eingaben: {'Betrag': '25', 'Bezeichnung': 'Treue'},
      knopf: 'Speichern',
    ),
    (
      name: 'Lieferung',
      dialog: (t, neu) => LieferungDialog(
            vorraete: [zaehlerMit(t, 'Heizöl').zeile],
            bisher: neu ? null : zaehlerMit(t, 'Heizöl').lieferungen.single,
          ),
      tabelle: 'lieferungen',
      eingaben: {'Menge': '700', 'Betrag': '640'},
      knopf: 'Speichern',
    ),
    (
      name: 'Abrechnung',
      dialog: (t, neu) => ZaehlerabrechnungDialog(
            zaehler: [zaehlerMit(t, 'Strom')],
            bisher: neu ? null : zaehlerMit(t, 'Strom').abrechnungen.single.zeile,
          ),
      tabelle: 'zaehlerabrechnungen',
      eingaben: {'Stand am Ende': '3100', 'Kosten laut Abrechnung': '700'},
      knopf: 'Speichern',
    ),
  ];

  Future<void> daten(AppDatenbank db) async {
    await ladeEineWohnung(db);
    final repo = ZaehlerRepository(db);
    await repo.speichereGutschrift(
      zaehlerId: 1,
      datum: tag(2026, 3, 1),
      bezeichnung: 'Bonus',
      betrag: 50,
    );
    await repo.speichereAbrechnung(
      zaehlerId: 1,
      von: tag(2025, 1, 1),
      bis: tag(2025, 12, 31),
      anfangsstand: 0,
      endstand: 1000,
    );
  }

  Future<void> oeffne(WidgetTester tester, Widget dialog) async {
    unawaited(showDialog<Object?>(
      context: tester.element(find.byType(Scaffold).first),
      builder: (_) => dialog,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> stoere(WidgetTester tester, AppDatenbank db, String bei, String tabelle) => inDb(
        tester,
        () => db.customStatement('CREATE TRIGGER stoerung BEFORE $bei ON $tabelle '
            "BEGIN SELECT RAISE(ABORT, 'gestört'); END"),
      );

  Future<void> stoereNichtMehr(WidgetTester tester, AppDatenbank db) =>
      inDb(tester, () => db.customStatement('DROP TRIGGER stoerung'));

  Future<int> anzahl(WidgetTester tester, AppDatenbank db, String tabelle) => inDb(
        tester,
        () async => (await db.customSelect('SELECT count(*) AS n FROM $tabelle').getSingle())
            .read<int>('n'),
      );

  for (final fall in faelle) {
    testWidgets('${fall.name}: Speichern und Löschen', (tester) async {
      final db = await starteZaehler(tester, daten);
      await oeffneModul(tester);
      final vorher = await anzahl(tester, db, fall.tabelle);

      await oeffne(tester, fall.dialog(tester, true));
      for (final MapEntry(:key, :value) in fall.eingaben.entries) {
        await tester.enterText(feld(key).last, value);
      }
      await stoere(tester, db, 'INSERT', fall.tabelle);
      await tippe(tester, find.text(fall.knopf));
      final rueckfrage = find.text('Trotzdem speichern');
      if (rueckfrage.evaluate().isNotEmpty) await tippe(tester, rueckfrage);
      expect(find.textContaining('Das ließ sich nicht speichern. ('), findsOneWidget);
      expect(find.textContaining('gestört'), findsOneWidget);
      for (final MapEntry(:key, :value) in fall.eingaben.entries) {
        expect(find.widgetWithText(TextFormField, value), findsWidgets, reason: key);
      }
      expect(await anzahl(tester, db, fall.tabelle), vorher);

      await stoereNichtMehr(tester, db);
      await tippe(tester, find.text(fall.knopf));
      if (rueckfrage.evaluate().isNotEmpty) await tippe(tester, rueckfrage);
      expect(find.textContaining('Das ließ sich nicht'), findsNothing);
      expect(await anzahl(tester, db, fall.tabelle), vorher + 1);
      // Nach dem Anlegen eines Zählers kommt hier kein Dialog nach: Den öffnet
      // das Modul.
      expect(find.byType(Dialog), findsNothing);
      await inDb(tester, () async {
        await db.customStatement('DELETE FROM ${fall.tabelle} '
            'WHERE id = (SELECT max(id) FROM ${fall.tabelle})');
        db.markTablesUpdated(db.allTables);
      });

      await oeffne(tester, fall.dialog(tester, false));
      await stoere(tester, db, 'DELETE', fall.tabelle);
      await tippe(tester, find.text('Löschen'));
      await tippe(tester, find.text('Löschen').last);
      expect(find.textContaining('Das ließ sich nicht löschen. ('), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      await stoereNichtMehr(tester, db);
      await tippe(tester, find.text('Löschen'));
      await tippe(tester, find.text('Löschen').last);
      expect(find.byType(Dialog), findsNothing);
      expect(await anzahl(tester, db, fall.tabelle), vorher - 1);
      await beendeApp(tester);
    });
  }

  testWidgets('Abschließen und Wieder öffnen', (tester) async {
    final db = await starteZaehler(tester, daten);
    await oeffneModul(tester);
    await oeffne(tester, ZaehlerAbschlussDialog(zaehler: zaehlerMit(tester, 'Strom')));
    await tester.enterText(feld('Stand an diesem Tag'), '3010');
    await stoere(tester, db, 'UPDATE', 'zaehler');
    await tippe(tester, find.widgetWithText(FilledButton, 'Abschließen'));
    expect(find.textContaining('Das ließ sich nicht speichern. ('), findsOneWidget);
    expect(inhalt(tester, 'Stand an diesem Tag'), '3010');
    expect(zaehlerMit(tester, 'Strom').ablesungen.last.zeile.stand, 3000);
    await stoereNichtMehr(tester, db);
    await tippe(tester, find.widgetWithText(FilledButton, 'Abschließen'));
    expect(find.text('„Strom“ ist abgeschlossen.'), findsOneWidget);

    final zu = zaehlerMit(tester, 'Strom (bis 03.12.2026)');
    await oeffne(tester, ZaehlerDialog(bisher: zu.zeile));
    await stoere(tester, db, 'UPDATE', 'zaehler');
    await tippe(tester, find.text('Wieder öffnen'));
    expect(find.textContaining('Das ließ sich nicht speichern. ('), findsOneWidget);
    await stoereNichtMehr(tester, db);
    await tippe(tester, find.text('Wieder öffnen'));
    expect(find.text('„Strom“ läuft wieder.'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await beendeApp(tester);
  });

  testWidgets('ein inzwischen geöffneter Kalender hält den Dialog nicht offen', (tester) async {
    final frei = Completer<void>();
    late AppDatenbank db;
    db = await starteApp(
      tester,
      vorbereiten: daten,
      ueberschreiben: [
        zaehlerRepositoryProvider.overrideWith(
          (ref) => _Wartend(ref.watch(datenbankProvider), frei),
        ),
      ],
    );
    await oeffneModul(tester, 'Ablesungen');
    await tippe(tester, find.widgetWithText(FilledButton, 'Neue Ablesung'));
    await tester.enterText(feld('Zählerstand'), '3005');
    await tippe(tester, find.text('Speichern'));
    await tester.tap(find.byTooltip('Kalender öffnen').first);
    await tester.pumpAndSettle();
    frei.complete();
    await inDb(tester, () async {});
    expect(find.text('Ablesung erfassen'), findsNothing);
    expect(await anzahl(tester, db, 'zaehlerstaende WHERE stand = 3005'), 1);
    await beendeApp(tester);
  });
}

/// Speichert eine Ablesung erst, wenn [frei] fertig ist.
class _Wartend extends ZaehlerRepository {
  _Wartend(super.db, this.frei);

  final Completer<void> frei;

  @override
  Future<void> speichereStand({
    required int zaehlerId,
    required DateTime datum,
    required double stand,
    double? neuerStand,
    String notiz = '',
    Value<String?> ablesart = const Value.absent(),
    int? id,
  }) async {
    await frei.future;
    await super.speichereStand(
      zaehlerId: zaehlerId,
      datum: datum,
      stand: stand,
      neuerStand: neuerStand,
      notiz: notiz,
      ablesart: ablesart,
      id: id,
    );
  }
}
