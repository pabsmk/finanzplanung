// Die bundesweiten Feiertage und der nächste Werktag.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/feiertage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Feiertage und Werktage', () {
    test('Ostersonntag', () {
      for (final tag in [
        datum(2026, 4, 5),
        datum(2027, 3, 28),
        datum(2028, 4, 16),
        datum(2029, 4, 1),
        datum(2030, 4, 21),
        datum(2031, 4, 13),
        datum(2032, 3, 28),
      ]) {
        expect(ostersonntag(tag.year), tag);
      }
    });

    test('genau die neun bundesweiten Feiertage 2027', () {
      expect(bundesweiteFeiertage(2027), {
        datum(2027, 1, 1),
        datum(2027, 3, 26),
        datum(2027, 3, 29),
        datum(2027, 5, 1),
        datum(2027, 5, 6),
        datum(2027, 5, 17),
        datum(2027, 10, 3),
        datum(2027, 12, 25),
        datum(2027, 12, 26),
      });
    });

    test('nächster Werktag', () {
      for (final (tag, erwartet) in [
        (datum(2027, 3, 26), datum(2027, 3, 30)),
        (datum(2027, 5, 1), datum(2027, 5, 3)),
        (datum(2026, 12, 25), datum(2026, 12, 28)),
        (datum(2027, 1, 1), datum(2027, 1, 4)),
        // Heiligabend 2026 und Silvester 2027 sind ein Donnerstag und ein Freitag.
        (datum(2026, 12, 24), datum(2026, 12, 24)),
        (datum(2027, 12, 31), datum(2027, 12, 31)),
        (datum(2027, 8, 1), datum(2027, 8, 2)),
        // Christi Himmelfahrt ist ein Donnerstag, regionale Feiertage zählen nicht.
        (datum(2027, 5, 6), datum(2027, 5, 7)),
        (datum(2027, 5, 27), datum(2027, 5, 27)),
        // Pfingsten 2027 und der Jahreswechsel 2028/2029.
        (datum(2027, 5, 15), datum(2027, 5, 18)),
        (datum(2028, 12, 31), datum(2029, 1, 2)),
      ]) {
        expect(naechsterWerktag(tag), erwartet);
      }
      expect(naechsterWerktag(DateTime(2027, 5, 1, 23, 30)), datum(2027, 5, 3));
    });
  });
}
