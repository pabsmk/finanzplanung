import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/nebenkosten_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late NebenkostenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = NebenkostenRepository(db);
  });
  tearDown(() => db.close());

  test('Eckdaten: erst leer, dann eine Zeile, die sich stückweise ändern lässt', () async {
    expect(await repo.beobachteEckdaten().first, isNull);

    await repo.speichereEckdaten(NebenkosteneckdatenCompanion(
      von: Value(DateTime.utc(2025, 1, 1)),
      bis: Value(DateTime.utc(2025, 12, 31)),
      wohnflaeche: const Value(85),
      wohnflaecheHaus: const Value(640),
    ));
    var e = (await repo.beobachteEckdaten().first)!;
    // Nicht genannte Felder starten mit ihren Vorgaben.
    expect((e.wohnform, e.personen, e.einheiten, e.vorauszahlungMonat, e.erhaltenAm),
        ('Miete', 1, 1, 0, null));

    await repo.speichereEckdaten(const NebenkosteneckdatenCompanion(
      vorauszahlungMonat: Value(340),
      personen: Value(3),
    ));
    e = (await repo.beobachteEckdaten().first)!;
    expect((e.vorauszahlungMonat, e.personen, e.wohnflaeche, e.bis),
        (340, 3, 85, DateTime.utc(2025, 12, 31)));
    expect(await db.select(db.nebenkosteneckdaten).get(), hasLength(1));
  });

  test('Positionen: anlegen mit Vorgaben, ändern, löschen', () async {
    await repo.speicherePosition(NebenkostenpositionenCompanion.insert(
      kostenart: 'Grundsteuer',
      schluessel: 'Wohnfläche',
      kostenHaus: const Value(3200),
    ));
    await repo.speicherePosition(
        NebenkostenpositionenCompanion.insert(kostenart: 'Aufzug', schluessel: 'Einheiten'));
    var liste = await repo.beobachtePositionen().first;
    expect(liste.map((p) => (p.kostenart, p.umlagefaehig, p.art35a, p.vorjahrAnteil)),
        [('Grundsteuer', true, '–', null), ('Aufzug', true, '–', null)]);

    await repo.speicherePosition(
      const NebenkostenpositionenCompanion(umlagefaehig: Value(false), kostenHaus: Value(800)),
      id: liste.last.id,
    );
    await repo.loeschePosition(liste.first.id);
    liste = await repo.beobachtePositionen().first;
    expect((liste.single.kostenart, liste.single.umlagefaehig, liste.single.kostenHaus),
        ('Aufzug', false, 800));
  });

  test('die Vorlage legt die üblichen Kostenarten ohne Beträge an', () async {
    await repo.standardkostenartenAnlegen();

    final liste = await repo.beobachtePositionen().first;
    expect(liste, hasLength(16));
    expect(liste.every((p) => p.kostenHaus == 0 && p.vorjahrAnteil == null), isTrue);
    final grundsteuer = liste.first;
    expect((grundsteuer.kostenart, grundsteuer.betrkv, grundsteuer.schluessel),
        ('Grundsteuer', '§ 2 Nr. 1', 'Wohnfläche'));
    // Verwaltung und Kabel-TV sind als nicht umlagefähig vorbelegt.
    expect(liste.where((p) => !p.umlagefaehig).map((p) => p.kostenart),
        ['Kabel-TV (Sammelvertrag)', 'Verwaltungskosten']);
    expect(liste.firstWhere((p) => p.kostenart == 'Hausreinigung').art35a, 'Haushaltsnah');
  });

  test('eine Datenbank der Version 4 bekommt die Tabellen der Nebenkosten nachgerüstet', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v4.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    await alt.customStatement('DROP TABLE nebenkostenpositionen');
    await alt.customStatement('DROP TABLE nebenkosteneckdaten');
    await alt.customStatement('PRAGMA user_version = 4');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = NebenkostenRepository(neu);
    await neuesRepo.speichereEckdaten(const NebenkosteneckdatenCompanion(wohnflaeche: Value(85)));
    await neuesRepo.standardkostenartenAnlegen();
    expect((await neuesRepo.beobachteEckdaten().first)!.wohnflaeche, 85);
    expect(await neuesRepo.beobachtePositionen().first, hasLength(16));
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
  });
}
