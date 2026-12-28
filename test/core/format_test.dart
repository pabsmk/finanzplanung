import 'package:finanzplanung/core/excel/runden.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Beträge und Daten erscheinen in deutscher Schreibweise', () {
    expect(euro(1234.5), '1.234,50\u00A0€');
    expect(zahlText(92), '92,00');
    expect(datumText(DateTime.utc(2026, 12, 3)), '03.12.2026');
  });

  test('ein negativer Betrag, der gerundet null ergibt, erscheint ohne Minus', () {
    // Zwei Ausgaben und eine Erstattung, die sie genau aufhebt, in der Reihenfolge der
    // Liste: Als Gleitkommazahl bleibt ein winziger negativer Rest.
    final summe = [-30.30, 20.20, 10.10].fold<double>(0, (s, b) => s + b);
    expect(summe, lessThan(0));
    expect(euro(summe), '0,00 €');
    expect(euro(-0.004), '0,00 €');
    expect(euro(-0.0), '0,00 €');
    expect(euroGanz(-0.4), '0 €');
    expect(euroGanz(-0.0), '0 €');
    expect(euroMitVorzeichen(-1e-15), '0,00 €');
    // Echte negative Beträge behalten ihr Minus.
    expect(euro(-0.006), '-0,01 €');
    expect(euro(-15), '-15,00 €');
    expect(euroGanz(-0.6), '-1 €');
    expect(euroGanz(-480), '-480 €');
    expect(euro(0), '0,00 €');
    expect(euroMitVorzeichen(420), '+420,00 €');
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

  test('ein Fehler erscheint im Dialog mit seiner ersten Zeile', () {
    // Ein einzeiliger Fehler bleibt zeichengleich.
    expect(fehlerKurz(StateError('gesperrt')), 'Bad state: gesperrt');
    expect(fehlerKurz('Datenbank gesperrt  '), 'Datenbank gesperrt  ');
    // Von einem mehrzeiligen nur die erste Zeile, ohne Leerraum am Ende.
    expect(
      fehlerKurz('SqliteException(1811): gesperrt, constraint failed (code 1811) \r\n'
          '  Causing statement: UPDATE "stichworte" SET "stichwort" = ?\n'
          '  parameters: Tagesgeld, Umbuchung'),
      'SqliteException(1811): gesperrt, constraint failed (code 1811)',
    );
    // Ein sehr langer Text endet nach 200 Zeichen mit „…“.
    final lang = 'x' * 250;
    expect(fehlerKurz(lang), '${'x' * 200}…');
    expect(fehlerKurz('y' * 200), 'y' * 200);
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

    test('nicht Endliches ergibt null, endliche Exponentschreibweise bleibt lesbar', () {
      expect(zahlAusText('Infinity'), isNull);
      expect(zahlAusText('-Infinity'), isNull);
      expect(zahlAusText('NaN'), isNull);
      expect(zahlAusText('1e999'), isNull);
      expect(zahlAusText('1e5'), 100000);
    });

    test('was zahlText schreibt, liest zahlAusText wieder', () {
      for (final wert in [0.0, 7.99, 540.0, 18000.0, 1234567.89]) {
        expect(zahlAusText(zahlText(wert)), wert);
      }
    });
  });

  test('zu groß ist eine Zahl mit mehr als 15 Stellen vor dem Komma, auch mit Minus', () {
    const grenze = '1.000.000.000.000.000';
    for (final text in [
      grenze,
      '1000000000000000',
      '$grenze,00 €',
      '1e15',
      '9' * 307,
      '9' * 320,
      '1e999',
    ]) {
      expect(zahlZuGross(text), isTrue, reason: text);
      expect(zahlZuGross('-$text'), isTrue, reason: '-$text');
    }
    // Was keine Zahl ist, ist auch keine zu große.
    for (final text in [null, '', 'abc', '0', '999.999.999.999.999', '999999999999999,4']) {
      expect(zahlZuGross(text), isFalse, reason: '$text');
    }
    for (final text in ['Infinity', '-Infinity', 'NaN']) {
      expect(zahlZuGross(text), isFalse, reason: text);
    }
  });

  test('zu groß ist auch, was erst auf den Cent gerundet die Grenze erreicht', () {
    // Sonst stünde ein Betrag im Feld, den es beim nächsten Speichern ablehnt.
    for (final text in ['999.999.999.999.999,49', '999999999999999,5', '999999999999999,9']) {
      expect(zahlZuGross(text), isTrue, reason: text);
      expect(zahlZuGross('-$text'), isTrue, reason: '-$text');
    }
    for (final text in ['999999999999999,4', '99.999.999.999.999,99', '1.234,56']) {
      final gespeichert = zahlText(round(zahlAusText(text)!, 2));
      expect((zahlZuGross(text), zahlZuGross(gespeichert)), (false, false), reason: text);
    }
  });

  group('Datum lesen', () {
    final mitte26 = DateTime.utc(2026, 6, 15);

    test('TT.MM.JJJJ, auch ohne führende Nullen', () {
      expect(datumAusText('03.12.2026', stichtag: mitte26), DateTime.utc(2026, 12, 3));
      expect(datumAusText(' 1.6.2025 ', stichtag: mitte26), DateTime.utc(2025, 6, 1));
    });

    test('Tage, die es nicht gibt, und andere Schreibweisen ergeben null', () {
      expect(datumAusText('31.02.2026', stichtag: mitte26), isNull);
      expect(datumAusText('29.02.2027', stichtag: mitte26), isNull);
      expect(datumAusText('2026-12-03', stichtag: mitte26), isNull);
      expect(datumAusText('', stichtag: mitte26), isNull);
    });

    test('der 29. Februar gilt im Schaltjahr', () {
      expect(datumAusText('29.02.2028', stichtag: mitte26), DateTime.utc(2028, 2, 29));
    });

    test('ohne Jahr und ohne Art gilt das Jahr des Stichtags', () {
      for (final text in ['5.12.', '5.12', '05.12.', '05.12', ' 5.12. ']) {
        expect(datumAusText(text, stichtag: mitte26), DateTime.utc(2026, 12, 5), reason: text);
      }
      // Auch im Januar: „31.12.“ ist der Dezember des laufenden Jahres.
      expect(
        datumAusText('31.12.', stichtag: DateTime.utc(2027, 1, 2)),
        DateTime.utc(2027, 12, 31),
      );
    });

    test('zwei Ziffern meinen 20JJ', () {
      expect(datumAusText('5.12.26', stichtag: mitte26), DateTime.utc(2026, 12, 5));
      expect(
        datumAusText('03.12.26', stichtag: DateTime.utc(2030, 6, 15)),
        DateTime.utc(2026, 12, 3),
      );
      expect(datumAusText('1.1.00', stichtag: mitte26), DateTime.utc(2000, 1, 1));
      expect(datumAusText('20.08.72', stichtag: mitte26), DateTime.utc(2072, 8, 20));
    });

    test('die volle Form schlägt das Jahr des Stichtags', () {
      expect(datumAusText('05.12.2024', stichtag: mitte26), DateTime.utc(2024, 12, 5));
    });

    test('der 29.02. ohne Jahr hängt am Jahr', () {
      expect(datumAusText('29.2.', stichtag: mitte26), isNull);
      expect(datumAusText('29.2.', stichtag: DateTime.utc(2028, 6, 15)), DateTime.utc(2028, 2, 29));
      expect(datumAusText('29.2.27', stichtag: DateTime.utc(2028, 6, 15)), isNull);
    });

    test('Unfug bleibt ungültig, gleich welcher Art', () {
      for (final art in Datumsart.values) {
        for (final text in [
          '5', '5.', '5.12.2', '5.12.202', '5.12.20266', '5..12', '.12.', '32.1.', '5.13.',
          '0.12.', '5.0.', '5.12..', '5,12.', '5/12', '0512', '123.4.', 'a.b.', '31.4.',
          '00.00.',
        ]) {
          expect(
            datumAusText(text, stichtag: DateTime.utc(2027, 1, 2), art: art),
            isNull,
            reason: '$text ($art)',
          );
        }
      }
    });
  });

  group('Datum ohne Jahr je Art', () {
    const vergangen = Datumsart.vergangen;
    const kuenftig = Datumsart.kuenftig;
    const frei = Datumsart.frei;

    // Stichtag, Eingabe, Art → erwartetes Datum (null: ungültig).
    final faelle = <(DateTime, String, Datumsart, DateTime?)>[
      // Mitten im Jahr.
      (DateTime.utc(2026, 6, 15), '10.7.', vergangen, DateTime.utc(2026, 7, 10)),
      (DateTime.utc(2026, 6, 15), '5.12.', vergangen, DateTime.utc(2025, 12, 5)),
      (DateTime.utc(2026, 6, 15), '1.3.', vergangen, DateTime.utc(2026, 3, 1)),
      (DateTime.utc(2026, 6, 15), '20.5.', kuenftig, DateTime.utc(2026, 5, 20)),
      (DateTime.utc(2026, 6, 15), '1.3.', kuenftig, DateTime.utc(2027, 3, 1)),
      (DateTime.utc(2026, 6, 15), '5.12.', kuenftig, DateTime.utc(2026, 12, 5)),
      (DateTime.utc(2026, 6, 15), '5.12.', frei, DateTime.utc(2026, 12, 5)),
      (DateTime.utc(2026, 6, 15), '1.3.', frei, DateTime.utc(2026, 3, 1)),
      // Am 02.01.
      (DateTime.utc(2027, 1, 2), '31.12.', vergangen, DateTime.utc(2026, 12, 31)),
      (DateTime.utc(2027, 1, 2), '15.11.', vergangen, DateTime.utc(2026, 11, 15)),
      (DateTime.utc(2027, 1, 2), '20.1.', vergangen, DateTime.utc(2027, 1, 20)),
      (DateTime.utc(2027, 1, 2), '31.12.', kuenftig, DateTime.utc(2027, 12, 31)),
      (DateTime.utc(2027, 1, 2), '15.11.', kuenftig, DateTime.utc(2027, 11, 15)),
      (DateTime.utc(2027, 1, 2), '20.1.', kuenftig, DateTime.utc(2027, 1, 20)),
      (DateTime.utc(2027, 1, 2), '31.12.', frei, DateTime.utc(2027, 12, 31)),
      (DateTime.utc(2027, 1, 2), '15.11.', frei, DateTime.utc(2027, 11, 15)),
      (DateTime.utc(2027, 1, 2), '20.1.', frei, DateTime.utc(2027, 1, 20)),
      // Am 20.12.
      (DateTime.utc(2026, 12, 20), '15.1.', vergangen, DateTime.utc(2026, 1, 15)),
      (DateTime.utc(2026, 12, 20), '5.12.', vergangen, DateTime.utc(2026, 12, 5)),
      (DateTime.utc(2026, 12, 20), '31.12.', vergangen, DateTime.utc(2026, 12, 31)),
      (DateTime.utc(2026, 12, 20), '15.1.', kuenftig, DateTime.utc(2027, 1, 15)),
      (DateTime.utc(2026, 12, 20), '5.12.', kuenftig, DateTime.utc(2026, 12, 5)),
      (DateTime.utc(2026, 12, 20), '31.12.', kuenftig, DateTime.utc(2026, 12, 31)),
      (DateTime.utc(2026, 12, 20), '15.1.', frei, DateTime.utc(2026, 1, 15)),
      (DateTime.utc(2026, 12, 20), '5.12.', frei, DateTime.utc(2026, 12, 5)),
      (DateTime.utc(2026, 12, 20), '31.12.', frei, DateTime.utc(2026, 12, 31)),
      // Grenzen: der 31. Tag zählt noch zum Jahr des Stichtags, der 32. nicht.
      (DateTime.utc(2027, 1, 2), '2.2.', vergangen, DateTime.utc(2027, 2, 2)),
      (DateTime.utc(2027, 1, 2), '3.2.', vergangen, DateTime.utc(2026, 2, 3)),
      (DateTime.utc(2026, 11, 30), '31.12.', vergangen, DateTime.utc(2026, 12, 31)),
      (DateTime.utc(2026, 11, 29), '31.12.', vergangen, DateTime.utc(2025, 12, 31)),
      (DateTime.utc(2026, 12, 20), '19.11.', kuenftig, DateTime.utc(2026, 11, 19)),
      (DateTime.utc(2026, 12, 20), '18.11.', kuenftig, DateTime.utc(2027, 11, 18)),
      (DateTime.utc(2027, 2, 1), '1.1.', kuenftig, DateTime.utc(2027, 1, 1)),
      (DateTime.utc(2027, 2, 2), '1.1.', kuenftig, DateTime.utc(2028, 1, 1)),
      // Die Uhrzeit des Stichtags zählt nicht.
      (DateTime.utc(2027, 1, 2, 23, 59), '2.2.', vergangen, DateTime.utc(2027, 2, 2)),
      (DateTime(2027, 1, 2, 23, 59), '3.2.', vergangen, DateTime.utc(2026, 2, 3)),
      // Ein getipptes Jahr gilt wörtlich, auch zweistellig.
      (DateTime.utc(2027, 1, 2), '31.12.2027', vergangen, DateTime.utc(2027, 12, 31)),
      (DateTime.utc(2027, 1, 2), '31.12.27', vergangen, DateTime.utc(2027, 12, 31)),
      (DateTime.utc(2026, 12, 20), '15.1.2026', kuenftig, DateTime.utc(2026, 1, 15)),
      (DateTime.utc(2026, 12, 20), '15.1.26', kuenftig, DateTime.utc(2026, 1, 15)),
      (DateTime.utc(2027, 1, 2), '31.12.26', frei, DateTime.utc(2026, 12, 31)),
      // Der 29.2. gilt nur im so bestimmten Jahr – auch über den Jahreswechsel.
      (DateTime.utc(2029, 1, 10), '29.2.', vergangen, DateTime.utc(2028, 2, 29)),
      (DateTime.utc(2028, 3, 15), '29.2.', vergangen, DateTime.utc(2028, 2, 29)),
      (DateTime.utc(2027, 3, 15), '29.2.', vergangen, null),
      (DateTime.utc(2028, 1, 29), '29.2.', vergangen, DateTime.utc(2028, 2, 29)),
      (DateTime.utc(2028, 1, 28), '29.2.', vergangen, null),
      (DateTime.utc(2027, 1, 29), '29.2.', vergangen, null),
      (DateTime.utc(2027, 12, 20), '29.2.', kuenftig, DateTime.utc(2028, 2, 29)),
      (DateTime.utc(2028, 12, 20), '29.2.', kuenftig, null),
      (DateTime.utc(2028, 3, 31), '29.2.', kuenftig, DateTime.utc(2028, 2, 29)),
      (DateTime.utc(2028, 4, 1), '29.2.', kuenftig, null),
      (DateTime.utc(2028, 6, 15), '29.2.', frei, DateTime.utc(2028, 2, 29)),
      (DateTime.utc(2027, 6, 15), '29.2.', frei, null),
      // Unlesbares bleibt null.
      (DateTime.utc(2027, 1, 2), '32.12.', vergangen, null),
      (DateTime.utc(2026, 12, 20), '15.13.', kuenftig, null),
    ];

    for (final (i, (stichtag, text, art, erwartet)) in faelle.indexed) {
      test('${i + 1}: am ${zeitpunktText(stichtag)} ist „$text“ (${art.name}) '
          '${erwartet == null ? 'ungültig' : datumText(erwartet)}', () {
        expect(datumAusText(text, stichtag: stichtag, art: art), erwartet);
      });
    }

    test('ohne Angabe gilt die Art frei', () {
      expect(
        datumAusText('31.12.', stichtag: DateTime.utc(2027, 1, 2)),
        datumAusText('31.12.', stichtag: DateTime.utc(2027, 1, 2), art: frei),
      );
    });
  });

  test('Fälligkeit in Worten', () {
    expect(faelligText(28), 'in 28 Tagen');
    expect(faelligText(1), 'morgen');
    expect(faelligText(0), 'heute');
    expect(faelligText(-1), 'gestern');
    expect(faelligText(-19), 'vor 19 Tagen');
  });

  test('ein Tag mit ausgeschriebenem Wochentag', () {
    expect(tagLang(DateTime.utc(2029, 1, 2)), 'Dienstag, 02.01.2029');
    expect(
      [for (var t = 21; t <= 27; t++) tagLang(DateTime.utc(2026, 12, t)).split(',').first],
      ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'],
    );
  });

  test('eine Anzahl mit Punkt als Tausendertrenner', () {
    expect(ganzzahlText(999), '999');
    expect(ganzzahlText(1000), '1.000');
    expect(ganzzahlText(1874), '1.874');
    expect(ganzzahlText(0), '0');
  });
}
