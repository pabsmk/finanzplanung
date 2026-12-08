import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchungshinweise.dart';
import 'package:finanzplanung/ui/zahlungen/zahlungshinweise.dart';
import 'package:flutter_test/flutter_test.dart';

const _abhilfe =
    'Übernimm die Änderung bei Bedarf im Jahresblatt mit „Aus dem Ist neu berechnen“.';
const _satz2025 = 'Das Jahr 2025 ist schon abgeschlossen; seine archivierten Werte rechnet die '
    'App nicht neu. $_abhilfe';

const Festgehalten _nur2025 = (jahre: [2025], staende: <DateTime>[]);

final _gespeichert = BuchungZeile(
  id: 1,
  datum: DateTime.utc(2025, 3, 14),
  beschreibung: 'Supermarkt Musterstadt',
  kategorie: 'Lebensmittel',
  typ: buchungstypAusgabe,
  betrag: 86.40,
);

String? _bearbeitet({
  DateTime? datum,
  double? betrag,
  String typ = buchungstypAusgabe,
  BuchungZeile? bisher,
  Festgehalten festgehalten = _nur2025,
}) =>
    buchungsarchivtext(
      bisher: bisher ?? _gespeichert,
      datum: datum,
      betrag: betrag,
      typ: typ,
      festgehalten: festgehalten,
    );

void main() {
  group('neue Buchung', () {
    test('ohne lesbares Datum gibt es keinen Satz', () {
      expect(
        buchungsarchivtext(
            bisher: null, datum: null, betrag: 10, typ: buchungstypAusgabe, festgehalten: _nur2025),
        isNull,
      );
    });

    test('ein Datum im abgeschlossenen Jahr nennt das Jahr samt Abhilfe', () {
      expect(
        buchungsarchivtext(
          bisher: null,
          datum: DateTime.utc(2025, 3, 14),
          betrag: null,
          typ: buchungstypAusgabe,
          festgehalten: _nur2025,
        ),
        _satz2025,
      );
    });

    test('ein Datum in einem offenen Jahr gibt keinen Satz', () {
      expect(
        buchungsarchivtext(
          bisher: null,
          datum: DateTime.utc(2026, 3, 14),
          betrag: 10,
          typ: buchungstypAusgabe,
          festgehalten: _nur2025,
        ),
        isNull,
      );
    });
  });

  group('Buchung bearbeiten', () {
    test('unverändert gibt es keinen Satz', () {
      expect(_bearbeitet(datum: DateTime.utc(2025, 3, 14), betrag: 86.40), isNull);
    });

    test('ein anderer Betrag nennt das Jahr', () {
      expect(_bearbeitet(datum: DateTime.utc(2025, 3, 14), betrag: 76.40), _satz2025);
    });

    test('derselbe Cent-Betrag zählt als unverändert', () {
      expect(_bearbeitet(datum: DateTime.utc(2025, 3, 14), betrag: 86.404), isNull);
    });

    test('ein anderer Typ nennt das Jahr', () {
      expect(
        _bearbeitet(
            datum: DateTime.utc(2025, 3, 14), betrag: 86.40, typ: buchungstypErstattung),
        _satz2025,
      );
    });

    test('auch der Wechsel zwischen den Richtungen einer Umbuchung zählt', () {
      final abgang = BuchungZeile(
        id: 2,
        datum: DateTime.utc(2025, 3, 14),
        beschreibung: 'Übertrag auf Tagesgeld',
        kategorie: buchungskategorieUmbuchung,
        typ: buchungstypUmbuchungAbgang,
        betrag: 500,
      );
      expect(
        _bearbeitet(
          bisher: abgang,
          datum: DateTime.utc(2025, 3, 14),
          betrag: 500,
          typ: buchungstypUmbuchungZugang,
        ),
        _satz2025,
      );
      final zugang = BuchungZeile(
        id: 3,
        datum: DateTime.utc(2025, 3, 14),
        beschreibung: 'Übertrag vom Tagesgeld',
        kategorie: buchungskategorieUmbuchung,
        typ: buchungstypUmbuchungZugang,
        betrag: 500,
      );
      expect(
        _bearbeitet(
          bisher: zugang,
          datum: DateTime.utc(2025, 3, 14),
          betrag: 500,
          typ: buchungstypUmbuchungAbgang,
        ),
        _satz2025,
      );
    });

    test('eine andere Uhrzeit am selben Tag zählt als unverändert', () {
      expect(_bearbeitet(datum: DateTime.utc(2025, 3, 14, 23), betrag: 86.40), isNull);
    });

    test('unlesbares Datum und unlesbarer Betrag zählen mit dem gespeicherten Wert', () {
      expect(_bearbeitet(), isNull);
    });

    test('von einem offenen in ein abgeschlossenes Jahr verlegt nennt nur dieses', () {
      final offen = BuchungZeile(
        id: 4,
        datum: DateTime.utc(2026, 2, 10),
        beschreibung: 'Wochenmarkt',
        kategorie: 'Lebensmittel',
        typ: buchungstypAusgabe,
        betrag: 23.50,
      );
      expect(
        _bearbeitet(bisher: offen, datum: DateTime.utc(2025, 12, 30), betrag: 23.50),
        _satz2025,
      );
    });

    test('von 2025 nach 2024 verlegt, beide abgeschlossen, nennt beide Jahre', () {
      expect(
        _bearbeitet(
          datum: DateTime.utc(2024, 3, 14),
          betrag: 86.40,
          festgehalten: (jahre: const [2024, 2025], staende: const <DateTime>[]),
        ),
        'Die Jahre 2024 und 2025 sind schon abgeschlossen; ihre archivierten Werte rechnet die '
        'App nicht neu. $_abhilfe',
      );
    });

    test('festgehaltene Monatsstände spielen keine Rolle', () {
      final mitStaenden = (
        jahre: const [2025],
        staende: [DateTime.utc(2025, 1, 31), DateTime.utc(2026, 11, 30)],
      );
      final satz = _bearbeitet(
        datum: DateTime.utc(2025, 3, 14),
        betrag: 76.40,
        festgehalten: mitStaenden,
      );
      expect(satz, _satz2025);
      expect(satz, isNot(contains('Monatsstände')));
      // Ein Stand nach der Buchung in einem offenen Jahr: Auch er ergibt keinen Satz.
      expect(
        _bearbeitet(
          bisher: BuchungZeile(
            id: 5,
            datum: DateTime.utc(2026, 11, 2),
            beschreibung: 'Tankstelle Musterweg',
            kategorie: 'Mobilität',
            typ: buchungstypAusgabe,
            betrag: 62,
          ),
          datum: DateTime.utc(2026, 11, 2),
          betrag: 65,
          festgehalten: mitStaenden,
        ),
        isNull,
      );
    });
  });
}
