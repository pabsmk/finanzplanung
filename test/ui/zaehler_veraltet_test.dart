// Zwischen dem Öffnen eines Dialogs und dem Speichern hat sich etwas geändert:
// Der Zähler ist abgeschlossen oder gelöscht, der Eintrag oder die Wohnung ist
// weg, oder die Wohnungen lassen sich gerade nicht lesen.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/ui/widgets/suche_und_filter.dart';
import 'package:finanzplanung/ui/zaehler/abrechnung_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/preis_dialoge.dart';
import 'package:finanzplanung/ui/zaehler/wohnungen_anbieter.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_dialoge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';
import 'zaehler_daten.dart';

const _tabellen = [
  'zaehler', 'zaehlerstaende', 'preisstaende', 'preisbestandteile', 'zaehlergutschriften',
  'lieferungen', 'zaehlerabrechnungen',
];

void main() {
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

  /// Jede Zeile jeder Tabelle, an der ein Zählerdialog etwas ändern könnte.
  Future<List<Object?>> alles(WidgetTester tester, AppDatenbank db) => inDb(
        tester,
        () async => [
          for (final t in _tabellen)
            for (final z in await db.customSelect('SELECT * FROM $t ORDER BY id').get())
              (t, z.data.toString()),
        ],
      );

  Future<void> speichere(WidgetTester tester) async {
    await tippe(tester, find.text('Speichern'));
    final trotzdem = find.text('Trotzdem speichern');
    if (trotzdem.evaluate().isNotEmpty) await tippe(tester, trotzdem);
  }

  final faelle = <(
    String name,
    String zaehler,
    String tabelle,
    String fehlt,
    Map<String, String> eingaben,
    Widget Function(WidgetTester tester, bool neu) dialog,
  )>[
    (
      'Zähler',
      'Strom',
      'zaehler',
      'Diesen Zähler',
      {'Zählernummer': '77'},
      (t, neu) => ZaehlerDialog(bisher: zaehlerMit(t, 'Strom').zeile),
    ),
    (
      'Ablesung',
      'Strom',
      'zaehlerstaende',
      'Diese Ablesung',
      {'Zählerstand': '3005'},
      (t, neu) => AblesungDialog(
            zaehler: [zaehlerMit(t, 'Strom')],
            bisher: neu
                ? null
                : zaehlerMit(t, 'Strom')
                    .ablesungen
                    .reduce((a, b) => a.zeile.id > b.zeile.id ? a : b)
                    .zeile,
          ),
    ),
    (
      'Preisstand',
      'Strom',
      'preisstaende',
      'Diesen Preisstand',
      {'Abschlag': '95'},
      (t, neu) => PreisstandDialog(
            zaehler: [zaehlerMit(t, 'Strom')],
            bisher: neu ? null : zaehlerMit(t, 'Strom').preisstaende.single,
          ),
    ),
    (
      'Gutschrift',
      'Strom',
      'zaehlergutschriften',
      'Diese Gutschrift',
      {'Betrag': '25', 'Bezeichnung': 'Treue'},
      (t, neu) => GutschriftDialog(
            zaehler: [zaehlerMit(t, 'Strom').zeile],
            bisher: neu ? null : zaehlerMit(t, 'Strom').gutschriften.single,
          ),
    ),
    (
      'Lieferung',
      'Heizöl',
      'lieferungen',
      'Diese Lieferung',
      {'Menge': '700', 'Betrag': '640', 'Bestand danach': '1600'},
      (t, neu) => LieferungDialog(
            vorraete: [zaehlerMit(t, 'Heizöl').zeile],
            bisher: neu ? null : zaehlerMit(t, 'Heizöl').lieferungen.single,
          ),
    ),
    (
      'Abrechnung',
      'Strom',
      'zaehlerabrechnungen',
      'Diese Abrechnung',
      {'Stand am Ende': '3100'},
      (t, neu) => ZaehlerabrechnungDialog(
            zaehler: [zaehlerMit(t, 'Strom')],
            bisher: neu ? null : zaehlerMit(t, 'Strom').abrechnungen.single.zeile,
          ),
    ),
  ];

  for (final (name, zaehler, tabelle, fehlt, eingaben, dialog) in faelle) {
    testWidgets('$name: Zähler oder Eintrag inzwischen gelöscht', (tester) async {
      final db = await starteZaehler(tester, daten);
      await oeffneModul(tester);

      Future<void> versuche(bool neu, Future<void> Function() loesche, String text) async {
        await oeffne(tester, dialog(tester, neu));
        for (final MapEntry(:key, :value) in eingaben.entries) {
          await tester.enterText(feld(key).last, value);
        }
        await inDb(tester, loesche);
        final vorher = await alles(tester, db);
        await speichere(tester);
        expect(find.text('Das ließ sich nicht speichern. ($text gibt es nicht mehr.)'),
            findsOneWidget);
        for (final MapEntry(:key, :value) in eingaben.entries) {
          expect(find.widgetWithText(TextFormField, value), findsWidgets, reason: key);
        }
        expect(await alles(tester, db), vorher, reason: 'nichts geschrieben');
        await tippe(tester, find.text('Abbrechen'));
      }

      final id = zaehlerMit(tester, zaehler).zeile.id;
      if (name != 'Zähler') {
        // Hinter dem Rücken der Oberfläche: Der Dialog kennt die Zeile noch.
        await versuche(
          false,
          () => db.customStatement('DELETE FROM $tabelle WHERE id = '
              '(SELECT max(id) FROM $tabelle WHERE zaehler_id = $id)'),
          fehlt,
        );
      }
      await versuche(true, () => ZaehlerRepository(db).loescheZaehler(id), 'Diesen Zähler');
      await beendeApp(tester);
    });
  }

  testWidgets('der letzte Tag gilt auch, wenn er bei offenem Dialog dazukommt', (tester) async {
    final db = await starteZaehler(tester, daten);
    await oeffneModul(tester);
    const grenze = 'Höchstens der 01.12.2026, der letzte Tag';
    for (final (name, dialog, eingaben) in [
      (
        'Strom',
        AblesungDialog(zaehler: [zaehlerMit(tester, 'Strom')]),
        {'Zählerstand': '3005'},
      ),
      (
        'Heizöl',
        LieferungDialog(vorraete: [zaehlerMit(tester, 'Heizöl').zeile]),
        {'Menge': '700', 'Betrag': '640'},
      ),
    ]) {
      await oeffne(tester, dialog);
      for (final MapEntry(:key, :value) in eingaben.entries) {
        await tester.enterText(feld(key).last, value);
      }
      await schliesseAb(tester, db, name, tag(2026, 12, 1));
      final vorher = await alles(tester, db);
      await speichere(tester);
      expect(find.text(grenze), findsOneWidget, reason: name);
      expect(await alles(tester, db), vorher);
      await tester.enterText(feld('Datum'), '30.11.2026');
      await speichere(tester);
      expect(find.byType(Dialog), findsNothing, reason: name);
    }
    await beendeApp(tester);
  });

  group('Zähler abschließen:', () {
    const schonAbgerechnet = 'Bis zu diesem Tag ist schon abgerechnet.';
    const haken = 'Schlussabrechnung festhalten';
    final abschliessen = find.widgetWithText(FilledButton, 'Abschließen');

    /// Hält für „Strom“ eine Abrechnung vom Beginn des Jahres bis [bis] fest.
    Future<void> rechneAb(WidgetTester tester, AppDatenbank db, DateTime bis, double endstand) =>
        inDb(
          tester,
          () => ZaehlerRepository(db).speichereAbrechnung(
            zaehlerId: 1,
            von: tag(2026, 1, 1),
            bis: bis,
            anfangsstand: 1000,
            endstand: endstand,
          ),
        );

    Future<List<(DateTime, DateTime, double, double)>> abrechnungen(
      WidgetTester tester,
      AppDatenbank db,
    ) =>
        inDb(tester, () async => [
              for (final a in await db.select(db.zaehlerabrechnungen).get())
                if (a.von.year == 2026) (a.von, a.bis, a.anfangsstand, a.endstand),
            ]);

    Future<AppDatenbank> starte(WidgetTester tester, String stand) async {
      final db = await starteZaehler(tester, daten);
      await oeffneModul(tester);
      await oeffne(tester, ZaehlerAbschlussDialog(zaehler: zaehlerMit(tester, 'Strom')));
      await tester.enterText(feld('Stand an diesem Tag'), stand);
      await tester.pumpAndSettle();
      expect(find.text(haken), findsOneWidget);
      expect(find.textContaining('Vom 01.01.2026 bis zum letzten Tag.'), findsOneWidget);
      return db;
    }

    testWidgets('inzwischen bis zu diesem Tag abgerechnet, entsteht keine zweite Abrechnung',
        (tester) async {
      final db = await starte(tester, '3012');
      await rechneAb(tester, db, tag(2026, 12, 3), 3012);
      expect(find.text(schonAbgerechnet), findsOneWidget);
      expect(find.text(haken), findsNothing);

      await tippe(tester, abschliessen);
      expect(find.textContaining('Das ließ sich nicht speichern.'), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      final z = zaehlerMit(tester, 'Strom (bis 03.12.2026)');
      expect(z.zeile.abgeschlossenAm, tag(2026, 12, 3));
      expect(
        [for (final a in z.ablesungen) if (a.zeile.datum == tag(2026, 12, 3)) a.zeile.stand],
        [3012],
      );
      expect(await abrechnungen(tester, db), [(tag(2026, 1, 1), tag(2026, 12, 3), 1000, 3012)]);
      await beendeApp(tester);
    });

    testWidgets('auch wenn die Abrechnung erst während der Rückfrage dazukommt', (tester) async {
      final db = await starte(tester, '2900');
      await tippe(tester, abschliessen);
      expect(find.text('Trotzdem abschließen?'), findsOneWidget);
      await rechneAb(tester, db, tag(2026, 12, 3), 2900);
      await tippe(tester, find.text('Trotzdem abschließen'));
      expect(find.byType(Dialog), findsNothing);
      expect(
        zaehlerMit(tester, 'Strom (bis 03.12.2026)').zeile.abgeschlossenAm,
        tag(2026, 12, 3),
      );
      expect(await abrechnungen(tester, db), [(tag(2026, 1, 1), tag(2026, 12, 3), 1000, 2900)]);
      await beendeApp(tester);
    });

    testWidgets('ist nur ein Teil abgerechnet, beginnt die Schlussabrechnung danach',
        (tester) async {
      final db = await starte(tester, '3012');
      await rechneAb(tester, db, tag(2026, 6, 30), 1990);
      expect(find.textContaining('Vom 01.07.2026 bis zum letzten Tag.'), findsOneWidget);
      await tippe(tester, abschliessen);
      expect(find.byType(Dialog), findsNothing);
      expect(await abrechnungen(tester, db), [
        (tag(2026, 1, 1), tag(2026, 6, 30), 1000, 1990),
        (tag(2026, 7, 1), tag(2026, 12, 3), 1990, 3012),
      ]);
      await beendeApp(tester);
    });

    testWidgets('entfällt die Abrechnung wieder, stehen Haken und Pflicht am Stand da',
        (tester) async {
      final db = await starteZaehler(tester, daten);
      await oeffneModul(tester);
      await rechneAb(tester, db, tag(2026, 12, 2), 3012);
      await oeffne(tester, ZaehlerAbschlussDialog(zaehler: zaehlerMit(tester, 'Strom')));
      await tester.enterText(feld('Letzter Tag'), '02.12.2026');
      await tester.enterText(feld('Stand an diesem Tag'), '');
      await tester.pumpAndSettle();
      expect(find.text(schonAbgerechnet), findsOneWidget);
      final id = zaehlerMit(tester, 'Strom').abrechnungen.first.zeile.id;
      await inDb(tester, () => ZaehlerRepository(db).loescheAbrechnung(id));
      expect(find.text(haken), findsOneWidget);
      final vorher = await alles(tester, db);
      await tippe(tester, abschliessen);
      expect(find.text('Bitte eine Zahl angeben'), findsOneWidget);
      expect(await alles(tester, db), vorher);
      await beendeApp(tester);
    });

    testWidgets('ein unberührter Stand folgt der Ablesung dieses Tages', (tester) async {
      final db = await starteZaehler(tester, daten);
      await oeffneModul(tester);
      final repo = ZaehlerRepository(db);
      await inDb(
        tester,
        () => repo.speichereStand(zaehlerId: 1, datum: tag(2026, 12, 3), stand: 3050),
      );
      await oeffne(tester, ZaehlerAbschlussDialog(zaehler: zaehlerMit(tester, 'Strom')));
      expect(inhalt(tester, 'Stand an diesem Tag'), '3.050');

      final id = zaehlerMit(tester, 'Strom')
          .ablesungen
          .singleWhere((a) => a.zeile.datum == tag(2026, 12, 3))
          .zeile
          .id;
      await inDb(
        tester,
        () => repo.speichereStand(id: id, zaehlerId: 1, datum: tag(2026, 12, 3), stand: 3062),
      );
      await rechneAb(tester, db, tag(2026, 12, 3), 3062);
      expect(inhalt(tester, 'Stand an diesem Tag'), '3.062');
      expect(find.text(schonAbgerechnet), findsOneWidget);

      await tippe(tester, abschliessen);
      expect(find.byType(Dialog), findsNothing);
      final z = zaehlerMit(tester, 'Strom (bis 03.12.2026)');
      expect(
        [for (final a in z.ablesungen) if (a.zeile.datum == tag(2026, 12, 3)) a.zeile.stand],
        [3062],
      );
      expect(await abrechnungen(tester, db), [(tag(2026, 1, 1), tag(2026, 12, 3), 1000, 3062)]);
      await beendeApp(tester);
    });

    testWidgets('ein eingetragener Stand bleibt, die Hilfezeile nennt die neue Ablesung',
        (tester) async {
      final db = await starte(tester, '3020');
      expect(find.text('davor: 3.000 kWh am 01.12.2026'), findsOneWidget);
      await rechneAb(tester, db, tag(2026, 12, 2), 3010);
      expect(inhalt(tester, 'Stand an diesem Tag'), '3020');
      expect(find.text('davor: 3.010 kWh am 02.12.2026'), findsOneWidget);
      expect(find.textContaining('Vom 03.12.2026 bis zum letzten Tag.'), findsOneWidget);

      // Auch ein anderer Tag schlägt vor, was jetzt gespeichert ist.
      await tester.enterText(feld('Stand an diesem Tag'), '');
      await tester.enterText(feld('Letzter Tag'), '02.12.2026');
      await tester.pumpAndSettle();
      expect(inhalt(tester, 'Stand an diesem Tag'), '3.010');
      expect(find.text(schonAbgerechnet), findsOneWidget);
      await beendeApp(tester);
    });

    testWidgets('den Zähler gibt es nicht mehr', (tester) async {
      final db = await starte(tester, '3012');
      await inDb(tester, () => ZaehlerRepository(db).loescheZaehler(1));
      final vorher = await alles(tester, db);
      await tippe(tester, abschliessen);
      expect(find.text('Das ließ sich nicht speichern. (Diesen Zähler gibt es nicht mehr.)'),
          findsOneWidget);
      expect(inhalt(tester, 'Stand an diesem Tag'), '3012');
      expect(await alles(tester, db), vorher, reason: 'nichts geschrieben');
      await beendeApp(tester);
    });
  });

  testWidgets('ein eben eingeschalteter Anteil geht nicht verloren, während die Wohnungen fehlen',
      (tester) async {
    var lesbar = true;
    final db = await starteApp(tester, vorbereiten: (db) async {
      await ladeZweiWohnungen(db);
      await db.update(db.zaehlerabrechnungen).write(
          const ZaehlerabrechnungenCompanion(quote: Value(null)));
    }, ueberschreiben: [
      wohnungenProvider.overrideWith(
        (ref) => lesbar
            ? ref.watch(wohnungenRepositoryProvider).beobachte()
            : Stream.error(StateError('kaputt')),
      ),
    ]);
    await oeffneModul(tester, 'Abrechnungen');
    await tippe(tester, find.widgetWithText(AuswahlChip, 'Alle'));
    Future<void> liesWohnungen(bool gelingt) async {
      lesbar = gelingt;
      await inDb(tester, () async => behaelter(tester).invalidate(wohnungenProvider));
    }

    VoidCallback? speichern() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Speichern')).onPressed;
    Future<double?> quote() async =>
        (await inDb(tester, () => db.select(db.zaehlerabrechnungen).getSingle())).quote;

    await tippe(tester, find.textContaining('01.01.2025 – 31.12.2025'));
    // Ohne den Schalter hängt nichts an der Wohnung.
    await liesWohnungen(false);
    expect(speichern(), isNotNull);
    await liesWohnungen(true);

    await tippe(tester, find.byType(Switch));
    await liesWohnungen(false);
    expect(speichern(), isNull);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.textContaining('Die Wohnungen ließen sich nicht lesen. ('),
      ),
      findsOneWidget,
    );
    await liesWohnungen(true);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await speichere(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(await quote(), 0.5);
    await beendeApp(tester);
  });

  testWidgets('ist die vorgegebene Wohnung weg und nur eine übrig, gelingt der zweite Versuch',
      (tester) async {
    final db = await starteZaehler(tester, (db) async {
      await ladeEineWohnung(db);
      await db.into(db.objekte).insert(ObjekteCompanion.insert(name: 'Garage'));
    });
    await oeffneModul(tester);
    final wohnungen = await inDb(tester, () => db.select(db.objekte).get());
    await oeffne(tester, ZaehlerDialog(vorgabeWohnungId: wohnungen.last.id));
    await tester.enterText(feld('Zähler oder Vorrat'), 'Tor');
    await inDb(tester,
        () => (db.delete(db.objekte)..where((o) => o.id.equals(wohnungen.last.id))).go());
    await speichere(tester);
    expect(find.text('Das ließ sich nicht speichern. (Diese Wohnung gibt es nicht mehr.)'),
        findsOneWidget);
    await speichere(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(zaehlerMit(tester, 'Tor').zeile.objektId, wohnungen.first.id);
    await beendeApp(tester);
  });
}
