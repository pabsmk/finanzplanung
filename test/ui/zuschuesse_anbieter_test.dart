// Was der Anbieter der Zuschüsse aus den Angaben des Planjahres macht.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/app/anbieter.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/steuer_repository.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:finanzplanung/ui/zuschuesse/zuschuesse_anbieter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  ProviderContainer? container;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory(), uhr: () => DateTime(2026, 12, 3, 8));
    await db.setzeEinstellung(Einstellung.planjahr, '2026');
    await db.setzeEinstellung(Einstellung.zusammenveranlagung, zusammenveranlagungNein);
    // Nur Person 1 liegt über der Einkommensgrenze der Sparzulage.
    for (final (person, brutto) in [
      (Belegperson.person1, 90000.0),
      (Belegperson.person2, 20000.0),
    ]) {
      await db.into(db.steuerangaben).insertOnConflictUpdate(SteuerangabenCompanion.insert(
            steuerjahr: 2026,
            person: person.bezeichnung,
            bruttolohn: Value(brutto),
          ));
    }
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  Future<void> setzeStatus(Belegperson person, String status) =>
      (db.update(db.personen)..where((p) => p.person.equals(person.bezeichnung)))
          .write(PersonenCompanion(status: Value(status)));

  /// Die Prüfung zum 03.12.2026 mit dem Stand, den die Datenbank jetzt hat.
  Future<Zuschusspruefung> pruefung() {
    container = ProviderContainer(overrides: [
      datenbankProvider.overrideWithValue(db),
      stichtagProvider.overrideWithValue(DateTime.utc(2026, 12, 3)),
    ]);
    final fertig = Completer<Zuschusspruefung>();
    final abo = container!.listen(zuschussuebersichtProvider, (_, neu) {
      if (fertig.isCompleted) return;
      if (neu.hasError) {
        fertig.completeError(neu.error!);
      } else if (neu.hasValue) {
        fertig.complete(neu.requireValue.pruefung);
      }
    }, fireImmediately: true);
    return fertig.future.timeout(const Duration(seconds: 10)).whenComplete(abo.close);
  }

  void erwarte(Zuschusspruefung p, List<int> arbeitnehmer, String sparzulage) {
    expect([for (final e in p.grundlagen.erklaerungen) e.arbeitnehmer], arbeitnehmer);
    expect(p.zeile(Leistung.sparzulage).statustext, sparzulage);
  }

  test('der Status von Person 2 zählt in ihrer eigenen Erklärung', () async {
    await setzeStatus(Belegperson.person2, 'Rentner');
    erwarte(await pruefung(), [1, 0], '✖ Einkommen zu hoch');
  });

  test('der Status von Person 1 zählt in ihrer eigenen Erklärung', () async {
    await setzeStatus(Belegperson.person1, 'Rentner');
    erwarte(await pruefung(), [0, 1], '● möglich');
  });

  test('eine fehlende Person zählt als Arbeitnehmer', () async {
    await setzeStatus(Belegperson.person1, 'Rentner');
    await (db.delete(db.personen)
          ..where((p) => p.person.equals(Belegperson.person2.bezeichnung)))
        .go();
    erwarte(await pruefung(), [0, 1], '● möglich');
  });

  test('auch ohne Zeile von Person 1 behält Person 2 ihren Status', () async {
    await setzeStatus(Belegperson.person2, 'Rentner');
    await (db.delete(db.personen)
          ..where((p) => p.person.equals(Belegperson.person1.bezeichnung)))
        .go();
    erwarte(await pruefung(), [1, 0], '✖ Einkommen zu hoch');
  });

  Future<void> halteFest(int jahr, {required String status1, required String status2}) =>
      db.into(db.steuerhaushalte).insert(SteuerhaushalteCompanion.insert(
            steuerjahr: Value(jahr),
            form: 'unverheiratet',
            kinder: 0,
            status1: status1,
            status2: status2,
            kirchensteuer1: false,
            kirchensteuer2: false,
            herkunft: 'abgabe',
            festgehaltenAm: DateTime.utc(2026, 12, 1),
          ));

  test('ein festgehaltenes Planjahr behält seinen Status', () async {
    await halteFest(2026, status1: 'Arbeitnehmer', status2: 'Rentner');
    await setzeStatus(Belegperson.person1, 'Rentner');
    erwarte(await pruefung(), [1, 0], '✖ Einkommen zu hoch');
  });

  test('ein anderes festgehaltenes Jahr zählt nicht', () async {
    await halteFest(2025, status1: 'Arbeitnehmer', status2: 'Rentner');
    await setzeStatus(Belegperson.person1, 'Rentner');
    erwarte(await pruefung(), [0, 1], '● möglich');
  });

  test('gibt nur eine Person eine Erklärung ab, zählt Person 2 nicht', () async {
    await db.setzeEinstellung(Einstellung.haushaltsform, 'allein');
    erwarte(await pruefung(), [1], '✖ Einkommen zu hoch');
    container!.dispose();
    await setzeStatus(Belegperson.person1, 'Rentner');
    erwarte(await pruefung(), [0], '–');
  });
}
