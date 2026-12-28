import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/excel/finanzmathe.dart';
import 'package:finanzplanung/core/excel/runden.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Runden wie Excel', () {
    test('ROUND rundet bei 5 von der Null weg', () {
      expect(round(170.625, 2), 170.63);
      expect(round(-170.625, 2), -170.63);
      expect(round(2.5), 3);
      expect(round(-2.5), -3);
    });

    test('ROUND gleicht binäre Ungenauigkeit aus', () {
      // 1,005 ist binär 1,00499999…; Excel liefert trotzdem 1,01.
      expect(round(1.005, 2), 1.01);
      expect(round(7948.49 * 0.049 / 12, 2), 32.46); // Testfall 4 der Spezifikation
    });

    test('ROUNDUP rundet immer auf', () {
      expect(roundUp(24.708), 25);
      expect(roundUp(72.04), 73);
      expect(roundUp(25.0), 25);
    });
  });

  group('Datumsfunktionen wie Excel', () {
    test('EDATE verschiebt um Monate und kappt am Monatsende', () {
      expect(edate(datum(2025, 6, 1), 12), datum(2026, 6, 1));
      expect(edate(datum(2024, 1, 31), 1), datum(2024, 2, 29));
      expect(edate(datum(2027, 6, 1), -1), datum(2027, 5, 1));
      expect(edate(datum(2026, 1, 15), -2), datum(2025, 11, 15));
    });

    test('EOMONTH liefert den Monatsletzten', () {
      expect(eomonth(datum(2026, 2, 10)), datum(2026, 2, 28));
      expect(eomonth(datum(2026, 12, 3), 2), datum(2027, 2, 28));
    });

    test('DATEDIF "m" zählt nur vollständige Monate', () {
      expect(datedifMonate(datum(2024, 4, 15), datum(2026, 12, 3)), 31);
      expect(datedifMonate(datum(2026, 6, 1), datum(2027, 1, 3)), 7);
      expect(datedifMonate(datum(2026, 1, 31), datum(2026, 2, 28)), 0);
    });

    test('YEARFRAC zählt 30 Tage je Monat und 360 je Jahr', () {
      // Beispiel der Excel-Hilfe: 01.01.2012 bis 30.07.2012.
      expect(yearfrac(datum(2012, 1, 1), datum(2012, 7, 30)), closeTo(0.58055556, 1e-8));
      // Stichtag der Mappe bis zum Rentenbeginn von Person 1 (Rente!C15).
      expect(yearfrac(datum(2026, 12, 3), datum(2039, 9, 1)), closeTo(4588 / 360, 1e-12));
      // Der 31. zählt wie der 30., der letzte Februartag ebenso.
      expect(yearfrac(datum(2026, 1, 31), datum(2026, 3, 31)), closeTo(60 / 360, 1e-12));
      expect(yearfrac(datum(2026, 2, 28), datum(2027, 2, 28)), 1);
      expect(yearfrac(datum(2027, 1, 1), datum(2026, 1, 1)), 1);
    });

    test('zwölf Monate weiter bleibt ein Monatsletzter Monatsletzter', () {
      for (final (tag, erwartet) in [
        (datum(2027, 2, 28), datum(2028, 2, 29)),
        (datum(2028, 2, 29), datum(2029, 2, 28)),
        (datum(2026, 12, 31), datum(2027, 12, 31)),
        (datum(2027, 2, 15), datum(2028, 2, 15)),
      ]) {
        expect(zwoelfMonateWeiter(tag), erwartet);
      }
    });

    test('Tagesdifferenz bleibt über die Zeitumstellung ganzzahlig', () {
      expect(tageZwischen(datum(2026, 12, 3), datum(2027, 4, 30)), 148);
      expect(tageZwischen(datum(2026, 3, 28), datum(2026, 3, 30)), 2);
    });
  });

  group('Finanzmathematik wie Excel', () {
    const r = 0.049 / 12;

    test('PMT: Rate des Autokredits', () {
      expect(pmt(r, 60, -18000), closeTo(338.8581635692522, 1e-9));
      expect(pmt(0, 20, -1200), 60);
    });

    test('FV: Restschuld nach 32 Raten', () {
      expect(-fv(r, 32, -pmt(r, 60, -18000), 18000), closeTo(8948.489808053586, 1e-6));
    });

    test('PV: Kapitalbedarf für eine Rentenlücke', () {
      // 300 € pro Monat über 20 Jahre bei 2 % p. a.
      final bedarf = pv(0.02 / 12, 240, -300);
      expect(pmt(0.02 / 12, 240, -bedarf), closeTo(300, 1e-9));
    });

    test('NPER: Restlaufzeit', () {
      expect(nper(r, -338.8581635692522, 7948.49), closeTo(24.708, 0.001));
      expect(nper(0, -60, 540), 9);
    });

    test('CUMIPMT und CUMPRINC ergeben zusammen die gezahlten Raten', () {
      final zinsen = -cumipmt(r, 60, 18000, 22, 33);
      final tilgung = -cumprinc(r, 60, 18000, 22, 33);
      expect(zinsen, closeTo(518.5295374927891, 1e-6));
      expect(zinsen + tilgung, closeTo(12 * 338.8581635692522, 1e-6));
    });
  });
}
