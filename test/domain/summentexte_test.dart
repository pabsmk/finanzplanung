// Wie die Summe der Nebenkostenabrechnungen eines Jahres auf der Startseite und
// unter den Jahreswerten heißt.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:finanzplanung/domain/nebenkosten/summentexte.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

/// Eine gemietete Abrechnung mit dem Betrag [laut]; ohne ihn fehlt das Ergebnis.
Nebenkostenabrechnung _miete(int id, double? laut, {int? jahr = 2025, int? berichtigt}) =>
    abrechnung(
      id,
      Eckdaten(
        von: jahr == null ? null : datum(jahr, 1, 1),
        bis: jahr == null ? null : datum(jahr, 12, 31),
        ergebnisLautAbrechnung: laut,
      ),
      berichtigt: berichtigt,
    );

Nebenkostenabrechnung _hausgeld(int id, double laut, {bool beschlossen = true}) => abrechnung(
      id,
      Eckdaten(
        wohnform: Wohnform.eigentumswohnung,
        von: datum(2025, 1, 1),
        bis: datum(2025, 12, 31),
        beschlussAm: beschlossen ? datum(2026, 5, 20) : null,
        ergebnisLautAbrechnung: laut,
      ),
    );

/// Die Kosten eines eigenen Hauses; mit [monat] stehen Vorauszahlungen dagegen, mit
/// [laut] ein Ergebnis laut Abrechnung.
Nebenkostenabrechnung _haus(
  int id,
  double? kosten, {
  double monat = 0,
  double? summe,
  double? angerechnet,
  double? laut,
  double? quote,
}) =>
    abrechnung(
      id,
      Eckdaten(
        wohnform: Wohnform.eigenheim,
        von: datum(2025, 1, 1),
        bis: datum(2025, 12, 31),
        vorauszahlungMonat: monat,
        vorauszahlungSumme: summe,
        vorauszahlungAngerechnet: angerechnet,
        ergebnisLautAbrechnung: laut,
        quote: quote,
      ),
      positionen: [if (kosten != null) position(kosten, kostenart: 'Grundsteuer')],
    );

Nebenkostensumme _summe(List<Nebenkostenstand> alle) => laufendeSumme(alle, planjahr: 2025)!;

String? _status(List<Nebenkostenstand> alle) => summenstatus(_summe(alle));

void main() {
  group('Zeile der Startseite', () {
    test('eine Abrechnung', () {
      expect(_status([_miete(1, -180)]), 'Nachzahlung ${euro(180)}');
      expect(_status([_miete(1, 45)]), 'Guthaben ${euro(45)}');
      expect(summentitel(_summe([_miete(1, -180)])), 'Nebenkosten 2025: Ergebnis der Abrechnung');
      expect(
        summentitel(_summe([_miete(1, -180, jahr: null)])),
        'Nebenkosten: Ergebnis der Abrechnung',
      );
    });

    test('auf den Cent null ist ausgeglichen', () {
      expect(_status([_miete(1, 0)]), 'ausgeglichen');
      expect(_status([_miete(1, -0.004)]), 'ausgeglichen');
      expect(_status([_miete(1, -0.005)]), 'Nachzahlung ${euro(0.01)}');
    });

    test('gewarnt wird auf den Cent, wie der Text gerundet ist', () {
      for (final (betrag, warnt) in <(double?, bool)>[
        (45, false),
        (0, false),
        (-0.004, false),
        (-0.005, true),
        (-180, true),
        (null, false),
      ]) {
        expect(summeWarnt(_summe([_miete(1, betrag)])), warnt, reason: '$betrag');
        // Fehlt eine, warnt die Zeile immer.
        expect(summeWarnt(_summe([_miete(1, betrag), unlesbar(2)])), isTrue, reason: '$betrag');
      }
    });

    test('mehrere Abrechnungen', () {
      final zwei = [_miete(1, -100), _miete(2, -80)];
      expect(_status(zwei), 'Nachzahlung ${euro(180)} · 2 Abrechnungen');
      expect(summentitel(_summe(zwei)), 'Nebenkosten 2025: Ergebnis der Abrechnungen');
    });

    test('offene zählen beim Titel mit, nie beim Betrag', () {
      expect(
        _status([_miete(1, -100), _miete(2, -80), _miete(3, null)]),
        'Nachzahlung ${euro(180)} · 2 Abrechnungen · 1 noch offen',
      );
      final eine = [_miete(1, -180), _miete(2, null)];
      expect(_status(eine), 'Nachzahlung ${euro(180)} · 1 noch offen');
      expect(summentitel(_summe(eine)), 'Nebenkosten 2025: Ergebnis der Abrechnungen');
    });

    test('nicht lesbare stehen daneben oder allein', () {
      expect(_status([_miete(1, 45), unlesbar(2)]), 'Guthaben ${euro(45)} · 1 nicht lesbar');
      expect(_status([_miete(1, null), unlesbar(2)]), '1 nicht lesbar');
      expect(_status([_miete(1, null), _miete(2, null)]), isNull);
    });

    test('nur Hausgeld heißt Nachschuss und Überdeckung, gemischt Nachzahlung', () {
      expect(_status([_hausgeld(1, -100)]), 'Nachschuss ${euro(100)}');
      expect(_status([_hausgeld(1, 50)]), 'Überdeckung ${euro(50)}');
      expect(
        _status([_hausgeld(1, -100, beschlossen: false)]),
        'Nachschuss ${euro(100)} · vorläufig',
      );
      expect(
        _status([_hausgeld(1, 50, beschlossen: false)]),
        'Überdeckung ${euro(50)} · vorläufig',
      );
      expect(
        _status([_miete(1, -120), _hausgeld(2, -100, beschlossen: false)]),
        'Nachzahlung ${euro(220)} · 2 Abrechnungen · vorläufig',
      );
      // Eine offene Mietabrechnung hat kein Ergebnis und entscheidet nicht mit.
      expect(_status([_hausgeld(1, -100), _miete(2, null)]),
          'Nachschuss ${euro(100)} · 1 noch offen');
    });

    test('mehr als zwei Zusätze gibt es nie, die wichtigsten bleiben', () {
      expect(
        _status([
          _miete(1, -120),
          _hausgeld(2, -100, beschlossen: false),
          _miete(3, null),
          unlesbar(4),
        ]),
        'Nachzahlung ${euro(220)} · 1 noch offen · 1 nicht lesbar',
      );
      expect(
        _status([_miete(1, -120), _hausgeld(2, -100, beschlossen: false), unlesbar(4)]),
        'Nachzahlung ${euro(220)} · 1 nicht lesbar · vorläufig',
      );
    });

    test('von einer Berichtigung zählt nur die letzte Fassung', () {
      final kette = [_miete(1, -300), _miete(2, -120, berichtigt: 1)];
      expect(_status(kette), 'Nachzahlung ${euro(120)}');
      // Ist die Berichtigung offen, springt die ursprüngliche nicht ein.
      expect(_status([_miete(1, -300), _miete(2, null, berichtigt: 1)]), isNull);
    });
  });

  group('eigenes Haus ohne Vorauszahlung', () {
    void erwarte(List<Nebenkostenstand> alle, String? status, {required bool warnt}) {
      expect(_status(alle), status);
      expect(summeWarnt(_summe(alle)), warnt, reason: status);
    }

    test('heißt „Kosten“ und warnt nicht', () {
      final eine = [_haus(1, 3000)];
      erwarte(eine, 'Kosten ${euro(3000)}', warnt: false);
      expect(summenergebnis(_summe(eine)), 'Kosten ${euro(3000)}');
      expect(ergebnisDerAbrechnung(eine.single.ergebnis), 'Kosten ${euro(3000)}');
      // Der Betrag selbst bleibt, wie er ist.
      expect(_summe(eine).betrag, -3000);
    });

    test('die Summe rechnet mit dem Anteil, die Abrechnung nennt alles', () {
      final halb = _haus(1, 3000, quote: 0.5);
      erwarte([halb], 'Kosten ${euro(1500)}', warnt: false);
      expect(ergebnisDerAbrechnung(halb.ergebnis), 'Kosten ${euro(3000)}');
    });

    test('was angerechnet wurde, zählt beim eigenen Haus nicht', () {
      erwarte([_haus(1, 3000, angerechnet: 1000)], 'Kosten ${euro(3000)}', warnt: false);
    });

    test('mit einer Vorauszahlung entscheidet das Vorzeichen', () {
      erwarte([_haus(1, 3000, monat: 100)], 'Nachzahlung ${euro(1800)}', warnt: true);
      erwarte([_haus(1, 3000, summe: 500)], 'Nachzahlung ${euro(2500)}', warnt: true);
      // Eingetragene 0 € sind eine Angabe.
      erwarte([_haus(1, 3000, summe: 0)], 'Nachzahlung ${euro(3000)}', warnt: true);
      erwarte([_haus(1, 3000, monat: 300)], 'Guthaben ${euro(600)}', warnt: false);
    });

    test('ein Ergebnis laut Abrechnung heißt nach dem Vorzeichen', () {
      erwarte([_haus(1, 3000, laut: -200)], 'Nachzahlung ${euro(200)}', warnt: true);
      erwarte([_haus(1, 3000, laut: 45)], 'Guthaben ${euro(45)}', warnt: false);
    });

    test('auf den Cent null ist ausgeglichen', () {
      erwarte([_haus(1, 0.004)], 'ausgeglichen', warnt: false);
      expect(ergebnisDerAbrechnung(_haus(1, 0.004).ergebnis), 'ausgeglichen');
      erwarte([_haus(1, 0.01)], 'Kosten ${euro(0.01)}', warnt: false);
    });

    test('ein negativer Kostenbetrag bleibt ein Guthaben', () {
      erwarte([_haus(1, -50)], 'Guthaben ${euro(50)}', warnt: false);
    });

    test('mehrere: nur wenn jedes Ergebnis daher kommt', () {
      final haus = _haus(1, 3000);
      erwarte([haus, _haus(2, 500)], 'Kosten ${euro(3500)} · 2 Abrechnungen', warnt: false);
      for (final andere in [
        _haus(2, 500, summe: 0),
        _haus(2, 500, laut: -500),
        _miete(2, -500),
        _hausgeld(2, -500),
      ]) {
        erwarte([haus, andere], 'Nachzahlung ${euro(3500)} · 2 Abrechnungen', warnt: true);
      }
      erwarte([haus, _miete(2, 3200)], 'Guthaben ${euro(200)} · 2 Abrechnungen', warnt: false);
    });

    test('offene entscheiden nicht mit, eine nicht lesbare warnt weiter', () {
      final haus = _haus(1, 3000);
      erwarte([haus, _miete(2, null)], 'Kosten ${euro(3000)} · 1 noch offen', warnt: false);
      erwarte([haus, unlesbar(2)], 'Kosten ${euro(3000)} · 1 nicht lesbar', warnt: true);
      erwarte(
        [haus, _haus(2, 500), _haus(3, null), unlesbar(4)],
        'Kosten ${euro(3500)} · 1 noch offen · 1 nicht lesbar',
        warnt: true,
      );
      erwarte([_haus(1, null), _haus(2, null)], null, warnt: false);
      erwarte([_haus(1, null), unlesbar(2)], '1 nicht lesbar', warnt: true);
      expect(summenergebnis(_summe([_haus(1, null)])), isNull);
      expect(ergebnisDerAbrechnung(_haus(1, null).ergebnis), isNull);
    });

    test('unter den Jahreswerten bleibt es beim Vorzeichen', () {
      final eine = [_haus(1, 3000)];
      expect(jahreswertzeile(_summe(eine), alle: eine), (
        bezeichnung: 'Nebenkosten: Guthaben (+) / Nachzahlung (–)',
        wert: euroMitVorzeichen(-3000),
      ));
    });
  });

  group('Zeile unter den Jahreswerten', () {
    const kurz = 'Nebenkosten: Guthaben (+) / Nachzahlung (–)';

    ({String bezeichnung, String wert}) zeile(List<Nebenkostenstand> alle, {int planjahr = 2026}) {
      final z = jahreswertzeile(laufendeSumme(alle, planjahr: planjahr), alle: alle);
      return (bezeichnung: z.bezeichnung.replaceAll('\u00A0', ' '), wert: z.wert);
    }

    test('keine Abrechnung', () {
      expect(zeile([]), (bezeichnung: kurz, wert: 'keine Abrechnung erfasst'));
      expect(zeile([_miete(1, null)]), (bezeichnung: kurz, wert: 'keine Abrechnung erfasst'));
    });

    test('eine einzige, auch aus einem anderen Jahr', () {
      expect(zeile([_miete(1, -242.25)]), (bezeichnung: kurz, wert: euroMitVorzeichen(-242.25)));
      final ohneKosten = abrechnung(
        1,
        Eckdaten(von: datum(2025, 1, 1), bis: datum(2025, 12, 31)),
        positionen: [position(0)],
      );
      expect(
        zeile([ohneKosten]),
        (bezeichnung: kurz, wert: 'offen – Kosten der Abrechnung fehlen noch'),
      );
    });

    test('ein unvollständiger Schlüssel ist ein eigener Grund', () {
      final a = abrechnung(
        1,
        Eckdaten(von: datum(2025, 1, 1), bis: datum(2025, 12, 31)),
        positionen: [position(100, schluessel: Umlageschluessel.miteigentumsanteile)],
      );
      expect(
        zeile([a]),
        (bezeichnung: kurz, wert: 'offen – ein Schlüssel ist unvollständig'),
      );
    });

    test('mehrere im Bestand, im gezeigten Jahr nur eine: das Jahr ohne Anzahl', () {
      expect(zeile([_miete(1, 10, jahr: 2024), _miete(2, 20), _miete(3, -30, jahr: 2026)]), (
        bezeichnung: 'Nebenkosten 2026: Guthaben (+) / Nachzahlung (–)',
        wert: euroMitVorzeichen(-30),
      ));
    });

    test('mehrere im Jahr nennen ihre Anzahl', () {
      expect(zeile([_miete(1, -100, jahr: 2026), _miete(2, -120, jahr: 2026)]), (
        bezeichnung: 'Nebenkosten 2026 (2 Abrechnungen): Guthaben (+) / Nachzahlung (–)',
        wert: euroMitVorzeichen(-220),
      ));
      expect(
        zeile([
          _miete(1, -100, jahr: 2026),
          _miete(2, -120, jahr: 2026),
          _miete(3, null, jahr: 2026),
        ]),
        (
          bezeichnung: 'Nebenkosten 2026 (2 von 3 Abrechnungen): Guthaben (+) / Nachzahlung (–)',
          wert: euroMitVorzeichen(-220),
        ),
      );
      expect(zeile([_miete(1, -100, jahr: 2026), unlesbar(2)]), (
        bezeichnung: 'Nebenkosten 2026 (1 von 2 Abrechnungen): Guthaben (+) / Nachzahlung (–)',
        wert: euroMitVorzeichen(-100),
      ));
    });

    test('ohne Zeitraum', () {
      expect(zeile([_miete(1, -100, jahr: null), _miete(2, -20, jahr: null)]), (
        bezeichnung:
            'Nebenkosten ohne Zeitraum (2 Abrechnungen): Guthaben (+) / Nachzahlung (–)',
        wert: euroMitVorzeichen(-120),
      ));
      expect(
        zeile([_miete(1, -100, jahr: null), _miete(2, null)]).bezeichnung,
        'Nebenkosten ohne Zeitraum: Guthaben (+) / Nachzahlung (–)',
      );
    });

    test('ohne jedes Ergebnis steht der Grund da', () {
      expect(zeile([_miete(1, null, jahr: 2026), _miete(2, null, jahr: 2026)]), (
        bezeichnung: kurz,
        wert: 'offen – bei 2 Abrechnungen fehlt das Ergebnis',
      ));
      expect(
        zeile([_miete(1, null, jahr: 2024), _miete(2, null, jahr: 2026)]).wert,
        'offen – Kosten der Abrechnung fehlen noch',
      );
      expect(zeile([_miete(1, null), unlesbar(2)]).wert, 'offen – 1 Abrechnung nicht lesbar');
      expect(
        zeile([_miete(1, null), unlesbar(2), unlesbar(3)]).wert,
        'offen – 2 Abrechnungen nicht lesbar',
      );
    });

    test('die lange Bezeichnung bricht nicht mitten in einem Vorzeichen um', () {
      final alle = [_miete(1, 10), _miete(2, 20)];
      expect(
        jahreswertzeile(_summe(alle), alle: alle).bezeichnung,
        endsWith('Guthaben\u00A0(+)\u00A0/ Nachzahlung\u00A0(–)'),
      );
    });
  });
}
