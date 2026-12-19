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

  // Dieselben Dateien wie oben, für Vorspann, Stand laut Bank und Erkennung.
  const ing = 'Umsatzanzeige;Datei erstellt am: 08.12.2026 10:15\n'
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
  const dkb = '"Girokonto";"DE00"\n'
      '"Kontostand vom 08.12.2026:";"1.234,56 €"\n'
      '""\n'
      '"Buchungsdatum";"Wertstellung";"Status";"Zahlungspflichtige*r";"Zahlungsempfänger*in";'
      '"Verwendungszweck";"Umsatztyp";"IBAN";"Betrag (€)";"Gläubiger-ID";"Mandatsreferenz";'
      '"Kundenreferenz"\n'
      '"06.12.26";"06.12.26";"Gebucht";"Ich";"dm-drogerie markt";"Einkauf";"Ausgang";"DE33";'
      '"-23,8";"";"";""\n';
  const sollHaben = 'Buchungstag;Wert;Umsatzart;Begünstigter / Auftraggeber;Verwendungszweck;IBAN;'
      'Betrag;Soll;Haben;Währung\n'
      '02.12.2026;02.12.2026;Kartenzahlung;REWE;SAGT DANKE 4711;;;-84,37;;EUR\n'
      '01.12.2026;01.12.2026;Gutschrift;Muster GmbH;Gehalt;;;;3.250,00;EUR\n'
      'Kontostand;08.12.2026;;;;;1.234,56;;;EUR\n';
  const nurSollHaben = 'Datum;Text;Soll;Haben\n'
      '02.12.2026;Einkauf;84,37;\n'
      '03.12.2026;Gehalt;;1.850,00\n';

  group('Vorspann, Status, Betrag, Stand laut Bank und Konto der Datei', () {
    test('Vorspann: die Zeilen vor der Kopfzeile bzw. vor der ersten Datenzeile', () {
      final mitKopf = Kontoauszug.lesen(ing);
      expect(mitKopf.kopf, isTrue);
      // Die zwei leeren Zeilen fehlen.
      expect(mitKopf.vorspann, hasLength(5));
      expect(mitKopf.vorspann.first.first, 'Umsatzanzeige');
      expect(mitKopf.vorspann.last, ['Saldo', '1.234,56', 'EUR']);

      final kopfOben = Kontoauszug.lesen(nurSollHaben);
      expect(kopfOben.kopf, isTrue);
      expect(kopfOben.vorspann, isEmpty);

      final ohneKopf = Kontoauszug.lesen(
        'Musterbank\n'
        'Umsätze Dezember\n'
        '01.12.2026;Miete Dezember;-1.150,00\n',
      );
      expect(ohneKopf.kopf, isFalse);
      expect(ohneKopf.vorspann, [
        ['Musterbank'],
        ['Umsätze Dezember'],
      ]);
    });

    test('ohne Kopfzeile nennt die Zeile über den Daten die Spalten', () {
      const daten = '01.11.2026;Miete November;-1.150,00\n'
          '02.11.2026;REWE SAGT DANKE;-84,37\n';
      final auszug = Kontoauszug.lesen('Tag;Beschreibung;Wert in EUR\n$daten');
      expect(auszug.kopf, isFalse);
      expect(auszug.spalten, ['Tag', 'Beschreibung', 'Wert in EUR']);
      expect(auszug.vorspann.single, ['Tag', 'Beschreibung', 'Wert in EUR']);
      expect(auszug.umsaetze().umsaetze.map(_kern), [
        (tag(1, 11), 'Miete November', -1150.0),
        (tag(2, 11), 'REWE SAGT DANKE', -84.37),
      ]);

      // Eine Zelle mehr oder eine Zahl: die Spalten heißen nach ihrer Stelle.
      const nachStelle = ['Spalte 1', 'Spalte 2', 'Spalte 3'];
      expect(Kontoauszug.lesen('Tag;Beschreibung;Wert;Notiz\n$daten').spalten, nachStelle);
      expect(Kontoauszug.lesen('Tag;Beschreibung;2026\n$daten').spalten, nachStelle);
      expect(Kontoauszug.lesen('Tag;;Wert in EUR\n$daten').spalten, ['Tag', '', 'Wert in EUR']);
      expect(
        Kontoauszug.lesen('Tag;Beschreibung;Wert in EUR\n\n$daten').spalten,
        ['Tag', 'Beschreibung', 'Wert in EUR'],
      );
    });

    test('vorgemerkte Umsätze laut Status-Spalte werden übersprungen und gezählt', () {
      const csv = 'Buchungstag;Verwendungszweck;Betrag;Umsatzstatus\n'
          '01.12.2026;Gehalt;3.250,00;Gebucht\n'
          '02.12.2026;Kartenzahlung;-12,00;vorgemerkt\n'
          '03.12.2026;Tankstelle;-58,20;VORMERKUNG\n'
          '04.12.2026;Online-Kauf;-19,99;Pending\n'
          '05.12.2026;Einkauf;-20,00;\n';
      final auszug = Kontoauszug.lesen(csv);
      expect(auszug.spalten[auszug.vorschlag.status!], 'Umsatzstatus');
      final ergebnis = auszug.umsaetze();
      expect([for (final u in ergebnis.umsaetze) u.text], ['Gehalt', 'Einkauf']);
      expect((ergebnis.vorgemerkt, ergebnis.uebersprungen), (3, 0));

      final ohneStatus = auszug.umsaetze(auszug.vorschlag.mit(status: -1));
      expect(ohneStatus.umsaetze, hasLength(5));
      expect(ohneStatus.vorgemerkt, 0);

      // „Umsatzinfo“ ist keine Status-Spalte.
      final info = Kontoauszug.lesen(csv.replaceFirst('Umsatzstatus', 'Umsatzinfo'));
      expect(info.vorschlag.status, isNull);
      expect(info.umsaetze().vorgemerkt, 0);

      // Eine Vormerkung ohne Datum zählt als vorgemerkt, nicht als übersprungen.
      final ohneDatum = Kontoauszug.lesen('${csv}vorgemerkt;Kartenzahlung;-12,00;Vormerkung\n')
          .umsaetze();
      expect((ohneDatum.vorgemerkt, ohneDatum.uebersprungen), (4, 0));
    });

    test('Vorzeichen umkehren', () {
      const csv = 'Buchungstag;Text;Betrag\n'
          '01.12.2026;Gutschrift;12,50\n'
          '02.12.2026;Einkauf;-84,20\n'
          'Summe;;\n';
      final auszug = Kontoauszug.lesen(csv);
      final gedreht = auszug.umsaetze(auszug.vorschlag.mit(umkehren: true));
      expect([for (final u in gedreht.umsaetze) u.betrag], [-12.5, 84.2]);
      expect(gedreht.uebersprungen, auszug.umsaetze().uebersprungen);
      expect(gedreht.uebersprungen, 1);
    });

    test('eine Betragsspalte in fremder Währung wird nicht vorgeschlagen', () {
      const zweiBetraege = 'Buchungstag;Betrag (Fremdwährung);Betrag;Währung\n'
          '01.12.2026;-20,00;-18,40;EUR\n';
      expect(Kontoauszug.lesen(zweiBetraege).vorschlag.betrag, 2);

      // Nur eine Spalte in fremder Währung: keine Kopfzeile, sondern der Rückfall.
      final nurFremd = Kontoauszug.lesen(
        'Buchungstag;Betrag (Fremdwährung)\n'
        '01.12.2026;-20,00\n'
        '02.12.2026;-5,00\n',
      );
      expect(nurFremd.kopf, isFalse);
      expect(nurFremd.umsaetze().umsaetze, hasLength(2));
    });

    test('Betrag in einer oder in zwei Spalten', () {
      final mitBetrag = Kontoauszug.lesen(sollHaben);
      final v = mitBetrag.vorschlag;
      expect(v.zweiSpalten, isFalse);
      expect(mitBetrag.spalten[v.betrag], 'Betrag');
      expect((mitBetrag.spalten[v.soll!], mitBetrag.spalten[v.haben!]), ('Soll', 'Haben'));
      final zwei = mitBetrag.umsaetze(v.mit(zweiSpalten: true, betrag: 8));
      expect(zwei.umsaetze.map(_kern), mitBetrag.umsaetze().umsaetze.map(_kern));
      expect(zwei.umsaetze, hasLength(2));

      final nurSoll = Kontoauszug.lesen(nurSollHaben);
      final w = nurSoll.vorschlag;
      expect(w.zweiSpalten, isTrue);
      expect(w.betrag, w.haben);
      final ohneHaben = nurSoll.umsaetze(w.mit(haben: -1));
      expect(ohneHaben.umsaetze, isEmpty);
      expect(ohneHaben.uebersprungen, 2);
      final eine = nurSoll.umsaetze(w.mit(zweiSpalten: false, soll: -1, haben: -1));
      expect([for (final u in eine.umsaetze) u.text], ['Gehalt']);
      expect(eine.uebersprungen, 1);
    });

    test('Stand laut Bank', () {
      Bankstand? stand(String csv, {bool umkehren = false}) {
        final auszug = Kontoauszug.lesen(csv);
        return auszug.bankstand(auszug.vorschlag.mit(umkehren: umkehren));
      }

      const daten = 'Buchungstag;Text;Betrag\n01.12.2026;Einkauf;-20,00\n';
      expect(stand(ing), (betrag: 1234.56, am: tag(8)));
      expect(stand(dkb), (betrag: 1234.56, am: tag(8)));
      expect(stand(sollHaben), (betrag: 1234.56, am: tag(8)));
      expect(stand(sollHaben, umkehren: true), (betrag: -1234.56, am: tag(8)));
      expect(stand('Neuer Saldo;980,00\n$daten'), (betrag: 980.0, am: null));

      // Alte Salden, fehlende Beträge und andere Wörter zählen nicht.
      for (final vorspann in [
        'Alter Saldo;100,00',
        'Saldovortrag;100,00',
        'Saldo;08.12.2026;EUR',
        'Neuer Kontostand;1.234,56',
        'Kontostand: 1.234,56 EUR',
        'Saldo;1234',
      ]) {
        expect(stand('$vorspann\n$daten'), isNull, reason: vorspann);
      }
      expect(stand(daten), isNull);
    });

    test('Konto der Datei über die Kennung', () {
      final ingMitKennung = Kontoauszug.lesen(ing.replaceFirst(
        'IBAN;DE00 0000 0000 0000 0000 00',
        'IBAN;DE00 0000 0000 0000 0047 11',
      ));
      expect(kontoAusDatei(ingMitKennung, [(id: 1, kennung: '0047 11'), (id: 2, kennung: '')]), 1);
      expect(
        kontoAusDatei(ingMitKennung, [(id: 1, kennung: '4711'), (id: 2, kennung: '47 11')]),
        isNull,
      );
      expect(kontoAusDatei(ingMitKennung, [(id: 1, kennung: '711')]), isNull);

      // Die IBAN des Gegenübers zählt nie, „DE00“ allein ist keine IBAN.
      final gegenueber = Kontoauszug.lesen(
        '"Auftragskonto";"Buchungstag";"Verwendungszweck";"Kontonummer/IBAN";"Betrag"\n'
        '"DE00";"03.12.26";"Abschlag Strom";"DE00 1111 2222 3333 4444 71";"-95,00"\n',
      );
      expect(
        kontoAusDatei(gegenueber, [(id: 1, kennung: '4471'), (id: 2, kennung: 'DE00')]),
        isNull,
      );

      final auftragskonto = Kontoauszug.lesen(
        '"Auftragskonto";"Buchungstag";"Verwendungszweck";"Betrag"\n'
        '"DE00 1234 5678 0000 0044 71";"03.12.26";"Abschlag Strom";"-95,00"\n',
      );
      expect(
        kontoAusDatei(auftragskonto, [(id: 1, kennung: '4471'), (id: 2, kennung: '0047 11')]),
        1,
      );

      final mitText = Kontoauszug.lesen(
        'Konto DE00 1234 5678 0000 0044 71 Girokonto\n'
        'Buchungstag;Text;Betrag\n'
        '01.12.2026;Einkauf;-20,00\n',
      );
      expect(kontoAusDatei(mitText, [(id: 1, kennung: '4471')]), 1);
      expect(kennungNormal(' de00 1234\t56 '), 'DE00123456');
    });

    test('Konto der Datei nur bei genau einer IBAN des eigenen Kontos', () {
      const daten = 'Buchungstag;Text;Betrag\n'
          '07.11.2026;Online-Shop;-189,99\n';
      const konten = [(id: 1, kennung: '4471'), (id: 2, kennung: '4930 **** 1234')];

      // Die Datei der Karte nennt das Konto, von dem ihre Abrechnung abgeht.
      for (final zeile in [
        'Abrechnungskonto;DE00 1234 5678 0000 0044 71',
        'Referenzkonto;DE00 1234 5678 0000 0044 71',
        'VERRECHNUNGSKONTO;DE00 1234 5678 0000 0044 71',
        'Gegenkonto IBAN;DE00 1234 5678 0000 0044 71',
      ]) {
        final karte = Kontoauszug.lesen('Kreditkarte;4930 **** 1234\n$zeile\n$daten');
        expect(kontoAusDatei(karte, konten), isNull, reason: zeile);
      }

      // Zwei verschiedene IBANs: Welche das eigene Konto ist, bleibt offen.
      final zwei = Kontoauszug.lesen(
        'IBAN;DE00 1234 5678 0000 0044 71\n'
        'Kontoinhaber;DE00 9999 8888 7777 6666 55\n'
        '$daten',
      );
      expect(kontoAusDatei(zwei, konten), isNull);
      final zweiMitSpalte = Kontoauszug.lesen(
        'IBAN;DE00 1234 5678 0000 0044 71\n'
        'Auftragskonto;Buchungstag;Text;Betrag\n'
        'DE00 9999 8888 7777 6666 55;07.11.2026;Online-Shop;-189,99\n',
      );
      expect(kontoAusDatei(zweiMitSpalte, konten), isNull);

      // Dieselbe IBAN mehrfach zählt einmal – auch mit Text dahinter.
      final dieselbe = Kontoauszug.lesen(
        'IBAN;DE00 1234 5678 0000 0044 71\n'
        'Konto DE00 1234 5678 0000 0044 71 Girokonto\n'
        'Auftragskonto;Buchungstag;Text;Betrag\n'
        'DE00 1234 5678 0000 0044 71;07.11.2026;Online-Shop;-189,99\n'
        'DE00 1234 5678 0000 0044 71;08.11.2026;Bahn;-49,90\n',
      );
      expect(kontoAusDatei(dieselbe, konten), 1);
      // Eine andere IBAN mit derselben Kennung am Ende bleibt eine andere,
      // auch mit Text dahinter.
      final andereMitKennung = Kontoauszug.lesen(
        'IBAN;DE00 1234 5678 0000 0044 71\n'
        'Konto;DE00 9999 8888 7777 6644 71 EUR\n'
        '$daten',
      );
      expect(kontoAusDatei(andereMitKennung, konten), isNull);
      // Zwei IBANs mit demselben Anfang, der schon mit der Kennung endet.
      final kennungInnen = Kontoauszug.lesen(
        'IBAN;DE00 1234 5678 4471 0044 71\n'
        'Konto;DE00 1234 5678 4471 0099 99\n'
        '$daten',
      );
      expect(kontoAusDatei(kennungInnen, konten), isNull);

      // Neben der ausgenommenen Zeile die eigene IBAN: Sie gilt.
      final mitEigener = Kontoauszug.lesen(
        'IBAN;DE00 5555 6666 7777 8888 99\n'
        'Abrechnungskonto;DE00 1234 5678 0000 0044 71\n'
        '$daten',
      );
      expect(
        kontoAusDatei(mitEigener, [...konten, (id: 3, kennung: '8899')]),
        3,
      );
    });
  });
}
