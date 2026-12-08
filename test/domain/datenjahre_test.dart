import 'package:finanzplanung/domain/haushaltsbuch/datenjahre.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ohne Buchungen und Zahlungen gibt es kein erstes Jahr', () {
    expect(erstesDatenjahr(const [], const []), isNull);
  });

  test('nur Buchungen: das kleinste Jahr unter ihnen', () {
    expect(erstesDatenjahr([DateTime.utc(2026, 3, 5), DateTime.utc(2024, 12, 31)], const []), 2024);
  });

  test('nur Zahlungen: das kleinste Jahr unter ihnen', () {
    expect(erstesDatenjahr(const [], [DateTime.utc(2023, 7, 1)]), 2023);
  });

  test('Buchungen und Zahlungen zählen gemeinsam', () {
    expect(erstesDatenjahr([DateTime.utc(2025, 4, 10)], [DateTime.utc(2022, 9, 15)]), 2022);
  });

  test('ein Jahr nach dem Planjahr wird nicht begrenzt', () {
    expect(erstesDatenjahr([DateTime.utc(2030, 6, 1)], const []), 2030);
  });

  test('die Reihenfolge der Tage spielt keine Rolle', () {
    final buchungen = [
      DateTime.utc(2026, 3, 5),
      DateTime.utc(2024, 12, 31),
      DateTime.utc(2025, 1, 1),
    ];
    final zahlungen = [DateTime.utc(2027, 2, 1), DateTime.utc(2024, 1, 1)];
    final erwartet = erstesDatenjahr(buchungen, zahlungen);
    expect(erwartet, 2024);
    expect(erstesDatenjahr(buchungen.reversed, zahlungen.reversed), erwartet);
    expect(erstesDatenjahr(zahlungen, buchungen), erwartet);
  });
}
