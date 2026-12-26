// Welche Belege zu einer Zahlung schon da sein könnten.
import 'package:finanzplanung/data/nebenkosten_repository.dart' show belegherkunftNebenkosten;
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  Steuerbeleg beleg(
    int? id,
    DateTime datum, {
    double betrag = 480,
    String beschreibung = 'Maler',
    int? steuerjahr,
    double erstattung = 0,
    String? herkunft,
  }) =>
      Steuerbeleg(
        id: id,
        datum: datum,
        beschreibung: beschreibung,
        kategorie: 'Handwerkerleistungen (Arbeitskosten)',
        person: Belegperson.gemeinsam,
        betrag: betrag,
        erstattung: erstattung,
        automatisch: id == null,
        gewaehltesSteuerjahr: steuerjahr,
        herkunft: herkunft,
      );

  List<Steuerbeleg> aehnlich(
    List<Steuerbeleg> belege, {
    DateTime? datum,
    Set<int> cent = const {48000},
    Set<int> mitQuelle = const {},
  }) =>
      aehnlicheBelege(
        belege,
        datum: datum ?? tag(2027, 3, 12),
        centbetraege: cent,
        hatQuelle: (b) => mitQuelle.contains(b.id),
      );

  List<int?> nummern(List<Steuerbeleg> belege) => [for (final b in belege) b.id];

  test('ein Beleg ohne Verweis nennt weder Buchung noch Zahlung', () {
    final b = beleg(1, tag(2027, 3, 12));
    expect((b.buchungId, b.zahlungId), (null, null));
  });

  test('31 Kalendertage zählen noch, 32 nicht – davor wie danach', () {
    expect(aehnlicheBelegeTage, 31);
    expect(nummern(aehnlich([beleg(1, tag(2027, 4, 12))])), [1]);
    expect(aehnlich([beleg(1, tag(2027, 4, 13))]), isEmpty);
    expect(nummern(aehnlich([beleg(1, tag(2027, 2, 9))])), [1]);
    expect(aehnlich([beleg(1, tag(2027, 2, 8))]), isEmpty);
  });

  test('Uhrzeit und Sommerzeit verschieben den Abstand nicht', () {
    // Gezählt werden Kalendertage, auch wenn ein Datum in Ortszeit dasteht.
    expect(
      nummern(aehnlich([beleg(1, DateTime(2027, 4, 12, 23, 59))],
          datum: DateTime(2027, 3, 12))),
      [1],
    );
    expect(
      aehnlich([beleg(1, DateTime(2027, 4, 13))], datum: DateTime(2027, 3, 12, 23, 59)),
      isEmpty,
    );
  });

  test('der Betrag muss auf den Cent gleich sein', () {
    expect(aehnlich([beleg(1, tag(2027, 3, 14), betrag: 480.01)]), isEmpty);
    expect(aehnlich([beleg(1, tag(2027, 3, 14), betrag: 479.99)]), isEmpty);
    // Rundungsreste einer Kommazahl sind kein anderer Betrag.
    expect(nummern(aehnlich([beleg(1, tag(2027, 3, 14), betrag: 0.1 + 0.2)], cent: {30})), [1]);
    // Es zählt der Betrag des Belegs, nicht, was nach der Erstattung bleibt.
    expect(nummern(aehnlich([beleg(1, tag(2027, 3, 14), erstattung: 80)])), [1]);
  });

  test('mehrere Beträge: der der Zahlung und der im Feld', () {
    final belege = [
      beleg(1, tag(2027, 3, 14)),
      beleg(2, tag(2027, 3, 15), betrag: 300),
      beleg(3, tag(2027, 3, 16), betrag: 301),
    ];
    expect(nummern(aehnlich(belege, cent: {48000, 30000})), [1, 2]);
    expect(aehnlich(belege, cent: const {}), isEmpty);
  });

  test('ein beschädigter Betrag ist keinem gleich und stört nicht', () {
    expect(
      nummern(aehnlich([
        beleg(1, tag(2027, 3, 12), betrag: double.infinity),
        beleg(2, tag(2027, 3, 12), betrag: double.nan),
        beleg(3, tag(2027, 3, 12)),
      ])),
      [3],
    );
  });

  test('auch über den Jahreswechsel, gemessen am Datum und nicht am Steuerjahr', () {
    final zahlung = tag(2027, 1, 4);
    expect(nummern(aehnlich([beleg(1, tag(2026, 12, 28))], datum: zahlung)), [1]);
    expect(nummern(aehnlich([beleg(1, tag(2026, 12, 4))], datum: zahlung)), [1]);
    expect(aehnlich([beleg(1, tag(2026, 12, 3))], datum: zahlung), isEmpty);
    // Ein automatischer Beleg mit Zugang am 20.12.2026, 15 Tage davor.
    expect(aehnlich([beleg(null, tag(2026, 12, 20))], datum: zahlung), hasLength(1));
    // Dasselbe Steuerjahr macht einen fernen Beleg nicht ähnlich.
    expect(aehnlich([beleg(1, tag(2026, 6, 1), steuerjahr: 2027)], datum: zahlung), isEmpty);
  });

  test('der nächstgelegene zuerst, bei Gleichstand die kleinste Nummer', () {
    final belege = [
      beleg(9, tag(2027, 3, 17)),
      beleg(4, tag(2027, 3, 14)),
      beleg(3, tag(2027, 3, 10)),
      beleg(8, tag(2027, 3, 11)),
      beleg(1, tag(2027, 4, 12)),
    ];
    expect(nummern(aehnlich(belege)), [8, 3, 4, 9, 1]);
    expect(nummern(aehnlich(belege.reversed.toList())), [8, 3, 4, 9, 1]);
  });

  test('automatische ohne Nummer stehen nur bei Gleichstand hinten', () {
    final belege = [
      beleg(null, tag(2027, 3, 14), beschreibung: 'erster'),
      beleg(null, tag(2027, 3, 10), beschreibung: 'zweiter'),
      beleg(7, tag(2027, 3, 14)),
      beleg(null, tag(2027, 3, 13), beschreibung: 'näher'),
    ];
    expect([for (final b in aehnlich(belege)) (b.id, b.beschreibung)], [
      (null, 'näher'),
      (7, 'Maler'),
      (null, 'erster'),
      (null, 'zweiter'),
    ]);
  });

  test('festgehaltene Belege der Nebenkostenabrechnung zählen mit', () {
    final belege = [
      beleg(1, tag(2027, 3, 14)),
      beleg(2, tag(2027, 3, 13), herkunft: belegherkunftNebenkosten),
    ];
    expect(nummern(aehnlich(belege)), [2, 1]);
  });

  test('ein Beleg mit Quelle gehört schon zu einer anderen Zahlung', () {
    final belege = [beleg(1, tag(2027, 3, 12)), beleg(2, tag(2027, 3, 20))];
    expect(nummern(aehnlich(belege, mitQuelle: {1})), [2]);
    expect(aehnlich(belege, mitQuelle: {1, 2}), isEmpty);
  });
}
