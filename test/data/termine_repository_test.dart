import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/termine_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late TermineRepository repo;

  TermineCompanion termin(String name, DateTime datum, [String? bereich]) => TermineCompanion(
        datum: Value(datum),
        termin: Value(name),
        bereich: bereich == null ? const Value.absent() : Value(bereich),
      );

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = TermineRepository(db);
  });
  tearDown(() => db.close());

  test('Termine kommen nach Datum; ohne Angabe ist der Bereich „Sonstiges“', () async {
    await repo.speichern(termin('TÜV', DateTime.utc(2027, 3, 15), 'Mobilität'));
    await repo.speichern(termin('Ausweis', DateTime.utc(2026, 12, 31)));

    final liste = await repo.beobachteTermine().first;
    expect(liste.map((t) => (t.termin, t.bereich)), [('Ausweis', 'Sonstiges'), ('TÜV', 'Mobilität')]);
    expect(liste.first.datum, DateTime.utc(2026, 12, 31));
  });

  test('Ändern und Löschen treffen nur den einen Termin', () async {
    await repo.speichern(termin('TÜV', DateTime.utc(2027, 3, 15), 'Mobilität'));
    await repo.speichern(termin('Ausweis', DateTime.utc(2026, 12, 31)));
    final tuev = (await repo.beobachteTermine().first).last;

    await repo.speichern(termin('Hauptuntersuchung', DateTime.utc(2027, 4, 1), 'Auto'), id: tuev.id);
    var liste = await repo.beobachteTermine().first;
    final geaendert = liste.firstWhere((t) => t.id == tuev.id);
    expect((geaendert.termin, geaendert.datum, geaendert.bereich),
        ('Hauptuntersuchung', DateTime.utc(2027, 4, 1), 'Auto'));

    await repo.loeschen(tuev.id);
    liste = await repo.beobachteTermine().first;
    expect(liste.single.termin, 'Ausweis');
  });
}
