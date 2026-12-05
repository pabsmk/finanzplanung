import 'package:intl/intl.dart';

final _datum = DateFormat('dd.MM.yyyy');
final _euro = NumberFormat.currency(locale: 'de_DE', symbol: '€');
final _euroGanz = NumberFormat.currency(locale: 'de_DE', symbol: '€', decimalDigits: 0);
final _monat = DateFormat('MM/yyyy');
final _zahl = NumberFormat('#,##0.00', 'de_DE');
final _zahlKurz = NumberFormat('#,##0.##', 'de_DE');
final _ganz = NumberFormat('#,##0', 'de_DE');
final _eineStelle = NumberFormat('#,##0.0', 'de_DE');
final _zahlGenau = NumberFormat('#,##0.######', 'de_DE');

/// Datum in deutscher Schreibweise, z. B. `03.12.2026`.
String datumText(DateTime d) => _datum.format(d);

/// Betrag mit Währung, z. B. `1.234,50 €`.
String euro(double betrag) => _euro.format(betrag);

/// Betrag ohne Cent für Achsen und Hinweise, z. B. `18.000 €`.
String euroGanz(double betrag) => _euroGanz.format(betrag);

/// Monat eines Datums, z. B. `12/2026`.
String monatText(DateTime d) => _monat.format(d);

const _monatsnamen = [
  'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni',
  'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember',
];

/// Ausgeschriebener Monat eines Datums, z. B. `Dezember 2026`.
String monatLang(DateTime d) => '${_monatsnamen[d.month - 1]} ${d.year}';

/// Betrag ohne Währung für Eingabefelder, z. B. `1.234,50`.
String zahlText(double wert) => _zahl.format(wert);

/// Auf ganze Euro gerundeter Betrag ohne Währung für dichte Tabellen, z. B.
/// `7.114`; null erscheint wie in der Finanzmappe als Strich.
String betragGanz(double betrag) {
  final gerundet = betrag.roundToDouble();
  return gerundet == 0 ? '–' : _ganz.format(gerundet);
}

/// Betrag mit Vorzeichen, z. B. `+420,00 €` für ein Guthaben.
String euroMitVorzeichen(double betrag) => betrag > 0 ? '+${euro(betrag)}' : euro(betrag);

/// Zahl ohne überflüssige Nachkommastellen für Eingabefelder, z. B. `4,9`.
String zahlKurz(double wert) => _zahlKurz.format(wert);

/// Zahl mit genau einer Nachkommastelle, z. B. `9,6`.
String zahlEineStelle(double wert) => _eineStelle.format(wert);

/// Zahl mit bis zu sechs Nachkommastellen, z. B. für Steuerparameter: `14,6`.
String zahlGenau(double wert) => _zahlGenau.format(wert);

final _preis = NumberFormat('#,##0.00##', 'de_DE');

/// Preis je Einheit mit zwei bis vier Nachkommastellen, in Cent oder Euro:
/// `32,50 ct/kWh`, `0,3245 €/kWh`, `2,15 €/m³`. [euroJeEinheit] ist immer in
/// Euro; ohne [einheit] entfällt der Schrägstrich.
String preisJeEinheit(double euroJeEinheit, {required bool inCent, String einheit = ''}) {
  final zahl = _preis.format(inCent ? euroJeEinheit * 100 : euroJeEinheit);
  return '$zahl ${inCent ? 'ct' : '€'}${einheit.isEmpty ? '' : '/$einheit'}';
}

/// Veränderung als Anteil mit Vorzeichen, z. B. `+7,8 %` oder `−3,0 %`.
String prozentMitVorzeichen(double anteil) {
  final text = prozent(anteil.abs(), nachkommastellen: 1);
  return anteil > 0
      ? '+$text'
      : anteil < 0
          ? '−$text'
          : text;
}

/// Anteil als Prozentwert, z. B. `prozent(0.049, nachkommastellen: 1)` → `4,9 %`.
String prozent(double anteil, {int nachkommastellen = 0}) =>
    NumberFormat.decimalPercentPattern(locale: 'de_DE', decimalDigits: nachkommastellen)
        .format(anteil);

/// Liest eine Zahl in deutscher Schreibweise (`1.234,50`, `92,5`, `92 €`, `4,9 %`).
///
/// Ein einzelner Punkt mit höchstens zwei Nachkommastellen (`92.5`) gilt als
/// Dezimalpunkt, sonst sind Punkte Tausendertrennzeichen. Unlesbares ergibt
/// `null`.
double? zahlAusText(String text) {
  var t = text.replaceAll(RegExp(r'[\s\u00A0€%]'), '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (!RegExp(r'^-?\d+\.\d{1,2}$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  return double.tryParse(t);
}

/// Liest ein Datum der Form `TT.MM.JJJJ`; ungültige Kalendertage ergeben `null`.
DateTime? datumAusText(String text) {
  final m = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$').firstMatch(text.trim());
  if (m == null) return null;
  final tag = int.parse(m[1]!), monat = int.parse(m[2]!), jahr = int.parse(m[3]!);
  final d = DateTime.utc(jahr, monat, tag);
  // DateTime rechnet den 31.02. stillschweigend in den März um.
  return (d.day == tag && d.month == monat) ? d : null;
}

/// Abstand eines Termins zum Stichtag in Worten: „in 28 Tagen“, „heute“,
/// „vor 19 Tagen“.
String faelligText(int tage) => switch (tage) {
      0 => 'heute',
      1 => 'morgen',
      -1 => 'gestern',
      > 1 => 'in $tage Tagen',
      _ => 'vor ${-tage} Tagen',
    };
