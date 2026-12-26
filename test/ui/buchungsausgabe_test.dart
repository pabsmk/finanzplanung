// Buchungen des Haushaltsbuchs als Tabelle zum Herausgeben: Spalten mit einem
// und mit mehreren Konten, Vorzeichen, Kontonamen, Dateinamen.
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/ausgabe/tabellenausgabe.dart';
import 'package:finanzplanung/ui/haushaltsbuch/buchungsausgabe.dart';
import 'package:flutter_test/flutter_test.dart';

BuchungZeile _buchung({
  int id = 1,
  DateTime? datum,
  String beschreibung = 'Wocheneinkauf',
  String kategorie = 'Lebensmittel',
  String typ = buchungstypAusgabe,
  double betrag = 59.95,
  int? konto,
  int? gegenkonto,
}) =>
    BuchungZeile(
      id: id,
      datum: datum ?? DateTime.utc(2027, 3, 12),
      beschreibung: beschreibung,
      kategorie: kategorie,
      typ: typ,
      betrag: betrag,
      kontoId: konto,
      gegenkontoId: gegenkonto,
    );

KontoZeile _konto(int id, String name, {DateTime? geschlossenAm}) => KontoZeile(
      id: id,
      name: name,
      art: 'Girokonto',
      inhaber: 'Gemeinsam',
      hauptkonto: id == 1,
      bestand: id == 1,
      geschlossenAm: geschlossenAm,
      position: id,
      kennung: '',
      notiz: '',
    );

final _konten = {
  1: _konto(1, 'Haushaltskonto'),
  2: _konto(2, 'Tagesgeld', geschlossenAm: DateTime.utc(2027, 6, 30)),
};

/// Die Felder „Konto“ und „Gegenkonto“ einer einzelnen Buchung.
(String, String) _kontofelder(BuchungZeile b, {int? bestandskonto = 1}) {
  final zeile = buchungstabelle([b], konten: _konten, bestandskonto: bestandskonto).zeilen.single;
  return ((zeile[2] as Textzelle).text, (zeile[3] as Textzelle).text);
}

void main() {
  group('Tabelle', () {
    test('ein Konto: ohne die Spalten Konto und Gegenkonto, Reihenfolge wie übergeben', () {
      // Weder nach dem Tag noch nach der Nummer geordnet: Die Tabelle
      // sortiert nicht selbst.
      final t = buchungstabelle(
        [
          _buchung(id: 2, betrag: 1234.5),
          _buchung(
            id: 9,
            datum: DateTime.utc(2027, 3, 20),
            beschreibung: 'Rückgabe',
            typ: buchungstypErstattung,
          ),
          _buchung(
            id: 1,
            datum: DateTime.utc(2027, 3, 1),
            beschreibung: 'Lohn',
            kategorie: 'Gehalt',
            typ: buchungstypEinnahme,
          ),
        ],
        konten: null,
        bestandskonto: 1,
      );
      expect(
        csvText(t),
        'Datum;Beschreibung;Kategorie;Typ;Betrag\r\n'
        '12.03.2027;Wocheneinkauf;Lebensmittel;Ausgabe;1234,50\r\n'
        '20.03.2027;Rückgabe;Lebensmittel;Erstattung;-59,95\r\n'
        '01.03.2027;Lohn;Gehalt;Einnahme;59,95\r\n',
      );
    });

    test('mehrere Konten: Konto und Gegenkonto hinter der Beschreibung', () {
      final t = buchungstabelle(
        [
          _buchung(konto: 1),
          _buchung(
            beschreibung: 'Rücklage',
            kategorie: buchungskategorieUmbuchung,
            typ: buchungstypUmbuchungAbgang,
            betrag: 200,
            konto: 1,
            gegenkonto: 2,
          ),
        ],
        konten: _konten,
        bestandskonto: 1,
      );
      expect(
        csvText(t),
        'Datum;Beschreibung;Konto;Gegenkonto;Kategorie;Typ;Betrag\r\n'
        '12.03.2027;Wocheneinkauf;Haushaltskonto;;Lebensmittel;Ausgabe;59,95\r\n'
        '12.03.2027;Rücklage;Haushaltskonto;Tagesgeld;Umbuchung;Umbuchung (Abgang);200,00\r\n',
      );
    });

    test('ohne Buchungen ist sie leer', () {
      expect(buchungstabelle([], konten: _konten, bestandskonto: 1).istLeer, isTrue);
    });

    test('nur Texte bekommen den Schutz vor Formeln, nicht der negative Betrag', () {
      final t = buchungstabelle(
        [
          _buchung(beschreibung: '=SUMME(A1)', kategorie: '@Haus', typ: '+Sonstiges'),
          _buchung(beschreibung: '-20 % Rabatt', typ: buchungstypErstattung),
        ],
        konten: null,
        bestandskonto: null,
      );
      expect(
        csvText(t).split('\r\n').skip(1),
        [
          "12.03.2027;'=SUMME(A1);'@Haus;'+Sonstiges;59,95",
          "12.03.2027;'-20 % Rabatt;Lebensmittel;Erstattung;-59,95",
          '',
        ],
      );
    });

    test('auch ein Kontoname bekommt ihn', () {
      final t = buchungstabelle(
        [_buchung(konto: 3, gegenkonto: 3)],
        konten: {3: _konto(3, '=Konto')},
        bestandskonto: null,
      );
      expect(csvText(t), contains(";'=Konto;'=Konto;"));
    });
  });

  group('Konten', () {
    test('ein geschlossenes Konto steht ohne den Tag der Schließung', () {
      expect(_kontofelder(_buchung(konto: 2)), ('Tagesgeld', ''));
      expect(_kontofelder(_buchung(konto: 1, gegenkonto: 2)), ('Haushaltskonto', 'Tagesgeld'));
    });

    test('ohne eigenes Konto zählt das Konto aus der Umstellung', () {
      expect(_kontofelder(_buchung()), ('Haushaltskonto', ''));
      expect(_kontofelder(_buchung(), bestandskonto: 2), ('Tagesgeld', ''));
    });

    test('ohne eigenes Konto und ohne Konto aus der Umstellung bleibt das Feld leer', () {
      expect(_kontofelder(_buchung(), bestandskonto: null), ('', ''));
      expect(_kontofelder(_buchung(konto: 2), bestandskonto: null), ('Tagesgeld', ''));
    });

    test('ein Konto, das es nicht mehr gibt, heißt „unbekanntes Konto“', () {
      expect(
        _kontofelder(_buchung(konto: 7, gegenkonto: 8)),
        ('unbekanntes Konto', 'unbekanntes Konto'),
      );
      expect(
        _kontofelder(_buchung(), bestandskonto: 7),
        ('unbekanntes Konto', ''),
      );
    });

    test('Gegenkonto 0 heißt wie in der Liste „keines gewählt“', () {
      expect(_kontofelder(_buchung(konto: 1, gegenkonto: 0)), ('Haushaltskonto', ''));
    });
  });

  group('angezeigter Betrag', () {
    for (final (typ, erwartet) in const [
      (buchungstypAusgabe, 59.95),
      (buchungstypEinnahme, 59.95),
      (buchungstypErstattung, -59.95),
      (buchungstypUmbuchungAbgang, 59.95),
      (buchungstypUmbuchungZugang, 59.95),
      ('erstattung', 59.95),
    ]) {
      test('$typ: $erwartet', () {
        expect(angezeigterBetrag(_buchung(typ: typ)), erwartet);
      });
    }

    test('ein negativ gespeicherter Betrag behält sein Minus, eine Erstattung dreht ihn um', () {
      expect(angezeigterBetrag(_buchung(betrag: -10)), -10);
      expect(angezeigterBetrag(_buchung(betrag: -10, typ: buchungstypErstattung)), 10);
    });
  });

  group('Dateiname', () {
    for (final (monat, auswahl, name) in const [
      (3, false, 'Haushaltsbuch 2027-03.csv'),
      (12, false, 'Haushaltsbuch 2027-12.csv'),
      (null, false, 'Haushaltsbuch 2027.csv'),
      (3, true, 'Haushaltsbuch 2027-03 Auswahl.csv'),
      (null, true, 'Haushaltsbuch 2027 Auswahl.csv'),
    ]) {
      test(name, () {
        expect(buchungsdateiname(jahr: 2027, monat: monat, auswahl: auswahl), name);
      });
    }
  });
}
