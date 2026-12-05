import 'dart:convert';

import 'kontoimport.dart';

/// Zeichen 0x80–0x9F von Windows-1252; Latin-1 kennt an diesen Stellen nur
/// Steuerzeichen. Nicht belegte Stellen bleiben, wie sie sind.
const _windows1252 = <int, int>{
  0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, //
  0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152,
  0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019, 0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022,
  0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A,
  0x9C: 0x0153, 0x9E: 0x017E, 0x9F: 0x0178,
};

/// Der Text einer CSV-Datei: UTF-8 (mit oder ohne Kennung am Anfang), sonst
/// Windows-1252 – so speichern viele Banken ihre Auszüge.
String textAusBytes(List<int> bytes) {
  final ohneKennung =
      bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF
          ? bytes.sublist(3)
          : bytes;
  try {
    return utf8.decode(ohneKennung);
  } on FormatException {
    return String.fromCharCodes([for (final b in bytes) _windows1252[b] ?? b]);
  }
}

/// Zerlegt CSV-Text in Zeilen und Zellen. Zellen in Anführungszeichen dürfen
/// das [trennzeichen] und Zeilenumbrüche enthalten; `""` steht darin für ein
/// Anführungszeichen. Leere Zeilen entfallen.
List<List<String>> csvZeilen(String text, String trennzeichen) {
  final zeilen = <List<String>>[];
  var zeile = <String>[];
  final zelle = StringBuffer();
  var inAnfuehrung = false;

  void zelleFertig() {
    zeile.add(zelle.toString().trim());
    zelle.clear();
  }

  void zeileFertig() {
    zelleFertig();
    if (zeile.any((z) => z.isNotEmpty)) zeilen.add(zeile);
    zeile = <String>[];
  }

  for (var i = 0; i < text.length; i++) {
    final zeichen = text[i];
    if (inAnfuehrung) {
      if (zeichen != '"') {
        zelle.write(zeichen);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        zelle.write('"');
        i++;
      } else {
        inAnfuehrung = false;
      }
    } else if (zeichen == '"') {
      inAnfuehrung = true;
    } else if (zeichen == trennzeichen) {
      zelleFertig();
    } else if (zeichen == '\n') {
      zeileFertig();
    } else if (zeichen != '\r') {
      zelle.write(zeichen);
    }
  }
  zeileFertig();
  return zeilen;
}

/// Liest ein Datum, wie Banken es schreiben: `01.12.2026`, `01.12.26`,
/// `2026-12-01` (auch mit Uhrzeit dahinter), `01/12/2026` oder `01-12-2026`.
/// Unlesbares und ungültige Kalendertage ergeben `null`.
DateTime? datumAusBanktext(String text) {
  final t = text.trim();
  int jahr, monat, tag;
  final deutsch = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{4}|\d{2})$').firstMatch(t);
  final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[T ].*)?$').firstMatch(t);
  if (deutsch != null) {
    tag = int.parse(deutsch[1]!);
    monat = int.parse(deutsch[2]!);
    jahr = int.parse(deutsch[3]!);
    if (jahr < 100) jahr += 2000;
  } else if (iso != null) {
    jahr = int.parse(iso[1]!);
    monat = int.parse(iso[2]!);
    tag = int.parse(iso[3]!);
  } else {
    return null;
  }
  final d = DateTime.utc(jahr, monat, tag);
  // DateTime rechnet den 31.02. stillschweigend in den März um.
  return (d.day == tag && d.month == monat) ? d : null;
}

/// Liest einen Betrag, wie Banken ihn schreiben: `-1.150,00`, `1150,00 €`,
/// `+259,00 EUR`, `84,37-`, aber auch `-84.37` und `1,150.00`. Stehen Punkt und
/// Komma beide im Text, ist das letzte das Dezimalzeichen. Ein einzelner Punkt
/// vor genau drei Ziffern (`1.150`) gilt als Tausenderpunkt. Unlesbares ergibt
/// `null`.
double? betragAusBanktext(String text) {
  var t = text
      .replaceAll(RegExp("[\\s  '€]|EUR", caseSensitive: false), '')
      .replaceAll('−', '-');
  if (t.isEmpty) return null;
  var negativ = false;
  if (t.endsWith('-')) {
    negativ = true;
    t = t.substring(0, t.length - 1);
  } else if (t.startsWith('-')) {
    negativ = true;
    t = t.substring(1);
  } else if (t.startsWith('+')) {
    t = t.substring(1);
  }
  if (!RegExp(r'^\d[\d.,]*$').hasMatch(t)) return null;

  final komma = t.lastIndexOf(','), punkt = t.lastIndexOf('.');
  if (komma >= 0 && punkt >= 0) {
    // Das letzte der beiden ist das Dezimalzeichen.
    t = komma > punkt
        ? t.replaceAll('.', '').replaceAll(',', '.')
        : t.replaceAll(',', '');
  } else if (komma >= 0) {
    // Mehrere Kommas können nur Tausenderzeichen sein.
    t = t.indexOf(',') == komma ? t.replaceAll(',', '.') : t.replaceAll(',', '');
  } else if (punkt >= 0) {
    final tausender = t.indexOf('.') != punkt || RegExp(r'^\d{1,3}\.\d{3}$').hasMatch(t);
    if (tausender) t = t.replaceAll('.', '');
  }
  final wert = double.tryParse(t);
  if (wert == null) return null;
  return negativ ? -wert : wert;
}

/// Welche Spalte eines Kontoauszugs was enthält.
class Spaltenzuordnung {
  const Spaltenzuordnung({required this.datum, required this.betrag, this.empfaenger, this.zweck});

  /// Spalte mit dem Buchungstag.
  final int datum;

  /// Spalte mit dem Betrag (mit Vorzeichen).
  final int betrag;

  /// Spalte mit dem Namen des Gegenübers.
  final int? empfaenger;

  /// Spalte mit dem Verwendungszweck.
  final int? zweck;

  /// Dieselbe Zuordnung mit einzelnen anderen Spalten. Für [empfaenger] und
  /// [zweck] steht `-1` für „keine Spalte“.
  Spaltenzuordnung mit({int? datum, int? betrag, int? empfaenger, int? zweck}) => Spaltenzuordnung(
        datum: datum ?? this.datum,
        betrag: betrag ?? this.betrag,
        empfaenger: empfaenger == null ? this.empfaenger : (empfaenger < 0 ? null : empfaenger),
        zweck: zweck == null ? this.zweck : (zweck < 0 ? null : zweck),
      );
}

/// Die Umsätze eines Auszugs zu einer Spaltenzuordnung.
typedef Auszugsumsaetze = ({List<Umsatz> umsaetze, int uebersprungen});

/// Der Kontoauszug einer Bank als CSV-Datei: Kopfzeile, Datenzeilen und der
/// Vorschlag, welche Spalte Buchungstag, Betrag, Empfänger und
/// Verwendungszweck enthält.
class Kontoauszug {
  Kontoauszug._({
    required this.spalten,
    required this.zeilen,
    required this.vorschlag,
    this.soll,
    this.haben,
  });

  /// Die Namen der Spalten, wie sie in der Datei stehen – ohne Kopfzeile
  /// „Spalte 1“, „Spalte 2“ …
  final List<String> spalten;

  /// Die Zeilen unter der Kopfzeile.
  final List<List<String>> zeilen;

  /// Die erkannte Zuordnung der Spalten.
  final Spaltenzuordnung vorschlag;

  /// Getrennte Spalten für Soll und Haben, falls die Bank den Betrag so liefert.
  final int? soll, haben;

  static const _trennzeichen = [';', '\t', ','];

  /// Liest den Text einer CSV-Datei. Zeilen vor der Kopfzeile (Kontoinhaber,
  /// Zeitraum, Saldo …) werden übergangen. Wirft [FormatException], wenn
  /// nirgends ein Buchungstag und ein Betrag zu finden sind.
  factory Kontoauszug.lesen(String text) {
    // Mit Kopfzeile: die erste Zeile, die eine Datums- und eine Betragsspalte nennt.
    for (final t in _trennzeichen) {
      final alle = csvZeilen(text, t);
      final kopf = alle.indexWhere(_istKopfzeile);
      if (kopf < 0) continue;
      final spalten = alle[kopf];
      final namen = [for (final s in spalten) s.toLowerCase()];
      final soll = _finde(namen, [RegExp(r'^soll\b')]);
      final haben = _finde(namen, [RegExp(r'^haben\b')]);
      return Kontoauszug._(
        spalten: spalten,
        zeilen: alle.sublist(kopf + 1),
        soll: soll,
        haben: haben,
        vorschlag: Spaltenzuordnung(
          datum: _finde(namen, _datumsspalten)!,
          betrag: _finde(namen, _betragsspalten) ?? haben!,
          empfaenger: _finde(namen, _empfaengerspalten, ausser: _keinText),
          zweck: _finde(namen, _zweckspalten, ausser: _keinText),
        ),
      );
    }
    // Ohne Kopfzeile: die erste Zeile mit einem Datum und einem Betrag gibt die Spalten vor.
    for (final t in _trennzeichen) {
      final alle = csvZeilen(text, t);
      for (final (nr, zeile) in alle.indexed) {
        final datum = zeile.indexWhere((z) => datumAusBanktext(z) != null);
        if (datum < 0) continue;
        final betrag = zeile.lastIndexWhere(
          (z) => z != zeile[datum] && RegExp('[.,]').hasMatch(z) && betragAusBanktext(z) != null,
        );
        if (betrag < 0) continue;
        // Der längste Text der Zeile ist am ehesten der Verwendungszweck.
        int? zweck;
        for (final (i, z) in zeile.indexed) {
          final istText = datumAusBanktext(z) == null && betragAusBanktext(z) == null;
          if (istText && z.length > (zweck == null ? 0 : zeile[zweck].length)) zweck = i;
        }
        return Kontoauszug._(
          spalten: [for (var i = 1; i <= zeile.length; i++) 'Spalte $i'],
          zeilen: alle.sublist(nr),
          vorschlag: Spaltenzuordnung(datum: datum, betrag: betrag, zweck: zweck),
        );
      }
    }
    throw const FormatException(
      'In der Datei wurden keine Buchungen gefunden – es fehlen Spalten für Buchungstag und '
      'Betrag.',
    );
  }

  static final _datumsspalten = [
    RegExp(r'^buchungstag$'),
    RegExp(r'^buchungsdatum$'),
    RegExp(r'^buchung$'),
    RegExp(r'^datum$'),
    RegExp(r'buchungs?(tag|datum)'),
    RegExp(r'^valuta'),
    RegExp(r'^wertstellung'),
    RegExp(r'^wert$'),
    RegExp(r'datum'),
    RegExp(r'^date$'),
  ];
  static final _betragsspalten = [
    RegExp(r'^betrag$'),
    RegExp(r'^betrag\W'),
    RegExp(r'^umsatz$'),
    RegExp(r'^umsatz\W'),
    RegExp(r'^amount$'),
  ];
  static final _empfaengerspalten = [
    RegExp('beg(ü|ue)nstigter'),
    RegExp('zahlungsbeteiligter'),
    RegExp('auftraggeber'),
    RegExp('empf(ä|ae)nger'),
    RegExp('zahlungspflichtige'),
    RegExp(r'^name$'),
  ];
  static final _zweckspalten = [
    RegExp('verwendungszweck'),
    RegExp('buchungstext'),
    RegExp('beschreibung'),
    RegExp(r'^text$'),
    RegExp('vorgang'),
  ];

  /// Spalten, die zwar passend heißen, aber Kontodaten statt Text enthalten.
  static final _keinText = RegExp('iban|bic|konto|blz|gl(ä|ae)ubiger|mandat|referenz|abweichend');

  static int? _finde(List<String> namen, List<RegExp> muster, {RegExp? ausser}) {
    for (final m in muster) {
      final i = namen.indexWhere((n) => m.hasMatch(n) && !(ausser?.hasMatch(n) ?? false));
      if (i >= 0) return i;
    }
    return null;
  }

  /// Eine Kopfzeile nennt eine Datumsspalte und eine für den Betrag (oder
  /// Soll und Haben) und enthält selbst kein Datum.
  static bool _istKopfzeile(List<String> zeile) {
    if (zeile.length < 2 || zeile.any((z) => datumAusBanktext(z) != null)) return false;
    final namen = [for (final z in zeile) z.toLowerCase()];
    final betrag = _finde(namen, _betragsspalten) != null ||
        (_finde(namen, [RegExp(r'^soll\b')]) != null &&
            _finde(namen, [RegExp(r'^haben\b')]) != null);
    return betrag && _finde(namen, _datumsspalten) != null;
  }

  static String _zelle(List<String> zeile, int? spalte) =>
      spalte == null || spalte >= zeile.length ? '' : zeile[spalte];

  /// Der Betrag einer Zeile. Ist die Betragsspalte leer und liefert die Bank
  /// Soll und Haben getrennt, zählt Haben positiv und Soll negativ.
  double? _betrag(List<String> zeile, int spalte) {
    final direkt = betragAusBanktext(_zelle(zeile, spalte));
    if (soll == null || haben == null || (direkt != null && spalte != haben)) return direkt;
    final imHaben = betragAusBanktext(_zelle(zeile, haben));
    if (imHaben != null && imHaben != 0) return imHaben.abs();
    final imSoll = betragAusBanktext(_zelle(zeile, soll));
    return imSoll == null ? direkt : -imSoll.abs();
  }

  /// Die Umsätze der Datei nach der [zuordnung]. Der Text einer Buchung ist
  /// „Empfänger Verwendungszweck“. Zeilen ohne lesbaren Buchungstag oder
  /// Betrag – etwa eine Saldozeile am Ende – und Beträge von 0 werden
  /// übersprungen und gezählt.
  Auszugsumsaetze umsaetze([Spaltenzuordnung? zuordnung]) {
    final z = zuordnung ?? vorschlag;
    final umsaetze = <Umsatz>[];
    var uebersprungen = 0;
    for (final zeile in zeilen) {
      final tag = datumAusBanktext(_zelle(zeile, z.datum));
      final betrag = _betrag(zeile, z.betrag);
      if (tag == null || betrag == null || betrag == 0) {
        uebersprungen++;
        continue;
      }
      final teile = [
        _zelle(zeile, z.empfaenger),
        if (z.zweck != z.empfaenger) _zelle(zeile, z.zweck),
      ];
      final text = teile
          .where((t) => t.isNotEmpty)
          .join(' ')
          .replaceAll(RegExp(r'\s+'), ' ');
      umsaetze.add(Umsatz(buchungstag: tag, text: text, betrag: betrag));
    }
    return (umsaetze: umsaetze, uebersprungen: uebersprungen);
  }
}
