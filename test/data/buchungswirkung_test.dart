import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/data/seed/listen.dart' as listen;
import 'package:finanzplanung/data/zahlungen_repository.dart' show kontobewegungAusZahlung;
import 'package:finanzplanung/domain/haushaltsbuch/istsummen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final tag = DateTime.utc(2026, 11, 14);

  BuchungZeile zeile(String typ, double betrag, {int id = 1, String kategorie = 'Sonstiges'}) =>
      BuchungZeile(
        id: id,
        datum: tag,
        beschreibung: 'Beispiel $id',
        kategorie: kategorie,
        typ: typ,
        betrag: betrag,
      );

  // So bildeten die Anbieter eine Buchung, bevor es weitere Typen gab.
  Buchung alterAusdruck(BuchungZeile b) =>
      (datum: b.datum, einnahme: b.typ == 'Einnahme', betrag: b.betrag);

  group('Wirkung eines Typs', () {
    test('jede bekannte Konstante hat ihre Wirkung', () {
      expect(buchungswirkung(buchungstypEinnahme), Buchungswirkung.einnahme);
      expect(buchungswirkung(buchungstypAusgabe), Buchungswirkung.ausgabe);
      expect(buchungswirkung(buchungstypErstattung), Buchungswirkung.erstattung);
      expect(buchungswirkung(buchungstypUmbuchungAbgang), Buchungswirkung.neutral);
      expect(buchungswirkung(buchungstypUmbuchungZugang), Buchungswirkung.neutral);
    });

    test('verglichen wird genau: alles andere ist unbekannt', () {
      for (final typ in ['Bonus', 'ausgabe', 'Ausgabe ', '']) {
        expect(buchungswirkung(typ), Buchungswirkung.unbekannt, reason: '"$typ"');
      }
    });

    test('Faktor in den Ausgaben und Ausgabenseite', () {
      expect(Buchungswirkung.ausgabe.ausgabenfaktor, 1);
      expect(Buchungswirkung.unbekannt.ausgabenfaktor, 1);
      expect(Buchungswirkung.erstattung.ausgabenfaktor, -1);
      expect(Buchungswirkung.einnahme.ausgabenfaktor, 0);
      expect(Buchungswirkung.neutral.ausgabenfaktor, 0);

      expect(
        [for (final w in Buchungswirkung.values) if (w.zaehltInAusgaben) w],
        [Buchungswirkung.ausgabe, Buchungswirkung.erstattung, Buchungswirkung.unbekannt],
      );
    });
  });

  group('Typen und Kategorie', () {
    test('die App kennt fünf Typen in der Reihenfolge der Typauswahl', () {
      expect(bekannteBuchungstypen, [
        'Ausgabe',
        'Einnahme',
        'Erstattung',
        'Umbuchung (Abgang)',
        'Umbuchung (Zugang)',
      ]);
      expect(
        [
          for (final t in bekannteBuchungstypen)
            if (buchungswirkung(t) == Buchungswirkung.neutral) t,
        ],
        [buchungstypUmbuchungAbgang, buchungstypUmbuchungZugang],
      );
      expect(buchungskategorieUmbuchung, 'Umbuchung');
    });

    test('die feste Liste der Buchungstypen führt weiter nur die Typen der Mappe', () {
      expect(listen.buchungstypen, ['Einnahme', 'Ausgabe']);
    });
  });

  group('Buchung im Ist', () {
    test('Einnahme zählt mit ihrem Betrag in den Einnahmen', () {
      final b = zeile(buchungstypEinnahme, 100);
      expect(istbuchung(b), (datum: tag, einnahme: true, betrag: 100.0));
      expect(istbuchung(b), alterAusdruck(b));
    });

    test('Ausgabe ergibt denselben Datensatz wie bisher', () {
      final b = zeile(buchungstypAusgabe, 86.40);
      expect(istbuchung(b), (datum: tag, einnahme: false, betrag: 86.4));
      expect(istbuchung(b), alterAusdruck(b));
    });

    test('Erstattung geht mit minus ihrem Betrag in die Ausgaben', () {
      expect(
        istbuchung(zeile(buchungstypErstattung, 59.95)),
        (datum: tag, einnahme: false, betrag: -59.95),
      );
    });

    test('Umbuchungen gehen nicht ins Ist', () {
      expect(istbuchung(zeile(buchungstypUmbuchungAbgang, 500)), isNull);
      expect(istbuchung(zeile(buchungstypUmbuchungZugang, 200)), isNull);
    });

    test('ein unbekannter Typ zählt wie bisher als Ausgabe', () {
      final b = zeile('Bonus', 15);
      expect(istbuchung(b), (datum: tag, einnahme: false, betrag: 15.0));
      expect(istbuchung(b), alterAusdruck(b));
    });

    test('Summen über alle Typen: Erstattungen mindern, Umbuchungen zählen nicht', () {
      final buchungen = [
        zeile(buchungstypEinnahme, 3850.00, id: 1, kategorie: 'Gehalt'),
        zeile(buchungstypEinnahme, 255.00, id: 2),
        zeile(buchungstypAusgabe, 86.40, id: 3, kategorie: 'Lebensmittel'),
        zeile(buchungstypAusgabe, 129.90, id: 4, kategorie: 'Freizeit & Urlaub'),
        zeile(buchungstypAusgabe, 62.00, id: 5, kategorie: 'Mobilität'),
        zeile(buchungstypAusgabe, 1100.00, id: 6, kategorie: 'Wohnen'),
        zeile(buchungstypErstattung, 59.95, id: 7, kategorie: 'Freizeit & Urlaub'),
        zeile(buchungstypErstattung, 3.10, id: 8, kategorie: 'Lebensmittel'),
        zeile(buchungstypUmbuchungAbgang, 500.00, id: 9, kategorie: buchungskategorieUmbuchung),
        zeile(buchungstypUmbuchungZugang, 200.00, id: 10, kategorie: buchungskategorieUmbuchung),
      ];

      final summe = istSumme([for (final b in buchungen) ?istbuchung(b)]);

      expect(summe.einnahmen, closeTo(4105.00, 0.001));
      expect(summe.ausgaben, closeTo(1315.25, 0.001));
      expect(summe.saldo, closeTo(2789.75, 0.001));
    });
  });

  group('Bewegung auf dem Konto', () {
    test('Einnahme, Erstattung und Zugang kommen aufs Konto, alles andere geht ab', () {
      expect(kontovorzeichen(buchungstypEinnahme), 1);
      expect(kontovorzeichen(buchungstypErstattung), 1);
      expect(kontovorzeichen(buchungstypUmbuchungZugang), 1);
      expect(kontovorzeichen(buchungstypAusgabe), -1);
      expect(kontovorzeichen(buchungstypUmbuchungAbgang), -1);
    });

    test('verglichen wird genau: ein abweichender Typtext geht ab', () {
      expect(kontovorzeichen('einnahme'), -1);
      expect(kontovorzeichen('Ausgabe '), -1);
      expect(kontovorzeichen('Bonus'), -1);
      expect(kontovorzeichen(''), -1);
    });

    test('eine Buchung als Bewegung trägt ihren Betrag mit dem Vorzeichen ihres Typs', () {
      expect(
        kontobewegungAusBuchung(zeile(buchungstypEinnahme, 255, id: 3)),
        (id: 3, zahlung: false, datum: tag, betrag: 255.0),
      );
      expect(
        kontobewegungAusBuchung(zeile(buchungstypUmbuchungAbgang, 500, id: 4)),
        (id: 4, zahlung: false, datum: tag, betrag: -500.0),
      );
      expect(kontobewegungAusBuchung(zeile('Bonus', 15, id: 5)).betrag, closeTo(-15, 0.001));
    });

    test('eine Zahlung geht ab, außer sie ist ein Eingang', () {
      ZahlungZeile zahlung(int id, double betrag, bool? zufluss) => ZahlungZeile(
            id: id,
            datum: tag,
            zahlungsart: 'Vertragszahlung',
            zuordnung: 'Strom',
            betrag: betrag,
            notiz: '',
            gezahltVon: 'Gemeinsam',
            zufluss: zufluss,
          );
      expect(
        kontobewegungAusZahlung(zahlung(7, 82.5, null)),
        (id: 7, zahlung: true, datum: tag, betrag: -82.5),
      );
      expect(
        kontobewegungAusZahlung(zahlung(8, 40, true)),
        (id: 8, zahlung: true, datum: tag, betrag: 40.0),
      );
      expect(kontobewegungAusZahlung(zahlung(9, 40, false)).betrag, closeTo(-40, 0.001));
    });
  });
}
