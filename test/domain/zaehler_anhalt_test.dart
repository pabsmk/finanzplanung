// Anhalt für den Abschlag aus dem letzten Jahresverbrauch und den Preisen.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/zaehler/abschlagsanhalt.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:flutter_test/flutter_test.dart';

/// 0,32 € je kWh und 12 € Grundpreis im Monat.
Preisstand stand({int? anzahl, double arbeitspreis = 0.32, double grund = 12, double faktor = 1}) =>
    Preisstand(
      gueltigAb: datum(2027, 1, 1),
      abschlaegeJahr: anzahl,
      faktor: faktor,
      bestandteile: [
        Preisbestandteil(
          bezeichnung: 'Arbeitspreis',
          art: Preisart.jeEinheit,
          betrag: arbeitspreis,
        ),
        Preisbestandteil(bezeichnung: 'Grundpreis', art: Preisart.jeMonat, betrag: grund),
      ],
    );

void main() {
  const jahr = (verbrauch: 3500.0, tage: 365);

  test('aus der letzten Abrechnung: zwölf oder elf Abschläge', () {
    // 3.500 × 0,32 + 144 = 1.264 €; ÷ 12 = 105,33; ÷ 11 = 114,91.
    Abschlagsanhalt? anhalt(int? anzahl) =>
        abschlagsanhalt(stand: stand(anzahl: anzahl), letzteAbrechnung: jahr, hochrechnung: 9999);
    expect(anhalt(null), (betrag: 110.0, nachHochrechnung: false));
    expect(anhalt(12), (betrag: 110.0, nachHochrechnung: false));
    expect(anhalt(11), (betrag: 115.0, nachHochrechnung: false));
  });

  test('der Arbeitspreis gilt je Einheit des Zählers', () {
    // Gas: 350 m³ zu 10 kWh sind dieselben 3.500 kWh.
    final a = abschlagsanhalt(
      stand: stand(faktor: 10),
      letzteAbrechnung: (verbrauch: 350, tage: 365),
      hochrechnung: null,
    );
    expect(a!.betrag, 110);
  });

  test('aufrunden auf fünf Euro, ein glatter Betrag bleibt', () {
    expect(aufFuenfEuro(105.33), 110);
    expect(aufFuenfEuro(114.91), 115);
    expect(aufFuenfEuro(110), 110);
    expect(aufFuenfEuro(110.01), 115);
    // Erst auf den Cent gerundet: Ein Rechenrest macht keine fünf Euro mehr.
    expect(aufFuenfEuro(110.004), 110);
    expect(aufFuenfEuro(110.0000000001), 110);
    expect(aufFuenfEuro(109.996), 110);
    expect(aufFuenfEuro(110.006), 115);
    expect(aufFuenfEuro(0.01), 5);
    expect(aufFuenfEuro(0), 0);
  });

  test('ein genau halber Cent rundet auf wie auf Papier', () {
    Abschlagsanhalt? anhalt(int anzahl, double preis, double grund, double verbrauch) =>
        abschlagsanhalt(
          stand: Preisstand(
            gueltigAb: datum(2027, 1, 1),
            abschlaegeJahr: anzahl,
            bestandteile: [
              Preisbestandteil(bezeichnung: 'Arbeit', art: Preisart.jeEinheit, betrag: preis),
              Preisbestandteil(bezeichnung: 'Grund', art: Preisart.jeJahr, betrag: grund),
            ],
          ),
          letzteAbrechnung: (verbrauch: verbrauch, tage: 365),
          hochrechnung: null,
        );
    // 2.317 × 0,4150 + 123,45 = 1.085,005, also 1.085,01.
    expect(anhalt(1, 0.4150, 123.45, 2317)!.betrag, 1090);
    // (3.934 × 0,2875 + 144) ÷ 5 = 255,005, also 255,01.
    expect(anhalt(5, 0.2875, 144, 3934)!.betrag, 260);
    // Knapp unter dem halben Cent bleibt es beim Abrunden.
    expect(aufFuenfEuro(255.00499), 255);
  });

  test('zu kurze Abrechnung: Es gilt die Hochrechnung, sonst nichts', () {
    Abschlagsanhalt? anhalt(int tage, double? hochrechnung) => abschlagsanhalt(
          stand: stand(),
          letzteAbrechnung: (verbrauch: 9999, tage: tage),
          hochrechnung: hochrechnung,
        );
    expect(anhalt(349, 3500), (betrag: 110.0, nachHochrechnung: true));
    expect(anhalt(349, null), isNull);
    expect(anhalt(350, 3500)!.nachHochrechnung, isFalse);
    // 01.01. bis 16.12.2026, beide Tage mitgezählt.
    expect(tageZwischen(datum(2026, 1, 1), datum(2026, 12, 16)) + 1, anhaltMindesttage);
  });

  test('zu lange Abrechnung: ebenso', () {
    Abschlagsanhalt? anhalt(int tage, double? hochrechnung) => abschlagsanhalt(
          stand: stand(),
          letzteAbrechnung: (verbrauch: 9999, tage: tage),
          hochrechnung: hochrechnung,
        );
    expect(anhalt(380, 3500)!.nachHochrechnung, isFalse);
    expect(anhalt(381, 3500), (betrag: 110.0, nachHochrechnung: true));
    expect(anhalt(381, null), isNull);
    // 01.01.2026 bis 15.01.2027, beide Tage mitgezählt.
    expect(tageZwischen(datum(2026, 1, 1), datum(2027, 1, 15)) + 1, anhaltHoechsttage);
  });

  test('ohne Abrechnung die Hochrechnung, ohne beides nichts', () {
    expect(abschlagsanhalt(stand: stand(), letzteAbrechnung: null, hochrechnung: 3500),
        (betrag: 110.0, nachHochrechnung: true));
    expect(abschlagsanhalt(stand: stand(), letzteAbrechnung: null, hochrechnung: null), isNull);
  });

  test('kein Anhalt ohne Abschlag', () {
    expect(
      abschlagsanhalt(stand: stand(anzahl: 0), letzteAbrechnung: jahr, hochrechnung: 3500),
      isNull,
    );
  });

  test('kein Anhalt bei negativem Verbrauch, auch nicht aus der Hochrechnung', () {
    expect(
      abschlagsanhalt(
        stand: stand(),
        letzteAbrechnung: (verbrauch: -0.5, tage: 365),
        hochrechnung: 3500,
      ),
      isNull,
    );
    expect(abschlagsanhalt(stand: stand(), letzteAbrechnung: null, hochrechnung: -1), isNull);
    // Kein Verbrauch, aber Grundpreis: 12 € im Monat.
    expect(
      abschlagsanhalt(stand: stand(), letzteAbrechnung: null, hochrechnung: 0)!.betrag,
      15,
    );
  });

  test('kein Anhalt, wenn nichts zu zahlen bliebe', () {
    Abschlagsanhalt? anhalt(double arbeitspreis, double grund) => abschlagsanhalt(
          stand: stand(arbeitspreis: arbeitspreis, grund: grund),
          letzteAbrechnung: jahr,
          hochrechnung: null,
        );
    expect(anhalt(0, 0), isNull);
    expect(anhalt(0, 0.004), isNull);
    expect(anhalt(0, 0.01)!.betrag, 5);
    expect(anhalt(-0.32, 0), isNull);
  });

  test('beschädigte Zahlen ergeben keinen Anhalt und brechen nicht ab', () {
    for (final zahl in [double.nan, double.infinity, double.maxFinite]) {
      expect(abschlagsanhalt(stand: stand(), letzteAbrechnung: null, hochrechnung: zahl), isNull);
    }
  });
}
