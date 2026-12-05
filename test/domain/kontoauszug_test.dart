// Lesen von Kontoauszügen im CSV-Format: Zeichensatz, Trennzeichen,
// Kopfzeile, Datums- und Betragsschreibweisen verschiedener Banken.
import 'dart:convert';

import 'package:finanzplanung/domain/kontoimport/kontoauszug.dart';
import 'package:finanzplanung/domain/kontoimport/kontoimport.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

/// Tag, Text und Betrag eines Umsatzes – zum Vergleichen.
(DateTime, String, double) _kern(Umsatz u) => (u.buchungstag, u.text, u.betrag);

void main() {
  DateTime tag(int t, [int monat = 12]) => DateTime.utc(2026, monat, t);

  group('Zeichensatz', () {
    test('UTF-8 mit und ohne Kennung am Anfang', () {
      final bytes = utf8.encode('Bäckerei;3,50 €');
      expect(textAusBytes(bytes), 'Bäckerei;3,50 €');
      expect(textAusBytes([0xEF, 0xBB, 0xBF, ...bytes]), 'Bäckerei;3,50 €');
    });

    test('Windows-1252, wenn die Datei kein UTF-8 ist', () {
      // „Bäckerei;3,50 €“ – ä ist 0xE4, das Euro-Zeichen 0x80.
      final bytes = [...latin1.encode('B'), 0xE4, ...latin1.encode('ckerei;3,50 '), 0x80];
      expect(textAusBytes(bytes), 'Bäckerei;3,50 €');
      expect(textAusBytes(latin1.encode('Grüße aus Köln')), 'Grüße aus Köln');
    });
  });

  group('CSV', () {
    test('Zellen in Anführungszeichen dürfen das Trennzeichen enthalten', () {
      expect(csvZeilen('"a;b";c;"d"', ';'), [
        ['a;b', 'c', 'd'],
      ]);
    });

    test('doppelte Anführungszeichen und Zeilenumbrüche in einer Zelle', () {
      expect(csvZeilen('1;"Sagt ""Danke""";2\r\n3;"zwei\nZeilen";4\r\n', ';'), [
        ['1', 'Sagt "Danke"', '2'],
        ['3', 'zwei\nZeilen', '4'],
      ]);
    });

    test('leere Zeilen entfallen, Leerraum um die Zellen auch', () {
      expect(csvZeilen('a; b ;c\n\n;;\n d;e;f\n', ';'), [
        ['a', 'b', 'c'],
        ['d', 'e', 'f'],
      ]);
    });

    test('Komma und Tabulator als Trennzeichen', () {
      expect(csvZeilen('a,"1,5",c', ','), [
        ['a', '1,5', 'c'],
      ]);
      expect(csvZeilen('a\tb\tc', '\t'), [
        ['a', 'b', 'c'],
      ]);
    });
  });

  group('Datum', () {
    test('die Schreibweisen der Banken', () {
      expect(datumAusBanktext('01.12.2026'), tag(1));
      expect(datumAusBanktext('1.12.2026'), tag(1));
      expect(datumAusBanktext('01.12.26'), tag(1));
      expect(datumAusBanktext('2026-12-01'), tag(1));
      expect(datumAusBanktext('2026-12-01T00:00:00'), tag(1));
      expect(datumAusBanktext('01/12/2026'), tag(1));
      expect(datumAusBanktext('01-12-2026'), tag(1));
      expect(datumAusBanktext(' 08.12.2026 '), tag(8));
    });

    test('Unlesbares und ungültige Tage', () {
      for (final text in ['', 'Buchungstag', '31.02.2026', '2026-13-01', '12.2026', '4711']) {
        expect(datumAusBanktext(text), isNull, reason: text);
      }
    });
  });

  group('Betrag', () {
    test('deutsche Schreibweise', () {
      expect(betragAusBanktext('-1.150,00'), -1150);
      expect(betragAusBanktext('3250,00'), 3250);
      expect(betragAusBanktext('-84,37'), -84.37);
      expect(betragAusBanktext('1.234.567,89'), 1234567.89);
      expect(betragAusBanktext('-0,5'), -0.5);
      expect(betragAusBanktext('1.150'), 1150);
      expect(betragAusBanktext('259'), 259);
    });

    test('Währung, Vorzeichen und Leerzeichen', () {
      expect(betragAusBanktext('1.150,00 €'), 1150);
      expect(betragAusBanktext('-95,00 EUR'), -95);
      expect(betragAusBanktext('+259,00'), 259);
      expect(betragAusBanktext('84,37-'), -84.37);
      expect(betragAusBanktext('−1 150,00 €'), -1150);
      expect(betragAusBanktext("1'150.00"), 1150);
    });

    test('englische Schreibweise', () {
      expect(betragAusBanktext('-84.37'), -84.37);
      expect(betragAusBanktext('1,150.00'), 1150);
      expect(betragAusBanktext('1150.5'), 1150.5);
      expect(betragAusBanktext('1,234,567'), 1234567);
    });

    test('Unlesbares', () {
      for (final text in ['', 'Betrag', 'EUR', '-', '12a', '1.2.3,4,5x', 'DE12 3456']) {
        expect(betragAusBanktext(text), isNull, reason: text);
      }
    });
  });

  group('Kontoauszug', () {
    test('die Buchungen der Mappe kommen als CSV-Datei unverändert an', () {
      final mappe = Finanzmappe.laden();
      String deutsch(double betrag) => betrag.toStringAsFixed(2).replaceAll('.', ',');
      final csv = [
        'Buchungstag;Verwendungszweck;Betrag;Waehrung',
        for (final u in umsaetzeAus(mappe))
          [
            '${u.buchungstag.day.toString().padLeft(2, '0')}.${u.buchungstag.month}.'
                '${u.buchungstag.year}',
            '"${u.text}"',
            deutsch(u.betrag),
            'EUR',
          ].join(';'),
      ].join('\r\n');

      final auszug = Kontoauszug.lesen(csv);
      final ergebnis = auszug.umsaetze();
      expect(ergebnis.uebersprungen, 0);
      expect(ergebnis.umsaetze.map(_kern), umsaetzeAus(mappe).map(_kern));
      expect(ergebnis.umsaetze, hasLength(11));
    });

    test('Sparkasse (CSV-CAMT): Anführungszeichen, Empfänger und Verwendungszweck', () {
      const csv = '"Auftragskonto";"Buchungstag";"Valutadatum";"Buchungstext";"Verwendungszweck";'
          '"Glaeubiger ID";"Mandatsreferenz";"Kundenreferenz (End-to-End)";"Sammlerreferenz";'
          '"Lastschrift Ursprungsbetrag";"Auslagenersatz Ruecklastschrift";'
          '"Beguenstigter/Zahlungspflichtiger";"Kontonummer/IBAN";"BIC (SWIFT-Code)";"Betrag";'
          '"Waehrung";"Info"\n'
          '"DE00";"03.12.26";"03.12.26";"FOLGELASTSCHRIFT";"Abschlag Strom";"DE98ZZZ";"M1";"";"";'
          '"";"";"Stadtwerke Musterstadt";"DE11";"BIC";"-95,00";"EUR";"Umsatz gebucht"\n'
          '"DE00";"01.12.26";"01.12.26";"LOHN GEHALT";"Dezember";"";"";"";"";'
          '"";"";"Muster GmbH";"DE22";"BIC";"3.250,00";"EUR";"Umsatz gebucht"\n';
      final auszug = Kontoauszug.lesen(csv);

      expect(auszug.spalten[auszug.vorschlag.datum], 'Buchungstag');
      expect(auszug.spalten[auszug.vorschlag.betrag], 'Betrag');
      expect(auszug.spalten[auszug.vorschlag.empfaenger!], 'Beguenstigter/Zahlungspflichtiger');
      expect(auszug.spalten[auszug.vorschlag.zweck!], 'Verwendungszweck');
      expect(auszug.umsaetze().umsaetze.map(_kern), [
        (tag(3), 'Stadtwerke Musterstadt Abschlag Strom', -95.0),
        (tag(1), 'Muster GmbH Dezember', 3250.0),
      ]);
    });

    test('ING: Zeilen vor der Kopfzeile werden übergangen', () {
      const csv = 'Umsatzanzeige;Datei erstellt am: 08.12.2026 10:15\n'
          '\n'
          'IBAN;DE00 0000 0000 0000 0000 00\n'
          'Kontoname;Girokonto\n'
          'Zeitraum;01.12.2026 - 08.12.2026\n'
          'Saldo;1.234,56;EUR\n'
          '\n'
          'Buchung;Valuta;Auftraggeber/Empfänger;Buchungstext;Verwendungszweck;Saldo;Währung;'
          'Betrag;Währung\n'
          '04.12.2026;04.12.2026;EDEKA Center;Lastschrift;Einkauf;1.234,56;EUR;-112,45;EUR\n'
          '05.12.2026;05.12.2026;Familienkasse;Gutschrift;Kindergeld;1.347,01;EUR;259,00;EUR\n';
      final auszug = Kontoauszug.lesen(csv);

      expect(auszug.spalten[auszug.vorschlag.datum], 'Buchung');
      // Nicht der Saldo, sondern der Betrag.
      expect(auszug.vorschlag.betrag, 7);
      expect(auszug.umsaetze().umsaetze.map(_kern), [
        (tag(4), 'EDEKA Center Einkauf', -112.45),
        (tag(5), 'Familienkasse Kindergeld', 259.0),
      ]);
    });

    test('DKB: „Betrag (€)“ und Datum mit zweistelligem Jahr', () {
      const csv = '"Girokonto";"DE00"\n'
          '"Kontostand vom 08.12.2026:";"1.234,56 €"\n'
          '""\n'
          '"Buchungsdatum";"Wertstellung";"Status";"Zahlungspflichtige*r";"Zahlungsempfänger*in";'
          '"Verwendungszweck";"Umsatztyp";"IBAN";"Betrag (€)";"Gläubiger-ID";"Mandatsreferenz";'
          '"Kundenreferenz"\n'
          '"06.12.26";"06.12.26";"Gebucht";"Ich";"dm-drogerie markt";"Einkauf";"Ausgang";"DE33";'
          '"-23,8";"";"";""\n';
      final auszug = Kontoauszug.lesen(csv);

      expect(auszug.spalten[auszug.vorschlag.betrag], 'Betrag (€)');
      expect(auszug.spalten[auszug.vorschlag.empfaenger!], 'Zahlungsempfänger*in');
      expect(auszug.umsaetze().umsaetze.map(_kern), [(tag(6), 'dm-drogerie markt Einkauf', -23.8)]);
    });

    test('Soll und Haben in getrennten Spalten', () {
      const csv = 'Buchungstag;Wert;Umsatzart;Begünstigter / Auftraggeber;Verwendungszweck;IBAN;'
          'Betrag;Soll;Haben;Währung\n'
          '02.12.2026;02.12.2026;Kartenzahlung;REWE;SAGT DANKE 4711;;;-84,37;;EUR\n'
          '01.12.2026;01.12.2026;Gutschrift;Muster GmbH;Gehalt;;;;3.250,00;EUR\n'
          'Kontostand;08.12.2026;;;;;1.234,56;;;EUR\n';
      final ergebnis = Kontoauszug.lesen(csv).umsaetze();

      expect(ergebnis.umsaetze.map(_kern), [
        (tag(2), 'REWE SAGT DANKE 4711', -84.37),
        (tag(1), 'Muster GmbH Gehalt', 3250.0),
      ]);
      // Die Saldozeile am Ende hat keinen Buchungstag.
      expect(ergebnis.uebersprungen, 1);
    });

    test('nur Soll und Haben, positive Zahlen im Soll', () {
      const csv = 'Datum;Text;Soll;Haben\n'
          '02.12.2026;Einkauf;84,37;\n'
          '03.12.2026;Gehalt;;1.850,00\n';
      expect(Kontoauszug.lesen(csv).umsaetze().umsaetze.map(_kern), [
        (tag(2), 'Einkauf', -84.37),
        (tag(3), 'Gehalt', 1850.0),
      ]);
    });

    test('Komma als Trennzeichen und englische Zahlen', () {
      const csv = 'Date,Name,Amount\n'
          '2026-12-04,EDEKA Center,-112.45\n'
          '2026-12-05,"Kasse, Familie","1,259.00"\n';
      final auszug = Kontoauszug.lesen(csv);

      expect(auszug.spalten, ['Date', 'Name', 'Amount']);
      expect(auszug.umsaetze().umsaetze.map(_kern), [
        (tag(4), 'EDEKA Center', -112.45),
        (tag(5), 'Kasse, Familie', 1259.0),
      ]);
    });

    test('ohne Kopfzeile heißen die Spalten „Spalte 1“ …', () {
      const csv = '01.12.2026;Miete Dezember Hausverwaltung Kraus;DE44;-1.150,00\n'
          '02.12.2026;REWE SAGT DANKE 4711;DE55;-84,37\n';
      final auszug = Kontoauszug.lesen(csv);

      expect(auszug.spalten, ['Spalte 1', 'Spalte 2', 'Spalte 3', 'Spalte 4']);
      expect(auszug.umsaetze().umsaetze.map(_kern), [
        (tag(1), 'Miete Dezember Hausverwaltung Kraus', -1150.0),
        (tag(2), 'REWE SAGT DANKE 4711', -84.37),
      ]);
    });

    test('eine andere Zuordnung der Spalten', () {
      const csv = 'Buchungstag;Valuta;Name;Verwendungszweck;Betrag\n'
          '30.11.2026;01.12.2026;Muster GmbH;Gehalt Dezember;3.250,00\n';
      final auszug = Kontoauszug.lesen(csv);

      final nachValuta = auszug.umsaetze(auszug.vorschlag.mit(datum: 1));
      expect(nachValuta.umsaetze.map(_kern), [(tag(1), 'Muster GmbH Gehalt Dezember', 3250.0)]);
      final ohneName = auszug.umsaetze(auszug.vorschlag.mit(empfaenger: -1));
      expect(ohneName.umsaetze.single.text, 'Gehalt Dezember');
      // Dieselbe Spalte für beides steht nicht doppelt im Text.
      final doppelt = auszug.umsaetze(auszug.vorschlag.mit(empfaenger: 3));
      expect(doppelt.umsaetze.single.text, 'Gehalt Dezember');
    });

    test('Zeilen ohne Datum oder Betrag und Beträge von 0 werden übersprungen', () {
      const csv = 'Buchungstag;Text;Betrag\n'
          '01.12.2026;Gehalt;3.250,00\n'
          'vorgemerkt;Kartenzahlung;-12,00\n'
          '02.12.2026;Zinsabschluss;0,00\n'
          '03.12.2026;Ohne Betrag;\n'
          '04.12.2026;Einkauf;-20,00\n';
      final ergebnis = Kontoauszug.lesen(csv).umsaetze();

      expect([for (final u in ergebnis.umsaetze) u.text], ['Gehalt', 'Einkauf']);
      expect(ergebnis.uebersprungen, 3);
    });

    test('eine Datei ohne Buchungen wird abgelehnt', () {
      expect(() => Kontoauszug.lesen(''), throwsFormatException);
      expect(() => Kontoauszug.lesen('Hallo Welt\nnoch eine Zeile'), throwsFormatException);
      expect(() => Kontoauszug.lesen('Name;Ort\nMuster;Musterstadt'), throwsFormatException);
    });
  });
}
