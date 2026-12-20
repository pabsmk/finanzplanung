import 'package:drift/drift.dart' show Value;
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
    expect(
      liste.map((t) => (t.termin, t.bereich)),
      [('Ausweis', 'Sonstiges'), ('TÜV', 'Mobilität')],
    );
    expect(liste.first.datum, DateTime.utc(2026, 12, 31));
  });

  test('Ändern und Löschen treffen nur den einen Termin', () async {
    await repo.speichern(termin('TÜV', DateTime.utc(2027, 3, 15), 'Mobilität'));
    await repo.speichern(termin('Ausweis', DateTime.utc(2026, 12, 31)));
    final tuev = (await repo.beobachteTermine().first).last;

    await repo.speichern(
      termin('Hauptuntersuchung', DateTime.utc(2027, 4, 1), 'Auto'),
      id: tuev.id,
    );
    var liste = await repo.beobachteTermine().first;
    final geaendert = liste.firstWhere((t) => t.id == tuev.id);
    expect((geaendert.termin, geaendert.datum, geaendert.bereich),
        ('Hauptuntersuchung', DateTime.utc(2027, 4, 1), 'Auto'));

    await repo.loeschen(tuev.id);
    liste = await repo.beobachteTermine().first;
    expect(liste.single.termin, 'Ausweis');
  });

  Future<TerminZeile> einziger() async => (await repo.beobachteTermine().first).single;

  test('mit eintrag angelegt, kommen Wiederholung, Ende und Notiz zurück', () async {
    await repo.speichern(TermineRepository.eintrag(
      datum: DateTime.utc(2026, 3, 1),
      termin: 'Rauchmelder prüfen',
      bereich: 'Wohnen',
      wiederholenMonate: 12,
      wiederholenBis: DateTime.utc(2030, 12, 31),
      notiz: 'Ersatzbatterien im Flurschrank',
    ));

    final t = await einziger();
    expect((t.termin, t.datum, t.bereich),
        ('Rauchmelder prüfen', DateTime.utc(2026, 3, 1), 'Wohnen'));
    expect((t.wiederholenMonate, t.wiederholenBis, t.notiz),
        (12, DateTime.utc(2030, 12, 31), 'Ersatzbatterien im Flurschrank'));
  });

  test('Ändern mit eintrag ohne Wiederholung und ohne Notiz leert alle drei', () async {
    await repo.speichern(TermineRepository.eintrag(
      datum: DateTime.utc(2026, 3, 1),
      termin: 'Rauchmelder prüfen',
      bereich: 'Wohnen',
      wiederholenMonate: 12,
      wiederholenBis: DateTime.utc(2030, 12, 31),
      notiz: 'Ersatzbatterien',
    ));
    final id = (await einziger()).id;

    await repo.speichern(
      TermineRepository.eintrag(
          datum: DateTime.utc(2026, 4, 1), termin: 'Rauchmelder prüfen', bereich: 'Wohnen'),
      id: id,
    );

    final t = await einziger();
    expect(t.datum, DateTime.utc(2026, 4, 1));
    expect((t.wiederholenMonate, t.wiederholenBis, t.notiz), (null, null, null));
  });

  test('die Notiz wird ohne Leerraum am Rand gespeichert, eine leere als NULL', () async {
    TermineCompanion mitNotiz(String notiz) => TermineRepository.eintrag(
        datum: DateTime.utc(2027, 3, 15), termin: 'TÜV', bereich: 'Mobilität', notiz: notiz);
    await repo.speichern(mitNotiz('   '));
    final id = (await einziger()).id;
    expect((await einziger()).notiz, isNull);

    await repo.speichern(mitNotiz('  Prüfstelle  '), id: id);
    expect((await einziger()).notiz, 'Prüfstelle');

    // Auch ein Teil-Update wird bereinigt.
    await repo.speichern(const TermineCompanion(notiz: Value('\t ')), id: id);
    expect((await einziger()).notiz, isNull);
  });

  for (final monate in [0, -3]) {
    test('eine Wiederholung von $monate Monaten wird einmalig, ihr Ende fällt weg', () async {
      await repo.speichern(TermineRepository.eintrag(
        datum: DateTime.utc(2027, 3, 15),
        termin: 'TÜV',
        bereich: 'Mobilität',
        wiederholenMonate: monate,
        wiederholenBis: DateTime.utc(2031, 3, 15),
      ));
      final t = await einziger();
      expect((t.wiederholenMonate, t.wiederholenBis), (null, null));

      // Ebenso beim Ändern eines Termins, der sich wiederholt.
      await repo.speichern(
        const TermineCompanion(wiederholenMonate: Value(24)),
        id: t.id,
      );
      await repo.speichern(
        TermineCompanion(
          wiederholenMonate: Value(monate),
          wiederholenBis: Value(DateTime.utc(2031, 3, 15)),
        ),
        id: t.id,
      );
      final geaendert = await einziger();
      expect((geaendert.wiederholenMonate, geaendert.wiederholenBis), (null, null));
    });
  }

  test('ein Monat ist die kleinste Wiederholung', () async {
    await repo.speichern(TermineRepository.eintrag(
      datum: DateTime.utc(2027, 3, 15),
      termin: 'TÜV',
      bereich: 'Mobilität',
      wiederholenMonate: 1,
      wiederholenBis: DateTime.utc(2027, 9, 15),
    ));
    final t = await einziger();
    expect((t.wiederholenMonate, t.wiederholenBis), (1, DateTime.utc(2027, 9, 15)));
  });

  test('eintrag mit Ende, aber ohne Rhythmus, liefert kein Ende', () {
    final daten = TermineRepository.eintrag(
      datum: DateTime.utc(2027, 3, 15),
      termin: 'TÜV',
      bereich: 'Mobilität',
      wiederholenBis: DateTime.utc(2031, 3, 15),
    );
    expect(daten.wiederholenBis, const Value<DateTime?>(null));
    expect(daten.wiederholenMonate, const Value<int?>(null));
  });

  test('ein Ende mit ausdrücklich leerem Rhythmus fällt weg, statt abgelehnt zu werden',
      () async {
    await repo.speichern(TermineRepository.eintrag(
      datum: DateTime.utc(2027, 3, 15),
      termin: 'TÜV',
      bereich: 'Mobilität',
      wiederholenMonate: 24,
      wiederholenBis: DateTime.utc(2031, 3, 15),
    ));
    final vorher = await einziger();

    await repo.speichern(
      TermineCompanion(
        wiederholenMonate: const Value(null),
        wiederholenBis: Value(DateTime.utc(2033, 3, 15)),
      ),
      id: vorher.id,
    );
    final t = await einziger();
    expect((t.wiederholenMonate, t.wiederholenBis), (null, null));
  });

  test('ein Ende ohne Angabe des Rhythmus wird abgelehnt, und die Zeile bleibt, wie sie war',
      () async {
    await repo.speichern(TermineRepository.eintrag(
      datum: DateTime.utc(2027, 3, 15),
      termin: 'TÜV',
      bereich: 'Mobilität',
      wiederholenMonate: 24,
    ));
    final vorher = await einziger();

    await expectLater(
      repo.speichern(TermineCompanion(wiederholenBis: Value(DateTime.utc(2031, 3, 15))),
          id: vorher.id),
      throwsArgumentError,
    );
    await expectLater(
      repo.speichern(TermineCompanion(
        datum: Value(DateTime.utc(2027, 3, 15)),
        termin: const Value('Neu'),
        wiederholenBis: Value(DateTime.utc(2031, 3, 15)),
      )),
      throwsArgumentError,
    );

    expect(await repo.beobachteTermine().first, [vorher]);
  });

  test('ohne die neuen Felder angelegt, sind Wiederholung, Ende und Notiz leer', () async {
    await db.into(db.termine).insert(TermineCompanion.insert(
          datum: DateTime.utc(2026, 12, 31),
          termin: 'Ausweis',
          bereich: const Value('Sonstiges'),
        ));
    final t = await einziger();
    expect((t.wiederholenMonate, t.wiederholenBis, t.notiz), (null, null, null));
  });
}
