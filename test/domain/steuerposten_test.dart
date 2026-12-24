// Der einmalige Posten zu einem Steuerbescheid: Name und Quelle, ähnliche
// Posten im Plan und die Frage, ob ein Posten die Nachzahlung abdeckt.
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/steuer/steuerposten.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  group('Name und Quelle', () {
    test('Nachzahlung und Erstattung nach dem Vorzeichen', () {
      expect(steuerpostenname(steuerjahr: 2026, ergebnis: -450), 'Steuernachzahlung 2026');
      expect(steuerpostenname(steuerjahr: 2026, ergebnis: -0.01), 'Steuernachzahlung 2026');
      expect(steuerpostenname(steuerjahr: 2025, ergebnis: 450), 'Steuererstattung 2025');
    });

    test('das Ergebnis in Worten, auf den Cent und ohne Vorzeichen', () {
      expect(ergebnistext(812.4), 'Erstattung ${euro(812.4)}');
      expect(ergebnistext(-120), 'Nachzahlung ${euro(120)}');
      expect(ergebnistext(0.01), 'Erstattung ${euro(0.01)}');
      for (final nichts in [0.0, 0.004, -0.004]) {
        expect(ergebnistext(nichts), 'weder Erstattung noch Nachzahlung');
      }
    });

    test('der Name der Person steht nur da, wenn einer übergeben wird', () {
      expect(
        steuerpostenname(steuerjahr: 2026, ergebnis: -450, name: 'Petra'),
        'Steuernachzahlung 2026 – Petra',
      );
      expect(
        steuerpostenname(steuerjahr: 2026, ergebnis: 450, name: 'Markus'),
        'Steuererstattung 2026 – Markus',
      );
    });

    test('die Quelle nennt das Datum des Bescheids', () {
      expect(steuerpostenquelle(tag(2027, 5, 5)), 'Steuerbescheid vom 05.05.2027');
    });

    test('an der Quelle ist zu erkennen, dass die App den Posten angelegt hat', () {
      for (final vom in [tag(2025, 1, 1), tag(2027, 5, 5), tag(2030, 12, 31)]) {
        expect(vomBescheidAngelegt(steuerpostenquelle(vom)), isTrue, reason: '$vom');
      }
      for (final quelle in [
        null,
        '',
        'Schätzung',
        'Steuerbescheid',
        'Steuerbescheid 2026',
        'steuerbescheid vom 05.05.2027',
        'laut Steuerbescheid vom 05.05.2027',
      ]) {
        expect(vomBescheidAngelegt(quelle), isFalse, reason: '$quelle');
      }
    });
  });

  group('aehnlicherSteuerposten', () {
    bool aehnlich(
      String name,
      double betrag, {
      DateTime? faelligAm,
      double ergebnis = -450,
      DateTime? bescheidVom,
    }) =>
        aehnlicherSteuerposten(
          steuerjahr: 2026,
          bescheidVom: bescheidVom ?? tag(2027, 5, 5),
          ergebnis: ergebnis,
          postenname: name,
          betrag: betrag,
          faelligAm: faelligAm,
        );

    test('der Name mit „steuer“ und dem Steuerjahr genügt, auch ohne Fälligkeit', () {
      expect(aehnlich('Einkommensteuer 2026', -300), isTrue);
      expect(aehnlich('STEUER 2026', -300), isTrue);
      expect(aehnlich('Steuernachzahlung 2026 – Petra', -300, faelligAm: tag(2026, 1, 1)), isTrue);
    });

    test('ohne beide Angaben im Namen und mit anderem Betrag nicht', () {
      final faellig = tag(2027, 6, 10);

      expect(aehnlich('Kfz-Steuer', -180, faelligAm: faellig), isFalse);
      expect(aehnlich('Einkommensteuer 2025', -300, faelligAm: faellig), isFalse);
      expect(aehnlich('Nebenkosten 2026', -300, faelligAm: faellig), isFalse);
    });

    test('derselbe Betrag auf den Cent zählt ab dem Jahr des Bescheids', () {
      expect(aehnlich('Finanzamt', -450, faelligAm: tag(2027, 1, 1)), isTrue);
      expect(aehnlich('Finanzamt', -450.001, faelligAm: tag(2028, 3, 1)), isTrue);
      expect(aehnlich('Finanzamt', -450, faelligAm: tag(2026, 12, 31)), isFalse);
      expect(aehnlich('Finanzamt', -450), isFalse);
      expect(aehnlich('Finanzamt', -450.01, faelligAm: tag(2027, 6, 10)), isFalse);
    });

    test('bei einem späten Bescheid zählt sein Jahr, nicht das Jahr nach dem Steuerjahr', () {
      final bescheidVom = tag(2028, 1, 10);

      expect(
        aehnlich('Finanzamt', -450, faelligAm: tag(2027, 12, 1), bescheidVom: bescheidVom),
        isFalse,
      );
      expect(
        aehnlich('Finanzamt', -450, faelligAm: tag(2028, 1, 1), bescheidVom: bescheidVom),
        isTrue,
      );
    });

    test('das Vorzeichen muss stimmen, beim Betrag wie beim Namen', () {
      final faellig = tag(2027, 6, 10);

      expect(aehnlich('Finanzamt', 450, faelligAm: faellig), isFalse);
      expect(aehnlich('Steuererstattung 2026', 450, faelligAm: faellig), isFalse);
      expect(aehnlich('Steuererstattung 2026', 450, faelligAm: faellig, ergebnis: 300), isTrue);
      expect(aehnlich('Einkommensteuer 2026', -450, faelligAm: faellig, ergebnis: 300), isFalse);
    });

    test('ein beschädigter Betrag ist keinem Ergebnis ähnlich', () {
      for (final kaputt in [double.negativeInfinity, double.nan, -1e307]) {
        expect(
          aehnlich('Steuernachzahlung 2026', kaputt, faelligAm: tag(2027, 6, 10)),
          isFalse,
          reason: '$kaputt',
        );
      }
    });

    test('zu einem Ergebnis von 0 gibt es keinen ähnlichen Posten', () {
      expect(aehnlich('Steuer 2026', 0, faelligAm: tag(2027, 6, 10), ergebnis: 0), isFalse);
    });
  });

  group('postenDecktNachzahlung', () {
    bool deckt({
      double ergebnis = -450,
      double betrag = -450,
      double? istBetrag,
      DateTime? bezahltAm,
      required DateTime? faelligAm,
      bool beruecksichtigen = true,
      bool frueher = false,
    }) =>
        postenDecktNachzahlung(
          ergebnis: ergebnis,
          zahltag: tag(2027, 6, 10),
          betrag: betrag,
          istBetrag: istBetrag,
          bezahltAm: bezahltAm,
          faelligAm: faelligAm,
          beruecksichtigen: beruecksichtigen,
          frueher: frueher,
        );
    final zahltag = tag(2027, 6, 10);

    test('unbezahlt: fällig spätestens am Zahltag', () {
      expect(deckt(faelligAm: zahltag), isTrue);
      expect(deckt(faelligAm: tag(2027, 6, 9)), isTrue);
      expect(deckt(faelligAm: tag(2027, 6, 11)), isFalse);
      expect(deckt(faelligAm: tag(2027, 6, 30)), isFalse);
      expect(deckt(faelligAm: null), isFalse);
      expect(deckt(faelligAm: DateTime.utc(2027, 6, 10, 23, 59)), isTrue);
    });

    test('unbezahlt: derselbe Betrag samt Vorzeichen auf den Cent', () {
      expect(deckt(faelligAm: zahltag, betrag: -450.001), isTrue);
      expect(deckt(faelligAm: zahltag, betrag: -449.99), isFalse);
      expect(deckt(faelligAm: zahltag, betrag: -450.01), isFalse);
      expect(deckt(faelligAm: zahltag, betrag: 450), isFalse);
    });

    test('unbezahlt: im Plan berücksichtigt und nicht als früher erledigt', () {
      expect(deckt(faelligAm: zahltag, beruecksichtigen: false), isFalse);
      expect(deckt(faelligAm: zahltag, frueher: true), isFalse);
    });

    test('ein tatsächlicher Betrag ohne Zahltag zählt nicht', () {
      expect(deckt(faelligAm: zahltag, betrag: -300, istBetrag: -450), isFalse);
      expect(deckt(faelligAm: zahltag, istBetrag: -300), isTrue);
    });

    test('bezahlt: mindestens so viel wie die Nachzahlung', () {
      final bezahlt = tag(2027, 6, 1);

      expect(deckt(faelligAm: zahltag, bezahltAm: bezahlt), isTrue);
      expect(deckt(faelligAm: zahltag, bezahltAm: bezahlt, betrag: -500), isTrue);
      expect(deckt(faelligAm: zahltag, bezahltAm: bezahlt, betrag: -449.99), isFalse);
      expect(deckt(faelligAm: zahltag, bezahltAm: bezahlt, betrag: 450), isFalse);
      expect(deckt(faelligAm: zahltag, bezahltAm: bezahlt, ergebnis: -900), isFalse);
    });

    test('bezahlt: der tatsächliche Betrag geht dem geplanten vor', () {
      final bezahlt = tag(2027, 6, 1);

      expect(
        deckt(faelligAm: zahltag, bezahltAm: bezahlt, istBetrag: -900, ergebnis: -900),
        isTrue,
      );
      expect(deckt(faelligAm: zahltag, bezahltAm: bezahlt, istBetrag: -400), isFalse);
    });

    test('bezahlt: Fälligkeit und Plan spielen keine Rolle mehr', () {
      final bezahlt = tag(2027, 7, 1);

      expect(deckt(faelligAm: null, bezahltAm: bezahlt), isTrue);
      expect(deckt(faelligAm: tag(2027, 6, 30), bezahltAm: bezahlt), isTrue);
      expect(deckt(faelligAm: zahltag, bezahltAm: bezahlt, beruecksichtigen: false), isTrue);
    });

    test('ein beschädigter Betrag deckt nichts', () {
      for (final kaputt in [double.negativeInfinity, double.nan, -1e307]) {
        expect(deckt(faelligAm: zahltag, betrag: kaputt), isFalse, reason: '$kaputt');
        expect(
          deckt(faelligAm: zahltag, istBetrag: kaputt, bezahltAm: tag(2027, 6, 1)),
          isFalse,
          reason: '$kaputt bezahlt',
        );
      }
    });

    test('ohne Nachzahlung gibt es nichts zu decken', () {
      for (final ergebnis in [0.0, 450.0]) {
        expect(
          deckt(faelligAm: zahltag, ergebnis: ergebnis, betrag: ergebnis),
          isFalse,
          reason: '$ergebnis',
        );
        expect(
          deckt(
            faelligAm: zahltag,
            ergebnis: ergebnis,
            betrag: ergebnis,
            bezahltAm: tag(2027, 6, 1),
          ),
          isFalse,
          reason: '$ergebnis bezahlt',
        );
      }
    });
  });
}
