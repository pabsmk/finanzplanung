import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/kontoabgleiche_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late KontoabgleicheRepository repo;

  setUp(() async {
    db = AppDatenbank(NativeDatabase.memory());
    repo = KontoabgleicheRepository(db);
    await (db.update(db.konten)..where((k) => k.id.equals(1))).write(KontenCompanion(
      anfangsstand: const Value(2350),
      anfangsstandAm: Value(DateTime.utc(2026)),
    ));
  });
  tearDown(() => db.close());

  Future<List<KontoabgleichZeile>> abgleiche() => db.select(db.kontoabgleiche).get();

  test('speichern legt an, ersetzt am selben Tag und legt nie eine Buchung an', () async {
    final buchungenVorher = await db.select(db.buchungen).get();
    await repo.speichern(kontoId: 1, datum: DateTime.utc(2026, 8, 31), kontostand: 2918.30);
    await repo.speichern(
      kontoId: 1,
      datum: DateTime(2026, 10, 31, 15),
      kontostand: 2782.95,
      notiz: ' Tippfehler ',
    );
    var alle = await abgleiche();
    expect(alle.map((a) => (a.datum, a.kontostand, a.notiz)), [
      (DateTime.utc(2026, 8, 31), 2918.30, ''),
      (DateTime.utc(2026, 10, 31), 2782.95, 'Tippfehler'),
    ]);

    // Ein neuer Abgleich am selben Tag ersetzt den alten.
    await repo.speichern(kontoId: 1, datum: DateTime.utc(2026, 10, 31), kontostand: 2801.45);
    alle = await abgleiche();
    expect(alle.map((a) => (a.datum, a.kontostand)), [
      (DateTime.utc(2026, 8, 31), 2918.30),
      (DateTime.utc(2026, 10, 31), 2801.45),
    ]);

    // Ein negativer Stand wird gespeichert, wie er ist.
    await repo.speichern(kontoId: 1, datum: DateTime.utc(2026, 11, 20), kontostand: -297.15);
    expect((await abgleiche()).last.kontostand, -297.15);
    expect(await db.select(db.buchungen).get(), buchungenVorher);
    expect(await db.select(db.zahlungen).get(), isEmpty);

    // Am Anfangsdatum selbst ist ein Abgleich möglich.
    await repo.speichern(kontoId: 1, datum: DateTime.utc(2026), kontostand: 2350);
    expect(await abgleiche(), hasLength(4));

    final strom = await repo.beobachteAbgleiche().first;
    expect(strom.map((a) => a.datum), [
      DateTime.utc(2026),
      DateTime.utc(2026, 8, 31),
      DateTime.utc(2026, 10, 31),
      DateTime.utc(2026, 11, 20),
    ]);

    await repo.loeschen(strom.first.id);
    expect(await abgleiche(), hasLength(3));
  });

  test('ohne Anfangsstand und vor dem Anfangsdatum StateError', () async {
    await expectLater(
      repo.speichern(kontoId: 1, datum: DateTime.utc(2025, 12, 31), kontostand: 2350),
      throwsA(isA<StateError>()),
    );
    final ohne = await db.into(db.konten).insert(KontenCompanion.insert(
          name: 'Visa',
          art: kontoartKreditkarte,
          position: const Value(2),
        ));
    await expectLater(
      repo.speichern(kontoId: ohne, datum: DateTime.utc(2026, 10, 31), kontostand: -297.15),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      repo.speichern(kontoId: 999, datum: DateTime.utc(2026, 10, 31), kontostand: 1),
      throwsA(isA<StateError>()),
    );
    expect(await abgleiche(), isEmpty);
  });

  test('ein geschlossenes Konto lässt sich abgleichen', () async {
    final karte = await db.into(db.konten).insert(KontenCompanion.insert(
          name: 'Karte alt',
          art: kontoartKreditkarte,
          anfangsstand: const Value(-84.10),
          anfangsstandAm: Value(DateTime.utc(2025, 12)),
          geschlossenAm: Value(DateTime.utc(2026, 3, 31)),
          position: const Value(4),
        ));
    await repo.speichern(kontoId: karte, datum: DateTime.utc(2026, 4, 30), kontostand: 0);
    final a = (await abgleiche()).single;
    expect((a.kontoId, a.datum, a.kontostand), (karte, DateTime.utc(2026, 4, 30), 0.0));
  });

  test('ändern auf den Tag eines anderen: der andere geht, der eigene behält seine id',
      () async {
    await repo.speichern(kontoId: 1, datum: DateTime.utc(2026, 8, 31), kontostand: 2918.30);
    await repo.speichern(kontoId: 1, datum: DateTime.utc(2026, 10, 31), kontostand: 2782.95);
    final oktober = (await abgleiche()).last;

    await repo.speichern(
      kontoId: 1,
      datum: DateTime.utc(2026, 8, 31),
      kontostand: 2900,
      notiz: 'verschoben',
      bisherId: oktober.id,
    );

    final alle = await abgleiche();
    expect(alle, hasLength(1));
    final a = alle.single;
    expect((a.id, a.datum, a.kontostand, a.notiz),
        (oktober.id, DateTime.utc(2026, 8, 31), 2900.0, 'verschoben'));

    // Am eigenen Tag bleibt der Abgleich derselbe.
    await repo.speichern(
      kontoId: 1,
      datum: DateTime.utc(2026, 8, 31),
      kontostand: 2918.30,
      bisherId: oktober.id,
    );
    final danach = (await abgleiche()).single;
    expect((danach.id, danach.kontostand), (oktober.id, 2918.30));
  });
}
