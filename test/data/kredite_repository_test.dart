import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kredite_repository.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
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
}
