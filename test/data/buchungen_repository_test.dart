import 'package:drift/drift.dart';
import 'package:drift/native.dart';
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
}
