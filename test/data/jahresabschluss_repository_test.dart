import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:flutter_test/flutter_test.dart';

JahreCompanion _jahr(int jahr, {double einnahmen = 70000, double? steuer}) =>
    JahreCompanion.insert(
      jahr: Value(jahr),
      einnahmen: einnahmen,
      ausgaben: 45000,
      gesamtvermoegen: 40000,
      schulden: 5000,
      steuerErgebnis: Value(steuer),
    );

void main() {
  // Die Tests zu Archiv und Migration öffnen bewusst weitere Datenbanken.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late JahresabschlussRepository repo;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = JahresabschlussRepository(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
  });
  tearDown(() => db.close());

  Future<List<int>> jahre() async => [for (final j in await repo.beobachteJahre().first) j.jahr];

  group('archivierte Jahre', () {
    test('kommen nach Jahr sortiert, mit leeren Ergebnissen für Steuer und Nebenkosten', () async {
      expect(await repo.beobachteJahre().first, isEmpty);

      await repo.speichereJahr(_jahr(2024, steuer: -350));
      await repo.speichereJahr(_jahr(2022));
      expect(await jahre(), [2022, 2024]);

      final zeilen = await repo.beobachteJahre().first;
      expect((zeilen[0].steuerErgebnis, zeilen[0].nebenkostenErgebnis), (null, null));
      expect((zeilen[0].zinskosten, zeilen[0].notiz), (0, ''));
      expect(zeilen[1].steuerErgebnis, -350);
    });

    test('ändern behält die Zeile, ein neues Jahr verschiebt sie', () async {
      await repo.speichereJahr(_jahr(2023));
      await repo.speichereJahr(_jahr(2023, einnahmen: 71000), bisherigesJahr: 2023);
      expect((await repo.beobachteJahre().first).single.einnahmen, 71000);

      await repo.speichereJahr(_jahr(2021, einnahmen: 71000), bisherigesJahr: 2023);
      expect(await jahre(), [2021]);
    });

    test('ein vergebenes Jahr wird abgelehnt und nichts geändert', () async {
      await repo.speichereJahr(_jahr(2022));
      await repo.speichereJahr(_jahr(2023, einnahmen: 80000));

      await expectLater(repo.speichereJahr(_jahr(2023)), throwsA(isA<JahrVergeben>()));
      await expectLater(
        repo.speichereJahr(_jahr(2023), bisherigesJahr: 2022),
        throwsA(isA<JahrVergeben>().having((f) => f.jahr, 'jahr', 2023)),
      );
      final zeilen = await repo.beobachteJahre().first;
      expect([for (final z in zeilen) (z.jahr, z.einnahmen)], [(2022, 70000), (2023, 80000)]);
    });

    test('löschen entfernt nur das genannte Jahr', () async {
      await repo.speichereJahr(_jahr(2022));
      await repo.speichereJahr(_jahr(2023));
      await repo.loescheJahr(2022);
      expect(await jahre(), [2023]);
    });
  });

  group('Checkliste', () {
    test('abhaken, zurücknehmen und zurücksetzen', () async {
      expect(await repo.beobachteErledigt().first, isEmpty);

      await repo.setzeErledigt('buchungen', true);
      await repo.setzeErledigt('buchungen', true);
      await repo.setzeErledigt('budgets', true);
      expect(await repo.beobachteErledigt().first, {'buchungen', 'budgets'});

      await repo.setzeErledigt('buchungen', false);
      expect(await repo.beobachteErledigt().first, {'budgets'});

      await db.setzeEinstellung(Einstellung.checklisteJahr, '2025');
      await repo.checklisteZuruecksetzen();
      expect(await repo.beobachteErledigt().first, isEmpty);
      // Die Liste gehört wieder zum Planjahr.
      expect(await db.einstellung(Einstellung.checklisteJahr), '');
    });
  });

  group('Jahr abschließen', () {
    test('archiviert das Jahr, wechselt das Planjahr und löscht keine Daten', () async {
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 3, 5),
            beschreibung: 'Einkauf',
            kategorie: 'Lebensmittel',
            typ: 'Ausgabe',
            betrag: 42,
          ));
      await repo.setzeErledigt('buchungen', true);

      final ergebnis = await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 82428.07, steuer: 1200),
        anfangssaldo: 34205.15,
      );

      expect((ergebnis.jahr, ergebnis.neuesPlanjahr), (2026, 2027));
      // Eine Datenbank im Arbeitsspeicher hat keine Datei, die sich kopieren ließe.
      expect(ergebnis.archivdatei, isNull);

      final zeile = (await repo.beobachteJahre().first).single;
      expect((zeile.jahr, zeile.einnahmen, zeile.steuerErgebnis), (2026, 82428.07, 1200));
      expect(await db.einstellung(Einstellung.planjahr), '2027');
      expect(double.parse(await db.einstellung(Einstellung.anfangssaldo)), 34205.15);
      // Die Liste bleibt beim abgeschlossenen Jahr und behält ihre Haken.
      expect(await db.einstellung(Einstellung.checklisteJahr), '2026');
      // Auch die Steuerschätzung bleibt dort, bis die Erklärung abgegeben ist.
      expect(await db.einstellung(Einstellung.steuerjahr), '2026');
      expect(await repo.beobachteErledigt().first, {'buchungen'});
      expect(await db.select(db.buchungen).get(), hasLength(1));
    });

    test('ein erneuter Abschluss ersetzt die Jahreswerte', () async {
      await repo.jahrAbschliessen(werte: _jahr(2026, einnahmen: 80000), anfangssaldo: 1000);
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      await repo.jahrAbschliessen(werte: _jahr(2026, einnahmen: 81000), anfangssaldo: 2000);

      expect((await repo.beobachteJahre().first).single.einnahmen, 81000);
      expect(await db.einstellung(Einstellung.anfangssaldo), '2000.0');
    });

    test('eine Liste von einem früheren Jahreswechsel beginnt neu', () async {
      await repo.jahrAbschliessen(werte: _jahr(2026), anfangssaldo: 0);
      await repo.setzeErledigt('anfangssaldo', true);

      // Ein Jahr später, ohne dass die Liste zurückgesetzt wurde.
      await repo.jahrAbschliessen(werte: _jahr(2027), anfangssaldo: 0);

      expect(await repo.beobachteErledigt().first, isEmpty);
      expect(await db.einstellung(Einstellung.checklisteJahr), '2027');
      expect(await db.einstellung(Einstellung.planjahr), '2028');
      // Ein gewähltes Steuerjahr rückt nicht von selbst weiter.
      expect(await db.einstellung(Einstellung.steuerjahr), '2026');
    });

    test('ohne Archivkopie bleibt alles, wie es war', () async {
      final ohneArchiv = JahresabschlussRepository(
        db,
        archivkopie: (_) => throw const FileSystemException('Datenträger voll'),
      );
      await repo.speichereJahr(_jahr(2025));

      await expectLater(
        ohneArchiv.jahrAbschliessen(werte: _jahr(2026), anfangssaldo: 500),
        throwsA(isA<FileSystemException>()),
      );
      expect(await jahre(), [2025]);
      expect(await db.einstellung(Einstellung.planjahr), '2026');
      expect(await db.einstellung(Einstellung.anfangssaldo), '0');
      expect(await db.einstellung(Einstellung.checklisteJahr), '');

      // War das Jahr schon archiviert, gelten wieder seine alten Werte.
      await repo.speichereJahr(_jahr(2026, einnahmen: 60000));
      await expectLater(
        ohneArchiv.jahrAbschliessen(werte: _jahr(2026, einnahmen: 99000), anfangssaldo: 500),
        throwsA(isA<FileSystemException>()),
      );
      expect((await repo.beobachteJahre().first).last.einnahmen, 60000);
    });

    test('legt neben der Datenbankdatei eine vollständige Kopie ab', () async {
      final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
      addTearDown(() => ordner.deleteSync(recursive: true));
      final datei = AppDatenbank(NativeDatabase(File('${ordner.path}/finanzplanung.sqlite')));
      addTearDown(datei.close);
      await datei.setzeEinstellung(Einstellung.planjahr, '2026');
      await datei
          .into(datei.zaehler)
          .insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
      final dateiRepo = JahresabschlussRepository(datei);

      final ergebnis =
          await dateiRepo.jahrAbschliessen(werte: _jahr(2026, einnahmen: 82000), anfangssaldo: 100);

      final archivdatei = File(ergebnis.archivdatei!);
      expect(archivdatei.existsSync(), isTrue);
      expect(archivdatei.parent.path, ordner.path);
      expect(archivdatei.uri.pathSegments.last, 'finanzplanung-archiv-2026.sqlite');

      // Das Archiv enthält die Jahreswerte und den Stand vor dem Jahreswechsel.
      final archiv = AppDatenbank(NativeDatabase(archivdatei));
      addTearDown(archiv.close);
      expect((await archiv.select(archiv.jahre).getSingle()).einnahmen, 82000);
      expect(await archiv.einstellung(Einstellung.planjahr), '2026');
      expect((await archiv.select(archiv.zaehler).getSingle()).name, 'Strom');
      expect(await datei.einstellung(Einstellung.planjahr), '2027');

      // Ein zweiter Abschluss desselben Jahres überschreibt das erste Archiv nicht.
      final zweites = await dateiRepo.jahrAbschliessen(werte: _jahr(2026), anfangssaldo: 100);
      expect(
        File(zweites.archivdatei!).uri.pathSegments.last,
        'finanzplanung-archiv-2026-2.sqlite',
      );
      expect(archivdatei.existsSync(), isTrue);
      // Von den vorläufigen Namen, unter denen die Kopien entstehen, bleibt nichts.
      expect(
        [for (final eintrag in ordner.listSync()) eintrag.uri.pathSegments.last]..sort(),
        [
          'finanzplanung-archiv-2026-2.sqlite',
          'finanzplanung-archiv-2026.sqlite',
          'finanzplanung.sqlite',
        ],
      );
    });
  });

  test('eine Datenbank der Version 6 bekommt Jahre, Checkliste und die neuen Einstellungen',
      () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v6.sqlite');

    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.into(alt.zaehler).insert(ZaehlerCompanion.insert(name: 'Strom', medium: 'Strom'));
    await alt.customStatement('DROP TABLE jahre');
    await alt.customStatement('DROP TABLE erledigte_aufgaben');
    await alt.customStatement(
      "DELETE FROM einstellungen WHERE schluessel IN ('inflation_prozent', 'checkliste_jahr')",
    );
    await alt.customStatement('PRAGMA user_version = 6');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    final neuesRepo = JahresabschlussRepository(neu);
    expect(await neuesRepo.beobachteJahre().first, isEmpty);
    expect(await neuesRepo.beobachteErledigt().first, isEmpty);
    expect(await neu.einstellung(Einstellung.inflationProzent), '2.2');
    expect(await neu.einstellung(Einstellung.checklisteJahr), '');

    await neuesRepo.speichereJahr(_jahr(2025));
    await neuesRepo.setzeErledigt('budgets', true);
    expect((await neuesRepo.beobachteJahre().first).single.jahr, 2025);
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
  });
}
