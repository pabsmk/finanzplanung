import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/posten/einnahmencheck.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final stichtag = datum(2026, 12, 3);

  GeplanteEinnahme einnahme(
    int id,
    String kategorie,
    double betrag, {
    int? zahlungen = 12,
    DateTime? beginn,
    DateTime? ende,
  }) =>
      (
        id: id,
        kategorie: kategorie,
        betrag: betrag,
        zahlungenProJahr: zahlungen,
        beginn: beginn,
        ende: ende,
      );

  Einnahmebuchung buchung(DateTime tag, String kategorie, double betrag) =>
      (datum: tag, kategorie: kategorie, betrag: betrag);

  Map<int, Eingang> abgleich(List<GeplanteEinnahme> plan, List<Einnahmebuchung> buchungen) =>
      gleicheEinnahmenAb(einnahmen: plan, buchungen: buchungen, stichtag: stichtag);

  group('Abgleich der Einnahmen mit dem Haushaltsbuch', () {
    test('ein Eingang wie geplant', () {
      final ergebnis = abgleich(
        [einnahme(1, 'Gehalt', 3250)],
        [buchung(datum(2026, 11, 2), 'Gehalt', 3250)],
      );
      expect(ergebnis[1]!.monat, datum(2026, 11, 1));
      expect(ergebnis[1]!.betrag, 3250);
      expect(ergebnis[1]!.abweichung, 0);
      expect(ergebnis[1]!.abweichend, isFalse);
    });

    test('eine Rentenanpassung fällt als Abweichung auf', () {
      final ergebnis = abgleich(
        [einnahme(8, 'Rente', 1086.86, beginn: datum(2025, 6, 1))],
        [
          buchung(datum(2026, 10, 30), 'Rente', 1127.51),
          buchung(datum(2026, 11, 30), 'Rente', 1127.51),
        ],
      );
      final eingang = ergebnis[8]!;
      expect(eingang.monat, datum(2026, 11, 1));
      expect(eingang.abweichung, 40.65);
      expect(eingang.abweichend, isTrue);
    });

    test('Abweichungen unter einem Euro gelten als wie geplant', () {
      final ergebnis = abgleich(
        [einnahme(1, 'Rente', 1000)],
        [buchung(datum(2026, 11, 30), 'Rente', 1000.99)],
      );
      expect(ergebnis[1]!.abweichung, 0.99);
      expect(ergebnis[1]!.abweichend, isFalse);
      final ab = abgleich(
        [einnahme(1, 'Rente', 1000)],
        [buchung(datum(2026, 11, 30), 'Rente', 999)],
      );
      expect(ab[1]!.abweichung, -1);
      expect(ab[1]!.abweichend, isTrue);
    });

    test('mehrere Einnahmen einer Kategorie bekommen den nächstliegenden Betrag', () {
      final ergebnis = abgleich(
        [einnahme(1, 'Gehalt', 3250), einnahme(2, 'Gehalt', 1850)],
        [
          buchung(datum(2026, 11, 2), 'Gehalt', 1900),
          buchung(datum(2026, 11, 2), 'Gehalt', 3250),
        ],
      );
      expect(ergebnis[1]!.betrag, 3250);
      expect(ergebnis[1]!.abweichend, isFalse);
      expect(ergebnis[2]!.betrag, 1900);
      expect(ergebnis[2]!.abweichung, 50);
    });

    test('eine Sonderzahlung in derselben Kategorie ist kein Eingang des Gehalts', () {
      // Am Stichtag ist im Dezember erst das Weihnachtsgeld gebucht.
      final ergebnis = abgleich(
        [einnahme(1, 'Gehalt', 3250), einnahme(2, 'Gehalt', 1850)],
        [
          buchung(datum(2026, 12, 1), 'Gehalt', 1400),
          buchung(datum(2026, 11, 2), 'Gehalt', 3250),
          buchung(datum(2026, 11, 2), 'Gehalt', 1850),
        ],
      );
      // 1.400 € weichen von 1.850 € um weniger als ein Viertel ab …
      expect(ergebnis[2]!.monat, datum(2026, 12, 1));
      expect(ergebnis[2]!.abweichung, -450);
      // … von 3.250 € aber nicht: Dieses Gehalt wird mit dem November verglichen.
      expect(ergebnis[1]!.monat, datum(2026, 11, 1));
      expect(ergebnis[1]!.abweichend, isFalse);

      // Eine Zahlung, die zu keinem Plan passt, bleibt ganz außen vor.
      final bonus = abgleich(
        [einnahme(1, 'Gehalt', 3250)],
        [buchung(datum(2026, 12, 1), 'Gehalt', 500)],
      );
      expect(bonus, isEmpty);
    });

    test('geprüft werden nur monatliche Einnahmen, die am Stichtag laufen', () {
      final ergebnis = abgleich(
        [
          einnahme(1, 'Gehalt', 1400, zahlungen: 1),
          einnahme(2, 'Nebeneinkommen', 450, ende: datum(2026, 6, 30)),
          einnahme(3, 'Rente', 1200, beginn: datum(2027, 1, 1)),
          einnahme(4, 'Sonstiges', 100, zahlungen: null),
        ],
        [
          buchung(datum(2026, 11, 20), 'Gehalt', 1400),
          buchung(datum(2026, 11, 20), 'Nebeneinkommen', 450),
          buchung(datum(2026, 11, 20), 'Rente', 1200),
          buchung(datum(2026, 11, 20), 'Sonstiges', 100),
        ],
      );
      expect(ergebnis, isEmpty);
    });

    test('ohne Buchung in den letzten drei Monaten gibt es nichts zu vergleichen', () {
      final plan = [einnahme(1, 'Rente', 1000)];
      expect(abgleich(plan, [buchung(datum(2026, 9, 30), 'Rente', 1050)]), isEmpty);
      expect(abgleich(plan, [buchung(datum(2026, 10, 30), 'Rente', 1050)])[1]!.abweichung, 50);
      // Buchungen nach dem Stichtag und anderer Kategorien zählen nicht.
      expect(abgleich(plan, [buchung(datum(2026, 12, 30), 'Rente', 1050)]), isEmpty);
      expect(abgleich(plan, [buchung(datum(2026, 11, 30), 'Gehalt', 1000)]), isEmpty);
    });

    test('eine neue Einnahme wird erst ab ihrem Beginn verglichen', () {
      // Der Betrag wurde zum 01.12. angepasst; der Dezember ist noch nicht gebucht.
      final ergebnis = abgleich(
        [einnahme(9, 'Rente', 1127.51, beginn: datum(2026, 12, 1))],
        [buchung(datum(2026, 11, 30), 'Rente', 1086.86)],
      );
      expect(ergebnis, isEmpty);
    });
  });
}
