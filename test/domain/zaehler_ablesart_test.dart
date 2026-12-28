// Ablesart: die Schlüssel der Datenbank und die Texte der Auswahl.
import 'package:finanzplanung/domain/zaehler/ablesart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Schlüssel, Bezeichnung und Zusatz, in der Reihenfolge der Auswahl', () {
    expect([for (final a in Ablesart.values) (a.schluessel, a.bezeichnung, a.kurz)], [
      ('selbst', 'Selbst abgelesen', ''),
      ('versorger', 'Vom Versorger', 'vom Versorger'),
      ('geschaetzt', 'Geschätzt', 'geschätzt'),
    ]);
  });

  test('jeder Schlüssel führt zurück zu seiner Art', () {
    for (final a in Ablesart.values) {
      expect(Ablesart.aus(a.schluessel), a);
    }
  });

  test('leer oder unbekannt: keine Angabe', () {
    expect(Ablesart.aus(null), isNull);
    expect(Ablesart.aus(''), isNull);
    expect(Ablesart.aus('funk'), isNull);
    expect(Ablesart.aus('Selbst'), isNull);
    // Die Bezeichnung ist kein Schlüssel.
    expect(Ablesart.aus('Geschätzt'), isNull);
  });
}
