import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/erledigte_termine_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/wohnungen_repository.dart' show WohnungFehlt;
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:finanzplanung/domain/datenpruefung/datenpruefung.dart';
import 'package:finanzplanung/domain/konten/konten.dart'
    show bestandskontoName, gegenkontoKeines, kontoartGirokonto, kontoartTagesgeld;
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart' show zaehlendeAbrechnungen;
import 'package:flutter_test/flutter_test.dart';

import '../ui/mappe_daten.dart';
import 'erste_wohnung.dart';

void main() {
  // Einige Tests öffnen neben der Datenbank im Arbeitsspeicher eine Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late DatenpruefungRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = DatenpruefungRepository(db);
  });
  tearDown(() => db.close());

  DateTime tag(int monat, int t) => DateTime.utc(2026, monat, t);

  Future<void> vertrag(String name, {String kategorie = 'Energie'}) =>
      db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: name,
            kategorie: kategorie,
            betrag: 49,
            intervall: 'monatlich',
          ));

  Future<void> kredit(String name) => db.into(db.kredite).insert(KrediteCompanion.insert(
        name: name,
        kreditsumme: 18000,
        zinssatz: 0.049,
        laufzeitMonate: 60,
        ersteRate: DateTime.utc(2024, 4, 15),
      ));

  /// Legt eine Zahlung an, ohne dass jemand nach ihrem Ziel fragt.
  Future<int> zahlung(String zahlungsart, String zuordnung, DateTime datum, double betrag) =>
      db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: zahlungsart,
            zuordnung: zuordnung,
            betrag: betrag,
            gezahltVon: const Value(gezahltVonPerson1),
          ));

  Future<int> zaehler(String name) async => db.into(db.zaehler).insert(ZaehlerCompanion.insert(
        name: name,
        medium: 'Strom',
        objektId: Value(await ersteWohnung(db)),
      ));

  Future<int> preisstand(int zaehlerId) async {
    final id = await db.into(db.preisstaende).insert(
          PreisstaendeCompanion.insert(zaehlerId: zaehlerId, gueltigAb: tag(1, 1)),
        );
    await db.into(db.preisbestandteile).insert(PreisbestandteileCompanion.insert(
          preisstandId: id,
          position: 0,
          bezeichnung: 'Arbeitspreis',
          art: 'einheit',
          betrag: 0.32,
        ));
    return id;
  }

  /// Je Zahlung: Zahlungsart, Zuordnung und wer gezahlt hat.
  Future<Map<int, (String, String, String)>> zahlungen() async => {
        for (final z in await db.select(db.zahlungen).get())
          z.id: (z.zahlungsart, z.zuordnung, z.gezahltVon),
      };

  List<int> ids(Befund befund) => [for (final z in befund.zeilen) int.parse(z.kennung)];

  test('die Tabellen der Prüfung heißen wie in der Datenbank', () {
    expect(<String, TableInfo<Table, Object?>>{
      Prueftabelle.einnahmen: db.einnahmen,
      Prueftabelle.ausgaben: db.ausgaben,
      Prueftabelle.vertraege: db.vertraege,
      Prueftabelle.kredite: db.kredite,
      Prueftabelle.zahlungen: db.zahlungen,
      Prueftabelle.buchungen: db.buchungen,
      Prueftabelle.budgets: db.budgets,
      Prueftabelle.budgetstaende: db.budgetstaende,
      Prueftabelle.stichworte: db.stichworte,
      Prueftabelle.importzeilen: db.importzeilen,
      Prueftabelle.zaehler: db.zaehler,
      Prueftabelle.objekte: db.objekte,
      Prueftabelle.nebenkosteneckdaten: db.nebenkosteneckdaten,
      Prueftabelle.nebenkostenpositionen: db.nebenkostenpositionen,
      Prueftabelle.zaehlerstaende: db.zaehlerstaende,
      Prueftabelle.preisstaende: db.preisstaende,
      Prueftabelle.preisbestandteile: db.preisbestandteile,
      Prueftabelle.zaehlergutschriften: db.zaehlergutschriften,
      Prueftabelle.lieferungen: db.lieferungen,
      Prueftabelle.zaehlerabrechnungen: db.zaehlerabrechnungen,
      Prueftabelle.einnahmenstaende: db.einnahmenstaende,
      Prueftabelle.ausgabenstaende: db.ausgabenstaende,
      Prueftabelle.beitragsaenderungen: db.beitragsaenderungen,
    }.entries.where((e) => e.key != e.value.actualTableName), isEmpty);
  });

  test('eine neue Datenbank hat keinen Befund', () async {
    expect(await repo.pruefe(), isEmpty);

    final bestand = await repo.ladeBestand();
    expect(bestand.dateifehler, isEmpty);
    expect(bestand.kategorienEinnahmen, hasLength(6));
    expect(bestand.kategorienAusgaben, hasLength(11));
    // Die Stichwörter ab Werk – auch die für „Kreditraten“ – sind Träger.
    expect(bestand.traeger.map((t) => (t.tabelle, t.einnahme)).toSet(), {('stichworte', null)});
    expect(bestand.traeger, hasLength(20));
  });

  test('die Beispieldaten haben keinen Befund', () async {
    await ladeMappe(db);

    expect(await repo.pruefe(), isEmpty);
    final bestand = await repo.ladeBestand();
    expect(bestand.vertraege, isNotEmpty);
    expect(bestand.kredite, isNotEmpty);
    expect(bestand.zahlungen.map((z) => z.kredit).toSet(), {false, true});
    expect(bestand.traeger.map((t) => t.tabelle).toSet(), {
      Prueftabelle.einnahmen,
      Prueftabelle.ausgaben,
      Prueftabelle.vertraege,
      Prueftabelle.buchungen,
      Prueftabelle.budgets,
      Prueftabelle.stichworte,
    });
  });

  test('ein erledigter Termin ohne Quelle ist kein Befund', () async {
    // Der Verlauf bleibt stehen, auch wenn Vertrag oder eigener Termin gelöscht
    // sind – das ist gewollt und keine Lücke in den Daten.
    for (final (art, kennung, anlass) in [
      ('kuendigungsfrist', '999', '2027-05-31'),
      ('eigener', '999', '2026-03-01'),
    ]) {
      await db.into(db.erledigteTermine).insert(ErledigteTermineCompanion.insert(
            art: art,
            kennung: Value(kennung),
            anlass: Value(anlass),
            erledigtAm: tag(12, 3),
            bezeichnung: 'Gelöscht',
            bereich: 'Sonstiges',
          ));
    }

    expect(await repo.pruefe(), isEmpty);
  });

  test('eine Zahlung ohne Vertrag wird gefunden und lässt sich zuordnen', () async {
    await vertrag('Strom 2027');
    await zahlung(zahlungsartVertrag, 'Strom 2027', tag(4, 15), 52);
    final februar = await zahlung(zahlungsartVertrag, 'Strom alt', tag(2, 15), 49);
    final januar = await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);

    final befund = (await repo.pruefe()).single;
    expect(
      (befund.art, befund.bezug, befund.kredit),
      (Befundart.zahlungOhneVertrag, 'Strom alt', false),
    );
    expect(ids(befund), [januar, februar]);
    expect(
      befund.zeilen.map((z) => (z.tabelle, z.bezeichnung, z.datum, z.betrag)),
      [
        ('zahlungen', zahlungsartVertrag, tag(1, 15), 49.0),
        ('zahlungen', zahlungsartVertrag, tag(2, 15), 49.0),
      ],
    );

    expect(await repo.zahlungenZuordnen(ids(befund), kredit: false, name: 'Strom 2027'), 2);

    expect(await repo.pruefe(), isEmpty);
    expect((await zahlungen()).values.toSet(), {
      (zahlungsartVertrag, 'Strom 2027', gezahltVonPerson1),
    });
  });

  test('beim Zuordnen zu einem Kredit bleibt eine Sondertilgung Sondertilgung', () async {
    await kredit('Autokredit');
    await vertrag('Leasing');
    final rate = await zahlung(zahlungsartKreditrate, 'Auto', tag(3, 15), 338.86);
    final sonder = await zahlung(zahlungsartSondertilgung, 'Auto', tag(3, 20), 1000);
    final vertragszahlung = await zahlung(zahlungsartVertrag, 'Auto', tag(3, 1), 45);
    final fremd = await zahlung('Überweisung', 'Auto', tag(3, 2), 20);
    final unberuehrt = await zahlung(zahlungsartVertrag, 'Leasing', tag(3, 3), 199);

    final befunde = await repo.pruefe();
    expect(befunde.map((b) => (b.art, b.bezug)), [
      (Befundart.zahlungOhneVertrag, 'Auto'),
      (Befundart.zahlungOhneKredit, 'Auto'),
      (Befundart.zahlungsartUnbekannt, 'Überweisung'),
    ]);
    expect(befunde.map(ids), [
      [vertragszahlung],
      [rate, sonder],
      [fremd],
    ]);

    final geaendert = await repo.zahlungenZuordnen(
      [rate, sonder, vertragszahlung, fremd, unberuehrt],
      kredit: true,
      name: 'Autokredit',
    );

    expect(await zahlungen(), {
      rate: (zahlungsartKreditrate, 'Autokredit', gezahltVonPerson1),
      sonder: (zahlungsartSondertilgung, 'Autokredit', gezahltVonPerson1),
      // Was keine Sondertilgung war, wird zur Rate.
      vertragszahlung: (zahlungsartKreditrate, 'Autokredit', gezahltVonPerson1),
      fremd: (zahlungsartKreditrate, 'Autokredit', gezahltVonPerson1),
      // Die Zahlung auf den vorhandenen Vertrag zeigt nicht ins Leere.
      unberuehrt: (zahlungsartVertrag, 'Leasing', gezahltVonPerson1),
    });
    expect(geaendert, 4);
    expect(await repo.pruefe(), isEmpty);

    // Auf einem Vertrag wird auch die Sondertilgung zur Vertragszahlung.
    final weitere = await zahlung(zahlungsartSondertilgung, 'Weg', tag(3, 21), 500);
    expect(await repo.zahlungenZuordnen([weitere], kredit: false, name: 'Leasing'), 1);
    expect((await zahlungen())[weitere], (zahlungsartVertrag, 'Leasing', gezahltVonPerson1));
  });

  test('Abhilfen mit den Kennungen eines veralteten Befunds lassen Gültiges stehen', () async {
    await vertrag('Gas');
    final januar = await zahlung(zahlungsartVertrag, 'Strom', tag(1, 15), 49);
    final februar = await zahlung(zahlungsartVertrag, 'Strom', tag(2, 15), 49);
    final rate = await zahlung(zahlungsartKreditrate, 'Auto', tag(2, 20), 338.86);
    final handwahl = await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: tag(12, 3),
          verwendungszweck: 'Abschlag',
          betrag: -95,
          zahlungsart: const Value(zahlungsartVertrag),
          zuordnung: const Value('Strom'),
        ));
    final befunde = await repo.pruefe();
    expect(befunde.map((b) => (b.art, b.bezug)), [
      (Befundart.zahlungOhneVertrag, 'Strom'),
      (Befundart.zahlungOhneKredit, 'Auto'),
      (Befundart.handwahlOhneZiel, 'Strom'),
    ]);

    // Inzwischen gibt es Vertrag und Kredit wieder.
    await vertrag('Strom');
    await kredit('Auto');
    expect(await repo.pruefe(), isEmpty);

    expect(await repo.zahlungenZuordnen([januar], kredit: false, name: 'Gas'), 0);
    expect(await repo.zahlungenZuordnen([rate], kredit: true, name: 'Auto'), 0);
    expect(await repo.zahlungenLoeschen([januar, februar, rate]), 0);
    expect(await repo.handwahlVerwerfen([handwahl]), 0);

    expect(await zahlungen(), {
      januar: (zahlungsartVertrag, 'Strom', gezahltVonPerson1),
      februar: (zahlungsartVertrag, 'Strom', gezahltVonPerson1),
      rate: (zahlungsartKreditrate, 'Auto', gezahltVonPerson1),
    });
    final zeile = await db.select(db.importzeilen).getSingle();
    expect((zeile.zahlungsart, zeile.zuordnung), (zahlungsartVertrag, 'Strom'));

    // Was ins Leere zeigt, fassen sie weiter an – und zählen nur das.
    final verwaist = await zahlung('Überweisung', 'Strom', tag(3, 1), 12);
    expect(await repo.zahlungenLoeschen([januar, verwaist]), 1);
    expect((await zahlungen()).keys, [januar, februar, rate]);
  });

  test('zuordnen auf ein Ziel, das es nicht gibt, ändert nichts', () async {
    await vertrag('Strom');
    final id = await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);

    // Ein Vertrag dieses Namens ist kein Kredit.
    await expectLater(
      repo.zahlungenZuordnen([id], kredit: true, name: 'Strom'),
      throwsA(isA<ZahlungszielFehlt>().having((f) => f.kredit, 'kredit', isTrue)),
    );
    await expectLater(
      repo.zahlungenZuordnen([id], kredit: false, name: 'Gas'),
      throwsA(isA<ZahlungszielFehlt>().having((f) => f.name, 'name', 'Gas')),
    );

    expect(await zahlungen(), {id: (zahlungsartVertrag, 'Strom alt', gezahltVonPerson1)});
  });

  test('Zahlungen löschen', () async {
    await vertrag('Strom');
    final bleibt = await zahlung(zahlungsartVertrag, 'Strom', tag(1, 15), 49);
    await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
    await zahlung(zahlungsartVertrag, 'Strom alt', tag(2, 15), 49);

    final befund = (await repo.pruefe()).single;
    expect(await repo.zahlungenLoeschen(ids(befund)), 2);

    expect((await zahlungen()).keys, [bleibt]);
    expect(await repo.pruefe(), isEmpty);
  });

  group('Kategorie aus der Liste gelöscht, Buchung trägt sie noch', () {
    late EinstellungenRepository einstellungen;

    setUp(() async {
      einstellungen = EinstellungenRepository(db);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: tag(11, 5),
            beschreibung: 'Tierarzt',
            kategorie: 'Kinder',
            typ: 'Ausgabe',
            betrag: 80,
          ));
      await vertrag('Kita', kategorie: 'Kinder');
      // So ließ sich die Kategorie bisher löschen, obwohl der Kontoimport sie
      // noch verwendet: Ihr Stichwort „Kita“ trägt sie weiter.
      await einstellungen.listenwertLoeschen(Listen.kategorienAusgaben, 'Kinder');
    });

    Future<Befund> befund() async {
      final befund = (await repo.pruefe()).single;
      expect(
        (befund.art, befund.bezug, befund.einnahmen),
        (Befundart.kategorieFehlt, 'Kinder', false),
      );
      expect(befund.zeilen.map((z) => (z.tabelle, z.bezeichnung)), [
        ('vertraege', 'Kita'),
        ('buchungen', 'Tierarzt'),
        ('stichworte', 'Kita'),
      ]);
      return befund;
    }

    test('wieder anlegen', () async {
      final b = await befund();

      await einstellungen.listenwertAnlegen(Listen.kategorienAusgaben, b.bezug);

      expect(await repo.pruefe(), isEmpty);
      expect((await db.select(db.buchungen).getSingle()).kategorie, 'Kinder');
    });

    test('ersetzen', () async {
      final b = await befund();

      await einstellungen.kategorieErsetzen(Listen.kategorienAusgaben, b.bezug, 'Sonstiges');

      expect(await repo.pruefe(), isEmpty);
      expect((await db.select(db.buchungen).getSingle()).kategorie, 'Sonstiges');
      expect((await db.select(db.vertraege).getSingle()).kategorie, 'Sonstiges');
      final stichwort =
          await (db.select(db.stichworte)..where((s) => s.stichwort.equals('Kita'))).getSingle();
      expect(stichwort.kategorie, 'Sonstiges');
    });
  });

  test('eine Handwahl mit einer Kategorie, die es nicht gibt, ist ein Träger', () async {
    Future<void> zeile(double betrag, String kategorie) =>
        db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: tag(12, 1),
              verwendungszweck: 'Umsatz $betrag',
              betrag: betrag,
              kategorieManuell: Value(kategorie),
            ));
    await zeile(-20, 'Haustier');
    await zeile(30, 'Wohnen');
    await zeile(25, 'Spende');
    // In Ordnung: ohne Handwahl, mit „Kreditraten“ und mit passender Liste.
    await zeile(-10, '');
    await zeile(-338.86, 'Kreditraten');
    await zeile(3250, 'Gehalt');

    final befunde = await repo.pruefe();

    expect(befunde.map((b) => (b.bezug, b.einnahmen, b.zeilen.single.bezeichnung)), [
      ('Haustier', false, 'Umsatz -20.0'),
      // Ein Eingang unter einer Kategorie, die nur die Ausgaben führen, wird
      // eine Erstattung – kein Befund. Ohne Liste bleibt er einer.
      ('Spende', true, 'Umsatz 25.0'),
    ]);
  });

  test('Handwahl verwerfen', () async {
    await vertrag('Strom');
    await kredit('Autokredit');
    Future<int> zeile(String text, String zahlungsart, String zuordnung) =>
        db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: tag(12, 3),
              verwendungszweck: text,
              betrag: -95,
              kategorieManuell: const Value('Energie'),
              zielManuell: const Value('Zahlungen'),
              zahlungsart: Value(zahlungsart),
              zuordnung: Value(zuordnung),
            ));
    final ohneVertrag = await zeile('Abschlag alt', zahlungsartVertrag, 'Strom alt');
    final ohneKredit = await zeile('Rate alt', zahlungsartSondertilgung, 'Strom');
    await zeile('Abschlag', zahlungsartVertrag, 'Strom');
    await zeile('Rate', zahlungsartKreditrate, 'Autokredit');
    await zeile('Ohne Wahl', '', '');

    final befunde = await repo.pruefe();
    expect(befunde.map((b) => (b.art, b.bezug, b.kredit, ids(b).single)), [
      (Befundart.handwahlOhneZiel, 'Strom', true, ohneKredit),
      (Befundart.handwahlOhneZiel, 'Strom alt', false, ohneVertrag),
    ]);
    final zeileAlt = befunde.last.zeilen.single;
    expect(
      (zeileAlt.tabelle, zeileAlt.bezeichnung, zeileAlt.datum, zeileAlt.betrag),
      ('importzeilen', 'Abschlag alt', tag(12, 3), -95.0),
    );

    // Die gültigen Handwahlen bleiben, auch wenn ihre Kennung dabei ist.
    final alle = [for (final z in await db.select(db.importzeilen).get()) z.id];
    expect(await repo.handwahlVerwerfen([...ids(befunde.last), ...alle]), 2);

    expect(await repo.pruefe(), isEmpty);
    expect(
      {
        for (final z in await db.select(db.importzeilen).get())
          z.verwendungszweck: (z.kategorieManuell, z.zielManuell, z.zahlungsart, z.zuordnung),
      },
      {
        // Kategorie und Ziel bleiben gewählt.
        'Abschlag alt': ('Energie', 'Zahlungen', '', ''),
        'Rate alt': ('Energie', 'Zahlungen', '', ''),
        'Abschlag': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Strom'),
        'Rate': ('Energie', 'Zahlungen', zahlungsartKreditrate, 'Autokredit'),
        'Ohne Wahl': ('Energie', 'Zahlungen', '', ''),
      },
    );
  });

  group('Zeilen ohne Haupteintrag', () {
    late int strom;
    late int wasser;
    late int standStrom;
    late int standWasser;

    /// Zwei Zähler mit allem, was an einem Zähler hängen kann – danach ist
    /// „Strom“ an der App vorbei gelöscht.
    setUp(() async {
      strom = await zaehler('Strom');
      wasser = await zaehler('Wasser');
      for (final id in [strom, wasser]) {
        await db.into(db.zaehlerstaende).insert(
              ZaehlerstaendeCompanion.insert(zaehlerId: id, datum: tag(1, 1), stand: 100),
            );
        await db.into(db.zaehlerstaende).insert(
              ZaehlerstaendeCompanion.insert(zaehlerId: id, datum: tag(2, 1), stand: 130),
            );
        await db.into(db.zaehlergutschriften).insert(ZaehlergutschriftenCompanion.insert(
              zaehlerId: id,
              datum: tag(7, 15),
              bezeichnung: 'Bonus',
              betrag: 75,
            ));
        await db.into(db.lieferungen).insert(LieferungenCompanion.insert(
              zaehlerId: id,
              datum: tag(10, 12),
              menge: 2000,
              betrag: 1890,
            ));
        await db.into(db.zaehlerabrechnungen).insert(ZaehlerabrechnungenCompanion.insert(
              zaehlerId: id,
              von: tag(1, 1),
              bis: tag(12, 31),
              anfangsstand: 100,
              endstand: 400,
            ));
      }
      standStrom = await preisstand(strom);
      standWasser = await preisstand(wasser);
      expect(await repo.pruefe(), isEmpty);
      await (db.delete(db.zaehler)..where((z) => z.id.equals(strom))).go();
    });

    Future<Map<String, int>> zeilenzahl() async => {
          for (final tabelle in <TableInfo<Table, Object?>>[
            db.zaehlerstaende,
            db.preisstaende,
            db.preisbestandteile,
            db.zaehlergutschriften,
            db.lieferungen,
            db.zaehlerabrechnungen,
          ])
            tabelle.actualTableName: (await db.select(tabelle).get()).length,
        };

    test('werden je Tabelle gefunden und lassen sich löschen', () async {
      final befunde = await repo.pruefe();
      expect(
        befunde.map((b) => (b.art, b.bezug, b.zeilen.length, b.zeilen.first.bezeichnung)),
        [
          (Befundart.unterzeileOhneHaupteintrag, 'lieferungen', 1, 'zaehler'),
          (Befundart.unterzeileOhneHaupteintrag, 'preisstaende', 1, 'zaehler'),
          (Befundart.unterzeileOhneHaupteintrag, 'zaehlerabrechnungen', 1, 'zaehler'),
          (Befundart.unterzeileOhneHaupteintrag, 'zaehlergutschriften', 1, 'zaehler'),
          (Befundart.unterzeileOhneHaupteintrag, 'zaehlerstaende', 2, 'zaehler'),
        ],
      );
      expect(befunde.map((b) => b.abhilfen), everyElement({Abhilfe.loeschen}));

      for (final befund in befunde) {
        expect(await repo.unterzeilenLoeschen(befund.bezug, ids(befund)), befund.zeilen.length);
      }

      expect(await repo.pruefe(), isEmpty);
      // Vom anderen Zähler ist alles noch da; mit dem Preisstand gingen seine Preise.
      expect(await zeilenzahl(), {
        'zaehlerstaende': 2,
        'preisstaende': 1,
        'preisbestandteile': 1,
        'zaehlergutschriften': 1,
        'lieferungen': 1,
        'zaehlerabrechnungen': 1,
      });
      expect((await db.select(db.preisstaende).getSingle()).id, standWasser);
      expect((await db.select(db.preisbestandteile).getSingle()).preisstandId, standWasser);
    });

    test('ein Preis ohne Preisstand', () async {
      await db.customStatement('DELETE FROM preisstaende WHERE id = ?', [standWasser]);

      final befund = (await repo.pruefe()).firstWhere((b) => b.bezug == 'preisbestandteile');
      expect(befund.zeilen.single.bezeichnung, 'preisstaende');
      await repo.unterzeilenLoeschen('preisbestandteile', ids(befund));

      final uebrig = await db.select(db.preisbestandteile).getSingle();
      expect(uebrig.preisstandId, standStrom);
    });

    test('was seinen Haupteintrag hat, bleibt auch auf Wunsch stehen', () async {
      final alle = [for (final s in await db.select(db.zaehlerstaende).get()) s.id];
      expect(alle, hasLength(4));

      expect(await repo.unterzeilenLoeschen('zaehlerstaende', alle), 2);
      expect(await repo.unterzeilenLoeschen('preisstaende', [standStrom, standWasser]), 1);

      final staende = await db.select(db.zaehlerstaende).get();
      expect(staende.map((s) => s.zaehlerId), [wasser, wasser]);
      expect((await zeilenzahl())['preisstaende'], 1);
      expect((await zeilenzahl())['preisbestandteile'], 1);
    });

    test('andere Tabellen fasst das Löschen nicht an', () async {
      await vertrag('Strom');
      final id = await zahlung(zahlungsartVertrag, 'Strom', tag(1, 15), 49);

      for (final tabelle in ['zahlungen', 'zaehler', 'vertraege', 'gibt_es_nicht']) {
        expect(() => repo.unterzeilenLoeschen(tabelle, [id]), throwsArgumentError);
      }
      expect(await zahlungen(), hasLength(1));
      expect(await db.select(db.zaehler).get(), hasLength(1));
    });
  });

  group('Verlaufszeilen ohne Haupteintrag', () {
    late int ersteEinnahme;
    late int zweiteEinnahme;
    late int ersteAusgabe;
    late int zweiteAusgabe;
    late int ersterVertrag;
    late int zweiterVertrag;

    /// Je zwei Einnahmen, Ausgaben und Verträge mit je einem Stand – danach ist
    /// je der erste an der App vorbei gelöscht.
    setUp(() async {
      Future<int> einnahme(String name) => db.into(db.einnahmen).insert(
            EinnahmenCompanion.insert(
              bezeichnung: name,
              kategorie: 'Gehalt',
              betrag: 3000,
              intervall: 'monatlich',
            ),
          );
      Future<int> ausgabe(String name) => db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: name,
            kategorie: 'Wohnen',
            art: 'Fix',
            betrag: 1000,
            intervall: 'monatlich',
          ));
      Future<int> vertragMitId(String name) => db.into(db.vertraege).insert(
            VertraegeCompanion.insert(
              name: name,
              kategorie: 'Energie',
              betrag: 90,
              intervall: 'monatlich',
            ),
          );
      ersteEinnahme = await einnahme('Gehalt alt');
      zweiteEinnahme = await einnahme('Gehalt neu');
      ersteAusgabe = await ausgabe('Miete alt');
      zweiteAusgabe = await ausgabe('Miete neu');
      ersterVertrag = await vertragMitId('Strom alt');
      zweiterVertrag = await vertragMitId('Strom neu');
      final ab = DateTime.utc(2027, 1, 1);
      for (final id in [ersteEinnahme, zweiteEinnahme]) {
        await db.into(db.einnahmenstaende).insert(
              EinnahmenstaendeCompanion.insert(einnahmeId: id, gueltigAb: ab, betrag: 3100),
            );
      }
      for (final id in [ersteAusgabe, zweiteAusgabe]) {
        await db.into(db.ausgabenstaende).insert(
              AusgabenstaendeCompanion.insert(ausgabeId: id, gueltigAb: ab, betrag: 1050),
            );
      }
      for (final id in [ersterVertrag, zweiterVertrag]) {
        await db.into(db.beitragsaenderungen).insert(
              BeitragsaenderungenCompanion.insert(vertragId: id, gueltigAb: ab, betrag: 95),
            );
      }
      expect(await repo.pruefe(), isEmpty);
      await (db.delete(db.einnahmen)..where((e) => e.id.equals(ersteEinnahme))).go();
      await (db.delete(db.ausgaben)..where((a) => a.id.equals(ersteAusgabe))).go();
      await (db.delete(db.vertraege)..where((v) => v.id.equals(ersterVertrag))).go();
    });

    test('werden je Tabelle gefunden und lassen sich löschen', () async {
      final befunde = await repo.pruefe();
      expect(
        befunde.map((b) => (b.art, b.bezug, b.zeilen.length, b.zeilen.first.bezeichnung)),
        [
          (Befundart.unterzeileOhneHaupteintrag, 'ausgabenstaende', 1, 'ausgaben'),
          (Befundart.unterzeileOhneHaupteintrag, 'beitragsaenderungen', 1, 'vertraege'),
          (Befundart.unterzeileOhneHaupteintrag, 'einnahmenstaende', 1, 'einnahmen'),
        ],
      );
      expect(befunde.map((b) => b.abhilfen), everyElement({Abhilfe.loeschen}));
      for (final befund in befunde) {
        expect(befund.zeilen.single.tabelle, befund.bezug);
        expect(await repo.unterzeilenLoeschen(befund.bezug, ids(befund)), 1);
      }

      expect(await repo.pruefe(), isEmpty);
      expect(
        [for (final s in await db.select(db.einnahmenstaende).get()) s.einnahmeId],
        [zweiteEinnahme],
      );
      expect(
        [for (final s in await db.select(db.ausgabenstaende).get()) s.ausgabeId],
        [zweiteAusgabe],
      );
      expect(
        [for (final s in await db.select(db.beitragsaenderungen).get()) s.vertragId],
        [zweiterVertrag],
      );
    });

    test('was seinen Haupteintrag hat, bleibt auch auf Wunsch stehen', () async {
      final alle = [for (final s in await db.select(db.einnahmenstaende).get()) s.id];
      expect(alle, hasLength(2));

      expect(await repo.unterzeilenLoeschen('einnahmenstaende', alle), 1);

      final uebrig = await db.select(db.einnahmenstaende).getSingle();
      expect(uebrig.einnahmeId, zweiteEinnahme);
    });

    test('ein Vertrag mit Zahlungen und Beitragsänderungen', () async {
      await zahlung(zahlungsartVertrag, 'Strom alt', DateTime.utc(2027, 1, 15), 95);

      final befunde = await repo.pruefe();
      final art = [
        for (final b in befunde)
          if (b.art == Befundart.zahlungOhneVertrag || b.bezug == 'beitragsaenderungen')
            (b.art, b.bezug),
      ];
      expect(art, [
        (Befundart.zahlungOhneVertrag, 'Strom alt'),
        (Befundart.unterzeileOhneHaupteintrag, 'beitragsaenderungen'),
      ]);

      final aenderungen = befunde.firstWhere((b) => b.bezug == 'beitragsaenderungen');
      expect(await repo.unterzeilenLoeschen('beitragsaenderungen', ids(aenderungen)), 1);

      expect(await zahlungen(), hasLength(1));
      final danach = await repo.pruefe();
      expect(
        danach.where((b) => b.art == Befundart.zahlungOhneVertrag).map((b) => b.bezug),
        ['Strom alt'],
      );
      expect(danach.where((b) => b.bezug == 'beitragsaenderungen'), isEmpty);
    });

    test('Haupttabellen haben keine Unterzeilen', () async {
      for (final tabelle in ['einnahmen', 'ausgaben', 'vertraege']) {
        expect(() => repo.unterzeilenLoeschen(tabelle, [zweiteEinnahme]), throwsArgumentError);
      }
      expect(await db.select(db.einnahmen).get(), hasLength(1));
      expect(await db.select(db.ausgaben).get(), hasLength(1));
      expect(await db.select(db.vertraege).get(), hasLength(1));
      expect(await db.select(db.einnahmenstaende).get(), hasLength(2));
    });
  });

  test('doppelte Namen und eine fehlende feste Kategorie werden gemeldet', () async {
    // Zweimal derselbe Name entsteht nur an der App vorbei.
    await vertrag('Strom');
    await vertrag('Strom');
    await (db.delete(db.listenwerte)
          ..where((l) => l.liste.equals(Listen.kategorienEinnahmen) & l.wert.equals('Rente')))
        .go();

    final befunde = await repo.pruefe();

    expect(befunde.map((b) => (b.art, b.bezug, b.kredit, b.einnahmen)), [
      // Das Stichwort „Rente“ ab Werk trägt die Kategorie weiter – und meint,
      // weil der Name fest zu den Einnahmen gehört, deren Liste.
      (Befundart.kategorieFehlt, 'Rente', null, true),
      (Befundart.nameDoppelt, 'Strom', false, null),
      (Befundart.festeKategorieFehlt, 'Rente', null, true),
    ]);
    expect(befunde.first.zeilen.map((z) => (z.tabelle, z.bezeichnung)), [('stichworte', 'Rente')]);

    // „Wieder anlegen“ bringt beides in Ordnung – gleich, an welchem der beiden
    // Befunde es gewählt wird.
    final liste = befunde.first.einnahmen! ? Listen.kategorienEinnahmen : Listen.kategorienAusgaben;
    await EinstellungenRepository(db).listenwertAnlegen(liste, befunde.first.bezug);
    expect((await repo.pruefe()).map((b) => b.art), [Befundart.nameDoppelt]);
    expect(await db.listenwerteVon(Listen.kategorienAusgaben), isNot(contains('Rente')));
  });

  test('eine früher umbenannte feste Kategorie: Ersetzen nimmt ihre Stichwörter mit', () async {
    // Vor diesem Stand zog das Umbenennen die Stichwörter nicht mit.
    await (db.update(db.listenwerte)
          ..where((l) => l.liste.equals(Listen.kategorienEinnahmen) & l.wert.equals('Gehalt')))
        .write(const ListenwerteCompanion(wert: Value('Lohn & Gehalt')));

    final befunde = await repo.pruefe();
    expect(befunde.map((b) => (b.art, b.bezug, b.einnahmen)), [
      (Befundart.kategorieFehlt, 'Gehalt', true),
      (Befundart.festeKategorieFehlt, 'Gehalt', true),
    ]);
    expect(befunde.first.zeilen.map((z) => z.bezeichnung), ['Gehalt', 'Lohn']);

    await EinstellungenRepository(db)
        .kategorieErsetzen(Listen.kategorienEinnahmen, 'Gehalt', 'Lohn & Gehalt');

    // Die Stichwörter buchen jetzt unter dem neuen Namen; dass die feste
    // Kategorie fehlt, bleibt als eigener Befund stehen.
    expect((await repo.pruefe()).map((b) => b.art), [Befundart.festeKategorieFehlt]);
    final stichworte = {
      for (final s in await db.select(db.stichworte).get()) s.stichwort: s.kategorie,
    };
    expect((stichworte['Gehalt'], stichworte['Lohn']), ('Lohn & Gehalt', 'Lohn & Gehalt'));
    expect(await db.listenwerteVon(Listen.kategorienAusgaben), isNot(contains('Gehalt')));
  });

  group('alles, was eine fehlende Kategorie trägt, findet die Prüfung und nimmt Ersetzen mit', () {
    /// Je eine Zeile in jeder Tabelle, die eine Kategorie führt – für die
    /// Einnahmen und für die Ausgaben.
    setUp(() async {
      await db.batch((b) {
        b.insert(
          db.einnahmen,
          EinnahmenCompanion.insert(
            bezeichnung: 'Flohmarktstand',
            kategorie: 'Hobby',
            betrag: 300,
            intervall: 'jährlich',
          ),
        );
        b.insert(
          db.ausgaben,
          AusgabenCompanion.insert(
            bezeichnung: 'Vereinsbeitrag',
            kategorie: 'Hobby',
            art: 'Fix',
            betrag: 120,
            intervall: 'jährlich',
          ),
        );
        b.insertAll(db.buchungen, [
          for (final typ in ['Einnahme', 'Ausgabe'])
            BuchungenCompanion.insert(
              datum: tag(11, 5),
              beschreibung: 'Buchung $typ',
              kategorie: 'Hobby',
              typ: typ,
              betrag: 23.5,
            ),
        ]);
        b.insert(db.budgets, BudgetsCompanion.insert(kategorie: 'Hobby', betrag: 80));
        b.insert(
          db.stichworte,
          StichworteCompanion.insert(position: 99, stichwort: 'Bastelladen', kategorie: 'Hobby'),
        );
        b.insertAll(db.importzeilen, [
          for (final betrag in [5.0, -12.0])
            ImportzeilenCompanion.insert(
              buchungstag: tag(12, 1),
              verwendungszweck: 'Umsatz $betrag',
              betrag: betrag,
              kategorieManuell: const Value('Hobby'),
            ),
        ]);
      });
      await vertrag('Bastelkiste', kategorie: 'Hobby');
    });

    /// Die Tabellen, aus denen die Zeilen eines Befunds stammen.
    String tabellen(Befund b) => b.zeilen.map((z) => z.tabelle).join(', ');

    test('für beide Listen', () async {
      final befunde = await repo.pruefe();

      expect(befunde.map((b) => (b.art, b.bezug, b.einnahmen, tabellen(b))), [
        // Das Stichwort kennt keine Liste und steht deshalb bei den Ausgaben.
        (Befundart.kategorieFehlt, 'Hobby', true, 'einnahmen, buchungen, importzeilen'),
        (
          Befundart.kategorieFehlt,
          'Hobby',
          false,
          'ausgaben, vertraege, buchungen, budgets, importzeilen, stichworte',
        ),
      ]);

      final einstellungen = EinstellungenRepository(db);
      await einstellungen.kategorieErsetzen(Listen.kategorienAusgaben, 'Hobby', 'Sonstiges');
      expect((await repo.pruefe()).map((b) => (b.einnahmen, tabellen(b))), [
        (true, 'einnahmen, buchungen, importzeilen'),
      ]);
      await einstellungen.kategorieErsetzen(Listen.kategorienEinnahmen, 'Hobby', 'Sonstiges');
      expect(await repo.pruefe(), isEmpty);
    });
  });

  test('Schäden an der Datei stehen an erster Stelle', () async {
    await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
    // Ein Wert, den die Tabelle nicht zulässt – so meldet SQLite eine Datei,
    // an der etwas nicht stimmt.
    await db.customStatement('PRAGMA ignore_check_constraints = ON');
    await db.customStatement(
      'INSERT INTO zaehler (name, medium, ist_vorrat, objekt_id) '
      "VALUES ('Strom', 'Strom', 7, ${await ersteWohnung(db)})",
    );
    await db.customStatement('PRAGMA ignore_check_constraints = OFF');

    final befunde = await repo.pruefe();

    expect(befunde.map((b) => b.art), [Befundart.dateiBeschaedigt, Befundart.zahlungOhneVertrag]);
    expect(befunde.first.zeilen.single.bezeichnung, contains('CHECK constraint failed'));
    expect(befunde.first.abhilfen, isEmpty);
    expect((await repo.ladeBestand()).dateifehler, hasLength(1));
  });

  test('lässt sich der Bestand nicht lesen, ist das keine beschädigte Datei', () async {
    await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
    // SQLite selbst findet daran nichts – erst das Lesen der Zeile scheitert.
    await db.customStatement("UPDATE zahlungen SET datum = 'kein Datum'");

    await expectLater(
      repo.pruefe(),
      throwsA(
        isA<DatenNichtLesbar>().having((f) => f.meldung, 'meldung', contains('FormatException')),
      ),
    );
    await expectLater(repo.ladeBestand(), throwsFormatException);
  });

  test('auch ein Text, wo eine Zahl stehen muss, heißt nur: nicht lesbar', () async {
    await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
    await db.customStatement("UPDATE zahlungen SET betrag = 'viel'");

    await expectLater(
      repo.pruefe(),
      throwsA(isA<DatenNichtLesbar>().having((f) => '$f', 'Text', contains("type 'String'"))),
    );
  });

  test('meldet SQLite Schäden, ist ein Lesefehler danach Teil des Befunds', () async {
    await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
    await db.customStatement('PRAGMA ignore_check_constraints = ON');
    await db.customStatement(
      'INSERT INTO zaehler (name, medium, ist_vorrat, objekt_id) '
      "VALUES ('Strom', 'Strom', 7, ${await ersteWohnung(db)})",
    );
    await db.customStatement('PRAGMA ignore_check_constraints = OFF');
    await db.customStatement("UPDATE zahlungen SET datum = 'kein Datum'");

    final befunde = await repo.pruefe();

    expect(befunde.map((b) => b.art), [Befundart.dateiBeschaedigt]);
    expect(befunde.single.zeilen.map((z) => z.bezeichnung), [
      contains('CHECK constraint failed'),
      contains('FormatException'),
    ]);
  });

  test('eine gesperrte Datei ist nicht lesbar, nicht beschädigt', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung-datenpruefung');
    final pfad = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
    final datei = AppDatenbank(NativeDatabase(pfad));
    // Eine zweite Verbindung hält die Datei exklusiv – wie ein anderes Programm.
    final sperre = AppDatenbank(NativeDatabase(pfad));
    addTearDown(() async {
      await datei.close();
      await sperre.close();
      ordner.deleteSync(recursive: true);
    });
    expect(await DatenpruefungRepository(datei).pruefe(), isEmpty);
    await sperre.customStatement('PRAGMA locking_mode = EXCLUSIVE');
    await sperre.customStatement('BEGIN EXCLUSIVE');

    await expectLater(
      DatenpruefungRepository(datei).pruefe(),
      throwsA(isA<DatenNichtLesbar>().having((f) => f.meldung, 'meldung', contains('locked'))),
    );

    await sperre.customStatement('COMMIT');
    await sperre.customStatement('PRAGMA locking_mode = NORMAL');
    // Ein Lesen gibt die Sperre nach dem Wechsel auf NORMAL frei.
    await sperre.customSelect('SELECT 1 FROM einstellungen LIMIT 1').get();
    expect(await DatenpruefungRepository(datei).pruefe(), isEmpty);
  });

  group('eine Datei mit einer zerstörten Seite', () {
    late Directory ordner;
    AppDatenbank? datei;

    setUp(() => ordner = Directory.systemTemp.createTempSync('finanzplanung-datenpruefung'));
    tearDown(() async {
      await datei?.close();
      datei = null;
      ordner.deleteSync(recursive: true);
    });

    /// Legt eine Datenbank als Datei an, überschreibt die erste Seite der
    /// [tabelle] mit Unsinn und prüft sie dann.
    Future<List<Befund>> pruefeMitZerstoerterSeite(String tabelle) async {
      final pfad = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
      final heil = datei = AppDatenbank(NativeDatabase(pfad));
      final seite = await heil
          .customSelect('SELECT rootpage FROM sqlite_master WHERE name = ?',
              variables: [Variable.withString(tabelle)])
          .map((z) => z.read<int>('rootpage'))
          .getSingle();
      final groesse = await heil
          .customSelect('PRAGMA page_size')
          .map((z) => z.data.values.single as int)
          .getSingle();
      await heil.close();

      final bytes = pfad.readAsBytesSync();
      bytes.fillRange(groesse * (seite - 1), groesse * seite, 0xAB);
      pfad.writeAsBytesSync(bytes);

      return DatenpruefungRepository(datei = AppDatenbank(NativeDatabase(pfad))).pruefe();
    }

    test('ist nur eine beschädigte Datei – die Prüfung selbst scheitert nicht', () async {
      final befunde = await pruefeMitZerstoerterSeite('zahlungen');

      expect(befunde.map((b) => b.art), [Befundart.dateiBeschaedigt]);
      expect(befunde.single.abhilfen, isEmpty);
      final meldungen = [for (final z in befunde.single.zeilen) z.bezeichnung];
      expect(meldungen, isNotEmpty);
      expect(meldungen, everyElement(contains('malformed')));
    });

    test('lässt sie sich gar nicht öffnen, steht die Meldung nur einmal da', () async {
      // Die Einstellungen liest die Datenbank schon beim Öffnen.
      final befunde = await pruefeMitZerstoerterSeite('einstellungen');

      expect(befunde.map((b) => b.art), [Befundart.dateiBeschaedigt]);
      expect(befunde.single.zeilen.single.bezeichnung, contains('malformed'));
    });
  });

  test('eine Abhilfe ohne Zeilen ändert nichts', () async {
    await vertrag('Strom');
    final id = await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
    final zaehlerId = await zaehler('Strom');
    await preisstand(zaehlerId);

    expect(await repo.zahlungenZuordnen(const [], kredit: false, name: 'Strom'), 0);
    expect(await repo.zahlungenLoeschen(const []), 0);
    expect(await repo.handwahlVerwerfen(const []), 0);
    expect(await repo.unterzeilenLoeschen(Prueftabelle.preisstaende, const []), 0);

    expect(await zahlungen(), {id: (zahlungsartVertrag, 'Strom alt', gezahltVonPerson1)});
    expect(await db.select(db.preisstaende).get(), hasLength(1));
    expect(await db.select(db.preisbestandteile).get(), hasLength(1));
  });

  test('fällig, bis die Marke auf dem heutigen Stand steht', () async {
    // Eine neue Datenbank trägt die Vorgabe „0“: noch nie geprüft.
    expect(await db.einstellung(Einstellung.datenGeprueftStand), '0');
    expect(await repo.faellig(), isTrue);

    // Eine Prüfung für einen älteren Stand zählt nach einem Update nicht.
    await db.setzeEinstellung(
      Einstellung.datenGeprueftStand,
      '${AppDatenbank.schema - 1}',
    );
    expect(await repo.faellig(), isTrue);
    // Was sich nicht als Stand lesen lässt, heißt: noch nie.
    await db.setzeEinstellung(Einstellung.datenGeprueftStand, 'unbekannt');
    expect(await repo.faellig(), isTrue);

    await repo.merkeGeprueft();
    expect(await db.einstellung(Einstellung.datenGeprueftStand), '${AppDatenbank.schema}');
    expect(await repo.faellig(), isFalse);

    // Eine Marke aus einer neueren Version hält die Prüfung ebenso zurück.
    await db.setzeEinstellung(
      Einstellung.datenGeprueftStand,
      '${AppDatenbank.schema + 1}',
    );
    expect(await repo.faellig(), isFalse);
  });

  test('ein Budget für eine Kategorie der Einnahmen ist kein Befund – ohne Liste schon', () async {
    // Der Kontoimport bucht eine Abbuchung über das Stichwort „Rente“ unter
    // einer Kategorie der Einnahmen; das Budget zeigt sie als Zeile und lässt
    // dort ein Budget setzen.
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: tag(11, 5),
          beschreibung: 'Beitrag Rentenversicherung',
          kategorie: 'Rente',
          typ: 'Ausgabe',
          betrag: 50,
        ));
    await db.into(db.budgets).insert(BudgetsCompanion.insert(kategorie: 'Rente', betrag: 50));
    expect(await repo.pruefe(), isEmpty);

    await db.into(db.budgets).insert(BudgetsCompanion.insert(kategorie: 'Haustier', betrag: 20));
    final befund = (await repo.pruefe()).single;
    expect(
      (befund.art, befund.bezug, befund.einnahmen),
      (Befundart.kategorieFehlt, 'Haustier', false),
    );
    expect(befund.zeilen.map((z) => (z.tabelle, z.kennung)), [('budgets', 'Haustier')]);
  });

  test('Stichwörter ohne Liste stehen nicht beim Befund einer Erstattung', () async {
    await db.into(db.buchungen).insert(BuchungenCompanion.insert(
          datum: tag(11, 5),
          beschreibung: 'REWE Erstattung Pfand',
          kategorie: 'Lebensmittel',
          typ: 'Einnahme',
          betrag: 12,
        ));
    // So benannte die App bis 1.1.1 um: Liste und Ausgabe-Buchungen, aber
    // weder Erstattungen noch Stichwörter.
    await (db.update(db.listenwerte)
          ..where((l) =>
              l.liste.equals(Listen.kategorienAusgaben) & l.wert.equals('Lebensmittel')))
        .write(const ListenwerteCompanion(wert: Value('Essen')));

    String tabellen(Befund b) => b.zeilen.map((z) => '${z.tabelle} ${z.bezeichnung}').join(', ');
    expect((await repo.pruefe()).map((b) => (b.art, b.bezug, b.einnahmen, tabellen(b))), [
      (Befundart.kategorieFehlt, 'Lebensmittel', true, 'buchungen REWE Erstattung Pfand'),
      (
        Befundart.kategorieFehlt,
        'Lebensmittel',
        false,
        'stichworte REWE, stichworte EDEKA, stichworte ALDI, stichworte LIDL',
      ),
    ]);

    Future<Map<String, String>> kategorien() async => {
          for (final b in await db.select(db.buchungen).get()) b.beschreibung: b.kategorie,
          for (final s in await db.select(db.stichworte).get())
            if (['REWE', 'EDEKA', 'ALDI', 'LIDL'].contains(s.stichwort)) s.stichwort: s.kategorie,
        };

    // „Ersetzen“ wirkt je Befund nur auf dessen Einträge.
    final einstellungen = EinstellungenRepository(db);
    await einstellungen.kategorieErsetzen(Listen.kategorienEinnahmen, 'Lebensmittel', 'Sonstiges');
    expect(await kategorien(), {
      'REWE Erstattung Pfand': 'Sonstiges',
      'REWE': 'Lebensmittel',
      'EDEKA': 'Lebensmittel',
      'ALDI': 'Lebensmittel',
      'LIDL': 'Lebensmittel',
    });
    expect((await repo.pruefe()).map((b) => (b.bezug, b.einnahmen)), [('Lebensmittel', false)]);

    await einstellungen.kategorieErsetzen(Listen.kategorienAusgaben, 'Lebensmittel', 'Essen');
    expect(await kategorien(), {
      'REWE Erstattung Pfand': 'Sonstiges',
      'REWE': 'Essen',
      'EDEKA': 'Essen',
      'ALDI': 'Essen',
      'LIDL': 'Essen',
    });
    expect(await repo.pruefe(), isEmpty);
  });

  group('Buchungstypen, Budgetänderungen und Stichwörter mit Zuordnung', () {
    Future<int> buchung(String typ, String kategorie, {double betrag = 20, int tag = 5}) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2026, 11, tag),
              beschreibung: '$typ $kategorie',
              kategorie: kategorie,
              typ: typ,
              betrag: betrag,
            ));

    /// Legt ein Stichwort hinter denen ab Werk an – mit oder ohne gemerkte
    /// Zuordnung, ohne den Weg über den Kontoimport.
    Future<int> stichwort(
      String text, {
      required int position,
      String? zahlungsart,
      String? zuordnung,
      String kategorie = 'Kommunikation & Medien',
      String ziel = 'Zahlungen',
    }) =>
        db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: position,
              stichwort: text,
              kategorie: kategorie,
              ziel: Value(ziel),
              zahlungsart: Value(zahlungsart),
              zuordnung: Value(zuordnung),
            ));

    Future<Map<String, String>> typen() async => {
          for (final b in await db.select(db.buchungen).get()) '${b.id}': b.typ,
        };

    test('eine Umbuchung ist weder Träger noch Prüfbuchung – auch ohne Liste', () async {
      await buchung(buchungstypUmbuchungAbgang, 'Umbuchung');
      await buchung(buchungstypUmbuchungZugang, 'Gibt es nicht');

      expect(await repo.pruefe(), isEmpty);
      final bestand = await repo.ladeBestand();
      expect(bestand.buchungen, isEmpty);
      expect(bestand.traeger.where((t) => t.tabelle == Prueftabelle.buchungen), isEmpty);
    });

    test('Erstattung und unbekannter Typ sind Träger der Ausgaben, nur „Einnahme“ der Einnahmen',
        () async {
      final einnahme = await buchung(buchungstypEinnahme, 'Gehalt');
      final ausgabe = await buchung(buchungstypAusgabe, 'Wohnen');
      final erstattung = await buchung(buchungstypErstattung, 'Lebensmittel');
      final bonus = await buchung('Bonus', 'Lebensmittel');
      final leer = await buchung('', 'Lebensmittel');

      final bestand = await repo.ladeBestand();
      expect(
        {
          for (final t in bestand.traeger)
            if (t.tabelle == Prueftabelle.buchungen) t.kennung: t.einnahme,
        },
        {
          '$einnahme': true,
          '$ausgabe': false,
          '$erstattung': false,
          '$bonus': false,
          '$leer': false,
        },
      );
      expect(
        bestand.buchungen.map((b) => (b.id, b.typ, b.bekannt, b.einnahme)),
        [
          (einnahme, buchungstypEinnahme, true, true),
          (ausgabe, buchungstypAusgabe, true, false),
          (erstattung, buchungstypErstattung, true, false),
          (bonus, 'Bonus', false, false),
          (leer, '', false, false),
        ],
      );
      expect((await repo.pruefe()).map((b) => (b.art, b.bezug)), [
        (Befundart.buchungstypUnbekannt, ''),
        (Befundart.buchungstypUnbekannt, 'Bonus'),
      ]);
    });

    test('eine Budgetänderung ist Träger', () async {
      final id = await db.into(db.budgetstaende).insert(BudgetstaendeCompanion.insert(
            kategorie: 'Urlaub',
            gueltigAb: DateTime.utc(2027),
            betrag: 150,
          ));
      await db.into(db.budgetstaende).insert(BudgetstaendeCompanion.insert(
            kategorie: 'Lebensmittel',
            gueltigAb: DateTime.utc(2027),
            betrag: 750,
          ));

      final befund = (await repo.pruefe()).single;
      expect(
        (befund.art, befund.bezug, befund.einnahmen),
        (Befundart.kategorieFehlt, 'Urlaub', false),
      );
      expect(
        befund.zeilen.map((z) => (z.tabelle, z.kennung, z.bezeichnung)),
        [(Prueftabelle.budgetstaende, '$id', 'Urlaub')],
      );
    });

    test('Stichwörter mit gemerkter Zuordnung nach Position, mit ihrem Bezug', () async {
      final ohneArt = await stichwort('Handy Beispielfunk', position: 103, zuordnung: 'Handy');
      final mitKredit = await stichwort(
        'Musterbank Rate',
        position: 101,
        zahlungsart: zahlungsartKreditrate,
        zuordnung: 'Autokredit',
      );
      final mitVertrag = await stichwort(
        'Stadtwerke Beispiel',
        position: 102,
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Strom',
      );
      final sonder = await stichwort(
        'Sondertilgung',
        position: 104,
        zahlungsart: zahlungsartSondertilgung,
        zuordnung: 'Autokredit',
      );
      // Leer heißt „automatisch“ – gleich, was in der Zahlungsart steht.
      await stichwort('Leer', position: 105, zahlungsart: zahlungsartVertrag, zuordnung: '');
      await stichwort('Ohne', position: 106);

      final bestand = await repo.ladeBestand();
      expect(
        bestand.stichwortzuordnungen.map((s) => (s.id, s.stichwort, s.bezug, s.zuordnung)),
        [
          (mitKredit, 'Musterbank Rate', Stichwortbezug.kredit, 'Autokredit'),
          (mitVertrag, 'Stadtwerke Beispiel', Stichwortbezug.vertrag, 'Strom'),
          (ohneArt, 'Handy Beispielfunk', Stichwortbezug.ohneArt, 'Handy'),
          (sonder, 'Sondertilgung', Stichwortbezug.ohneArt, 'Autokredit'),
        ],
      );

      await vertrag('Strom');
      await kredit('Autokredit');
      expect((await repo.pruefe()).map((b) => (b.art, b.bezug, b.kredit, ids(b).single)), [
        (Befundart.stichwortOhneZiel, 'Autokredit', null, sonder),
        (Befundart.stichwortOhneZiel, 'Handy', null, ohneArt),
      ]);
    });

    test('als Erstattung führen stellt nur Einnahmen unter der Kategorie um', () async {
      final juni = await buchung(buchungstypEinnahme, 'Lebensmittel', betrag: 12.4, tag: 6);
      final april = await buchung(buchungstypEinnahme, 'Lebensmittel', betrag: 52.4, tag: 4);
      final ausgabe = await buchung(buchungstypAusgabe, 'Lebensmittel');
      final andere = await buchung(buchungstypEinnahme, 'Wohnen');

      final befund = (await repo.pruefe()).first;
      expect(
        (befund.art, befund.bezug, ids(befund).join(', ')),
        (Befundart.einnahmeUnterAusgaben, 'Lebensmittel', '$april, $juni'),
      );

      // Auch fremde Kennungen: Umgestellt wird nur, was zur Kategorie passt.
      expect(await repo.alsErstattungFuehren('Lebensmittel', [juni, april, ausgabe, andere]), 2);
      expect(await typen(), {
        '$juni': buchungstypErstattung,
        '$april': buchungstypErstattung,
        '$ausgabe': buchungstypAusgabe,
        '$andere': buchungstypEinnahme,
      });
      final zeile = await (db.select(db.buchungen)..where((b) => b.id.equals(juni))).getSingle();
      expect((zeile.kategorie, zeile.betrag, zeile.datum), ('Lebensmittel', 12.4, tag(11, 6)));
      expect((await repo.pruefe()).map((b) => b.bezug), ['Wohnen']);

      // Schon eine Erstattung: nichts mehr zu tun.
      expect(await repo.alsErstattungFuehren('Lebensmittel', [juni]), 0);
    });

    test('als Erstattung führen tut nichts, wenn die Kategorie nicht mehr passt', () async {
      final einnahmen = EinstellungenRepository(db);
      final lebensmittel = await buchung(buchungstypEinnahme, 'Lebensmittel');
      final kreditraten = await buchung(buchungstypEinnahme, 'Kreditraten');
      final umbuchung = await buchung(buchungstypEinnahme, 'Umbuchung');
      await db.listenwertAnhaengen(Listen.kategorienAusgaben, 'Kreditraten');
      await db.listenwertAnhaengen(Listen.kategorienAusgaben, 'Umbuchung');

      expect(await repo.alsErstattungFuehren('Kreditraten', [kreditraten]), 0);
      expect(await repo.alsErstattungFuehren('Umbuchung', [umbuchung]), 0);
      // Inzwischen führen auch die Einnahmen die Kategorie.
      await einnahmen.listenwertAnlegen(Listen.kategorienEinnahmen, 'Lebensmittel');
      expect(await repo.alsErstattungFuehren('Lebensmittel', [lebensmittel]), 0);

      expect((await typen()).values.toSet(), {buchungstypEinnahme});
    });

    test('eine Buchung mit inzwischen anderer Kategorie bleibt beim Umstellen', () async {
      final bleibt = await buchung(buchungstypEinnahme, 'Lebensmittel');
      final geht = await buchung(buchungstypEinnahme, 'Lebensmittel');
      await (db.update(db.buchungen)..where((b) => b.id.equals(bleibt)))
          .write(const BuchungenCompanion(kategorie: Value('Wohnen')));

      expect(await repo.alsErstattungFuehren('Lebensmittel', [bleibt, geht]), 1);
      expect(await typen(), {'$bleibt': buchungstypEinnahme, '$geht': buchungstypErstattung});
    });

    test('Zuordnung verwerfen leert beide Spalten, nur wo sie ins Leere zeigt', () async {
      await vertrag('Strom');
      await kredit('Autokredit');
      final fehlt = await stichwort(
        'Handy Beispielfunk',
        position: 101,
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Handy alt',
        kategorie: 'Kommunikation & Medien',
      );
      final ohneArt = await stichwort('Musterbank', position: 102, zuordnung: 'Autokredit');
      final gueltigerKredit = await stichwort(
        'Musterbank Rate',
        position: 103,
        zahlungsart: zahlungsartKreditrate,
        zuordnung: 'Autokredit',
      );
      final gueltigerVertrag = await stichwort(
        'Stadtwerke',
        position: 104,
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Strom',
      );

      final befunde = await repo.pruefe();
      expect(befunde.map((b) => (b.art, b.bezug, b.kredit)), [
        (Befundart.stichwortOhneZiel, 'Autokredit', null),
        (Befundart.stichwortOhneZiel, 'Handy alt', false),
      ]);

      // Gültige Zuordnungen bleiben, auch wenn ihre Kennung dabei ist.
      expect(
        await repo.stichwortzuordnungVerwerfen(
          [fehlt, ohneArt, gueltigerKredit, gueltigerVertrag],
        ),
        2,
      );
      expect(await repo.pruefe(), isEmpty);
      Future<(int, String, String, String, String?, String?)> zeile(int id) async {
        final s = await (db.select(db.stichworte)..where((s) => s.id.equals(id))).getSingle();
        return (s.position, s.stichwort, s.kategorie, s.ziel, s.zahlungsart, s.zuordnung);
      }

      expect(
        await zeile(fehlt),
        (101, 'Handy Beispielfunk', 'Kommunikation & Medien', 'Zahlungen', null, null),
      );
      expect((await zeile(ohneArt)).$5, isNull);
      expect((await zeile(ohneArt)).$6, isNull);
      expect(
        await zeile(gueltigerKredit),
        (103, 'Musterbank Rate', 'Kommunikation & Medien', 'Zahlungen', zahlungsartKreditrate,
            'Autokredit'),
      );
      expect((await zeile(gueltigerVertrag)).$6, 'Strom');
    });

    test('Zuordnung verwerfen tut nichts, wenn der Vertrag wieder da ist', () async {
      final id = await stichwort(
        'Handy Beispielfunk',
        position: 101,
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Handy',
      );
      expect((await repo.pruefe()).single.art, Befundart.stichwortOhneZiel);

      await vertrag('Handy');
      expect(await repo.stichwortzuordnungVerwerfen([id]), 0);

      final s = await (db.select(db.stichworte)..where((s) => s.id.equals(id))).getSingle();
      expect((s.zahlungsart, s.zuordnung), (zahlungsartVertrag, 'Handy'));
    });

    test('eine neue Datenbank mit allen Buchungstypen und gültiger Zuordnung hat keinen Befund',
        () async {
      await vertrag('Strom');
      await buchung(buchungstypEinnahme, 'Gehalt', betrag: 3250);
      await buchung(buchungstypAusgabe, 'Lebensmittel', betrag: 86.4);
      await buchung(buchungstypErstattung, 'Lebensmittel', betrag: 12.4);
      await buchung(buchungstypUmbuchungAbgang, buchungskategorieUmbuchung, betrag: 500);
      await buchung(buchungstypUmbuchungZugang, buchungskategorieUmbuchung, betrag: 200);
      await stichwort(
        'Stadtwerke',
        position: 101,
        zahlungsart: zahlungsartVertrag,
        zuordnung: 'Strom',
        kategorie: 'Energie',
      );
      await stichwort('Sparkonto', position: 102, kategorie: buchungskategorieUmbuchung);

      expect(await repo.pruefe(), isEmpty);
    });
  });

  group('Konten', () {
    /// Das Konto aus der Umstellung einer neuen Datenbank.
    Future<int> girokonto() async => (await db.select(db.konten).getSingle()).id;

    Future<int> konto(
      String name, {
      String art = kontoartGirokonto,
      int position = 2,
      bool bestand = false,
      bool hauptkonto = false,
      double? anfangsstand,
      DateTime? anfangsstandAm,
    }) =>
        db.into(db.konten).insert(KontenCompanion.insert(
              name: name,
              art: art,
              position: Value(position),
              bestand: Value(bestand),
              hauptkonto: Value(hauptkonto),
              anfangsstand: Value(anfangsstand),
              anfangsstandAm: Value(anfangsstandAm),
            ));

    Future<int> buchung(
      String typ, {
      int? kontoId,
      int? gegenkontoId,
      double betrag = 20,
      int tagImOktober = 5,
      String kategorie = 'Lebensmittel',
      String? vorherTyp,
      String? vorherKategorie,
    }) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: tag(10, tagImOktober),
              beschreibung: '$typ $tagImOktober',
              kategorie: kategorie,
              typ: typ,
              betrag: betrag,
              kontoId: Value(kontoId),
              gegenkontoId: Value(gegenkontoId),
              vorherTyp: Value(vorherTyp),
              vorherKategorie: Value(vorherKategorie),
            ));

    Future<int> zahlungAuf(int? kontoId, {double betrag = 49, bool? zufluss}) =>
        db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
              datum: tag(10, 7),
              zahlungsart: zahlungsartVertrag,
              zuordnung: 'Strom',
              betrag: betrag,
              kontoId: Value(kontoId),
              zufluss: Value(zufluss),
            ));

    Future<int> importzeile({int? kontoId, int? gegenkonto}) =>
        db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: tag(12, 1),
              verwendungszweck: 'Umsatz Beispiel',
              betrag: -10,
              kontoId: Value(kontoId),
              gegenkontoManuell: Value(gegenkonto),
            ));

    Future<int> abgleich(int kontoId, int tagImOktober) =>
        db.into(db.kontoabgleiche).insert(KontoabgleicheCompanion.insert(
              kontoId: kontoId,
              datum: tag(10, tagImOktober),
              kontostand: 100,
            ));

    Future<int> einlesevorgang(int kontoId) =>
        db.into(db.importlaeufe).insert(ImportlaeufeCompanion.insert(
              kontoId: kontoId,
              dateiname: const Value('auszug.csv'),
              eingelesenAm: tag(12, 1),
              von: tag(11, 1),
              bis: tag(11, 30),
            ));

    Future<int> verlaufseintrag(int kontoId) =>
        db.into(db.importverlauf).insert(ImportverlaufCompanion.insert(
              kontoId: kontoId,
              buchungstag: tag(11, 3),
              verwendungszweck: 'Umsatz Beispiel',
              betrag: -10,
              status: 'übernommen',
              verarbeitetAm: tag(12, 1),
            ));

    Future<int> stichwortMit(int? gegenkonto) =>
        db.into(db.stichworte).insert(StichworteCompanion.insert(
              position: 200,
              stichwort: 'Sparplan',
              kategorie: 'Umbuchung',
              gegenkontoId: Value(gegenkonto),
            ));

    Future<int> ausgabeMit(int? zielkonto) =>
        db.into(db.ausgaben).insert(AusgabenCompanion.insert(
              bezeichnung: 'Sparrate',
              kategorie: 'Sonstiges',
              art: 'Fix',
              betrag: 100,
              intervall: 'monatlich',
              zielkontoId: Value(zielkonto),
            ));

    Future<int> vertragMit(int? zielkonto) =>
        db.into(db.vertraege).insert(VertraegeCompanion.insert(
              name: 'Bausparen ${zielkonto ?? 'ohne'}',
              kategorie: 'Sonstiges',
              betrag: 50,
              intervall: 'monatlich',
              zielkontoId: Value(zielkonto),
            ));

    Future<int> positionMit(int? konto) =>
        db.into(db.vermoegenspositionen).insert(VermoegenspositionenCompanion.insert(
              bezeichnung: 'Tagesgeld',
              art: 'Tagesgeld',
              stand: 1000,
              kontoId: Value(konto),
            ));

    test('die neuen Tabellen der Prüfung heißen wie in der Datenbank', () {
      expect(<String, TableInfo<Table, Object?>>{
        Prueftabelle.konten: db.konten,
        Prueftabelle.kontoabgleiche: db.kontoabgleiche,
        Prueftabelle.importlaeufe: db.importlaeufe,
        Prueftabelle.importverlauf: db.importverlauf,
        Prueftabelle.vermoegenspositionen: db.vermoegenspositionen,
      }.entries.where((e) => e.key != e.value.actualTableName), isEmpty);
    });

    test('der Bestand liest Konten, jede Kontospalte und die Bewegungen ohne Konto', () async {
      final giro = await girokonto();
      final tagesgeld = await konto(
        'Tagesgeld Beispielbank',
        art: kontoartTagesgeld,
        anfangsstand: 1200,
        anfangsstandAm: tag(1, 1),
      );
      await buchung(buchungstypAusgabe, betrag: 20);
      final umbuchung = await buchung(buchungstypUmbuchungAbgang,
          betrag: 100, gegenkontoId: tagesgeld, kategorie: buchungskategorieUmbuchung);
      final mitNull = await buchung(buchungstypEinnahme, kontoId: 0, gegenkontoId: 0, betrag: 50);
      final aufTagesgeld = await buchung(buchungstypErstattung, kontoId: tagesgeld, betrag: 5);
      await zahlungAuf(null, betrag: 49);
      final zahlungTagesgeld = await zahlungAuf(tagesgeld, betrag: 30, zufluss: true);
      await importzeile(gegenkonto: gegenkontoKeines);
      await importzeile(gegenkonto: -1);
      final handwahl = await importzeile(gegenkonto: 7);
      final abgleichId = await abgleich(tagesgeld, 31);
      final laufId = await einlesevorgang(0);
      final verlaufId = await verlaufseintrag(tagesgeld);
      await stichwortMit(gegenkontoKeines);
      final stichwortId = await stichwortMit(tagesgeld);
      final ausgabeId = await ausgabeMit(tagesgeld);
      await ausgabeMit(null);
      final vertragId = await vertragMit(8);
      final positionId = await positionMit(tagesgeld);
      await positionMit(gegenkontoKeines);

      var bestand = await repo.ladeBestand();
      expect(
        bestand.konten.map((k) => (k.id, k.name, k.art, k.bestand, k.hauptkonto, k.position)),
        [
          (giro, 'Girokonto', kontoartGirokonto, true, true, 1),
          (tagesgeld, 'Tagesgeld Beispielbank', kontoartTagesgeld, false, false, 2),
        ],
      );
      expect(
        bestand.konten.map((k) => (k.anfangsstand, k.anfangsstandAm, k.geschlossenAm)),
        [(null, null, null), (1200.0, tag(1, 1), null)],
      );
      expect(
        {
          for (final v in bestand.kontoverweise)
            '${v.tabelle} ${v.id} ${v.eigenes ? 'eigen' : 'Verweis'}':
                (v.konto, v.eigenesKonto, v.typ),
        },
        {
          // Die Umbuchung nennt ihr Gegenkonto; NULL und 0 als Verweis fehlen.
          'buchungen $umbuchung Verweis': (tagesgeld, giro, buchungstypUmbuchungAbgang),
          // 0 an der eigenen Spalte steht da.
          'buchungen $mitNull eigen': (0, null, buchungstypEinnahme),
          'buchungen $aufTagesgeld eigen': (tagesgeld, null, buchungstypErstattung),
          'zahlungen $zahlungTagesgeld eigen': (tagesgeld, null, null),
          'importzeilen $handwahl Verweis': (7, giro, null),
          'kontoabgleiche $abgleichId eigen': (tagesgeld, null, null),
          'importlaeufe $laufId eigen': (0, null, null),
          'importverlauf $verlaufId eigen': (tagesgeld, null, null),
          'stichworte $stichwortId Verweis': (tagesgeld, null, null),
          'ausgaben $ausgabeId Verweis': (tagesgeld, null, null),
          'vertraege $vertragId Verweis': (8, null, null),
          'vermoegenspositionen $positionId Verweis': (tagesgeld, null, null),
        },
      );
      Pruefkontoverweis verweis(String tabelle, int id, {required bool eigenes}) => bestand
          .kontoverweise
          .singleWhere((v) => v.tabelle == tabelle && v.id == id && v.eigenes == eigenes);
      // Die Wirkung auf den Kontostand: mit Vorzeichen, nur an eigenen Zeilen.
      expect(verweis('buchungen', aufTagesgeld, eigenes: true).wirkung, closeTo(5, 0.001));
      expect(verweis('buchungen', mitNull, eigenes: true).wirkung, closeTo(50, 0.001));
      expect(verweis('zahlungen', zahlungTagesgeld, eigenes: true).wirkung, closeTo(30, 0.001));
      expect(verweis('buchungen', umbuchung, eigenes: false).wirkung, isNull);
      final zeile = verweis('buchungen', umbuchung, eigenes: false);
      expect(
        (zeile.bezeichnung, zeile.datum, zeile.betrag),
        ('$buchungstypUmbuchungAbgang 5', tag(10, 5), 100.0),
      );
      final lauf = verweis('importlaeufe', laufId, eigenes: true);
      expect((lauf.bezeichnung, lauf.datum), ('auszug.csv', tag(12, 1)));
      // Alle Buchungen und Zahlungen ohne Konto, auch die Umbuchung.
      expect(bestand.ohneKontoId.map((b) => b.datum), [tag(10, 5), tag(10, 5), tag(10, 7)]);
      expect(bestand.ohneKontoId.map((b) => b.wirkung), [
        closeTo(-20, 0.001),
        closeTo(-100, 0.001),
        closeTo(-49, 0.001),
      ]);

      // Ohne Konto aus der Umstellung gehört eine leere Spalte zu keinem Konto.
      await db.customStatement('UPDATE konten SET bestand = 0');
      bestand = await repo.ladeBestand();
      expect(verweis('buchungen', umbuchung, eigenes: false).eigenesKonto, isNull);
      expect(verweis('importzeilen', handwahl, eigenes: false).eigenesKonto, isNull);
    });

    test('die Kategorie vor dem Umstellen ist ein Träger, nur bei wirksamem Typ davor', () async {
      final umgestellt = await buchung(buchungstypUmbuchungZugang,
          kategorie: buchungskategorieUmbuchung,
          vorherTyp: buchungstypAusgabe,
          vorherKategorie: 'Blumen');
      await buchung(buchungstypUmbuchungZugang,
          kategorie: buchungskategorieUmbuchung,
          vorherTyp: buchungstypUmbuchungAbgang,
          vorherKategorie: 'Gibt es nicht');
      final einnahme = await buchung(buchungstypEinnahme,
          kategorie: 'Gehalt', vorherTyp: buchungstypEinnahme, vorherKategorie: 'Gehalt');

      final bestand = await repo.ladeBestand();
      expect(
        [
          for (final t in bestand.traeger)
            if (t.tabelle == Prueftabelle.buchungenVorher)
              (t.kennung, t.bezeichnung, t.kategorie, t.einnahme),
        ],
        [
          ('$umgestellt', '$buchungstypUmbuchungZugang 5', 'Blumen', false),
          ('$einnahme', '$buchungstypEinnahme 5', 'Gehalt', true),
        ],
      );

      final befund = (await repo.pruefe()).single;
      expect(
        (befund.art, befund.bezug, befund.einnahmen),
        (Befundart.kategorieFehlt, 'Blumen', false),
      );
      expect(
        befund.zeilen.map((z) => (z.tabelle, z.kennung)),
        [(Prueftabelle.buchungenVorher, '$umgestellt')],
      );
    });

    test('Konto aus der Umstellung festlegen lässt genau eines stehen', () async {
      final giro = await girokonto();
      final alltag = await konto('Giro Alltag', bestand: true);
      final befund = (await repo.pruefe()).single;
      expect(befund.art, Befundart.bestandskontoUngueltig);
      expect(ids(befund), [giro, alltag]);

      expect(await repo.bestandskontoFestlegen(alltag), 1);
      expect(
        {for (final k in await db.select(db.konten).get()) k.id: (k.bestand, k.hauptkonto)},
        {giro: (false, true), alltag: (true, false)},
      );
      expect(await repo.pruefe(), isEmpty);

      // Ein Konto, das es nicht mehr gibt, ändert nichts.
      expect(await repo.bestandskontoFestlegen(alltag + 100), 0);
      expect(
        {for (final k in await db.select(db.konten).get()) k.id: k.bestand},
        {giro: false, alltag: true},
      );
    });

    test('ohne jedes Konto legt die Abhilfe das Girokonto wieder an', () async {
      final ohneKonto = await buchung(buchungstypAusgabe);
      await db.delete(db.konten).go();
      final befund = (await repo.pruefe()).single;
      expect(befund.art, Befundart.bestandskontoUngueltig);
      expect(befund.zeilen, isEmpty);

      expect(await repo.bestandskontoAnlegen(), isTrue);
      final neu = await db.select(db.konten).getSingle();
      expect(
        (neu.name, neu.art, neu.bestand, neu.hauptkonto, neu.position),
        (bestandskontoName, kontoartGirokonto, true, true, 1),
      );
      // Die Buchung ohne Konto gehört sofort zum neuen Konto.
      expect(
        (await (db.select(db.buchungen)..where((b) => b.id.equals(ohneKonto))).getSingle())
            .kontoId,
        isNull,
      );
      expect(await repo.pruefe(), isEmpty);

      // Gibt es inzwischen ein Konto, legt sie keines an.
      expect(await repo.bestandskontoAnlegen(), isFalse);
      expect(await db.select(db.konten).get(), hasLength(1));
    });

    test('Bewegungen zuordnen schreibt nur, wo das Konto noch fehlt', () async {
      final giro = await girokonto();
      final tagesgeld = await konto('Tagesgeld Beispielbank', art: kontoartTagesgeld);
      await vertrag('Strom');
      final neun = await buchung(buchungstypAusgabe, kontoId: 9, gegenkontoId: tagesgeld);
      final null0 = await buchung(buchungstypAusgabe, kontoId: 0);
      final aufGiro = await buchung(buchungstypAusgabe, kontoId: giro);
      final ohne = await buchung(buchungstypAusgabe);
      final zahlung9 = await zahlungAuf(9);
      final zahlungGiro = await zahlungAuf(giro);
      final zeile9 = await importzeile(kontoId: 9);

      expect((await repo.pruefe()).map((b) => (b.art, b.bezug)), [
        (Befundart.bewegungOhneKonto, '0'),
        (Befundart.bewegungOhneKonto, '9'),
      ]);
      final vorher =
          await (db.select(db.buchungen)..where((b) => b.id.equals(neun))).getSingle();

      // Ein Konto, das es nicht gibt, ändert nichts.
      await expectLater(
        repo.bewegungenZuordnen(
          buchungen: [neun],
          zahlungen: const [],
          importzeilen: const [],
          kontoId: tagesgeld + 100,
        ),
        throwsA(isA<KontoFehlt>()),
      );

      expect(
        await repo.bewegungenZuordnen(
          buchungen: [neun, null0, aufGiro, ohne],
          zahlungen: [zahlung9, zahlungGiro],
          importzeilen: [zeile9],
          kontoId: tagesgeld,
        ),
        4,
      );
      expect(
        {for (final b in await db.select(db.buchungen).get()) b.id: b.kontoId},
        {neun: tagesgeld, null0: tagesgeld, aufGiro: giro, ohne: null},
      );
      expect(
        {for (final z in await db.select(db.zahlungen).get()) z.id: z.kontoId},
        {zahlung9: tagesgeld, zahlungGiro: giro},
      );
      expect((await db.select(db.importzeilen).getSingle()).kontoId, tagesgeld);
      // Keine andere Spalte ändert sich.
      final nachher =
          await (db.select(db.buchungen)..where((b) => b.id.equals(neun))).getSingle();
      expect(nachher.copyWith(kontoId: const Value(9)), vorher);
      expect(await repo.pruefe(), isEmpty);

      expect(
        await repo.bewegungenZuordnen(
          buchungen: [neun, null0],
          zahlungen: [zahlung9],
          importzeilen: [zeile9],
          kontoId: giro,
        ),
        0,
      );
    });

    group('Kontoverweise zuordnen und entfernen', () {
      // Je Tabelle: eine Zeile mit diesem Verweis anlegen und ihn lesen.
      final tabellen = <String, (Future<int> Function(int?), Future<int?> Function(int))>{
        Prueftabelle.buchungen: (
          (v) => buchung(buchungstypUmbuchungAbgang, kontoId: 1, gegenkontoId: v),
          (id) async =>
              (await (db.select(db.buchungen)..where((b) => b.id.equals(id))).getSingle())
                  .gegenkontoId,
        ),
        Prueftabelle.stichworte: (
          stichwortMit,
          (id) async =>
              (await (db.select(db.stichworte)..where((s) => s.id.equals(id))).getSingle())
                  .gegenkontoId,
        ),
        Prueftabelle.importzeilen: (
          (v) => importzeile(kontoId: 1, gegenkonto: v),
          (id) async =>
              (await (db.select(db.importzeilen)..where((i) => i.id.equals(id))).getSingle())
                  .gegenkontoManuell,
        ),
        Prueftabelle.ausgaben: (
          ausgabeMit,
          (id) async =>
              (await (db.select(db.ausgaben)..where((a) => a.id.equals(id))).getSingle())
                  .zielkontoId,
        ),
        Prueftabelle.vertraege: (
          vertragMit,
          (id) async =>
              (await (db.select(db.vertraege)..where((v) => v.id.equals(id))).getSingle())
                  .zielkontoId,
        ),
        Prueftabelle.vermoegenspositionen: (
          positionMit,
          (id) async => (await (db.select(db.vermoegenspositionen)
                    ..where((p) => p.id.equals(id)))
                  .getSingle())
              .kontoId,
        ),
      };

      for (final MapEntry(key: tabelle, value: (anlegen, lesen)) in tabellen.entries) {
        test(tabelle, () async {
          final giro = await girokonto();
          final tagesgeld = await konto('Tagesgeld Beispielbank', art: kontoartTagesgeld);
          final insLeere = await anlegen(9);
          final nochEine = await anlegen(9);
          final gueltig = await anlegen(giro);
          final ohne = await anlegen(null);
          final alle = [insLeere, nochEine, gueltig, ohne];

          await expectLater(
            repo.kontoverweiseZuordnen(tabelle, [insLeere], tagesgeld + 100),
            throwsA(isA<KontoFehlt>()),
          );
          expect(await lesen(insLeere), 9);

          expect(await repo.kontoverweiseZuordnen(tabelle, [insLeere, gueltig, ohne], tagesgeld),
              1);
          expect(await repo.kontoverweiseZuordnen(tabelle, [insLeere], giro), 0);
          expect(await repo.kontoverweiseEntfernen(tabelle, alle), 1);
          expect(await repo.kontoverweiseEntfernen(tabelle, alle), 0);
          expect(
            [for (final id in alle) await lesen(id)],
            [tagesgeld, null, giro, null],
          );
          // Die eigene Kontospalte bleibt.
          if (tabelle == Prueftabelle.buchungen) {
            expect(
              {for (final b in await db.select(db.buchungen).get()) b.kontoId},
              {1},
            );
          }
          if (tabelle == Prueftabelle.importzeilen) {
            expect(
              {for (final i in await db.select(db.importzeilen).get()) i.kontoId},
              {1},
            );
          }
        });
      }

      test('an der Handwahl gelten 0 und negative Werte als „keines“', () async {
        final keines = await importzeile(gegenkonto: gegenkontoKeines);
        final negativ = await importzeile(gegenkonto: -1);
        expect(await repo.kontoverweiseEntfernen(Prueftabelle.importzeilen, [keines, negativ]), 0);
        expect(
          {for (final i in await db.select(db.importzeilen).get()) i.id: i.gegenkontoManuell},
          {keines: gegenkontoKeines, negativ: -1},
        );
      });

      test('eine Tabelle ohne Kontoverweis', () {
        for (final tabelle in [Prueftabelle.zahlungen, Prueftabelle.konten, 'gibt_es_nicht']) {
          expect(() => repo.kontoverweiseZuordnen(tabelle, [1], 1), throwsArgumentError);
          expect(() => repo.kontoverweiseEntfernen(tabelle, [1]), throwsArgumentError);
        }
      });
    });

    test('Zeilen ohne Konto löschen – nur in der genannten Tabelle', () async {
      final giro = await girokonto();
      final abgleiche = [await abgleich(9, 1), await abgleich(0, 2), await abgleich(giro, 3)];
      final laeufe = [await einlesevorgang(9), await einlesevorgang(0), await einlesevorgang(giro)];
      final verlauf = [
        await verlaufseintrag(9),
        await verlaufseintrag(0),
        await verlaufseintrag(giro),
      ];
      expect((await repo.pruefe()).map((b) => (b.art, b.bezug, ids(b).length)), [
        (Befundart.kontozeileOhneKonto, Prueftabelle.kontoabgleiche, 2),
        (Befundart.kontozeileOhneKonto, Prueftabelle.importlaeufe, 2),
        (Befundart.kontozeileOhneKonto, Prueftabelle.importverlauf, 2),
      ]);

      // Dieselben Kennungen in einer anderen Tabelle bleiben stehen.
      expect(await repo.kontozeilenLoeschen(Prueftabelle.importlaeufe, laeufe), 2);
      expect(await repo.kontozeilenLoeschen(Prueftabelle.importlaeufe, laeufe), 0);
      expect([for (final a in await db.select(db.kontoabgleiche).get()) a.id], abgleiche);
      expect([for (final v in await db.select(db.importverlauf).get()) v.id], verlauf);
      expect([for (final l in await db.select(db.importlaeufe).get()) l.id], [laeufe.last]);

      expect(await repo.kontozeilenLoeschen(Prueftabelle.kontoabgleiche, abgleiche), 2);
      expect(await repo.kontozeilenLoeschen(Prueftabelle.importverlauf, verlauf), 2);
      expect([for (final a in await db.select(db.kontoabgleiche).get()) a.id], [abgleiche.last]);
      expect([for (final v in await db.select(db.importverlauf).get()) v.id], [verlauf.last]);
      expect(await repo.pruefe(), isEmpty);

      for (final tabelle in [Prueftabelle.buchungen, Prueftabelle.konten, 'gibt_es_nicht']) {
        expect(() => repo.kontozeilenLoeschen(tabelle, [1]), throwsArgumentError);
      }
    });

    test('Anfangsstand entfernen nur, solange er halb ist', () async {
      final giro = await girokonto();
      final nurDatum = await konto('Depot neu', anfangsstandAm: tag(10, 1));
      final nurBetrag = await konto('Sparplan', position: 3, anfangsstand: 250);
      final ganz =
          await konto('Giro Alltag', position: 4, anfangsstand: 0, anfangsstandAm: tag(1, 1));
      final leer = await konto('Tagesgeld Beispielbank', position: 5);
      final abgleichId = await abgleich(nurDatum, 31);
      expect((await repo.pruefe()).map((b) => (b.art, b.bezug)), [
        (Befundart.anfangsstandHalb, 'Depot neu'),
        (Befundart.anfangsstandHalb, 'Sparplan'),
      ]);

      expect(await repo.anfangsstandEntfernen(nurDatum), 1);
      expect(await repo.anfangsstandEntfernen(nurDatum), 0);
      expect(await repo.anfangsstandEntfernen(nurBetrag), 1);
      expect(await repo.anfangsstandEntfernen(ganz), 0);
      expect(await repo.anfangsstandEntfernen(leer), 0);
      expect(
        {
          for (final k in await db.select(db.konten).get())
            k.id: (k.anfangsstand, k.anfangsstandAm),
        },
        {
          giro: (null, null),
          nurDatum: (null, null),
          nurBetrag: (null, null),
          ganz: (0.0, tag(1, 1)),
          leer: (null, null),
        },
      );
      // Abgleiche bleiben.
      expect((await db.select(db.kontoabgleiche).getSingle()).id, abgleichId);
      expect(await repo.pruefe(), isEmpty);
    });

    test('Verknüpfung entfernen löst nur die übrigen genannten Positionen, die noch dieses Konto '
        'nennen; die erste behält es', () async {
      final giro = await girokonto();
      final tagesgeld = await konto('Tagesgeld Beispielbank', art: kontoartTagesgeld);
      final erste = await positionMit(tagesgeld);
      final zweite = await positionMit(tagesgeld);
      final dritte = await positionMit(tagesgeld);
      final andere = await positionMit(giro);
      final ohne = await positionMit(null);

      final befund = (await repo.pruefe()).single;
      expect(
        (befund.art, befund.bezug, befund.kontoId),
        (Befundart.kontoAnMehrerenPositionen, 'Tagesgeld Beispielbank', tagesgeld),
      );
      expect(ids(befund), [erste, zweite, dritte]);

      // Seit der Prüfung nennt die dritte ein anderes Konto: Sie bleibt dabei.
      await (db.update(db.vermoegenspositionen)..where((p) => p.id.equals(dritte)))
          .write(VermoegenspositionenCompanion(kontoId: Value(giro)));
      expect(
        await repo.verknuepfungenEntfernen([erste, zweite, dritte, andere, ohne], tagesgeld),
        1,
      );
      expect(await repo.verknuepfungenEntfernen([erste, zweite, dritte], tagesgeld), 0);
      expect(
        {
          for (final p in await db.select(db.vermoegenspositionen).get())
            p.id: (p.kontoId, p.bezeichnung, p.art, p.stand),
        },
        {
          erste: (tagesgeld, 'Tagesgeld', 'Tagesgeld', 1000.0),
          zweite: (null, 'Tagesgeld', 'Tagesgeld', 1000.0),
          dritte: (giro, 'Tagesgeld', 'Tagesgeld', 1000.0),
          andere: (giro, 'Tagesgeld', 'Tagesgeld', 1000.0),
          ohne: (null, 'Tagesgeld', 'Tagesgeld', 1000.0),
        },
      );
      // Jetzt hängt das Girokonto an zwei Positionen.
      expect(
        (await repo.pruefe()).map((b) => (b.art, b.bezug, ids(b).join(', '))),
        [(Befundart.kontoAnMehrerenPositionen, 'Girokonto', '$dritte, $andere')],
      );
    });

    test('Verknüpfung entfernen ändert nichts, wenn die erste Position das Konto nicht mehr '
        'nennt', () async {
      final giro = await girokonto();
      final tagesgeld = await konto('Tagesgeld Beispielbank', art: kontoartTagesgeld);
      final erste = await positionMit(tagesgeld);
      final zweite = await positionMit(tagesgeld);
      final dritte = await positionMit(tagesgeld);
      Future<List<int?>> verknuepft() async => [
            for (final id in [erste, zweite, dritte])
              (await (db.select(db.vermoegenspositionen)..where((p) => p.id.equals(id)))
                      .getSingle())
                  .kontoId,
          ];

      // Seit der Prüfung nennt die erste ein anderes Konto, dann keines: Das
      // Tagesgeld hinge sonst an keiner Position mehr.
      for (final neu in [giro, null]) {
        await (db.update(db.vermoegenspositionen)..where((p) => p.id.equals(erste)))
            .write(VermoegenspositionenCompanion(kontoId: Value(neu)));
        expect(await repo.verknuepfungenEntfernen([erste, zweite, dritte], tagesgeld), 0);
        expect(await verknuepft(), [neu, tagesgeld, tagesgeld]);
      }
      // Ohne Positionen geschieht nichts.
      expect(await repo.verknuepfungenEntfernen(const [], tagesgeld), 0);
      expect(await verknuepft(), [null, tagesgeld, tagesgeld]);
    });

    test('der Bestand kennt die Zielkonten der Ausgaben; eine geteilte Ausgabe mit '
        'verschiedenen Zielkonten bietet die Prüfung nicht an, mit gleichen schon', () async {
      final giro = await girokonto();
      final tagesgeld = await konto(
        'Tagesgeld Beispielbank',
        art: kontoartTagesgeld,
        anfangsstand: 0,
        anfangsstandAm: tag(1, 1),
      );
      Future<int> sparrate(DateTime beginn, DateTime? ende, int? zielkonto) =>
          db.into(db.ausgaben).insert(AusgabenCompanion.insert(
                bezeichnung: 'Bausparen',
                kategorie: 'Sonstiges',
                art: 'Fix',
                betrag: 100,
                intervall: 'monatlich',
                beginn: Value(beginn),
                ende: Value(ende),
                zielkontoId: Value(zielkonto),
              ));
      final erste = await sparrate(DateTime.utc(2025), DateTime.utc(2025, 12, 31), tagesgeld);
      final zweite = await sparrate(DateTime.utc(2026), null, giro);
      final ohne = await ausgabeMit(null);
      final keines = await ausgabeMit(gegenkontoKeines);

      final bestand = await repo.ladeBestand();
      expect(bestand.zielkontenAusgaben, {erste: tagesgeld, zweite: giro, keines: 0});
      expect(bestand.zielkontenAusgaben.containsKey(ohne), isFalse);
      // Das Zusammenführen lehnte diese Kette ab – also bietet die Prüfung sie nicht an.
      expect(await repo.pruefe(), isEmpty);
      final posten = PostenRepository(db);
      await expectLater(
        posten.zusammenfuehren(Postenart.ausgabe, [erste, zweite]),
        throwsA(isA<PostenketteGeaendert>()),
      );

      await (db.update(db.ausgaben)..where((a) => a.id.equals(zweite)))
          .write(AusgabenCompanion(zielkontoId: Value(tagesgeld)));
      final befund = (await repo.pruefe()).single;
      expect(befund.art, Befundart.postenGeteilt);
      expect(ids(befund), [erste, zweite]);
      expect(await posten.zusammenfuehren(Postenart.ausgabe, ids(befund)), 1);
      final bleibt = await (db.select(db.ausgaben)..where((a) => a.id.equals(erste))).getSingle();
      expect(bleibt.zielkontoId, tagesgeld);
    });

    test('als Erstattung führen lässt Buchungen mit Gegenkonto stehen', () async {
      final tagesgeld = await konto('Tagesgeld Beispielbank', art: kontoartTagesgeld);
      final mitKonto = await buchung(buchungstypEinnahme, gegenkontoId: tagesgeld);
      final mitNull = await buchung(buchungstypEinnahme, gegenkontoId: gegenkontoKeines);
      final ohne = await buchung(buchungstypEinnahme);

      expect(await repo.alsErstattungFuehren('Lebensmittel', [mitKonto, mitNull, ohne]), 2);
      expect(
        {for (final b in await db.select(db.buchungen).get()) b.id: (b.typ, b.kontoId)},
        {
          mitKonto: (buchungstypEinnahme, null),
          mitNull: (buchungstypErstattung, null),
          ohne: (buchungstypErstattung, null),
        },
      );
    });

    test('als Erstattung führen nimmt das eigene Konto als Gegenkonto mit', () async {
      final giro = await girokonto();
      final tagesgeld = await konto('Tagesgeld Beispielbank', art: kontoartTagesgeld);
      // Leere Kontospalte: das eigene Konto ist das aus der Umstellung.
      final ohneKonto = await buchung(buchungstypEinnahme, gegenkontoId: giro);
      final mitKonto = await buchung(buchungstypEinnahme,
          kontoId: tagesgeld, gegenkontoId: tagesgeld, tagImOktober: 6);
      // Gegenprobe: fremdes und unbekanntes Gegenkonto bleiben stehen.
      final fremd = await buchung(buchungstypEinnahme, gegenkontoId: tagesgeld, tagImOktober: 7);
      final fremdMitKonto = await buchung(buchungstypEinnahme,
          kontoId: tagesgeld, gegenkontoId: giro, tagImOktober: 8);
      final unbekannt = await buchung(buchungstypEinnahme, gegenkontoId: 99, tagImOktober: 9);

      final angebot = (await repo.pruefe())
          .where((b) => b.art == Befundart.einnahmeUnterAusgaben)
          .map((b) => (b.bezug, b.zeilen.map((z) => z.kennung).join(', ')));
      expect(angebot, [('Lebensmittel', '$ohneKonto, $mitKonto')]);

      expect(
        await repo.alsErstattungFuehren(
            'Lebensmittel', [ohneKonto, mitKonto, fremd, fremdMitKonto, unbekannt]),
        2,
      );
      expect(
        {
          for (final b in await db.select(db.buchungen).get())
            b.id: (b.typ, b.kontoId, b.gegenkontoId),
        },
        {
          ohneKonto: (buchungstypErstattung, null, giro),
          mitKonto: (buchungstypErstattung, tagesgeld, tagesgeld),
          fremd: (buchungstypEinnahme, null, tagesgeld),
          fremdMitKonto: (buchungstypEinnahme, tagesgeld, giro),
          unbekannt: (buchungstypEinnahme, null, 99),
        },
      );
    });
  });

  group('Steuerbelege zu Zahlungen ohne Ziel', () {
    /// Legt einen Beleg mit diesem Verweis an und liefert seine Nummer.
    Future<int> beleg({String? herkunft, int? buchung, int? zahlung}) =>
        db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: DateTime.utc(2027, 3, 12),
              beschreibung: 'Malerarbeiten',
              steuerkategorie: 'Handwerkerleistungen',
              betrag: 480,
              herkunft: Value(herkunft),
              buchungId: Value(buchung),
              zahlungId: Value(zahlung),
            ));

    /// Alle Belege nach Nummer.
    Future<Map<int, SteuerbelegZeile>> belege() async =>
        {for (final b in await db.select(db.steuerbelege).get()) b.id: b};

    /// Der Beleg [b], wie er ohne Verbindung aussieht: sonst Feld für Feld gleich.
    SteuerbelegZeile geloest(SteuerbelegZeile b) => b.copyWith(
          herkunft: const Value(null),
          buchungId: const Value(null),
          zahlungId: const Value(null),
        );

    test('Löschen löst nur, was es löscht; eine Zahlung mit neuem Vertrag behält ihren Beleg',
        () async {
      final geht = await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
      final bleibt = await zahlung(zahlungsartVertrag, 'Gas', tag(1, 16), 60);
      final gehtbeleg = await beleg(herkunft: belegherkunftZahlung, zahlung: geht);
      final bleibtbeleg = await beleg(herkunft: belegherkunftZahlung, zahlung: bleibt);
      final vorher = await belege();
      // Nach dem Befund ist der Vertrag wieder da.
      await vertrag('Gas');

      expect(await repo.zahlungenLoeschen([geht, bleibt]), 1);

      expect((await zahlungen()).keys, [bleibt]);
      expect(await belege(), {
        gehtbeleg: geloest(vorher[gehtbeleg]!),
        bleibtbeleg: vorher[bleibtbeleg]!,
      });
    });

    test('scheitert das Löschen mittendrin, bleiben alle Zahlungen und Belege', () async {
      final erste = await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
      final zweite = await zahlung(zahlungsartVertrag, 'Strom alt', tag(2, 15), 49);
      await beleg(herkunft: belegherkunftZahlung, zahlung: erste);
      await beleg(herkunft: belegherkunftZahlung, zahlung: zweite);
      final vorher = await belege();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE DELETE ON zahlungen '
          'WHEN OLD.id = $zweite '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(repo.zahlungenLoeschen([erste, zweite]), throwsA(anything));

      expect((await zahlungen()).keys, [erste, zweite]);
      expect(await belege(), vorher);
    });

    test('Zuordnen auf einen Vertrag lässt den Beleg verbunden', () async {
      await vertrag('Strom');
      final id = await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
      await beleg(herkunft: belegherkunftZahlung, zahlung: id);
      final vorher = await belege();

      expect(await repo.zahlungenZuordnen([id], kredit: false, name: 'Strom'), 1);

      expect(await belege(), vorher);
    });

    test('Zuordnen auf einen Kredit löst nur die Belege der geänderten Zahlungen', () async {
      await vertrag('Gas');
      await kredit('Auto');
      final geht = await zahlung(zahlungsartVertrag, 'Leasing', tag(1, 15), 200);
      final tilgung = await zahlung(zahlungsartSondertilgung, 'Weg', tag(1, 16), 500);
      final bleibt = await zahlung(zahlungsartVertrag, 'Gas', tag(1, 17), 60);
      final gehtbeleg = await beleg(herkunft: belegherkunftZahlung, zahlung: geht);
      final tilgungsbeleg = await beleg(herkunft: belegherkunftZahlung, zahlung: tilgung);
      final bleibtbeleg = await beleg(herkunft: belegherkunftZahlung, zahlung: bleibt);
      final vorher = await belege();

      expect(await repo.zahlungenZuordnen([geht, tilgung, bleibt], kredit: true, name: 'Auto'), 2);

      expect((await zahlungen())[bleibt], (zahlungsartVertrag, 'Gas', gezahltVonPerson1));
      expect(await belege(), {
        gehtbeleg: geloest(vorher[gehtbeleg]!),
        tilgungsbeleg: geloest(vorher[tilgungsbeleg]!),
        bleibtbeleg: vorher[bleibtbeleg]!,
      });
    });

    test('ein unlesbares Datum hält weder das Löschen noch das Zuordnen auf', () async {
      await kredit('Auto');
      final geht = await zahlung(zahlungsartVertrag, 'Strom alt', tag(1, 15), 49);
      final wechselt = await zahlung(zahlungsartVertrag, 'Leasing', tag(1, 16), 200);
      final belegnummern = [
        for (final id in [geht, wechselt]) await beleg(herkunft: belegherkunftZahlung, zahlung: id),
      ];
      final vorher = await belege();
      await db.customStatement("UPDATE zahlungen SET datum = ''");

      expect(await repo.zahlungenLoeschen([geht]), 1);
      expect(await repo.zahlungenZuordnen([wechselt], kredit: true, name: 'Auto'), 1);

      final uebrig = await db.customSelect('SELECT id, zuordnung FROM zahlungen').get();
      expect(uebrig.map((z) => z.data), [
        {'id': wechselt, 'zuordnung': 'Auto'},
      ]);
      expect(await belege(), {for (final id in belegnummern) id: geloest(vorher[id]!)});
    });

    test('fehlt der Kredit oder scheitert das Zuordnen, bleibt der Beleg verbunden', () async {
      final id = await zahlung(zahlungsartVertrag, 'Leasing', tag(1, 15), 200);
      await beleg(herkunft: belegherkunftZahlung, zahlung: id);
      final vorher = await belege();

      await expectLater(repo.zahlungenZuordnen([id], kredit: true, name: 'Auto'),
          throwsA(isA<ZahlungszielFehlt>()));
      expect(await belege(), vorher);

      await kredit('Auto');
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON zahlungen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      await expectLater(
          repo.zahlungenZuordnen([id], kredit: true, name: 'Auto'), throwsA(anything));
      expect((await zahlungen())[id], (zahlungsartVertrag, 'Leasing', gezahltVonPerson1));
      expect(await belege(), vorher);
    });
  });

  group('Wohnungen, Abrechnungen und Zähler', () {
    /// Eine Abrechnung über das ganze [jahr].
    Future<int> abrechnung(
      int id, {
      int jahr = 2025,
      int? wohnung = 1,
      int? nummer,
      int? berichtigt,
      double? ergebnis,
      bool festgehalten = false,
      DateTime? zugang,
    }) =>
        db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
              id: Value(id),
              von: Value(DateTime.utc(jahr)),
              bis: Value(DateTime.utc(jahr, 12, 31)),
              art: const Value('betriebskosten'),
              objektId: Value(wohnung),
              abrechnungNr: Value(nummer),
              berichtigtId: Value(berichtigt),
              ergebnisLautAbrechnung: Value(ergebnis),
              paragraf35aFestgehaltenAm: Value(festgehalten ? DateTime.utc(2026, 11, 20) : null),
              erhaltenAm: Value(zugang),
            ));

    Future<int> position(String kostenart, int? abrechnung) =>
        db.into(db.nebenkostenpositionen).insert(NebenkostenpositionenCompanion.insert(
              kostenart: kostenart,
              schluessel: 'Wohnfläche',
              kostenHaus: const Value(120),
              eckdatenId: Value(abrechnung),
            ));

    Future<int> beleg(double betrag, {int nummer = 1, int? jahr}) =>
        db.into(db.steuerbelege).insert(SteuerbelegeCompanion.insert(
              datum: DateTime.utc(2026, 11, 20),
              beschreibung: 'Haushaltsnahe Dienstleistungen',
              steuerkategorie: '§ 35a',
              betrag: betrag,
              herkunft: const Value(belegherkunftNebenkosten),
              nebenkostenNr: Value(nummer),
              zeitraumVon: Value(jahr == null ? null : DateTime.utc(jahr)),
              zeitraumBis: Value(jahr == null ? null : DateTime.utc(jahr, 12, 31)),
            ));

    Future<int> wohnung(String name, {bool haupt = false, int position = 2}) =>
        db.into(db.objekte).insert(ObjekteCompanion.insert(
              name: name,
              hauptwohnung: Value(haupt),
              position: Value(position),
            ));

    /// Alle Zeilen der Tabelle, Spalte für Spalte, nach ihrer id.
    Future<Map<int, Map<String, Object?>>> zeilen(String tabelle) async => {
          for (final z in await db.customSelect('SELECT * FROM $tabelle').get())
            z.data['id'] as int: z.data,
        };

    /// Führt [abhilfe] aus und erwartet, dass sich in [tabelle] genau die
    /// genannten Spalten geändert haben.
    Future<void> aendertNur(
      String tabelle,
      Future<Object> Function() abhilfe,
      Object ergebnis,
      Map<int, Map<String, Object?>> aenderungen,
    ) async {
      final vorher = await zeilen(tabelle);
      expect(await abhilfe(), ergebnis);
      expect(await zeilen(tabelle), {
        for (final MapEntry(key: id, value: zeile) in vorher.entries)
          id: {...zeile, ...?aenderungen[id]},
      });
    }

    /// Die Kennungen als ein Text: In einem Record verglichen sind zwei Listen nie
    /// gleich.
    String nummern(Befund b) => ids(b).join(', ');

    Future<List<Befundart>> arten() async => [for (final b in await repo.pruefe()) b.art];

    const eckdaten = Prueftabelle.nebenkosteneckdaten;

    test('eine neue Datenbank hat auch nach dem zweiten Öffnen eine Wohnung', () async {
      final ordner = Directory.systemTemp.createTempSync('finanzplanung-datenpruefung');
      addTearDown(() => ordner.deleteSync(recursive: true));
      final datei = File('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
      for (var i = 0; i < 2; i++) {
        final auf = AppDatenbank(NativeDatabase(datei));
        final pruefung = DatenpruefungRepository(auf);
        expect(await pruefung.pruefe(), isEmpty);
        expect((await pruefung.ladeBestand()).wohnungen, hasLength(1));
        await auf.close();
      }
    });

    test('was die Prüfung liest', () async {
      final z = await zaehler('Strom');
      await db.customStatement('UPDATE zaehler SET vertrag_id = 1, einnahme_id = 2 WHERE id = $z');
      final ferienhaus = await wohnung('Ferienhaus', position: 0);
      await db.customStatement(
        "UPDATE objekte SET beendet_am = '2026-01-31', selbst_bewohnt = 0 WHERE id = $ferienhaus",
      );
      await abrechnung(1, ergebnis: -90, zugang: DateTime.utc(2027, 2, 3), nummer: null);
      await abrechnung(2, nummer: 2, ergebnis: 12.5);
      await abrechnung(3, nummer: 3, zugang: DateTime.utc(2027, 2, 3), berichtigt: 2);
      await abrechnung(4, nummer: 4, festgehalten: true);
      await db.customStatement(
        "UPDATE $eckdaten SET wohnform = 'Eigentumswohnung', beschluss_am = '2027-05-20', "
        'ergebnis_laut_abrechnung = -90 WHERE id = 4',
      );
      await db.into(db.nebenkosteneckdaten).insert(NebenkosteneckdatenCompanion.insert(
            id: const Value(5),
            objektId: const Value(1),
            abrechnungNr: const Value(5),
          ));
      await db.customStatement("UPDATE $eckdaten SET wohnform = 'Eigentumswohnung' WHERE id = 5");

      final bestand = await repo.ladeBestand();
      expect(bestand.wohnungen, [
        (
          id: ferienhaus,
          name: 'Ferienhaus',
          hauptsaechlich: false,
          selbstBewohnt: false,
          beendet: true,
        ),
        (id: 1, name: 'Wohnung', hauptsaechlich: true, selbstBewohnt: true, beendet: false),
      ]);
      expect(bestand.abrechnungen.map((a) => (a.titel, a.zusatz)), [
        ('Betriebskosten 2025', 'Zugang 03.02.2027 · laut Abrechnung Nachzahlung 90,00\u00a0€'),
        ('Betriebskosten 2025', 'ohne Zugang · laut Abrechnung Guthaben 12,50\u00a0€'),
        ('Betriebskosten 2025', 'Zugang 03.02.2027 · ohne Betrag laut Abrechnung'),
        ('Hausgeldabrechnung 2025',
            'Beschluss 20.05.2027 · laut Abrechnung Nachschuss 90,00\u00a0€'),
        ('Hausgeldabrechnung ohne Zeitraum', 'ohne Beschluss und Betrag'),
      ]);
      // Eine leere Nummer heißt 1.
      expect(bestand.abrechnungen.map((a) => (a.nummer, a.berichtigt, a.festgehalten)), [
        (1, null, false),
        (2, null, false),
        (3, 2, false),
        (4, null, true),
        (5, null, false),
      ]);
      expect(bestand.abrechnungen.first.bis, DateTime.utc(2025, 12, 31));
      expect(bestand.zaehler.single.verbindungen, 2);
    });

    test('ein unlesbarer Wert gilt als leer und hält die Prüfung nicht auf', () async {
      await abrechnung(1, zugang: DateTime.utc(2027, 2, 3), ergebnis: -90);
      await db.customStatement(
        "UPDATE $eckdaten SET von = 'gestern', bis = '2025-13-01', erhalten_am = '2027-02', "
        "ergebnis_laut_abrechnung = 'viel', abrechnung_nr = 'x', berichtigt_id = 'y'",
      );
      final z = await zaehler('Strom');
      await db.customStatement(
        "UPDATE zaehler SET abrechnungsbeginn = '01.01.2027', stand_bei_beginn = 'x' "
        'WHERE id = $z',
      );
      await db.customStatement(
        "INSERT INTO zaehlerstaende (zaehler_id, datum, stand, neuer_stand) "
        "VALUES ($z, 'gestern', 1600, 5), ($z, '2026-12-31', 1600, 'neu')",
      );

      expect(await repo.pruefe(), isEmpty);
      final a = (await repo.ladeBestand()).abrechnungen.single;
      expect((a.titel, a.zusatz), ('Betriebskosten ohne Zeitraum', 'ohne Zugang und Betrag'));
      expect((a.von, a.bis, a.nummer, a.berichtigt), (null, null, 1, null));

      await db.customStatement("UPDATE objekte SET beendet_am = 'gestern'");
      expect((await repo.ladeBestand()).wohnungen.single.beendet, isFalse);
    });

    test('an Verträgen und Ausgaben ist eine unbekannte Wohnung kein Befund', () async {
      await vertrag('Strom');
      await db.into(db.ausgaben).insert(AusgabenCompanion.insert(
            bezeichnung: 'Hausrat',
            kategorie: 'Versicherungen',
            art: 'Fix',
            betrag: 10,
            intervall: 'monatlich',
          ));
      for (final wohnung in ['NULL', '77']) {
        await db.customStatement('UPDATE vertraege SET objekt_id = $wohnung');
        await db.customStatement('UPDATE ausgaben SET objekt_id = $wohnung');
        expect(await repo.pruefe(), isEmpty, reason: wohnung);
      }
    });

    test('die erste Wohnung entsteht nur, wenn es keine gibt', () async {
      expect(await repo.ersteWohnungAnlegen(), isFalse);
      await (db.delete(db.objekte)).go();
      expect(await arten(), [Befundart.wohnungUngueltig]);
      final gemeldet = db.select(db.objekte).watch();
      final namen = expectLater(
        gemeldet.map((w) => w.map((w) => w.name).toList()),
        emitsInOrder([
          <String>[],
          ['Wohnung'],
        ]),
      );
      await pumpEventQueue();
      expect(await repo.ersteWohnungAnlegen(), isTrue);
      await namen;
      expect(await arten(), isEmpty);
      expect(await repo.ersteWohnungAnlegen(), isFalse);
      expect(await db.select(db.objekte).get(), hasLength(1));
    });

    test('nur die gewählte Wohnung gilt danach als hauptsächlich bewohnt', () async {
      final ferienhaus = await wohnung('Ferienhaus', haupt: true);
      final dritte = await wohnung('Wohnung Lindenstraße');
      expect(await arten(), [Befundart.wohnungUngueltig]);
      expect(await repo.hauptsaechlicheWohnungFestlegen(99), 0);
      await aendertNur('objekte', () => repo.hauptsaechlicheWohnungFestlegen(ferienhaus), 1, {
        1: {'hauptwohnung': 0},
      });
      expect(await arten(), isEmpty);
      // Behoben: Auch eine andere Wahl ändert nichts mehr.
      await aendertNur('objekte', () => repo.hauptsaechlicheWohnungFestlegen(dritte), 0, {});
    });

    test('scheitert das Festlegen der Wohnung mittendrin, behalten alle ihr Merkmal', () async {
      final ferienhaus = await wohnung('Ferienhaus', haupt: true);
      // Da hat die andere ihr Merkmal in derselben Transaktion schon verloren.
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON objekte '
          "WHEN NEW.id = $ferienhaus BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      final vorher = await zeilen('objekte');
      await expectLater(repo.hauptsaechlicheWohnungFestlegen(ferienhaus), throwsA(anything));
      expect(await zeilen('objekte'), vorher);
    });

    test('nur Zähler und Abrechnungen ohne Wohnung bekommen die gewählte', () async {
      final strom = await zaehler('Strom');
      final gas = await zaehler('Gas');
      final wasser = await zaehler('Wasser');
      final ferienhaus = await wohnung('Ferienhaus');
      await db.customStatement('UPDATE zaehler SET objekt_id = NULL WHERE id = $gas');
      await db.customStatement('UPDATE zaehler SET objekt_id = 77 WHERE id = $wasser');
      await abrechnung(1, wohnung: null, nummer: 1);
      await abrechnung(2, wohnung: 77, jahr: 2026, nummer: 2);
      final befunde = await repo.pruefe();
      expect(befunde.map((b) => (b.bezug, nummern(b))), [
        (eckdaten, '1, 2'),
        (Prueftabelle.zaehler, '$gas, $wasser'),
      ]);

      await expectLater(
        repo.wohnungZuordnen(Prueftabelle.zaehler, [gas], wohnung: 77),
        throwsA(isA<WohnungFehlt>()),
      );
      await expectLater(
        repo.wohnungZuordnen(Prueftabelle.vertraege, [gas], wohnung: 1),
        throwsArgumentError,
      );
      await aendertNur(
        Prueftabelle.zaehler,
        () => repo.wohnungZuordnen(
          Prueftabelle.zaehler,
          [strom, gas, wasser],
          wohnung: ferienhaus,
        ),
        2,
        {
          gas: {'objekt_id': ferienhaus},
          wasser: {'objekt_id': ferienhaus},
        },
      );
      await aendertNur(eckdaten, () => repo.wohnungZuordnen(eckdaten, [1, 2], wohnung: 1), 2, {
        1: {'objekt_id': 1},
        2: {'objekt_id': 1},
      });
      expect(await arten(), isEmpty);
      expect(await repo.wohnungZuordnen(eckdaten, [1, 2], wohnung: ferienhaus), 0);
    });

    test('Kostenarten ohne Abrechnung lassen sich zuordnen und löschen', () async {
      await abrechnung(2, nummer: 2);
      final hat = await position('Aufzug', 2);
      final leer = await position('Müll', null);
      final erste = await position('Aufzug', 1);
      final fehlt = await position('Grundsteuer', 7);
      final weg = await position('Hauswart', 9);
      expect((await repo.pruefe()).map((b) => (b.bezug, nummern(b))), [
        ('7', '$fehlt'),
        ('9', '$weg'),
      ]);
      await expectLater(
        repo.positionenZuordnen([fehlt], abrechnung: 9),
        throwsA(isA<AbrechnungFehlt>()),
      );
      await abrechnung(3, jahr: 2026, nummer: 3);
      await aendertNur(
        Prueftabelle.nebenkostenpositionen,
        () => repo.positionenZuordnen([hat, leer, erste, fehlt], abrechnung: 3),
        1,
        {
          fehlt: {'eckdaten_id': 3},
        },
      );
      expect(await repo.positionenZuordnen([fehlt], abrechnung: 2), 0);
      // Was zur ersten Abrechnung zählt, bleibt – auch ohne deren Zeile.
      expect(await repo.positionenLoeschen([hat, leer, erste, weg]), 1);
      expect((await zeilen(Prueftabelle.nebenkostenpositionen)).keys, [hat, leer, erste, fehlt]);
      expect(await repo.positionenLoeschen([weg]), 0);
      expect(await arten(), isEmpty);
    });

    test('ohne Abrechnung bleiben die Kostenarten der ersten stehen', () async {
      final erste = await position('Grundsteuer', 1);
      final weg = await position('Hauswart', 9);
      final leer = await position('Müll', null);
      expect((await repo.pruefe()).map((b) => b.bezug), ['9']);
      expect(await repo.positionenLoeschen([erste, weg, leer]), 1);
      expect((await zeilen(Prueftabelle.nebenkostenpositionen)).keys, [erste, leer]);
    });

    test('scheitert das Zuordnen mittendrin, bleibt alles, wie es war', () async {
      await abrechnung(1, nummer: 1, wohnung: null);
      await abrechnung(2, jahr: 2026, nummer: 2, wohnung: null);
      await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON $eckdaten '
          "WHEN NEW.id = 2 BEGIN SELECT RAISE(ABORT, 'gestört'); END");
      final vorher = await zeilen(eckdaten);
      await expectLater(
          repo.wohnungZuordnen(eckdaten, [1, 2], wohnung: 1), throwsA(anything));
      expect(await zeilen(eckdaten), vorher);
    });

    group('Berichtigungen', () {
      Future<double> summe() async {
        final alle = await db.select(db.nebenkosteneckdaten).get();
        final zaehlend = zaehlendeAbrechnungen(
          alle.map((a) => (id: a.id, berichtigtId: a.berichtigtId)),
        );
        return [
          for (final a in alle)
            if (zaehlend.contains(a.id)) a.ergebnisLautAbrechnung!,
        ].fold<double>(0, (x, y) => x + y);
      }

      for (final (gilt, danach, aenderung) in [
        (3, -90.0, {3: {'berichtigt_id': 2}}),
        (2, -120.0, {2: {'berichtigt_id': 3}}),
      ]) {
        test('von zweien zu derselben zählt danach nur die gewählte: $gilt', () async {
          await abrechnung(1, nummer: 1, ergebnis: -300);
          await abrechnung(2, nummer: 2, berichtigt: 1, ergebnis: -120);
          await abrechnung(3, nummer: 3, berichtigt: 1, ergebnis: -90);
          final befund = (await repo.pruefe()).single;
          expect((befund.bezug, nummern(befund)), (Berichtigungslage.mehrfach, '2, 3'));
          expect(await summe(), -210);

          // Eine, die gar nicht zur Wahl stand, und eine veraltete Auswahl.
          expect(await repo.geltendeBerichtigungFestlegen([2, 3], gilt: 1), 0);
          expect(await repo.geltendeBerichtigungFestlegen([1, 2, 3], gilt: 3), 0);
          await aendertNur(
            eckdaten,
            () => repo.geltendeBerichtigungFestlegen([2, 3], gilt: gilt),
            1,
            aenderung,
          );
          expect(await summe(), danach);
          expect(await repo.pruefe(), isEmpty);
          expect(await repo.geltendeBerichtigungFestlegen([2, 3], gilt: gilt), 0);
        });
      }

      test('von dreien ändern sich zwei Verweise – beide oder keiner', () async {
        await abrechnung(1, nummer: 1, ergebnis: -300);
        await abrechnung(2, nummer: 2, berichtigt: 1, ergebnis: -120);
        await abrechnung(3, nummer: 3, berichtigt: 1, ergebnis: -90);
        await abrechnung(4, nummer: 4, berichtigt: 1, ergebnis: -60);
        final vorher = await zeilen(eckdaten);
        // Je einmal scheitert der eine und der andere Schreibvorgang.
        for (final id in [3, 4]) {
          await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON $eckdaten '
              "WHEN NEW.id = $id BEGIN SELECT RAISE(ABORT, 'gestört'); END");
          await expectLater(
            repo.geltendeBerichtigungFestlegen([2, 3, 4], gilt: 3),
            throwsA(anything),
          );
          expect(await zeilen(eckdaten), vorher);
          await db.customStatement('DROP TRIGGER stoerung');
        }
        await aendertNur(
          eckdaten,
          () => repo.geltendeBerichtigungFestlegen([2, 3, 4], gilt: 3),
          2,
          {
            4: {'berichtigt_id': 2},
            3: {'berichtigt_id': 4},
          },
        );
        expect(await summe(), -90);
        expect(await repo.pruefe(), isEmpty);
      });

      for (final (urspruenglich, zaehlt) in [(1, 2), (2, 1)]) {
        test('im Kreis ist danach die gewählte die ursprüngliche: $urspruenglich', () async {
          await abrechnung(1, nummer: 1, berichtigt: 2);
          await abrechnung(2, nummer: 2, berichtigt: 1);
          await abrechnung(3, nummer: 3, jahr: 2026);
          expect((await repo.pruefe()).single.bezug, Berichtigungslage.ring);
          expect(await repo.urspruenglicheFestlegen([1, 2, 3], urspruenglich: 1), 0);
          expect(await repo.urspruenglicheFestlegen([1, 2], urspruenglich: 3), 0);
          await aendertNur(
            eckdaten,
            () => repo.urspruenglicheFestlegen([1, 2], urspruenglich: urspruenglich),
            1,
            {
              urspruenglich: {'berichtigt_id': null},
            },
          );
          final alle = await db.select(db.nebenkosteneckdaten).get();
          expect(
            zaehlendeAbrechnungen(alle.map((a) => (id: a.id, berichtigtId: a.berichtigtId))),
            {zaehlt, 3},
          );
          expect(await repo.pruefe(), isEmpty);
          expect(await repo.urspruenglicheFestlegen([1, 2], urspruenglich: urspruenglich), 0);
        });
      }

      test('gelöst wird nur ein Verweis ins Leere oder auf sich selbst', () async {
        await abrechnung(1, nummer: 1, berichtigt: 1);
        await abrechnung(2, nummer: 2, berichtigt: 77);
        await abrechnung(3, nummer: 3, jahr: 2026);
        await abrechnung(4, nummer: 4, jahr: 2026, berichtigt: 3);
        for (final id in [1, 2]) {
          await aendertNur(eckdaten, () => repo.berichtigungLoesen(id), 1, {
            id: {'berichtigt_id': null},
          });
          expect(await repo.berichtigungLoesen(id), 0);
        }
        await aendertNur(eckdaten, () => repo.berichtigungLoesen(3), 0, {});
        await aendertNur(eckdaten, () => repo.berichtigungLoesen(4), 0, {});
        expect(await repo.pruefe(), isEmpty);
      });
    });

    group('Steuerbelege trennen', () {
      const steuerbelege = 'steuerbelege';

      Future<int> hoechste() async =>
          int.parse(await db.einstellung(Einstellung.nebenkostenHoechsteNr));

      test('die festgehaltene behält Nummer und Belege', () async {
        await abrechnung(1);
        await abrechnung(2, jahr: 2026, nummer: 1, festgehalten: true);
        await beleg(40);
        await beleg(10, nummer: 6);
        final befund = (await repo.pruefe()).single;
        expect((befund.art, nummern(befund)), (Befundart.steuernummerDoppelt, '1, 2'));
        expect(befund.abhilfen, {Abhilfe.trennen});

        final belegeVorher = await zeilen(steuerbelege);
        // Höher als jede vergebene, auch als die des Belegs ohne Abrechnung.
        await aendertNur(eckdaten, () => repo.steuernummernTrennen([1, 2]), 1, {
          1: {'abrechnung_nr': 7},
        });
        expect(await hoechste(), 7);
        expect(await zeilen(steuerbelege), belegeVorher);
        expect(await repo.pruefe(), isEmpty);
        expect(await repo.steuernummernTrennen([1, 2]), 0);
      });

      test('ohne festgehaltene behält die erste die Nummer', () async {
        await abrechnung(1, nummer: 1);
        await abrechnung(2, jahr: 2026, nummer: 1);
        await abrechnung(3, jahr: 2027, nummer: 1);
        // Eine veraltete Karte kennt die dritte noch nicht.
        expect(await repo.steuernummernTrennen([1, 2]), 0);
        await aendertNur(eckdaten, () => repo.steuernummernTrennen([1, 2, 3]), 2, {
          2: {'abrechnung_nr': 4},
          3: {'abrechnung_nr': 5},
        });
        expect(await repo.pruefe(), isEmpty);
      });

      test('zwei festgehaltene bekommen die Belege ihres Zeitraums', () async {
        await abrechnung(1, nummer: 1, festgehalten: true);
        await abrechnung(2, jahr: 2026, nummer: 1, festgehalten: true);
        final alt = await beleg(40, jahr: 2025);
        final neu = await beleg(60, jahr: 2026);
        final vorher = await zeilen(steuerbelege);
        await aendertNur(eckdaten, () => repo.steuernummernTrennen([1, 2]), 1, {
          2: {'abrechnung_nr': 3},
        });
        // Nur die Nummer des einen Belegs ist anders; die Summe bleibt 100 €.
        expect(await zeilen(steuerbelege), {
          alt: vorher[alt],
          neu: {...vorher[neu]!, 'nebenkosten_nr': 3},
        });
        expect((await belegeDerAbrechnung(db, 1)).map((b) => b.betrag), [40]);
        expect((await belegeDerAbrechnung(db, 3)).map((b) => b.betrag), [60]);
        expect(await repo.pruefe(), isEmpty);
      });

      test('unter dreien behält die erste festgehaltene die Nummer, nicht die erste', () async {
        await abrechnung(1, nummer: 1);
        await abrechnung(2, jahr: 2026, nummer: 1, festgehalten: true);
        await abrechnung(3, jahr: 2027, nummer: 1, festgehalten: true);
        final bleibt = await beleg(40, jahr: 2026);
        final geht = await beleg(60, jahr: 2027);
        await aendertNur(eckdaten, () => repo.steuernummernTrennen([1, 2, 3]), 2, {
          1: {'abrechnung_nr': 4},
          3: {'abrechnung_nr': 5},
        });
        final belege = await zeilen(steuerbelege);
        expect([for (final id in [bleibt, geht]) belege[id]!['nebenkosten_nr']], [1, 5]);
        expect(await repo.pruefe(), isEmpty);
      });

      test('sind die Belege nicht eindeutig, bleibt alles – bis beide gelöst sind', () async {
        await abrechnung(1, nummer: 1, festgehalten: true);
        await abrechnung(2, jahr: 2026, nummer: 1, festgehalten: true);
        await beleg(40, jahr: 2025);
        await beleg(60);
        expect((await repo.pruefe()).single.abhilfen, isEmpty);
        final belegeVorher = await zeilen(steuerbelege);
        final hoechsteVorher = await db.einstellung(Einstellung.nebenkostenHoechsteNr);
        await aendertNur(eckdaten, () => repo.steuernummernTrennen([1, 2]), 0, {});
        expect(await zeilen(steuerbelege), belegeVorher);
        expect(await db.einstellung(Einstellung.nebenkostenHoechsteNr), hoechsteVorher);

        final nebenkosten = NebenkostenRepository(db);
        await nebenkosten.loeseParagraf35a(1);
        await nebenkosten.loeseParagraf35a(2);
        expect((await repo.pruefe()).single.abhilfen, {Abhilfe.trennen});
      });

      test('scheitert es beim Beleg, behält auch die Abrechnung ihre Nummer', () async {
        await abrechnung(1, nummer: 1, festgehalten: true);
        await abrechnung(2, jahr: 2026, nummer: 1, festgehalten: true);
        await beleg(60, jahr: 2026);
        await db.customStatement('CREATE TRIGGER stoerung BEFORE UPDATE ON steuerbelege '
            "BEGIN SELECT RAISE(ABORT, 'gestört'); END");
        final vorher = await zeilen(eckdaten);
        final hoechsteVorher = await db.einstellung(Einstellung.nebenkostenHoechsteNr);
        await expectLater(repo.steuernummernTrennen([1, 2]), throwsA(anything));
        expect(await zeilen(eckdaten), vorher);
        expect(await db.einstellung(Einstellung.nebenkostenHoechsteNr), hoechsteVorher);
      });

      test('abgehakte Einwendungsfristen bleiben abgehakt', () async {
        await abrechnung(1, nummer: 1, zugang: DateTime.utc(2026, 10, 15));
        await abrechnung(2, jahr: 2026, nummer: 1, zugang: DateTime.utc(2027, 10, 20));
        final haken = ErledigteTermineRepository(db);
        for (final id in [1, 2]) {
          await haken.pruefungAbschliessen(
            eckdatenId: id,
            am: DateTime.utc(2027, 11, 1),
            bezeichnung: 'Einwendungsfrist',
          );
        }
        final vorher = await zeilen('erledigte_termine');
        expect(vorher, hasLength(2));

        expect(await repo.steuernummernTrennen([1, 2]), 1);

        expect(await zeilen('erledigte_termine'), vorher);
        for (final a in await db.select(db.nebenkosteneckdaten).get()) {
          final schluessel = schluesselDerPruefung(a)!;
          expect(schluessel.kennung, a.id == 1 ? '' : '2');
          expect(await haken.finde(schluessel), isNotNull);
        }
      });
    });

    group('Zählertausch', () {
      final silvester = DateTime.utc(2026, 12, 31);
      final neujahr = DateTime.utc(2027);

      test('nach dem Löschen der Folgeabrechnung gilt der alte Stand – gefunden und behoben',
          () async {
        final strom = await zaehler('Strom');
        await (db.update(db.zaehler)..where((z) => z.id.equals(strom))).write(ZaehlerCompanion(
          einheit: const Value('kWh'),
          abrechnungsbeginn: Value(DateTime.utc(2026)),
          standBeiBeginn: const Value(400),
        ));
        final zaehlerRepo = ZaehlerRepository(db);
        // Abgerechnet bis Silvester und danach bis Mai, erst dann der Tausch.
        await zaehlerRepo.speichereAbrechnung(
          zaehlerId: strom,
          von: DateTime.utc(2026),
          bis: silvester,
          anfangsstand: 400,
          endstand: 1600,
        );
        await zaehlerRepo.speichereAbrechnung(
          zaehlerId: strom,
          von: neujahr,
          bis: DateTime.utc(2027, 5, 1),
          anfangsstand: 1600,
          endstand: 2000,
        );
        final folge = (await db.select(db.zaehlerabrechnungen).get()).last.id;
        final ablesung = await (db.select(db.zaehlerstaende)
              ..where((s) => s.datum.equalsValue(silvester)))
            .getSingleOrNull();
        await zaehlerRepo.speichereStand(
          zaehlerId: strom,
          datum: silvester,
          stand: 1600,
          neuerStand: 5,
          id: ablesung?.id,
        );
        await zaehlerRepo.loescheAbrechnung(folge);

        final befund = (await repo.pruefe()).single;
        expect(befund.art, Befundart.standNachTausch);
        expect((befund.tausch!.befund.bisher, befund.tausch!.befund.richtig), (1600, 5));
        expect((befund.tausch!.beginn, befund.tausch!.einheit), (neujahr, 'kWh'));

        await aendertNur(
          Prueftabelle.zaehler,
          () => zaehlerRepo.stelleTauschRichtig(befund.tausch!.befund),
          true,
          {
            strom: {'stand_bei_beginn': 5.0},
          },
        );
        expect(await repo.pruefe(), isEmpty);
        expect(await zaehlerRepo.stelleTauschRichtig(befund.tausch!.befund), isFalse);
      });

      test('ein abgeschlossener Zähler wird mitgeprüft und lässt sich beheben', () async {
        final strom = await zaehler('Strom');
        await (db.update(db.zaehler)..where((z) => z.id.equals(strom))).write(ZaehlerCompanion(
          objektId: const Value(null),
          abrechnungsbeginn: Value(neujahr),
          standBeiBeginn: const Value(1600),
          abgeschlossenAm: Value(DateTime.utc(2027, 3)),
        ));
        await db.into(db.zaehlerstaende).insert(ZaehlerstaendeCompanion.insert(
              zaehlerId: strom,
              datum: silvester,
              stand: 1600,
              neuerStand: const Value(5),
            ));
        final befunde = await repo.pruefe();
        expect(befunde.map((b) => (b.art, nummern(b))), [
          (Befundart.wohnungFehlt, '$strom'),
          (Befundart.standNachTausch, '$strom'),
        ]);

        await aendertNur(
          Prueftabelle.zaehler,
          () => ZaehlerRepository(db).stelleTauschRichtig(befunde.last.tausch!.befund),
          true,
          {
            strom: {'stand_bei_beginn': 5.0},
          },
        );
        expect(await repo.wohnungZuordnen(Prueftabelle.zaehler, [strom], wohnung: 1), 1);
        expect(await repo.pruefe(), isEmpty);
      });

      /// Öffnet eine Kopie der Datenbank aus dem Stand 22, nachdem [vorher] sie
      /// in diesem Stand geändert hat, und prüft sie.
      Future<List<Befund>> umgestellt(List<String> vorher) async {
        final ordner = Directory.systemTemp.createTempSync('finanzplanung-datenpruefung');
        final datei = File('test/fixtures/schema/finanzplanung-v22.sqlite')
            .copySync('${ordner.path}${Platform.pathSeparator}finanzplanung.sqlite');
        // `setup` läuft vor der Umstellung.
        final auf = AppDatenbank(
          NativeDatabase(datei, setup: (roh) => vorher.forEach(roh.execute)),
        );
        try {
          return await DatenpruefungRepository(auf).pruefe();
        } finally {
          await auf.close();
          ordner.deleteSync(recursive: true);
        }
      }

      test('ein Tausch am Tag vor dem Beginn steht nach der Umstellung da', () async {
        final befund = (await umgestellt([
          'UPDATE zaehler SET abrechnungsbeginn = \'2027-01-01\', stand_bei_beginn = 1600 '
              'WHERE id = 1',
          'INSERT INTO zaehlerstaende (zaehler_id, datum, stand, notiz, neuer_stand) '
              "VALUES (1, '2026-12-31', 1600, '', 5)",
        ]))
            .single;
        expect((befund.art, befund.bezug), (Befundart.standNachTausch, 'Strom Haushalt'));
        expect(befund.tausch!.befund.richtig, 5);
      });

      test('Kostenarten ohne Eckdaten sind nach der Umstellung kein Befund', () async {
        expect(await umgestellt(['DELETE FROM nebenkosteneckdaten']), isEmpty);
      });
    });
  });
}
