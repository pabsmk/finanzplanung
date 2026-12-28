// Was eine Abrechnung ergibt: Anteil je Schlüssel, die beiden Vorauszahlungen,
// Hausgeld, Betrag laut Abrechnung und der eigene Anteil am Eigentum.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/excel/runden.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

const _mea = Umlageschluessel.miteigentumsanteile;

/// Eine Hausgeldabrechnung 2026 mit beschlossenen Vorschüssen.
Eckdaten _hausgeld({
  double vorschuesse = 3600,
  double? ruecklage = 600,
  double? laut,
  double? quote,
  double? meaEigen,
  double? meaGesamt,
}) =>
    Eckdaten(
      wohnform: Wohnform.eigentumswohnung,
      von: datum(2026, 1, 1),
      bis: datum(2026, 12, 31),
      vorauszahlungSumme: vorschuesse,
      vorauszahlungRuecklage: ruecklage,
      ergebnisLautAbrechnung: laut,
      quote: quote,
      meaEigen: meaEigen,
      meaGesamt: meaGesamt,
    );

void main() {
  group('ohne neue Angaben rechnet der Beispielhaushalt wie bisher', () {
    final e = rechne(beispieleckdaten(), beispielpositionen);

    test('Kosten, Vorauszahlungen und Ergebnis', () {
      expect(e.kostenGesamt, closeTo(2464.31375, 1e-9));
      expect(e.herausgerechnet, 262.5);
      expect(e.abrechenbar, closeTo(2201.81375, 1e-9));
      expect(e.vorauszahlungen, 1920);
      expect(e.vereinbart, 1920);
      expect(e.angerechnet, 1920);
      expect(e.rueckstand, 0);
      expect(e.ausRuecklage, 0);
      expect(e.nachgerechnet, closeTo(-281.81375, 1e-9));
      expect(e.ohneHerausrechnen, closeTo(-544.31375, 1e-9));
      expect(e.monate, 12.0);
    });

    test('es zählt genau der nachgerechnete Betrag', () {
      expect('${e.ergebnisAbrechnung}', '${e.nachgerechnet}');
      expect('${e.ergebnisHaushalt}', '${e.nachgerechnet}');
      expect(e.unterschied, isNull);
    });

    test('§ 35a und rechnerische Vorauszahlung', () {
      expect(e.betrag35a(Paragraf35a.haushaltsnah), 314);
      expect(e.betrag35a(Paragraf35a.handwerker), 64.04);
      expect(e.steuerermaessigung, 75.61);
      expect(
        rechne(beispieleckdaten(), beispielpositionen, saetze: saetze2027)
            .steuerermaessigung,
        72.41,
      );
      expect(e.rechnerischeVorauszahlung, 185);
      expect(e.anpassung, 25);
    });

    test('dieselben Kosten als eigenes Haus und ohne Eckdaten', () {
      final haus = rechne(beispieleckdaten(wohnform: Wohnform.eigenheim), beispielpositionen);
      expect(haus.kostenGesamt, closeTo(14223.62, 1e-9));
      expect(haus.nachgerechnet, closeTo(-12303.62, 1e-9));
      expect(haus.steuerermaessigung, 614.47);
      expect(haus.ohneHerausrechnen, isNull);
      final ohne = rechne(const Eckdaten(), beispielpositionen);
      expect(ohne.kostenGesamt, closeTo(8463.62, 1e-9));
      expect(ohne.nachgerechnet, closeTo(-6363.62, 1e-9));
      expect(ohne.steuerermaessigung, 102.47);
      expect(ohne.rechnerischeVorauszahlung, 0);
    });
  });

  group('Schlüssel', () {
    double anteil(Kostenposition p, Eckdaten e) => rechne(e, [p]).positionen.single.meinAnteil;

    test('jeder Schlüssel mit seinem Anteil', () {
      final e = Eckdaten(
        wohnflaeche: 78.5,
        wohnflaecheHaus: 640,
        personen: 2,
        personenHaus: 19,
        einheiten: 8,
        meaEigen: 85,
        meaGesamt: 1000,
        von: datum(2026, 1, 1),
        bis: datum(2026, 12, 31),
      );
      for (final (schluessel, kosten, erwartet) in [
        (Umlageschluessel.wohnflaeche, 3200.0, 392.5),
        (Umlageschluessel.personen, 4940.0, 520.0),
        (Umlageschluessel.einheiten, 512.35, 64.04375),
        (Umlageschluessel.direkt, 911.27, 911.27),
        (_mea, 10000.0, 850.0),
        (null, 500.0, 0.0),
      ]) {
        expect(anteil(position(kosten, schluessel: schluessel), e), closeTo(erwartet, 1e-9));
      }
      expect(anteil(_eigener(960, 12, 96), e), 120);
    });

    test('Miteigentumsanteile in einer Mietwohnung lassen beide Fristen stehen', () {
      final e = rechne(
        Eckdaten(
          von: datum(2025, 1, 1),
          bis: datum(2025, 12, 31),
          erhaltenAm: datum(2026, 10, 15),
          meaEigen: 85,
          meaGesamt: 1000,
        ),
        [position(10000, schluessel: _mea)],
      );
      expect(e.kostenGesamt, 850);
      expect(e.zugangBis, datum(2026, 12, 31));
      expect(e.einwendungenBis, datum(2027, 10, 15));
    });

    test('ohne Gesamtwert ist der Anteil 0, mit Hinweis nur bei Kosten', () {
      for (final (eigen, gesamt, fehlt) in <(double?, double?, bool)>[
        (85, 0.004, true),
        (85, null, true),
        (null, 1000, true),
        (0, 1000, false),
        (85, 1000, false),
      ]) {
        for (final (e, p) in [
          (
            _hausgeld(meaEigen: eigen, meaGesamt: gesamt),
            position(10000, schluessel: _mea),
          ),
          (_hausgeld(), _eigener(10000, eigen, gesamt)),
        ]) {
          final ergebnis = rechne(e, [p]).positionen.single;
          expect(ergebnis.meinAnteil, fehlt ? 0 : 10000 * eigen! / gesamt!);
          expect(
            ergebnis.hinweise.whereType<SchluesselUnvollstaendig>(),
            hasLength(fehlt ? 1 : 0),
          );
        }
      }
      final ohneKosten = rechne(_hausgeld(), [position(0, schluessel: _mea)]);
      expect(ohneKosten.positionen.single.hinweise, isEmpty);
      // Die Fläche des Hauses fehlt: 0 wie bisher, ohne neuen Hinweis.
      final flaeche = rechne(
        const Eckdaten(),
        [position(100, schluessel: Umlageschluessel.wohnflaeche)],
      );
      expect(flaeche.positionen.single.meinAnteil, 0);
      expect(flaeche.positionen.single.hinweise, isEmpty);
    });

    test('Schlüsselwerte', () {
      const e = Eckdaten(
        wohnflaeche: 78.5,
        wohnflaecheHaus: 640,
        personen: 2,
        personenHaus: 19,
        einheiten: 8,
        meaEigen: 85,
        meaGesamt: 1000,
      );
      Schluesselwert? wert(Umlageschluessel? s, [Eckdaten eck = e]) =>
          schluesselwert(position(100, schluessel: s), eck);
      expect(wert(Umlageschluessel.wohnflaeche), (eigen: 78.5, gesamt: 640.0));
      expect(wert(Umlageschluessel.personen), (eigen: 2.0, gesamt: 19.0));
      expect(wert(Umlageschluessel.einheiten), (eigen: 1.0, gesamt: 8.0));
      expect(wert(_mea), (eigen: 85.0, gesamt: 1000.0));
      expect(schluesselwert(_eigener(960, 12, 96), e), (eigen: 12.0, gesamt: 96.0));
      expect(wert(Umlageschluessel.direkt), isNull);
      expect(wert(null), isNull);
      expect(schluesselwert(_eigener(960, null, 96), e), isNull);
      const leer = Eckdaten(personenHaus: 0, einheiten: 0);
      for (final s in Umlageschluessel.values) {
        expect(wert(s, leer), isNull);
        expect(wert(s, const Eckdaten(wohnform: Wohnform.eigenheim, einheiten: 8)), isNull);
      }
    });
  });

  group('Betrag laut Abrechnung geht vor', () {
    test('−317,61 zählt, der Unterschied steht daneben', () {
      final e = rechne(beispieleckdaten(laut: -317.61), beispielpositionen);
      expect(e.ergebnisAbrechnung, -317.61);
      expect(e.ergebnisHaushalt, -317.61);
      expect(e.nachgerechnet, closeTo(-281.81375, 1e-9));
      expect(e.unterschied, -35.8);
    });

    test('0 heißt ausgeglichen und zählt', () {
      final e = rechne(beispieleckdaten(laut: 0), beispielpositionen);
      expect(e.ergebnisAbrechnung, 0);
      expect(e.unterschied, 281.81);
    });

    test('ohne Kosten und ohne Betrag gibt es kein Ergebnis', () {
      for (final positionen in [
        <Kostenposition>[],
        [position(0)],
      ]) {
        final e = rechne(beispieleckdaten(), positionen);
        expect(e.hatKosten, isFalse);
        expect(e.ergebnisAbrechnung, isNull);
        expect(e.ergebnisHaushalt, isNull);
        expect(e.nachgerechnet, 1920);
      }
    });

    test('mit Betrag und ohne Positionen zählt er, ohne Unterschied', () {
      final e = rechne(beispieleckdaten(laut: 84.2), const []);
      expect(e.ergebnisHaushalt, 84.2);
      expect(e.unterschied, isNull);
    });
  });

  group('Rückstand steht nicht im Ergebnis', () {
    Nebenkostenergebnis mit(double? vereinbart, double? angerechnet, {Wohnform? wohnform}) =>
        rechne(
          Eckdaten(
            wohnform: wohnform ?? Wohnform.miete,
            von: datum(2026, 1, 1),
            bis: datum(2026, 12, 31),
            vorauszahlungMonat: 50,
            vorauszahlungSumme: vereinbart,
            vorauszahlungAngerechnet: angerechnet,
          ),
          [position(1500)],
        );

    test('1.500 Kosten, 1.200 vereinbart, 1.100 angerechnet', () {
      final e = mit(1200, 1100);
      expect(e.nachgerechnet, -400);
      expect(e.rueckstand, 100);
      expect(e.vorauszahlungen, 1100);
    });

    test('mehr angerechnet als vereinbart ist kein Rückstand', () {
      expect(mit(1200, 1300).rueckstand, 0);
      expect(mit(1200, 1199.999).rueckstand, 0);
      expect(mit(1200, 1199.99).rueckstand, 0.01);
      expect(mit(1200, null).rueckstand, 0);
    });

    test('eine Summe geht dem Monatsbetrag vor, auch 0', () {
      expect(mit(null, null).vereinbart, 600);
      expect(mit(0, null).vereinbart, 0);
      expect(mit(0, null).nachgerechnet, -1500);
    });

    test('beim Hausgeld beschlossen gegen gezahlt, ohne Wirkung auf das Ergebnis', () {
      final e = mit(1200, 1100, wohnform: Wohnform.eigentumswohnung);
      expect(e.rueckstand, 100);
      expect(e.vorauszahlungen, 1200);
      expect(e.nachgerechnet, -300);
    });
  });

  group('Quote', () {
    test('wirkt einmal am Ende auf den Cent', () {
      expect(rechne(_hausgeld(laut: 1000, quote: 1 / 3), const []).ergebnisHaushalt, 333.33);
      final e = rechne(_hausgeld(laut: -210, quote: 0.5), const []);
      expect(e.ergebnisHaushalt, -105);
      expect(e.ergebnisAbrechnung, -210);
    });

    test('leer, 1, unbrauchbar, ausgeschaltet oder gemietet zählt alles voll', () {
      for (final (wohnform, quote, mitQuote) in <(Wohnform, double?, bool?)>[
        (Wohnform.miete, 0.5, null),
        (Wohnform.eigentumswohnung, 0.5, false),
        (Wohnform.eigentumswohnung, null, null),
        (Wohnform.eigentumswohnung, 1, null),
        (Wohnform.eigentumswohnung, 0, null),
        (Wohnform.eigentumswohnung, 1.5, null),
        (Wohnform.eigentumswohnung, -0.5, null),
        (Wohnform.eigentumswohnung, double.nan, null),
      ]) {
        final e = rechne(
          Eckdaten(
            wohnform: wohnform,
            quote: quote,
            mitQuote: mitQuote,
            ergebnisLautAbrechnung: 1000.005,
          ),
          const [],
        );
        expect(e.eckdaten.wirksameQuote, isNull);
        expect(e.ergebnisHaushalt, 1000.005);
      }
    });

    test('ein leerer Schalter „mit Anteil“ heißt ja', () {
      Eckdaten mit(bool? schalter) =>
          Eckdaten(wohnform: Wohnform.eigenheim, quote: 0.5, mitQuote: schalter);
      expect(mit(null).wirksameQuote, 0.5);
      expect(mit(true).wirksameQuote, 0.5);
      expect(mit(false).wirksameQuote, isNull);
    });

    test('Kosten und rechnerische Vorauszahlung bleiben ungeteilt', () {
      Nebenkostenergebnis mit(double? quote) => rechne(
            Eckdaten(
              wohnform: Wohnform.eigenheim,
              von: datum(2026, 1, 1),
              bis: datum(2026, 12, 31),
              wohnflaeche: 120,
              quote: quote,
            ),
            [position(3000)],
          );
      final halb = mit(0.5);
      expect(halb.ergebnisHaushalt, -1500);
      expect(halb.nachgerechnet, -3000);
      expect(halb.kostenGesamt, mit(null).kostenGesamt);
      expect(halb.kostenProQmMonat, mit(null).kostenProQmMonat);
      expect(halb.rechnerischeVorauszahlung, 250);
    });
  });

  group('Hausgeld', () {
    test('beschlossene Vorschüsse minus Rücklage minus Kosten', () {
      for (final (kosten, ruecklage, vorschuesse, erwartet) in [
        (2800.0, 600.0, 3200.0, -200.0),
        (3210.0, 600.0, 3600.0, -210.0),
        (2800.0, 600.0, 3500.0, 100.0),
        (2800.0, null, 3500.0, 700.0),
      ]) {
        final e = rechne(
          _hausgeld(vorschuesse: vorschuesse, ruecklage: ruecklage),
          [position(kosten)],
        );
        expect(e.nachgerechnet, erwartet);
        expect(e.ergebnisHaushalt, erwartet);
      }
      final halb = rechne(_hausgeld(quote: 0.5), [position(3210)]);
      expect(halb.ergebnisHaushalt, -105);
    });

    test('was aus der Rücklage bezahlt ist, zählt nicht zu den Kosten', () {
      final positionen = [position(2800), position(500, ausRuecklage: true)];
      final e = rechne(_hausgeld(), positionen);
      expect(e.kostenGesamt, 2800);
      expect(e.ausRuecklage, 500);
      expect(e.nachgerechnet, 200);
      // Bei einer Mietwohnung und im eigenen Haus wirkt die Angabe nicht.
      for (final w in [Wohnform.miete, Wohnform.eigenheim]) {
        expect(rechne(Eckdaten(wohnform: w), positionen).kostenGesamt, 3300);
      }
    });

    test('ohne rechnerische Vorauszahlung, und „mitzählen“ wirkt nicht', () {
      final e = rechne(_hausgeld(), [position(2800, umlagefaehig: false)]);
      expect(e.rechnerischeVorauszahlung, isNull);
      expect(e.anpassung, isNull);
      expect(e.herausgerechnet, 0);
      expect(e.abrechenbar, 2800);
      expect(e.ohneHerausrechnen, isNull);
      expect(e.zugangBis, isNull);
      expect(e.einwendungenBis, isNull);
    });
  });

  test('Kostenübersicht: kein Schlüssel, vorhandene Vorauszahlung zählt weiter', () {
    final e = rechne(
      Eckdaten(
        wohnform: Wohnform.eigenheim,
        von: datum(2026, 1, 1),
        bis: datum(2026, 12, 31),
        vorauszahlungMonat: 100,
        vorauszahlungAngerechnet: 50,
        wohnflaeche: 78.5,
        wohnflaecheHaus: 640,
      ),
      [
        position(500, schluessel: Umlageschluessel.wohnflaeche),
        position(700, schluessel: _mea),
        position(100, schluessel: null, umlagefaehig: false),
      ],
    );
    expect(e.kostenGesamt, 1300);
    expect(e.nachgerechnet, -100);
    expect(e.rueckstand, 0);
    expect(e.schluesselUnvollstaendig, isFalse);
    expect(e.ergebnisHaushalt, -100);
  });

  group('ein unvollständiger Schlüssel ergibt kein Ergebnis', () {
    final verwaltung = position(10000, schluessel: _mea);

    test('beim Hausgeld bleibt nur der nachgerechnete Betrag', () {
      final e = rechne(_hausgeld(), [verwaltung]);
      expect(e.schluesselUnvollstaendig, isTrue);
      expect(e.ergebnisAbrechnung, isNull);
      expect(e.ergebnisHaushalt, isNull);
      expect(e.nachgerechnet, 3000);
      expect(e.unterschied, isNull);
      expect(e.positionen.single.hinweise.first, isA<SchluesselUnvollstaendig>());
    });

    test('der Betrag laut Abrechnung zählt trotzdem, ohne Unterschied', () {
      final e = rechne(_hausgeld(laut: -200), [verwaltung]);
      expect(e.ergebnisAbrechnung, -200);
      expect(e.unterschied, isNull);
    });

    test('nicht mitgezählt hindert die Position das Ergebnis nicht', () {
      final hausgeld = rechne(
        _hausgeld(),
        [position(2800), position(10000, schluessel: _mea, ausRuecklage: true)],
      );
      expect(hausgeld.schluesselUnvollstaendig, isFalse);
      expect(hausgeld.ergebnisHaushalt, 200);
      final miete = rechne(
        beispieleckdaten(),
        [position(2000), position(10000, schluessel: _mea, umlagefaehig: false)],
      );
      expect(miete.ergebnisHaushalt, -80);
    });

    test('mit nachgetragenen Anteilen zählt es', () {
      final e = rechne(_hausgeld(meaEigen: 85, meaGesamt: 1000), [verwaltung]);
      expect(e.ergebnisHaushalt, 2150);
    });

    test('gemietet auch keine rechnerische Vorauszahlung und kein Mehrbetrag', () {
      final e = rechne(
        Eckdaten(
          von: datum(2025, 1, 1),
          bis: datum(2025, 12, 31),
          erhaltenAm: datum(2027, 1, 15),
          vorauszahlungMonat: 10,
        ),
        [position(2000), verwaltung],
      );
      expect(e.ergebnisHaushalt, isNull);
      expect(e.rechnerischeVorauszahlung, isNull);
      expect(e.anpassung, isNull);
      expect(zugangspruefung(e)!.betrag, isNull);
    });
  });

  test('eine Summe gibt den Monatsbetrag für die Anpassung vor', () {
    final e = rechne(beispieleckdaten(summe: 1800), beispielpositionen);
    expect(e.rechnerischeVorauszahlung, 185);
    expect(e.anpassung, 35);
    expect(rechne(const Eckdaten(vorauszahlungSumme: 1800), beispielpositionen)
        .anpassung, isNull);
  });

  group('der Vorjahreswert aus der Abrechnung davor steht neben dem eigenen', () {
    const davor = (betrag: 392.5, jahr: 2025, umgerechnetAufTage: 181);

    Positionsergebnis mit(double? eigener, Vorjahreswert? automatisch) => berechneNebenkosten(
          eckdaten: const Eckdaten(),
          positionen: [
            Kostenposition(
              kostenart: 'Grundsteuer',
              umlagefaehig: true,
              schluessel: Umlageschluessel.direkt,
              kostenHaus: 471,
              vorjahrAnteil: eigener,
            ),
          ],
          saetze: saetze2026,
          vorjahr: [automatisch],
        ).positionen.single;

    test('ohne eigenen Wert sind beide gleich', () {
      final p = mit(null, davor);
      expect(p.vorjahr, davor);
      expect(p.vorjahrAutomatisch, davor);
      expect(p.veraenderung, closeTo(0.2, 1e-9));
      expect(p.hinweise.single, isA<Gestiegen>());
    });

    test('ein eigener geht vor, auch 0; gerechnet wird nur mit ihm', () {
      final hundert = mit(100, davor);
      expect(hundert.vorjahr, (betrag: 100.0, jahr: null, umgerechnetAufTage: null));
      expect(hundert.vorjahrAutomatisch, davor);
      expect(hundert.veraenderung, closeTo(3.71, 1e-9));

      final keiner = mit(0, davor);
      expect(keiner.vorjahr, (betrag: 0.0, jahr: null, umgerechnetAufTage: null));
      expect(keiner.vorjahrAutomatisch, davor);
      expect(keiner.veraenderung, isNull);
      expect(keiner.hinweise, isEmpty);
    });

    test('ohne Abrechnung davor bleibt er leer', () {
      expect(mit(100, null).vorjahrAutomatisch, isNull);
      expect(mit(100, null).vorjahr?.betrag, 100);
      expect(mit(null, null).vorjahrAutomatisch, isNull);
      expect(mit(null, null).vorjahr, isNull);
      // Ohne die Liste der Vergleichswerte ebenso.
      final ohne = rechne(const Eckdaten(), [position(471)]).positionen.single;
      expect(ohne.vorjahrAutomatisch, isNull);
    });
  });

  test('unendliche Kosten werfen nicht', () {
    for (final kosten in [double.infinity, double.nan, 1e308]) {
      for (final wohnform in Wohnform.values) {
        final e = rechne(
          Eckdaten(
            wohnform: wohnform,
            von: datum(2025, 1, 1),
            bis: datum(2025, 12, 31),
            erhaltenAm: datum(2027, 1, 15),
            wohnflaeche: 78.5,
            wohnflaecheHaus: 640,
            vorauszahlungAngerechnet: 10,
            ergebnisLautAbrechnung: 5,
          ),
          [
            Kostenposition(
              kostenart: 'Grundsteuer',
              umlagefaehig: true,
              schluessel: Umlageschluessel.direkt,
              kostenHaus: kosten,
              vorjahrAnteil: 100,
              anteilLautAbrechnung: 50,
            ),
          ],
        );
        expect(e.positionen.single.hinweise, isEmpty);
        expect(e.unterschied, isNull);
        expect(zugangspruefung(e)?.betrag, isNull);
        if (!kosten.isFinite) expect(e.positionen.single.veraenderung, isNull);
      }
    }
  });

  test('Eckdaten: Stichtag nach § 35a und Jahr', () {
    final hausgeld = Eckdaten(
      wohnform: Wohnform.eigentumswohnung,
      bis: datum(2026, 12, 31),
      beschlussAm: datum(2027, 5, 20),
      erhaltenAm: datum(2027, 12, 10),
    );
    expect(hausgeld.stichtag35a, datum(2027, 5, 20));
    expect(hausgeld.jahr, 2026);
    expect(
      Eckdaten(wohnform: Wohnform.eigentumswohnung, erhaltenAm: datum(2027, 1, 1)).stichtag35a,
      isNull,
    );
    expect(Eckdaten(erhaltenAm: datum(2026, 10, 15)).stichtag35a, datum(2026, 10, 15));
    expect(const Eckdaten().jahr, isNull);
    // Die Rundung am Ende geht vom ganzen Ergebnis aus, nicht von Teilen.
    expect(round(-281.81375 * 0.5, 2), -140.91);
  });
}

Kostenposition _eigener(double kosten, double? eigen, double? gesamt) => Kostenposition(
      kostenart: 'Stellplatz',
      umlagefaehig: true,
      schluessel: Umlageschluessel.eigener,
      kostenHaus: kosten,
      eigenerWert: eigen,
      gesamtwert: gesamt,
    );
