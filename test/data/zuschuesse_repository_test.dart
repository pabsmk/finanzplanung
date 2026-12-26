import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/zuschuesse_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Der Test zur Migration öffnet bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late ZuschuesseRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = ZuschuesseRepository(db);
  });
  tearDown(() => db.close());

  test('ohne Eingaben gibt es keine Zeile; die erste Speicherung setzt die Vorgaben', () async {
    expect(await repo.beobachteAngaben().first, isNull);

    await repo.speichereAngaben(const ZuschussangabenCompanion(bruttokaltmiete: Value(950)));

    final z = (await repo.beobachteAngaben().first)!;
    expect(z.bruttokaltmiete, 950);
    expect((z.mietenstufe, z.erwachsene, z.wohnform, z.alleinerziehend), ('I', 2, 'Miete', false));
    expect((z.szenarioMitglieder, z.szenarioWohnform, z.szenarioEinkommen), (2, 'Miete', null));
    expect(
      [
        z.heizkosten,
        z.unterhalt,
        z.freibetragGrundrente,
        z.wohnflaeche,
        z.zinsen,
        z.tilgung,
        z.grundsteuer,
        z.verwaltungskosten,
        z.kalteNebenkosten,
        z.sonstigeEinkuenfte1,
        z.sonstigeEinkuenfte2,
      ],
      everyElement(0),
    );
    expect(z.schwerbehinderte, 0);
  });

  test('jeder Dialog überschreibt nur seine Spalten – es bleibt bei einer Zeile', () async {
    // Wohnung.
    await repo.speichereAngaben(const ZuschussangabenCompanion(
      mietenstufe: Value('III'),
      wohnform: Value('Eigenheim'),
      bruttokaltmiete: Value(950),
      wohnflaeche: Value(120),
    ));
    // Haushalt.
    await repo.speichereAngaben(const ZuschussangabenCompanion(
      erwachsene: Value(1),
      alleinerziehend: Value(true),
      unterhalt: Value(1200),
    ));
    // Szenario mit eigenem Einkommen.
    await repo.speichereAngaben(const ZuschussangabenCompanion(
      szenarioMitglieder: Value(1),
      szenarioEinkommen: Value(1500),
    ));

    var z = (await repo.beobachteAngaben().first)!;
    expect(
      (z.mietenstufe, z.wohnform, z.bruttokaltmiete, z.wohnflaeche),
      ('III', 'Eigenheim', 950, 120),
    );
    expect((z.erwachsene, z.alleinerziehend, z.unterhalt), (1, true, 1200));
    expect((z.szenarioMitglieder, z.szenarioWohnform, z.szenarioEinkommen), (1, 'Miete', 1500));

    // Ein leeres Feld rechnet das Einkommen wieder aus den Renten.
    await repo.speichereAngaben(const ZuschussangabenCompanion(szenarioEinkommen: Value(null)));
    z = (await repo.beobachteAngaben().first)!;
    expect(z.szenarioEinkommen, isNull);
    expect((z.szenarioMitglieder, z.unterhalt, z.wohnform), (1, 1200, 'Eigenheim'));

    expect(await db.select(db.zuschussangaben).get(), hasLength(1));
  });

  group('Mietenstufe und Freibetrag bestätigen', () {
    Future<String> geprueftAb() => db.einstellung(Einstellung.wohngeldGeprueftAb);
    Future<double?> miete() async => (await repo.beobachteAngaben().first)?.bruttokaltmiete;
    const angaben = ZuschussangabenCompanion(bruttokaltmiete: Value(550));

    test('beim Speichern nur, wenn das Jahr genannt ist', () async {
      await repo.speichereAngaben(angaben);
      expect((await miete(), await geprueftAb()), (550, ''));
      await repo.speichereAngaben(
        const ZuschussangabenCompanion(bruttokaltmiete: Value(600)),
        geprueftAb: 2027,
      );
      expect((await miete(), await geprueftAb()), (600, '2027'));
      await repo.speichereAngaben(angaben);
      expect(await geprueftAb(), '2027');
    });

    test('ohne die Angaben zu ändern', () async {
      await repo.bestaetigeWohngeldangaben(2027);
      expect((await miete(), await geprueftAb()), (null, '2027'));
      await repo.bestaetigeWohngeldangaben(2028);
      expect(await geprueftAb(), '2028');
    });

    test('vor 2027 wirft beides und schreibt nichts', () async {
      await expectLater(
        repo.speichereAngaben(angaben, geprueftAb: 2026),
        throwsArgumentError,
      );
      await expectLater(repo.bestaetigeWohngeldangaben(2026), throwsArgumentError);
      expect((await miete(), await geprueftAb()), (null, ''));
    });

    test('scheitert die Bestätigung, bleiben auch die Angaben beim Alten', () async {
      await repo.speichereAngaben(angaben);
      await db.customStatement('CREATE TRIGGER sperre BEFORE UPDATE ON einstellungen '
          "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
      await expectLater(
        repo.speichereAngaben(
          const ZuschussangabenCompanion(bruttokaltmiete: Value(600)),
          geprueftAb: 2027,
        ),
        throwsA(isA<Object>()),
      );
      expect((await miete(), await geprueftAb()), (550, ''));
    });
  });

  test('eine Datenbank der Version 9 bekommt die Tabelle und behält ihre Daten', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v9.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    await alt.customStatement('DROP TABLE zuschussangaben');
    await alt.customStatement('PRAGMA user_version = 9');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = ZuschuesseRepository(neu);
    expect(await neuesRepo.beobachteAngaben().first, isNull);

    await neuesRepo.speichereAngaben(const ZuschussangabenCompanion(mietenstufe: Value('IV')));
    expect((await neuesRepo.beobachteAngaben().first)!.mietenstufe, 'IV');
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
  });
}
