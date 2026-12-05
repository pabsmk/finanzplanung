import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/baufinanzierung_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';

BaufinanzierungenCompanion _darlehen({double betrag = 280000, bool? aktiv}) =>
    BaufinanzierungenCompanion.insert(
      aktiv: aktiv == null ? const Value.absent() : Value(aktiv),
      darlehen: betrag,
      sollzins: 0.034,
      tilgung: 0.02,
      ersteRate: DateTime.utc(2017, 5, 1),
      bindungJahre: 10,
    );

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late BaufinanzierungRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = BaufinanzierungRepository(db);
  });
  tearDown(() => db.close());

  test('erst leer, dann ein Darlehen mit den Vorgaben der Mappe', () async {
    expect(await repo.beobachte().first, isNull);

    await repo.speichere(_darlehen());
    final d = (await repo.beobachte().first)!;
    expect((d.darlehen, d.sollzins, d.tilgung, d.ersteRate, d.bindungJahre),
        (280000, 0.034, 0.02, DateTime.utc(2017, 5, 1), 10));
    // Nicht genannte Felder starten wie im Blatt Baufinanzierung.
    expect((d.aktiv, d.sondertilgung, d.restlaufzeitJahre, d.stressZins, d.anschlussZins),
        (false, 0, 15, 0.05, 0.04));
  });

  test('erneutes Speichern ersetzt das Darlehen, Löschen entfernt es', () async {
    await repo.speichere(_darlehen());
    await repo.speichere(_darlehen(betrag: 300000, aktiv: true));

    final zeilen = await db.select(db.baufinanzierungen).get();
    expect(zeilen.map((z) => (z.id, z.darlehen, z.aktiv)), [(1, 300000, true)]);

    await repo.loesche();
    expect(await repo.beobachte().first, isNull);
  });

  test('eine Datenbank der Version 5 bekommt die Tabelle der Baufinanzierung nachgerüstet',
      () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v5.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    await alt.customStatement('DROP TABLE baufinanzierungen');
    await alt.customStatement('PRAGMA user_version = 5');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = BaufinanzierungRepository(neu);
    expect(await neuesRepo.beobachte().first, isNull);
    await neuesRepo.speichere(_darlehen());
    expect((await neuesRepo.beobachte().first)!.darlehen, 280000);
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
  });
}
