import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late BuchungenRepository repo;

  BuchungenCompanion buchung(String beschreibung, DateTime datum, {double betrag = 50}) =>
      BuchungenCompanion(
        datum: Value(datum),
        beschreibung: Value(beschreibung),
        kategorie: const Value('Lebensmittel'),
        typ: const Value(buchungstypAusgabe),
        betrag: Value(betrag),
      );

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = BuchungenRepository(db);
  });
  tearDown(() => db.close());

  test('Buchungen kommen neueste zuerst; am selben Tag die zuletzt erfasste', () async {
    await repo.speichern(buchung('Oktober', DateTime.utc(2026, 10, 5)));
    await repo.speichern(buchung('Dezember früh', DateTime.utc(2026, 12, 1)));
    await repo.speichern(buchung('November', DateTime.utc(2026, 11, 20)));
    await repo.speichern(buchung('Dezember spät', DateTime.utc(2026, 12, 1)));

    final liste = await repo.beobachteBuchungen().first;
    expect(liste.map((b) => b.beschreibung),
        ['Dezember spät', 'Dezember früh', 'November', 'Oktober']);
  });

  test('Ändern und Löschen treffen nur die eine Buchung', () async {
    await repo.speichern(buchung('Einkauf', DateTime.utc(2026, 11, 4), betrag: 142.30));
    await repo.speichern(buchung('Tanken', DateTime.utc(2026, 11, 6), betrag: 68.40));
    final einkauf =
        (await repo.beobachteBuchungen().first).firstWhere((b) => b.beschreibung == 'Einkauf');

    await repo.speichern(
        buchung('Wocheneinkauf', DateTime.utc(2026, 11, 5), betrag: 150), id: einkauf.id);
    var liste = await repo.beobachteBuchungen().first;
    expect({for (final b in liste) b.beschreibung: b.betrag}, {'Tanken': 68.40, 'Wocheneinkauf': 150});

    await repo.loeschen(einkauf.id);
    liste = await repo.beobachteBuchungen().first;
    expect(liste.single.beschreibung, 'Tanken');
  });
}
