// Welche Abrechnungen zählen, ihre Summe je Jahr und der Vergleichswert aus der
// Abrechnung davor.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

typedef _Verweis = ({int id, int? berichtigtId});

List<_Verweis> _verweise(Map<int, int?> verweise) => [
      for (final MapEntry(key: id, value: ziel) in verweise.entries) (id: id, berichtigtId: ziel),
    ];

/// Eine Abrechnung über das ganze [jahr] mit Betrag laut Abrechnung.
Nebenkostenabrechnung _laut(int id, int jahr, double? laut, {int wohnung = 1, int? berichtigt}) =>
    abrechnung(
      id,
      Eckdaten(
        von: datum(jahr, 1, 1),
        bis: datum(jahr, 12, 31),
        ergebnisLautAbrechnung: laut,
      ),
      wohnung: wohnung,
      berichtigt: berichtigt,
    );

Nebenkosteneingabe _eingabe(
  int id,
  DateTime von,
  DateTime bis,
  List<Kostenposition> positionen, {
  int? wohnung = 1,
  int? berichtigt,
  String? art,
}) =>
    (
      id: id,
      wohnungId: wohnung,
      berichtigtId: berichtigt,
      eckdaten: Eckdaten(von: von, bis: bis, art: art),
      positionen: positionen,
      saetze: saetze2026,
    );

/// Eine Abrechnung über das ganze [jahr] mit einer Kostenart zu [kosten].
Nebenkosteneingabe _jahr(int id, int jahr, double kosten, {int? wohnung = 1, int? berichtigt}) =>
    _eingabe(
      id,
      datum(jahr, 1, 1),
      datum(jahr, 12, 31),
      [position(kosten)],
      wohnung: wohnung,
      berichtigt: berichtigt,
    );

Vorjahreswert? _vorjahr(List<Nebenkostenstand> alle, int id) =>
    (alle.singleWhere((s) => s.id == id) as Nebenkostenabrechnung)
        .ergebnis
        .positionen
        .first
        .vorjahr;

void main() {
  group('zählende Abrechnungen', () {
    test('Ketten, Ringe und Verweise ohne Wirkung', () {
      for (final (verweise, zaehlend) in <(Map<int, int?>, Set<int>)>[
        ({}, {}),
        ({1: null, 2: 1}, {2}),
        ({1: null, 2: 1, 3: 2}, {3}),
        ({1: null, 3: 2}, {1, 3}),
        ({1: 1, 2: 7}, {1, 2}),
        ({1: 2, 2: null}, {1}),
        ({1: 2, 2: 1}, {2}),
        ({1: 2, 2: 3, 3: 1}, {2}),
        ({1: null, 2: 3, 3: 1}, {2}),
        ({1: 2, 2: 1, 3: 1}, {2, 3}),
        ({1: null, 2: 1, 3: 1}, {2, 3}),
      ]) {
        final alle = _verweise(verweise);
        expect(zaehlendeAbrechnungen(alle), zaehlend, reason: '$verweise');
        expect(zaehlendeAbrechnungen(alle.reversed), zaehlend, reason: '$verweise');
        for (final id in verweise.keys) {
          expect(berichtigteKette(id, alle), isNot(contains(id)), reason: '$verweise');
        }
      }
    });

    test('die Kette nennt die unmittelbar berichtigte zuerst', () {
      final alle = _verweise({1: null, 2: 1, 3: 2});
      expect(berichtigteKette(3, alle), [2, 1]);
      expect(berichtigteKette(1, alle), isEmpty);
      expect(berichtigteKette(9, alle), isEmpty);
      final ring = _verweise({1: 2, 2: 3, 3: 1});
      expect(berichtigteKette(2, ring), [3, 1]);
      expect(berichtigteKette(1, ring), isEmpty);
    });
  });

  group('Summe eines Jahres', () {
    test('die Berichtigung ersetzt die ursprüngliche', () {
      final alle = [_laut(1, 2026, -300), _laut(2, 2026, -120, berichtigt: 1)];
      expect(nebenkostensumme(alle, 2026).betrag, -120);
      expect(nebenkostensumme([alle.first], 2026).betrag, -300);
    });

    test('eine bleibt unverändert, mehrere werden je auf den Cent gerundet', () {
      final eine = abrechnung(1, beispieleckdaten(), positionen: beispielpositionen);
      expect(nebenkostensumme([eine], 2025).betrag, eine.ergebnis.nachgerechnet);
      final alle = [eine, _laut(2, 2025, 84.2, wohnung: 2), _laut(3, 2026, 500)];
      final summe = nebenkostensumme(alle, 2025);
      expect(summe.betrag, -197.61);
      expect(summe.abrechnungen.map((a) => a.id), [1, 2]);
      expect(summe.vorauszahlungen, 1920);
      expect(summe.pruefungOffen, 2);
    });

    test('Vorauszahlungen mit Quote; ohne Ergebnis zählt keine mit', () {
      Eckdaten hausgeld({double? laut}) => Eckdaten(
            wohnform: Wohnform.eigentumswohnung,
            von: datum(2026, 1, 1),
            bis: datum(2026, 12, 31),
            vorauszahlungSumme: 3600,
            ergebnisLautAbrechnung: laut,
            quote: 0.5,
            beschlussAm: datum(2027, 5, 20),
          );
      final summe = nebenkostensumme([
        abrechnung(1, hausgeld(laut: -210)),
        abrechnung(
          2,
          hausgeld(),
          positionen: [position(100, schluessel: Umlageschluessel.miteigentumsanteile)],
        ),
      ], 2026);
      expect(summe.vorauszahlungen, 1800);
      expect(summe.betrag, -105);
      expect(summe.ohneErgebnis, 1);
      expect(summe.endgueltig, isFalse);
    });

    test('endgültig erst mit Ergebnis, Beschluss und ohne unlesbare', () {
      Nebenkostenabrechnung hausgeld(DateTime? beschluss) => abrechnung(
            2,
            Eckdaten(
              wohnform: Wohnform.eigentumswohnung,
              von: datum(2026, 1, 1),
              bis: datum(2026, 12, 31),
              ergebnisLautAbrechnung: 10,
              beschlussAm: beschluss,
            ),
          );
      final miete = _laut(1, 2026, -20);
      expect(nebenkostensumme([miete], 2026).endgueltig, isTrue);
      expect(nebenkostensumme([miete, hausgeld(datum(2027, 5, 20))], 2026).endgueltig, isTrue);
      final ohneBeschluss = nebenkostensumme([miete, hausgeld(null)], 2026);
      expect(ohneBeschluss.ohneBeschluss, 1);
      expect(ohneBeschluss.betrag, -10);
      expect(ohneBeschluss.endgueltig, isFalse);
      expect(nebenkostensumme([miete, _laut(2, 2026, null)], 2026).endgueltig, isFalse);
      expect(nebenkostensumme([miete], 2025).endgueltig, isFalse);
      final mitUnlesbarer = nebenkostensumme([miete, unlesbar(2)], 2026);
      expect(mitUnlesbarer.unlesbar, 1);
      expect(mitUnlesbarer.betrag, -20);
      expect(mitUnlesbarer.endgueltig, isFalse);
      // Durch eine lesbare Berichtigung ersetzt, stört die unlesbare nicht mehr;
      // umgekehrt ersetzt eine unlesbare Berichtigung die ursprüngliche.
      final ersetzt = nebenkostensumme([unlesbar(1), _laut(2, 2026, -5, berichtigt: 1)], 2026);
      expect((ersetzt.unlesbar, ersetzt.betrag, ersetzt.endgueltig), (0, -5, true));
      final verdeckt = nebenkostensumme([miete, unlesbar(2, berichtigt: 1)], 2026);
      expect((verdeckt.unlesbar, verdeckt.betrag), (1, null));
    });
  });

  group('laufende Anzeige', () {
    test('Planjahr, sonst jüngstes Jahr mit Ergebnis, sonst ohne Zeitraum', () {
      final alle = [_laut(1, 2024, 1), _laut(2, 2025, 2), _laut(3, 2026, null)];
      expect(laufendeSumme(alle, planjahr: 2024)!.betrag, 1);
      expect(laufendeSumme(alle, planjahr: 2026)!.jahr, 2025);
      final ohneEnde = abrechnung(4, const Eckdaten(ergebnisLautAbrechnung: 7));
      expect(laufendeSumme([...alle, ohneEnde], planjahr: 2026)!.betrag, 2);
      final nurOhneEnde = laufendeSumme([alle.last, ohneEnde], planjahr: 2026)!;
      expect((nurOhneEnde.jahr, nurOhneEnde.betrag), (null, 7));
    });

    test('ohne jedes Ergebnis das jüngste Jahr mit leerem Betrag', () {
      final summe = laufendeSumme([_laut(1, 2024, null), _laut(2, 2025, null)], planjahr: 2030)!;
      expect((summe.jahr, summe.betrag, summe.unlesbar), (2025, null, 0));
      expect(summe.abrechnungen, hasLength(1));
      expect(laufendeSumme([abrechnung(1, const Eckdaten())], planjahr: 2030)!.jahr, isNull);
      expect(laufendeSumme(const [], planjahr: 2026), isNull);
    });

    test('eine einzige Abrechnung 2025 gilt für jedes Planjahr', () {
      final eine = abrechnung(1, beispieleckdaten(), positionen: beispielpositionen);
      for (final planjahr in [2026, 2030, 2020]) {
        final summe = laufendeSumme([eine], planjahr: planjahr)!;
        expect(summe.jahr, 2025);
        expect('${summe.betrag}', '${eine.ergebnis.nachgerechnet}');
      }
    });

    test('nur eine unlesbare: Summe ohne Betrag', () {
      final summe = laufendeSumme([unlesbar(1)], planjahr: 2026)!;
      expect((summe.jahr, summe.betrag, summe.unlesbar), (2026, null, 1));
      expect(summe.abrechnungen, isEmpty);
      expect(summe.endgueltig, isFalse);
    });
  });

  group('Vergleichswert aus der Abrechnung davor', () {
    test('wird übernommen, eine eigene Eingabe geht vor, auch 0', () {
      final alle = berechneAbrechnungen([_jahr(2, 2026, 500), _jahr(1, 2025, 400)]);
      expect(alle.map((s) => s.id), [1, 2]);
      expect(_vorjahr(alle, 1), isNull);
      expect(_vorjahr(alle, 2), (betrag: 400.0, jahr: 2025, umgerechnetAufTage: null));
      final ergebnis = (alle.last as Nebenkostenabrechnung).ergebnis;
      expect(ergebnis.vorjahrGesamt, 400);
      expect(ergebnis.positionen.single.hinweise.single, isA<Gestiegen>());
      for (final eigene in [0.0, 450.0]) {
        final mit = berechneAbrechnungen([
          _jahr(1, 2025, 400),
          _eingabe(2, datum(2026, 1, 1), datum(2026, 12, 31), [
            Kostenposition(
              kostenart: 'Heizkosten',
              umlagefaehig: true,
              schluessel: Umlageschluessel.direkt,
              kostenHaus: 500,
              vorjahrAnteil: eigene,
            ),
          ]),
        ]);
        expect(_vorjahr(mit, 2), (betrag: eigene, jahr: null, umgerechnetAufTage: null));
      }
    });

    test('Name ohne Rand-Leerzeichen und Groß-/Kleinschreibung, aber eindeutig', () {
      Vorjahreswert? wert(List<String> davor, List<String> jetzt) => _vorjahr(
            berechneAbrechnungen([
              for (final (id, jahr, namen) in [(1, 2025, davor), (2, 2026, jetzt)])
                _eingabe(
                  id,
                  datum(jahr, 1, 1),
                  datum(jahr, 12, 31),
                  [for (final name in namen) position(400, kostenart: name)],
                ),
            ]),
            2,
          );
      expect(wert([' GRUNDSTEUER '], ['Grundsteuer'])?.betrag, 400);
      expect(wert(['Wasser'], ['Grundsteuer']), isNull);
      expect(wert(['Grundsteuer', 'grundsteuer'], ['Grundsteuer']), isNull);
      expect(wert(['Grundsteuer'], ['Grundsteuer', 'grundsteuer ']), isNull);
    });

    test('nur dieselbe Wohnung, dieselbe Art und ein früherer Zeitraum', () {
      final jetzt = _jahr(9, 2026, 500);
      Vorjahreswert? nach(Nebenkosteneingabe davor) =>
          _vorjahr(berechneAbrechnungen([davor, jetzt]), 9);
      expect(nach(_jahr(1, 2025, 400))?.betrag, 400);
      expect(nach(_jahr(1, 2025, 400, wohnung: 2)), isNull);
      expect(nach(_jahr(1, 2025, 400, wohnung: null)), isNull);
      expect(nach(_jahr(1, 2025, 0.004)), isNull);
      expect(
        nach(_eingabe(1, datum(2025, 1, 1), datum(2025, 12, 31), [position(400)],
            art: 'heizkosten')),
        isNull,
      );
      expect(nach(_eingabe(1, datum(2025, 7, 1), datum(2026, 1, 1), [position(400)])), isNull);
    });

    test('verschieden lange Zeiträume werden nach Tagen umgerechnet', () {
      final halb = berechneAbrechnungen([
        _eingabe(1, datum(2025, 7, 1), datum(2025, 12, 31), [position(400)]),
        _jahr(2, 2026, 500),
      ]);
      expect(_vorjahr(halb, 2)!.betrag, closeTo(793.48, 0.005));
      expect(_vorjahr(halb, 2)!.umgerechnetAufTage, 365);
      final schaltjahr = berechneAbrechnungen([_jahr(1, 2027, 400), _jahr(2, 2028, 500)]);
      expect(_vorjahr(schaltjahr, 2), (betrag: 400.0, jahr: 2027, umgerechnetAufTage: null));
    });

    test('ein Wechsel mitten im Februar rechnet volle Jahre nicht um', () {
      final alle = berechneAbrechnungen([
        _eingabe(1, datum(2027, 2, 15), datum(2028, 2, 14), [position(1000)]),
        _eingabe(2, datum(2028, 2, 15), datum(2029, 2, 14), [position(1000)]),
      ]);
      expect(_vorjahr(alle, 2), (betrag: 1000.0, jahr: 2028, umgerechnetAufTage: null));
    });

    test('was aus der Rücklage bezahlt ist, fehlt auch in der Summe des Vorjahrs', () {
      for (final (nutzung, summe) in [
        (Wohnform.eigentumswohnung, 2800.0),
        (Wohnform.miete, 3300.0),
        (Wohnform.eigenheim, 3300.0),
      ]) {
        final alle = berechneAbrechnungen([
          for (final jahr in [2025, 2026])
            (
              id: jahr,
              wohnungId: 1,
              berichtigtId: null,
              eckdaten: Eckdaten(
                wohnform: nutzung,
                von: datum(jahr, 1, 1),
                bis: datum(jahr, 12, 31),
              ),
              positionen: [
                position(2800, kostenart: 'Verwaltungskosten'),
                position(500, kostenart: 'Dachreparatur', ausRuecklage: true),
              ],
              saetze: saetze2026,
            ),
        ]);
        final e = (alle.last as Nebenkostenabrechnung).ergebnis;
        expect((e.kostenGesamt, e.vorjahrGesamt), (summe, summe));
        expect(e.veraenderungGesamt, 0);
        expect([for (final p in e.positionen) p.vorjahr?.betrag], [2800, 500]);
      }
    });

    test('die Berichtigung liefert den Wert, eine unlesbare sperrt ihn', () {
      final eingaben = [_jahr(1, 2025, 400), _jahr(3, 2026, 500)];
      final berichtigt = berechneAbrechnungen([...eingaben, _jahr(2, 2025, 380, berichtigt: 1)]);
      expect(_vorjahr(berichtigt, 3)!.betrag, 380);
      final gesperrt = berechneAbrechnungen(eingaben, unlesbar: [unlesbar(2, berichtigt: 1)]);
      expect(gesperrt.map((s) => s.id), [1, 2, 3]);
      expect(_vorjahr(gesperrt, 3), isNull);
    });
  });

  test('nicht rechenbare Beträge machen nur ihre eigene Abrechnung unlesbar', () {
    for (final unbrauchbar in [
      _jahr(1, 2025, double.infinity),
      _jahr(1, 2025, double.nan),
      _eingabe(1, datum(2025, 1, 1), datum(2025, 12, 31), [position(1e308), position(1e308)]),
    ]) {
      final alle = berechneAbrechnungen([unbrauchbar, _jahr(2, 2026, 500)]);
      final kaputt = alle.first;
      expect(kaputt, isA<UnlesbareNebenkosten>());
      expect((kaputt.id, kaputt.wohnungId), (1, 1));
      expect(
        '${(kaputt as UnlesbareNebenkosten).fehler}',
        'Ein Betrag der Abrechnung lässt sich nicht rechnen.',
      );
      expect(_vorjahr(alle, 2), isNull);
      final heil = (alle.last as Nebenkostenabrechnung).ergebnis;
      expect(heil.ergebnisHaushalt, -500);
      expect(nebenkostensumme(alle, 2026).betrag, -500);
    }
  });

  test('leer ist eine Abrechnung ohne Positionen und ohne Betrag', () {
    expect(abrechnung(1, const Eckdaten()).leer, isTrue);
    expect(abrechnung(1, const Eckdaten(ergebnisLautAbrechnung: 0)).leer, isFalse);
    expect(abrechnung(1, const Eckdaten(), positionen: [position(0)]).leer, isFalse);
  });
}
