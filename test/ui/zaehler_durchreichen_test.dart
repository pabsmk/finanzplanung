// Was die Dialoge noch nicht zeigen, übersteht den Weg über die Oberfläche:
// öffnen, höchstens die Notiz ändern, speichern.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/app/app.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/ui/zaehler/abrechnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/preis_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_dialoge.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../data/erste_wohnung.dart';
import 'test_app.dart';

Finder _feld(String bezeichnung) => find.widgetWithText(TextFormField, bezeichnung);

const _tabellen = [
  'zaehler',
  'zaehlerstaende',
  'preisstaende',
  'preisbestandteile',
  'zaehlerabrechnungen',
  'lieferungen',
];

/// Füllt jede leere Spalte, damit auch eine später ergänzte geprüft ist. Nur
/// der Meldebestand bleibt leer: Den hat allein ein Vorrat, und der Dialog
/// leert ihn beim Zähler zu Recht.
Future<void> _fuelleLeeres(AppDatenbank db) async {
  for (final tabelle in _tabellen) {
    for (final s in await db.customSelect('PRAGMA table_info($tabelle)').get()) {
      final spalte = s.read<String>('name');
      if (spalte == 'meldebestand') continue;
      final wert = s.read<String>('type') == 'TEXT' ? "'2026-01-01'" : '1';
      await db.customStatement('UPDATE $tabelle SET $spalte = $wert WHERE $spalte IS NULL');
    }
  }
}

void main() {
  late AppDatenbank db;
  late ProviderContainer container;

  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  Future<void> vorbereiten(AppDatenbank db) async {
    final repo = ZaehlerRepository(db);
    final wohnung = Value<int?>(await ersteWohnung(db));
    final strom = await repo.speichereZaehler(ZaehlerCompanion.insert(
      name: 'Strom',
      medium: 'Strom',
      einheit: const Value('kWh'),
      abrechnungsbeginn: Value(tag(2026, 1, 1)),
      standBeiBeginn: const Value(1000),
      objektId: wohnung,
    ));
    final oel = await repo.speichereZaehler(ZaehlerCompanion.insert(
      name: 'Heizöl',
      medium: 'Heizöl',
      einheit: const Value('l'),
      istVorrat: const Value(true),
      objektId: wohnung,
    ));
    await repo.speicherePreisstand(
      zaehlerId: strom,
      stand: Preisstand(
        gueltigAb: tag(2026, 1, 1),
        abschlagMonat: 80,
        bestandteile: const [
          Preisbestandteil(bezeichnung: 'Arbeitspreis', art: Preisart.jeEinheit, betrag: 0.3),
        ],
      ),
    );
    await repo.speichereStand(
        zaehlerId: strom, datum: tag(2026, 11, 1), stand: 3000, neuerStand: 3);
    await repo.speichereLieferung(
        zaehlerId: oel, datum: tag(2026, 10, 1), menge: 500, betrag: 450);
    await db.into(db.zaehlerabrechnungen).insert(ZaehlerabrechnungenCompanion.insert(
          zaehlerId: strom,
          von: tag(2025, 1, 1),
          bis: tag(2025, 12, 31),
          anfangsstand: 0,
          endstand: 1000,
          kosten: const Value(1264),
          abschlaege: const Value(1200),
        ));
    // Werte, die auch gelten; alles Übrige bekommt irgendeinen.
    await db.customStatement("UPDATE zaehler SET abgeschlossen_am = '2026-12-31'");
    await db.customStatement(
        "UPDATE preisstaende SET abschlaege_jahr = 11, mitgeteilt_am = '2025-11-15'");
    await db.customStatement('UPDATE preisbestandteile SET zaehlwerk = 2');
    await db.customStatement('UPDATE zaehlerabrechnungen SET quote = 0.5');
    await _fuelleLeeres(db);
  }

  Future<void> starte(WidgetTester tester, {List<Override> dazu = const []}) async {
    db = await starteApp(tester, vorbereiten: vorbereiten, ueberschreiben: dazu);
    container = ProviderScope.containerOf(tester.element(find.byType(FinanzplanungApp)));
    await tester.tap(find.text('Zähler & Nebenkosten'));
    await tester.pumpAndSettle();
  }

  Future<List<Map<String, Object?>>> zeilen(WidgetTester tester, String tabelle) async =>
      (await tester.runAsync(() async => [
            for (final z in await db.customSelect('SELECT * FROM $tabelle ORDER BY id').get())
              z.data,
          ]))!;

  ZaehlerMitStand mit(String name) => container
      .read(zaehleruebersichtProvider)
      .requireValue
      .firstWhere((z) => z.zeile.name == name);

  Future<void> oeffne(WidgetTester tester, Widget dialog) async {
    unawaited(showDialog<Object?>(
      context: tester.element(find.byType(Scaffold).first),
      builder: (_) => dialog,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> speichere(WidgetTester tester) async {
    final knopf = find.text('Speichern');
    await tester.ensureVisible(knopf);
    await tester.tap(knopf);
    await tester.pumpAndSettle();
    expect(knopf, findsNothing, reason: 'der Dialog ist zu');
  }

  Future<void> nurNotiz(WidgetTester tester, Widget dialog, String tabelle) async {
    final vorher = await zeilen(tester, tabelle);
    await oeffne(tester, dialog);
    await tester.enterText(_feld('Notiz'), 'neu');
    await speichere(tester);
    expect(await zeilen(tester, tabelle), [
      for (final z in vorher) {...z, 'notiz': 'neu'},
    ]);
  }

  testWidgets('Zähler', (tester) async {
    await starte(tester);
    final vorher = await zeilen(tester, 'zaehler');
    await oeffne(tester, ZaehlerDialog(bisher: mit('Strom').zeile));
    await speichere(tester);
    expect(await zeilen(tester, 'zaehler'), vorher);
    await beendeApp(tester);
  });

  testWidgets('Abschließen und Wieder öffnen', (tester) async {
    await starte(tester);
    await tester.runAsync(() async {
      await db.customStatement('UPDATE zaehler SET abgeschlossen_am = NULL');
      db.markTablesUpdated(db.allTables);
    });
    await tester.pumpAndSettle();
    final vorher = await zeilen(tester, 'zaehler');
    await oeffne(tester, ZaehlerAbschlussDialog(zaehler: mit('Strom')));
    await tester.enterText(_feld('Stand an diesem Tag'), '3050');
    await tester.tap(find.text('Schlussabrechnung festhalten'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Abschließen'));
    await tester.pumpAndSettle();
    // Nach dem Wechsel zählt der neue Zähler ab 3; 3.050 sind ein Sprung.
    await tester.tap(find.text('Trotzdem abschließen'));
    await tester.pumpAndSettle();
    expect((await zeilen(tester, 'zaehler')).first, {
      ...vorher.first,
      'name': 'Strom (bis 03.12.2026)',
      'abgeschlossen_am': '2026-12-03',
    });
    await oeffne(tester, ZaehlerDialog(bisher: mit('Strom (bis 03.12.2026)').zeile));
    await tester.ensureVisible(find.text('Wieder öffnen'));
    await tester.tap(find.text('Wieder öffnen'));
    await tester.pumpAndSettle();
    expect(await zeilen(tester, 'zaehler'), vorher);
    await beendeApp(tester);
  });

  testWidgets('ein Wert mit mehr Stellen als im Feld bleibt genau', (tester) async {
    await starte(tester);
    const genau = 1000 / 3;
    await tester.runAsync(() async {
      await db.customStatement(
          "UPDATE zaehler SET stand_bei_beginn = $genau, abrechnungseinheit = 'MWh'");
      await db.customStatement('UPDATE zaehlerstaende SET stand = $genau, neuer_stand = $genau');
      await db.customStatement('UPDATE zaehlerabrechnungen SET anfangsstand = $genau, '
          'endstand = $genau, kosten = $genau, abschlaege = $genau');
      await db.customStatement('UPDATE lieferungen SET menge = $genau, betrag = $genau');
      await db.customStatement('UPDATE preisstaende SET abschlag_monat = $genau, faktor = $genau');
      await db.customStatement('UPDATE preisbestandteile SET betrag = $genau');
      db.markTablesUpdated(db.allTables);
    });
    await tester.pumpAndSettle();
    final zaehler = await zeilen(tester, 'zaehler');
    final teile = [
      for (final t in await zeilen(tester, 'preisbestandteile')) {...t}..remove('id'),
    ];
    final strom = mit('Strom');
    await oeffne(tester, ZaehlerDialog(bisher: strom.zeile));
    await speichere(tester);
    expect(await zeilen(tester, 'zaehler'), zaehler);
    await nurNotiz(
      tester,
      AblesungDialog(zaehler: [strom], bisher: strom.ablesungen.single.zeile),
      'zaehlerstaende',
    );
    await nurNotiz(
      tester,
      ZaehlerabrechnungDialog(zaehler: [strom], bisher: strom.abrechnungen.single.zeile),
      'zaehlerabrechnungen',
    );
    final oel = mit('Heizöl');
    await nurNotiz(
      tester,
      LieferungDialog(vorraete: [oel.zeile], bisher: oel.lieferungen.single),
      'lieferungen',
    );
    await nurNotiz(
      tester,
      PreisstandDialog(zaehler: [strom], bisher: strom.preisstaende.single),
      'preisstaende',
    );
    expect([
      for (final t in await zeilen(tester, 'preisbestandteile')) {...t}..remove('id'),
    ], teile);
    await beendeApp(tester);
  });

  testWidgets('Ablesung, Abrechnung und Lieferung', (tester) async {
    await starte(tester);
    final strom = mit('Strom');
    final oel = mit('Heizöl');
    await nurNotiz(
      tester,
      AblesungDialog(zaehler: [strom], bisher: strom.ablesungen.single.zeile),
      'zaehlerstaende',
    );
    await nurNotiz(
      tester,
      ZaehlerabrechnungDialog(zaehler: [strom], bisher: strom.abrechnungen.single.zeile),
      'zaehlerabrechnungen',
    );
    await nurNotiz(
      tester,
      LieferungDialog(vorraete: [oel.zeile], bisher: oel.lieferungen.single),
      'lieferungen',
    );
    await beendeApp(tester);
  });

  testWidgets('Preisstand samt Bestandteilen, auch mit unbrauchbarer Zahl der Abschläge',
      (tester) async {
    await starte(tester);
    Future<List<Map<String, Object?>>> teile() async => [
          for (final t in await zeilen(tester, 'preisbestandteile')) {...t}..remove('id'),
        ];
    final vorher = await teile();
    for (final abschlaege in [11, 99]) {
      await tester.runAsync(() => (db.update(db.preisstaende)).write(
          PreisstaendeCompanion(abschlaegeJahr: Value(abschlaege), notiz: const Value(''))));
      await tester.pumpAndSettle();
      final strom = mit('Strom');
      expect(strom.preisstaende.single.zeile.abschlaegeJahr, abschlaege);
      await nurNotiz(
        tester,
        PreisstandDialog(zaehler: [strom], bisher: strom.preisstaende.single),
        'preisstaende',
      );
      expect(await teile(), vorher);
    }
    await beendeApp(tester);
  });

  testWidgets('ein neuer Preisstand übernimmt alles außer dem Tag der Mitteilung',
      (tester) async {
    await starte(tester);
    await oeffne(tester, PreisstandDialog(zaehler: [mit('Strom')]));
    await speichere(tester);
    final neu = (await zeilen(tester, 'preisstaende')).last;
    expect((neu['gueltig_ab'], neu['abschlaege_jahr'], neu['mitgeteilt_am']),
        ('2026-12-03', 11, null));
    final teile = await zeilen(tester, 'preisbestandteile');
    expect([for (final t in teile) (t['zaehlwerk'], t['ohne_abzugszaehler'])], [(2, 1), (2, 1)]);
    await beendeApp(tester);
  });

  testWidgets('ohne Zuordnung bleibt der neue Zähler im Dialog, bis sie gelingt',
      (tester) async {
    var lesbar = false;
    await starte(tester, dazu: [
      wohnungenProvider.overrideWith((ref) => lesbar
          ? ref.watch(wohnungenRepositoryProvider).beobachte()
          : Stream.error(StateError('kaputt'))),
    ]);
    final vorher = await zeilen(tester, 'zaehler');
    await oeffne(tester, const ZaehlerDialog());
    await tester.enterText(_feld('Zähler oder Vorrat'), 'Gas');
    final knopf = find.widgetWithText(FilledButton, 'Speichern');
    expect(tester.widget<FilledButton>(knopf).onPressed, isNull);
    final band = find.descendant(
      of: find.byType(Dialog),
      matching: find.textContaining('Die Wohnungen ließen sich nicht lesen. ('),
    );
    expect(band, findsOneWidget);
    expect(find.text('Gas'), findsOneWidget);
    expect(await zeilen(tester, 'zaehler'), vorher);

    lesbar = true;
    container.invalidate(wohnungenProvider);
    await tester.pumpAndSettle();
    expect(band, findsNothing);
    expect(find.text('Gas'), findsOneWidget);
    await speichere(tester);
    expect((await zeilen(tester, 'zaehler')).last['name'], 'Gas');
    await beendeApp(tester);
  });

  testWidgets('ein neuer Zähler gehört zur gewählten Wohnung', (tester) async {
    await starte(tester);
    final zweite = await tester.runAsync(() => db.into(db.objekte).insert(
        ObjekteCompanion.insert(name: 'Ferienhaus', position: const Value(2))));
    await tester.pumpAndSettle();
    for (final (name, wahl) in [('Gas', zweite), ('Wasser', null)]) {
      container.read(wohnungsspeicherProvider.notifier).zeige(wahl);
      await tester.pumpAndSettle();
      await oeffne(tester, const ZaehlerDialog());
      await tester.enterText(_feld('Zähler oder Vorrat'), name);
      await speichere(tester);
    }
    final z = await zeilen(tester, 'zaehler');
    final erste = z.first['objekt_id'];
    expect([for (final x in z.skip(2)) (x['name'], x['objekt_id'])],
        [('Gas', zweite), ('Wasser', erste)]);
    await beendeApp(tester);
  });
}
