import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/datenpruefung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/kontoimport_repository.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungen_repository.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:finanzplanung/ui/haushaltsbuch/kontoimport_anbieter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;

  setUp(() => db = AppDatenbank(NativeDatabase.memory()));
  tearDown(() => db.close());

  /// Die gespeicherte Zeile [id] der Tabelle [tabelle] mit allen Spalten, wie
  /// sie in der Datei stehen.
  Future<Map<String, Object?>> roh(String tabelle, int id) async =>
      (await db.customSelect('SELECT * FROM $tabelle WHERE id = ?',
              variables: [Variable.withInt(id)]).getSingle())
          .data;

  /// Ein weiteres Konto; liefert seine id.
  Future<int> konto(String name, {String inhaber = gezahltVonGemeinsam}) =>
      db.into(db.konten).insert(KontenCompanion.insert(
            name: name,
            art: kontoartGemeinschaftskonto,
            inhaber: Value(inhaber),
          ));

  BuchungenCompanion buchung(String beschreibung, {double betrag = 42.5}) => BuchungenCompanion(
        datum: Value(DateTime.utc(2026, 11, 14)),
        beschreibung: Value(beschreibung),
        kategorie: const Value('Lebensmittel'),
        typ: const Value(buchungstypAusgabe),
        betrag: Value(betrag),
      );

  /// Eine Buchung, wie sie vor den Konten oder von anderswo in der Datei steht.
  Future<int> altbuchung({
    int? kontoId,
    String typ = buchungstypAusgabe,
    String kategorie = 'Lebensmittel',
  }) =>
      db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 10, 3),
            beschreibung: 'Wochenmarkt',
            kategorie: kategorie,
            typ: typ,
            betrag: 18.9,
            kontoId: Value(kontoId),
          ));

  Future<void> vertragAnlegen(String name) =>
      db.into(db.vertraege).insert(VertraegeCompanion.insert(
            name: name,
            kategorie: 'Energie',
            betrag: 95,
            intervall: 'monatlich',
          ));

  Future<void> kreditAnlegen(String name) =>
      db.into(db.kredite).insert(KrediteCompanion.insert(
            name: name,
            kreditsumme: 18000,
            zinssatz: 0.049,
            laufzeitMonate: 60,
            ersteRate: DateTime.utc(2024, 4, 15),
          ));

  Future<List<ZahlungZeile>> zahlungen() =>
      (db.select(db.zahlungen)..orderBy([(z) => OrderingTerm(expression: z.id)])).get();

  Future<List<BuchungZeile>> buchungen() =>
      (db.select(db.buchungen)..orderBy([(b) => OrderingTerm(expression: b.id)])).get();

  /// Übernimmt aus dem Kontoimport – an genau dieser einen Stelle.
  Future<void> uebernimm(List<Uebernahme> zeilen) =>
      KontoimportRepository(db).uebernehmen(zeilen, verarbeitetAm: DateTime.utc(2026, 12, 13));

  group('eine neu angelegte Buchung', () {
    test('steht ohne Konto beim Konto aus der Umstellung, sonst beim übergebenen', () async {
      final repo = BuchungenRepository(db);
      await repo.speichern(buchung('Supermarkt'));
      await repo.speichern(buchung('Bäckerei'), kontoId: 7);
      // Ein Konto in den Daten zählt nicht.
      await repo.speichern(buchung('Markt').copyWith(kontoId: const Value(9)));

      expect([for (final b in await buchungen()) (b.beschreibung, b.kontoId)], [
        ('Supermarkt', 1),
        ('Bäckerei', 7),
        ('Markt', 1),
      ]);
    });
  });

  group('eine geänderte Buchung', () {
    test('eine alte Zeile ohne Konto bekommt das Konto aus der Umstellung', () async {
      final id = await altbuchung();
      await BuchungenRepository(db).speichern(buchung('Wochenmarkt', betrag: 20), id: id);

      final zeile = (await buchungen()).single;
      expect((zeile.betrag, zeile.kontoId), (20, 1));
    });

    test('eine Zeile mit Konto behält es, ein übergebenes Konto gilt', () async {
      final id = await altbuchung(kontoId: 7);
      final repo = BuchungenRepository(db);

      await repo.speichern(buchung('Wochenmarkt').copyWith(kontoId: const Value(9)), id: id);
      expect((await buchungen()).single.kontoId, 7);

      await repo.speichern(buchung('Wochenmarkt'), id: id, kontoId: 3);
      expect((await buchungen()).single.kontoId, 3);
    });

    test('eine Buchung, die es nicht gibt, ändert nichts und wirft nicht', () async {
      final id = await altbuchung(kontoId: 7);
      final vorher = await buchungen();

      await BuchungenRepository(db).speichern(buchung('Neu'), id: id + 1);

      expect(await buchungen(), vorher);
    });
  });

  group('eine erfasste Zahlung', () {
    test('auf einen Vertrag steht beim Konto aus der Umstellung oder beim übergebenen',
        () async {
      await vertragAnlegen('Strom');
      final gemeinsam = await konto('Gemeinschaftskonto');
      final repo = VertraegeRepository(db);

      await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      await repo.zahlungErfassen(
          vertrag: 'Strom', datum: DateTime.utc(2026, 12, 2), betrag: 95, kontoId: gemeinsam);

      expect([for (final z in await zahlungen()) (z.kontoId, z.gezahltVon, z.zufluss)], [
        (1, gezahltVonGemeinsam, null),
        (gemeinsam, gezahltVonGemeinsam, null),
      ]);
    });

    test('auf einen Kredit steht beim Konto aus der Umstellung oder beim übergebenen',
        () async {
      await kreditAnlegen('Autokredit');
      final gemeinsam = await konto('Gemeinschaftskonto');
      final repo = KrediteRepository(db);

      await repo.zahlungErfassen(
        kredit: 'Autokredit',
        datum: DateTime.utc(2026, 11, 15),
        betrag: 338.86,
        sondertilgung: false,
        gezahltVon: gezahltVonPerson1,
      );
      await repo.zahlungErfassen(
        kredit: 'Autokredit',
        datum: DateTime.utc(2026, 12, 15),
        betrag: 1000,
        sondertilgung: true,
        kontoId: gemeinsam,
      );

      expect([for (final z in await zahlungen()) (z.kontoId, z.gezahltVon, z.zufluss)], [
        (1, gezahltVonPerson1, null),
        (gemeinsam, gezahltVonGemeinsam, null),
      ]);
    });

    test('behält beim Ändern ihr Konto, ihren Zufluss und den Zahler', () async {
      await vertragAnlegen('Strom');
      final id = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 2),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Strom',
            betrag: 40,
            gezahltVon: const Value(gezahltVonPerson2),
            zufluss: const Value(true),
          ));
      final repo = ZahlungenRepository(db);
      Future<void> aendern({int? kontoId}) => repo.aendern(
            id,
            kredit: false,
            zuordnung: 'Strom',
            zahlungsart: zahlungsartVertrag,
            datum: DateTime.utc(2026, 11, 3),
            betrag: 41,
            notiz: 'Gutschrift',
            kontoId: kontoId,
          );

      await aendern();
      var zeile = (await zahlungen()).single;
      expect((zeile.kontoId, zeile.zufluss, zeile.gezahltVon, zeile.betrag),
          (1, true, gezahltVonPerson2, 41));

      await aendern(kontoId: 3);
      zeile = (await zahlungen()).single;
      expect((zeile.kontoId, zeile.zufluss, zeile.gezahltVon), (3, true, gezahltVonPerson2));

      await aendern();
      expect((await zahlungen()).single.kontoId, 3);
    });
  });

  group('ohne Konto aus der Umstellung', () {
    test('bleibt die Kontospalte neuer Zeilen leer, und nichts scheitert', () async {
      await vertragAnlegen('Strom');
      await kreditAnlegen('Autokredit');
      await db.customStatement('DELETE FROM konten');

      await BuchungenRepository(db).speichern(buchung('Supermarkt'));
      await VertraegeRepository(db)
          .zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      await KrediteRepository(db).zahlungErfassen(
        kredit: 'Autokredit',
        datum: DateTime.utc(2026, 11, 15),
        betrag: 338.86,
        sondertilgung: false,
      );

      expect((await buchungen()).single.kontoId, isNull);
      expect([for (final z in await zahlungen()) z.kontoId], [null, null]);
    });

    test('behält eine geänderte Zeile, was in ihrer Kontospalte steht', () async {
      await vertragAnlegen('Strom');
      final leer = await altbuchung();
      final mitKonto = await altbuchung(kontoId: 7);
      final zahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 2),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Strom',
            betrag: 95,
          ));
      await db.customStatement('DELETE FROM konten');

      final repo = BuchungenRepository(db);
      await repo.speichern(buchung('Wochenmarkt'), id: leer);
      await repo.speichern(buchung('Wochenmarkt'), id: mitKonto);
      await ZahlungenRepository(db).aendern(
        zahlung,
        kredit: false,
        zuordnung: 'Strom',
        zahlungsart: zahlungsartVertrag,
        datum: DateTime.utc(2026, 11, 2),
        betrag: 96,
        notiz: '',
      );

      expect([for (final b in await buchungen()) b.kontoId], [null, 7]);
      expect((await zahlungen()).single.kontoId, isNull);
    });

    test('hilft auch ein Hauptkonto nicht aus', () async {
      await vertragAnlegen('Strom');
      await kreditAnlegen('Autokredit');
      final alt = await altbuchung();
      await db.customStatement('UPDATE konten SET bestand = 0');

      final repo = BuchungenRepository(db);
      await repo.speichern(buchung('Supermarkt'));
      await repo.speichern(buchung('Wochenmarkt'), id: alt);
      await VertraegeRepository(db)
          .zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      await KrediteRepository(db).zahlungErfassen(
        kredit: 'Autokredit',
        datum: DateTime.utc(2026, 11, 15),
        betrag: 338.86,
        sondertilgung: false,
      );

      expect((await db.select(db.konten).get()).single.hauptkonto, isTrue);
      expect([for (final b in await buchungen()) b.kontoId], [null, null]);
      expect([for (final z in await zahlungen()) z.kontoId], [null, null]);
    });
  });

  group('das Konto aus der Umstellung gilt, nicht das Hauptkonto', () {
    /// Macht ein neues Konto zum Konto aus der Umstellung; das Hauptkonto
    /// bleibt das Konto mit der id 1. Liefert die id des neuen Kontos.
    Future<int> bestandAnderswo() async {
      final bestand = await konto('Girokonto Alltag');
      await db.customStatement(
        'UPDATE konten SET bestand = (id = ?), hauptkonto = (id <> ?)',
        [bestand, bestand],
      );
      final konten = await db.select(db.konten).get();
      expect([for (final k in konten) (k.id, k.bestand, k.hauptkonto)], [
        (1, false, true),
        (bestand, true, false),
      ]);
      return bestand;
    }

    test('für neue Buchungen und Zahlungen', () async {
      await vertragAnlegen('Strom');
      await kreditAnlegen('Autokredit');
      final bestand = await bestandAnderswo();

      await BuchungenRepository(db).speichern(buchung('Supermarkt'));
      await VertraegeRepository(db)
          .zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
      await KrediteRepository(db).zahlungErfassen(
        kredit: 'Autokredit',
        datum: DateTime.utc(2026, 11, 15),
        betrag: 338.86,
        sondertilgung: false,
      );

      expect((await buchungen()).single.kontoId, bestand);
      expect([for (final z in await zahlungen()) z.kontoId], [bestand, bestand]);
    });

    test('für geänderte alte Zeilen ohne Konto', () async {
      await vertragAnlegen('Strom');
      final alt = await altbuchung();
      final zahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 2),
            zahlungsart: zahlungsartVertrag,
            zuordnung: 'Strom',
            betrag: 95,
          ));
      final bestand = await bestandAnderswo();

      await BuchungenRepository(db).speichern(buchung('Wochenmarkt'), id: alt);
      await ZahlungenRepository(db).aendern(
        zahlung,
        kredit: false,
        zuordnung: 'Strom',
        zahlungsart: zahlungsartVertrag,
        datum: DateTime.utc(2026, 11, 2),
        betrag: 96,
        notiz: '',
      );

      expect((await buchungen()).single.kontoId, bestand);
      expect((await zahlungen()).single.kontoId, bestand);
    });
  });

  group('aus dem Kontoimport übernommen', () {
    /// Eine Zeile der Importliste beim Konto [kontoId]; liefert ihre id.
    Future<int> importzeile(double betrag, {int? kontoId}) =>
        db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
              buchungstag: DateTime.utc(2026, 11, 20),
              verwendungszweck: 'Umsatz $betrag',
              betrag: betrag,
              kontoId: Value(kontoId),
            ));

    Umsatz umsatz(double betrag) =>
        Umsatz(buchungstag: DateTime.utc(2026, 11, 20), text: 'Umsatz $betrag', betrag: betrag);

    test('trägt die Buchung das Konto der Zeile und kein Gegenkonto, die Zahlung dazu den '
        'Inhaber und bei einem Eingang den Zufluss', () async {
      await vertragAnlegen('Strom');
      final tagesgeld = await konto('Tagesgeld Person 2', inhaber: gezahltVonPerson2);
      final einkauf = await importzeile(-23.5, kontoId: tagesgeld);
      final gutschrift = await importzeile(30, kontoId: tagesgeld);
      final abbuchung = await importzeile(-95, kontoId: tagesgeld);
      const strom = (zahlungsart: zahlungsartVertrag, name: 'Strom');

      await uebernimm([
        uebernahmeAus(
          importId: einkauf,
          umsatz: umsatz(-23.5),
          kategorie: 'Lebensmittel',
          ziel: Importziel.haushaltsbuch,
          typ: buchungstypAusgabe,
          kontoId: tagesgeld,
          gegenkontoId: null,
          gezahltVon: gezahltVonPerson2,
        ),
        for (final (id, betrag) in [(gutschrift, 30.0), (abbuchung, -95.0)])
          uebernahmeAus(
            importId: id,
            umsatz: umsatz(betrag),
            kategorie: 'Energie',
            ziel: Importziel.zahlungen,
            typ: null,
            zuordnung: strom,
            kontoId: tagesgeld,
            gegenkontoId: null,
            gezahltVon: gezahltVonPerson2,
          ),
      ]);

      final b = (await buchungen()).single;
      final roheBuchung = await roh('buchungen', b.id);
      expect((roheBuchung['konto_id'], roheBuchung['gegenkonto_id']), (tagesgeld, null));
      expect([for (final z in await zahlungen()) (z.betrag, z.kontoId, z.gezahltVon, z.zufluss)], [
        (30, tagesgeld, gezahltVonPerson2, true),
        (95, tagesgeld, gezahltVonPerson2, null),
      ]);
      expect(await db.select(db.importzeilen).get(), isEmpty);
    });
  });

  group('Sammeländerungen lassen die Kontospalten stehen', () {
    test('Kategorie umbenennen', () async {
      final mitKonto = await altbuchung(kontoId: 3);
      final ohneKonto = await altbuchung();
      await db.customStatement('UPDATE buchungen SET gegenkonto_id = 2');
      final import = await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 11, 20),
            verwendungszweck: 'Wochenmarkt',
            betrag: -18.9,
            kategorieManuell: const Value('Lebensmittel'),
            kontoId: const Value(3),
            gegenkontoManuell: const Value(gegenkontoKeines),
            importlaufId: const Value(4),
          ));

      await EinstellungenRepository(db)
          .listenwertUmbenennen(Listen.kategorienAusgaben, 'Lebensmittel', 'Essen');

      final a = await roh('buchungen', mitKonto);
      final b = await roh('buchungen', ohneKonto);
      expect((a['kategorie'], a['konto_id'], a['gegenkonto_id']), ('Essen', 3, 2));
      expect((b['kategorie'], b['konto_id'], b['gegenkonto_id']), ('Essen', null, 2));
      final i = await roh('importzeilen', import);
      expect(
        (i['kategorie_manuell'], i['konto_id'], i['gegenkonto_manuell'], i['importlauf_id']),
        ('Essen', 3, gegenkontoKeines, 4),
      );
    });

    test('Kredit umbenennen', () async {
      await kreditAnlegen('Autokredit');
      final kredit = (await db.select(db.kredite).get()).single;
      final zahlung = await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: DateTime.utc(2026, 11, 15),
            zahlungsart: zahlungsartKreditrate,
            zuordnung: 'Autokredit',
            betrag: 150,
            kontoId: const Value(3),
            zufluss: const Value(true),
          ));
      final import = await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 12, 8),
            verwendungszweck: 'Rate Autokredit',
            betrag: -338.86,
            zahlungsart: const Value(zahlungsartKreditrate),
            zuordnung: const Value('Autokredit'),
            kontoId: const Value(3),
            gegenkontoManuell: const Value(2),
            importlaufId: const Value(4),
          ));

      await KrediteRepository(db).speichern(
        KrediteCompanion(
          name: const Value('Kredit fürs Auto'),
          kreditsumme: const Value(18000),
          zinssatz: const Value(0.049),
          laufzeitMonate: const Value(60),
          ersteRate: Value(DateTime.utc(2024, 4, 15)),
        ),
        bisher: kredit,
      );

      final z = await roh('zahlungen', zahlung);
      expect((z['zuordnung'], z['konto_id'], z['zufluss']), ('Kredit fürs Auto', 3, 1));
      final i = await roh('importzeilen', import);
      expect(
        (i['zuordnung'], i['konto_id'], i['gegenkonto_manuell'], i['importlauf_id']),
        ('Kredit fürs Auto', 3, 2, 4),
      );
    });

    test('als Erstattung führen', () async {
      final mitKonto = await altbuchung(typ: buchungstypEinnahme, kontoId: 3);
      final ohneKonto = await altbuchung(typ: buchungstypEinnahme);

      final repo = DatenpruefungRepository(db);
      expect(await repo.alsErstattungFuehren('Lebensmittel', [mitKonto, ohneKonto]), 2);

      final a = await roh('buchungen', mitKonto);
      final b = await roh('buchungen', ohneKonto);
      expect((a['typ'], a['konto_id'], a['gegenkonto_id']), (buchungstypErstattung, 3, null));
      expect((b['typ'], b['konto_id'], b['gegenkonto_id']), (buchungstypErstattung, null, null));
    });
  });

  group('Schreiber lassen neue Spalten stehen', () {
    test('Posten ändern behält das Zielkonto', () async {
      final repo = PostenRepository(db);
      await repo.speichern(const Posten(
        art: Postenart.ausgabe,
        bezeichnung: 'Sparrate',
        kategorie: 'Wohnen',
        kostenart: 'Fix',
        betrag: 200,
        intervall: 'monatlich',
      ));
      final id = (await db.select(db.ausgaben).get()).single.id;
      await db.customStatement('UPDATE ausgaben SET zielkonto_id = 2');

      await repo.speichern(Posten(
        id: id,
        art: Postenart.ausgabe,
        bezeichnung: 'Sparrate Tagesgeld',
        kategorie: 'Wohnen',
        kostenart: 'Fix',
        betrag: 250,
        intervall: 'monatlich',
      ));

      final a = await roh('ausgaben', id);
      expect((a['bezeichnung'], a['betrag'], a['zielkonto_id']), ('Sparrate Tagesgeld', 250.0, 2));
    });

    test('Vertrag ändern und Frist abhaken behalten das Zielkonto', () async {
      await vertragAnlegen('Strom');
      await db.customStatement('UPDATE vertraege SET zielkonto_id = 2');
      final vertrag = (await db.select(db.vertraege).get()).single;
      final repo = VertraegeRepository(db);

      await repo.speichern(
        const VertraegeCompanion(
          name: Value('Strom'),
          kategorie: Value('Energie'),
          betrag: Value(99),
          intervall: Value('monatlich'),
        ),
        bisher: vertrag,
      );
      await repo.fristGeprueftSetzen(vertrag.id, DateTime.utc(2027, 3, 31));

      final v = await roh('vertraege', vertrag.id);
      expect((v['betrag'], v['frist_geprueft_bis'], v['zielkonto_id']), (99.0, '2027-03-31', 2));
    });

    test('Vermögensposition ändern behält das Konto', () async {
      final repo = VermoegenRepository(db);
      await repo.speicherePosition(VermoegenspositionenCompanion.insert(
        bezeichnung: 'Tagesgeld',
        art: 'Tagesgeld',
        stand: 5000,
      ));
      final id = (await db.select(db.vermoegenspositionen).get()).single.id;
      await db.customStatement('UPDATE vermoegenspositionen SET konto_id = 2');

      await repo.speicherePosition(
        const VermoegenspositionenCompanion(stand: Value(5501.25)),
        id: id,
      );

      final p = await roh('vermoegenspositionen', id);
      expect((p['stand'], p['konto_id']), (5501.25, 2));
    });

    test('eine Importzeile ändern behält Konto, Gegenkonto und Einlesevorgang', () async {
      final id = await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 11, 20),
            verwendungszweck: 'Übertrag vom Girokonto',
            betrag: 500,
            kontoId: const Value(2),
            gegenkontoManuell: const Value(1),
            importlaufId: const Value(4),
          ));

      await KontoimportRepository(db).zeileAendern(
        id,
        const ImportzeilenCompanion(kategorieManuell: Value('Sonstiges')),
      );

      final i = await roh('importzeilen', id);
      expect(
        (i['kategorie_manuell'], i['konto_id'], i['gegenkonto_manuell'], i['importlauf_id']),
        ('Sonstiges', 2, 1, 4),
      );
    });

    test('Kategorie der Einnahmen umbenennen behält Konto und Gegenkonto der Buchung', () async {
      final id = await altbuchung(typ: buchungstypEinnahme, kategorie: 'Mieteinnahmen');
      await db.customStatement('UPDATE buchungen SET konto_id = 3, gegenkonto_id = 2');

      await EinstellungenRepository(db)
          .listenwertUmbenennen(Listen.kategorienEinnahmen, 'Mieteinnahmen', 'Vermietung');

      final b = await roh('buchungen', id);
      expect((b['kategorie'], b['konto_id'], b['gegenkonto_id']), ('Vermietung', 3, 2));
    });

    test('Ergebnis eintragen und aus dem Ist neu berechnen behalten die Quelle des Kontostands',
        () async {
      await db.into(db.jahre).insert(JahreCompanion.insert(
            jahr: const Value(2025),
            einnahmen: 70000,
            ausgaben: 45000,
            gesamtvermoegen: 40000,
            schulden: 5000,
          ));
      await db.customStatement("UPDATE jahre SET kontostand_quelle = 'konten'");
      final repo = JahresabschlussRepository(db);

      await repo.ergebnisEintragen(jahr: 2025, art: Ergebnisart.steuer, betrag: 820);
      await repo.ausIstNeuBerechnen(
        2025,
        ist: const Istjahr(
            jahr: 2025, monate: [], einnahmen: 71000, ausgaben: 46000, istMonate: 12),
      );

      final zeile = (await db.select(db.jahre).get()).single;
      expect((zeile.steuerErgebnis, zeile.einnahmen, zeile.kontostandQuelle),
          (820, 71000, 'konten'));
    });
  });

  group('jeder Schreiber am Stichwort lässt Gegenkonto und Merkmale stehen', () {
    /// Ein Stichwort mit gesetztem Gegenkonto und beiden Merkmalen, die nur
    /// in der Datei gesetzt werden; liefert seine id.
    Future<int> stichwort(
      String text, {
      String kategorie = 'Sonstiges',
      String? zahlungsart,
      String? zuordnung,
    }) async {
      final position = (await db.select(db.stichworte).get()).length + 1;
      final id = await db.into(db.stichworte).insert(StichworteCompanion.insert(
            position: position,
            stichwort: text,
            kategorie: kategorie,
            zahlungsart: Value(zahlungsart),
            zuordnung: Value(zuordnung),
          ));
      await db.customStatement(
        'UPDATE stichworte SET gegenkonto_id = 2, nur_text = 1, kein_uebertrag = 1 WHERE id = ?',
        [id],
      );
      return id;
    }

    /// Gegenkonto und die beiden Merkmale des Stichworts [id].
    Future<(Object?, Object?, Object?)> merkmale(int id) async {
      final s = await roh('stichworte', id);
      return (s['gegenkonto_id'], s['nur_text'], s['kein_uebertrag']);
    }

    const gesetzt = (2, 1, 1);

    test('ein Stichwort ändern', () async {
      final id = await stichwort('Gutschrift Treuebonus');

      await KontoimportRepository(db).stichwortSpeichern(
        id: id,
        stichwort: 'Gutschrift Kundenbonus',
        kategorie: 'Lebensmittel',
        ziel: 'Haushaltsbuch',
        // So reicht der Stichwortdialog die gespeicherten Werte durch.
        gegenkontoId: 2,
        nurText: true,
        keinUebertrag: true,
      );

      final s = await roh('stichworte', id);
      expect((s['stichwort'], s['kategorie']), ('Gutschrift Kundenbonus', 'Lebensmittel'));
      expect(await merkmale(id), gesetzt);
    });

    test('ein anderes Stichwort löschen nummeriert die übrigen neu', () async {
      final erstes = (await db.select(db.stichworte).get()).first.id;
      final id = await stichwort('Gutschrift Treuebonus');
      final position = (await roh('stichworte', id))['position']! as int;

      await KontoimportRepository(db).stichwortLoeschen(erstes);

      expect((await roh('stichworte', id))['position'], position - 1);
      expect(await merkmale(id), gesetzt);
    });

    test('die Kategorie umbenennen', () async {
      final id = await stichwort('Wochenmarkt Musterstadt', kategorie: 'Lebensmittel');

      await EinstellungenRepository(db)
          .listenwertUmbenennen(Listen.kategorienAusgaben, 'Lebensmittel', 'Essen');

      expect((await roh('stichworte', id))['kategorie'], 'Essen');
      expect(await merkmale(id), gesetzt);
    });

    test('einen Kredit umbenennen und löschen', () async {
      await kreditAnlegen('Autokredit');
      final id = await stichwort('Rate Autokredit',
          zahlungsart: zahlungsartKreditrate, zuordnung: 'Autokredit');
      final repo = KrediteRepository(db);

      await repo.speichern(
        KrediteCompanion(
          name: const Value('Kredit fürs Auto'),
          kreditsumme: const Value(18000),
          zinssatz: const Value(0.049),
          laufzeitMonate: const Value(60),
          ersteRate: Value(DateTime.utc(2024, 4, 15)),
        ),
        bisher: (await db.select(db.kredite).get()).single,
      );
      expect((await roh('stichworte', id))['zuordnung'], 'Kredit fürs Auto');
      expect(await merkmale(id), gesetzt);

      await repo.loeschen((await db.select(db.kredite).get()).single);
      final s = await roh('stichworte', id);
      expect((s['zahlungsart'], s['zuordnung']), (null, null));
      expect(await merkmale(id), gesetzt);
    });

    test('einen Vertrag umbenennen und löschen', () async {
      await vertragAnlegen('Strom');
      final id = await stichwort('Abschlag Strom',
          zahlungsart: zahlungsartVertrag, zuordnung: 'Strom');
      final repo = VertraegeRepository(db);

      await repo.speichern(
        const VertraegeCompanion(
          name: Value('Strom Beispielwerke'),
          kategorie: Value('Energie'),
          betrag: Value(95),
          intervall: Value('monatlich'),
        ),
        bisher: (await db.select(db.vertraege).get()).single,
      );
      expect((await roh('stichworte', id))['zuordnung'], 'Strom Beispielwerke');
      expect(await merkmale(id), gesetzt);

      await repo.loeschen((await db.select(db.vertraege).get()).single);
      final s = await roh('stichworte', id);
      expect((s['zahlungsart'], s['zuordnung']), (null, null));
      expect(await merkmale(id), gesetzt);
    });

    test('eine Zuordnung ins Leere verwerfen', () async {
      final id = await stichwort('Abschlag Gas',
          zahlungsart: zahlungsartVertrag, zuordnung: 'Gas gibt es nicht');

      expect(await DatenpruefungRepository(db).stichwortzuordnungVerwerfen([id]), 1);

      final s = await roh('stichworte', id);
      expect((s['zahlungsart'], s['zuordnung']), (null, null));
      expect(await merkmale(id), gesetzt);
    });
  });
}
