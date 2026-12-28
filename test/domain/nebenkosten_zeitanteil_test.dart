// Ein- oder Auszug im Zeitraum: Tage, Monate und was davon geteilt wird.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostentexte.dart';
import 'package:finanzplanung/domain/nebenkosten/zeitanteil.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

void main() {
  test('Monate zwischen zwei Tagen', () {
    for (final (von, bis, monate) in [
      (datum(2026, 1, 1), datum(2026, 12, 31), 12.0),
      (datum(2025, 7, 1), datum(2026, 6, 30), 12.0),
      (datum(2028, 2, 1), datum(2028, 2, 29), 1.0),
      (datum(2026, 2, 1), datum(2026, 2, 14), 0.5),
      (datum(2026, 9, 15), datum(2026, 12, 31), 3 + 16 / 30),
      (datum(2026, 1, 1), datum(2026, 9, 15), 8.5),
      (datum(2026, 9, 15), datum(2026, 10, 14), 16 / 30 + 14 / 31),
      (datum(2026, 12, 31), datum(2026, 1, 1), 0.0),
    ]) {
      expect(monateImZeitraum(von, bis), closeTo(monate, 1e-12));
    }
    expect(monateImZeitraum(datum(2026, 1, 1), datum(2026, 12, 31)), 12.0);
  });

  test('nach Tagen und nach Monaten', () {
    for (final (von, bis, nutzungVon, nutzungBis, tage, nachTagen, monate, nachMonaten)
        in <(DateTime, DateTime, DateTime?, DateTime?, int, double, double, double)>[
      (datum(2026, 1, 1), datum(2026, 12, 31), null, datum(2026, 9, 30), 273, 373.97, 9, 375),
      (datum(2025, 7, 1), datum(2026, 6, 30), null, datum(2025, 9, 30), 92, 126.03, 3, 125),
      // Vom 15. bis zum 30. September sind es 16 Tage.
      (datum(2026, 1, 1), datum(2026, 12, 31), datum(2026, 9, 15), null, 108, 147.95, //
          3 + 16 / 30, 147.22),
      (datum(2026, 1, 1), datum(2026, 12, 31), null, datum(2026, 9, 15), 258, 353.42, 8.5, 354.17),
    ]) {
      for (final inMonaten in [false, true]) {
        final anteil = nutzungsanteil(
          von: von,
          bis: bis,
          nutzungVon: nutzungVon,
          nutzungBis: nutzungBis,
          inMonaten: inMonaten,
        )!;
        expect(anteil.inMonaten, inMonaten);
        expect(anteil.teil, closeTo(inMonaten ? monate : tage, 1e-12));
        expect(anteil.ganz, inMonaten ? 12 : 365);
        final e = rechne(
          Eckdaten(
            wohnform: Wohnform.eigenheim,
            von: von,
            bis: bis,
            nutzungVon: nutzungVon,
            nutzungBis: nutzungBis,
            nachMonaten: inMonaten,
          ),
          [position(500)],
        );
        expect(e.kostenGesamt, closeTo(inMonaten ? nachMonaten : nachTagen, 0.005));
      }
    }
  });

  test('ohne Ein- oder Auszug zählt der ganze Zeitraum', () {
    final ohne = rechne(beispieleckdaten(), beispielpositionen);
    final gleich = rechne(
      beispieleckdaten(nutzungVon: datum(2025, 1, 1), nutzungBis: datum(2025, 12, 31)),
      beispielpositionen,
    );
    final weiter = rechne(
      beispieleckdaten(nutzungVon: datum(2020, 3, 1), nutzungBis: datum(2030, 1, 1)),
      beispielpositionen,
    );
    for (final e in [ohne, gleich, weiter]) {
      expect(e.eckdaten.nutzungszeitraum, isNull);
      expect(e.monate, 12.0);
      expect([for (final p in e.positionen) p.zeitanteil], everyElement(isNull));
      expect(
        [for (final p in e.positionen) '${p.meinAnteil}'],
        [for (final p in ohne.positionen) '${p.meinAnteil}'],
      );
      expect('${e.nachgerechnet}', '${ohne.nachgerechnet}');
    }
  });

  test('Beispielhaushalt mit Auszug am 30.09.2026', () {
    Nebenkostenergebnis mit({required bool nachMonaten, double? summe}) => rechne(
          beispieleckdaten(
            von: datum(2026, 1, 1),
            bis: datum(2026, 12, 31),
            nutzungBis: datum(2026, 9, 30),
            nachMonaten: nachMonaten,
            summe: summe,
          ),
          beispielpositionen,
        );
    final tage = mit(nachMonaten: false);
    expect(tage.abrechenbar, closeTo(1876.53, 0.005));
    expect(tage.vorauszahlungen, 1440);
    expect(tage.nachgerechnet, closeTo(-436.53, 0.005));
    expect(tage.monate, 9);
    final monate = mit(nachMonaten: true);
    expect(monate.abrechenbar, closeTo(1879.18, 0.005));
    expect(monate.nachgerechnet, closeTo(-439.18, 0.005));
    for (final e in [tage, monate]) {
      expect(e.positionen.last.meinAnteil, 911.27);
      expect(e.positionen.last.zeitanteil, isNull);
      expect(e.positionen.first.zeitanteil, isNotNull);
    }
    // Eine vereinbarte Summe wird nie geteilt.
    expect(mit(nachMonaten: false, summe: 1920).vereinbart, 1920);
  });

  test('ein angefangener Monat zählt auch bei der Vorauszahlung', () {
    final e = rechne(
      beispieleckdaten(
        von: datum(2026, 1, 1),
        bis: datum(2026, 12, 31),
        nutzungBis: datum(2026, 9, 15),
      ),
      const [],
    );
    expect(e.vereinbart, 1360);
  });

  test('Monate der Vorauszahlung: ohne Ein- oder Auszug die vollen, sonst die der Nutzung', () {
    final maerz = datum(2026, 3, 15);
    final jahresende = datum(2026, 12, 31);
    for (final (von, bis, nutzungVon, nutzungBis, monate)
        in <(DateTime?, DateTime?, DateTime?, DateTime?, double)>[
      // Ohne gültigen Zeitraum zählt auch eine eingetragene Nutzung nicht.
      (null, null, null, null, 0),
      (null, jahresende, null, datum(2026, 9, 30), 0),
      (maerz, null, datum(2026, 6, 1), null, 0),
      (jahresende, maerz, null, null, 0),
      (jahresende, maerz, datum(2026, 6, 1), datum(2026, 9, 30), 0),
      // Ohne Ein- oder Auszug zählt ein angefangener Monat nicht.
      (datum(2026, 1, 1), jahresende, null, null, 12),
      (datum(2028, 1, 1), datum(2028, 12, 31), null, null, 12),
      (maerz, jahresende, null, null, 9),
      (maerz, datum(2026, 4, 13), null, null, 0),
      (maerz, datum(2026, 4, 14), null, null, 1),
      (datum(2027, 2, 15), datum(2028, 2, 14), null, null, 12),
      (datum(2028, 2, 15), datum(2029, 2, 14), null, null, 12),
      (datum(2028, 2, 1), datum(2028, 2, 28), null, null, 0),
      (datum(2028, 2, 1), datum(2028, 2, 29), null, null, 1),
      // Mit Ein- oder Auszug zählt er nach Tagen.
      (maerz, jahresende, datum(2026, 4, 15), datum(2026, 9, 25), 16 / 30 + 4 + 25 / 30),
      (maerz, jahresende, datum(2026, 6, 1), null, 7),
      (maerz, jahresende, null, datum(2026, 9, 30), 17 / 31 + 6),
      (datum(2028, 1, 1), datum(2028, 12, 31), null, datum(2028, 2, 14), 1 + 14 / 29),
      // Was nichts aufteilt, lässt die vollen Monate stehen.
      (maerz, jahresende, maerz, jahresende, 9),
      (maerz, jahresende, datum(2026, 1, 1), null, 9),
      (maerz, jahresende, null, datum(2027, 1, 31), 9),
      (maerz, jahresende, datum(2027, 1, 1), null, 9),
      (maerz, jahresende, null, datum(2026, 2, 28), 9),
      (maerz, jahresende, datum(2026, 9, 1), datum(2026, 5, 1), 9),
    ]) {
      final fall = '$von – $bis, genutzt $nutzungVon – $nutzungBis';
      expect(
        vorauszahlungsmonate(
          von: von,
          bis: bis,
          nutzungVon: nutzungVon,
          nutzungBis: nutzungBis,
        ),
        closeTo(monate, 1e-12),
        reason: fall,
      );
      // Die Art, die Kosten zu teilen, ändert die Monate nicht.
      for (final nachMonaten in [false, true]) {
        final e = rechne(
          Eckdaten(
            wohnform: Wohnform.miete,
            von: von,
            bis: bis,
            nutzungVon: nutzungVon,
            nutzungBis: nutzungBis,
            nachMonaten: nachMonaten,
            vorauszahlungMonat: 160,
          ),
          const [],
        );
        expect(e.monate, closeTo(monate, 1e-12), reason: fall);
        expect(e.vereinbart, closeTo(160 * monate, 1e-9), reason: fall);
      }
    }
  });

  group('je Position', () {
    double anteil(Wohnform wohnform, Umlageschluessel schluessel, [Zeitanteil? wahl]) => rechne(
          Eckdaten(
            wohnform: wohnform,
            von: datum(2026, 1, 1),
            bis: datum(2026, 12, 31),
            nutzungBis: datum(2026, 9, 30),
            wohnflaeche: 50,
            wohnflaecheHaus: 50,
            einheiten: 1,
            meaEigen: 1,
            meaGesamt: 1,
          ),
          [
            Kostenposition(
              kostenart: 'Kosten',
              umlagefaehig: true,
              schluessel: schluessel,
              kostenHaus: 500,
              eigenerWert: 1,
              gesamtwert: 1,
              zeitanteil: wahl,
            ),
          ],
        ).kostenGesamt;
    final geteilt = closeTo(373.97, 0.005);

    test('ohne eigene Wahl zählen Verbrauch und eigener Schlüssel voll', () {
      for (final wohnform in [Wohnform.miete, Wohnform.eigentumswohnung]) {
        for (final s in Umlageschluessel.values) {
          final voll = s == Umlageschluessel.direkt || s == Umlageschluessel.eigener;
          expect(anteil(wohnform, s), voll ? 500 : geteilt, reason: '$wohnform, $s');
        }
      }
    });

    test('die eigene Wahl geht vor', () {
      for (final wohnform in Wohnform.values) {
        for (final s in Umlageschluessel.values) {
          expect(anteil(wohnform, s, Zeitanteil.anteilig), geteilt);
          expect(anteil(wohnform, s, Zeitanteil.voll), 500);
        }
      }
    });

    test('im eigenen Haus wird alles geteilt, gleich welcher Schlüssel', () {
      for (final s in Umlageschluessel.values) {
        expect(anteil(Wohnform.eigenheim, s), geteilt);
      }
    });
  });

  test('Nutzung außerhalb oder vertauscht: ganzer Zeitraum', () {
    final von = datum(2026, 1, 1);
    final bis = datum(2026, 12, 31);
    for (final (nutzungVon, nutzungBis, ausserhalb, vertauscht)
        in <(DateTime?, DateTime?, bool, bool)>[
      (datum(2027, 1, 1), null, true, false),
      (null, datum(2025, 12, 31), true, false),
      (datum(2026, 9, 15), datum(2026, 6, 30), true, true),
      (datum(2026, 9, 15), datum(2026, 12, 31), false, false),
      (datum(2026, 12, 31), null, false, false),
      (null, null, false, false),
    ]) {
      expect(
        nutzungAusserhalb(von: von, bis: bis, nutzungVon: nutzungVon, nutzungBis: nutzungBis),
        ausserhalb,
      );
      expect(nutzungVertauscht(nutzungVon: nutzungVon, nutzungBis: nutzungBis), vertauscht);
      final e = beispieleckdaten(
        von: von,
        bis: bis,
        nutzungVon: nutzungVon,
        nutzungBis: nutzungBis,
      );
      if (ausserhalb) {
        expect(e.nutzungszeitraum, isNull);
        expect(rechne(e, beispielpositionen).vereinbart, 1920);
      }
    }
    expect(textNutzungVertauscht, startsWith('Das Ende der Nutzung liegt vor dem Beginn.'));
    expect(textNutzungAusserhalb, startsWith('Die Zeit der Nutzung liegt nicht im Zeitraum.'));
    // Ohne vollständigen Zeitraum gibt es nichts zu vergleichen.
    expect(
      nutzungAusserhalb(von: von, bis: null, nutzungVon: datum(2030, 1, 1), nutzungBis: null),
      isFalse,
    );
    expect(
      nutzungszeit(von: von, bis: null, nutzungVon: datum(2026, 5, 1), nutzungBis: null),
      isNull,
    );
  });

  test('ein Tag der Wohnung zählt im Zeitraum und an dessen Rand', () {
    final von = datum(2025, 1, 1);
    final bis = datum(2025, 12, 31);
    for (final (tag, drin) in [
      (datum(2024, 12, 31), false),
      (datum(2025, 1, 1), true),
      (datum(2025, 9, 15), true),
      (datum(2025, 12, 31), true),
      (datum(2026, 1, 1), false),
    ]) {
      expect(tagImZeitraum(tag, von: von, bis: bis), drin ? tag : null, reason: '$tag');
    }
    final tag = datum(2025, 9, 15);
    expect(tagImZeitraum(null, von: von, bis: bis), isNull);
    expect(tagImZeitraum(tag, von: null, bis: bis), isNull);
    expect(tagImZeitraum(tag, von: von, bis: null), isNull);
    // Ein vertauschter Zeitraum enthält keinen Tag.
    expect(tagImZeitraum(tag, von: bis, bis: von), isNull);
    expect(tagImZeitraum(tag, von: tag, bis: tag), tag);
  });

  test('gleich lang sind Zeiträume mit gleich vielen Monaten', () {
    expect(gleichLang(kalenderjahr(2027), kalenderjahr(2028)), isTrue);
    expect(
      gleichLang(kalenderjahr(2026), (von: datum(2025, 7, 1), bis: datum(2025, 12, 31))),
      isFalse,
    );
    // Volle Jahre, die mitten im Februar wechseln, rund um ein Schaltjahr.
    final jahr = (von: datum(2027, 2, 15), bis: datum(2028, 2, 14));
    expect(gleichLang(jahr, (von: datum(2028, 2, 15), bis: datum(2029, 2, 14))), isTrue);
    expect(gleichLang(jahr, (von: datum(2028, 2, 15), bis: datum(2029, 2, 13))), isFalse);
    expect(gleichLang(jahr, (von: datum(2028, 2, 15), bis: datum(2029, 2, 15))), isFalse);
  });
}
