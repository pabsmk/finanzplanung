import 'package:drift/native.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatenbank db;
  late PostenRepository repo;

  setUp(() {
    db = AppDatenbank(NativeDatabase.memory());
    repo = PostenRepository(db);
  });
  tearDown(() => db.close());

  test('Einnahmen und Ausgaben liegen getrennt und kommen nach Bezeichnung sortiert', () async {
    for (final name in ['Zinsen', 'gehalt', 'Kindergeld']) {
      await repo.speichern(Posten(
        art: Postenart.einnahme,
        bezeichnung: name,
        kategorie: 'Gehalt',
        betrag: 100,
        intervall: 'monatlich',
      ));
    }
    await repo.speichern(const Posten(
      art: Postenart.ausgabe,
      bezeichnung: 'Miete',
      kategorie: 'Wohnen',
      kostenart: 'Fix',
      betrag: 1150,
      intervall: 'monatlich',
    ));

    final einnahmen = await repo.beobachte(Postenart.einnahme).first;
    expect(einnahmen.map((p) => p.bezeichnung), ['gehalt', 'Kindergeld', 'Zinsen']);
    expect(einnahmen.every((p) => p.kostenart == null), isTrue);

    final ausgaben = await repo.beobachte(Postenart.ausgabe).first;
    expect(ausgaben.single.bezeichnung, 'Miete');
    expect(ausgaben.single.kostenart, 'Fix');
  });

  test('Ändern überschreibt alle Felder – auch ein entferntes Enddatum', () async {
    await repo.speichern(Posten(
      art: Postenart.einnahme,
      bezeichnung: 'Nebenjob',
      kategorie: 'Nebeneinkommen',
      betrag: 450,
      intervall: 'monatlich',
      ende: DateTime.utc(2026, 6, 30),
      notiz: 'befristet',
    ));
    final alt = (await repo.beobachte(Postenart.einnahme).first).single;
    expect(alt.ende, DateTime.utc(2026, 6, 30));

    await repo.speichern(Posten(
      id: alt.id,
      art: Postenart.einnahme,
      bezeichnung: 'Nebenjob',
      kategorie: 'Nebeneinkommen',
      betrag: 520,
      intervall: 'monatlich',
      beginn: DateTime.utc(2026, 1, 1),
    ));

    final neu = (await repo.beobachte(Postenart.einnahme).first).single;
    expect(neu.id, alt.id);
    expect(neu.betrag, 520);
    expect(neu.beginn, DateTime.utc(2026, 1, 1));
    expect(neu.ende, isNull);
    expect(neu.notiz, '');
  });

  test('Löschen entfernt nur den einen Posten', () async {
    for (final name in ['Miete', 'Tanken']) {
      await repo.speichern(Posten(
        art: Postenart.ausgabe,
        bezeichnung: name,
        kategorie: 'Wohnen',
        kostenart: 'Variabel',
        betrag: 100,
        intervall: 'monatlich',
      ));
    }
    final miete = (await repo.beobachte(Postenart.ausgabe).first).first;

    await repo.loeschen(miete);

    expect((await repo.beobachte(Postenart.ausgabe).first).map((p) => p.bezeichnung), ['Tanken']);
  });

  test('ein neuer Betrag ab einem Monat teilt den Posten in zwei Einträge', () async {
    await repo.speichern(Posten(
      art: Postenart.einnahme,
      bezeichnung: 'Altersrente',
      kategorie: 'Rente',
      betrag: 1086.86,
      intervall: 'monatlich',
      beginn: DateTime.utc(2025, 6, 1),
      notiz: 'netto',
    ));
    await repo.speichern(const Posten(
      art: Postenart.einnahme,
      bezeichnung: 'Gehalt',
      kategorie: 'Gehalt',
      betrag: 3250,
      intervall: 'monatlich',
    ));
    final rente = (await repo.beobachte(Postenart.einnahme).first).first;

    // Ein Tag mitten im Monat zählt wie der Monatserste.
    await repo.betragAendern(rente, betrag: 1127.51, ab: DateTime.utc(2026, 7, 15));

    final alle = await repo.beobachte(Postenart.einnahme).first;
    expect(alle.map((p) => p.bezeichnung), ['Altersrente', 'Altersrente', 'Gehalt']);
    final alt = alle.firstWhere((p) => p.id == rente.id);
    final neu = alle.firstWhere((p) => p.bezeichnung == 'Altersrente' && p.id != rente.id);
    expect((alt.betrag, alt.beginn, alt.ende), (
      1086.86,
      DateTime.utc(2025, 6, 1),
      DateTime.utc(2026, 6, 30),
    ));
    expect((neu.betrag, neu.beginn, neu.ende), (1127.51, DateTime.utc(2026, 7, 1), null));
    expect((neu.kategorie, neu.intervall, neu.notiz), ('Rente', 'monatlich', 'netto'));
    // Der andere Posten bleibt unberührt.
    expect(alle.last.ende, isNull);
  });

  test('der neue Eintrag übernimmt Kostenart und ein späteres Ende', () async {
    await repo.speichern(Posten(
      art: Postenart.ausgabe,
      bezeichnung: 'Kita-Beitrag',
      kategorie: 'Kinder',
      kostenart: 'Variabel',
      betrag: 220,
      intervall: 'monatlich',
      ende: DateTime.utc(2027, 7, 31),
    ));
    final kita = (await repo.beobachte(Postenart.ausgabe).first).single;

    await repo.betragAendern(kita, betrag: 240, ab: DateTime.utc(2027, 1, 1));

    final alle = await repo.beobachte(Postenart.ausgabe).first;
    final neu = alle.firstWhere((p) => p.id != kita.id);
    expect(alle.firstWhere((p) => p.id == kita.id).ende, DateTime.utc(2026, 12, 31));
    expect((neu.betrag, neu.kostenart, neu.beginn, neu.ende), (
      240,
      'Variabel',
      DateTime.utc(2027, 1, 1),
      DateTime.utc(2027, 7, 31),
    ));
    expect(await db.select(db.einnahmen).get(), isEmpty);
  });
}
