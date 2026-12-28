import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/data/steuerarchiv.dart';
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart' show Belegperson;
import 'package:flutter_test/flutter_test.dart';

import 'erste_wohnung.dart';
import 'steuererwartung_daten.dart';

JahreCompanion _jahr(int jahr, {double einnahmen = 70000, double? steuer}) =>
    JahreCompanion.insert(
      jahr: Value(jahr),
      einnahmen: einnahmen,
      ausgaben: 45000,
      gesamtvermoegen: 40000,
      schulden: 5000,
      steuerErgebnis: Value(steuer),
    );

/// Eine Zeile mit Werten in allen Spalten, wie ein Abschluss sie schreibt.
JahreCompanion _voll(int jahr, {DateTime? abgeschlossenAm}) => _jahr(jahr, steuer: 820).copyWith(
      nebenkostenErgebnis: const Value(-150),
      zinskosten: const Value(312.4),
      notiz: const Value('nachgetragen'),
      planEinnahmen: const Value(81200),
      planAusgaben: const Value(66900),
      planAbrechnungen: const Value(-180),
      istEinnahmen: const Value(81655.4),
      istAusgaben: const Value(67012.85),
      istMonate: const Value(12),
      quelle: const Value('ist_plus_plan'),
      istMaske: const Value(511),
      werteVonHand: const Value(true),
      tilgung: const Value(4820.5),
      versicherungsbeitraege: const Value(2140),
      liquide: const Value(17250),
      sparzieleAngespart: const Value(5800),
      anfangssaldo: const Value(2100),
      kontostandPlan: const Value(2350),
      kontostandIst: const Value(2315.87),
      standZum: Value(DateTime.utc(jahr, 12, 31)),
      abgeschlossenAm: Value(abgeschlossenAm ?? DateTime.utc(jahr + 1, 2, 14)),
      steuerSchaetzung: const Value(820),
      steuerVorlaeufig: const Value(true),
      nebenkostenSchaetzung: const Value(-150),
      nebenkostenVorlaeufig: const Value(false),
    );

/// Die 22 Spalten, die seit dem Jahresblatt dazugekommen sind, als Liste.
List<Object?> _neueSpalten(JahrZeile z) => [
      z.planEinnahmen, z.planAusgaben, z.planAbrechnungen, z.istEinnahmen, z.istAusgaben,
      z.istMonate, z.quelle, z.istMaske, z.werteVonHand, z.tilgung, z.versicherungsbeitraege,
      z.liquide, z.sparzieleAngespart, z.anfangssaldo, z.kontostandPlan, z.kontostandIst,
      z.standZum, z.abgeschlossenAm, z.steuerSchaetzung, z.steuerVorlaeufig,
      z.nebenkostenSchaetzung, z.nebenkostenVorlaeufig,
    ];

void main() {
  // Die Tests zu Archiv und Migration öffnen bewusst weitere Datenbanken.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late JahresabschlussRepository repo;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2027, 6, 1));
    repo = JahresabschlussRepository(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
  });
  tearDown(() => db.close());

  Future<List<int>> jahre() async => [for (final j in await repo.beobachteJahre().first) j.jahr];

  Future<JahrZeile?> zeile(int jahr) =>
      (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingleOrNull();

  /// Ein endgültiges Steuerergebnis, das nicht aus den Bescheiden stammt; ohne
  /// [betrag] „keine Erklärung“.
  Future<void> steuerVonHand(int jahr, double? betrag) =>
      (db.update(db.jahre)..where((j) => j.jahr.equals(jahr))).write(JahreCompanion(
        steuerErgebnis: Value(betrag),
        steuerVorlaeufig: const Value(false),
      ));

  /// Alles, was Abschluss und Rücknahme ändern könnten.
  Future<(List<JahrZeile>, Map<String, String>, Set<String>)> bestand() async => (
        await db.select(db.jahre).get(),
        {for (final e in await db.select(db.einstellungen).get()) e.schluessel: e.wert},
        await repo.beobachteErledigt().first,
      );

  group('archivierte Jahre', () {
    test('kommen nach Jahr sortiert, mit leeren Ergebnissen für Steuer und Nebenkosten', () async {
      expect(await repo.beobachteJahre().first, isEmpty);

      await repo.speichereJahr(_jahr(2024, steuer: -350), steuerErwartung: keineErwartung);
      await repo.speichereJahr(_jahr(2022), steuerErwartung: keineErwartung);
      expect(await jahre(), [2022, 2024]);

      final zeilen = await repo.beobachteJahre().first;
      expect((zeilen[0].steuerErgebnis, zeilen[0].nebenkostenErgebnis), (null, null));
      expect((zeilen[0].zinskosten, zeilen[0].notiz), (0, ''));
      expect(zeilen[1].steuerErgebnis, -350);
    });

    test('ändern behält die Zeile, ein neues Jahr verschiebt sie', () async {
      await repo.speichereJahr(_jahr(2023), steuerErwartung: keineErwartung);
      await repo.speichereJahr(
        _jahr(2023, einnahmen: 71000),
        bisherigesJahr: 2023,
        steuerErwartung: keineErwartung,
      );
      expect((await repo.beobachteJahre().first).single.einnahmen, 71000);

      await repo.speichereJahr(
        _jahr(2021, einnahmen: 71000),
        bisherigesJahr: 2023,
        steuerErwartung: keineErwartung,
      );
      expect(await jahre(), [2021]);
    });

    test('ein vergebenes Jahr wird abgelehnt und nichts geändert', () async {
      await repo.speichereJahr(_jahr(2022), steuerErwartung: keineErwartung);
      await repo.speichereJahr(
        _jahr(2023, einnahmen: 80000),
        steuerErwartung: keineErwartung,
      );

      await expectLater(
        repo.speichereJahr(_jahr(2023), steuerErwartung: keineErwartung),
        throwsA(isA<JahrVergeben>()),
      );
      await expectLater(
        repo.speichereJahr(
          _jahr(2023),
          bisherigesJahr: 2022,
          steuerErwartung: keineErwartung,
        ),
        throwsA(isA<JahrVergeben>().having((f) => f.jahr, 'jahr', 2023)),
      );
      final zeilen = await repo.beobachteJahre().first;
      expect([for (final z in zeilen) (z.jahr, z.einnahmen)], [(2022, 70000), (2023, 80000)]);
    });

    test('dasselbe Jahr ändert nur die übergebenen Spalten', () async {
      await repo.speichereJahr(_voll(2025), steuerErwartung: keineErwartung);
      final vorher = (await zeile(2025))!;

      await repo.speichereJahr(
        const JahreCompanion(
          jahr: Value(2025),
          einnahmen: Value(80000),
          kontostandIst: Value(null),
        ),
        bisherigesJahr: 2025,
        steuerErwartung: keineErwartung,
      );

      expect(
        await zeile(2025),
        vorher.copyWith(einnahmen: 80000, kontostandIst: const Value(null)),
      );
    });

    test('ein anderes Jahr behält alle Spalten und die Notiz', () async {
      await repo.speichereJahr(
        _voll(2025, abgeschlossenAm: DateTime.utc(2026, 1, 9)),
        steuerErwartung: keineErwartung,
      );
      final vorher = (await zeile(2025))!;
      expect(_neueSpalten(vorher), everyElement(isNotNull));

      await repo.speichereJahr(
        const JahreCompanion(jahr: Value(2024), einnahmen: Value(70500)),
        bisherigesJahr: 2025,
        steuerErwartung: keineErwartung,
      );

      expect(await jahre(), [2024]);
      expect(await zeile(2024), vorher.copyWith(jahr: 2024, einnahmen: 70500));
    });

    test('eine inzwischen gelöschte Zeile entsteht beim Speichern neu', () async {
      await repo.speichereJahr(_jahr(2025), steuerErwartung: keineErwartung);
      await repo.loescheJahr(2025);

      await repo.speichereJahr(
        _jahr(2025, einnahmen: 71000),
        bisherigesJahr: 2025,
        steuerErwartung: keineErwartung,
      );
      expect((await zeile(2025))!.einnahmen, 71000);
    });

    test('löschen entfernt nur das genannte Jahr', () async {
      await repo.speichereJahr(_jahr(2022), steuerErwartung: keineErwartung);
      await repo.speichereJahr(_jahr(2023), steuerErwartung: keineErwartung);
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
        steuerErwartung: keineErwartung,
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
      await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 80000),
        anfangssaldo: 1000,
        steuerErwartung: keineErwartung,
      );
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 81000),
        anfangssaldo: 2000,
        steuerErwartung: keineErwartung,
      );

      expect((await repo.beobachteJahre().first).single.einnahmen, 81000);
      expect(await db.einstellung(Einstellung.anfangssaldo), '2000.0');
    });

    test('eine Liste von einem früheren Jahreswechsel beginnt neu', () async {
      await repo.jahrAbschliessen(
        werte: _jahr(2026),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );
      await repo.setzeErledigt('anfangssaldo', true);

      // Ein Jahr später, ohne dass die Liste zurückgesetzt wurde.
      await repo.jahrAbschliessen(
        werte: _jahr(2027),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );

      expect(await repo.beobachteErledigt().first, isEmpty);
      expect(await db.einstellung(Einstellung.checklisteJahr), '2027');
      expect(await db.einstellung(Einstellung.planjahr), '2028');
      // Ein gewähltes Steuerjahr rückt nicht von selbst weiter.
      expect(await db.einstellung(Einstellung.steuerjahr), '2026');
    });

    test('schreibt alle Spalten, den Anfangssaldo aus den Einstellungen und den Tag', () async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '2100.5');
      final werte = _voll(2026, abgeschlossenAm: DateTime.utc(2027, 1, 10, 15, 30));

      await repo.jahrAbschliessen(
        werte: werte,
        anfangssaldo: 2480.3,
        steuerErwartung: keineErwartung,
      );

      final z = (await zeile(2026))!;
      expect(
        (z.einnahmen, z.ausgaben, z.steuerErgebnis, z.nebenkostenErgebnis, z.zinskosten, z.notiz),
        (70000.0, 45000.0, 820.0, -150.0, 312.4, 'nachgetragen'),
      );
      // Der Anfangssaldo des Jahres stand vor dem Abschluss in den Einstellungen;
      // der Tag zählt ohne Uhrzeit.
      expect(_neueSpalten(z), [
        81200.0, 66900.0, -180.0, 81655.4, 67012.85, 12, 'ist_plus_plan', 511, true, 4820.5,
        2140.0, 17250.0, 5800.0, 2100.5, 2350.0, 2315.87, DateTime.utc(2026, 12, 31),
        DateTime.utc(2027, 1, 10), 820.0, true, -150.0, false,
      ]);
      expect(double.parse(await db.einstellung(Einstellung.anfangssaldo)), 2480.3);
    });

    test('ersetzt eine vorhandene Zeile ganz – nichts bleibt von ihr übrig', () async {
      await repo.speichereJahr(_voll(2026), steuerErwartung: keineErwartung);

      await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 59000).copyWith(
          abgeschlossenAm: Value(DateTime.utc(2026, 12, 20)),
        ),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );

      final z = (await zeile(2026))!;
      expect((z.einnahmen, z.notiz, z.zinskosten, z.nebenkostenErgebnis), (59000, '', 0, null));
      // Gesetzt sind nur der Anfangssaldo aus den Einstellungen und der Tag.
      expect(_neueSpalten(z).where((w) => w != null), [0.0, DateTime.utc(2026, 12, 20)]);
    });

    test('merkt sich den Stand davor samt der bisherigen Zeile', () async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '1234.5');
      await db.setzeEinstellung(Einstellung.steuerjahr, '2025');
      await db.setzeEinstellung(Einstellung.checklisteJahr, '2026');
      await repo.speichereJahr(
        _voll(2026, abgeschlossenAm: DateTime.utc(2026, 1, 3)),
        steuerErwartung: keineErwartung,
      );
      final bisher = (await zeile(2026))!;

      await repo.jahrAbschliessen(
        werte: _jahr(2026).copyWith(abgeschlossenAm: Value(DateTime.utc(2027, 1, 4))),
        anfangssaldo: 2000,
        steuerErwartung: keineErwartung,
      );

      final vorher = (await repo.abschlussVorher())!;
      expect(
        (
          vorher.jahr,
          vorher.planjahr,
          vorher.anfangssaldo,
          vorher.steuerjahr,
          vorher.checklisteJahr,
          vorher.abgeschlossenAm,
        ),
        (2026, '2026', '1234.5', '2025', '2026', DateTime.utc(2027, 1, 4)),
      );
      // Der Tag ist derselbe wie in der Zeile, die Tage der alten Zeile bleiben UTC.
      expect(vorher.abgeschlossenAm, (await zeile(2026))!.abgeschlossenAm);
      expect(vorher.zeileBisher, bisher);
      expect(vorher.zeileBisher!.standZum!.isUtc, isTrue);
      expect(vorher.zeileBisher!.abgeschlossenAm, DateTime.utc(2026, 1, 3));
      // Hin und zurück derselbe Text.
      expect(Abschlussvorher.ausJson(vorher.alsJson())!.alsJson(), vorher.alsJson());
    });

    test('ohne bisherige Zeile merkt er sich keine', () async {
      await repo.jahrAbschliessen(
        werte: _jahr(2026),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );

      final vorher = (await repo.abschlussVorher())!;
      expect((vorher.jahr, vorher.planjahr, vorher.zeileBisher), (2026, '2026', null));
      // Ohne Tag im Companion gilt der heutige – in Zeile und Merkwert derselbe.
      expect(vorher.abgeschlossenAm, (await zeile(2026))!.abgeschlossenAm);
    });

    test('ohne Archivkopie bleibt alles, wie es war', () async {
      final ohneArchiv = JahresabschlussRepository(
        db,
        archivkopie: (_) => throw const FileSystemException('Datenträger voll'),
      );
      await repo.speichereJahr(_jahr(2025), steuerErwartung: keineErwartung);
      // Ein Merkwert eines früheren Abschlusses bleibt stehen.
      await db.setzeEinstellung(Einstellung.abschlussVorher, '{"alt":true}');

      await expectLater(
        ohneArchiv.jahrAbschliessen(
          werte: _jahr(2026),
          anfangssaldo: 500,
          steuerErwartung: keineErwartung,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await jahre(), [2025]);
      expect(await db.einstellung(Einstellung.planjahr), '2026');
      expect(await db.einstellung(Einstellung.anfangssaldo), '0');
      expect(await db.einstellung(Einstellung.checklisteJahr), '');
      expect(await db.einstellung(Einstellung.abschlussVorher), '{"alt":true}');

      // War das Jahr schon archiviert, gelten wieder seine alten Werte – alle.
      await repo.speichereJahr(_voll(2026), steuerErwartung: keineErwartung);
      final bisher = (await zeile(2026))!;
      await expectLater(
        ohneArchiv.jahrAbschliessen(
          werte: _jahr(2026, einnahmen: 99000),
          anfangssaldo: 500,
          steuerErwartung: keineErwartung,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await zeile(2026), bisher);
      expect(await db.einstellung(Einstellung.abschlussVorher), '{"alt":true}');
    });

    test('legt neben der Datenbankdatei eine vollständige Kopie ab', () async {
      final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
      addTearDown(() => ordner.deleteSync(recursive: true));
      final datei = AppDatenbank(NativeDatabase(File('${ordner.path}/finanzplanung.sqlite')));
      addTearDown(datei.close);
      await datei.setzeEinstellung(Einstellung.planjahr, '2026');
      await datei.into(datei.zaehler).insert(ZaehlerCompanion.insert(
            name: 'Strom',
            medium: 'Strom',
            objektId: Value(await ersteWohnung(datei)),
          ));
      final dateiRepo = JahresabschlussRepository(datei);

      final ergebnis = await dateiRepo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 82000),
        anfangssaldo: 100,
        steuerErwartung: keineErwartung,
      );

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
      // Auch der Merkwert steht schon darin; zurücknehmen lässt sich dort nichts.
      final gemerkt =
          Abschlussvorher.ausJson(await archiv.einstellung(Einstellung.abschlussVorher))!;
      expect((gemerkt.jahr, gemerkt.planjahr), (2026, '2026'));
      await expectLater(
        JahresabschlussRepository(archiv).abschlussZuruecknehmen(
          steuerErwartung: keineErwartung,
        ),
        throwsA(isA<KeineRuecknahme>()),
      );
      expect(await datei.einstellung(Einstellung.planjahr), '2027');

      // Ein zweiter Abschluss desselben Jahres überschreibt das erste Archiv nicht.
      final zweites = await dateiRepo.jahrAbschliessen(
        werte: _jahr(2026),
        anfangssaldo: 100,
        steuerErwartung: keineErwartung,
      );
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

  group('Abschluss zurücknehmen', () {
    Future<void> abschliessen(int jahr, {DateTime? am}) => repo.jahrAbschliessen(
          werte: _voll(jahr, abgeschlossenAm: am ?? DateTime.utc(jahr + 1, 1, 10)),
          anfangssaldo: 13002.1,
          steuerErwartung: keineErwartung,
        );

    setUp(() async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '12345.67');
    });

    test('stellt Planjahr, Anfangssaldo und Checkliste zurück und löscht die Zeile', () async {
      await repo.speichereJahr(_jahr(2025), steuerErwartung: keineErwartung);
      await db.into(db.buchungen).insert(BuchungenCompanion.insert(
            datum: DateTime.utc(2026, 3, 5),
            beschreibung: 'Einkauf',
            kategorie: 'Lebensmittel',
            typ: 'Ausgabe',
            betrag: 42,
          ));
      await db.into(db.vermoegensstaende).insert(VermoegensstaendeCompanion.insert(
            monat: DateTime.utc(2026, 12, 31),
            vermoegen: 50000,
            schulden: 1000,
          ));
      await abschliessen(2026);
      await repo.setzeErledigt('budgets', true);
      expect(await db.einstellung(Einstellung.steuerjahr), '2026');

      final vorher = await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);

      expect((vorher.jahr, vorher.planjahr), (2026, '2026'));
      expect(await jahre(), [2025]);
      expect(await db.einstellung(Einstellung.planjahr), '2026');
      expect(await db.einstellung(Einstellung.anfangssaldo), '12345.67');
      expect(await db.einstellung(Einstellung.checklisteJahr), '');
      // Das Steuerjahr hatte der Abschluss gesetzt.
      expect(await db.einstellung(Einstellung.steuerjahr), '');
      expect(await db.einstellung(Einstellung.abschlussVorher), '');
      expect(await repo.abschlussVorher(), isNull);
      // Haken, Buchungen und Stände bleiben.
      expect(await repo.beobachteErledigt().first, {'budgets'});
      expect(await db.select(db.buchungen).get(), hasLength(1));
      expect(await db.select(db.vermoegensstaende).get(), hasLength(1));
    });

    test('scheitert der Wechsel des Planjahrs, stehen Zeile und Merkwert wieder wie vorher',
        () async {
      await repo.speichereJahr(_jahr(2025), steuerErwartung: keineErwartung);
      await db.setzeEinstellung(Einstellung.abschlussVorher, '{"alt":true}');
      final vorher = await bestand();
      await db.customStatement('CREATE TRIGGER sperre BEFORE UPDATE ON einstellungen '
          "WHEN NEW.schluessel = 'planjahr' BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");

      await expectLater(
        abschliessen(2026),
        throwsA(isA<AbschlussGescheitert>()
            .having((f) => f.zurueckgestellt, 'zurückgestellt', isTrue)
            .having((f) => '${f.fehler}', 'fehler', contains('gesperrt'))),
      );
      final danach = await bestand();
      expect(danach.$1, vorher.$1);
      expect(danach.$2, vorher.$2);
      expect(danach.$3, vorher.$3);
    });

    // Der Merkwert wird erst nach der Zeile geschrieben: Dann muss auch sie wieder weg sein.
    for (final (schritt, sperre) in [
      ('der Zeile', 'BEFORE INSERT ON jahre'),
      (
        'des Merkwerts',
        "BEFORE UPDATE ON einstellungen WHEN NEW.schluessel = 'abschluss_vorher'",
      ),
    ]) {
      for (final schonArchiviert in [false, true]) {
        test(
            'scheitert schon das Schreiben $schritt, gibt es keine Archivkopie und nichts ist '
            'geändert${schonArchiviert ? ' – auch die vorhandene Zeile nicht' : ''}', () async {
          final kopien = <int>[];
          final mitKopie = JahresabschlussRepository(db, archivkopie: (jahr) async {
            kopien.add(jahr);
            return null;
          });
          Future<Object?> schliesseAb() => mitKopie.jahrAbschliessen(
                werte: _jahr(2026),
                anfangssaldo: 500,
                steuerErwartung: keineErwartung,
              );
          await repo.speichereJahr(_jahr(2025), steuerErwartung: keineErwartung);
          if (schonArchiviert) {
            await repo.speichereJahr(_voll(2026), steuerErwartung: keineErwartung);
          }
          await db.setzeEinstellung(Einstellung.abschlussVorher, '{"alt":true}');
          final vorher = await bestand();
          await db.customStatement('CREATE TRIGGER sperre $sperre '
              "BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");

          await expectLater(
            schliesseAb(),
            throwsA(isA<AbschlussGescheitert>()
                .having((f) => f.zurueckgestellt, 'zurückgestellt', isTrue)
                .having((f) => f.fehler, 'fehler', isNot(isA<AbschlussGescheitert>()))
                .having((f) => '${f.fehler}', 'fehler', contains('gesperrt'))
                .having((f) => '$f', 'Text', contains('gesperrt'))),
          );
          expect(kopien, isEmpty);
          final danach = await bestand();
          expect(danach.$1, vorher.$1);
          expect(danach.$2, vorher.$2);
          expect(danach.$3, vorher.$3);

          await db.customStatement('DROP TRIGGER sperre');
          await schliesseAb();
          expect(kopien, [2026]);
          expect(await db.einstellung(Einstellung.planjahr), '2027');
        });
      }
    }

    test('lässt sich auch nichts zurückstellen, kommt der ursprüngliche Fehler mit', () async {
      await db.customStatement('CREATE TRIGGER sperre BEFORE UPDATE ON einstellungen '
          "WHEN NEW.schluessel = 'planjahr' BEGIN SELECT RAISE(ABORT, 'Planjahr gesperrt'); END");
      await db.customStatement('CREATE TRIGGER halt BEFORE DELETE ON jahre '
          "BEGIN SELECT RAISE(ABORT, 'Löschen gesperrt'); END");

      await expectLater(
        abschliessen(2026),
        throwsA(isA<AbschlussGescheitert>()
            .having((f) => f.zurueckgestellt, 'zurückgestellt', isFalse)
            .having((f) => '${f.fehler}', 'fehler', contains('Planjahr gesperrt'))),
      );
      // Zeile und Merkwert stehen, das Planjahr ist noch 2026.
      expect(await jahre(), [2026]);
      expect((await repo.abschlussVorher())!.jahr, 2026);
      expect(await db.einstellung(Einstellung.planjahr), '2026');
    });

    for (final nachgetragen in [false, true]) {
      test(
          'ein halber Abschluss (App vor dem Wechsel des Planjahrs beendet) wird beim erneuten '
          'Abschluss erkannt${nachgetragen ? ' – mit nachgetragener Zeile' : ''}', () async {
        final frueher = _voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1));
        if (nachgetragen) await repo.speichereJahr(frueher, steuerErwartung: keineErwartung);
        final zeileFrueher = await zeile(2026);
        // Der erste Schritt des Abschlusses vom 10.01.2027: Zeile und Merkwert.
        final tag = DateTime.utc(2027, 1, 10);
        await db.into(db.jahre).insert(_voll(2026, abgeschlossenAm: tag),
            mode: InsertMode.insertOrReplace);
        await db.setzeEinstellung(
          Einstellung.abschlussVorher,
          Abschlussvorher(
            jahr: 2026,
            planjahr: await db.einstellung(Einstellung.planjahr),
            anfangssaldo: await db.einstellung(Einstellung.anfangssaldo),
            steuerjahr: await db.einstellung(Einstellung.steuerjahr),
            checklisteJahr: await db.einstellung(Einstellung.checklisteJahr),
            abgeschlossenAm: tag,
            zeileBisher: zeileFrueher,
          ).alsJson(),
        );

        await abschliessen(2026, am: DateTime.utc(2027, 1, 12));
        expect((await repo.abschlussVorher())!.zeileBisher, zeileFrueher);
        await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);

        expect(await zeile(2026), zeileFrueher);
        expect(await db.einstellung(Einstellung.planjahr), '2026');
        expect(await db.einstellung(Einstellung.anfangssaldo), '12345.67');
      });
    }

    test('ohne passenden Merkwert gilt eine abgeschlossene Zeile als die von vorher', () async {
      final tag = DateTime.utc(2027, 1, 10);
      await db.into(db.jahre).insert(_voll(2026, abgeschlossenAm: tag));
      final vorhanden = await zeile(2026);
      // Ein Merkwert mit einem anderen Anfangssaldo als dem heutigen.
      await db.setzeEinstellung(
        Einstellung.abschlussVorher,
        Abschlussvorher(
          jahr: 2026,
          planjahr: '2026',
          anfangssaldo: '1.0',
          steuerjahr: await db.einstellung(Einstellung.steuerjahr),
          checklisteJahr: await db.einstellung(Einstellung.checklisteJahr),
          abgeschlossenAm: tag,
        ).alsJson(),
      );

      await abschliessen(2026, am: DateTime.utc(2027, 1, 12));
      expect((await repo.abschlussVorher())!.zeileBisher, vorhanden);
    });

    test('eine Zeile, die es vor dem Abschluss gab, kommt mit allen Werten zurück', () async {
      await repo.speichereJahr(
        _voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1)),
        steuerErwartung: keineErwartung,
      );
      final bisher = (await zeile(2026))!;
      await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 1).copyWith(abgeschlossenAm: Value(DateTime.utc(2027))),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );

      await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);

      expect(await zeile(2026), bisher);
    });

    test('ein Merkwert aus der Zeit vor den Konten lässt sich lesen und zurücknehmen',
        () async {
      await repo.speichereJahr(
        _voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1)),
        steuerErwartung: keineErwartung,
      );
      final bisher = (await zeile(2026))!;
      await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 1).copyWith(abgeschlossenAm: Value(DateTime.utc(2027))),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );
      // So stand der Merkwert vor den Konten da: Die Zeile kennt die Quelle
      // des Kontostands noch nicht.
      final json = jsonDecode(await db.einstellung(Einstellung.abschlussVorher))
          as Map<String, dynamic>;
      final zeileBisher = json['zeileBisher'] as Map<String, dynamic>;
      expect(zeileBisher.containsKey('kontostandQuelle'), isTrue);
      zeileBisher.remove('kontostandQuelle');
      final alt = jsonEncode(json);
      await db.setzeEinstellung(Einstellung.abschlussVorher, alt);

      final gelesen = Abschlussvorher.ausJson(alt);
      expect(gelesen, isNotNull);
      expect(gelesen!.zeileBisher!.kontostandQuelle, isNull);

      // Was inzwischen in der Zeile steht, ersetzt die Rücknahme ganz.
      await db.customStatement(
          "UPDATE jahre SET kontostand_quelle = 'konten' WHERE jahr = 2026");
      await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);

      final zurueck = (await zeile(2026))!;
      expect(zurueck.kontostandQuelle, isNull);
      expect(zurueck, bisher);
    });

    test('Zurückstellen behält die Quelle des Kontostands', () async {
      await repo.speichereJahr(
        _voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1)),
        steuerErwartung: keineErwartung,
      );
      await db.customStatement(
          "UPDATE jahre SET kontostand_quelle = 'konten' WHERE jahr = 2026");
      final bisher = (await zeile(2026))!;
      await db.customStatement('CREATE TRIGGER sperre BEFORE UPDATE ON einstellungen '
          "WHEN NEW.schluessel = 'planjahr' BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");

      await expectLater(
        abschliessen(2026),
        throwsA(isA<AbschlussGescheitert>()
            .having((f) => f.zurueckgestellt, 'zurückgestellt', isTrue)),
      );

      final danach = (await zeile(2026))!;
      expect(danach.kontostandQuelle, 'konten');
      expect(danach, bisher);
    });

    test('ein Abschluss mit der Summe der Konten: Die Rücknahme entfernt seine Zeile', () async {
      await repo.jahrAbschliessen(
        werte: _voll(2026, abgeschlossenAm: DateTime.utc(2027, 1, 10))
            .copyWith(kontostandIst: const Value(31100), kontostandQuelle: const Value('konten')),
        anfangssaldo: 31100,
        steuerErwartung: keineErwartung,
      );
      expect((await zeile(2026))!.kontostandQuelle, 'konten');
      // Der Merkwert behält seine Fassung; einer aus der Zeit vor den Konten
      // lässt sich so weiter lesen.
      final json = jsonDecode(await db.einstellung(Einstellung.abschlussVorher))
          as Map<String, dynamic>;
      expect(json['version'], 1);

      await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);

      expect(await zeile(2026), isNull);
      expect(await db.einstellung(Einstellung.anfangssaldo), '12345.67');
    });

    test('ein Abschluss mit der Summe der Konten über einer nachgetragenen Zeile: '
        'Die Rücknahme bringt deren leere Quelle zurück', () async {
      await repo.speichereJahr(
        _voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1)),
        steuerErwartung: keineErwartung,
      );
      final bisher = (await zeile(2026))!;
      expect(bisher.kontostandQuelle, isNull);
      await repo.jahrAbschliessen(
        werte: _voll(2026, abgeschlossenAm: DateTime.utc(2027, 1, 10))
            .copyWith(kontostandIst: const Value(31100), kontostandQuelle: const Value('konten')),
        anfangssaldo: 31100,
        steuerErwartung: keineErwartung,
      );
      expect((await zeile(2026))!.kontostandQuelle, 'konten');

      await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);

      final zurueck = (await zeile(2026))!;
      expect(zurueck.kontostandQuelle, isNull);
      expect(zurueck, bisher);
    });

    test('ein weitergeblättertes Steuerjahr bleibt, eine alte Liste beginnt neu', () async {
      await db.setzeEinstellung(Einstellung.checklisteJahr, '2025');
      await abschliessen(2026);
      await db.setzeEinstellung(Einstellung.steuerjahr, '2027');

      await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);

      expect(await db.einstellung(Einstellung.steuerjahr), '2027');
      expect(await db.einstellung(Einstellung.checklisteJahr), '');
    });

    test('ein Steuerjahr, das schon vor dem Abschluss stand, bleibt', () async {
      await db.setzeEinstellung(Einstellung.steuerjahr, '2026');
      await db.setzeEinstellung(Einstellung.checklisteJahr, '2026');
      await abschliessen(2026);

      await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);

      expect(await db.einstellung(Einstellung.steuerjahr), '2026');
      expect(await db.einstellung(Einstellung.checklisteJahr), '2026');
    });

    group('geht nicht, und nichts ändert sich', () {
      Future<void> gesperrt() async {
        final davor = await bestand();
        await expectLater(
          repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung),
          throwsA(isA<KeineRuecknahme>()),
        );
        final danach = await bestand();
        expect(danach.$1, davor.$1);
        expect(danach.$2, davor.$2);
        expect(danach.$3, davor.$3);
      }

      test('ohne Merkwert', () async {
        await repo.speichereJahr(_voll(2026), steuerErwartung: keineErwartung);
        await db.setzeEinstellung(Einstellung.planjahr, '2027');
        await gesperrt();
      });

      test('mit einem Merkwert, der nicht zu lesen ist', () async {
        await abschliessen(2026);
        await db.setzeEinstellung(Einstellung.abschlussVorher, '{kaputt');
        await gesperrt();
      });

      test('wenn das Planjahr nicht mehr das Jahr danach ist', () async {
        await abschliessen(2026);
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
        await gesperrt();
        await db.setzeEinstellung(Einstellung.planjahr, '2028');
        await gesperrt();
      });

      test('wenn ein späteres Jahr archiviert ist', () async {
        await abschliessen(2026);
        await repo.speichereJahr(_jahr(2027), steuerErwartung: keineErwartung);
        await gesperrt();
      });

      test('ohne die Zeile des Jahres', () async {
        await abschliessen(2026);
        await repo.loescheJahr(2026);
        await gesperrt();
      });

      test('mit einer Zeile, die von Hand neu angelegt wurde', () async {
        await abschliessen(2026);
        await repo.loescheJahr(2026);
        await repo.speichereJahr(_jahr(2026), steuerErwartung: keineErwartung);
        await gesperrt();
      });

      test('ein zweites Mal', () async {
        await abschliessen(2026);
        await repo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);
        await gesperrt();
      });
    });

    test('die Archivkopie bleibt, ein neuer Abschluss legt eine zweite an', () async {
      final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
      addTearDown(() => ordner.deleteSync(recursive: true));
      final datei = AppDatenbank(NativeDatabase(File('${ordner.path}/finanzplanung.sqlite')));
      addTearDown(datei.close);
      await datei.setzeEinstellung(Einstellung.planjahr, '2026');
      final dateiRepo = JahresabschlussRepository(datei);

      final erstes = await dateiRepo.jahrAbschliessen(
        werte: _jahr(2026),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );
      await dateiRepo.abschlussZuruecknehmen(steuerErwartung: keineErwartung);
      expect(File(erstes.archivdatei!).existsSync(), isTrue);
      expect(await datei.einstellung(Einstellung.planjahr), '2026');

      final zweites = await dateiRepo.jahrAbschliessen(
        werte: _jahr(2026),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );
      expect(
        File(zweites.archivdatei!).uri.pathSegments.last,
        'finanzplanung-archiv-2026-2.sqlite',
      );
      expect(File(erstes.archivdatei!).existsSync(), isTrue);
    });
  });

  group('Aus dem Ist neu berechnen', () {
    const ist = Istjahr(
      jahr: 2026,
      monate: [],
      einnahmen: 57640.12,
      ausgaben: 52315.8,
      istMonate: 12,
    );
    final stand = VermoegensstandZeile(
      monat: DateTime.utc(2026, 12, 31),
      vermoegen: 71900,
      schulden: 11320.15,
      liquide: 18900,
      kontostand: 2480.3,
      sparziele: null,
    );

    test('setzt Einnahmen, Ausgaben und Quelle Ist – alles Übrige bleibt', () async {
      await repo.speichereJahr(_voll(2026), steuerErwartung: keineErwartung);
      final vorher = (await zeile(2026))!;

      await repo.ausIstNeuBerechnen(2026, ist: ist);

      expect(
        await zeile(2026),
        vorher.copyWith(
          einnahmen: 57640.12,
          ausgaben: 52315.8,
          istEinnahmen: const Value(57640.12),
          istAusgaben: const Value(52315.8),
          istMonate: const Value(12),
          quelle: Value(Archivquelle.ist.schluessel),
          istMaske: const Value(4095),
          werteVonHand: const Value(false),
        ),
      );
    });

    test('mit dem Stand zum 31.12. auch Vermögen und Schulden; der Kontostand nur, wenn er fehlt',
        () async {
      await repo.speichereJahr(
        _voll(2026).copyWith(standZum: Value(DateTime.utc(2026, 12, 20))),
        steuerErwartung: keineErwartung,
      );
      await repo.ausIstNeuBerechnen(2026, ist: ist, stand: stand);

      var z = (await zeile(2026))!;
      expect(
        (z.gesamtvermoegen, z.schulden, z.liquide, z.sparzieleAngespart, z.standZum),
        (71900.0, 11320.15, 18900.0, null, DateTime.utc(2026, 12, 31)),
      );
      expect(z.kontostandIst, 2315.87);
      // Steuer und Nebenkosten samt Schätzung und Kennzeichen bleiben.
      expect(
        (z.steuerErgebnis, z.steuerSchaetzung, z.steuerVorlaeufig, z.nebenkostenErgebnis),
        (820.0, 820.0, true, -150.0),
      );
      expect((z.anfangssaldo, z.kontostandPlan, z.notiz), (2100.0, 2350.0, 'nachgetragen'));

      await repo.speichereJahr(
        const JahreCompanion(jahr: Value(2026), kontostandIst: Value(null)),
        bisherigesJahr: 2026,
        steuerErwartung: keineErwartung,
      );
      await repo.ausIstNeuBerechnen(2026, ist: ist, stand: stand);
      z = (await zeile(2026))!;
      expect(z.kontostandIst, 2480.3);
    });

    test('lässt den Merkwert des Abschlusses in Ruhe', () async {
      await repo.jahrAbschliessen(
        werte: _jahr(2026),
        anfangssaldo: 0,
        steuerErwartung: keineErwartung,
      );
      final merkwert = await db.einstellung(Einstellung.abschlussVorher);

      await repo.ausIstNeuBerechnen(2026, ist: ist);

      expect(await db.einstellung(Einstellung.abschlussVorher), merkwert);
      expect(await repo.abschlussZuruecknehmen(
        steuerErwartung: keineErwartung,
      ), isA<Abschlussvorher>());
    });

    test('für ein Jahr ohne Zeile gibt es einen Fehler', () async {
      await expectLater(repo.ausIstNeuBerechnen(2026, ist: ist), throwsA(isA<StateError>()));
      expect(await jahre(), isEmpty);
    });

    group('mit der Summe der Konten zum 31.12.', () {
      // Ganz laut Bank: der Wert aus den Konten.
      const ausKonten = Kontostandvorbelegung(
        herkunft: Kontostandherkunft.konten,
        wert: 31100,
        zaehlt: true,
      );
      // Ein Konto zählt, steht aber nur rechnerisch da: der Wert aus dem
      // Vermögen, dazu ein Angebot.
      const ausVermoegen = Kontostandvorbelegung(
        herkunft: Kontostandherkunft.vermoegen,
        wert: 2480.3,
        angebot: (wert: 31080, rechnerisch: [(id: 3, name: 'Visa')]),
        zaehlt: true,
      );
      // Kein Konto zählt: wie vor den Konten.
      const ohneKonto = Kontostandvorbelegung(herkunft: Kontostandherkunft.vermoegen, wert: 2480.3);

      /// Eine nachgetragene Zeile ohne Kontostand laut Auszug.
      Future<void> ohneKontostand() =>
          repo.speichereJahr(
            _voll(2026).copyWith(kontostandIst: const Value(null)),
            steuerErwartung: keineErwartung,
          );

      test('füllt einen leeren Kontostand aus den Konten, auch ohne Stand zum 31.12.', () async {
        await ohneKontostand();
        final vorher = (await zeile(2026))!;

        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, kontostand: ausKonten);

        final z = (await zeile(2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (31100.0, 'konten'));
        // Ohne Stand bleiben Vermögen und Tag des Stands.
        expect((z.gesamtvermoegen, z.standZum), (vorher.gesamtvermoegen, vorher.standZum));
      });

      test('mit Stand zum 31.12.: Vermögen von dort, der Kontostand aus den Konten', () async {
        await ohneKontostand();

        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, stand: stand, kontostand: ausKonten);

        final z = (await zeile(2026))!;
        expect((z.gesamtvermoegen, z.schulden), (71900.0, 11320.15));
        expect((z.kontostandIst, z.kontostandQuelle), (31100.0, 'konten'));
      });

      test('zählt ein Konto, steht die Summe aber nicht ganz laut Bank: bleibt er leer',
          () async {
        await ohneKontostand();

        await repo.ausIstNeuBerechnenMitKonten(
            2026, ist: ist, stand: stand, kontostand: ausVermoegen);

        final z = (await zeile(2026))!;
        // Der Stand gilt für das Vermögen, sein Kontostand aber nicht.
        expect(z.gesamtvermoegen, 71900.0);
        expect((z.kontostandIst, z.kontostandQuelle), (null, null));
      });

      test('ein vorhandener Kontostand bleibt samt Quelle', () async {
        await repo.speichereJahr(_voll(2026), steuerErwartung: keineErwartung);
        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, stand: stand, kontostand: ausKonten);
        var z = (await zeile(2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (2315.87, null));

        await db.customStatement(
            "UPDATE jahre SET kontostand_quelle = 'konten' WHERE jahr = 2026");
        await repo.ausIstNeuBerechnenMitKonten(
            2026, ist: ist, stand: stand, kontostand: ausVermoegen);
        z = (await zeile(2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (2315.87, 'konten'));
      });

      test('ohne zählendes Konto wie bisher aus dem Stand, ohne Quelle', () async {
        await ohneKontostand();
        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, stand: stand, kontostand: ohneKonto);
        var z = (await zeile(2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (2480.3, null));

        // Ohne Stand bleibt er leer – wie ohne Vorbelegung.
        await repo.speichereJahr(
          const JahreCompanion(jahr: Value(2026), kontostandIst: Value(null)),
          bisherigesJahr: 2026,
          steuerErwartung: keineErwartung,
        );
        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, kontostand: ohneKonto);
        z = (await zeile(2026))!;
        expect(z.kontostandIst, isNull);
        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, stand: stand, kontostand: null);
        z = (await zeile(2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (2480.3, null));
      });

      test('ohne zählendes Konto: der Wert aus dem Stand trägt eine stehen gebliebene Quelle '
          '„Konten“ nicht weiter', () async {
        // Ein leerer Kontostand, an dem noch die Quelle der Konten steht.
        Future<void> leerMitQuelle() async {
          await repo.speichereJahr(
            const JahreCompanion(jahr: Value(2026), kontostandIst: Value(null)),
            bisherigesJahr: 2026,
            steuerErwartung: keineErwartung,
          );
          await db.customStatement(
              "UPDATE jahre SET kontostand_quelle = 'konten' WHERE jahr = 2026");
          final z = (await zeile(2026))!;
          expect((z.kontostandIst, z.kontostandQuelle), (null, 'konten'));
        }

        await ohneKontostand();
        await leerMitQuelle();
        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, stand: stand, kontostand: ohneKonto);
        var z = (await zeile(2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (2480.3, null));

        // Ebenso ohne Vorbelegung.
        await leerMitQuelle();
        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, stand: stand, kontostand: null);
        z = (await zeile(2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (2480.3, null));

        // Ohne Stand wird nichts nachgetragen; die Quelle bleibt, wie sie ist.
        await leerMitQuelle();
        await repo.ausIstNeuBerechnenMitKonten(2026, ist: ist, kontostand: ohneKonto);
        z = (await zeile(2026))!;
        expect((z.kontostandIst, z.kontostandQuelle), (null, 'konten'));
      });
    });
  });

  group('Quelle des Kontostands beim Bearbeiten', () {
    /// Ein abgeschlossenes Jahr, dessen Kontostand die Summe der Konten ist.
    Future<JahrZeile> ausKonten() async {
      await repo.speichereJahr(
        _voll(2026).copyWith(
          kontostandIst: const Value(31100),
          kontostandQuelle: const Value('konten'),
        ),
        steuerErwartung: keineErwartung,
      );
      return (await zeile(2026))!;
    }

    Future<void> bearbeiten(JahreCompanion daten, {int bisher = 2026}) =>
        repo.speichereJahr(daten, bisherigesJahr: bisher, steuerErwartung: keineErwartung);

    test('bleibt, solange der Kontostand auf den Cent gleich bleibt', () async {
      final vorher = await ausKonten();

      await bearbeiten(const JahreCompanion(
        jahr: Value(2026),
        einnahmen: Value(80000),
        kontostandIst: Value(31100.004),
      ));
      expect(
        await zeile(2026),
        vorher.copyWith(einnahmen: 80000, kontostandIst: const Value(31100.004)),
      );

      await bearbeiten(const JahreCompanion(jahr: Value(2026), notiz: Value('geprüft')));
      expect((await zeile(2026))!.kontostandQuelle, 'konten');
    });

    test('wird leer, wenn sich der Kontostand um einen Cent ändert', () async {
      final vorher = await ausKonten();

      await bearbeiten(const JahreCompanion(jahr: Value(2026), kontostandIst: Value(31100.01)));

      expect(
        await zeile(2026),
        vorher.copyWith(kontostandIst: const Value(31100.01), kontostandQuelle: const Value(null)),
      );
    });

    test('wird leer, wenn der Kontostand gelöscht wird', () async {
      await ausKonten();
      await bearbeiten(const JahreCompanion(jahr: Value(2026), kontostandIst: Value(null)));
      final z = (await zeile(2026))!;
      expect((z.kontostandIst, z.kontostandQuelle), (null, null));
    });

    test('wird leer, wenn das Jahr umbenannt wird – alles Übrige zieht mit', () async {
      final vorher = await ausKonten();

      await bearbeiten(const JahreCompanion(jahr: Value(2025)));

      expect(await jahre(), [2025]);
      expect(
        await zeile(2025),
        vorher.copyWith(jahr: 2025, kontostandQuelle: const Value(null)),
      );
    });

    test('eine ausdrücklich genannte Quelle gilt', () async {
      await ausKonten();
      await bearbeiten(const JahreCompanion(
        jahr: Value(2026),
        kontostandIst: Value(31080),
        kontostandQuelle: Value('konten'),
      ));
      final z = (await zeile(2026))!;
      expect((z.kontostandIst, z.kontostandQuelle), (31080.0, 'konten'));
    });

    test('eine neue Zeile behält, was sie mitbringt', () async {
      await ausKonten();
      await repo.speichereJahr(
        _jahr(2025).copyWith(
          kontostandIst: const Value(1500),
          kontostandQuelle: const Value('konten'),
        ),
        steuerErwartung: keineErwartung,
      );
      expect((await zeile(2025))!.kontostandQuelle, 'konten');
    });
  });

  group('Ergebnis eintragen', () {
    // Ein abgeschlossenes Jahr mit vorläufiger Steuer und vorläufigen Nebenkosten.
    Future<void> vorlaeufig(int jahr) => repo.speichereJahr(_jahr(jahr, steuer: 820).copyWith(
          nebenkostenErgebnis: const Value(-150),
          steuerSchaetzung: const Value(820),
          steuerVorlaeufig: const Value(true),
          nebenkostenSchaetzung: const Value(-150),
          nebenkostenVorlaeufig: const Value(true),
          abgeschlossenAm: Value(DateTime.utc(2026, 2, 14)),
        ), steuerErwartung: keineErwartung);

    Future<JahrZeile> zeile(int jahr) =>
        (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingle();

    test('die Nebenkostenabrechnung ersetzt das vorläufige Ergebnis, die Schätzung bleibt',
        () async {
      await vorlaeufig(2025);
      final vorher = await zeile(2025);

      await repo.nebenkostenErgebnisEintragen(jahr: 2025, betrag: 64.2);

      final z = await zeile(2025);
      expect(
        (z.nebenkostenErgebnis, z.nebenkostenVorlaeufig, z.nebenkostenSchaetzung),
        (64.2, false, -150),
      );
      expect(
        z,
        vorher.copyWith(
          nebenkostenErgebnis: const Value(64.2),
          nebenkostenVorlaeufig: const Value(false),
        ),
      );
    });

    test('ohne Betrag gibt es kein Ergebnis mehr – vorläufig ist es dann auch nicht', () async {
      await vorlaeufig(2025);

      await repo.nebenkostenErgebnisEintragen(jahr: 2025);
      final z = await zeile(2025);
      expect(
        (z.nebenkostenErgebnis, z.nebenkostenVorlaeufig, z.nebenkostenSchaetzung),
        (null, false, -150),
      );
      expect((z.steuerErgebnis, z.steuerVorlaeufig), (820, true));
    });

    test('eine Zeile ohne Kennzeichen bekommt das Ergebnis genauso', () async {
      await repo.speichereJahr(_jahr(2023, steuer: -350), steuerErwartung: keineErwartung);

      await repo.nebenkostenErgebnisEintragen(jahr: 2023, betrag: -410);

      final z = await zeile(2023);
      expect(
        (z.nebenkostenErgebnis, z.nebenkostenVorlaeufig, z.nebenkostenSchaetzung),
        (-410, false, null),
      );
      expect((z.steuerErgebnis, z.steuerVorlaeufig), (-350, null));
    });

    test('für ein Jahr ohne Zeile gibt es einen Fehler, und nichts ändert sich', () async {
      await vorlaeufig(2025);
      final vorher = await repo.beobachteJahre().first;

      await expectLater(
        repo.nebenkostenErgebnisEintragen(jahr: 2024, betrag: 100),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        repo.nebenkostenErgebnisEintragen(jahr: 2024),
        throwsA(isA<StateError>()),
      );
      expect(await repo.beobachteJahre().first, vorher);
    });
  });

  test('nur das Ergebnis der Nebenkosten eintragen', () async {
    await repo.speichereJahr(
      _voll(2026).copyWith(nebenkostenVorlaeufig: const Value(true)),
      steuerErwartung: keineErwartung,
    );
    final vorher = (await zeile(2026))!;

    await repo.nebenkostenErgebnisEintragen(jahr: 2026, betrag: -84.2);
    expect(
      await zeile(2026),
      vorher.copyWith(
        nebenkostenErgebnis: const Value(-84.2),
        nebenkostenVorlaeufig: const Value(false),
      ),
    );

    await repo.nebenkostenErgebnisEintragen(jahr: 2026, betrag: null);
    expect((await zeile(2026))!.nebenkostenErgebnis, isNull);
    await expectLater(
      repo.nebenkostenErgebnisEintragen(jahr: 2024, betrag: 1),
      throwsA(isA<StateError>()),
    );
  });

  group('Steuerbescheide', () {
    const erwartung = Steuererwartung(personen: [Belegperson.gemeinsam], sicher: true);

    Future<void> bescheid(int jahr, double? ergebnis) =>
        db.into(db.steuererklaerungen).insertOnConflictUpdate(SteuererklaerungenCompanion.insert(
              steuerjahr: jahr,
              person: 'Gemeinsam',
              bescheidVom: Value(ergebnis == null ? null : DateTime.utc(jahr + 1, 5, 5)),
              bescheidErgebnis: Value(ergebnis),
            ));

    Future<(double?, bool?)> steuer(int jahr) async {
      final z = (await zeile(jahr))!;
      return (z.steuerErgebnis, z.steuerVorlaeufig);
    }

    Future<void> abschliessen({Steuererwartung erwartung = erwartung}) => repo.jahrAbschliessen(
          werte: _voll(2026, abgeschlossenAm: DateTime.utc(2027, 6)),
          anfangssaldo: 0,
          steuerErwartung: erwartung,
        );

    test('das Nachtragen eines Jahres übernimmt sie, das Bearbeiten nicht', () async {
      await bescheid(2024, 380.05);
      await repo.speichereJahr(_jahr(2024, steuer: 500), steuerErwartung: erwartung);
      expect(await steuer(2024), (380.05, false));

      await repo.speichereJahr(
        const JahreCompanion(jahr: Value(2024), steuerErgebnis: Value(500)),
        bisherigesJahr: 2024,
        steuerErwartung: erwartung,
      );
      expect((await steuer(2024)).$1, 500);

      // Der abweichende Betrag ist gewollt: Auch eine Notiz ändert ihn nicht.
      await repo.speichereJahr(
        const JahreCompanion(jahr: Value(2024), notiz: Value('geprüft')),
        bisherigesJahr: 2024,
        steuerErwartung: erwartung,
      );
      expect((await steuer(2024)).$1, 500);
      expect((await zeile(2024))!.notiz, 'geprüft');
    });

    test('ein anderes Jahr und eine verschwundene Zeile zählen als Nachtragen', () async {
      await bescheid(2024, 380.05);
      await repo.speichereJahr(_jahr(2023, steuer: 10), steuerErwartung: erwartung);
      expect((await steuer(2023)).$1, 10);
      await repo.speichereJahr(
        const JahreCompanion(jahr: Value(2024)),
        bisherigesJahr: 2023,
        steuerErwartung: erwartung,
      );
      expect(await steuer(2024), (380.05, false));

      await repo.loescheJahr(2024);
      await repo.speichereJahr(
        _jahr(2024, steuer: 10),
        bisherigesJahr: 2024,
        steuerErwartung: erwartung,
      );
      expect(await steuer(2024), (380.05, false));
    });

    test('ein Ergebnis aus den Erklärungen wandert nicht in ein anderes Jahr mit', () async {
      Future<void> stand(int jahr, String person, {double? bescheid, bool keine = false}) =>
          db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
                steuerjahr: jahr,
                person: person,
                keineErklaerungAm: Value(keine ? DateTime.utc(jahr + 1, 1, 2) : null),
                bescheidVom: Value(bescheid == null ? null : DateTime.utc(jahr + 1, 5, 5)),
                bescheidErgebnis: Value(bescheid),
              ));
      const getrennt = Steuererwartung(
        personen: [Belegperson.person1, Belegperson.person2],
        sicher: true,
      );

      /// Nachgetragen für 2023, dann auf 2024 geändert.
      Future<(double?, bool?)> umgezogen({
        Steuererwartung erwartung = erwartung,
        double? vonHand,
        DateTime? abgeschlossenAm,
      }) async {
        await db.delete(db.jahre).go();
        await repo.speichereJahr(
          _voll(2023).copyWith(abgeschlossenAm: Value(abgeschlossenAm)),
          steuerErwartung: erwartung,
        );
        expect((await steuer(2023)).$2, isFalse);
        if (vonHand != null) {
          await steuerVonHand(2023, vonHand);
        }
        await repo.speichereJahr(
          const JahreCompanion(jahr: Value(2024)),
          bisherigesJahr: 2023,
          steuerErwartung: erwartung,
        );
        expect(
          archivVonHandErledigt(
            await zeile(2024),
            await liesBescheidstand(db, 2024, erwartung: erwartung),
          ),
          vonHand != null,
        );
        return steuer(2024);
      }

      await stand(2023, 'Gemeinsam', bescheid: 100);
      expect(await umgezogen(), (null, null));
      expect(await umgezogen(abgeschlossenAm: DateTime.utc(2024, 1, 3)), (820, true));
      expect(await umgezogen(vonHand: 500), (500, false));

      await db.delete(db.steuererklaerungen).go();
      await stand(2023, 'Gemeinsam', keine: true);
      expect(await umgezogen(), (null, null));

      // Im neuen Jahr liegt derselbe Betrag vor, aber noch nicht von beiden.
      await db.delete(db.steuererklaerungen).go();
      await stand(2023, 'Person 1', bescheid: 100);
      await stand(2023, 'Person 2', keine: true);
      await stand(2024, 'Person 1', bescheid: 100);
      expect(await umgezogen(erwartung: getrennt), (null, null));
      await stand(2024, 'Person 2', bescheid: 7);
      expect(await umgezogen(erwartung: getrennt), (107, false));
    });

    test('ohne erwartete Erklärung behalten Nachtragen und Abschluss den Betrag', () async {
      await bescheid(2024, 380.05);
      await bescheid(2026, 380.05);
      await repo.speichereJahr(_jahr(2024, steuer: 500), steuerErwartung: keineErwartung);
      expect((await steuer(2024)).$1, 500);

      await abschliessen(erwartung: keineErwartung);
      expect(await steuer(2026), (820, true));
      expect((await repo.abschlussVorher())!.steuerBescheide, isNull);
    });

    test('der Abschluss übernimmt die Summe schon in die Archivkopie', () async {
      final ordner = await Directory.systemTemp.createTemp('finanzplanung_steuer_');
      final datei = AppDatenbank(
        NativeDatabase(File('${ordner.path}/finanzplanung.sqlite')),
        uhr: () => DateTime(2027, 6, 1),
      );
      addTearDown(() async {
        await datei.close();
        await ordner.delete(recursive: true);
      });
      await datei.setzeEinstellung(Einstellung.planjahr, '2026');
      await datei.into(datei.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
            steuerjahr: 2026,
            person: 'Gemeinsam',
            bescheidVom: Value(DateTime.utc(2027, 5, 5)),
            bescheidErgebnis: const Value(380.05),
          ));
      final ergebnis = await JahresabschlussRepository(datei).jahrAbschliessen(
        werte: _voll(2026),
        anfangssaldo: 0,
        steuerErwartung: erwartung,
      );

      final kopie = AppDatenbank(
        NativeDatabase(File(ergebnis.archivdatei!)),
        uhr: () => DateTime(2027, 6, 1),
      );
      addTearDown(kopie.close);
      for (final quelle in [datei, kopie]) {
        final z = await quelle.select(quelle.jahre).getSingle();
        expect((z.steuerErgebnis, z.steuerVorlaeufig, z.steuerSchaetzung), (380.05, false, 820));
        expect((await JahresabschlussRepository(quelle).abschlussVorher())!.steuerBescheide,
            (
              summe: 380.05,
              alleOhneErklaerung: false,
              vollstaendig: true,
              erwartet: 1,
              sicher: true,
            ));
      }
    });

    test('die Rücknahme führt die frühere Zeile den heutigen Bescheiden nach', () async {
      for (final (heute, frueher, vorlaeufig, erwartet)
          in <(double?, double?, bool?, (double?, bool?))>[
        // Unverändert, geändert, entfernt.
        (380.05, 380.05, false, (380.05, false)),
        (400.1, 380.05, false, (400.1, false)),
        (null, 380.05, false, (820, true)),
        // Von Hand: bleibt.
        (380.05, 500, false, (500, false)),
        (400.1, 500, false, (500, false)),
        (null, 500, false, (500, false)),
        // Vorläufig oder leer: weicht dem Bescheid.
        (380.05, 700, true, (380.05, false)),
        (380.05, null, null, (380.05, false)),
        (null, 700, true, (700, true)),
      ]) {
        await db.delete(db.jahre).go();
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
        await bescheid(2026, 380.05);
        await repo.speichereJahr(
          _voll(2026, abgeschlossenAm: DateTime.utc(2027, 1, 3)).copyWith(
            steuerErgebnis: Value(frueher),
            steuerVorlaeufig: Value(vorlaeufig),
          ),
          steuerErwartung: keineErwartung,
        );
        await abschliessen();
        await bescheid(2026, heute);

        await repo.abschlussZuruecknehmen(steuerErwartung: erwartung);
        expect(await steuer(2026), erwartet, reason: 'heute $heute, früher $frueher');
      }
    });

    const eine = Steuererwartung(personen: [Belegperson.person1], sicher: true);
    const beide = Steuererwartung(
      personen: [Belegperson.person1, Belegperson.person2],
      sicher: true,
    );

    /// Bescheid oder „keine Erklärung“ von Person 1; ohne beides ist sie offen.
    Future<void> person1({double? bescheid, bool keine = false}) =>
        db.into(db.steuererklaerungen).insertOnConflictUpdate(SteuererklaerungenCompanion.insert(
              steuerjahr: 2026,
              person: 'Person 1',
              keineErklaerungAm: Value(keine ? DateTime.utc(2027, 1, 2) : null),
              bescheidVom: Value(bescheid == null ? null : DateTime.utc(2027, 5, 5)),
              bescheidErgebnis: Value(bescheid),
            ));

    test('einer von zwei Bescheiden: Ohne Änderung kommt die Zeile unverändert zurück', () async {
      for (final nachgetragen in [true, false]) {
        await db.delete(db.jahre).go();
        await db.setzeEinstellung(Einstellung.planjahr, '2026');
        await person1(bescheid: 500.1);
        // Da wurde nur Person 1 erwartet; seither auch Person 2.
        await repo.speichereJahr(
          _voll(2026).copyWith(
            abgeschlossenAm: Value(nachgetragen ? null : DateTime.utc(2027, 1, 3)),
          ),
          steuerErwartung: eine,
        );
        final bisher = (await zeile(2026))!;
        expect(await steuer(2026), (500.1, false));

        await abschliessen(erwartung: beide);
        expect(await steuer(2026), (820, true));
        await repo.abschlussZuruecknehmen(steuerErwartung: beide);
        expect(await zeile(2026), bisher);

        // Mit einem geänderten Bescheid stimmt der frühere Betrag nicht mehr.
        await abschliessen(erwartung: beide);
        await person1(bescheid: 520);
        await repo.abschlussZuruecknehmen(steuerErwartung: beide);
        expect(await steuer(2026), nachgetragen ? (null, null) : (820, true));
      }
    });

    test('ebenso bei „keine Erklärung“ für eine von zweien', () async {
      await person1(keine: true);
      await repo.speichereJahr(_voll(2026), steuerErwartung: eine);
      final bisher = (await zeile(2026))!;
      expect(await steuer(2026), (null, false));

      await abschliessen(erwartung: beide);
      expect((await repo.abschlussVorher())!.steuerBescheide,
          (
            summe: null,
            alleOhneErklaerung: false,
            vollstaendig: false,
            erwartet: 2,
            sicher: true,
          ));
      await repo.abschlussZuruecknehmen(steuerErwartung: beide);
      expect(await zeile(2026), bisher);

      // Danach zurückgenommen: Das leere Ergebnis hat keinen Grund mehr.
      await abschliessen(erwartung: beide);
      await person1();
      await repo.abschlussZuruecknehmen(steuerErwartung: beide);
      expect(await steuer(2026), (820, true));
    });

    test('ein fortgesetzter Abschluss behält die gemerkten Bescheide', () async {
      await bescheid(2026, 380.05);
      await repo.speichereJahr(_voll(2026), steuerErwartung: erwartung);
      final planjahr = await db.einstellung(Einstellung.planjahr);
      final saldo = await db.einstellung(Einstellung.anfangssaldo);
      final steuerjahr = await db.einstellung(Einstellung.steuerjahr);
      final checkliste = await db.einstellung(Einstellung.checklisteJahr);
      await abschliessen();
      // Als wäre die App vor dem Wechsel des Planjahrs beendet worden.
      await db.setzeEinstellung(Einstellung.planjahr, planjahr);
      await db.setzeEinstellung(Einstellung.anfangssaldo, saldo);
      await db.setzeEinstellung(Einstellung.steuerjahr, steuerjahr);
      await db.setzeEinstellung(Einstellung.checklisteJahr, checkliste);
      await bescheid(2026, 400.1);

      await abschliessen();
      expect((await repo.abschlussVorher())!.steuerBescheide,
          (
            summe: 380.05,
            alleOhneErklaerung: false,
            vollstaendig: true,
            erwartet: 1,
            sicher: true,
          ));
      expect(await steuer(2026), (400.1, false));
      // Die frühere Zeile trug noch die alte Summe und folgt dem Bescheid.
      await repo.abschlussZuruecknehmen(steuerErwartung: erwartung);
      expect(await steuer(2026), (400.1, false));
    });

    test('scheitert das Nachführen, bleibt bei jedem Schreibweg alles wie vorher', () async {
      Future<void> scheitert(Future<Object?> Function() vorgang) async {
        final vorher = await bestand();
        await db.customStatement('CREATE TRIGGER sperre BEFORE UPDATE OF steuer_ergebnis ON jahre '
            "WHEN NEW.steuer_ergebnis = 380.05 BEGIN SELECT RAISE(ABORT, 'gesperrt'); END");
        await expectLater(
          vorgang(),
          throwsA(isA<Object>().having((f) => '$f', 'Text', contains('gesperrt'))),
        );
        await db.customStatement('DROP TRIGGER sperre');
        final danach = await bestand();
        expect(danach.$1, vorher.$1);
        expect(danach.$2, vorher.$2);
        expect(danach.$3, vorher.$3);
      }

      await bescheid(2024, 380.05);
      await bescheid(2026, 380.05);
      // Nachtragen und Wechsel der Jahreszahl.
      await scheitert(() => repo.speichereJahr(_jahr(2024), steuerErwartung: erwartung));
      await repo.speichereJahr(_jahr(2023, steuer: 10), steuerErwartung: erwartung);
      await scheitert(() => repo.speichereJahr(
            const JahreCompanion(jahr: Value(2024)),
            bisherigesJahr: 2023,
            steuerErwartung: erwartung,
          ));
      await scheitert(abschliessen);

      await repo.speichereJahr(_voll(2026), steuerErwartung: keineErwartung);
      await abschliessen();
      await scheitert(() => repo.abschlussZuruecknehmen(steuerErwartung: erwartung));
    });

    test('nach „keine Erklärung“ kommt mit der Rücknahme der spätere Bescheid an', () async {
      await db.into(db.steuererklaerungen).insert(SteuererklaerungenCompanion.insert(
            steuerjahr: 2026,
            person: 'Gemeinsam',
            keineErklaerungAm: Value(DateTime.utc(2027, 1, 2)),
          ));
      await repo.speichereJahr(_voll(2026), steuerErwartung: erwartung);
      expect(await steuer(2026), (null, false));
      await abschliessen();
      expect((await repo.abschlussVorher())!.steuerBescheide,
          (
            summe: null,
            alleOhneErklaerung: true,
            vollstaendig: true,
            erwartet: 1,
            sicher: true,
          ));

      await bescheid(2026, -120.05);
      await repo.abschlussZuruecknehmen(steuerErwartung: erwartung);
      expect(await steuer(2026), (-120.05, false));
    });

    test('ein Merkwert ohne die Bescheide bleibt lesbar', () async {
      await bescheid(2026, 380.05);
      await abschliessen();
      final json = jsonDecode(await db.einstellung(Einstellung.abschlussVorher))
          as Map<String, dynamic>;
      expect(json['steuerBescheide'], {
        'summe': 380.05,
        'alleOhneErklaerung': false,
        'vollstaendig': true,
        'erwartet': 1,
        'sicher': true,
      });
      json.remove('steuerBescheide');
      await db.setzeEinstellung(Einstellung.abschlussVorher, jsonEncode(json));

      final vorher = (await repo.abschlussVorher())!;
      expect((vorher.jahr, vorher.steuerBescheide), (2026, null));
      await repo.abschlussZuruecknehmen(steuerErwartung: erwartung);
      expect(await zeile(2026), isNull);
    });

    /// Der Stand von Person 2; ohne alles ist sie offen.
    Future<void> person2({double? bescheid, bool keine = false, bool abgegeben = false}) =>
        db.into(db.steuererklaerungen).insertOnConflictUpdate(SteuererklaerungenCompanion.insert(
              steuerjahr: 2026,
              person: 'Person 2',
              abgegebenAm: Value(abgegeben ? DateTime.utc(2027, 3) : null),
              keineErklaerungAm: Value(keine ? DateTime.utc(2027, 1, 2) : null),
              bescheidVom: Value(bescheid == null ? null : DateTime.utc(2027, 5, 5)),
              bescheidErgebnis: Value(bescheid),
            ));

    /// Trägt 2026 nach, schließt ab, ändert Person 2 und nimmt zurück.
    Future<(double?, bool?)> ruecknahme(
      Steuererwartung erwartung, {
      required Future<void> Function() davor,
      required Future<void> Function() danach,
      double? vonHand,
      bool aelter = false,
    }) async {
      await db.delete(db.jahre).go();
      await db.delete(db.steuererklaerungen).go();
      await db.setzeEinstellung(Einstellung.planjahr, '2026');
      await person1(bescheid: 500.1);
      await davor();
      await repo.speichereJahr(
        _voll(2026, abgeschlossenAm: DateTime.utc(2027, 1, 3)),
        steuerErwartung: erwartung,
      );
      if (vonHand != null) {
        await steuerVonHand(2026, vonHand);
      }
      await abschliessen(erwartung: erwartung);
      if (aelter) {
        final json = jsonDecode(await db.einstellung(Einstellung.abschlussVorher))
            as Map<String, dynamic>;
        (json['steuerBescheide'] as Map<String, dynamic>)
            .removeWhere((name, _) => name != 'summe' && name != 'alleOhneErklaerung');
        await db.setzeEinstellung(Einstellung.abschlussVorher, jsonEncode(json));
      }
      await danach();
      await repo.abschlussZuruecknehmen(steuerErwartung: erwartung);
      return steuer(2026);
    }

    test('die Rücknahme bemerkt auch, dass wieder eine Erklärung fehlt oder keine mehr',
        () async {
      const unsicher = Steuererwartung(
        personen: [],
        sicher: false,
        personenDerForm: [Belegperson.person1, Belegperson.person2],
      );
      for (final erwartung in [beide, unsicher]) {
        Future<void> ohne() => person2(keine: true);
        // Die Summe der Bescheide ist jedes Mal dieselbe.
        expect(await ruecknahme(erwartung, davor: ohne, danach: person2), (820, true));
        expect(await ruecknahme(erwartung, davor: ohne, danach: () => person2(abgegeben: true)),
            (820, true));
        expect(await ruecknahme(erwartung, davor: person2, danach: ohne), (500.1, false));
        expect(await ruecknahme(erwartung, davor: ohne, danach: ohne), (500.1, false));
        // Von Hand bleibt es immer.
        expect(await ruecknahme(erwartung, davor: ohne, danach: person2, vonHand: 7),
            (7, false));
        expect(await ruecknahme(erwartung, davor: person2, danach: ohne, vonHand: 7),
            (7, false));
      }
      // Nur Person 1 erwartet, dann gibt Person 2 doch ab.
      expect(
        await ruecknahme(eine, davor: person2, danach: () => person2(abgegeben: true)),
        (820, true),
      );
    });

    test('ein von Hand festgelegtes „kein Ergebnis“ kommt ohne Änderung unverändert zurück',
        () async {
      await person1(bescheid: 500.1);
      await repo.speichereJahr(_voll(2026), steuerErwartung: eine);
      await steuerVonHand(2026, null);
      final bisher = (await zeile(2026))!;
      await abschliessen(erwartung: eine);
      await repo.abschlussZuruecknehmen(steuerErwartung: eine);
      expect(await zeile(2026), bisher);
    });

    test('ein Merkwert nur mit Summe und „alle ohne Erklärung“ wirkt wie bisher', () async {
      // Unvollständig und gleiche Summe: Die Zeile kommt unverändert zurück.
      expect(
        await ruecknahme(
          beide,
          davor: () => person2(keine: true),
          danach: person2,
          aelter: true,
        ),
        (500.1, false),
      );
      // Sind heute alle da, gilt ihre Summe.
      expect(
        await ruecknahme(
          beide,
          davor: person2,
          danach: () => person2(keine: true),
          aelter: true,
        ),
        (500.1, false),
      );
    });
  });

  group('Stand vor dem Abschluss', () {
    final ohneZeile = Abschlussvorher(
      jahr: 2025,
      planjahr: '2025',
      anfangssaldo: '2100.0',
      steuerjahr: '',
      checklisteJahr: '',
      abgeschlossenAm: DateTime.utc(2026, 2, 14),
    );

    test('steht als JSON mit fester Reihenfolge in der Einstellung', () {
      expect(
        ohneZeile.alsJson(),
        '{"version":1,"jahr":2025,"planjahr":"2025","anfangssaldo":"2100.0","steuerjahr":"",'
        '"checklisteJahr":"","abgeschlossenAm":"2026-02-14","zeileBisher":null}',
      );
    });

    test('kommt ohne Zeile so zurück, wie er geschrieben wurde', () {
      final zurueck = Abschlussvorher.ausJson(ohneZeile.alsJson())!;
      expect(
        (
          zurueck.jahr,
          zurueck.planjahr,
          zurueck.anfangssaldo,
          zurueck.steuerjahr,
          zurueck.checklisteJahr,
          zurueck.abgeschlossenAm,
          zurueck.zeileBisher,
        ),
        (2025, '2025', '2100.0', '', '', DateTime.utc(2026, 2, 14), null),
      );
      expect(zurueck.abgeschlossenAm.isUtc, isTrue);
    });

    test('kommt mit der bisherigen Zeile samt aller Spalten und Tage zurück', () async {
      await repo.speichereJahr(_jahr(2025, steuer: 820).copyWith(
        nebenkostenErgebnis: const Value(-150),
        zinskosten: const Value(312.4),
        notiz: const Value('nachgetragen'),
        planEinnahmen: const Value(81200),
        planAusgaben: const Value(66900),
        planAbrechnungen: const Value(-180),
        istEinnahmen: const Value(81655.4),
        istAusgaben: const Value(67012.85),
        istMonate: const Value(12),
        quelle: const Value('ist_plus_plan'),
        istMaske: const Value(511),
        werteVonHand: const Value(true),
        tilgung: const Value(4820.5),
        versicherungsbeitraege: const Value(2140),
        liquide: const Value(17250),
        sparzieleAngespart: const Value(5800),
        anfangssaldo: const Value(2100),
        kontostandPlan: const Value(2350),
        kontostandIst: const Value(2315.87),
        standZum: Value(DateTime.utc(2025, 12, 31)),
        abgeschlossenAm: Value(DateTime.utc(2026, 2, 14)),
        steuerSchaetzung: const Value(820),
        steuerVorlaeufig: const Value(true),
        nebenkostenSchaetzung: const Value(-150),
        nebenkostenVorlaeufig: const Value(false),
      ), steuerErwartung: keineErwartung);
      final bisher = (await repo.beobachteJahre().first).single;
      final vorher = Abschlussvorher(
        jahr: 2025,
        planjahr: '2025',
        anfangssaldo: '0',
        steuerjahr: '2024',
        checklisteJahr: '2025',
        abgeschlossenAm: DateTime.utc(2026, 3, 1),
        zeileBisher: bisher,
      );

      // Über die Einstellung, wie der Abschluss ihn ablegt.
      await db.setzeEinstellung(Einstellung.abschlussVorher, vorher.alsJson());
      final zurueck =
          Abschlussvorher.ausJson(await db.einstellung(Einstellung.abschlussVorher))!;

      expect(zurueck.zeileBisher, bisher);
      expect(zurueck.zeileBisher!.standZum!.isUtc, isTrue);
      expect(zurueck.zeileBisher!.abgeschlossenAm!.isUtc, isTrue);
      expect(
        (zurueck.steuerjahr, zurueck.checklisteJahr, zurueck.abgeschlossenAm),
        ('2024', '2025', DateTime.utc(2026, 3, 1)),
      );
      // Und wieder hinein: derselbe Text.
      expect(zurueck.alsJson(), vorher.alsJson());
    });

    test('leer, kaputt oder aus einer anderen Version heißt: nichts zurückzunehmen', () {
      final text = ohneZeile.alsJson();
      for (final unbrauchbar in [
        '',
        '  ',
        '{',
        'null',
        '[1, 2]',
        text.replaceFirst('"version":1', '"version":2'),
        text.replaceFirst('"version":1,', ''),
        text.replaceFirst('"jahr":2025', '"jahr":"2025"'),
        text.replaceFirst('"2026-02-14"', '"14.02.2026"'),
        // Tage, die es nicht gibt.
        text.replaceFirst('"2026-02-14"', '"2026-02-30"'),
        text.replaceFirst('"2026-02-14"', '"2026-13-01"'),
        text.replaceFirst('"zeileBisher":null', '"zeileBisher":{"jahr":2025}'),
      ]) {
        expect(Abschlussvorher.ausJson(unbrauchbar), isNull, reason: unbrauchbar);
      }
    });

    test('mit der Zeile eines anderen Jahres heißt es ebenso: nichts zurückzunehmen', () async {
      await repo.speichereJahr(_jahr(2024, steuer: 410), steuerErwartung: keineErwartung);
      final fremd = (await repo.beobachteJahre().first).single;
      final passend = fremd.copyWith(jahr: 2025);

      Abschlussvorher mit(JahrZeile zeile) => Abschlussvorher(
            jahr: 2025,
            planjahr: '2025',
            anfangssaldo: '2100.0',
            steuerjahr: '',
            checklisteJahr: '',
            abgeschlossenAm: DateTime.utc(2026, 2, 14),
            zeileBisher: zeile,
          );

      expect(Abschlussvorher.ausJson(mit(passend).alsJson())?.zeileBisher, passend);
      expect(Abschlussvorher.ausJson(mit(fremd).alsJson()), isNull);
    });

    test('eine neue Datenbank hat nichts zurückzunehmen', () async {
      expect(await db.einstellung(Einstellung.abschlussVorher), '');
      expect(Abschlussvorher.ausJson(await db.einstellung(Einstellung.abschlussVorher)), isNull);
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

    await neuesRepo.speichereJahr(_jahr(2025), steuerErwartung: keineErwartung);
    await neuesRepo.setzeErledigt('budgets', true);
    expect((await neuesRepo.beobachteJahre().first).single.jahr, 2025);
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
  });
}
