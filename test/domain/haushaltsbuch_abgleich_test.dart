// Abgleich der Ist-Summen mit den Ist-Zeilen im Jahresplan der Original-Finanzmappe.
import 'package:finanzplanung/domain/haushaltsbuch/istsummen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final jahresplan = mappe.bereich('jahresplan') as Map<String, dynamic>;
  final buchungen = <Buchung>[
    for (final z in mappe.zeilen('tblBuchungen'))
      (
        datum: datumAus(z['Datum'])!,
        einnahme: z['Typ'] == 'Einnahme',
        betrag: (z['Betrag'] as num).toDouble(),
      ),
  ];
  final zahlungen = [
    for (final z in mappe.zeilen('tblZahlungen'))
      (datum: datumAus(z['Datum'])!, betrag: (z['Betrag'] as num).toDouble()),
  ];
  List<double> soll(String zeile) =>
      [for (final wert in jahresplan[zeile]['monate'] as List) (wert as num).toDouble()];

  test('Ist-Einnahmen, Ist-Ausgaben und Ist-Saldo je Monat des Planjahres', () {
    for (var m = 1; m <= 12; m++) {
      final monat = DateTime.utc(mappe.planjahr, m);
      final ist = istSumme(
        buchungen.where((b) => imMonat(b.datum, monat)),
        // Der Jahresplan zählt Zahlungen auf Verträge und Kredite zu den Ist-Ausgaben.
        weitereAusgaben: zahlungen.where((z) => imMonat(z.datum, monat)).map((z) => z.betrag),
      );
      expect(ist.einnahmen, closeTo(soll('istEinnahmen')[m - 1], 1e-6), reason: 'Monat $m');
      expect(ist.ausgaben, closeTo(soll('istAusgaben')[m - 1], 1e-6), reason: 'Monat $m');
      expect(ist.saldo, closeTo(soll('istSaldo')[m - 1], 1e-6), reason: 'Monat $m');
    }
  });

  test('ohne Zahlungen bleiben die reinen Buchungen des Haushaltsbuchs', () {
    final november =
        istSumme(buchungen.where((b) => imMonat(b.datum, DateTime.utc(2026, 11, 15))));
    expect(november.einnahmen, closeTo(5359, 1e-9));
    expect(november.ausgaben, closeTo(2636.55, 1e-9));
    expect(november.saldo, closeTo(2722.45, 1e-9));
  });

  test('der Monat richtet sich nach Jahr und Monat, nicht nach dem Tag', () {
    expect(imMonat(DateTime.utc(2026, 11, 30), DateTime.utc(2026, 11, 1)), isTrue);
    expect(imMonat(DateTime.utc(2026, 12, 1), DateTime.utc(2026, 11, 30)), isFalse);
    expect(imMonat(DateTime.utc(2025, 11, 15), DateTime.utc(2026, 11, 15)), isFalse);
  });

  test('ohne Buchungen sind alle Summen null', () {
    final leer = istSumme(const []);
    expect((leer.einnahmen, leer.ausgaben, leer.saldo), (0, 0, 0));
  });
}
