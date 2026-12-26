import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/belegverweise.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late KrediteRepository repo;

  KrediteCompanion kredit(String name, {double summe = 18000}) => KrediteCompanion(
        name: Value(name),
        kreditsumme: Value(summe),
        zinssatz: const Value(0.049),
        laufzeitMonate: const Value(60),
        ersteRate: Value(DateTime.utc(2024, 4, 15)),
      );

  VertraegeCompanion vertrag(String name) => VertraegeCompanion.insert(
        name: name,
        kategorie: 'Mobilität',
        betrag: 45,
        intervall: 'monatlich',
      );

  /// Eine offene Importzeile, die von Hand auf [zuordnung] gebucht werden soll.
  Future<void> handwahl(String text, String zahlungsart, String zuordnung) =>
      db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 12, 8),
            verwendungszweck: text,
            betrag: -338.86,
            kategorieManuell: const Value('Kreditraten'),
            zielManuell: const Value('Zahlungen'),
            zahlungsart: Value(zahlungsart),
            zuordnung: Value(zuordnung),
          ));

  /// Je Importzeile, was von Hand gewählt ist: Kategorie, Ziel, Zahlungsart, Zuordnung.
  Future<Map<String, (String, String, String, String)>> handwahlen() async => {
        for (final z in await db.select(db.importzeilen).get())
          z.verwendungszweck: (z.kategorieManuell, z.zielManuell, z.zahlungsart, z.zuordnung),
      };

  /// Legt das Stichwort [text] an, das sich [zuordnung] mit der Art
  /// [zahlungsart] gemerkt hat.
  Future<void> stichwort(String text, String? zahlungsart, String? zuordnung) async {
    final position = (await db.select(db.stichworte).get()).length + 1;
    await db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: position,
          stichwort: text,
          kategorie: 'Energie',
          ziel: const Value('Zahlungen'),
          zahlungsart: Value(zahlungsart),
          zuordnung: Value(zuordnung),
        ));
  }

  /// Je Stichwort die gemerkte Zahlungsart und Zuordnung.
  Future<Map<String, (String?, String?)>> gemerkt() async => {
        for (final s in await db.select(db.stichworte).get())
          s.stichwort: (s.zahlungsart, s.zuordnung),
      };

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = KrediteRepository(db);
  });
  tearDown(() => db.close());

  test('ein vergebener Name wird beim Anlegen und beim Umbenennen abgelehnt', () async {
    await repo.speichern(kredit('Auto'));
    await repo.speichern(kredit('Küche'));
    final kueche = (await repo.beobachteKredite().first).last;

    expect(() => repo.speichern(kredit('Auto')), throwsA(isA<KreditnameVergeben>()));
    expect(
      () => repo.speichern(kredit('Auto'), bisher: kueche),
      throwsA(isA<KreditnameVergeben>()),
    );
    await repo.speichern(kredit('Küche', summe: 6500), bisher: kueche);
    expect((await repo.beobachteKredite().first).last.kreditsumme, 6500);
  });

  test('Raten und Sondertilgungen werden mit Art und Zahler gespeichert', () async {
    await repo.speichern(kredit('Auto'));
    await repo.zahlungErfassen(
        kredit: 'Auto', datum: DateTime.utc(2026, 11, 15), betrag: 338.86, sondertilgung: false);
    await repo.zahlungErfassen(
      kredit: 'Auto',
      datum: DateTime.utc(2026, 11, 20),
      betrag: 1000,
      sondertilgung: true,
      gezahltVon: gezahltVonPerson1,
    );

    final zahlungen = await repo.beobachteZahlungen().first;
    expect({for (final z in zahlungen) z.zahlungsart: z.gezahltVon},
        {zahlungsartKreditrate: gezahltVonGemeinsam, zahlungsartSondertilgung: gezahltVonPerson1});
  });

  test('Umbenennen und Löschen betreffen nur die Zahlungen dieses Kredits', () async {
    await repo.speichern(kredit('Auto'));
    await repo.speichern(kredit('Küche'));
    await repo.zahlungErfassen(
        kredit: 'Auto', datum: DateTime.utc(2026, 11, 15), betrag: 338.86, sondertilgung: false);
    await repo.zahlungErfassen(
        kredit: 'Küche', datum: DateTime.utc(2026, 11, 1), betrag: 197.71, sondertilgung: false);
    // Ein Vertrag darf denselben Namen tragen wie ein Kredit.
    await db.into(db.vertraege).insert(vertrag('Auto'));
    await VertraegeRepository(db)
        .zahlungErfassen(vertrag: 'Auto', datum: DateTime.utc(2026, 11, 2), betrag: 45);
    final auto = (await repo.beobachteKredite().first).first;

    await repo.speichern(kredit('Autokredit'), bisher: auto);
    var alle = await db.select(db.zahlungen).get();
    expect({for (final z in alle) '${z.zahlungsart}: ${z.zuordnung}'},
        {'Kreditrate: Autokredit', 'Kreditrate: Küche', 'Vertragszahlung: Auto'});

    final umbenannt = (await repo.beobachteKredite().first).first;
    await repo.loeschen(umbenannt);
    alle = await db.select(db.zahlungen).get();
    expect({for (final z in alle) '${z.zahlungsart}: ${z.zuordnung}'},
        {'Kreditrate: Küche', 'Vertragszahlung: Auto'});
    expect((await repo.beobachteKredite().first).map((k) => k.name), ['Küche']);
  });

  test('beim Umbenennen zieht die Handwahl offener Importzeilen mit um', () async {
    await repo.speichern(kredit('Auto'));
    await repo.speichern(kredit('Küche'));
    await handwahl('Rate Auto', zahlungsartKreditrate, 'Auto');
    await handwahl('Sonderzahlung Auto', zahlungsartSondertilgung, 'Auto');
    await handwahl('Rate Küche', zahlungsartKreditrate, 'Küche');
    // Ein Vertrag darf denselben Namen tragen; seine Zuordnung bleibt unberührt.
    await handwahl('Leasing', zahlungsartVertrag, 'Auto');
    final auto = (await repo.beobachteKredite().first).first;

    await repo.speichern(kredit('Autokredit'), bisher: auto);

    expect(await handwahlen(), {
      'Rate Auto': ('Kreditraten', 'Zahlungen', zahlungsartKreditrate, 'Autokredit'),
      'Sonderzahlung Auto': ('Kreditraten', 'Zahlungen', zahlungsartSondertilgung, 'Autokredit'),
      'Rate Küche': ('Kreditraten', 'Zahlungen', zahlungsartKreditrate, 'Küche'),
      'Leasing': ('Kreditraten', 'Zahlungen', zahlungsartVertrag, 'Auto'),
    });
  });

  test('Löschen leert die Handwahl offener Importzeilen', () async {
    await repo.speichern(kredit('Auto'));
    await repo.speichern(kredit('Küche'));
    await handwahl('Rate Auto', zahlungsartKreditrate, 'Auto');
    await handwahl('Sonderzahlung Auto', zahlungsartSondertilgung, 'Auto');
    await handwahl('Rate Küche', zahlungsartKreditrate, 'Küche');
    await handwahl('Leasing', zahlungsartVertrag, 'Auto');
    final auto = (await repo.beobachteKredite().first).first;

    await repo.loeschen(auto);

    expect(await handwahlen(), {
      // Kategorie und Ziel bleiben gewählt; nur der Kredit steht wieder auf „nach Vorschlag“.
      'Rate Auto': ('Kreditraten', 'Zahlungen', '', ''),
      'Sonderzahlung Auto': ('Kreditraten', 'Zahlungen', '', ''),
      'Rate Küche': ('Kreditraten', 'Zahlungen', zahlungsartKreditrate, 'Küche'),
      'Leasing': ('Kreditraten', 'Zahlungen', zahlungsartVertrag, 'Auto'),
    });
  });

  test('beim Umbenennen ziehen die Stichwörter mit, die sich den Kredit gemerkt haben',
      () async {
    await db.delete(db.stichworte).go();
    await repo.speichern(kredit('Auto'));
    await repo.speichern(kredit('Küche'));
    await stichwort('Rate Auto', zahlungsartKreditrate, 'Auto');
    await stichwort('Rate Küche', zahlungsartKreditrate, 'Küche');
    // Eine Sondertilgung, ein gleichnamiger Vertrag und ein Wert ohne Art bleiben.
    await stichwort('Sonderzahlung', zahlungsartSondertilgung, 'Auto');
    await stichwort('Leasing', zahlungsartVertrag, 'Auto');
    await stichwort('Ohne Art', null, 'Auto');
    final auto = (await repo.beobachteKredite().first).first;

    await repo.speichern(kredit('Autokredit'), bisher: auto);

    expect(await gemerkt(), {
      'Rate Auto': (zahlungsartKreditrate, 'Autokredit'),
      'Rate Küche': (zahlungsartKreditrate, 'Küche'),
      'Sonderzahlung': (zahlungsartSondertilgung, 'Auto'),
      'Leasing': (zahlungsartVertrag, 'Auto'),
      'Ohne Art': (null, 'Auto'),
    });
  });

  test('Löschen nimmt den Stichwörtern den Kredit, sonst nichts', () async {
    await db.delete(db.stichworte).go();
    await repo.speichern(kredit('Auto'));
    await repo.speichern(kredit('Küche'));
    await stichwort('Rate Auto', zahlungsartKreditrate, 'Auto');
    await stichwort('Rate Küche', zahlungsartKreditrate, 'Küche');
    await stichwort('Sonderzahlung', zahlungsartSondertilgung, 'Auto');
    await stichwort('Leasing', zahlungsartVertrag, 'Auto');
    await stichwort('Ohne Art', null, 'Auto');
    final auto = (await repo.beobachteKredite().first).first;

    await repo.loeschen(auto);

    expect(await gemerkt(), {
      'Rate Auto': (null, null),
      'Rate Küche': (zahlungsartKreditrate, 'Küche'),
      'Sonderzahlung': (zahlungsartSondertilgung, 'Auto'),
      'Leasing': (zahlungsartVertrag, 'Auto'),
      'Ohne Art': (null, 'Auto'),
    });
  });

  test('eine Zahlung auf einen unbekannten Kredit wird abgelehnt', () async {
    await repo.speichern(kredit('Auto'));
    // Ein gleichnamiger Vertrag ist kein Kredit.
    await db.into(db.vertraege).insert(vertrag('Leasing'));

    for (final sondertilgung in [false, true]) {
      for (final name in ['Küche', 'Leasing', 'auto']) {
        await expectLater(
          repo.zahlungErfassen(
            kredit: name,
            datum: DateTime.utc(2026, 11, 15),
            betrag: 338.86,
            sondertilgung: sondertilgung,
          ),
          throwsA(isA<ZahlungszielFehlt>()
              .having((f) => f.kredit, 'kredit', isTrue)
              .having((f) => f.name, 'name', name)
              .having((f) => '$f', 'Text', 'Den Kredit „$name“ gibt es nicht mehr.')),
        );
      }
    }
    expect(await db.select(db.zahlungen).get(), isEmpty);
  });

  test('mit eingang steht zufluss true, ohne bleibt die Spalte leer', () async {
    await repo.speichern(kredit('Auto'));
    await repo.zahlungErfassen(
      kredit: 'Auto',
      datum: DateTime.utc(2026, 11, 15),
      betrag: 25,
      sondertilgung: false,
      eingang: true,
    );
    await repo.zahlungErfassen(
        kredit: 'Auto', datum: DateTime.utc(2026, 11, 16), betrag: 338.86, sondertilgung: false);
    final zahlungen = await (db.select(db.zahlungen)
          ..orderBy([(z) => OrderingTerm(expression: z.id)]))
        .get();
    expect(zahlungen.map((z) => (z.zufluss, z.gezahltVon)),
        [(true, gezahltVonGemeinsam), (null, gezahltVonGemeinsam)]);
  });

  group('Löschen und Steuerbelege', () {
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

    /// Zwei Zahlungen auf „Auto“ und eine auf „Küche“, jede mit einem Beleg.
    late List<int> eigene;
    late int fremder;

    setUp(() async {
      await repo.speichern(kredit('Auto'));
      await repo.speichern(kredit('Küche'));
      for (final (name, tag) in [('Auto', 1), ('Auto', 2), ('Küche', 3)]) {
        await repo.zahlungErfassen(
            kredit: name,
            datum: DateTime.utc(2027, 3, tag),
            betrag: 95,
            sondertilgung: tag == 2);
      }
      final zahlungen = await (db.select(db.zahlungen)
            ..orderBy([(z) => OrderingTerm(expression: z.id)]))
          .get();
      final alle = [
        for (final z in zahlungen) await beleg(herkunft: belegherkunftZahlung, zahlung: z.id),
      ];
      eigene = alle.sublist(0, 2);
      fremder = alle.last;
    });

    Future<void> loesche() async => repo.loeschen(
        (await repo.beobachteKredite().first).firstWhere((x) => x.name == 'Auto'));

    test('die Belege seiner Zahlungen bleiben und sind gelöst, andere bleiben verbunden',
        () async {
      final vorher = await belege();

      await loesche();

      expect((await db.select(db.zahlungen).get()).map((z) => z.zuordnung), ['Küche']);
      expect(await belege(), {
        for (final id in eigene) id: geloest(vorher[id]!),
        fremder: vorher[fremder]!,
      });
    });

    test('auch mit einer Zahlung, deren Datum sich nicht lesen lässt', () async {
      final vorher = await belege();
      await db.customStatement("UPDATE zahlungen SET datum = '' WHERE zuordnung <> 'Küche'");

      await loesche();

      expect((await db.select(db.zahlungen).get()).map((z) => z.zuordnung), ['Küche']);
      expect(await belege(), {
        for (final id in eigene) id: geloest(vorher[id]!),
        fremder: vorher[fremder]!,
      });
    });

    test('scheitert das Löschen, bleiben Zahlungen und Belege, wie sie sind', () async {
      final vorher = await belege();
      await db.customStatement('CREATE TRIGGER stoerung BEFORE DELETE ON kredite '
          "BEGIN SELECT RAISE(ABORT, 'gestört'); END");

      await expectLater(loesche(), throwsA(anything));

      expect(await db.select(db.zahlungen).get(), hasLength(3));
      expect(await belege(), vorher);
    });
  });
}
