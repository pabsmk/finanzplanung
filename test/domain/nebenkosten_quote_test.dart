// Der eigene Anteil am Eigentum: als Bruch, als Text und aus zwei Eingaben.
import 'package:finanzplanung/domain/nebenkosten/quote.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Bruch, Text und Felder', () {
    for (final (quote, text, eigen, gesamt) in [
      (1 / 3, '1/3', '1', '3'),
      (0.5, '½', '1', '2'),
      (2 / 6, '1/3', '1', '3'),
      (2 / 3, '2/3', '2', '3'),
      (1 / 8, '1/8', '1', '8'),
      (0.087, '87/1.000', '87', '1.000'),
      (0.333, '333/1.000', '333', '1.000'),
      (0.35, '7/20', '7', '20'),
      (0.3333, '33,33\u00A0%', '33,33', '100'),
      (1 / 1001, '0,10\u00A0%', '0,0999', '100'),
      (0.00002, '0,002\u00A0%', '0,002', '100'),
      (0.99999, '99,999\u00A0%', '99,999', '100'),
    ]) {
      expect(quotentext(quote), text);
      expect(quotenfelder(quote), (eigen: eigen, gesamt: gesamt));
    }
  });

  test('jeder gekürzte Bruch mit einem Nenner bis 1.000 findet sich selbst', () {
    for (var n = 2; n <= 1000; n++) {
      for (var z = 1; z < n; z++) {
        if (z.gcd(n) != 1) continue;
        final bruch = quotenbruch(z / n);
        if (bruch != (zaehler: z, nenner: n)) fail('$z/$n ergibt $bruch');
      }
    }
  });

  test('ohne passenden Bruch und außerhalb von 0 bis 1 gibt es keinen', () {
    for (final quote in [
      0.3333, 1 / 1001, 0.0, -0.5, 1.5, double.nan, double.infinity, //
    ]) {
      expect(quotenbruch(quote), isNull, reason: '$quote');
    }
  });

  test('Quote aus zwei Eingaben', () {
    expect(quoteAus(50, 100), 0.5);
    expect(quotenfelder(quoteAus(50, 100)!), (eigen: '1', gesamt: '2'));
    expect(quoteAus(33.33, 100), closeTo(0.3333, 1e-15));
    expect(quoteAus(3, 3), 1);
    for (final (eigen, gesamt) in <(double?, double?)>[
      (0, 2),
      (3, 2),
      (1, 0),
      (null, 2),
      (1, null),
      (-1, 2),
      (-1, -2),
      (double.nan, 2),
      (1, double.nan),
      (1, double.infinity),
      (double.infinity, double.infinity),
    ]) {
      expect(quoteAus(eigen, gesamt), isNull, reason: '$eigen von $gesamt');
    }
  });

  test('gerechnet wird nur mit einem Anteil unter dem Ganzen', () {
    for (final quote in [0.5, 1 / 3, 0.9999]) {
      expect(geltendeQuote(quote), quote);
    }
    for (final quote in [null, 0.0, -0.5, 1.0, 1 - 1e-12, 1.5, double.nan, double.infinity]) {
      expect(geltendeQuote(quote), isNull, reason: '$quote');
    }
  });
}
