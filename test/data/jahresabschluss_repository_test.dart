import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/jahresabschluss_repository.dart';
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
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
    db = AppDatenbank(NativeDatabase.memory());
    repo = JahresabschlussRepository(db);
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
  });
  tearDown(() => db.close());

  Future<List<int>> jahre() async => [for (final j in await repo.beobachteJahre().first) j.jahr];

  Future<JahrZeile?> zeile(int jahr) =>
      (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingleOrNull();

  /// Alles, was Abschluss und Rücknahme ändern könnten.
  Future<(List<JahrZeile>, Map<String, String>, Set<String>)> bestand() async => (
        await db.select(db.jahre).get(),
        {for (final e in await db.select(db.einstellungen).get()) e.schluessel: e.wert},
        await repo.beobachteErledigt().first,
      );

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

    test('dasselbe Jahr ändert nur die übergebenen Spalten', () async {
      await repo.speichereJahr(_voll(2025));
      final vorher = (await zeile(2025))!;

      await repo.speichereJahr(
        const JahreCompanion(
          jahr: Value(2025),
          einnahmen: Value(80000),
          kontostandIst: Value(null),
        ),
        bisherigesJahr: 2025,
      );

      expect(
        await zeile(2025),
        vorher.copyWith(einnahmen: 80000, kontostandIst: const Value(null)),
      );
    });

    test('ein anderes Jahr behält alle Spalten und die Notiz', () async {
      await repo.speichereJahr(_voll(2025, abgeschlossenAm: DateTime.utc(2026, 1, 9)));
      final vorher = (await zeile(2025))!;
      expect(_neueSpalten(vorher), everyElement(isNotNull));

      await repo.speichereJahr(
        const JahreCompanion(jahr: Value(2024), einnahmen: Value(70500)),
        bisherigesJahr: 2025,
      );

      expect(await jahre(), [2024]);
      expect(await zeile(2024), vorher.copyWith(jahr: 2024, einnahmen: 70500));
    });

    test('eine inzwischen gelöschte Zeile entsteht beim Speichern neu', () async {
      await repo.speichereJahr(_jahr(2025));
      await repo.loescheJahr(2025);

      await repo.speichereJahr(_jahr(2025, einnahmen: 71000), bisherigesJahr: 2025);
      expect((await zeile(2025))!.einnahmen, 71000);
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

    test('schreibt alle Spalten, den Anfangssaldo aus den Einstellungen und den Tag', () async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '2100.5');
      final werte = _voll(2026, abgeschlossenAm: DateTime.utc(2027, 1, 10, 15, 30));

      await repo.jahrAbschliessen(werte: werte, anfangssaldo: 2480.3);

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
      await repo.speichereJahr(_voll(2026));

      await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 59000).copyWith(
          abgeschlossenAm: Value(DateTime.utc(2026, 12, 20)),
        ),
        anfangssaldo: 0,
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
      await repo.speichereJahr(_voll(2026, abgeschlossenAm: DateTime.utc(2026, 1, 3)));
      final bisher = (await zeile(2026))!;

      await repo.jahrAbschliessen(
        werte: _jahr(2026).copyWith(abgeschlossenAm: Value(DateTime.utc(2027, 1, 4))),
        anfangssaldo: 2000,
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
      await repo.jahrAbschliessen(werte: _jahr(2026), anfangssaldo: 0);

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
      await repo.speichereJahr(_jahr(2025));
      // Ein Merkwert eines früheren Abschlusses bleibt stehen.
      await db.setzeEinstellung(Einstellung.abschlussVorher, '{"alt":true}');

      await expectLater(
        ohneArchiv.jahrAbschliessen(werte: _jahr(2026), anfangssaldo: 500),
        throwsA(isA<FileSystemException>()),
      );
      expect(await jahre(), [2025]);
      expect(await db.einstellung(Einstellung.planjahr), '2026');
      expect(await db.einstellung(Einstellung.anfangssaldo), '0');
      expect(await db.einstellung(Einstellung.checklisteJahr), '');
      expect(await db.einstellung(Einstellung.abschlussVorher), '{"alt":true}');

      // War das Jahr schon archiviert, gelten wieder seine alten Werte – alle.
      await repo.speichereJahr(_voll(2026));
      final bisher = (await zeile(2026))!;
      await expectLater(
        ohneArchiv.jahrAbschliessen(werte: _jahr(2026, einnahmen: 99000), anfangssaldo: 500),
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
      // Auch der Merkwert steht schon darin; zurücknehmen lässt sich dort nichts.
      final gemerkt =
          Abschlussvorher.ausJson(await archiv.einstellung(Einstellung.abschlussVorher))!;
      expect((gemerkt.jahr, gemerkt.planjahr), (2026, '2026'));
      await expectLater(
        JahresabschlussRepository(archiv).abschlussZuruecknehmen(),
        throwsA(isA<KeineRuecknahme>()),
      );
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

  group('Abschluss zurücknehmen', () {
    Future<void> abschliessen(int jahr, {DateTime? am}) => repo.jahrAbschliessen(
          werte: _voll(jahr, abgeschlossenAm: am ?? DateTime.utc(jahr + 1, 1, 10)),
          anfangssaldo: 13002.1,
        );

    setUp(() async {
      await db.setzeEinstellung(Einstellung.anfangssaldo, '12345.67');
    });

    test('stellt Planjahr, Anfangssaldo und Checkliste zurück und löscht die Zeile', () async {
      await repo.speichereJahr(_jahr(2025));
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

      final vorher = await repo.abschlussZuruecknehmen();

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
      await repo.speichereJahr(_jahr(2025));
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
        if (nachgetragen) await repo.speichereJahr(frueher);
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
        await repo.abschlussZuruecknehmen();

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
      await repo.speichereJahr(_voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1)));
      final bisher = (await zeile(2026))!;
      await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 1).copyWith(abgeschlossenAm: Value(DateTime.utc(2027))),
        anfangssaldo: 0,
      );

      await repo.abschlussZuruecknehmen();

      expect(await zeile(2026), bisher);
    });

    test('ein Merkwert aus der Zeit vor den Konten lässt sich lesen und zurücknehmen',
        () async {
      await repo.speichereJahr(_voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1)));
      final bisher = (await zeile(2026))!;
      await repo.jahrAbschliessen(
        werte: _jahr(2026, einnahmen: 1).copyWith(abgeschlossenAm: Value(DateTime.utc(2027))),
        anfangssaldo: 0,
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
      await repo.abschlussZuruecknehmen();

      final zurueck = (await zeile(2026))!;
      expect(zurueck.kontostandQuelle, isNull);
      expect(zurueck, bisher);
    });

    test('Zurückstellen behält die Quelle des Kontostands', () async {
      await repo.speichereJahr(_voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1)));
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
      );
      expect((await zeile(2026))!.kontostandQuelle, 'konten');
      // Der Merkwert behält seine Fassung; einer aus der Zeit vor den Konten
      // lässt sich so weiter lesen.
      final json = jsonDecode(await db.einstellung(Einstellung.abschlussVorher))
          as Map<String, dynamic>;
      expect(json['version'], 1);

      await repo.abschlussZuruecknehmen();

      expect(await zeile(2026), isNull);
      expect(await db.einstellung(Einstellung.anfangssaldo), '12345.67');
    });

    test('ein Abschluss mit der Summe der Konten über einer nachgetragenen Zeile: '
        'Die Rücknahme bringt deren leere Quelle zurück', () async {
      await repo.speichereJahr(_voll(2026, abgeschlossenAm: DateTime.utc(2025, 3, 1)));
      final bisher = (await zeile(2026))!;
      expect(bisher.kontostandQuelle, isNull);
      await repo.jahrAbschliessen(
        werte: _voll(2026, abgeschlossenAm: DateTime.utc(2027, 1, 10))
            .copyWith(kontostandIst: const Value(31100), kontostandQuelle: const Value('konten')),
        anfangssaldo: 31100,
      );
      expect((await zeile(2026))!.kontostandQuelle, 'konten');

      await repo.abschlussZuruecknehmen();

      final zurueck = (await zeile(2026))!;
      expect(zurueck.kontostandQuelle, isNull);
      expect(zurueck, bisher);
    });

    test('ein weitergeblättertes Steuerjahr bleibt, eine alte Liste beginnt neu', () async {
      await db.setzeEinstellung(Einstellung.checklisteJahr, '2025');
      await abschliessen(2026);
      await db.setzeEinstellung(Einstellung.steuerjahr, '2027');

      await repo.abschlussZuruecknehmen();

      expect(await db.einstellung(Einstellung.steuerjahr), '2027');
      expect(await db.einstellung(Einstellung.checklisteJahr), '');
    });

    test('ein Steuerjahr, das schon vor dem Abschluss stand, bleibt', () async {
      await db.setzeEinstellung(Einstellung.steuerjahr, '2026');
      await db.setzeEinstellung(Einstellung.checklisteJahr, '2026');
      await abschliessen(2026);

      await repo.abschlussZuruecknehmen();

      expect(await db.einstellung(Einstellung.steuerjahr), '2026');
      expect(await db.einstellung(Einstellung.checklisteJahr), '2026');
    });

    group('geht nicht, und nichts ändert sich', () {
      Future<void> gesperrt() async {
        final davor = await bestand();
        await expectLater(repo.abschlussZuruecknehmen(), throwsA(isA<KeineRuecknahme>()));
        final danach = await bestand();
        expect(danach.$1, davor.$1);
        expect(danach.$2, davor.$2);
        expect(danach.$3, davor.$3);
      }

      test('ohne Merkwert', () async {
        await repo.speichereJahr(_voll(2026));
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
        await repo.speichereJahr(_jahr(2027));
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
        await repo.speichereJahr(_jahr(2026));
        await gesperrt();
      });

      test('ein zweites Mal', () async {
        await abschliessen(2026);
        await repo.abschlussZuruecknehmen();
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

      final erstes = await dateiRepo.jahrAbschliessen(werte: _jahr(2026), anfangssaldo: 0);
      await dateiRepo.abschlussZuruecknehmen();
      expect(File(erstes.archivdatei!).existsSync(), isTrue);
      expect(await datei.einstellung(Einstellung.planjahr), '2026');

      final zweites = await dateiRepo.jahrAbschliessen(werte: _jahr(2026), anfangssaldo: 0);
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
      await repo.speichereJahr(_voll(2026));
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
      await repo.speichereJahr(_voll(2026).copyWith(standZum: Value(DateTime.utc(2026, 12, 20))));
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
      );
      await repo.ausIstNeuBerechnen(2026, ist: ist, stand: stand);
      z = (await zeile(2026))!;
      expect(z.kontostandIst, 2480.3);
    });

    test('lässt den Merkwert des Abschlusses in Ruhe', () async {
      await repo.jahrAbschliessen(werte: _jahr(2026), anfangssaldo: 0);
      final merkwert = await db.einstellung(Einstellung.abschlussVorher);

      await repo.ausIstNeuBerechnen(2026, ist: ist);

      expect(await db.einstellung(Einstellung.abschlussVorher), merkwert);
      expect(await repo.abschlussZuruecknehmen(), isA<Abschlussvorher>());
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
          repo.speichereJahr(_voll(2026).copyWith(kontostandIst: const Value(null)));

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
        await repo.speichereJahr(_voll(2026));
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
      );
      return (await zeile(2026))!;
    }

    Future<void> bearbeiten(JahreCompanion daten, {int bisher = 2026}) =>
        repo.speichereJahr(daten, bisherigesJahr: bisher);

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
        ));

    Future<JahrZeile> zeile(int jahr) =>
        (db.select(db.jahre)..where((j) => j.jahr.equals(jahr))).getSingle();

    test('der Steuerbescheid ersetzt das vorläufige Ergebnis, die Schätzung bleibt', () async {
      await vorlaeufig(2025);
      final vorher = await zeile(2025);

      await repo.ergebnisEintragen(jahr: 2025, art: Ergebnisart.steuer, betrag: 1015.5);

      final z = await zeile(2025);
      expect((z.steuerErgebnis, z.steuerVorlaeufig, z.steuerSchaetzung), (1015.5, false, 820));
      // Sonst ändert sich nichts – auch nicht an den Nebenkosten.
      expect(
        z,
        vorher.copyWith(steuerErgebnis: const Value(1015.5), steuerVorlaeufig: const Value(false)),
      );
    });

    test('die Nebenkostenabrechnung ersetzt das vorläufige Ergebnis, die Schätzung bleibt',
        () async {
      await vorlaeufig(2025);
      final vorher = await zeile(2025);

      await repo.ergebnisEintragen(jahr: 2025, art: Ergebnisart.nebenkosten, betrag: 64.2);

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

      await repo.ergebnisEintragen(jahr: 2025, art: Ergebnisart.steuer);
      var z = await zeile(2025);
      expect((z.steuerErgebnis, z.steuerVorlaeufig, z.steuerSchaetzung), (null, false, 820));
      expect((z.nebenkostenErgebnis, z.nebenkostenVorlaeufig), (-150, true));

      await repo.ergebnisEintragen(jahr: 2025, art: Ergebnisart.nebenkosten, betrag: null);
      z = await zeile(2025);
      expect(
        (z.nebenkostenErgebnis, z.nebenkostenVorlaeufig, z.nebenkostenSchaetzung),
        (null, false, -150),
      );
    });

    test('eine Zeile ohne Kennzeichen bekommt das Ergebnis genauso', () async {
      await repo.speichereJahr(_jahr(2023, steuer: -350));

      await repo.ergebnisEintragen(jahr: 2023, art: Ergebnisart.steuer, betrag: -410);

      final z = await zeile(2023);
      expect((z.steuerErgebnis, z.steuerVorlaeufig, z.steuerSchaetzung), (-410, false, null));
      expect(z.nebenkostenVorlaeufig, isNull);
    });

    test('für ein Jahr ohne Zeile gibt es einen Fehler, und nichts ändert sich', () async {
      await vorlaeufig(2025);
      final vorher = await repo.beobachteJahre().first;

      await expectLater(
        repo.ergebnisEintragen(jahr: 2024, art: Ergebnisart.steuer, betrag: 100),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        repo.ergebnisEintragen(jahr: 2024, art: Ergebnisart.nebenkosten),
        throwsA(isA<StateError>()),
      );
      expect(await repo.beobachteJahre().first, vorher);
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
      ));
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
      await repo.speichereJahr(_jahr(2024, steuer: 410));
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

    await neuesRepo.speichereJahr(_jahr(2025));
    await neuesRepo.setzeErledigt('budgets', true);
    expect((await neuesRepo.beobachteJahre().first).single.jahr, 2025);
    // Die vorhandenen Daten bleiben.
    expect((await neu.select(neu.zaehler).getSingle()).name, 'Strom');
  });
}
