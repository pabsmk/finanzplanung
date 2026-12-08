import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:finanzplanung/domain/datenpruefung/datenpruefung.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ui/mappe_daten.dart';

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

  Future<int> zaehler(String name) =>
      db.into(db.zaehler).insert(ZaehlerCompanion.insert(name: name, medium: 'Strom'));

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
      "INSERT INTO zaehler (name, medium, ist_vorrat) VALUES ('Strom', 'Strom', 7)",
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
      "INSERT INTO zaehler (name, medium, ist_vorrat) VALUES ('Strom', 'Strom', 7)",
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
}
