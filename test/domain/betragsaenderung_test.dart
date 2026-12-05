import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/posten/betragsaenderung.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Betragsänderung ab einem Monat', () {
    test('der neue Betrag gilt ab dem Monatsersten, der alte bis zum Tag davor', () {
      final teile = teileZeitraum(ab: datum(2026, 7, 1));
      expect(teile.endeBisher, datum(2026, 6, 30));
      expect(teile.beginnNeu, datum(2026, 7, 1));
      expect(teile.endeNeu, isNull);

      // Ein Tag mitten im Monat zählt wie der Monatserste.
      final mitte = teileZeitraum(ende: datum(2027, 12, 31), ab: datum(2026, 7, 15));
      expect(mitte.endeBisher, datum(2026, 6, 30));
      expect(mitte.beginnNeu, datum(2026, 7, 1));
      expect(mitte.endeNeu, datum(2027, 12, 31));
    });

    test('kein Monat zählt doppelt und keiner fehlt', () {
      final teile = teileZeitraum(ab: datum(2026, 7, 20));
      for (var monat = 1; monat <= 12; monat++) {
        final tag = datum(2026, monat, 1);
        final alt = aktivImMonat(beginn: datum(2025, 6, 1), ende: teile.endeBisher, monat: tag);
        final neu = aktivImMonat(beginn: teile.beginnNeu, ende: teile.endeNeu, monat: tag);
        expect(alt != neu, isTrue, reason: 'Monat $monat');
        expect(neu, monat >= 7, reason: 'Monat $monat');
      }
    });

    test('Vorgabe ist der Erste des Folgemonats', () {
      expect(naechsterAenderungstag(datum(2026, 12, 3)), datum(2027, 1, 1));
      expect(naechsterAenderungstag(datum(2026, 6, 30)), datum(2026, 7, 1));
    });

    test('prüft Beginn und Ende des Postens', () {
      expect(pruefeBetragsaenderung(ab: datum(2026, 7, 1)), isNull);
      expect(
        pruefeBetragsaenderung(beginn: datum(2025, 6, 1), ab: datum(2026, 7, 1)),
        isNull,
      );
      // Am Beginn selbst genügt es, den Betrag zu bearbeiten.
      expect(
        pruefeBetragsaenderung(beginn: datum(2026, 7, 1), ab: datum(2026, 7, 31)),
        Aenderungshindernis.nichtNachBeginn,
      );
      expect(
        pruefeBetragsaenderung(beginn: datum(2026, 9, 1), ab: datum(2026, 7, 1)),
        Aenderungshindernis.nichtNachBeginn,
      );
      expect(
        pruefeBetragsaenderung(ende: datum(2026, 6, 30), ab: datum(2026, 7, 1)),
        Aenderungshindernis.nachEnde,
      );
      // Im letzten Monat des Postens ist die Änderung noch möglich.
      expect(pruefeBetragsaenderung(ende: datum(2026, 7, 31), ab: datum(2026, 7, 1)), isNull);
    });
  });
}
