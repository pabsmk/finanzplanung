import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vertraege_repository.dart';
import 'package:finanzplanung/data/zahlungsziel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late VertraegeRepository repo;

  VertraegeCompanion vertrag(String name, {double betrag = 95}) => VertraegeCompanion(
        name: Value(name),
        kategorie: const Value('Energie'),
        betrag: Value(betrag),
        intervall: const Value('monatlich'),
      );

  /// Eine offene Importzeile, die von Hand auf [zuordnung] gebucht werden soll.
  Future<void> handwahl(String text, String zahlungsart, String zuordnung) =>
      db.into(db.importzeilen).insert(ImportzeilenCompanion.insert(
            buchungstag: DateTime.utc(2026, 12, 1),
            verwendungszweck: text,
            betrag: -95,
            kategorieManuell: const Value('Energie'),
            zielManuell: const Value('Zahlungen'),
            zahlungsart: Value(zahlungsart),
            zuordnung: Value(zuordnung),
          ));

  /// Je Importzeile, was von Hand gewählt ist: Kategorie, Ziel, Zahlungsart, Zuordnung.
  Future<Map<String, (String, String, String, String)>> handwahlen() async => {
        for (final z in await db.select(db.importzeilen).get())
          z.verwendungszweck: (z.kategorieManuell, z.zielManuell, z.zahlungsart, z.zuordnung),
      };

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = VertraegeRepository(db);
  });
  tearDown(() => db.close());

  test('Verträge kommen nach Namen sortiert, ohne Rücksicht auf Großschreibung', () async {
    for (final name in ['strom', 'Internet', 'Zeitung', 'Auto']) {
      await repo.speichern(vertrag(name));
    }
    final namen = (await repo.beobachteVertraege().first).map((v) => v.name);
    expect(namen, ['Auto', 'Internet', 'strom', 'Zeitung']);
  });

  test('ein vergebener Name wird beim Anlegen und beim Umbenennen abgelehnt', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    final gas = (await repo.beobachteVertraege().first).first;

    expect(() => repo.speichern(vertrag('Strom')), throwsA(isA<VertragsnameVergeben>()));
    expect(
      () => repo.speichern(vertrag('Strom'), bisher: gas),
      throwsA(isA<VertragsnameVergeben>()),
    );
    // Den eigenen Namen darf ein Vertrag beim Ändern behalten.
    await repo.speichern(vertrag('Gas', betrag: 70), bisher: gas);
    expect((await repo.beobachteVertraege().first).first.betrag, 70);
  });

  test('beim Umbenennen ziehen nur die Zahlungen dieses Vertrags mit um', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
    // Ein Kredit darf denselben Namen tragen; seine Zahlungen bleiben unberührt.
    await db.into(db.zahlungen).insert(ZahlungenCompanion.insert(
          datum: DateTime.utc(2026, 11, 15),
          zahlungsart: 'Kreditrate',
          zuordnung: 'Strom',
          betrag: 200,
        ));
    final strom = (await repo.beobachteVertraege().first).single;

    await repo.speichern(vertrag('Ökostrom'), bisher: strom);

    final zahlungen = await db.select(db.zahlungen).get();
    expect({for (final z in zahlungen) z.zahlungsart: z.zuordnung},
        {'Vertragszahlung': 'Ökostrom', 'Kreditrate': 'Strom'});
    expect((await repo.beobachteZahlungen().first).single.zuordnung, 'Ökostrom');
  });

  test('Löschen entfernt den Vertrag und seine Zahlungen, sonst nichts', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    await repo.zahlungErfassen(vertrag: 'Strom', datum: DateTime.utc(2026, 11, 2), betrag: 95);
    await repo.zahlungErfassen(vertrag: 'Gas', datum: DateTime.utc(2026, 11, 3), betrag: 60);
    final strom = (await repo.beobachteVertraege().first).firstWhere((v) => v.name == 'Strom');

    await repo.loeschen(strom);

    expect((await repo.beobachteVertraege().first).map((v) => v.name), ['Gas']);
    expect((await repo.beobachteZahlungen().first).map((z) => z.zuordnung), ['Gas']);
  });

  test('beim Umbenennen zieht die Handwahl offener Importzeilen mit um', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    await handwahl('Abschlag Strom', zahlungsartVertrag, 'Strom');
    await handwahl('Abschlag Gas', zahlungsartVertrag, 'Gas');
    // Ein Kredit darf denselben Namen tragen; seine Zuordnung bleibt unberührt.
    await handwahl('Rate', 'Kreditrate', 'Strom');
    final strom = (await repo.beobachteVertraege().first).firstWhere((v) => v.name == 'Strom');

    await repo.speichern(vertrag('Ökostrom'), bisher: strom);

    expect(await handwahlen(), {
      'Abschlag Strom': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Ökostrom'),
      'Abschlag Gas': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Gas'),
      'Rate': ('Energie', 'Zahlungen', 'Kreditrate', 'Strom'),
    });
  });

  test('Löschen leert die Handwahl offener Importzeilen', () async {
    await repo.speichern(vertrag('Strom'));
    await repo.speichern(vertrag('Gas'));
    await handwahl('Abschlag Strom', zahlungsartVertrag, 'Strom');
    await handwahl('Abschlag Gas', zahlungsartVertrag, 'Gas');
    await handwahl('Rate', 'Kreditrate', 'Strom');
    final strom = (await repo.beobachteVertraege().first).firstWhere((v) => v.name == 'Strom');

    await repo.loeschen(strom);

    expect(await handwahlen(), {
      // Kategorie und Ziel bleiben gewählt; nur der Vertrag steht wieder auf „nach Vorschlag“.
      'Abschlag Strom': ('Energie', 'Zahlungen', '', ''),
      'Abschlag Gas': ('Energie', 'Zahlungen', zahlungsartVertrag, 'Gas'),
      'Rate': ('Energie', 'Zahlungen', 'Kreditrate', 'Strom'),
    });
  });

  test('eine Zahlung auf einen unbekannten Vertrag wird abgelehnt', () async {
    await repo.speichern(vertrag('Strom'));
    // Ein gleichnamiger Kredit ist kein Vertrag.
    await db.into(db.kredite).insert(KrediteCompanion.insert(
          name: 'Auto',
          kreditsumme: 18000,
          zinssatz: 0.049,
          laufzeitMonate: 60,
          ersteRate: DateTime.utc(2024, 4, 15),
        ));

    for (final name in ['Gas', 'Auto', 'strom', '']) {
      await expectLater(
        repo.zahlungErfassen(vertrag: name, datum: DateTime.utc(2026, 11, 2), betrag: 95),
        throwsA(isA<ZahlungszielFehlt>()
            .having((f) => f.kredit, 'kredit', isFalse)
            .having((f) => f.name, 'name', name)
            .having((f) => '$f', 'Text', 'Den Vertrag „$name“ gibt es nicht mehr.')),
      );
    }
    expect(await db.select(db.zahlungen).get(), isEmpty);
  });
}
