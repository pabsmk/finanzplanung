import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late BuchungenRepository repo;

  BuchungenCompanion buchung(String beschreibung, DateTime datum, {double betrag = 50}) =>
      BuchungenCompanion(
        datum: Value(datum),
        beschreibung: Value(beschreibung),
        kategorie: const Value('Lebensmittel'),
        typ: const Value(buchungstypAusgabe),
        betrag: Value(betrag),
      );

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = BuchungenRepository(db);
  });
  tearDown(() => db.close());

  test('Buchungen kommen neueste zuerst; am selben Tag die zuletzt erfasste', () async {
    await repo.speichern(buchung('Oktober', DateTime.utc(2026, 10, 5)));
    await repo.speichern(buchung('Dezember früh', DateTime.utc(2026, 12, 1)));
    await repo.speichern(buchung('November', DateTime.utc(2026, 11, 20)));
    await repo.speichern(buchung('Dezember spät', DateTime.utc(2026, 12, 1)));

    final liste = await repo.beobachteBuchungen().first;
    expect(liste.map((b) => b.beschreibung),
        ['Dezember spät', 'Dezember früh', 'November', 'Oktober']);
  });

  test('Ändern und Löschen treffen nur die eine Buchung', () async {
    await repo.speichern(buchung('Einkauf', DateTime.utc(2026, 11, 4), betrag: 142.30));
    await repo.speichern(buchung('Tanken', DateTime.utc(2026, 11, 6), betrag: 68.40));
    final einkauf =
        (await repo.beobachteBuchungen().first).firstWhere((b) => b.beschreibung == 'Einkauf');

    await repo.speichern(
        buchung('Wocheneinkauf', DateTime.utc(2026, 11, 5), betrag: 150), id: einkauf.id);
    var liste = await repo.beobachteBuchungen().first;
    expect({for (final b in liste) b.beschreibung: b.betrag}, {'Tanken': 68.40, 'Wocheneinkauf': 150});

    await repo.loeschen(einkauf.id);
    liste = await repo.beobachteBuchungen().first;
    expect(liste.single.beschreibung, 'Tanken');
  });

  group('Gegenbuchung', () {
    late int tagesgeld;

    setUp(() async {
      tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld Muster',
            art: kontoartTagesgeld,
            position: const Value(2),
          ));
    });

    BuchungenCompanion umbuchung(String typ, {int? gegenkonto, double betrag = 300}) =>
        BuchungenCompanion(
          datum: Value(DateTime.utc(2026, 11, 3)),
          beschreibung: const Value('Sparrate'),
          kategorie: const Value(buchungskategorieUmbuchung),
          typ: Value(typ),
          betrag: Value(betrag),
          gegenkontoId: Value(gegenkonto),
        );

    Future<List<BuchungZeile>> alle() =>
        (db.select(db.buchungen)..orderBy([(b) => OrderingTerm(expression: b.id)])).get();

    test('ohne Gegenkonto wirft das Anlegen, und keine Zeile entsteht', () async {
      for (final gegenkonto in [null, 0]) {
        await expectLater(
          repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: gegenkonto),
              gegenbuchungAnlegen: true),
          throwsArgumentError,
        );
      }
      await expectLater(
        repo.speichern(buchung('Einkauf', DateTime.utc(2026, 11, 4)), gegenbuchungAnlegen: true),
        throwsArgumentError,
      );
      expect(await alle(), isEmpty);
    });

    test('mit Gegenkonto entstehen beide Zeilen über Kreuz', () async {
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          kontoId: 1, gegenbuchungAnlegen: true);
      final [haupt, gegen] = await alle();
      expect((haupt.kontoId, haupt.gegenkontoId, haupt.typ), (1, tagesgeld, 'Umbuchung (Abgang)'));
      expect(
        (
          gegen.kontoId,
          gegen.gegenkontoId,
          gegen.typ,
          gegen.kategorie,
          gegen.beschreibung,
          gegen.datum,
          gegen.betrag,
          gegen.vorherTyp,
          gegen.vorherKategorie,
        ),
        (
          tagesgeld,
          1,
          'Umbuchung (Zugang)',
          'Umbuchung',
          'Sparrate',
          DateTime.utc(2026, 11, 3),
          300,
          null,
          null,
        ),
      );

      // Ein Zugang bekommt einen Abgang; eine Ausgabe mit Gegenkonto (Sparrate)
      // einen Zugang. Ohne kontoId gilt das Konto aus der Umstellung.
      await repo.speichern(umbuchung(buchungstypUmbuchungZugang, gegenkonto: tagesgeld),
          gegenbuchungAnlegen: true);
      await repo.speichern(
          buchung('Sparrate', DateTime.utc(2026, 11, 4))
              .copyWith(gegenkontoId: Value(tagesgeld), beschreibung: const Value('')),
          gegenbuchungAnlegen: true);
      final zeilen = await alle();
      expect(zeilen.map((b) => (b.kontoId, b.gegenkontoId, b.typ, b.beschreibung)).skip(2), [
        (1, tagesgeld, 'Umbuchung (Zugang)', 'Sparrate'),
        (tagesgeld, 1, 'Umbuchung (Abgang)', 'Sparrate'),
        (1, tagesgeld, 'Ausgabe', ''),
        (tagesgeld, 1, 'Umbuchung (Zugang)', ''),
      ]);
    });

    test('scheitert das zweite Insert, steht auch die erste Zeile nicht', () async {
      await db.customStatement('CREATE TRIGGER sperre_gegenbuchung BEFORE INSERT ON buchungen '
          'WHEN NEW.gegenkonto_id = 1 '
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
      await expectLater(
        repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
            kontoId: 1, gegenbuchungAnlegen: true),
        throwsA(anything),
      );
      expect(await alle(), isEmpty);
    });

    test('auch beim Ändern entsteht die Gegenbuchung in derselben Transaktion', () async {
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang));
      final id = (await alle()).single.id;
      await repo.speichern(
          umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld, betrag: 310),
          id: id,
          gegenbuchungAnlegen: true);
      expect((await alle()).map((b) => (b.id == id, b.kontoId, b.gegenkontoId, b.betrag)), [
        (true, 1, tagesgeld, 310),
        (false, tagesgeld, 1, 310),
      ]);

      // Fehlt die Zeile, geschieht nichts – auch keine Gegenbuchung.
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          id: 999, gegenbuchungAnlegen: true);
      expect(await alle(), hasLength(2));
    });

    test('ohne Konto aus der Umstellung und ohne kontoId nur die Hauptzeile', () async {
      await (db.update(db.konten)..where((k) => k.id.equals(1)))
          .write(const KontenCompanion(bestand: Value(false)));
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          gegenbuchungAnlegen: true);
      final zeile = (await alle()).single;
      expect((zeile.kontoId, zeile.gegenkontoId), (null, tagesgeld));
    });

    test('ein Gegenkonto gleich dem eigenen Konto bekommt keine Gegenbuchung', () async {
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          kontoId: tagesgeld, gegenbuchungAnlegen: true);
      final zeile = (await alle()).single;
      expect((zeile.kontoId, zeile.gegenkontoId), (tagesgeld, tagesgeld));
    });

    test('Umstellen ändert die Gegenbuchung nur, wenn sie das alte Konto nennt', () async {
      final visa = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Visa Muster',
            art: kontoartKreditkarte,
            position: const Value(3),
          ));
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          kontoId: 1, gegenbuchungAnlegen: true);
      var [haupt, gegen] = await alle();

      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          id: haupt.id, kontoId: visa, gegenbuchungUmstellen: gegen.id);
      [haupt, gegen] = await alle();
      expect((haupt.kontoId, gegen.kontoId, gegen.gegenkontoId), (visa, tagesgeld, visa));

      // Die Gegenbuchung nennt jetzt Visa; ein Wechsel von einer Zeile, deren
      // bisheriges Konto sie nicht nennt, lässt sie stehen.
      await (db.update(db.buchungen)..where((b) => b.id.equals(gegen.id)))
          .write(const BuchungenCompanion(gegenkontoId: Value(1)));
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          id: haupt.id, kontoId: 1, gegenbuchungUmstellen: gegen.id);
      [haupt, gegen] = await alle();
      expect((haupt.kontoId, gegen.gegenkontoId), (1, 1));

      // Eine alte Zeile ohne Konto steht beim Konto aus der Umstellung.
      await (db.update(db.buchungen)..where((b) => b.id.equals(haupt.id)))
          .write(const BuchungenCompanion(kontoId: Value(null)));
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          id: haupt.id, kontoId: visa, gegenbuchungUmstellen: gegen.id);
      [haupt, gegen] = await alle();
      expect((haupt.kontoId, gegen.gegenkontoId), (visa, visa));
    });

    test('Umstellen ohne id wirft, und keine Zeile entsteht', () async {
      await expectLater(
        repo.speichern(umbuchung(buchungstypUmbuchungAbgang), gegenbuchungUmstellen: 5),
        throwsArgumentError,
      );
      expect(await alle(), isEmpty);
    });

    test('Löschen mit Gegenbuchung nimmt beide; eine fehlende stört nicht', () async {
      await repo.speichern(umbuchung(buchungstypUmbuchungAbgang, gegenkonto: tagesgeld),
          kontoId: 1, gegenbuchungAnlegen: true);
      await repo.speichern(buchung('Einkauf', DateTime.utc(2026, 11, 4)));
      final [haupt, gegen, einkauf] = await alle();

      await repo.loeschen(haupt.id, gegenbuchungId: gegen.id);
      expect((await alle()).map((b) => b.id), [einkauf.id]);

      await repo.loeschen(einkauf.id, gegenbuchungId: gegen.id);
      expect(await alle(), isEmpty);
    });
  });

  group('Steuerbeleg zur Buchung', () {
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

    Future<int> ausgabe(String text, {String typ = buchungstypAusgabe, int? gegenkonto}) =>
        db.into(db.buchungen).insert(BuchungenCompanion.insert(
              datum: DateTime.utc(2027, 3, 12),
              beschreibung: text,
              kategorie: 'Wohnen',
              typ: typ,
              betrag: 480,
              gegenkontoId: Value(gegenkonto),
            ));

    Future<List<int>> buchungen() async =>
        [for (final b in await db.select(db.buchungen).get()) b.id];

    Future<void> stoere(String vorgang, int buchung) => db.customStatement(
        'CREATE TRIGGER stoerung BEFORE $vorgang ON buchungen WHEN OLD.id = $buchung '
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

    test('Löschen ohne mitBeleg löst ihn, mit mitBeleg geht er mit; andere bleiben verbunden',
        () async {
      final maler = await ausgabe('Maler');
      final dach = await ausgabe('Dachdecker');
      final garten = await ausgabe('Garten');
      final malerbeleg = await beleg(herkunft: belegherkunftBuchung, buchung: maler);
      await beleg(herkunft: belegherkunftBuchung, buchung: dach);
      final gartenbeleg = await beleg(herkunft: belegherkunftBuchung, buchung: garten);
      // Die Nummer einer Zahlung ist nicht die einer Buchung.
      final zahlungsbeleg = await beleg(herkunft: belegherkunftZahlung, zahlung: maler);
      final vorher = await belege();

      await repo.loeschen(maler);
      expect(await buchungen(), [dach, garten]);
      expect(await belege(), {...vorher, malerbeleg: geloest(vorher[malerbeleg]!)});

      await repo.loeschen(dach, mitBeleg: true);
      expect(await buchungen(), [garten]);
      expect(await belege(), {
        malerbeleg: geloest(vorher[malerbeleg]!),
        gartenbeleg: vorher[gartenbeleg]!,
        zahlungsbeleg: vorher[zahlungsbeleg]!,
      });
    });

    test('der Beleg der Gegenbuchung bleibt immer und wird nur gelöst', () async {
      for (final mitBeleg in [false, true]) {
        final haupt = await ausgabe('Haupt');
        final gegen = await ausgabe('Gegen');
        final hauptbeleg = await beleg(herkunft: belegherkunftBuchung, buchung: haupt);
        final gegenbeleg = await beleg(herkunft: belegherkunftBuchung, buchung: gegen);
        final vorher = await belege();

        await repo.loeschen(haupt, gegenbuchungId: gegen, mitBeleg: mitBeleg);

        final nachher = await belege();
        expect(await buchungen(), isEmpty);
        expect(nachher[gegenbeleg], geloest(vorher[gegenbeleg]!), reason: 'mitBeleg: $mitBeleg');
        expect(nachher[hauptbeleg], mitBeleg ? null : geloest(vorher[hauptbeleg]!));
      }
    });

    test('ein Beleg aus der Nebenkostenabrechnung geht auch mit mitBeleg nicht mit', () async {
      final maler = await ausgabe('Maler');
      final id = await beleg(herkunft: 'nebenkosten', buchung: maler);
      final vorher = await belege();

      await repo.loeschen(maler, mitBeleg: true);

      expect(await belege(), {id: vorher[id]!.copyWith(buchungId: const Value(null))});
    });

    test('scheitert das Löschen, bleiben Buchungen und Belege, wie sie sind', () async {
      final haupt = await ausgabe('Haupt');
      final gegen = await ausgabe('Gegen');
      await beleg(herkunft: belegherkunftBuchung, buchung: haupt);
      await beleg(herkunft: belegherkunftBuchung, buchung: gegen);
      final vorher = await belege();
      await stoere('DELETE', gegen);

      for (final mitBeleg in [false, true]) {
        await expectLater(
          repo.loeschen(haupt, gegenbuchungId: gegen, mitBeleg: mitBeleg),
          throwsA(anything),
        );
        expect(await buchungen(), [haupt, gegen]);
        expect(await belege(), vorher);
      }
    });

    test('Speichern löst ihn, sobald die Buchung eine Umbuchung ist, sonst nicht', () async {
      for (final (typ, loest) in [
        (buchungstypAusgabe, false),
        (buchungstypEinnahme, false),
        (buchungstypErstattung, false),
        ('Sonderbuchung', false),
        (buchungstypUmbuchungAbgang, true),
        (buchungstypUmbuchungZugang, true),
      ]) {
        final maler = await ausgabe('Maler');
        final id = await beleg(herkunft: belegherkunftBuchung, buchung: maler);
        final vorher = (await belege())[id]!;

        await repo.speichern(BuchungenCompanion(typ: Value(typ)), id: maler);

        expect((await belege())[id], loest ? geloest(vorher) : vorher, reason: typ);
      }
    });

    test('Speichern ohne Typ lässt den Beleg einer Ausgabe; andere Felder stören ihn nicht',
        () async {
      final maler = await ausgabe('Maler');
      await beleg(herkunft: belegherkunftBuchung, buchung: maler);
      final vorher = await belege();

      await repo.speichern(
          BuchungenCompanion(datum: Value(DateTime.utc(2028)), betrag: const Value(12)),
          id: maler);

      expect(await belege(), vorher);
    });

    test('scheitert das Speichern als Umbuchung, bleibt der Beleg verbunden', () async {
      final tagesgeld = await db.into(db.konten).insert(KontenCompanion.insert(
            name: 'Tagesgeld Muster',
            art: kontoartTagesgeld,
            position: const Value(2),
          ));
      final maler = await ausgabe('Maler');
      await beleg(herkunft: belegherkunftBuchung, buchung: maler);
      final vorher = await belege();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE INSERT ON buchungen '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(
        repo.speichern(
          BuchungenCompanion(
              typ: const Value(buchungstypUmbuchungAbgang), gegenkontoId: Value(tagesgeld)),
          id: maler,
          gegenbuchungAnlegen: true,
        ),
        throwsA(anything),
      );

      expect((await db.select(db.buchungen).getSingle()).typ, buchungstypAusgabe);
      expect(await belege(), vorher);
    });
  });
}
