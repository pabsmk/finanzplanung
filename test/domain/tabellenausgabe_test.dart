// Listen als CSV-Datei und für die Zwischenablage: Schreibweise der Felder,
// Schutz vor Formeln, Kennung am Dateianfang.
import 'dart:convert';

import 'package:finanzplanung/domain/ausgabe/tabellenausgabe.dart';
import 'package:finanzplanung/domain/kontoimport/kontoauszug.dart';
import 'package:flutter_test/flutter_test.dart';

Ausgabetabelle _eineZelle(Zelle zelle) => Ausgabetabelle(kopf: const ['Kopf'], zeilen: [
      [zelle]
    ]);

/// Das Feld, das aus [zelle] in der Datei wird.
String _csv(Zelle zelle) => _feld(csvText(_eineZelle(zelle)));

/// Das Feld, das aus [zelle] in der Zwischenablage wird.
String _kopie(Zelle zelle) => _feld(kopiertext(_eineZelle(zelle)));

String _feld(String text) {
  const kopf = 'Kopf\r\n';
  expect(text, startsWith(kopf));
  expect(text, endsWith('\r\n'));
  return text.substring(kopf.length, text.length - 2);
}

final _tabelle = Ausgabetabelle(
  kopf: const ['Steuerjahr', 'Datum', 'Beschreibung', 'Betrag'],
  zeilen: [
    [
      const Ganzzahlzelle(2027),
      Datumszelle(DateTime.utc(2027, 3, 12)),
      const Textzelle('Türen für Küche'),
      const Betragszelle(1234.5),
    ],
    const [Ganzzahlzelle(null), Datumszelle(null), Textzelle(''), Betragszelle(null)],
  ],
);

void main() {
  group('Aufbau', () {
    test('Datei: Semikolon, eine Kopfzeile, CR LF auch nach der letzten Zeile', () {
      expect(
        csvText(_tabelle),
        'Steuerjahr;Datum;Beschreibung;Betrag\r\n'
        '2027;12.03.2027;Türen für Küche;1234,50\r\n'
        ';;;\r\n',
      );
    });

    test('Zwischenablage: Tabulator, sonst dieselbe Tabelle', () {
      expect(
        kopiertext(_tabelle),
        'Steuerjahr\tDatum\tBeschreibung\tBetrag\r\n'
        '2027\t12.03.2027\tTüren für Küche\t1234,50\r\n'
        '\t\t\t\r\n',
      );
    });

    test('ohne Zeilen bleibt die Kopfzeile', () {
      const leer = Ausgabetabelle(kopf: ['Datum', 'Betrag'], zeilen: []);
      expect(leer.istLeer, isTrue);
      expect(_tabelle.istLeer, isFalse);
      expect(csvText(leer), 'Datum;Betrag\r\n');
      expect(kopiertext(leer), 'Datum\tBetrag\r\n');
    });

    test('die Datei beginnt mit genau einer Kennung für UTF-8, der Text hat keine', () {
      final bytes = csvBytes(_tabelle);
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(bytes.skip(3), utf8.encode(csvText(_tabelle)));
      expect(csvText(_tabelle).codeUnitAt(0), 'S'.codeUnitAt(0));
      expect(kopiertext(_tabelle).codeUnitAt(0), 'S'.codeUnitAt(0));
      // Umlaute stehen als UTF-8 darin: „ü“ ist C3 BC.
      expect(csvBytes(_eineZelle(const Textzelle('ü'))).skip(9), [0xC3, 0xBC, 0x0D, 0x0A]);
    });
  });

  group('Schreibweise', () {
    test('Beträge mit zwei Stellen und Komma, ohne Tausenderpunkt und Währung', () {
      for (final (betrag, text) in const [
        (1234.5, '1234,50'),
        (-12.5, '-12,50'),
        (-0.001, '0,00'),
        (-0.0, '0,00'),
        (-0.01, '-0,01'),
        (480.0, '480,00'),
        (1234567.89, '1234567,89'),
      ]) {
        expect(_csv(Betragszelle(betrag)), text);
        expect(_kopie(Betragszelle(betrag)), text);
      }
    });

    test('Datum mit führenden Nullen, Ganzzahl ohne Punkt', () {
      expect(_csv(Datumszelle(DateTime.utc(2027, 1, 4))), '04.01.2027');
      expect(_csv(const Ganzzahlzelle(2027)), '2027');
      expect(_csv(const Ganzzahlzelle(-1204)), '-1204');
    });

    test('Leeres bleibt leer', () {
      for (final zelle in const [
        Textzelle(''),
        Betragszelle(null),
        Datumszelle(null),
        Ganzzahlzelle(null),
      ]) {
        expect(_csv(zelle), '');
        expect(_kopie(zelle), '');
      }
    });
  });

  group('Anführungszeichen in der Datei', () {
    test('nur bei Semikolon, Anführungszeichen, CR oder LF, und dann verdoppelt', () {
      for (final (text, feld) in const [
        ('Maler; Flur', '"Maler; Flur"'),
        ('Haus "Nord"', '"Haus ""Nord"""'),
        ('"Nord" GmbH', '"""Nord"" GmbH"'),
        ('eins\r\nzwei', '"eins\r\nzwei"'),
        ('eins\rzwei', '"eins\rzwei"'),
        ('eins\nzwei', '"eins\nzwei"'),
        ('Maler, Flur', 'Maler, Flur'),
        ('Maler\tFlur', 'Maler\tFlur'),
        ("Maler's Flur", "Maler's Flur"),
      ]) {
        expect(_csv(Textzelle(text)), feld);
      }
    });

    test('auch in der Kopfzeile', () {
      expect(csvText(const Ausgabetabelle(kopf: ['a;b', 'c'], zeilen: [])), '"a;b";c\r\n');
    });
  });

  group('Schutz vor Formeln', () {
    test('ein Apostroph vor = + - @, in Datei und Zwischenablage', () {
      for (final text in ['=SUMME(A1)', '+49 30', '-5 Rabatt', '@Markus']) {
        expect(_csv(Textzelle(text)), "'$text");
        expect(_kopie(Textzelle(text)), "'$text");
      }
    });

    test('Tabulator und CR am Anfang zählen vor dem Ersetzen der Umbrüche', () {
      expect(_csv(const Textzelle('\t=1')), "'\t=1");
      expect(_kopie(const Textzelle('\t=1')), "' =1");
      expect(_csv(const Textzelle('\r=1')), '"\'\r=1"');
      expect(_kopie(const Textzelle('\r=1')), "' =1");
      expect(_kopie(const Textzelle('\r\n=1')), "' =1");
    });

    test('ein LF am Anfang zählt nicht zu den geschützten Zeichen', () {
      expect(_csv(const Textzelle('\n=1')), '"\n=1"');
      expect(_kopie(const Textzelle('\n=1')), ' =1');
    });

    test('der Apostroph steht innerhalb der Anführungszeichen', () {
      expect(_csv(const Textzelle('=A1;B1')), '"\'=A1;B1"');
    });

    test('weiter hinten im Text stört keines der Zeichen', () {
      for (final text in ['a=b', 'Markus + Petra', 'Flur - Bad', 'markus@haus']) {
        expect(_csv(Textzelle(text)), text);
        expect(_kopie(Textzelle(text)), text);
      }
    });

    test('Beträge und Ganzzahlen bekommen nie einen Apostroph', () {
      expect(_csv(const Betragszelle(-59.95)), '-59,95');
      expect(_kopie(const Betragszelle(-59.95)), '-59,95');
      expect(_kopie(const Ganzzahlzelle(-3)), '-3');
    });
  });

  group('Zwischenablage', () {
    test('jeder Umbruch und jeder Tabulator wird ein Leerzeichen', () {
      for (final (text, feld) in const [
        ('Malerarbeiten\r\nFlur', 'Malerarbeiten Flur'),
        ('Malerarbeiten\rFlur', 'Malerarbeiten Flur'),
        ('Malerarbeiten\nFlur', 'Malerarbeiten Flur'),
        ('Malerarbeiten\tFlur', 'Malerarbeiten Flur'),
        ('Malerarbeiten\r\n\r\nFlur', 'Malerarbeiten  Flur'),
        ('Malerarbeiten\n\rFlur', 'Malerarbeiten  Flur'),
        ('Maler; Flur', 'Maler; Flur'),
      ]) {
        expect(_kopie(Textzelle(text)), feld);
      }
    });

    test('ein Apostroph vor einem Anführungszeichen am Anfang – nur hier', () {
      expect(_kopie(const Textzelle('"Nord" GmbH')), '\'"Nord" GmbH');
      expect(_csv(const Textzelle('"Nord" GmbH')), isNot(contains("'")));
      expect(_kopie(const Textzelle('Haus "Nord"')), 'Haus "Nord"');
    });
  });

  test('Gegenprobe: Der eigene Leser für CSV findet jede Zelle wieder', () {
    const texte = [
      'Rechnung\r\nzweite Zeile',
      'Maler; Flur; Bad',
      'Haus "Nord" am Süßen Weg',
      '"Nord"; GmbH\n"Süd"',
      'Größe 5 €',
    ];
    final bytes = csvBytes(Ausgabetabelle(
      kopf: const ['Beschreibung', 'Betrag'],
      zeilen: [
        for (final text in texte) [Textzelle(text), const Betragszelle(-1234.5)],
      ],
    ));
    expect(csvZeilen(textAusBytes(bytes), ';'), [
      ['Beschreibung', 'Betrag'],
      for (final text in texte) [text, '-1234,50'],
    ]);
  });
}
