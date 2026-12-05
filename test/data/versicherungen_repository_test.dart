import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/versicherungen.dart';
import 'package:finanzplanung/data/versicherungen_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late VersicherungenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = VersicherungenRepository(db);
  });
  tearDown(() => db.close());

  test('eine neue Datenbank startet mit der Bedarfsliste der Finanzmappe', () async {
    final liste = await repo.beobachte().first;

    expect(liste, hasLength(14));
    expect(
      [for (final v in liste) v.bezeichnung],
      [for (final v in bedarfsliste) v.bezeichnung],
    );
    final kranken = liste.firstWhere((v) => v.bezeichnung == 'Krankenversicherung');
    expect(
      (kranken.prioritaet, kranken.suchbegriff, kranken.relevanz, kranken.manuellVorhanden),
      ('Muss', 'Kranken', 'ja', true),
    );
    expect(kranken.empfehlung, 'gesetzlich über Arbeitgeber/Rente – Pflicht');
    final kfz = liste.firstWhere((v) => v.bezeichnung == 'Kfz-Haftpflicht');
    expect((kfz.relevanz, kfz.manuellVorhanden), ('kfz', false));
  });

  test('anlegen, ändern und löschen', () async {
    await repo.speichere(VersicherungenCompanion.insert(bezeichnung: 'Tierhalterhaftpflicht'));
    var neu = (await repo.beobachte().first).last;
    // Vorgaben für alles, was nicht genannt ist.
    expect(
      (neu.bezeichnung, neu.prioritaet, neu.suchbegriff, neu.relevanz, neu.manuellVorhanden),
      ('Tierhalterhaftpflicht', 'Sinnvoll', '', 'ja', false),
    );

    await repo.speichere(
      const VersicherungenCompanion(suchbegriff: Value('Tierhalter'), prioritaet: Value('Muss')),
      id: neu.id,
    );
    neu = (await repo.beobachte().first).last;
    expect((neu.bezeichnung, neu.prioritaet, neu.suchbegriff), (
      'Tierhalterhaftpflicht',
      'Muss',
      'Tierhalter',
    ));

    await repo.loesche(neu.id);
    final liste = await repo.beobachte().first;
    expect(liste, hasLength(14));
    expect(liste.map((v) => v.bezeichnung), isNot(contains('Tierhalterhaftpflicht')));
  });

  test('die Standardliste lässt sich in eine leere Liste laden', () async {
    await db.delete(db.versicherungen).go();
    expect(await repo.beobachte().first, isEmpty);

    await repo.standardlisteAnlegen();

    expect(
      [for (final v in await repo.beobachte().first) v.bezeichnung],
      [for (final v in bedarfsliste) v.bezeichnung],
    );
  });

  test('eine Datenbank der Version 11 bekommt Tabelle und Bedarfsliste und behält ihre Daten',
      () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v11.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    await alt.into(alt.szenarioangaben).insert(
          SzenarioangabenCompanion.insert(id: const Value(1), eigenesErsatz: const Value(450)),
        );
    await alt.customStatement('DROP TABLE versicherungen');
    await alt.customStatement('PRAGMA user_version = 11');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final liste = await VersicherungenRepository(neu).beobachte().first;
    expect(liste, hasLength(14));
    expect(liste.first.bezeichnung, 'Privathaftpflicht');
    expect(liste.where((v) => v.manuellVorhanden).map((v) => v.bezeichnung), [
      'Krankenversicherung',
    ]);
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
    expect((await neu.select(neu.szenarioangaben).getSingle()).eigenesErsatz, 450);
  });
}
