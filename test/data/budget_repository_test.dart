import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/budget_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Die Tests zur Migration öffnen bewusst eine zweite Datenbank auf einer eigenen Datei.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatenbank db;
  late BudgetRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = BudgetRepository(db);
  });
  tearDown(() => db.close());

  test('Budgets lassen sich festlegen und ändern; 0 entfernt sie', () async {
    expect(await repo.beobachteBudgets().first, isEmpty);

    await repo.setze('Wohnen', 1150);
    await repo.setze('Energie', 100);
    await repo.setze('Energie', 120);
    expect(await repo.beobachteBudgets().first, {'Wohnen': 1150.0, 'Energie': 120.0});

    await repo.setze('Wohnen', 0);
    expect(await repo.beobachteBudgets().first, {'Energie': 120.0});
  });

  test('das Budget folgt einer umbenannten Kategorie und geht mit einer gelöschten', () async {
    final einstellungen = EinstellungenRepository(db);
    await repo.setze('Energie', 100);
    await repo.setze('Kinder', 220);

    await einstellungen.listenwertUmbenennen(Listen.kategorienAusgaben, 'Energie', 'Strom & Wärme');
    expect(await repo.beobachteBudgets().first, {'Strom & Wärme': 100.0, 'Kinder': 220.0});

    await einstellungen.listenwertLoeschen(Listen.kategorienAusgaben, 'Kinder');
    expect(await repo.beobachteBudgets().first, {'Strom & Wärme': 100.0});
  });

  test('eine Datenbank der Version 1 bekommt die Tabelle der Budgets nachgerüstet', () async {
    final ordner = Directory.systemTemp.createTempSync('finanzplanung_test');
    addTearDown(() => ordner.deleteSync(recursive: true));
    final datei = File('${ordner.path}/v1.sqlite');

    // Stand vor dem Modul Budget nachstellen: ohne die Tabelle, Version 1.
    final alt = AppDatenbank(NativeDatabase(datei));
    await alt.setzeEinstellung(Einstellung.warnfristTage, '45');
    await alt.customStatement('DROP TABLE budgets');
    await alt.customStatement('PRAGMA user_version = 1');
    await alt.close();

    final neu = AppDatenbank(NativeDatabase(datei));
    addTearDown(neu.close);
    await BudgetRepository(neu).setze('Wohnen', 1150);
    expect(await BudgetRepository(neu).beobachteBudgets().first, {'Wohnen': 1150.0});
    // Die vorhandenen Daten bleiben.
    expect(await neu.einstellung(Einstellung.warnfristTage), '45');
    expect(await neu.select(neu.personen).get(), hasLength(2));
  });

  DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

  Future<List<(String, DateTime, double)>> zeilen() async => [
        for (final z in await (db.select(db.budgetstaende)
              ..orderBy([
                (s) => OrderingTerm(expression: s.kategorie),
                (s) => OrderingTerm(expression: s.gueltigAb),
              ]))
            .get())
          (z.kategorie, z.gueltigAb, z.betrag),
      ];

  group('Budgetänderungen', () {
    test('eine Budgetänderung gilt ab dem Monatsersten und ersetzt eine im selben Monat', () async {
      await repo.setze('Energie', 180);

      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 4, 17), betrag: 210);
      expect(await zeilen(), [('Energie', tag(2027, 4, 1), 210.0)]);

      // Ein zweiter Aufruf im selben Monat ersetzt die Budgetänderung.
      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 4, 30), betrag: 220);
      expect(await zeilen(), [('Energie', tag(2027, 4, 1), 220.0)]);

      // Mit dem bisherigen Tag wird die Budgetänderung verschoben.
      await repo.standSpeichern(
        'Energie',
        gueltigAb: tag(2027, 6, 1),
        betrag: 220,
        bisherAb: tag(2027, 4, 1),
      );
      expect(await zeilen(), [('Energie', tag(2027, 6, 1), 220.0)]);

      // 0 heißt „ab dann kein Budget“ und wird gespeichert.
      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 9, 1), betrag: 0);
      expect(await zeilen(), [
        ('Energie', tag(2027, 6, 1), 220.0),
        ('Energie', tag(2027, 9, 1), 0.0),
      ]);

      // Der Ausgangswert bleibt, und es entsteht keine weitere Zeile in den Budgets.
      expect(await repo.beobachteBudgets().first, {'Energie': 180.0});
    });

    test('eine Kategorie ohne Liste und ohne Budget wird angenommen', () async {
      await repo.standSpeichern('Ohne Liste', gueltigAb: tag(2027, 1, 1), betrag: 50);
      expect(await zeilen(), [('Ohne Liste', tag(2027, 1, 1), 50.0)]);
      expect(await repo.beobachteBudgets().first, isEmpty);
    });

    test('Löschen trifft genau eine Budgetänderung; eine fehlende ohne Fehler', () async {
      await repo.setze('Energie', 180);
      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 1, 1), betrag: 190);
      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 4, 1), betrag: 210);
      await repo.standSpeichern('Geschenke', gueltigAb: tag(2027, 1, 1), betrag: 0);

      await repo.standLoeschen('Energie', tag(2027, 1, 1));
      expect(await zeilen(), [
        ('Energie', tag(2027, 4, 1), 210.0),
        ('Geschenke', tag(2027, 1, 1), 0.0),
      ]);

      await repo.standLoeschen('Energie', tag(2027, 2, 1));
      await repo.standLoeschen('Unbekannt', tag(2027, 4, 1));
      expect(await zeilen(), hasLength(2));
      expect(await repo.beobachteBudgets().first, {'Energie': 180.0});
    });

    test('setze mit 0 entfernt nur den Ausgangswert, die Budgetänderungen bleiben', () async {
      await repo.setze('Energie', 180);
      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 1, 1), betrag: 190);

      await repo.setze('Energie', 0);
      expect(await repo.beobachteBudgets().first, isEmpty);
      expect(await zeilen(), [('Energie', tag(2027, 1, 1), 190.0)]);
    });

    test('die Budgetänderungen kommen je Kategorie nach Datum geordnet', () async {
      expect(await repo.beobachteStaende().first, isEmpty);

      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 4, 1), betrag: 210);
      await repo.standSpeichern('Geschenke', gueltigAb: tag(2027, 1, 1), betrag: 0);
      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 1, 1), betrag: 190);
      await repo.standSpeichern('Geschenke', gueltigAb: tag(2026, 11, 1), betrag: 120);
      await repo.setze('Drogerie', 80);

      final staende = await repo.beobachteStaende().first;
      expect(staende.keys, unorderedEquals(['Energie', 'Geschenke']));
      expect(staende['Energie'], [
        Stand(gueltigAb: tag(2027, 1, 1), wert: 190.0),
        Stand(gueltigAb: tag(2027, 4, 1), wert: 210.0),
      ]);
      expect(staende['Geschenke'], [
        Stand(gueltigAb: tag(2026, 11, 1), wert: 120.0),
        Stand(gueltigAb: tag(2027, 1, 1), wert: 0.0),
      ]);
    });

    test('der Strom meldet Einfügen und Löschen', () async {
      final werte = <Map<String, List<Stand<double>>>>[];
      final abo = repo.beobachteStaende().listen(werte.add);
      addTearDown(abo.cancel);
      Future<void> warten(int anzahl) async {
        for (var i = 0; i < 50 && werte.length < anzahl; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }

      await warten(1);
      expect(werte.last, isEmpty);

      await repo.standSpeichern('Energie', gueltigAb: tag(2027, 4, 1), betrag: 210);
      await warten(2);
      expect(werte.last, {
        'Energie': [Stand(gueltigAb: tag(2027, 4, 1), wert: 210.0)],
      });

      await repo.standLoeschen('Energie', tag(2027, 4, 1));
      await warten(3);
      expect(werte.last, isEmpty);
    });
  });
}
