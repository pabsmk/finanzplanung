import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher _fehlerMit(String text) => throwsA(predicate((e) => '$e'.contains(text), text));

void main() {
  late AppDatenbank db;

  setUp(() => db = AppDatenbank(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> budgetstand(String kategorie, DateTime ab, double betrag) => db
      .into(db.budgetstaende)
      .insert(BudgetstaendeCompanion.insert(kategorie: kategorie, gueltigAb: ab, betrag: betrag));

  test('je Kategorie und Tag höchstens eine Budgetänderung', () async {
    await budgetstand('Lebensmittel', DateTime.utc(2027, 1, 1), 750);
    await expectLater(
      budgetstand('Lebensmittel', DateTime.utc(2027, 1, 1), 800),
      _fehlerMit('UNIQUE constraint failed'),
    );
    // Dieselbe Kategorie an einem anderen Tag und eine andere am selben Tag.
    await budgetstand('Lebensmittel', DateTime.utc(2027, 2, 1), 800);
    await budgetstand('Wohnen', DateTime.utc(2027, 1, 1), 1200);

    expect(
      [
        for (final b in await db.select(db.budgetstaende).get())
          (b.kategorie, b.gueltigAb, b.betrag),
      ],
      unorderedEquals([
        ('Lebensmittel', DateTime.utc(2027, 1, 1), 750.0),
        ('Lebensmittel', DateTime.utc(2027, 2, 1), 800.0),
        ('Wohnen', DateTime.utc(2027, 1, 1), 1200.0),
      ]),
    );
  });

  test('die neuen Spalten am Stichwort sind leer erlaubt und ohne Vorgabe', () async {
    final id = await db.into(db.stichworte).insert(StichworteCompanion.insert(
          position: 999,
          stichwort: 'Bäckerei Beispiel',
          kategorie: 'Lebensmittel',
        ));
    final s = await (db.select(db.stichworte)..where((s) => s.id.equals(id))).getSingle();
    expect((s.zahlungsart, s.zuordnung), (null, null));
  });

  test('ab Werk merkt sich kein Stichwort einen Vertrag oder Kredit', () async {
    final stichworte = await db.select(db.stichworte).get();
    expect(stichworte, isNotEmpty);
    for (final s in stichworte) {
      expect((s.zahlungsart, s.zuordnung), (null, null), reason: s.stichwort);
    }
  });
}
