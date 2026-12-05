import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/budget_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/einstellungen_repository.dart';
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
}
