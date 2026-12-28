// Wann der Hinweis zum Strompreis 2027 erscheint und wie er lautet.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/zaehler/stromhinweis.dart';
import 'package:flutter_test/flutter_test.dart';

bool braucht({
  String medium = 'Strom',
  bool istVorrat = false,
  bool istAbgeschlossen = false,
  List<DateTime>? preisstaendeAb,
  DateTime? stichtag,
}) =>
    brauchtStromhinweis(
      medium: medium,
      istVorrat: istVorrat,
      istAbgeschlossen: istAbgeschlossen,
      preisstaendeAb: preisstaendeAb ?? [datum(2026, 1, 1)],
      stichtag: stichtag ?? datum(2026, 12, 3),
    );

void main() {
  test('ein laufender Stromzähler mit Preisstand', () {
    expect(braucht(), isTrue);
  });

  test('nur beim Medium „Strom“', () {
    for (final medium in ['Gas', 'strom', 'Wasser', 'Sonstiges', '']) {
      expect(braucht(medium: medium), isFalse, reason: medium);
    }
  });

  test('nicht bei Vorrat, abgeschlossen oder ohne Preisstand', () {
    expect(braucht(istVorrat: true), isFalse);
    expect(braucht(istAbgeschlossen: true), isFalse);
    expect(braucht(preisstaendeAb: const []), isFalse);
  });

  test('bis zum letzten Tag des Jahres 2027', () {
    expect(braucht(stichtag: datum(2027, 12, 31)), isTrue);
    expect(braucht(stichtag: datum(2028, 1, 1)), isFalse);
  });

  test('ein Preisstand, der 2027 beginnt, erledigt ihn', () {
    bool mit(DateTime ab) => braucht(preisstaendeAb: [datum(2026, 1, 1), ab]);
    expect(mit(datum(2026, 12, 31)), isTrue);
    expect(mit(datum(2027, 1, 1)), isFalse);
    expect(mit(datum(2027, 7, 1)), isFalse);
    expect(mit(datum(2027, 12, 31)), isFalse);
    expect(mit(datum(2028, 1, 1)), isTrue);
  });

  test('der Wortlaut, ohne Betrag', () {
    expect(
      stromhinweisText,
      'Für 2027 gilt ein niedrigerer Stromsteuersatz, befristet auf dieses Jahr. '
      'Andere Preisbestandteile können sich gleichzeitig ändern, deshalb trägst du den neuen '
      'Arbeitspreis selbst ein.',
    );
  });
}
