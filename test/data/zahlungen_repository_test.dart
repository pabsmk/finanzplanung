import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungen_repository.dart';
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late ZahlungenRepository repo;

  /// ids der angelegten Zahlungen.
  late int rate;
  late int sondertilgung;
  late int vertragszahlung;
  late int kuechenrate;

  KrediteCompanion kredit(String name) => KrediteCompanion(
        name: Value(name),
        kreditsumme: const Value(18000),
        zinssatz: const Value(0.049),
        laufzeitMonate: const Value(60),
        ersteRate: Value(DateTime.utc(2024, 4, 15)),
      );

  VertraegeCompanion vertrag(String name, {String status = statusAktiv}) =>
      VertraegeCompanion.insert(
        name: name,
        kategorie: 'Mobilität',
        betrag: 45,
        intervall: 'monatlich',
        status: Value(status),
      );

  Future<int> zahlung(String art, String zuordnung, DateTime datum, double betrag,
          {String gezahltVon = gezahltVonGemeinsam, String notiz = ''}) =>
      db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
            datum: datum,
            zahlungsart: art,
            zuordnung: zuordnung,
            betrag: betrag,
            gezahltVon: Value(gezahltVon),
            notiz: Value(notiz),
          ));

  Future<ZahlungZeile> zeile(int id) =>
      (db.select(db.zahlungen)..where((z) => z.id.equals(id))).getSingle();

  Future<List<ZahlungZeile>> alleZahlungen() =>
      (db.select(db.zahlungen)..orderBy([(z) => OrderingTerm(expression: z.id)])).get();

  /// Alles, was eine geänderte Zahlung nicht berühren darf, außer `zahlungen`.
  Future<List<Object>> uebrigeTabellen() async => [
        ...await db.select(db.importzeilen).get(),
        ...await db.select(db.jahre).get(),
        ...await db.select(db.vermoegensstaende).get(),
      ];

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZahlungenRepository(db);
    final kredite = KrediteRepository(db);
    await kredite.speichern(kredit('Autokredit'));
    await kredite.speichern(kredit('Küche'));
    await db.into(db.vertraege).insert(vertrag('Kfz-Versicherung'));
    await db.into(db.vertraege).insert(vertrag('Fitnessstudio', status: 'Gekündigt'));

    rate = await zahlung(
        zahlungsartKreditrate, 'Autokredit', DateTime.utc(2026, 11, 15), 338.86,
        gezahltVon: gezahltVonPerson2);
    sondertilgung = await zahlung(
        zahlungsartSondertilgung, 'Autokredit', DateTime.utc(2026, 11, 20), 1000,
        gezahltVon: gezahltVonPerson1, notiz: 'aus Weihnachtsgeld');
    vertragszahlung =
        await zahlung(zahlungsartVertrag, 'Kfz-Versicherung', DateTime.utc(2026, 11, 2), 45);
    kuechenrate =
        await zahlung(zahlungsartKreditrate, 'Küche', DateTime.utc(2026, 11, 1), 197.71);

    await db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
          buchungstag: DateTime.utc(2026, 11, 15),
          verwendungszweck: 'Rate Autokredit',
          betrag: -338.86,
        ));
    await db.into(db.jahre).insert(JahreCompanion.insert(
        jahr: const Value(2025),
        einnahmen: 52000,
        ausgaben: 48000,
        gesamtvermoegen: 30000,
        schulden: 9000));
    await db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
        monat: DateTime.utc(2026, 11, 30), vermoegen: 31000, schulden: 7000));
  });
  tearDown(() => db.close());

  group('aendern', () {
    test('schreibt alle Felder der Zeile und lässt alles andere stehen', () async {
      final vorher = await alleZahlungen();
      final uebrige = await uebrigeTabellen();

      await repo.aendern(
        rate,
        kredit: true,
        zuordnung: 'Küche',
        zahlungsart: zahlungsartSondertilgung,
        datum: DateTime.utc(2026, 11, 16),
        betrag: 300,
        notiz: 'korrigiert',
        gezahltVon: gezahltVonPerson1,
      );

      final nachher = await alleZahlungen();
      final geaendert = nachher.singleWhere((z) => z.id == rate);
      expect(geaendert.zuordnung, 'Küche');
      expect(geaendert.zahlungsart, zahlungsartSondertilgung);
      expect(geaendert.datum, DateTime.utc(2026, 11, 16));
      expect(geaendert.betrag, closeTo(300, 1e-9));
      expect(geaendert.notiz, 'korrigiert');
      expect(geaendert.gezahltVon, gezahltVonPerson1);
      expect([for (final z in nachher) if (z.id != rate) z],
          [for (final z in vorher) if (z.id != rate) z]);
      expect(await uebrigeTabellen(), uebrige);
    });

    test('ein unbekanntes Ziel meldet ZahlungszielFehlt und ändert nichts', () async {
      final vorher = await alleZahlungen();

      await expectLater(
        repo.aendern(rate,
            kredit: true,
            zuordnung: 'Gibt es nicht',
            zahlungsart: zahlungsartKreditrate,
            datum: DateTime.utc(2026, 11, 16),
            betrag: 300,
            notiz: ''),
        throwsA(isA<ZahlungszielFehlt>()
            .having((f) => f.toString(), 'Text', 'Den Kredit „Gibt es nicht“ gibt es nicht mehr.')),
      );
      expect(await alleZahlungen(), vorher);
    });

    test('ein unbekannter Vertrag meldet ZahlungszielFehlt', () async {
      await expectLater(
        repo.aendern(vertragszahlung,
            kredit: false,
            zuordnung: 'Autokredit',
            zahlungsart: zahlungsartVertrag,
            datum: DateTime.utc(2026, 11, 2),
            betrag: 45,
            notiz: ''),
        throwsA(isA<ZahlungszielFehlt>().having((f) => f.kredit, 'kredit', isFalse)),
      );
    });

    test('eine Zahlung der anderen Seite gilt als fehlend und bleibt unverändert', () async {
      final vorher = await alleZahlungen();

      await expectLater(
        repo.aendern(vertragszahlung,
            kredit: true,
            zuordnung: 'Autokredit',
            zahlungsart: zahlungsartKreditrate,
            datum: DateTime.utc(2026, 11, 2),
            betrag: 45,
            notiz: ''),
        throwsA(isA<ZahlungFehlt>().having((f) => f.id, 'id', vertragszahlung)),
      );
      await expectLater(
        repo.aendern(rate,
            kredit: false,
            zuordnung: 'Kfz-Versicherung',
            zahlungsart: zahlungsartVertrag,
            datum: DateTime.utc(2026, 11, 15),
            betrag: 338.86,
            notiz: ''),
        throwsA(isA<ZahlungFehlt>().having((f) => f.id, 'id', rate)),
      );
      await expectLater(repo.loeschen(vertragszahlung, kredit: true), throwsA(isA<ZahlungFehlt>()));
      await expectLater(repo.loeschen(rate, kredit: false), throwsA(isA<ZahlungFehlt>()));
      expect(await alleZahlungen(), vorher);
    });

    test('eine unbekannte id meldet ZahlungFehlt – auch wenn das Ziel ebenfalls fehlt', () async {
      final vorher = await alleZahlungen();

      await expectLater(
        repo.aendern(999,
            kredit: true,
            zuordnung: 'Autokredit',
            zahlungsart: zahlungsartKreditrate,
            datum: DateTime.utc(2026, 11, 15),
            betrag: 300,
            notiz: ''),
        throwsA(isA<ZahlungFehlt>().having((f) => f.id, 'id', 999)),
      );
      await expectLater(
        repo.aendern(999,
            kredit: true,
            zuordnung: 'Gibt es nicht',
            zahlungsart: zahlungsartKreditrate,
            datum: DateTime.utc(2026, 11, 15),
            betrag: 300,
            notiz: ''),
        throwsA(isA<ZahlungFehlt>()),
      );
      await expectLater(repo.loeschen(999, kredit: true), throwsA(isA<ZahlungFehlt>()));
      expect(await alleZahlungen(), vorher);
      expect(const ZahlungFehlt(999).toString(), 'Die Zahlung gibt es nicht mehr.');
    });

    test('eine Art der falschen Seite ist ein ArgumentError, auch bei unbekannter id', () async {
      final vorher = await alleZahlungen();

      for (final id in [vertragszahlung, 999]) {
        await expectLater(
          repo.aendern(id,
              kredit: false,
              zuordnung: 'Kfz-Versicherung',
              zahlungsart: zahlungsartKreditrate,
              datum: DateTime.utc(2026, 11, 2),
              betrag: 45,
              notiz: ''),
          throwsA(isA<ArgumentError>()),
        );
      }
      await expectLater(
        repo.aendern(rate,
            kredit: true,
            zuordnung: 'Autokredit',
            zahlungsart: zahlungsartVertrag,
            datum: DateTime.utc(2026, 11, 15),
            betrag: 338.86,
            notiz: ''),
        throwsA(isA<ArgumentError>()),
      );
      expect(await alleZahlungen(), vorher);
    });

    test('ohne gezahltVon bleibt der gespeicherte Zahler, sonst wird er überschrieben', () async {
      await repo.aendern(rate,
          kredit: true,
          zuordnung: 'Autokredit',
          zahlungsart: zahlungsartKreditrate,
          datum: DateTime.utc(2026, 11, 15),
          betrag: 340,
          notiz: '');
      expect((await zeile(rate)).gezahltVon, gezahltVonPerson2);
      expect((await zeile(rate)).betrag, closeTo(340, 1e-9));

      await repo.aendern(rate,
          kredit: true,
          zuordnung: 'Autokredit',
          zahlungsart: zahlungsartKreditrate,
          datum: DateTime.utc(2026, 11, 15),
          betrag: 340,
          notiz: '',
          gezahltVon: gezahltVonPerson1);
      expect((await zeile(rate)).gezahltVon, gezahltVonPerson1);

      await repo.aendern(vertragszahlung,
          kredit: false,
          zuordnung: 'Kfz-Versicherung',
          zahlungsart: zahlungsartVertrag,
          datum: DateTime.utc(2026, 11, 3),
          betrag: 46,
          notiz: 'Nachzahlung');
      final vertragsZeile = await zeile(vertragszahlung);
      expect(vertragsZeile.gezahltVon, gezahltVonGemeinsam);
      expect(vertragsZeile.notiz, 'Nachzahlung');
    });

    test('Rate wird Sondertilgung auf einem anderen Kredit; Zahlung auf gekündigten Vertrag',
        () async {
      await repo.aendern(kuechenrate,
          kredit: true,
          zuordnung: 'Autokredit',
          zahlungsart: zahlungsartSondertilgung,
          datum: DateTime.utc(2026, 11, 1),
          betrag: 197.71,
          notiz: '');
      final umgehaengt = await zeile(kuechenrate);
      expect(umgehaengt.zuordnung, 'Autokredit');
      expect(umgehaengt.zahlungsart, zahlungsartSondertilgung);

      await repo.aendern(vertragszahlung,
          kredit: false,
          zuordnung: 'Fitnessstudio',
          zahlungsart: zahlungsartVertrag,
          datum: DateTime.utc(2026, 11, 2),
          betrag: 45,
          notiz: '');
      expect((await zeile(vertragszahlung)).zuordnung, 'Fitnessstudio');
    });

    test('scheitert es an der Art der Zeile, bleibt jedes Feld stehen, auch der Zahler',
        () async {
      final vorher = await zeile(vertragszahlung);

      await expectLater(
        repo.aendern(vertragszahlung,
            kredit: true,
            zuordnung: 'Autokredit',
            zahlungsart: zahlungsartSondertilgung,
            datum: DateTime.utc(2027, 1, 1),
            betrag: 1,
            notiz: 'anders',
            gezahltVon: gezahltVonPerson1),
        throwsA(isA<ZahlungFehlt>()),
      );
      expect(await zeile(vertragszahlung), vorher);
    });
  });

  group('loeschen', () {
    test('entfernt genau die eine Zeile; Importzeilen bleiben', () async {
      final vorher = await alleZahlungen();
      final uebrige = await uebrigeTabellen();

      await repo.loeschen(rate, kredit: true);
      await repo.loeschen(vertragszahlung, kredit: false);

      expect(await alleZahlungen(),
          [for (final z in vorher) if (z.id != rate && z.id != vertragszahlung) z]);
      expect(await uebrigeTabellen(), uebrige);
      await expectLater(repo.loeschen(rate, kredit: true), throwsA(isA<ZahlungFehlt>()));
      // Die Sondertilgung auf denselben Kredit bleibt unberührt.
      expect((await zeile(sondertilgung)).notiz, 'aus Weihnachtsgeld');
    });
  });

  test('aendern mit eingang schreibt true, mit false leer, ohne lässt es den Wert', () async {
    Future<void> aendere({bool? eingang}) => repo.aendern(rate,
        kredit: true,
        zuordnung: 'Autokredit',
        zahlungsart: zahlungsartKreditrate,
        datum: DateTime.utc(2026, 11, 15),
        betrag: 340,
        notiz: '',
        eingang: eingang);

    await aendere(eingang: true);
    expect((await zeile(rate)).zufluss, isTrue);
    await aendere();
    expect((await zeile(rate)).zufluss, isTrue);
    await aendere(eingang: false);
    expect((await zeile(rate)).zufluss, null);
    await aendere();
    expect((await zeile(rate)).zufluss, null);
  });

  group('Steuerbeleg zur Zahlung', () {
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

    test('Löschen ohne mitBeleg löst ihn, mit mitBeleg geht er mit', () async {
      for (final (id, kredit) in [(vertragszahlung, false), (rate, true)]) {
        final eigener = await beleg(herkunft: belegherkunftZahlung, zahlung: id);
        await beleg(herkunft: belegherkunftZahlung, zahlung: sondertilgung);
        // Die Nummer einer Buchung ist nicht die einer Zahlung.
        await beleg(herkunft: belegherkunftBuchung, buchung: id);
        final vorher = await belege();

        await repo.loeschen(id, kredit: kredit);

        expect(await belege(), {...vorher, eigener: geloest(vorher[eigener]!)});
      }

      final mitgeloescht = await beleg(herkunft: belegherkunftZahlung, zahlung: kuechenrate);
      final vorher = await belege();
      await repo.loeschen(kuechenrate, kredit: true, mitBeleg: true);
      expect(await belege(), {...vorher}..remove(mitgeloescht));
      expect((await alleZahlungen()).map((z) => z.id), [sondertilgung]);
    });

    test('ein Beleg aus der Nebenkostenabrechnung geht auch mit mitBeleg nicht mit', () async {
      final id = await beleg(herkunft: 'nebenkosten', zahlung: vertragszahlung);
      final vorher = await belege();

      await repo.loeschen(vertragszahlung, kredit: false, mitBeleg: true);

      expect(await belege(), {id: vorher[id]!.copyWith(zahlungId: const Value(null))});
    });

    test('fehlt die Zahlung auf dieser Seite, bleibt ihr Beleg verbunden', () async {
      await beleg(herkunft: belegherkunftZahlung, zahlung: vertragszahlung);
      final vorher = await belege();

      for (final mitBeleg in [false, true]) {
        await expectLater(repo.loeschen(vertragszahlung, kredit: true, mitBeleg: mitBeleg),
            throwsA(isA<ZahlungFehlt>()));
        expect(await belege(), vorher);
      }
    });

    test('scheitert das Löschen, sind Zahlung und Beleg noch da', () async {
      await beleg(herkunft: belegherkunftZahlung, zahlung: vertragszahlung);
      final vorher = await belege();
      final zahlungen = await alleZahlungen();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE DELETE ON zahlungen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      for (final mitBeleg in [false, true]) {
        await expectLater(repo.loeschen(vertragszahlung, kredit: false, mitBeleg: mitBeleg),
            throwsA(anything));
        expect(await alleZahlungen(), zahlungen);
        expect(await belege(), vorher);
      }
    });

    test('Ändern von Vertrag, Tag, Betrag und Eingang lässt ihn verbunden', () async {
      await beleg(herkunft: belegherkunftZahlung, zahlung: vertragszahlung);
      final vorher = await belege();

      await repo.aendern(vertragszahlung,
          kredit: false,
          zuordnung: 'Fitnessstudio',
          zahlungsart: zahlungsartVertrag,
          datum: DateTime.utc(2028, 1, 4),
          betrag: 12,
          notiz: 'anders',
          eingang: true);

      expect((await zeile(vertragszahlung)).zufluss, true);
      expect(await belege(), vorher);
    });
  });
}
