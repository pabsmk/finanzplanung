import 'package:finanzplanung/data/seed/wohngeldtabellen.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeldstand.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('die Jahre kommen aus dem Stand der Tabellen', () {
    expect(wohngeldtabellenStand, '2025/2026');
    expect(wohngeldtabellenJahre, (von: 2025, bis: 2026));
    expect(wohngeldtabellenGelten(2025), isTrue);
    expect(wohngeldtabellenGelten(2026), isTrue);
    expect(wohngeldtabellenGelten(2027), isFalse);
    expect(wohngeldtabellenGelten(2024), isFalse);
  });

  test('ein Stand in beliebiger Reihenfolge und mit einem Jahr', () {
    expect(wohngeldtabellenGelten(2027, stand: '2027/2025'), isTrue);
    expect(wohngeldtabellenGelten(2028, stand: 'Stand 2027'), isFalse);
    expect(wohngeldtabellenGelten(2027, stand: 'Stand 2027'), isTrue);
  });

  test('ohne Jahreszahl im Stand gilt jedes Jahr', () {
    expect(wohngeldtabellenGelten(2027, stand: 'aktuell'), isTrue);
    expect(wohngeldtabellenGelten(1990, stand: ''), isTrue);
  });
}
