import 'package:intl/intl.dart';

import 'excel/runden.dart';

final _datum = DateFormat('dd.MM.yyyy');
final _euro = NumberFormat.currency(locale: 'de_DE', symbol: '€');
final _euroGanz = NumberFormat.currency(locale: 'de_DE', symbol: '€', decimalDigits: 0);
final _ohneTausender = NumberFormat('0.00', 'de_DE');
final _monat = DateFormat('MM/yyyy');
final _zahl = NumberFormat('#,##0.00', 'de_DE');
final _zahlKurz = NumberFormat('#,##0.##', 'de_DE');
final _ganz = NumberFormat('#,##0', 'de_DE');
final _eineStelle = NumberFormat('#,##0.0', 'de_DE');
final _zahlGenau = NumberFormat('#,##0.######', 'de_DE');

/// Datum in deutscher Schreibweise, z. B. `03.12.2026`.
String datumText(DateTime d) => _datum.format(d);

final _uhrzeit = DateFormat('HH:mm');

/// Uhrzeit eines Zeitpunkts, z. B. `09:30 Uhr`.
String uhrzeitVon(DateTime d) => '${_uhrzeit.format(d)} Uhr';

/// Datum mit Uhrzeit, z. B. `05.12.2026, 09:30 Uhr`.
String zeitpunktText(DateTime d) => '${_datum.format(d)}, ${uhrzeitVon(d)}';

/// Zeitpunkt [d] von [jetzt] aus gesehen: `heute, 08:12 Uhr`, `gestern, 07:55
/// Uhr`, sonst `03.12.2026, 19:40 Uhr`. Ohne [mitUhrzeit] nur `heute`,
/// `gestern` oder das Datum.
String zeitpunktNah(DateTime d, DateTime jetzt, {bool mitUhrzeit = true}) {
  final tag = DateTime(d.year, d.month, d.day);
  final heute = DateTime(jetzt.year, jetzt.month, jetzt.day);
  final String datum;
  if (tag == heute) {
    datum = 'heute';
  } else if (tag == DateTime(heute.year, heute.month, heute.day - 1)) {
    datum = 'gestern';
  } else {
    datum = _datum.format(d);
  }
  return mitUhrzeit ? '$datum, ${uhrzeitVon(d)}' : datum;
}

/// Größe einer Datei: unter einem Megabyte in ganzen Kilobyte (`512 KB`),
/// sonst in Megabyte mit einer Nachkommastelle (`1,2 MB`).
String dateigroesse(int bytes) {
  // Aufgerundet wie im Explorer: Eine Datei mit Inhalt hat nie „0 KB“.
  final kilobyte = (bytes / 1024).ceil();
  if (kilobyte < 1024) return '$kilobyte KB';
  return '${_eineStelle.format(bytes / (1024 * 1024))} MB';
}

/// Betrag mit Währung, z. B. `1.234,50 €`.
String euro(double betrag) => _ohneMinusVorNull(_euro, betrag);

/// Betrag ohne Cent für Achsen und Hinweise, z. B. `18.000 €`.
String euroGanz(double betrag) => _ohneMinusVorNull(_euroGanz, betrag);

/// Betrag ohne Tausenderpunkt und ohne Währung, z. B. `1234,50`: So bleibt er
/// in einer Datei oder in der Zwischenablage für ein Tabellenprogramm eine Zahl.
String betragOhneTausender(double betrag) => _ohneMinusVorNull(_ohneTausender, betrag);

/// Ein negativer Betrag, der gerundet null ergibt, erscheint ohne Minus: Summen
/// mit Erstattungen hinterlassen als Gleitkommazahl oft einen winzigen Rest unter
/// null. Verglichen wird der Text, damit die Rundung die des Formats bleibt.
String _ohneMinusVorNull(NumberFormat format, double betrag) {
  if (betrag.isNegative) {
    final nullText = format.format(0);
    if (format.format(-betrag) == nullText) return nullText;
  }
  return format.format(betrag);
}

/// Monat eines Datums, z. B. `12/2026`.
String monatText(DateTime d) => _monat.format(d);

const _monatsnamen = [
  'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni',
  'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember',
];

/// Ausgeschriebener Monat eines Datums, z. B. `Dezember 2026`.
String monatLang(DateTime d) => '${_monatsnamen[d.month - 1]} ${d.year}';

const _wochentage = [
  'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag',
];

/// Tag mit ausgeschriebenem Wochentag, z. B. `Dienstag, 02.01.2029`.
String tagLang(DateTime d) => '${_wochentage[d.weekday - 1]}, ${datumText(d)}';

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

/// Eine Anzahl mit Punkt als Tausendertrenner, z. B. „1.874“.
String ganzzahlText(int n) => _ganz.format(n);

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
/// Dezimalpunkt, sonst sind Punkte Tausendertrennzeichen. Unlesbares oder nicht
/// Endliches („Infinity“, „NaN“, `1e999`) ergibt `null`.
double? zahlAusText(String text) {
  final zahl = _zahlAus(text);
  return zahl != null && zahl.isFinite ? zahl : null;
}

/// Ab hier ist eine Zahl für ein Betragsfeld zu groß: mehr als 15 Stellen vor dem
/// Komma.
const _zuGrossAb = 1e15;

/// Die Meldung am Feld, wenn [zahlZuGross] zutrifft.
const zahlZuGrossText = 'Die Zahl ist zu groß';

/// Ob in [text] eine Zahl steht, die ein Betragsfeld nicht annimmt, weil sie –
/// ohne Vorzeichen – zu groß ist. Darüber gehen Cent verloren, und Summen, die
/// daraus entstehen, werden falsch oder unendlich. Das gilt auch für so viele
/// Ziffern, dass [zahlAusText] sie nicht mehr lesen kann, und für eine Zahl knapp
/// darunter, die auf den Cent gerundet – so wird sie gespeichert – zu groß ist.
bool zahlZuGross(String? text) {
  final zahl = _zahlAus(text ?? '');
  if (zahl == null) return false;
  final zuGross = zahl.abs() >= _zuGrossAb || round(zahl.abs(), 2) >= _zuGrossAb;
  // „Infinity“ ist keine Zahl, sondern ein Wort.
  return zuGross && text!.contains(RegExp(r'\d'));
}

/// Die Zahl in [text], auch wenn sie nicht endlich ist.
double? _zahlAus(String text) {
  var t = text.replaceAll(RegExp(r'[\s\u00A0€%]'), '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (!RegExp(r'^-?\d+\.\d{1,2}$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  return double.tryParse(t);
}

/// Wie ein Datumsfeld eine Kurzform ohne Jahr („5.12.“) versteht.
enum Datumsart {
  /// Etwas, das geschehen ist (gebucht, gezahlt, abgelesen): Das Datum liegt
  /// höchstens 31 Tage nach dem Stichtag, sonst im Vorjahr.
  vergangen,

  /// Etwas, das ansteht (ein Termin): Das Datum liegt höchstens 31 Tage vor
  /// dem Stichtag, sonst im Folgejahr.
  kuenftig,

  /// Das Jahr des Stichtags.
  frei,
}

/// Höchstens so viele Tage darf eine Kurzform gegen ihre [Datumsart] laufen,
/// bevor sie das Jahr wechselt – ein Nachtrag für die letzten Wochen, ein
/// Termin, der gerade verstrichen ist.
const _kulanzTage = 31;

/// Liest ein Datum der Form `TT.MM.JJJJ`, `TT.MM.JJ` oder `TT.MM.` (auch ohne
/// Schlusspunkt). Zwei Ziffern meinen 20JJ; ein getipptes Jahr gilt immer
/// wörtlich. Ungültige Kalendertage ergeben `null`.
///
/// Ohne Jahr entscheidet die [art], bezogen auf den [stichtag]:
/// - [Datumsart.vergangen]: am 02.01.2027 ist „31.12.“ der 31.12.2026,
///   „20.1.“ der 20.01.2027;
/// - [Datumsart.kuenftig]: am 20.12.2026 ist „15.1.“ der 15.01.2027,
///   „5.12.“ der 05.12.2026;
/// - [Datumsart.frei]: das Jahr des Stichtags – am 02.01.2027 ist „31.12.“
///   der 31.12.2027.
///
/// Der 29.2. gilt nur, wenn es ihn im so bestimmten Jahr gibt.
DateTime? datumAusText(
  String text, {
  required DateTime stichtag,
  Datumsart art = Datumsart.frei,
}) {
  final m = RegExp(r'^(\d{1,2})\.(\d{1,2})(?:\.(\d{2}|\d{4})?)?$').firstMatch(text.trim());
  if (m == null) return null;
  final tag = int.parse(m[1]!), monat = int.parse(m[2]!);
  final j = m[3];
  final volljahr = j == null
      ? _jahrNachArt(tag, monat, stichtag, art)
      : (j.length == 2 ? 2000 + int.parse(j) : int.parse(j));
  final d = DateTime.utc(volljahr, monat, tag);
  // DateTime rechnet den 31.02. stillschweigend in den März um.
  return (d.day == tag && d.month == monat) ? d : null;
}

/// Jahr einer Kurzform ohne Jahr. Einen Tag, den es im Jahr des Stichtags
/// nicht gibt (29.2.), rechnet DateTime in den Folgetag um; für den Abstand
/// ist das der Tag nach dem 28.2. – genau dort läge er. Ob es ihn gibt,
/// prüft erst [datumAusText] im so bestimmten Jahr.
int _jahrNachArt(int tag, int monat, DateTime stichtag, Datumsart art) {
  final jahr = stichtag.year;
  if (art == Datumsart.frei || monat < 1 || monat > 12 || tag < 1 || tag > 31) return jahr;
  final heute = DateTime.utc(jahr, stichtag.month, stichtag.day);
  final abstand = DateTime.utc(jahr, monat, tag).difference(heute).inDays;
  return switch (art) {
    Datumsart.vergangen when abstand > _kulanzTage => jahr - 1,
    Datumsart.kuenftig when abstand < -_kulanzTage => jahr + 1,
    _ => jahr,
  };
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

/// Ein Fehler, wie ihn ein Dialog in Klammern nennt: nur die erste Zeile,
/// höchstens 200 Zeichen. Ein Fehler der Datenbank führt in den Zeilen danach
/// die Anweisung und ihre Werte auf – die gehören nicht vor die Augen des
/// Nutzers. Ein einzeiliger Fehler bis 200 Zeichen bleibt, wie er ist.
String fehlerKurz(Object fehler) {
  final text = '$fehler';
  final umbruch = text.indexOf('\n');
  final zeile = umbruch < 0 ? text : text.substring(0, umbruch).trimRight();
  return zeile.length <= 200 ? zeile : '${zeile.substring(0, 200)}…';
}
