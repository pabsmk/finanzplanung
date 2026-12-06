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

  group('Monatsstand mit den neuen Spalten', () {
    final oktober = DateTime.utc(2026, 10, 31);
    final november = DateTime.utc(2026, 11, 30);
    final dezember = DateTime.utc(2026, 12, 31);

    Future<VermoegensstandZeile> stand(DateTime monat) =>
        (db.select(db.vermoegensstaende)..where((s) => s.monat.equalsValue(monat))).getSingle();

    test('alle Spalten kommen an und zurück, leere als null', () async {
      await repo.speichereStand(
        monat: november,
        vermoegen: 71250,
        schulden: 11740.39,
        liquide: 18450.25,
        kontostand: 2315.87,
        sparziele: 6300,
      );
      await repo.speichereStand(monat: oktober, vermoegen: 70200, schulden: 13700);

      final staende = await repo.beobachteStaende().first;
      expect(
        staende.map((s) => (s.monat, s.vermoegen, s.schulden, s.liquide, s.kontostand,
            s.sparziele, s.automatischAm)),
        [
          (november, 71250.0, 11740.39, 18450.25, 2315.87, 6300.0, null),
          (oktober, 70200.0, 13700.0, null, null, null, null),
        ],
      );
    });

    test('ersetzt ein Stand desselben Monats den alten, verschwinden auch leere Beträge',
        () async {
      await repo.speichereStand(
          monat: november, vermoegen: 1, schulden: 2, liquide: 3, kontostand: 4, sparziele: 5);
      await repo.speichereStand(monat: november, vermoegen: 6, schulden: 7, kontostand: 8);

      final s = await stand(november);
      expect(
        (s.vermoegen, s.schulden, s.liquide, s.kontostand, s.sparziele),
        (6, 7, null, 8, null),
      );
    });

    test('von Hand gespeichert gilt ein automatischer Stand als geprüft', () async {
      expect(
        await repo.halteJahresendstandFest(
            jahr: 2026, vermoegen: 1, schulden: 2, am: DateTime(2027, 1, 2, 9, 30)),
        isTrue,
      );
      expect((await stand(dezember)).automatischAm, DateTime.utc(2027, 1, 2));

      await repo.speichereStand(
          monat: dezember, vermoegen: 3, schulden: 2, bisherigerMonat: dezember);
      final s = await stand(dezember);
      expect((s.vermoegen, s.automatischAm), (3, null));
    });

    test('ein anderer Monat beim Bearbeiten zieht den Stand um', () async {
      await repo.speichereStand(monat: oktober, vermoegen: 70200, schulden: 13700, liquide: 1);
      await repo.speichereStand(monat: november, vermoegen: 71250, schulden: 11740.39);

      await repo.speichereStand(
        monat: dezember,
        vermoegen: 72000,
        schulden: 11200,
        liquide: 1,
        bisherigerMonat: oktober,
      );
      final staende = await repo.beobachteStaende().first;
      expect(staende.map((s) => (s.monat, s.vermoegen, s.liquide)), [
        (dezember, 72000.0, 1.0),
        (november, 71250.0, null),
      ]);

      // Derselbe Monat, nur als Ortszeit: Es bleibt bei einem Stand.
      await repo.speichereStand(
        monat: dezember,
        vermoegen: 72100,
        schulden: 11200,
        bisherigerMonat: DateTime(2026, 12, 31),
      );
      expect((await repo.beobachteStaende().first).map((s) => (s.monat, s.vermoegen)), [
        (dezember, 72100.0),
        (november, 71250.0),
      ]);
    });

    test('scheitert das Umziehen mittendrin, bleibt der alte Stand', () async {
      await repo.speichereStand(monat: oktober, vermoegen: 70200, schulden: 13700, sparziele: 9);
      await db.customStatement(
        'CREATE TRIGGER stoerung BEFORE INSERT ON vermoegensstaende '
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
      );

      await expectLater(
        repo.speichereStand(
            monat: november, vermoegen: 1, schulden: 1, bisherigerMonat: oktober),
        throwsA(anything),
      );
      final staende = await repo.beobachteStaende().first;
      expect(staende.map((s) => (s.monat, s.vermoegen, s.sparziele)), [(oktober, 70200.0, 9.0)]);
    });

    test('von selbst festhalten: legt an, mit allen Beträgen und gekennzeichnet', () async {
      final neu = await repo.halteJahresendstandFest(
        jahr: 2026,
        vermoegen: 72000,
        schulden: 11200.5,
        liquide: 18000,
        sparziele: 6400,
        am: DateTime.utc(2027, 1, 2),
      );

      expect(neu, isTrue);
      final s = await stand(dezember);
      expect(
        (s.vermoegen, s.schulden, s.liquide, s.kontostand, s.sparziele, s.automatischAm),
        (72000, 11200.5, 18000, null, 6400, DateTime.utc(2027, 1, 2)),
      );
      expect(await db.einstellung(Einstellung.jahresendstandJahr), '2026');
    });

    test('von selbst festhalten überschreibt nie einen vorhandenen Stand', () async {
      await repo.speichereStand(monat: dezember, vermoegen: 70000, schulden: 12000, liquide: 5);

      final neu = await repo.halteJahresendstandFest(
          jahr: 2026, vermoegen: 1, schulden: 1, liquide: 1, am: DateTime.utc(2027, 1, 2));

      expect(neu, isFalse);
      final s = await stand(dezember);
      expect((s.vermoegen, s.schulden, s.liquide, s.automatischAm), (70000, 12000, 5, null));
      // Das Jahr gilt trotzdem als erledigt.
      expect(await db.einstellung(Einstellung.jahresendstandJahr), '2026');
    });

    test('ein zweiter Aufruf tut nichts, und ein gelöschter Stand kommt nicht wieder',
        () async {
      Future<bool> festhalten(double vermoegen) => repo.halteJahresendstandFest(
          jahr: 2026, vermoegen: vermoegen, schulden: 0, am: DateTime.utc(2027, 1, 2));

      expect(await festhalten(1), isTrue);
      expect(await festhalten(2), isFalse);
      expect((await stand(dezember)).vermoegen, 1);

      await repo.loescheStand(dezember);
      expect(await festhalten(3), isFalse);
      expect(await repo.beobachteStaende().first, isEmpty);
    });

    test('ein anderes gemerktes Jahr hindert nicht', () async {
      await db.setzeEinstellung(Einstellung.jahresendstandJahr, '2025');

      expect(
        await repo.halteJahresendstandFest(
            jahr: 2026, vermoegen: 1, schulden: 0, am: DateTime.utc(2027, 1, 2)),
        isTrue,
      );
      expect(await db.einstellung(Einstellung.jahresendstandJahr), '2026');
    });

    test('scheitert das Festhalten, merkt sich die Datenbank das Jahr nicht', () async {
      await db.customStatement(
        'CREATE TRIGGER stoerung BEFORE INSERT ON vermoegensstaende '
        "BEGIN SELECT RAISE(ABORT, 'gestört'); END",
      );

      await expectLater(
        repo.halteJahresendstandFest(
            jahr: 2026, vermoegen: 1, schulden: 0, am: DateTime.utc(2027, 1, 2)),
        throwsA(anything),
      );
      expect(await db.einstellung(Einstellung.jahresendstandJahr), '');
    });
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
