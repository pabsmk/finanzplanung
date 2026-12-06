import 'package:finanzplanung/core/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Beträge und Daten erscheinen in deutscher Schreibweise', () {
    expect(euro(1234.5), '1.234,50\u00A0€');
    expect(zahlText(92), '92,00');
    expect(datumText(DateTime.utc(2026, 12, 3)), '03.12.2026');
  });

  test('ein Zeitpunkt nennt Tag und Uhrzeit', () {
    expect(zeitpunktText(DateTime(2026, 12, 5, 9, 30)), '05.12.2026, 09:30 Uhr');
    expect(zeitpunktText(DateTime(2026, 1, 31, 23, 5, 59)), '31.01.2026, 23:05 Uhr');
    expect(zeitpunktText(DateTime(2026, 12, 3)), '03.12.2026, 00:00 Uhr');
    expect(uhrzeitVon(DateTime(2026, 12, 5, 9, 30)), '09:30 Uhr');
    expect(uhrzeitVon(DateTime(2026, 1, 31, 23, 5, 59)), '23:05 Uhr');
  });

  test('ein naher Zeitpunkt heißt „heute“ oder „gestern“', () {
    final jetzt = DateTime(2026, 12, 1, 9, 31);
    expect(zeitpunktNah(DateTime(2026, 12, 1, 8, 12), jetzt), 'heute, 08:12 Uhr');
    expect(zeitpunktNah(DateTime(2026, 11, 30, 23, 59), jetzt), 'gestern, 23:59 Uhr');
    expect(zeitpunktNah(DateTime(2026, 11, 29, 19, 40), jetzt), '29.11.2026, 19:40 Uhr');
    // Auch der Tag nach dem Stichtag ist nicht „heute“.
    expect(zeitpunktNah(DateTime(2026, 12, 2, 7), jetzt), '02.12.2026, 07:00 Uhr');
    expect(zeitpunktNah(DateTime(2026, 11, 30), jetzt, mitUhrzeit: false), 'gestern');
    expect(zeitpunktNah(DateTime(2026, 1, 1), jetzt, mitUhrzeit: false), '01.01.2026');
    // Über den Jahreswechsel.
    expect(zeitpunktNah(DateTime(2025, 12, 31, 7), DateTime(2026, 1, 1)), 'gestern, 07:00 Uhr');
  });

  test('die Größe einer Datei steht in Kilobyte, ab einem Megabyte in Megabyte', () {
    expect(dateigroesse(0), '0 KB');
    expect(dateigroesse(1), '1 KB');
    expect(dateigroesse(512 * 1024), '512 KB');
    expect(dateigroesse(225000), '220 KB');
    expect(dateigroesse(1024 * 1024 - 1), '1,0 MB');
    expect(dateigroesse(1024 * 1024), '1,0 MB');
    expect(dateigroesse(1258291), '1,2 MB');
    expect(dateigroesse(4300000), '4,1 MB');
    expect(dateigroesse(1288490189), '1.228,8 MB');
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
      expect(datumAusText('03.12.2026', jahr: 2026), DateTime.utc(2026, 12, 3));
      expect(datumAusText(' 1.6.2025 ', jahr: 2026), DateTime.utc(2025, 6, 1));
    });

    test('Tage, die es nicht gibt, und andere Schreibweisen ergeben null', () {
      expect(datumAusText('31.02.2026', jahr: 2026), isNull);
      expect(datumAusText('29.02.2027', jahr: 2026), isNull);
      expect(datumAusText('2026-12-03', jahr: 2026), isNull);
      expect(datumAusText('', jahr: 2026), isNull);
    });

    test('der 29. Februar gilt im Schaltjahr', () {
      expect(datumAusText('29.02.2028', jahr: 2026), DateTime.utc(2028, 2, 29));
    });

    test('ohne Jahr gilt das übergebene Jahr', () {
      for (final text in ['5.12.', '5.12', '05.12.', '05.12', ' 5.12. ']) {
        expect(datumAusText(text, jahr: 2026), DateTime.utc(2026, 12, 5), reason: text);
      }
      // Auch im Januar: „31.12.“ ist der Dezember des laufenden Jahres.
      expect(datumAusText('31.12.', jahr: 2027), DateTime.utc(2027, 12, 31));
    });

    test('zwei Ziffern meinen 20JJ', () {
      expect(datumAusText('5.12.26', jahr: 2026), DateTime.utc(2026, 12, 5));
      expect(datumAusText('03.12.26', jahr: 2030), DateTime.utc(2026, 12, 3));
      expect(datumAusText('1.1.00', jahr: 2026), DateTime.utc(2000, 1, 1));
      expect(datumAusText('20.08.72', jahr: 2026), DateTime.utc(2072, 8, 20));
    });

    test('die volle Form schlägt das übergebene Jahr', () {
      expect(datumAusText('05.12.2024', jahr: 2026), DateTime.utc(2024, 12, 5));
    });

    test('der 29.02. ohne Jahr hängt am Jahr', () {
      expect(datumAusText('29.2.', jahr: 2026), isNull);
      expect(datumAusText('29.2.', jahr: 2028), DateTime.utc(2028, 2, 29));
      expect(datumAusText('29.2.27', jahr: 2028), isNull);
    });

    test('Unfug bleibt ungültig', () {
      for (final text in [
        '5', '5.', '5.12.2', '5.12.202', '5.12.20266', '5..12', '.12.', '32.1.', '5.13.',
        '0.12.', '5.0.', '5.12..', '5,12.', '5/12', '0512', '123.4.', 'a.b.',
      ]) {
        expect(datumAusText(text, jahr: 2026), isNull, reason: text);
      }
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
