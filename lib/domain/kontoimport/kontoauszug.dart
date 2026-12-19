import 'dart:convert';

import 'kontoimport.dart';

/// Stand laut Bank aus der Datei; [am] ist null, wenn die Datei keinen Tag
/// nennt.
typedef Bankstand = ({double betrag, DateTime? am});

/// Ein Konto, wie die Erkennung es braucht.
typedef Kontokennung = ({int id, String kennung});

/// Das Konto, dessen Kennung zur IBAN in der Datei passt; null bei keinem
/// oder mehreren.
///
/// Gesucht wird im Vorspann und in Spalten, die „Auftragskonto“ heißen. Jede
/// andere Spalte – auch eine mit „IBAN“ im Namen – nennt das Gegenüber. Eine
/// Kennung passt, wenn ein IBAN-förmiger Teil einer Zelle mit ihr endet; sie
/// zählt erst ab 4 Zeichen, damit kurze Nummern nicht zufällig treffen.
///
/// Erkannt ist das Konto nur, wenn die Datei genau eine IBAN nennt. Eine
/// Vorspannzeile zu einem Abrechnungs-, Referenz-, Verrechnungs- oder
/// Gegenkonto zählt nicht mit: Die Datei einer Kreditkarte nennt dort etwa
/// das Girokonto, von dem ihre Abrechnung abgeht.
int? kontoAusDatei(Kontoauszug auszug, Iterable<Kontokennung> konten) {
  final zellen = [
    for (final zeile in auszug.vorspann)
      if (!_fremdesKonto(zeile)) ...zeile,
    for (final (i, name) in auszug.spalten.indexed)
      if (name.toLowerCase().contains('auftragskonto'))
        for (final zeile in auszug.zeilen)
          if (i < zeile.length) zeile[i],
  ].map(kennungNormal).toList();
  final treffer = <int>{
    for (final k in konten)
      if (kennungNormal(k.kennung) case final kennung
          when kennung.length >= 4 && zellen.any((z) => _ibanEndetMit(z, kennung)))
        k.id,
  };
  if (treffer.length != 1) return null;
  final ibans = {
    for (final z in zellen)
      for (final m in _ibanTeil.allMatches(z)) m[0]!,
  };
  // Folgt einer IBAN in derselben Zelle Text, gehört er nach dem Entfernen
  // des Leerraums mit zum Treffer; zwei IBANs desselben Landes sind gleich
  // lang, also ist ein Text, der mit einer anderen beginnt, dieselbe.
  final verschiedene = ibans.where((a) => !ibans.any((b) => b != a && a.startsWith(b)));
  return verschiedene.length == 1 ? treffer.single : null;
}

/// Vorspannzeilen, die nach ihrer ersten Zelle ein anderes Konto nennen.
bool _fremdesKonto(List<String> zeile) {
  if (zeile.isEmpty) return false;
  final name = zeile.first.toLowerCase();
  return const ['abrechnung', 'referenz', 'verrechnung', 'gegenkonto'].any(name.contains);
}

/// Ohne Leerraum, groß geschrieben.
String kennungNormal(String kennung) => kennung.replaceAll(RegExp(r'\s'), '').toUpperCase();

final _iban = RegExp(r'^[A-Z]{2}\d{2}[A-Z0-9]{11,30}$');

/// IBAN-förmige Teile einer normalisierten Zelle.
final _ibanTeil = RegExp(r'[A-Z]{2}\d{2}[A-Z0-9]{11,30}');

/// Ob [zelle] einen zusammenhängenden Teil enthält, der ganz IBAN-förmig ist
/// und mit [kennung] endet. Das Muster allein fände bei Text hinter der IBAN
/// kein passendes Ende; deshalb geht die Suche von jedem Vorkommen der Kennung
/// aus.
bool _ibanEndetMit(String zelle, String kennung) {
  for (var i = zelle.indexOf(kennung); i >= 0; i = zelle.indexOf(kennung, i + 1)) {
    final bis = i + kennung.length;
    for (var von = bis - 15; von >= 0 && von >= bis - 34; von--) {
      if (_iban.hasMatch(zelle.substring(von, bis))) return true;
    }
  }
  return false;
}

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
  const Spaltenzuordnung({
    required this.datum,
    required this.betrag,
    this.empfaenger,
    this.zweck,
    this.soll,
    this.haben,
    this.status,
    this.umkehren = false,
    this.zweiSpalten = false,
  });

  /// Spalte mit dem Buchungstag.
  final int datum;

  /// In einer Spalte die gewählte Betragsspalte (mit Vorzeichen). In zwei
  /// Spalten gleich [haben], solange Haben gewählt ist; gelesen wird sie dort
  /// nicht.
  final int betrag;

  /// Spalte mit dem Namen des Gegenübers.
  final int? empfaenger;

  /// Spalte mit dem Verwendungszweck.
  final int? zweck;

  /// In zwei Spalten die gewählten Spalten „Abbuchung (Soll)“ und „Gutschrift
  /// (Haben)“. In einer Spalte der unsichtbare Rückfall für leere
  /// Betragszellen; leer, wenn [betrag] selbst die Soll- oder die Haben-Spalte
  /// ist.
  final int? soll, haben;

  /// Spalte mit „gebucht“ oder „vorgemerkt“.
  final int? status;

  /// Dreht jedes Vorzeichen der Datei – für Banken, die Abbuchungen ohne Minus
  /// liefern.
  final bool umkehren;

  /// Der Betrag steht in zwei Spalten, Soll und Haben.
  final bool zweiSpalten;

  /// Dieselbe Zuordnung mit einzelnen anderen Werten. Für [empfaenger],
  /// [zweck], [soll], [haben] und [status] steht `-1` für „keine Spalte“.
  Spaltenzuordnung mit({
    int? datum,
    int? betrag,
    int? empfaenger,
    int? zweck,
    int? soll,
    int? haben,
    int? status,
    bool? umkehren,
    bool? zweiSpalten,
  }) {
    int? wahl(int? neu, int? bisher) => neu == null ? bisher : (neu < 0 ? null : neu);
    return Spaltenzuordnung(
      datum: datum ?? this.datum,
      betrag: betrag ?? this.betrag,
      empfaenger: wahl(empfaenger, this.empfaenger),
      zweck: wahl(zweck, this.zweck),
      soll: wahl(soll, this.soll),
      haben: wahl(haben, this.haben),
      status: wahl(status, this.status),
      umkehren: umkehren ?? this.umkehren,
      zweiSpalten: zweiSpalten ?? this.zweiSpalten,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Spaltenzuordnung &&
      other.datum == datum &&
      other.betrag == betrag &&
      other.empfaenger == empfaenger &&
      other.zweck == zweck &&
      other.soll == soll &&
      other.haben == haben &&
      other.status == status &&
      other.umkehren == umkehren &&
      other.zweiSpalten == zweiSpalten;

  @override
  int get hashCode =>
      Object.hash(datum, betrag, empfaenger, zweck, soll, haben, status, umkehren, zweiSpalten);
}

/// Die Umsätze eines Auszugs zu einer Spaltenzuordnung.
typedef Auszugsumsaetze = ({List<Umsatz> umsaetze, int uebersprungen, int vorgemerkt});

/// Der Kontoauszug einer Bank als CSV-Datei: Kopfzeile, Datenzeilen und der
/// Vorschlag, welche Spalte Buchungstag, Betrag, Empfänger und
/// Verwendungszweck enthält.
class Kontoauszug {
  Kontoauszug._({
    required this.spalten,
    required this.zeilen,
    required this.vorschlag,
    required this.vorspann,
    required this.kopf,
  });

  /// Die Namen der Spalten, wie sie in der Datei stehen – ohne Kopfzeile die
  /// Zellen der Zeile darüber, wenn sie wie Namen aussehen, sonst „Spalte 1“,
  /// „Spalte 2“ …
  final List<String> spalten;

  /// Die Zeilen unter der Kopfzeile.
  final List<List<String>> zeilen;

  /// Die erkannte Zuordnung der Spalten.
  final Spaltenzuordnung vorschlag;

  /// Die Zeilen vor der Kopfzeile bzw. vor der ersten Datenzeile (Kontoinhaber,
  /// Zeitraum, Saldo …); leere Zeilen fehlen.
  final List<List<String>> vorspann;

  /// Mit Kopfzeile gelesen; `false` heißt: Die Spalten sind nur über ihre
  /// Stelle bekannt.
  final bool kopf;

  static const _trennzeichen = [';', '\t', ','];

  /// Liest den Text einer CSV-Datei. Zeilen vor der Kopfzeile (Kontoinhaber,
  /// Zeitraum, Saldo …) stehen in [vorspann]. Wirft [FormatException], wenn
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
      final betrag = _finde(namen, _betragsspalten, ausser: _keinBetrag);
      return Kontoauszug._(
        spalten: spalten,
        zeilen: alle.sublist(kopf + 1),
        vorspann: alle.sublist(0, kopf),
        kopf: true,
        vorschlag: Spaltenzuordnung(
          datum: _finde(namen, _datumsspalten)!,
          // Ohne eigene Betragsspalte nennt die Kopfzeile Soll und Haben.
          betrag: betrag ?? haben!,
          empfaenger: _finde(namen, _empfaengerspalten, ausser: _keinText),
          zweck: _finde(namen, _zweckspalten, ausser: _keinText),
          soll: soll,
          haben: haben,
          status: _finde(namen, [_statusspalte]),
          zweiSpalten: betrag == null,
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
        final vorspann = alle.sublist(0, nr);
        return Kontoauszug._(
          spalten: _rueckfallnamen(vorspann, zeile.length),
          zeilen: alle.sublist(nr),
          vorspann: vorspann,
          kopf: false,
          vorschlag: Spaltenzuordnung(datum: datum, betrag: betrag, zweck: zweck),
        );
      }
    }
    throw const FormatException(
      'In der Datei wurden keine Buchungen gefunden – es fehlen Spalten für Buchungstag und '
      'Betrag.',
    );
  }

  /// Ohne Kopfzeile nennt manche Bank die Spalten trotzdem in der Zeile über
  /// den Daten – nur ohne die Wörter, an denen die Kopfzeile erkannt wird.
  /// Taugt diese Zeile nicht als Namen, heißen die Spalten nach ihrer Stelle.
  static List<String> _rueckfallnamen(List<List<String>> vorspann, int anzahl) {
    final darueber = vorspann.isEmpty ? null : vorspann.last;
    final taugt = darueber != null &&
        darueber.length == anzahl &&
        darueber.every((z) => datumAusBanktext(z) == null && betragAusBanktext(z) == null);
    return taugt ? darueber : [for (var i = 1; i <= anzahl; i++) 'Spalte $i'];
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

  /// Die Spalte, in der die Bank „gebucht“ oder „vorgemerkt“ schreibt. Nur
  /// genau diese Namen – „Umsatzinfo“ enthält anderes.
  static final _statusspalte = RegExp(r'^(status|info|umsatzstatus|buchungsstatus)$');

  /// Betragsspalten in fremder Währung oder vor einer Umrechnung; der Betrag
  /// des Kontos steht woanders.
  static final _keinBetrag = RegExp('fremdw|original|ursprung');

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
    final betrag = _finde(namen, _betragsspalten, ausser: _keinBetrag) != null ||
        (_finde(namen, [RegExp(r'^soll\b')]) != null &&
            _finde(namen, [RegExp(r'^haben\b')]) != null);
    return betrag && _finde(namen, _datumsspalten) != null;
  }

  static String _zelle(List<String> zeile, int? spalte) =>
      spalte == null || spalte >= zeile.length ? '' : zeile[spalte];

  /// Der Betrag einer Zeile. Ist die Betragsspalte leer und liefert die Bank
  /// Soll und Haben getrennt, zählt Haben positiv und Soll negativ. In zwei
  /// Spalten gilt dieselbe Regel, als wäre Haben die Betragsspalte; fehlt dort
  /// Soll oder Haben, ist kein Betrag lesbar.
  double? _betrag(List<String> zeile, Spaltenzuordnung z) {
    final soll = z.soll, haben = z.haben;
    if (z.zweiSpalten && (soll == null || haben == null)) return null;
    final spalte = z.zweiSpalten ? haben! : z.betrag;
    final direkt = betragAusBanktext(_zelle(zeile, spalte));
    if (soll == null || haben == null || (direkt != null && spalte != haben)) return direkt;
    final imHaben = betragAusBanktext(_zelle(zeile, haben));
    if (imHaben != null && imHaben != 0) return imHaben.abs();
    final imSoll = betragAusBanktext(_zelle(zeile, soll));
    return imSoll == null ? direkt : -imSoll.abs();
  }

  static final _vorgemerkt = RegExp('vorgemerkt|vormerkung|pending');

  /// Die Umsätze der Datei nach der [zuordnung]. Der Text einer Buchung ist
  /// „Empfänger Verwendungszweck“. Vorgemerkte Umsätze laut Status-Spalte
  /// werden übersprungen und für sich gezählt; Zeilen ohne lesbaren
  /// Buchungstag oder Betrag – etwa eine Saldozeile am Ende – und Beträge von
  /// 0 werden übersprungen und gezählt.
  Auszugsumsaetze umsaetze([Spaltenzuordnung? zuordnung]) {
    final z = zuordnung ?? vorschlag;
    final umsaetze = <Umsatz>[];
    var uebersprungen = 0;
    var vorgemerkt = 0;
    for (final zeile in zeilen) {
      if (z.status != null && _vorgemerkt.hasMatch(_zelle(zeile, z.status).toLowerCase())) {
        vorgemerkt++;
        continue;
      }
      final tag = datumAusBanktext(_zelle(zeile, z.datum));
      final betrag = _betrag(zeile, z);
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
      umsaetze.add(
        Umsatz(buchungstag: tag, text: text, betrag: z.umkehren ? -betrag : betrag),
      );
    }
    return (umsaetze: umsaetze, uebersprungen: uebersprungen, vorgemerkt: vorgemerkt);
  }

  /// Der Stand laut Bank, wenn die Datei ihn nennt: die erste Saldozeile im
  /// Vorspann oder unter den Zeilen ohne Buchungstag. Alte Salden und Vorträge
  /// zählen nicht. Der Betrag steht rechts vom Wort, der Tag in derselben Zeile
  /// oder als Ende des Zeitraums im Vorspann.
  Bankstand? bankstand(Spaltenzuordnung zuordnung) {
    final kandidaten = [
      ...vorspann,
      for (final zeile in zeilen)
        if (datumAusBanktext(_zelle(zeile, zuordnung.datum)) == null) zeile,
    ];
    final zeile = kandidaten.where(_istSaldozeile).firstOrNull;
    if (zeile == null) return null;
    final wort = zeile.indexWhere((z) => z.trim().isNotEmpty);
    // Eine Datumszelle läse betragAusBanktext als große Zahl.
    final stelle = zeile.indexed.skip(wort + 1).where((e) {
      final z = e.$2;
      return datumAusBanktext(z) == null &&
          RegExp('[.,]').hasMatch(z) &&
          betragAusBanktext(z) != null;
    }).firstOrNull?.$1;
    if (stelle == null) return null;
    final betrag = betragAusBanktext(zeile[stelle])!;

    DateTime? am;
    for (final (i, z) in zeile.indexed) {
      if (i == stelle) continue;
      am = _tageIn(z).firstOrNull;
      if (am != null) break;
    }
    if (am == null) {
      final zeitraum = vorspann.where((v) => _ersteZelle(v).startsWith('zeitraum')).firstOrNull;
      final tage = [for (final z in zeitraum ?? const <String>[]) ..._tageIn(z)];
      if (tage.length >= 2) am = tage[1];
    }
    return (betrag: zuordnung.umkehren ? -betrag : betrag, am: am);
  }

  static final _saldoanfang = ['neuer saldo', 'endsaldo', 'schlusssaldo', 'kontostand', 'saldo'];
  static final _keinSchlusssaldo = RegExp('alt|anfang|vortrag');
  static final _tagesmuster = RegExp(r'\d{1,2}\.\d{1,2}\.\d{2,4}|\d{4}-\d{2}-\d{2}');

  static String _ersteZelle(List<String> zeile) =>
      zeile.map((z) => z.trim().toLowerCase()).where((z) => z.isNotEmpty).firstOrNull ?? '';

  static bool _istSaldozeile(List<String> zeile) {
    final erste = _ersteZelle(zeile);
    return _saldoanfang.any(erste.startsWith) && !_keinSchlusssaldo.hasMatch(erste);
  }

  /// Die lesbaren Tage einer Zelle: die ganze Zelle oder Teile von ihr.
  static List<DateTime> _tageIn(String zelle) {
    final ganz = datumAusBanktext(zelle);
    if (ganz != null) return [ganz];
    return [
      for (final m in _tagesmuster.allMatches(zelle)) ?datumAusBanktext(m[0]!),
    ];
  }
}
