import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/szenarien_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late SzenarienRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = SzenarienRepository(db);
  });
  tearDown(() => db.close());

  test('ohne Eingaben gibt es keine Zeile; die erste Speicherung setzt die Vorgaben', () async {
    expect(await repo.beobachteAngaben().first, isNull);

    await repo.speichereAngaben(const SzenarioangabenCompanion(eigenesMehrausgaben: Value(250)));

    final z = (await repo.beobachteAngaben().first)!;
    expect(z.eigenesMehrausgaben, 250);
    // Die Annahmen der Finanzmappe.
    expect(
      (z.algOhneKind, z.algMitKind, z.abschlagJeMonat, z.fruehesterRentenbeginn),
      (0.6, 0.67, 0.003, 63),
    );
    expect(
      [
        z.mehrausgabenJobverlust1,
        z.mehrausgabenJobverlust2,
        z.mehrausgabenRente63,
        z.eigenesWegfall,
        z.eigenesErsatz,
      ],
      everyElement(0),
    );
  });

  test('jeder Dialog überschreibt nur seine Spalten – es bleibt bei einer Zeile', () async {
    // Annahmen.
    await repo.speichereAngaben(const SzenarioangabenCompanion(
      algOhneKind: Value(0.55),
      fruehesterRentenbeginn: Value(64),
    ));
    // Mehr- und Minderausgaben.
    await repo.speichereAngaben(const SzenarioangabenCompanion(
      mehrausgabenJobverlust1: Value(-80),
      mehrausgabenRente63: Value(-120),
    ));
    // Eigenes Szenario.
    await repo.speichereAngaben(const SzenarioangabenCompanion(
      eigenesWegfall: Value(900),
      eigenesErsatz: Value(300),
    ));

    var z = (await repo.beobachteAngaben().first)!;
    expect((z.algOhneKind, z.algMitKind, z.fruehesterRentenbeginn), (0.55, 0.67, 64));
    expect(
      (z.mehrausgabenJobverlust1, z.mehrausgabenJobverlust2, z.mehrausgabenRente63),
      (-80, 0, -120),
    );
    expect((z.eigenesWegfall, z.eigenesErsatz, z.eigenesMehrausgaben), (900, 300, 0));

    // Ein Wert lässt sich wieder auf 0 setzen, ohne die anderen zu berühren.
    await repo.speichereAngaben(const SzenarioangabenCompanion(mehrausgabenJobverlust1: Value(0)));
    z = (await repo.beobachteAngaben().first)!;
    expect((z.mehrausgabenJobverlust1, z.mehrausgabenRente63, z.eigenesWegfall), (0, -120, 900));

    expect(await db.select(db.szenarioangaben).get(), hasLength(1));
  });

  test('eine Datenbank der Version 10 bekommt die Tabelle und behält ihre Daten', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v10.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    await alt
        .into(alt.zuschussangaben)
        .insert(ZuschussangabenCompanion.insert(id: const Value(1), mietenstufe: const Value('IV')));
    await alt.customStatement('DROP TABLE szenarioangaben');
    await alt.customStatement('PRAGMA user_version = 10');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = SzenarienRepository(neu);
    expect(await neuesRepo.beobachteAngaben().first, isNull);

    await neuesRepo.speichereAngaben(const SzenarioangabenCompanion(eigenesErsatz: Value(450)));
    expect((await neuesRepo.beobachteAngaben().first)!.eigenesErsatz, 450);
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
    expect((await neu.select(neu.zuschussangaben).getSingle()).mietenstufe, 'IV');
  });
}
