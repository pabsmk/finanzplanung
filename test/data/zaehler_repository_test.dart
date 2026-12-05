import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zaehler_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late ZaehlerRepository repo;

  Future<int> zaehler(String name) async {
    await repo.speichereZaehler(ZaehlerCompanion.insert(name: name, medium: 'Strom'));
    return (await repo.beobachteZaehler().first).firstWhere((z) => z.name == name).id;
  }

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZaehlerRepository(db);
  });
  tearDown(() => db.close());

  test('Zähler: anlegen mit Vorgaben, ändern, Namen sind eindeutig', () async {
    final strom = await zaehler('Strom Haushalt');
    final wasser = await zaehler('Kaltwasser');
    final neu = (await repo.beobachteZaehler().first).first;
    expect((neu.arbeitspreis, neu.abschlagMonat, neu.abrechnungsbeginn, neu.standBeiBeginn),
        (0, 0, null, null));

    expect(
      () => repo.speichereZaehler(ZaehlerCompanion.insert(name: 'Kaltwasser', medium: 'Wasser')),
      throwsA(isA<ZaehlernameVergeben>()),
    );
    expect(
      () => repo.speichereZaehler(const ZaehlerCompanion(name: Value('Kaltwasser')), id: strom),
      throwsA(isA<ZaehlernameVergeben>()),
    );
    // Den eigenen Namen zu behalten ist kein Konflikt.
    await repo.speichereZaehler(
      const ZaehlerCompanion(name: Value('Kaltwasser'), arbeitspreis: Value(4.2)),
      id: wasser,
    );
    final liste = await repo.beobachteZaehler().first;
    expect(liste.map((z) => (z.name, z.arbeitspreis)), [('Strom Haushalt', 0.0), ('Kaltwasser', 4.2)]);
  });

  test('Ablesungen: neueste zuerst, je Zähler und Tag nur eine', () async {
    final strom = await zaehler('Strom');
    final gas = await zaehler('Gas');
    final erster = DateTime.utc(2026, 11, 1);
    await repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46312);
    await repo.speichereStand(zaehlerId: strom, datum: DateTime.utc(2026, 12, 1), stand: 46585);
    // Derselbe Tag bei einem anderen Zähler ist erlaubt.
    await repo.speichereStand(zaehlerId: gas, datum: erster, stand: 16210, notiz: 'geschätzt');

    expect(
      () => repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46400),
      throwsA(isA<AblesungVorhanden>()),
    );
    var staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.zaehlerId, s.stand)),
        [(strom, 46585.0), (strom, 46312.0), (gas, 16210.0)]);

    // Ändern: Stand korrigieren, Datum bleibt.
    final alt = staende.firstWhere((s) => s.zaehlerId == strom && s.datum == erster);
    await repo.speichereStand(zaehlerId: strom, datum: erster, stand: 46320, id: alt.id);
    await repo.loescheStand(staende.first.id);
    staende = await repo.beobachteStaende().first;
    expect(staende.map((s) => (s.stand, s.notiz)), [(46320.0, ''), (16210.0, 'geschätzt')]);
  });

  test('mit dem Zähler gehen seine Ablesungen', () async {
    final strom = await zaehler('Strom');
    final gas = await zaehler('Gas');
    await repo.speichereStand(zaehlerId: strom, datum: DateTime.utc(2026, 12, 1), stand: 1);
    await repo.speichereStand(zaehlerId: gas, datum: DateTime.utc(2026, 12, 1), stand: 2);

    await repo.loescheZaehler(strom);

    expect((await repo.beobachteZaehler().first).single.name, 'Gas');
    expect((await repo.beobachteStaende().first).single.zaehlerId, gas);
  });

  test('eine Datenbank der Version 3 bekommt die Zählertabellen nachgerüstet', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v3.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.sparziele).insert(SparzieleCompanion.insert(name: 'Urlaub', zielbetrag: 3000));
    await alt.customStatement('DROP TABLE zaehlerstaende');
    await alt.customStatement('DROP TABLE zaehler');
    await alt.customStatement('PRAGMA user_version = 3');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = ZaehlerRepository(neu);
    await neuesRepo.speichereZaehler(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    final id = (await neuesRepo.beobachteZaehler().first).single.id;
    await neuesRepo.speichereStand(zaehlerId: id, datum: DateTime.utc(2026, 12, 1), stand: 1);
    expect(await neuesRepo.beobachteStaende().first, hasLength(1));
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.sparziele).getSingle()).name, 'Urlaub');
  });
}
