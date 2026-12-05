import 'package:finanzplanung/core/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Beträge und Daten erscheinen in deutscher Schreibweise', () {
    expect(euro(1234.5), '1.234,50\u00A0€');
    expect(zahlText(92), '92,00');
    expect(datumText(DateTime.utc(2026, 12, 3)), '03.12.2026');
  });

  group('Zahlen lesen', () {
    test('deutsche Schreibweise mit Komma und Tausenderpunkt', () {
      expect(zahlAusText('39,99'), 39.99);
      expect(zahlAusText('1.234,50'), 1234.5);
      expect(zahlAusText(' 92 € '), 92);
      expect(zahlAusText('1.234'), 1234);
    });

    test('ein einzelner Punkt mit höchstens zwei Nachkommastellen ist ein Dezimalpunkt', () {
      expect(zahlAusText('92.5'), 92.5);
      expect(zahlAusText('92.50'), 92.5);
    });

    test('Unlesbares ergibt null', () {
      expect(zahlAusText(''), isNull);
      expect(zahlAusText('abc'), isNull);
      expect(zahlAusText('12,3,4'), isNull);
    });

    test('was zahlText schreibt, liest zahlAusText wieder', () {
      for (final wert in [0.0, 7.99, 540.0, 18000.0, 1234567.89]) {
        expect(zahlAusText(zahlText(wert)), wert);
      }
    });
  });

  group('Datum lesen', () {
    test('TT.MM.JJJJ, auch ohne führende Nullen', () {
      expect(datumAusText('03.12.2026'), DateTime.utc(2026, 12, 3));
      expect(datumAusText(' 1.6.2025 '), DateTime.utc(2025, 6, 1));
    });

    test('Tage, die es nicht gibt, und andere Schreibweisen ergeben null', () {
      expect(datumAusText('31.02.2026'), isNull);
      expect(datumAusText('29.02.2027'), isNull);
      expect(datumAusText('2026-12-03'), isNull);
      expect(datumAusText('03.12.26'), isNull);
      expect(datumAusText(''), isNull);
    });

    test('der 29. Februar gilt im Schaltjahr', () {
      expect(datumAusText('29.02.2028'), DateTime.utc(2028, 2, 29));
    });
  });

  test('Fälligkeit in Worten', () {
    expect(faelligText(28), 'in 28 Tagen');
    expect(faelligText(1), 'morgen');
    expect(faelligText(0), 'heute');
    expect(faelligText(-1), 'gestern');
    expect(faelligText(-19), 'vor 19 Tagen');
  });
}
