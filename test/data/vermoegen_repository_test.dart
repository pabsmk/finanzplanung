import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/vermoegen_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late VermoegenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = VermoegenRepository(db);
  });
  tearDown(() => db.close());

  test('Positionen: anlegen, ändern, löschen', () async {
    await repo.speicherePosition(VermoegenspositionenCompanion.insert(
      bezeichnung: 'Girokonto',
      art: 'Girokonto',
      stand: 3850,
      liquide: const Value(true),
    ));
    await repo.speicherePosition(
        VermoegenspositionenCompanion.insert(bezeichnung: 'Pkw', art: 'Sachwerte', stand: 14500));
    var liste = await repo.beobachtePositionen().first;
    expect(liste.map((p) => (p.bezeichnung, p.liquide, p.standPer)),
        [('Girokonto', true, null), ('Pkw', false, null)]);

    await repo.speicherePosition(
      VermoegenspositionenCompanion(
        stand: const Value(4000),
        standPer: Value(DateTime.utc(2026, 12, 1)),
      ),
      id: liste.first.id,
    );
    await repo.loeschePosition(liste.last.id);
    liste = await repo.beobachtePositionen().first;
    expect((liste.single.stand, liste.single.standPer), (4000, DateTime.utc(2026, 12, 1)));
  });

  test('Sparziele: anlegen mit Vorgaben, ändern, löschen', () async {
    await repo.speichereSparziel(SparzieleCompanion.insert(name: 'Urlaub', zielbetrag: 3000));
    var ziel = (await repo.beobachteSparziele().first).single;
    expect((ziel.prioritaet, ziel.bereitsGespart, ziel.geplanteRate, ziel.zieldatum),
        ('Mittel', 0, 0, null));

    await repo.speichereSparziel(
      SparzieleCompanion(
        bereitsGespart: const Value(800),
        zieldatum: Value(DateTime.utc(2027, 7, 1)),
      ),
      id: ziel.id,
    );
    ziel = (await repo.beobachteSparziele().first).single;
    expect((ziel.bereitsGespart, ziel.zieldatum), (800, DateTime.utc(2027, 7, 1)));

    await repo.loescheSparziel(ziel.id);
    expect(await repo.beobachteSparziele().first, isEmpty);
  });

  test('Monatsstände: neueste zuerst, je Monat nur einer', () async {
    await repo.speichereStand(monat: DateTime.utc(2026, 10, 31), vermoegen: 70200, schulden: 13700);
    await repo.speichereStand(monat: DateTime.utc(2026, 11, 30), vermoegen: 71000, schulden: 12000);
    await repo.speichereStand(monat: DateTime.utc(2026, 11, 30), vermoegen: 71250, schulden: 11740.39);

    final staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.monat, s.vermoegen)),
        [(DateTime.utc(2026, 11, 30), 71250.0), (DateTime.utc(2026, 10, 31), 70200.0)]);

    await repo.loescheStand(DateTime.utc(2026, 10, 31));
    expect(await repo.beobachteStaende().first, hasLength(1));
  });

  test('eine Datenbank der Version 2 bekommt die drei Tabellen nachgerüstet', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v2.sqlite');

    // Stand vor dem Modul Vermögen nachstellen: ohne die Tabellen, Version 2.
    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.budgets).insert(BudgetsCompanion.insert(kategorie: 'Wohnen', betrag: 1150));
    for (final tabelle in ['vermoegenspositionen', 'sparziele', 'vermoegensstaende']) {
      await alt.customStatement('DROP TABLE $tabelle');
    }
    await alt.customStatement('PRAGMA user_version = 2');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = VermoegenRepository(neu);
    await neuesRepo.speichereSparziel(SparzieleCompanion.insert(name: 'Urlaub', zielbetrag: 3000));
    await neuesRepo.speichereStand(monat: DateTime.utc(2026, 11, 30), vermoegen: 1, schulden: 0);
    expect(await neuesRepo.beobachtePositionen().first, isEmpty);
    expect(await neuesRepo.beobachteSparziele().first, hasLength(1));
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.budgets).getSingle()).betrag, 1150);
  });
}
