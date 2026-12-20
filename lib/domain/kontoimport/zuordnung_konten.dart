/// Überträge zwischen den eigenen Konten beim Einlesen: Welche offene
/// Importzeile die andere Seite einer Buchung, einer Zahlung oder einer
/// anderen Zeile ist, und wie sie deshalb eingeordnet wird.
///
/// Alles hier ist reine Rechnung über alle Konten zugleich. Die Datei hängt
/// weder von drift noch von Flutter noch von der Datenbank ab; wer mit
/// Datenbankzeilen rechnet, übergibt ihre Merkmale als [Uebertragslage].
/// Keine Funktion schreibt: Änderungen stehen höchstens als Werte da.
library;

import '../../core/excel/datum.dart';
import '../konten/konten.dart';
import '../konten/kontostand.dart';
import '../konten/umbuchungspaare.dart';
import 'kontoimport.dart';
import 'wiedererkennung.dart';

// Typen und Kategorien des Haushaltsbuchs; die Datei liest bewusst nichts aus
// lib/data und führt deshalb dieselben Werte selbst.
const _ausgabe = 'Ausgabe';
const _einnahme = 'Einnahme';
const _erstattung = 'Erstattung';
const _umbuchungAbgang = 'Umbuchung (Abgang)';
const _umbuchungZugang = 'Umbuchung (Zugang)';
const _kategorieUmbuchung = 'Umbuchung';
const _kategorieKreditraten = 'Kreditraten';

// ---------------------------------------------------------------------------
// Eingaben
// ---------------------------------------------------------------------------

enum Knotenart { zeile, buchung, zahlung }

/// Eine Seite: offene Importzeile, Buchung oder Zahlung. ids sind je Art getrennt.
typedef Knoten = ({Knotenart art, int id});

/// Ein geführtes Konto. [bestand] kennzeichnet das Konto aus der Umstellung;
/// [hatAnfangsstand] ist wahr, wenn Anfangsstand und Anfangsdatum gesetzt sind.
typedef Kontoangabe = ({
  int id,
  bool bestand,
  String name,
  String art,
  bool hatAnfangsstand,
  DateTime? anfangsstandAm,
  DateTime? geschlossenAm,
  bool hauptkonto,
  int position,
});

/// Ein Stichwort. [vertrag] ist die gemerkte Zuordnung nur bei einer
/// Vertragszahlung, [kredit] wahr bei Kreditrate oder Sondertilgung.
typedef Stichwortkern = ({
  int id,
  int position,
  String stichwort,
  String kategorie,
  Importziel ziel,
  String? vertrag,
  bool kredit,
  int? gegenkontoId,
  bool nurText,
  bool keinUebertrag,
});

typedef Vertragskern = ({String name, String kategorie, int? zielkontoId});

/// Eine Buchung des Haushaltsbuchs. [kontoId] ist schon übersetzt (eine leere
/// Kontospalte heißt das Konto aus der Umstellung), [vorzeichen] ist das
/// Kontovorzeichen ihres Typs, [cent] der Betrag ohne Vorzeichen, [text] die
/// Beschreibung.
typedef Buchungskern = ({
  int id,
  int kontoId,
  DateTime datum,
  int cent,
  String typ,
  int vorzeichen,
  String kategorie,
  int? gegenkontoId,
  String text,
});

/// Eine Zahlung auf einen Vertrag oder Kredit. [vertrag] ist ihre Zuordnung,
/// [kreditrate] wahr für jede Zahlung, die keine Vertragszahlung ist, [text]
/// ihre Notiz.
typedef Zahlungskern = ({
  int id,
  int kontoId,
  DateTime datum,
  int cent,
  bool? zufluss,
  String vertrag,
  bool kreditrate,
  String text,
});

/// Eine offene Importzeile. [betrag] trägt das Vorzeichen (über 0 ist ein
/// Zugang); [gegenkontoManuell] ist null ohne Wahl und [gegenkontoKeines] für
/// „ausdrücklich keines“.
typedef Zeilenkern = ({
  int id,
  int kontoId,
  DateTime datum,
  double betrag,
  String text,
  String kategorieManuell,
  int? gegenkontoManuell,
});

/// Ein eingelesener Zeitraum eines Kontos.
typedef Einlesezeitraum = ({int kontoId, DateTime von, DateTime bis});

/// Was die Rechnung über alle offenen Zeilen zugleich braucht. Listen nach id
/// aufsteigend, [stichworte] nach position aufsteigend. Die Lage wird nach dem
/// Bauen nicht mehr verändert; die Rechnung merkt sich deshalb Nachschlagewerte
/// je Lage.
class Uebertragslage {
  const Uebertragslage({
    required this.konten,
    required this.stichworte,
    required this.vertraege,
    required this.buchungen,
    required this.zahlungen,
    required this.zeilen,
    required this.belegt,
    required this.einlesezeitraeume,
    required this.einnahmen,
    required this.ausgaben,
    required this.stichtag,
    required this.abgeschlosseneJahre,
  });

  final List<Kontoangabe> konten;
  final List<Stichwortkern> stichworte;

  /// Verträge nach ihrem Namen.
  final Map<String, Vertragskern> vertraege;
  final List<Buchungskern> buchungen;
  final List<Zahlungskern> zahlungen;
  final List<Zeilenkern> zeilen;

  /// Buchungen und Zahlungen, die ein gültiger Eintrag des Importverlaufs als
  /// übernommen oder erledigt nennt.
  final Set<Knoten> belegt;
  final List<Einlesezeitraum> einlesezeitraeume;

  /// Die Kategorienlisten wie bei der Regel für Importzeilen.
  final List<String> einnahmen, ausgaben;
  final DateTime stichtag;
  final Set<int> abgeschlosseneJahre;

  /// Das Konto mit dieser id; null, wenn es nicht in [konten] steht.
  Kontoangabe? konto(int id) => _index(this).konten[id];

  /// Gibt es mindestens zwei Konten (geschlossene zählen mit)?
  bool get mehrereKonten => konten.length >= 2;

  /// Haben mindestens zwei Konten einen Anfangsstand?
  bool get mehrereMitAnfangsstand => konten.where((k) => k.hatAnfangsstand).length >= 2;

  /// Das offene Hauptkonto, sonst das offene Konto aus der Umstellung, sonst
  /// das erste offene Konto; null ohne offenes Konto.
  int? get hauptkonto => hauptkontoId([
        for (final k in konten)
          (
            id: k.id,
            bestand: k.bestand,
            hauptkonto: k.hauptkonto,
            geschlossenAm: k.geschlossenAm,
            position: k.position,
          ),
      ]);
}

/// Das Ergebnis der Einordnung ohne Konten für eine Zeile: die Felder der Regel
/// für Importzeilen und der Vertrag der Zahlungszuordnung (nur bei einem Abgang
/// mit Ziel Zahlungen, sonst null).
typedef Grundregel = ({
  Importstatus status,
  String? typ,
  String? kategorie,
  Importziel ziel,
  Kategoriegrund grund,
  bool vertragspartner,
  String? vertrag,
});

// ---------------------------------------------------------------------------
// Werte
// ---------------------------------------------------------------------------

/// Warum eine Importzeile keine Kategorie bekommt, obwohl ein Stichwort passt
/// oder von Hand eine Kategorie gewählt ist.
enum Kategoriegrund {
  /// Kein besonderer Grund (die Kategorie steht fest, oder nichts passt).
  keiner,

  /// Eingang, das passende Stichwort hat die Kategorie „Kreditraten“.
  kreditratenStichwort,

  /// Eingang, von Hand ist „Kreditraten“ gewählt (alte Handwahl).
  kreditratenHandwahl,

  /// Eingang vom Vertragspartner; „Sonstiges“ fehlt in den Einnahmen.
  sonstigesFehlt,

  /// Ab zwei Konten: Ob die Zeile Geld von einem eigenen Konto ist, lässt sich
  /// nicht sagen.
  gegenseiteUnklar,

  /// Ab zwei Konten: Das passende Stichwort passt nicht zu Richtung oder Konto
  /// der Zeile.
  stichwortWiderspricht,
}

/// Wie sicher ein zugeteiltes Paar ist: stimmig (still eingeordnet) oder nur
/// möglich (der Nutzer entscheidet).
enum Paarart { stimmig, moeglich }

/// Warum eine Zeile zurückgehalten wird; [keiner], wenn sie es nicht wird.
enum Halt { keiner, moeglich, mehrdeutig, gleichesStichwort, wieFrueher, gleicherUmsatz }

/// Welcher Anlass den Grund gesetzt hat; wählt Kurzgrund und Band.
enum Uebertragsgrund {
  abgangAufSparkonto,
  zugangOhneBeleg,
  zugangNenntAnderesKonto,
  vertragZahltAufAnderesKonto,
  abgangMitZugangsstichwort,
  ausgabeAufNichtSparkonto,
  zugangAufSammelkonto,
  stichwortEinerSparrate,
}

/// Zuteilung einer Zeile: [kandidat] ist null genau bei [mehrdeutig]; [grad]
/// ist der Erklärungsgrad des Paars (0 bis 4), bei [mehrdeutig] der der
/// gleichrangigen Kanten; [erklaert] und [eindeutig] sind bei [mehrdeutig]
/// falsch. [kandidaten] sind alle Kandidaten der Zeile in ihrer Reihenfolge.
typedef Zuteilung = ({
  bool mehrdeutig,
  Knoten? kandidat,
  int grad,
  bool erklaert,
  bool eindeutig,
  List<Knoten> kandidaten,
});

/// Die Einordnung einer offenen Zeile über alle Konten.
class Zuordnung {
  const Zuordnung({
    required this.zeileId,
    required this.stufe,
    required this.ueberStufe4,
    required this.status,
    required this.typ,
    required this.kategorie,
    required this.ziel,
    required this.vertrag,
    required this.grund,
    required this.uebertragsgrund,
    required this.vertragspartner,
    required this.gegenkontoId,
    required this.halt,
    required this.gegenkontoWieFrueher,
    required this.zuteilung,
    required this.paarart,
    required this.stichwort,
    required this.basis,
    required this.ausStufe7,
    required this.fensterZwilling,
    required this.gleicherUmsatz,
  });

  final int zeileId;

  /// 1 bis 8; ging die Zeile über ein mögliches oder mehrdeutiges Paar, die
  /// Folgestufe 5 bis 8.
  final int stufe;

  /// Die Zeile ging über ein mögliches oder mehrdeutiges Paar.
  final bool ueberStufe4;

  /// „5“ oder „4→7“.
  String get stufenname => ueberStufe4 ? '4→$stufe' : '$stufe';

  final Importstatus status;
  final String? typ, kategorie;
  final Importziel ziel;
  final String? vertrag;
  final Kategoriegrund grund;

  /// Nicht null genau bei [Kategoriegrund.gegenseiteUnklar] und
  /// [Kategoriegrund.stichwortWiderspricht]; die Stufe trägt ihn ein.
  final Uebertragsgrund? uebertragsgrund;
  final bool vertragspartner;

  /// Das Gegenkonto, mit dem die Zeile übernommen wird.
  final int? gegenkontoId;
  final Halt halt;

  /// Das Konto der früheren Umbuchung; nur bei [Halt.wieFrueher].
  final int? gegenkontoWieFrueher;

  /// null, wenn die Zeile keine Kandidaten hat.
  final Zuteilung? zuteilung;

  /// null ohne zugeteiltes Paar.
  final Paarart? paarart;

  /// Das erste Stichwort des Banktexts.
  final Stichwortkern? stichwort;

  /// Das Ergebnis der Einordnung ohne Konten.
  final Grundregel basis;

  /// Das Ergebnis stammt aus der Stufe „ein Stichwort passt“.
  final bool ausStufe7;

  /// Eine Buchung, die die Zeile schon abbildet, ohne am selben Tag zu liegen.
  final Knoten? fensterZwilling;

  /// Buchungen und Zahlungen auf anderen Konten mit gleichem Umsatz, die
  /// nächste zuerst.
  final List<Knoten> gleicherUmsatz;

  /// Eine Kopie mit anderem Halt; die übrigen Felder bleiben.
  Zuordnung copyWith({Halt? halt, int? gegenkontoWieFrueher, List<Knoten>? gleicherUmsatz}) =>
      Zuordnung(
        zeileId: zeileId,
        stufe: stufe,
        ueberStufe4: ueberStufe4,
        status: status,
        typ: typ,
        kategorie: kategorie,
        ziel: ziel,
        vertrag: vertrag,
        grund: grund,
        uebertragsgrund: uebertragsgrund,
        vertragspartner: vertragspartner,
        gegenkontoId: gegenkontoId,
        halt: halt ?? this.halt,
        gegenkontoWieFrueher: gegenkontoWieFrueher ?? this.gegenkontoWieFrueher,
        zuteilung: zuteilung,
        paarart: paarart,
        stichwort: stichwort,
        basis: basis,
        ausStufe7: ausStufe7,
        fensterZwilling: fensterZwilling,
        gleicherUmsatz: gleicherUmsatz ?? this.gleicherUmsatz,
      );
}

// ---------------------------------------------------------------------------
// Text und Stichwort
// ---------------------------------------------------------------------------

/// Leerraum nach Unicode; bewusst nicht `\s`, das auch an U+FEFF trennt.
final _leerraum = RegExp(
    '[\\t\\n\\v\\f\\r \\u0085\\u00A0\\u1680\\u2000-\\u200A\\u2028\\u2029\\u202F\\u205F\\u3000]+');
final _ziffer = RegExp(r'\p{Nd}', unicode: true);
final _kartengruppenwort = RegExp(r'^[0-9x*]+$');
final _maskeMitZiffern = RegExp(r'[0-9][x*]{4,}[0-9]');
final _maskeVorn = RegExp(r'[x*]{4,}[0-9]{4}');
final _datumImWort = RegExp(r'(?<![0-9])(?:[0-9]{2}\.[0-9]{2}\.[0-9]{4}|[0-9]{4}-[0-9]{2}-[0-9]{2}'
    r'|[0-9]{2}/[0-9]{2}/[0-9]{4}|[0-9]{2}-[0-9]{2}-[0-9]{4}|[0-9]{8})(?![0-9])');

/// Die Formen eines Datums mit der Stelle von Tag, Monat und Jahr.
final _datumsformen = <(RegExp, int, int, int)>[
  (RegExp(r'^([0-9]{2})\.([0-9]{2})\.([0-9]{4})$'), 1, 2, 3),
  (RegExp(r'^([0-9]{4})-([0-9]{2})-([0-9]{2})$'), 3, 2, 1),
  (RegExp(r'^([0-9]{2})/([0-9]{2})/([0-9]{4})$'), 1, 2, 3),
  (RegExp(r'^([0-9]{4})([0-9]{2})([0-9]{2})$'), 3, 2, 1),
  (RegExp(r'^([0-9]{2})([0-9]{2})([0-9]{4})$'), 1, 2, 3),
  (RegExp(r'^([0-9]{2})-([0-9]{2})-([0-9]{4})$'), 1, 2, 3),
];

/// Monatsnamen, die beim Vergleich ganzer Banktexte entfallen. „jan“ ohne
/// Punkt fehlt mit Absicht: Es ist auch ein Vorname.
const _monatsnamen = {
  'januar', 'februar', 'märz', 'maerz', 'april', 'mai', 'juni', 'juli', 'august',
  'september', 'oktober', 'november', 'dezember',
  'jan.', 'feb.', 'mär.', 'mrz.', 'apr.', 'jun.', 'jul.', 'aug.', 'sep.', 'sept.', 'okt.',
  'nov.', 'dez.',
  'feb', 'mär', 'mrz', 'apr', 'jun', 'jul', 'aug', 'sep', 'sept', 'okt', 'nov', 'dez',
};

bool _maske(String wort) => wort.contains('x') || wort.contains('*');

/// Ob [s] als Ganzes ein Datum ist (TT.MM.JJJJ, JJJJ-MM-TT, TT/MM/JJJJ,
/// TT-MM-JJJJ, JJJJMMTT oder TTMMJJJJ) mit gültigem Kalendertag im Jahr 1900
/// bis 2099.
bool istDatum(String s) {
  for (final (muster, tag, monat, jahr) in _datumsformen) {
    final m = muster.firstMatch(s);
    if (m == null) continue;
    final t = int.parse(m.group(tag)!);
    final mo = int.parse(m.group(monat)!);
    final j = int.parse(m.group(jahr)!);
    if (j < 1900 || j > 2099 || mo < 1 || mo > 12 || t < 1) continue;
    if (t <= tageImMonat(j, mo)) return true;
  }
  return false;
}

/// Ob ein Wort eine Kennnummer ist (Konto- oder Kartennummer): Es enthält eine
/// maskierte Kartennummer oder hat ohne seine Daten noch mindestens acht
/// Ziffern.
bool istKennnummer(String wort) {
  if (_maskeMitZiffern.hasMatch(wort) || _maskeVorn.hasMatch(wort)) return true;
  final rest = wort.replaceAllMapped(
      _datumImWort, (m) => istDatum(m.group(0)!) ? '' : m.group(0)!);
  return _ziffer.allMatches(rest).length >= 8;
}

/// Die Stellen (von, bis) der Kartengruppe in einer Folge von Wörtern aus
/// Ziffern und Maskenzeichen; null ohne Maskenzeichen.
(int, int)? _kartengruppe(List<String> gruppe) {
  int? von, bis;
  for (var k = 0; k < gruppe.length; k++) {
    if (!_maske(gruppe[k])) continue;
    von ??= k;
    bis = k;
  }
  if (von == null || bis == null) return null;
  // Höchstens ein Wort davor und eines dahinter gehört dazu, außer es ist ein Datum.
  if (von > 0 && !istDatum(gruppe[von - 1])) von--;
  if (bis + 1 < gruppe.length && !istDatum(gruppe[bis + 1])) bis++;
  return (von, bis);
}

/// Die festen Wörter eines Banktexts: klein geschrieben, an Leerraum zerlegt,
/// ohne Wörter mit Ziffern (außer Kennnummern) und ohne Monatsnamen. Eine
/// gruppierte Kartennummer zählt als ein Wort.
List<String> festeWoerter(String text) {
  final woerter = [
    for (final w in text.toLowerCase().split(_leerraum))
      if (w.isNotEmpty) w,
  ];
  final ergebnis = <String>[];
  var i = 0;
  while (i < woerter.length) {
    final w = woerter[i];
    if (_kartengruppenwort.hasMatch(w)) {
      var j = i;
      while (j < woerter.length && _kartengruppenwort.hasMatch(woerter[j])) {
        j++;
      }
      final gruppe = woerter.sublist(i, j);
      final grenzen = _kartengruppe(gruppe);
      if (grenzen != null && grenzen.$2 - grenzen.$1 >= 1) {
        final (von, bis) = grenzen;
        // Die Wörter davor bestehen nur aus Ziffern; es bleiben die Kennnummern.
        ergebnis.addAll(gruppe.take(von).where(istKennnummer));
        ergebnis.add(gruppe.sublist(von, bis + 1).join(' '));
        i += bis + 1;
        continue;
      }
    }
    i++;
    if (_monatsnamen.contains(w)) continue;
    if (_ziffer.hasMatch(w) && !istKennnummer(w)) continue;
    ergebnis.add(w);
  }
  return ergebnis;
}

/// Ob zwei Banktexte bis auf wechselnde Angaben (Daten, Beträge, Monate)
/// gleich sind; derselbe Vergleich heißt „gleicher Banktext“.
bool gleichBisAufWechselndes(String a, String b) {
  final wa = festeWoerter(a);
  if (wa.isEmpty) return false;
  final wb = festeWoerter(b);
  if (wa.length != wb.length) return false;
  for (var k = 0; k < wa.length; k++) {
    if (wa[k] != wb[k]) return false;
  }
  return true;
}

final _maskiertesZeichen = RegExp(r'~([*?~])');

/// Der Text eines Stichworts, wie der Nutzer ihn liest: ohne die Masken `~`.
String anzeigetext(String muster) =>
    muster.replaceAllMapped(_maskiertesZeichen, (m) => m.group(1)!);

/// Der Text wörtlich als Stichwort: vor jedem `*`, `?` und `~` steht ein `~`.
String maskiert(String text) => text.replaceAllMapped(RegExp(r'[*?~]'), (m) => '~${m.group(0)}');

/// Ob das Stichwort auf den Text passt. Mit `nurText` muss der ganze Banktext
/// bis auf wechselnde Angaben gleich sein (Platzhalter gelten nicht); sonst
/// wie bisher als Teilwort mit Platzhaltern. Ein leeres Stichwort passt nie.
bool stichwortPasst(Stichwortkern s, String text) {
  if (s.stichwort.isEmpty) return false;
  if (s.nurText) return gleichBisAufWechselndes(anzeigetext(s.stichwort), text);
  return Stichwort(stichwort: s.stichwort, kategorie: s.kategorie, ziel: s.ziel).passtZu(text);
}

/// Das erste passende Stichwort nach `position`, bei gleicher Position nach
/// id; bei völlig gleichem Rang gilt das frühere in der Liste.
Stichwortkern? erstesStichwort(String text, List<Stichwortkern> stichworte) {
  Stichwortkern? bestes;
  for (final s in stichworte) {
    if (bestes != null &&
        (s.position > bestes.position || (s.position == bestes.position && s.id >= bestes.id))) {
      continue;
    }
    if (stichwortPasst(s, text)) bestes = s;
  }
  return bestes;
}

/// Ob der Text genau das Stichwort ist.
bool textIstGenau(Stichwortkern s, String text) {
  if (s.nurText && stichwortPasst(s, text)) return true;
  return anzeigetext(s.stichwort).trim().toLowerCase() == text.trim().toLowerCase();
}

/// Die Wörter des Texts mit mindestens vier Zeichen (für den Rang der Zuteilung).
Set<String> woerterAb4(String text) => {
      for (final w in woerter(text))
        if (w.length >= 4) w,
    };

/// Eine Buchung, deren Beschreibung nur ihre Kategorie wiederholt, gilt als
/// ohne Text; ebenso jede Bewegung mit leerem Text.
bool ohneText(({String text, String kategorie}) b) =>
    b.text.trim().isEmpty || b.text == b.kategorie;

// ---------------------------------------------------------------------------
// Nachschlagewerte je Lage
// ---------------------------------------------------------------------------

class _Lageindex {
  _Lageindex(Uebertragslage lage)
      : konten = {for (final k in lage.konten) k.id: k},
        buchungen = {for (final b in lage.buchungen) b.id: b},
        zahlungen = {for (final z in lage.zahlungen) z.id: z},
        zeilen = {for (final z in lage.zeilen) z.id: z};

  final Map<int, Kontoangabe> konten;
  final Map<int, Buchungskern> buchungen;
  final Map<int, Zahlungskern> zahlungen;
  final Map<int, Zeilenkern> zeilen;
  final erste = <String, Stichwortkern?>{};
  final woerter = <String, Set<String>>{};
}

final _indizes = Expando<_Lageindex>('Lageindex');

_Lageindex _index(Uebertragslage lage) => _indizes[lage] ??= _Lageindex(lage);

/// Das erste Stichwort eines Texts in dieser Lage (gemerkt je Text).
Stichwortkern? _erstes(Uebertragslage lage, String text) {
  final i = _index(lage);
  if (i.erste.containsKey(text)) return i.erste[text];
  return i.erste[text] = erstesStichwort(text, lage.stichworte);
}

Set<String> _woerterAb4(Uebertragslage lage, String text) =>
    _index(lage).woerter.putIfAbsent(text, () => woerterAb4(text));

Zeilenkern _zeile(Uebertragslage lage, int id) => _index(lage).zeilen[id]!;

int _vorzeichenZeile(Zeilenkern z) => z.betrag > 0 ? 1 : -1;

int _centZeile(Zeilenkern z) => centVon(z.betrag.abs());

/// Konto, Tag, Vorzeichen, Cent und Text einer Seite.
({int konto, DateTime datum, int vorzeichen, int cent, String text}) _seite(
    Uebertragslage lage, Knoten n) {
  final i = _index(lage);
  switch (n.art) {
    case Knotenart.zeile:
      final z = i.zeilen[n.id]!;
      return (
        konto: z.kontoId,
        datum: z.datum,
        vorzeichen: _vorzeichenZeile(z),
        cent: _centZeile(z),
        text: z.text,
      );
    case Knotenart.buchung:
      final b = i.buchungen[n.id]!;
      return (
        konto: b.kontoId,
        datum: b.datum,
        vorzeichen: b.vorzeichen,
        cent: b.cent,
        text: b.text,
      );
    case Knotenart.zahlung:
      final z = i.zahlungen[n.id]!;
      return (
        konto: z.kontoId,
        datum: z.datum,
        vorzeichen: zahlungsvorzeichen(z.zufluss),
        cent: z.cent,
        text: z.text,
      );
  }
}

bool _vor(DateTime a, DateTime b) => nurDatum(a).isBefore(nurDatum(b));

// ---------------------------------------------------------------------------
// Seiten, Kandidaten, Zuteilung und Stimmigkeit
// ---------------------------------------------------------------------------

/// Größter Abstand zweier Seiten auf den Konten [kontoA] und [kontoB]: das
/// Kartenfenster, wenn eines der beiden eine Kreditkarte ist, sonst das
/// Fenster der Gegenseiten. Ein unbekanntes Konto ist keine Kreditkarte.
int gegenseitenfenster(Uebertragslage lage, int kontoA, int kontoB) =>
    lage.konto(kontoA)?.art == kontoartKreditkarte || lage.konto(kontoB)?.art == kontoartKreditkarte
        ? kartenfensterTage
        : gegenseitenfensterTage;

/// Abstand zweier Tage in Kalendertagen, ohne Richtung.
int abstandTage(DateTime a, DateTime b) => tageZwischen(a, b).abs();

/// Das Konto, auf das das Geld laut Stichwort geht: bei Ziel Haushaltsbuch
/// sein Gegenkonto, bei Ziel Zahlungen das Zielkonto seines Vertrags. Ein
/// Konto, das es nicht gibt, gilt als keines.
int? stichwortKonto(Uebertragslage lage, Stichwortkern? s) {
  if (s == null) return null;
  final konto = s.ziel == Importziel.haushaltsbuch
      ? s.gegenkontoId
      : lage.vertraege[s.vertrag]?.zielkontoId;
  return konto != null && lage.konto(konto) != null ? konto : null;
}

/// Das gespeicherte Gegenkonto der Zeile, wie die Einordnung es liest. Das
/// Konto der Zeile selbst zählt wie „ausdrücklich keines“: Geld kann nicht vom
/// Konto auf dasselbe Konto gehen. So ein Wert entsteht etwa, wenn die Zeile
/// später einem anderen Konto zugeordnet wird; gespeichert bleibt er, wie er ist.
int? _gewaehlt(Zeilenkern z) =>
    z.gegenkontoManuell == z.kontoId ? gegenkontoKeines : z.gegenkontoManuell;

/// Ob das Konto des Stichworts für Paar und Handwahl nicht zählt: bei Ziel
/// Haushaltsbuch unter einer Kategorie, die weder „Umbuchung“ ist noch zu den
/// Ausgaben gehört. Ein Gegenkonto bietet der Stichwortdialog nur unter
/// „Umbuchung“ und den Ausgaben an; ein Konto aus einem älteren Stand unter
/// einer anderen Kategorie soll keinen Übertrag erklären.
bool _kontoOhneWirkung(Uebertragslage lage, Stichwortkern s) =>
    s.ziel == Importziel.haushaltsbuch &&
    s.kategorie != _kategorieUmbuchung &&
    !lage.ausgaben.contains(s.kategorie);

/// Das Konto des Stichworts, soweit es ein Paar erklären oder an der Handwahl
/// Gegenkonto werden kann; die Stufen nach dem Paar lesen [stichwortKonto].
int? _kontoMitWirkung(Uebertragslage lage, Stichwortkern? s) =>
    s == null || _kontoOhneWirkung(lage, s) ? null : stichwortKonto(lage, s);

/// Ob das erste Stichwort der Zeile Geld zwischen den eigenen Konten meint:
/// Kategorie „Umbuchung“, Ziel Haushaltsbuch, und es nennt das Konto der
/// Zeile selbst. So entsteht es, wenn ein Eingang als Umbuchung ohne anderes
/// Konto gemerkt wird; derselbe Text in die Gegenrichtung ist dann ebenso
/// eine Umbuchung.
bool _umbuchungsstichwortDesKontos(Uebertragslage lage, Zeilenkern z) {
  final s = _erstes(lage, z.text);
  return s != null &&
      s.kategorie == _kategorieUmbuchung &&
      s.ziel == Importziel.haushaltsbuch &&
      stichwortKonto(lage, s) == z.kontoId;
}

/// Ob die Seite ihre Beziehung zum Konto [anderesKonto] ausdrücklich nennt.
bool erklaert(Uebertragslage lage, Knoten seite, int anderesKonto) {
  final i = _index(lage);
  switch (seite.art) {
    case Knotenart.buchung:
      return i.buchungen[seite.id]!.gegenkontoId == anderesKonto;
    case Knotenart.zahlung:
      return lage.vertraege[i.zahlungen[seite.id]!.vertrag]?.zielkontoId == anderesKonto;
    case Knotenart.zeile:
      final z = i.zeilen[seite.id]!;
      final gewaehlt = _gewaehlt(z);
      if (gewaehlt != null && gewaehlt != gegenkontoKeines) return gewaehlt == anderesKonto;
      final s = _erstes(lage, z.text);
      final h = _kontoMitWirkung(lage, s);
      if (h == null) return false;
      // Eine Abbuchung mit einem Umbuchungs-Stichwort des eigenen Kontos geht
      // an irgendeines der anderen Konten.
      if (z.betrag < 0) return h == anderesKonto || _umbuchungsstichwortDesKontos(lage, z);
      return h == z.kontoId || (h == anderesKonto && s!.kategorie == _kategorieUmbuchung);
  }
}

/// Wie genau die Seite ihre Beziehung zum Konto [anderesKonto] nennt: 2 nennt
/// genau dieses Konto, 1 nur allgemein „Geld von einem deiner Konten“ (Zugang
/// mit einem Stichwort, das das eigene Konto nennt, oder Abbuchung mit einem
/// Umbuchungs-Stichwort, das das eigene Konto nennt), 0 gar nicht.
int erklaerungsgrad(Uebertragslage lage, Knoten seite, int anderesKonto) {
  if (!erklaert(lage, seite, anderesKonto)) return 0;
  if (seite.art != Knotenart.zeile) return 2;
  final z = _zeile(lage, seite.id);
  final gewaehlt = _gewaehlt(z);
  if (gewaehlt != null && gewaehlt != gegenkontoKeines) return 2;
  return _kontoMitWirkung(lage, _erstes(lage, z.text)) == anderesKonto ? 2 : 1;
}

/// Ob die Zeile ein Abgang ist, den die Handwahl oder (ohne Handwahl) das erste
/// Stichwort der Kategorie „Kreditraten“ zuordnet. Eine Kreditrate geht an
/// kein eigenes Konto.
bool istKreditrateZeile(Uebertragslage lage, Zeilenkern z) {
  if (z.betrag >= 0) return false;
  if (z.kategorieManuell.isNotEmpty) return z.kategorieManuell == _kategorieKreditraten;
  return _erstes(lage, z.text)?.kategorie == _kategorieKreditraten;
}

/// Die Kandidaten für die andere Seite der Zeile [z]: erst Buchungen, dann
/// (nur bei einem Zugang) Zahlungen, dann offene Zeilen, je nach id, auf einem
/// anderen Konto mit Gegenrichtung, gleichem Cent-Betrag und im Fenster.
/// Leer, wenn [z] nicht in [offeneZeilen] steht. [offeneZeilen] sind die
/// Zeilen, die Kandidat sein und Kandidaten haben können; [engGepaart] sind
/// die Seiten enger Paare. Belegte Buchungen und Zahlungen zählen mit.
List<Knoten> kandidaten(Uebertragslage lage, Zeilenkern z,
    {required Set<int> offeneZeilen, required Set<Knoten> engGepaart}) {
  if (!offeneZeilen.contains(z.id)) return const [];
  final s = _vorzeichenZeile(z);
  final cent = _centZeile(z);
  bool imFenster(int konto, DateTime datum) =>
      abstandTage(z.datum, datum) <= gegenseitenfenster(lage, z.kontoId, konto);
  final ergebnis = <Knoten>[];
  for (final b in lage.buchungen) {
    final n = (art: Knotenart.buchung, id: b.id);
    if (b.kontoId != z.kontoId &&
        b.vorzeichen == -s &&
        b.cent == cent &&
        imFenster(b.kontoId, b.datum) &&
        !engGepaart.contains(n) &&
        b.kategorie != _kategorieKreditraten) {
      ergebnis.add(n);
    }
  }
  if (s > 0) {
    // Eine Zahlung ist nur als Abgangsseite eines Zugangs denkbar.
    for (final p in lage.zahlungen) {
      final n = (art: Knotenart.zahlung, id: p.id);
      if (p.kontoId != z.kontoId &&
          p.zufluss != true &&
          p.cent == cent &&
          imFenster(p.kontoId, p.datum) &&
          !engGepaart.contains(n) &&
          !p.kreditrate) {
        ergebnis.add(n);
      }
    }
  }
  for (final m in lage.zeilen) {
    if (offeneZeilen.contains(m.id) &&
        m.kontoId != z.kontoId &&
        _vorzeichenZeile(m) == -s &&
        _centZeile(m) == cent &&
        imFenster(m.kontoId, m.datum)) {
      ergebnis.add((art: Knotenart.zeile, id: m.id));
    }
  }
  return ergebnis;
}

/// Eine Kante der Zuteilung: Zeile [a] und Kandidat [b].
class _Kante {
  _Kante(this.a, this.b, this.grad, this.abstand, this.gemeinsam, this.erklaert);

  final Knoten a, b;
  final int grad, abstand, gemeinsam;
  final bool erklaert;

  /// Besser ist höherer Grad, dann kleinerer Abstand, dann mehr gemeinsame Wörter.
  int vergleiche(_Kante o) {
    if (grad != o.grad) return o.grad.compareTo(grad);
    if (abstand != o.abstand) return abstand.compareTo(o.abstand);
    return o.gemeinsam.compareTo(gemeinsam);
  }

  bool beruehrt(_Kante o) => a == o.a || a == o.b || b == o.a || b == o.b;
}

/// Woran zwei Seiten als gleich eingeordnet gelten.
Object _merkmal(Uebertragslage lage, Knoten n) {
  final i = _index(lage);
  switch (n.art) {
    case Knotenart.zeile:
      final z = i.zeilen[n.id]!;
      return ('zeile', _erstes(lage, z.text)?.id, z.kategorieManuell, _gewaehlt(z));
    case Knotenart.buchung:
      final b = i.buchungen[n.id]!;
      return ('buchung', b.typ, b.kategorie, b.gegenkontoId);
    case Knotenart.zahlung:
      return ('zahlung', i.zahlungen[n.id]!.vertrag);
  }
}

/// Die Zuteilung über die offenen Zeilen aller Konten zugleich. Jede Kante
/// (Zeile, Kandidat) bekommt einen Rang; vergeben wird Rang für Rang vom
/// besten an. Gleichrangige Kanten, die über gemeinsame Seiten
/// zusammenhängen, bilden eine Gruppe: eine einzelne Kante wird zugeteilt,
/// mehrere machen jede ihrer Zeilen mehrdeutig. Keine Seite gehört zwei
/// Paaren. [bereitsErfasst] sind die Zeilen mit einem Zwilling; sie und
/// Zeilen mit „ausdrücklich keinem“ Gegenkonto (auch dem eigenen Konto als
/// Gegenkonto) oder einer Kreditrate nehmen nicht teil.
Map<int, Zuteilung> zuteilung(Uebertragslage lage,
    {required Set<int> bereitsErfasst, required Set<Knoten> engGepaart}) {
  final offen = {
    for (final z in lage.zeilen)
      if (!bereitsErfasst.contains(z.id) &&
          _gewaehlt(z) != gegenkontoKeines &&
          !istKreditrateZeile(lage, z))
        z.id,
  };
  final kanten = <_Kante>[];
  final gesehen = <(Knoten, Knoten)>{};
  final alleKandidaten = <int, List<Knoten>>{};
  for (final z in lage.zeilen) {
    if (!offen.contains(z.id)) continue;
    final zn = (art: Knotenart.zeile, id: z.id);
    final ks = kandidaten(lage, z, offeneZeilen: offen, engGepaart: engGepaart);
    alleKandidaten[z.id] = ks;
    for (final c in ks) {
      // Eine Kante zwischen zwei offenen Zeilen zählt nur einmal.
      if (gesehen.contains((c, zn))) continue;
      gesehen.add((zn, c));
      final andere = _seite(lage, c);
      kanten.add(_Kante(
        zn,
        c,
        erklaerungsgrad(lage, zn, andere.konto) + erklaerungsgrad(lage, c, z.kontoId),
        abstandTage(z.datum, andere.datum),
        _woerterAb4(lage, z.text).intersection(_woerterAb4(lage, andere.text)).length,
        erklaert(lage, zn, andere.konto) || erklaert(lage, c, z.kontoId),
      ));
    }
  }

  final frei = {for (final k in kanten) ...[k.a, k.b]};
  bool aktiv(_Kante k) => frei.contains(k.a) && frei.contains(k.b);

  bool gleichwertig(_Kante k) {
    final gruppe = <Knoten>{};
    final offeneKnoten = [k.a, k.b];
    while (offeneKnoten.isNotEmpty) {
      final n = offeneKnoten.removeLast();
      if (!gruppe.add(n)) continue;
      for (final k2 in kanten) {
        if (k2.grad == k.grad && aktiv(k2) && (k2.a == n || k2.b == n)) {
          offeneKnoten.addAll([k2.a, k2.b]);
        }
      }
    }
    final ab = [
      for (final n in gruppe)
        if (_seite(lage, n).vorzeichen < 0) n,
    ];
    final zu = [
      for (final n in gruppe)
        if (_seite(lage, n).vorzeichen > 0) n,
    ];
    if (ab.length != zu.length) return false;
    if ({for (final n in ab) _seite(lage, n).konto}.length != 1) return false;
    if ({for (final n in zu) _seite(lage, n).konto}.length != 1) return false;
    return {for (final n in ab) _merkmal(lage, n)}.length == 1 &&
        {for (final n in zu) _merkmal(lage, n)}.length == 1;
  }

  bool eindeutig(_Kante k) {
    final konkurrenz = kanten.any((k2) =>
        !identical(k2, k) && k2.grad == k.grad && aktiv(k2) && k2.beruehrt(k));
    return !konkurrenz || gleichwertig(k);
  }

  final reihe = [...kanten]..sort((x, y) => x.vergleiche(y));
  final ergebnis = <int, Zuteilung>{};
  var start = 0;
  while (start < reihe.length) {
    var ende = start + 1;
    while (ende < reihe.length && reihe[ende].vergleiche(reihe[start]) == 0) {
      ende++;
    }
    final rang = reihe.sublist(start, ende).where(aktiv).toList();
    start = ende;

    // Gruppen gleichrangiger Kanten, die über gemeinsame Seiten zusammenhängen.
    final eltern = <Knoten, Knoten>{};
    Knoten wurzel(Knoten x) {
      var w = x;
      while (eltern[w] != null && eltern[w] != w) {
        w = eltern[w]!;
      }
      return w;
    }

    for (final k in rang) {
      final wa = wurzel(k.a), wb = wurzel(k.b);
      if (wa != wb) eltern[wa] = wb;
    }
    final gruppen = <Knoten, List<_Kante>>{};
    for (final k in rang) {
      gruppen.putIfAbsent(wurzel(k.a), () => []).add(k);
    }
    for (final ks in gruppen.values) {
      if (ks.length == 1) {
        final k = ks.single;
        final ein = eindeutig(k);
        for (final (x, y) in [(k.a, k.b), (k.b, k.a)]) {
          if (x.art != Knotenart.zeile) continue;
          ergebnis[x.id] = (
            mehrdeutig: false,
            kandidat: y,
            grad: k.grad,
            erklaert: k.erklaert,
            eindeutig: ein,
            kandidaten: List.unmodifiable(alleKandidaten[x.id] ?? [y]),
          );
        }
      } else {
        for (final n in {for (final k in ks) ...[k.a, k.b]}) {
          final alle = alleKandidaten[n.id];
          if (n.art != Knotenart.zeile || alle == null) continue;
          ergebnis[n.id] = (
            mehrdeutig: true,
            kandidat: null,
            grad: ks.first.grad,
            erklaert: false,
            eindeutig: false,
            kandidaten: List.unmodifiable(alle),
          );
        }
      }
    }
    // Erst nach allen Gruppen dieses Rangs vergeben, damit die Prüfung auf
    // Eindeutigkeit die Konkurrenz desselben Rangs sieht.
    for (final k in rang) {
      frei
        ..remove(k.a)
        ..remove(k.b);
    }
  }
  return ergebnis;
}

/// Abgangs- und Zugangsseite eines Paars nach dem Vorzeichen auf dem eigenen
/// Konto.
({Knoten ab, Knoten zu}) seitenVon(Uebertragslage lage, Knoten a, Knoten b) =>
    _seite(lage, a).vorzeichen < 0 ? (ab: a, zu: b) : (ab: b, zu: a);

/// Ein offenes Sparkonto mit Anfangsstand: nur so ein Konto kann ein Vertrag
/// als Zielkonto führen.
bool _zielkontoWaehlbar(Uebertragslage lage, int konto) {
  final k = lage.konto(konto);
  return k != null && istSparkonto(k.art) && k.hatAnfangsstand && k.geschlossenAm == null;
}

/// Ob ein zugeteiltes Paar aus [zeile] und [kandidat] stimmig ist (still
/// eingeordnet) oder nur möglich. [erklaert] und [eindeutig] kommen aus der
/// Zuteilung.
bool paarStimmig(Uebertragslage lage, Knoten zeile, Knoten kandidat,
    {required bool erklaert, required bool eindeutig}) {
  if (!erklaert || !eindeutig) return false;
  final i = _index(lage);
  final kontoZeile = _seite(lage, zeile).konto;
  final kontoKandidat = _seite(lage, kandidat).konto;

  // Eine gebuchte Seite, deren Gegenkonto ein drittes Konto nennt.
  bool drittesKonto(Knoten n, int anderes) {
    if (n.art != Knotenart.buchung) return false;
    final g = i.buchungen[n.id]!.gegenkontoId;
    return g != null && g != anderes;
  }

  if (drittesKonto(zeile, kontoKandidat) || drittesKonto(kandidat, kontoZeile)) return false;

  final (:ab, :zu) = seitenVon(lage, zeile, kandidat);
  final kontoAb = _seite(lage, ab).konto;
  final kontoZu = _seite(lage, zu).konto;

  // Ob die andere Seite dasselbe erste Stichwort trifft wie die Seite, die das
  // Paar nur allgemein erklärt.
  bool gleichesStichwort(Knoten allgemein, Knoten andere) {
    final s = _erstes(lage, _seite(lage, allgemein).text);
    return s != null && _erstes(lage, _seite(lage, andere).text)?.id == s.id;
  }

  final gradAb = erklaerungsgrad(lage, ab, kontoZu);
  final gradZu = erklaerungsgrad(lage, zu, kontoAb);
  // Ist nur eine Seite und nur allgemein erklärt, muss die andere dasselbe
  // erste Stichwort treffen: Ein „Geld von einem deiner Konten“ sagt nicht,
  // von welchem.
  if (gradAb == 0 && gradZu == 1 && !gleichesStichwort(zu, ab)) return false;
  if (gradAb == 1 && gradZu == 0 && !gleichesStichwort(ab, zu)) return false;

  final sparziel = istSparkonto(lage.konto(kontoZu)?.art ?? '');
  if (sparziel && ab.art == Knotenart.buchung) {
    // Eine gebuchte Ausgabe ohne Gegenkonto war Sparrate oder Umschichten,
    // außer ihr Stichwort nennt dieses Sparkonto unter einer Kategorie, die
    // ein Gegenkonto tragen darf.
    final b = i.buchungen[ab.id]!;
    final sAb = _erstes(lage, b.text);
    if (b.typ == _ausgabe &&
        b.gegenkontoId == null &&
        (sAb == null || _kontoOhneWirkung(lage, sAb) || sAb.gegenkontoId != kontoZu)) {
      return false;
    }
  }
  if (sparziel) {
    // Eine Zahlung auf einen Vertrag ohne Zielkonto ist nur möglich, solange
    // sich der Vertrag das Sparkonto merken kann.
    Vertragskern? vertrag;
    if (ab.art == Knotenart.zahlung) {
      vertrag = lage.vertraege[i.zahlungen[ab.id]!.vertrag];
    } else if (ab.art == Knotenart.zeile) {
      final s = _erstes(lage, i.zeilen[ab.id]!.text);
      if (s != null && s.ziel == Importziel.zahlungen) vertrag = lage.vertraege[s.vertrag];
    }
    if (vertrag != null && vertrag.zielkontoId == null && _zielkontoWaehlbar(lage, kontoZu)) {
      return false;
    }
  }

  final zuPasst = zu.art == Knotenart.zeile ||
      (zu.art == Knotenart.buchung && i.buchungen[zu.id]!.typ == _umbuchungZugang);
  final abPasst = switch (ab.art) {
    Knotenart.zeile => true,
    Knotenart.buchung =>
      i.buchungen[ab.id]!.typ == _umbuchungAbgang ||
          (sparziel && i.buchungen[ab.id]!.typ == _ausgabe),
    Knotenart.zahlung => sparziel,
  };
  return zuPasst && abPasst;
}

/// Buchungen, die eine Zeile ohne genauen Zwilling schon abbilden, obwohl sie
/// nicht am selben Tag liegen: auf demselben Konto, mit Gegenkonto, unbelegt,
/// gleiche Richtung und gleicher Cent-Betrag, Typ Umbuchung oder eine Ausgabe
/// in einem Paar ([inPaar]). Der Abstand reicht bis zum Fenster; steht die
/// Buchung in einem Paar und hat die Zeile keinen Kandidaten, bis 31 Tage –
/// ohne Kreditkarte nur in Richtung des Geldes. Vergeben wird nach Abstand,
/// Tag der Zeile, id der Zeile, id der Buchung; keine Buchung für zwei Zeilen.
Map<int, Knoten> fensterZwillinge(Uebertragslage lage,
    {required Set<int> genauErfasst,
    required Set<Knoten> engGepaart,
    required Set<Knoten> inPaar}) {
  // Für „ohne Kandidat“ zählt nicht, ob eine Zeile bereits erfasst ist.
  final teilnehmend = {
    for (final z in lage.zeilen)
      if (_gewaehlt(z) != gegenkontoKeines && !istKreditrateZeile(lage, z)) z.id,
  };
  final ohneKandidat = <int, bool>{};
  bool keinKandidat(Zeilenkern z) => ohneKandidat.putIfAbsent(
      z.id,
      () =>
          _gewaehlt(z) != gegenkontoKeines &&
          kandidaten(lage, z, offeneZeilen: teilnehmend, engGepaart: engGepaart).isEmpty);

  int hoechstabstand(Buchungskern b, Zeilenkern z) {
    final fenster = gegenseitenfenster(lage, z.kontoId, b.gegenkontoId!);
    final n = (art: Knotenart.buchung, id: b.id);
    if (!inPaar.contains(n) || weitesFensterTage <= fenster || !keinKandidat(z)) return fenster;
    if (fenster != kartenfensterTage) {
      if (b.vorzeichen < 0 && _vor(b.datum, z.datum)) return fenster;
      if (b.vorzeichen > 0 && _vor(z.datum, b.datum)) return fenster;
    }
    return weitesFensterTage;
  }

  final anfang = {for (final k in lage.konten) k.id: k.anfangsstandAm};
  final paare = <({int abstand, Zeilenkern z, Buchungskern b})>[];
  for (final z in lage.zeilen) {
    if (genauErfasst.contains(z.id)) continue;
    final a = anfang[z.kontoId];
    for (final b in lage.buchungen) {
      final n = (art: Knotenart.buchung, id: b.id);
      final typPasst = b.typ == _umbuchungAbgang ||
          b.typ == _umbuchungZugang ||
          (b.typ == _ausgabe && inPaar.contains(n));
      if (b.kontoId != z.kontoId ||
          !typPasst ||
          b.gegenkontoId == null ||
          lage.belegt.contains(n) ||
          b.vorzeichen != _vorzeichenZeile(z) ||
          b.cent != _centZeile(z)) {
        continue;
      }
      final tage = abstandTage(b.datum, z.datum);
      if (tage > hoechstabstand(b, z)) continue;
      // Eine Buchung vor dem Anfangsdatum des Kontos bildet keine Zeile ab dem
      // Anfangsdatum ab.
      if (a != null && _vor(b.datum, a) && !_vor(z.datum, a)) continue;
      paare.add((abstand: tage, z: z, b: b));
    }
  }
  paare.sort((x, y) {
    if (x.abstand != y.abstand) return x.abstand.compareTo(y.abstand);
    final d = nurDatum(x.z.datum).compareTo(nurDatum(y.z.datum));
    if (d != 0) return d;
    if (x.z.id != y.z.id) return x.z.id.compareTo(y.z.id);
    return x.b.id.compareTo(y.b.id);
  });
  final ergebnis = <int, Knoten>{};
  final vergeben = <int>{};
  for (final p in paare) {
    if (ergebnis.containsKey(p.z.id) || vergeben.contains(p.b.id)) continue;
    ergebnis[p.z.id] = (art: Knotenart.buchung, id: p.b.id);
    vergeben.add(p.b.id);
  }
  return ergebnis;
}

/// Die engen und weiten Paare unter den Buchungen und Zahlungen der Lage.
List<Umbuchungspaar> paareDerLage(Uebertragslage lage) => umbuchungspaare(
      buchungen: [
        for (final b in lage.buchungen)
          (
            id: b.id,
            kontoId: b.kontoId,
            gegenkontoId: b.gegenkontoId,
            typ: b.typ,
            vorzeichen: b.vorzeichen,
            datum: b.datum,
            cent: b.cent,
          ),
      ],
      zahlungen: [
        for (final z in lage.zahlungen)
          (
            id: z.id,
            kontoId: z.kontoId,
            datum: z.datum,
            cent: z.cent,
            zufluss: z.zufluss,
            zielkontoId: lage.vertraege[z.vertrag]?.zielkontoId,
            kreditrate: z.kreditrate,
          ),
      ],
      kontoarten: {for (final k in lage.konten) k.id: k.art},
    );

// ---------------------------------------------------------------------------
// Einordnung
// ---------------------------------------------------------------------------

/// Ob [konto] ein geführtes Sparkonto ist; ein unbekanntes Konto ist keines.
bool _sparkonto(Uebertragslage lage, int? konto) {
  final k = konto == null ? null : lage.konto(konto);
  return k != null && istSparkonto(k.art);
}

/// Das Ergebnis einer Stufe ohne die Angaben zu Paar und Halt.
typedef _Stufe = ({
  int stufe,
  Importstatus status,
  String? typ,
  String? kategorie,
  Importziel ziel,
  String? vertrag,
  Kategoriegrund grund,
  Uebertragsgrund? uebertragsgrund,
  bool vertragspartner,
  int? gegenkontoId,
  bool ausStufe7,
});

/// Das Ergebnis der Regel für Importzeilen, mit [gegenkonto].
_Stufe _ausBasis(int stufe, Grundregel basis, {int? gegenkonto, bool ausStufe7 = false}) => (
      stufe: stufe,
      status: basis.status,
      typ: basis.typ,
      kategorie: basis.kategorie,
      ziel: basis.ziel,
      vertrag: basis.vertrag,
      grund: basis.grund,
      uebertragsgrund: null,
      vertragspartner: basis.vertragspartner,
      gegenkontoId: gegenkonto,
      ausStufe7: ausStufe7,
    );

/// Eine Buchung ins Haushaltsbuch mit [typ] und [kategorie].
_Stufe _gebucht(int stufe, String typ, String kategorie, int? gegenkonto) => (
      stufe: stufe,
      status: Importstatus.neuHaushaltsbuch,
      typ: typ,
      kategorie: kategorie,
      ziel: Importziel.haushaltsbuch,
      vertrag: null,
      grund: Kategoriegrund.keiner,
      uebertragsgrund: null,
      vertragspartner: false,
      gegenkontoId: gegenkonto,
      ausStufe7: false,
    );

/// „Kategorie fehlt“ mit dem Grund, warum; [gegenkonto] ist dann nur die
/// Vorbelegung.
_Stufe _offen(int stufe, Kategoriegrund grund, Uebertragsgrund anlass,
        {int? gegenkonto, bool ausStufe7 = false}) =>
    (
      stufe: stufe,
      status: Importstatus.kategorieFehlt,
      typ: null,
      kategorie: null,
      ziel: Importziel.haushaltsbuch,
      vertrag: null,
      grund: grund,
      uebertragsgrund: anlass,
      vertragspartner: false,
      gegenkontoId: gegenkonto,
      ausStufe7: ausStufe7,
    );

/// Ob ein Zugang, dessen Stichwort das eigene Konto nennt (außer unter
/// „Umbuchung“, das braucht keinen Beleg), einen Beleg für einen Übertrag
/// hat: Ein anderes offenes Konto ist für den Tag noch nicht eingelesen (dort
/// kann die Gegenseite liegen), und auf dem Konto ist schon eine gleich hohe
/// Umbuchung gebucht, deren Text dasselbe Stichwort trifft.
bool _belegtDurchUmbuchung(Uebertragslage lage, Zeilenkern zeile, Stichwortkern s) {
  final tag = nurDatum(zeile.datum);
  final andererOhneAuszug = lage.konten.any((k) =>
      k.id != zeile.kontoId &&
      (k.geschlossenAm == null || nurDatum(k.geschlossenAm!).isAfter(tag)) &&
      !lage.einlesezeitraeume.any((e) =>
          e.kontoId == k.id && !_vor(zeile.datum, e.von) && !_vor(e.bis, zeile.datum)));
  if (!andererOhneAuszug) return false;
  final cent = _centZeile(zeile);
  return lage.buchungen.any((b) =>
      b.kontoId == zeile.kontoId &&
      b.typ == _umbuchungZugang &&
      b.cent == cent &&
      _erstes(lage, b.text)?.id == s.id);
}

/// Ob das Stichwort auch auf den Text einer gebuchten Sparrate passt: einer
/// Ausgabe mit einem Sparkonto als Gegenkonto oder einer Zahlung auf einen
/// Vertrag mit Zielkonto.
bool _stichwortEinerSparrate(Uebertragslage lage, Stichwortkern s) =>
    lage.buchungen.any((b) =>
        b.typ == _ausgabe && _sparkonto(lage, b.gegenkontoId) && stichwortPasst(s, b.text)) ||
    lage.zahlungen.any((p) =>
        lage.vertraege[p.vertrag]?.zielkontoId != null && stichwortPasst(s, p.text));

/// Die Stufen nach einem stimmigen Paar: das Stichwort nennt die Datei, nennt
/// ein anderes Konto, passt sonst, oder es passt keines.
_Stufe _stufenNachPaar(
    Uebertragslage lage, Zeilenkern zeile, Stichwortkern? s, int? h, Grundregel basis) {
  final k = zeile.kontoId;
  final zugang = zeile.betrag > 0;
  if (s != null && h != null && h == k) {
    // Das Stichwort nennt das Konto der Datei. Unter „Umbuchung“ meint es Geld
    // zwischen den eigenen Konten, in beide Richtungen und ohne Beleg; das
    // andere Konto nennt erst ein Paar. Ein gewähltes Gegenkonto zählt hier
    // nicht, wie bei einem Stichwort, das ein anderes Konto nennt.
    final umbuchung = _umbuchungsstichwortDesKontos(lage, zeile);
    if (!zugang && umbuchung) {
      return _gebucht(5, _umbuchungAbgang, _kategorieUmbuchung, null);
    }
    if (zugang && umbuchung) {
      return _gebucht(5, _umbuchungZugang, _kategorieUmbuchung, null);
    }
    if (!zugang) {
      return _offen(5, Kategoriegrund.stichwortWiderspricht,
          Uebertragsgrund.abgangMitZugangsstichwort);
    }
    if (_belegtDurchUmbuchung(lage, zeile, s)) {
      return _gebucht(5, _umbuchungZugang, _kategorieUmbuchung, null);
    }
    return _offen(5, Kategoriegrund.gegenseiteUnklar, Uebertragsgrund.zugangOhneBeleg);
  }
  if (s != null && h != null && s.ziel == Importziel.haushaltsbuch) {
    // Das Stichwort nennt ein anderes Konto.
    final x = s.kategorie;
    if (zugang) {
      if (x == _kategorieUmbuchung) return _gebucht(6, _umbuchungZugang, x, h);
      return _offen(6, Kategoriegrund.gegenseiteUnklar, Uebertragsgrund.zugangNenntAnderesKonto);
    }
    if (x == _kategorieUmbuchung) return _gebucht(6, _umbuchungAbgang, x, h);
    if (lage.ausgaben.contains(x)) {
      if (_sparkonto(lage, h)) return _gebucht(6, _ausgabe, x, h);
      return _offen(
          6, Kategoriegrund.stichwortWiderspricht, Uebertragsgrund.ausgabeAufNichtSparkonto);
    }
    // Eine Kategorie nur der Einnahmen sagt über das Konto nichts.
    return _ausBasis(6, basis);
  }
  if (s != null && h != null && zugang) {
    // Der Vertrag des Stichworts zahlt auf ein anderes Konto.
    return _offen(
        6, Kategoriegrund.gegenseiteUnklar, Uebertragsgrund.vertragZahltAufAnderesKonto);
  }
  if (s != null) {
    final art = lage.konto(k)?.art;
    final sammelkonto = _sparkonto(lage, k) ||
        (art == kontoartGemeinschaftskonto && k != lage.hauptkonto);
    final neu = basis.status.neu && !s.keinUebertrag;
    final zweideutig = basis.typ == _einnahme &&
        basis.kategorie != null &&
        lage.ausgaben.contains(basis.kategorie);
    if (lage.mehrereKonten &&
        zugang &&
        sammelkonto &&
        neu &&
        (basis.typ == _erstattung || basis.vertragspartner || zweideutig)) {
      return _offen(7, Kategoriegrund.gegenseiteUnklar, Uebertragsgrund.zugangAufSammelkonto,
          ausStufe7: true);
    }
    if (zugang && neu && basis.typ == _erstattung && _stichwortEinerSparrate(lage, s)) {
      return _offen(7, Kategoriegrund.gegenseiteUnklar, Uebertragsgrund.stichwortEinerSparrate,
          ausStufe7: true);
    }
    return _ausBasis(7, basis, ausStufe7: true);
  }
  return _ausBasis(8, basis);
}

/// Ordnet eine offene Zeile ein, ab zwei Konten (Stufen 1 bis 8): Handwahl,
/// bereits erfasst, stimmiges Paar, mögliches oder mehrdeutiges Paar
/// (zurückgehalten, sonst wie die folgenden Stufen), Stichwort nennt die
/// Datei, Stichwort nennt ein anderes Konto, Stichwort passt, keines passt.
/// [basis] ist das Ergebnis der Regel für Importzeilen mit dem ersten
/// Stichwort, [zuteilung] die der Zeile (null ohne Kandidaten). Die Halte
/// wegen gleichen Stichworts, früherer Umbuchung und gleichen Umsatzes setzt
/// erst [einordnen].
Zuordnung zuordnungMitKonten({
  required Uebertragslage lage,
  required Zeilenkern zeile,
  required Grundregel basis,
  required Zuteilung? zuteilung,
  required bool bereitsErfasst,
  Knoten? fensterZwilling,
}) {
  final k = zeile.kontoId;
  final s = _erstes(lage, zeile.text);
  final h = stichwortKonto(lage, s);
  final kandidat = zuteilung == null || zuteilung.mehrdeutig ? null : zuteilung.kandidat;
  int? c;
  Paarart? paarart;
  if (kandidat != null) {
    c = _seite(lage, kandidat).konto;
    paarart = paarStimmig(lage, (art: Knotenart.zeile, id: zeile.id), kandidat,
            erklaert: zuteilung!.erklaert, eindeutig: zuteilung.eindeutig)
        ? Paarart.stimmig
        : Paarart.moeglich;
  }

  var halt = Halt.keiner;
  final _Stufe e;
  if (zeile.kategorieManuell.isNotEmpty) {
    // Handwahl: wie ohne Konten; ein Gegenkonto bleibt nur an einer Umbuchung oder
    // an einer Ausgabe unter einer Kategorie der Ausgaben auf ein Sparkonto –
    // sonst würde etwa ein Vereinsbeitrag zur Sparrate. „Ausdrücklich keines“,
    // das eigene Konto und ein Konto, das es nicht mehr gibt, ergeben kein
    // Gegenkonto – eine neue Buchung soll auf kein unbekanntes Konto verweisen.
    final gewaehlt = _gewaehlt(zeile);
    final hw = _kontoMitWirkung(lage, s);
    int? gegenkonto;
    if (gewaehlt != null) {
      gegenkonto = gewaehlt == gegenkontoKeines || lage.konto(gewaehlt) == null ? null : gewaehlt;
    } else if (paarart == Paarart.stimmig) {
      gegenkonto = c;
    } else if (hw != null && hw != k && s!.ziel == Importziel.haushaltsbuch) {
      gegenkonto = hw;
    }
    final behalten = basis.typ == _umbuchungAbgang ||
        basis.typ == _umbuchungZugang ||
        (basis.typ == _ausgabe &&
            lage.ausgaben.contains(basis.kategorie) &&
            _sparkonto(lage, gegenkonto));
    e = _ausBasis(1, basis, gegenkonto: behalten ? gegenkonto : null);
  } else if (bereitsErfasst) {
    e = _ausBasis(2, basis);
  } else if (paarart == Paarart.stimmig) {
    final spar = _sparkonto(lage, c);
    if (zeile.betrag > 0) {
      e = _gebucht(3, _umbuchungZugang, _kategorieUmbuchung, c);
    } else if (s != null && s.ziel == Importziel.zahlungen && spar) {
      // Die Sparrate als Zahlung auf den Vertrag, wie ohne Konten.
      e = _ausBasis(3, basis);
    } else if (s != null &&
        s.ziel == Importziel.haushaltsbuch &&
        s.kategorie != _kategorieUmbuchung &&
        lage.ausgaben.contains(s.kategorie) &&
        spar) {
      // Ein Ausgabe-Stichwort ohne dieses Gegenkonto unterscheidet Sparrate
      // und Umschichten nicht.
      e = s.gegenkontoId == c
          ? _gebucht(3, _ausgabe, s.kategorie, c)
          : _offen(3, Kategoriegrund.gegenseiteUnklar, Uebertragsgrund.abgangAufSparkonto,
              gegenkonto: c);
    } else if (spar && (s == null || h == k)) {
      e = _offen(3, Kategoriegrund.gegenseiteUnklar, Uebertragsgrund.abgangAufSparkonto,
          gegenkonto: c);
    } else {
      e = _gebucht(3, _umbuchungAbgang, _kategorieUmbuchung, c);
    }
  } else {
    e = _stufenNachPaar(lage, zeile, s, h, basis);
    if (zuteilung != null) halt = zuteilung.mehrdeutig ? Halt.mehrdeutig : Halt.moeglich;
  }

  return Zuordnung(
    zeileId: zeile.id,
    stufe: e.stufe,
    ueberStufe4: halt != Halt.keiner,
    status: e.status,
    typ: e.typ,
    kategorie: e.kategorie,
    ziel: e.ziel,
    vertrag: e.vertrag,
    grund: e.grund,
    uebertragsgrund: e.uebertragsgrund,
    vertragspartner: e.vertragspartner,
    gegenkontoId: e.gegenkontoId,
    halt: halt,
    gegenkontoWieFrueher: null,
    zuteilung: zuteilung,
    paarart: paarart,
    stichwort: s,
    basis: basis,
    ausStufe7: e.ausStufe7,
    fensterZwilling: fensterZwilling,
    gleicherUmsatz: const [],
  );
}

/// Eine Umbuchung, die allein das Stichwort einer Zeile bucht: [stichwort] ist
/// ihr erstes Stichwort, [zugang] ist wahr bei einem Eingang, [gegenkonto] ist
/// das andere eigene Konto, das das Stichwort nennt, oder null für eine
/// Umbuchung ohne Gegenkonto.
typedef Stichwortumbuchung = ({Stichwortkern stichwort, bool zugang, int? gegenkonto});

/// Wie die Einordnung die Zeile von [z] bucht, wenn an ihr „ausdrücklich kein
/// Gegenkonto“ gespeichert ist und sonst alles bleibt – so steht es nach der
/// Wahl „Kein Übertrag“: die Umbuchung, wenn die Zeile dann trotzdem ohne
/// Nachfrage als Umbuchung gebucht wird, weil ihr Stichwort es so sagt; sonst
/// null. So ist es, wenn das erste Stichwort unter „Umbuchung“ das Konto der
/// Zeile selbst nennt (Umbuchung ohne Gegenkonto, in beiden Richtungen), ein
/// anderes eigenes Konto (Umbuchung mit diesem Konto) oder kein Konto, das es
/// gibt (Umbuchung ohne Gegenkonto, wie die Regel für Importzeilen sie bucht),
/// und bei einem Eingang, dessen Stichwort das eigene Konto nennt, wenn eine
/// frühere gleich hohe Umbuchung ihn belegt. Eine Kategorie von Hand, eine
/// Zahlung auf einen Vertrag, ein Stichwort, das nach dem anderen Konto fragt,
/// eine bereits erfasste Zeile und ein einzelnes Konto ergeben null.
///
/// Die Antwort gibt die Einordnung der Zeile selbst, in genau diesem Zustand;
/// keine Bedingung der Stufen steht hier ein zweites Mal. Eine Zeile mit
/// „ausdrücklich keinem“ Gegenkonto nimmt an der Zuteilung nicht teil, hat
/// also kein Paar; ihre Regel für Importzeilen hängt vom gespeicherten
/// Gegenkonto nicht ab und bleibt die von [z]. Die Halte danach ändern nur,
/// ob die Zeile zurückgehalten wird, nicht wie sie gebucht wird.
Stichwortumbuchung? stichwortumbuchungNachKeinemGegenkonto(Uebertragslage lage, Zuordnung z) {
  final zeile = _index(lage).zeilen[z.zeileId];
  // Mit einem Konto und auf einem unbekannten Konto gilt die Einordnung ohne Konten.
  if (!lage.mehrereKonten || zeile == null || lage.konto(zeile.kontoId) == null) return null;
  final nachher = zuordnungMitKonten(
    lage: lage,
    zeile: (
      id: zeile.id,
      kontoId: zeile.kontoId,
      datum: zeile.datum,
      betrag: zeile.betrag,
      text: zeile.text,
      kategorieManuell: zeile.kategorieManuell,
      gegenkontoManuell: gegenkontoKeines,
    ),
    basis: z.basis,
    zuteilung: null,
    bereitsErfasst: z.stufe == 2,
  );
  final s = nachher.stichwort;
  final typ = nachher.typ;
  // Nur die Stufen, in denen das Stichwort bucht: Es nennt ein eigenes Konto,
  // oder es passt sonst und die Regel für Importzeilen bucht mit ihm. Eine
  // Umbuchung aus der Handwahl bucht nicht das Stichwort.
  if (s == null || nachher.stufe < 5 || nachher.stufe > 7) return null;
  if (typ != _umbuchungAbgang && typ != _umbuchungZugang) return null;
  return (stichwort: s, zugang: typ == _umbuchungZugang, gegenkonto: nachher.gegenkontoId);
}

/// Die Einordnung wie ohne Konten: Handwahl, bereits erfasst, Stichwort passt oder
/// keines; ohne Gegenkonto, Paar und Halt.
Zuordnung _ohneKonten(Zeilenkern zeile, Stichwortkern? s, Grundregel basis, bool bereitsErfasst) {
  final stufe = zeile.kategorieManuell.isNotEmpty
      ? 1
      : bereitsErfasst
          ? 2
          : s != null
              ? 7
              : 8;
  final e = _ausBasis(stufe, basis, ausStufe7: stufe == 7);
  return Zuordnung(
    zeileId: zeile.id,
    stufe: e.stufe,
    ueberStufe4: false,
    status: e.status,
    typ: e.typ,
    kategorie: e.kategorie,
    ziel: e.ziel,
    vertrag: e.vertrag,
    grund: e.grund,
    uebertragsgrund: null,
    vertragspartner: e.vertragspartner,
    gegenkontoId: null,
    halt: Halt.keiner,
    gegenkontoWieFrueher: null,
    zuteilung: null,
    paarart: null,
    stichwort: s,
    basis: basis,
    ausStufe7: e.ausStufe7,
    fensterZwilling: null,
    gleicherUmsatz: const [],
  );
}

/// Ordnet alle offenen Zeilen ein. Mit nur einem Konto genau wie vor den Konten. Ab
/// zwei Konten über alle Konten zugleich und in dieser Reihenfolge: Paare
/// unter den gebuchten Bewegungen, Fenster-Zwillinge, Zuteilung, je Zeile die
/// Stufen, dann die Halte wegen gleichen Stichworts, wegen einer früheren
/// Umbuchung und wegen gleichen Umsatzes; ein späterer Schritt sieht nur die
/// Ergebnisse der früheren. [genauErfasst] sind die Zeilen mit einem
/// unbelegten Zwilling am selben Tag, [grundregel] rechnet die Regel für
/// Importzeilen, [ausgenommen] sind Zeilen, deren gleicher Umsatz schon als
/// anderer Umsatz beantwortet ist.
Map<int, Zuordnung> einordnen(
  Uebertragslage lage, {
  required Set<int> genauErfasst,
  required Grundregel Function(Zeilenkern zeile, Stichwortkern? s, bool bereitsErfasst)
      grundregel,
  Set<int> ausgenommen = const {},
}) {
  Zuordnung ohneKonten(Zeilenkern z) {
    final s = erstesStichwort(z.text, lage.stichworte);
    final erfasst = genauErfasst.contains(z.id);
    return _ohneKonten(z, s, grundregel(z, s, erfasst), erfasst);
  }

  if (!lage.mehrereKonten) return {for (final z in lage.zeilen) z.id: ohneKonten(z)};

  final eng = <Knoten>{}, inPaar = <Knoten>{};
  for (final p in paareDerLage(lage)) {
    final seiten = [
      (art: Knotenart.buchung, id: p.buchungId),
      (art: p.andereIstZahlung ? Knotenart.zahlung : Knotenart.buchung, id: p.andereId),
    ];
    inPaar.addAll(seiten);
    if (!p.weit) eng.addAll(seiten);
  }
  final zwillinge =
      fensterZwillinge(lage, genauErfasst: genauErfasst, engGepaart: eng, inPaar: inPaar);
  final erfasst = {...genauErfasst, ...zwillinge.keys};
  final zuteilungen = zuteilung(lage, bereitsErfasst: erfasst, engGepaart: eng);

  final ergebnis = <int, Zuordnung>{};
  // Eine Zeile auf einem Konto, das die Lage nicht kennt, bleibt wie ohne Konten.
  final fremd = <int>{};
  for (final z in [...lage.zeilen]..sort((a, b) => a.id.compareTo(b.id))) {
    if (lage.konto(z.kontoId) == null) {
      fremd.add(z.id);
      ergebnis[z.id] = ohneKonten(z);
      continue;
    }
    final s = _erstes(lage, z.text);
    ergebnis[z.id] = zuordnungMitKonten(
      lage: lage,
      zeile: z,
      basis: grundregel(z, s, erfasst.contains(z.id)),
      zuteilung: zuteilungen[z.id],
      bereitsErfasst: erfasst.contains(z.id),
      fensterZwilling: zwillinge[z.id],
    );
  }
  final pruefbar = [
    for (final z in lage.zeilen)
      if (!fremd.contains(z.id)) z,
  ];

  bool frei(Zuordnung e) => e.halt == Halt.keiner;
  bool still(Zuordnung e) => frei(e) && e.ausStufe7 && e.status.neu;

  // Zeilen mit demselben Stichwort wie eine zurückgehaltene Zeile desselben
  // Kontos, die sonst still Einnahme, Erstattung, Ausgabe oder Zahlung würden.
  final gehalten = <(int, int)>{}, gehaltenAb = <(int, int)>{};
  for (final z in pruefbar) {
    final e = ergebnis[z.id]!;
    final s = e.stichwort;
    if (s == null || (e.halt != Halt.moeglich && e.halt != Halt.mehrdeutig)) continue;
    gehalten.add((z.kontoId, s.id));
    if (z.betrag < 0) gehaltenAb.add((z.kontoId, s.id));
  }
  for (final z in pruefbar) {
    final e = ergebnis[z.id]!;
    final s = e.stichwort;
    if (s == null || !still(e) || _gewaehlt(z) != null) continue;
    final gleich = z.betrag > 0
        ? (e.typ == _erstattung || e.typ == _einnahme) && gehalten.contains((z.kontoId, s.id))
        : (e.typ == _ausgabe || e.ziel == Importziel.zahlungen) &&
            gehaltenAb.contains((z.kontoId, s.id));
    if (gleich) ergebnis[z.id] = e.copyWith(halt: Halt.gleichesStichwort);
  }

  // Zeilen, deren Stichwort auch eine frühere Umbuchung desselben Kontos
  // trifft: Das Geld ging damals an ein eigenes Konto.
  final frueher = <(int, String, int), int>{};
  for (final b in [...lage.buchungen]..sort((a, b) => a.id.compareTo(b.id))) {
    final g = b.gegenkontoId;
    if (b.typ != _umbuchungAbgang && b.typ != _umbuchungZugang) continue;
    if (g == null || g == gegenkontoKeines || lage.konto(g) == null) continue;
    final s = _erstes(lage, b.text);
    if (s != null) frueher.putIfAbsent((b.kontoId, b.typ, s.id), () => g);
  }
  for (final z in pruefbar) {
    final e = ergebnis[z.id]!;
    final s = e.stichwort;
    if (!still(e) || _gewaehlt(z) != null || z.kategorieManuell.isNotEmpty) continue;
    if (s == null || s.keinUebertrag) continue;
    final String typ;
    if (z.betrag < 0 && (e.typ == _ausgabe || e.ziel == Importziel.zahlungen)) {
      typ = _umbuchungAbgang;
    } else if (z.betrag > 0 && e.typ == _erstattung) {
      typ = _umbuchungZugang;
    } else {
      continue;
    }
    final g = frueher[(z.kontoId, typ, s.id)];
    if (g != null) {
      ergebnis[z.id] = e.copyWith(halt: Halt.wieFrueher, gegenkontoWieFrueher: g);
    }
  }

  // Gleich hohe Buchungen und Zahlungen auf anderen Konten im Fenster: Die
  // Zeile ist vielleicht schon dort von Hand erfasst.
  for (final z in pruefbar) {
    final e = ergebnis[z.id]!;
    if (!frei(e) || !e.status.neu || ausgenommen.contains(z.id)) continue;
    final s = _vorzeichenZeile(z);
    final cent = _centZeile(z);
    final treffer = <({int abstand, DateTime datum, Knoten n})>[];
    void pruefe(Knoten n) {
      final o = _seite(lage, n);
      // Erst die billigen Vergleiche: Die meisten Bewegungen scheiden schon
      // an Konto, Betrag oder Vorzeichen aus.
      if (o.konto == z.kontoId || o.cent != cent || o.vorzeichen != s) return;
      final abstand = abstandTage(o.datum, z.datum);
      if (abstand <= gegenseitenfenster(lage, z.kontoId, o.konto) &&
          !lage.belegt.contains(n)) {
        treffer.add((abstand: abstand, datum: nurDatum(o.datum), n: n));
      }
    }

    for (final b in lage.buchungen) {
      if (b.typ == _umbuchungAbgang || b.typ == _umbuchungZugang || b.gegenkontoId != null) {
        continue;
      }
      pruefe((art: Knotenart.buchung, id: b.id));
    }
    for (final p in lage.zahlungen) {
      pruefe((art: Knotenart.zahlung, id: p.id));
    }
    if (treffer.isEmpty) continue;
    treffer.sort((x, y) {
      if (x.abstand != y.abstand) return x.abstand.compareTo(y.abstand);
      final d = x.datum.compareTo(y.datum);
      if (d != 0) return d;
      if (x.n.art != y.n.art) return x.n.art.index.compareTo(y.n.art.index);
      return x.n.id.compareTo(y.n.id);
    });
    ergebnis[z.id] = e.copyWith(
      halt: Halt.gleicherUmsatz,
      gleicherUmsatz: List.unmodifiable([for (final t in treffer) t.n]),
    );
  }
  return ergebnis;
}

/// Ob „N übernehmen“ die Zeile bucht: nicht ohne Kategorie, nicht bereits
/// erfasst und nicht zurückgehalten (auch nicht wegen gleichen Umsatzes).
bool zuordnungUebernehmbar(Zuordnung z) =>
    z.status != Importstatus.kategorieFehlt &&
    z.status != Importstatus.bereitsErfasst &&
    z.halt == Halt.keiner;

/// Ob die Zeile als möglicher Übertrag zurückgehalten ist. Eine Zeile mit
/// gleichem Umsatz ist es nicht: Sie behält ihren Status und zählt wie bisher.
bool alsUebertragZurueckgehalten(Zuordnung z) => switch (z.halt) {
      Halt.moeglich || Halt.mehrdeutig || Halt.gleichesStichwort || Halt.wieFrueher => true,
      Halt.keiner || Halt.gleicherUmsatz => false,
    };

/// Ob unter dem Grund der Satz steht, dass Geld von einem eigenen Konto eine
/// Umbuchung ist: bei Zugängen, deren Gegenseite unklar ist, und – wenn
/// mindestens zwei Konten einen Anfangsstand haben – bei einem Zugang ohne
/// passendes Stichwort auf einem Sparkonto, einer Kreditkarte oder einem
/// Gemeinschaftskonto, das nicht das Hauptkonto ist.
bool zusatzEigenesKonto(Uebertragslage lage, Zuordnung z) {
  switch (z.uebertragsgrund) {
    case Uebertragsgrund.zugangOhneBeleg ||
          Uebertragsgrund.zugangNenntAnderesKonto ||
          Uebertragsgrund.vertragZahltAufAnderesKonto ||
          Uebertragsgrund.zugangAufSammelkonto ||
          Uebertragsgrund.stichwortEinerSparrate:
      return true;
    case Uebertragsgrund.abgangAufSparkonto ||
          Uebertragsgrund.abgangMitZugangsstichwort ||
          Uebertragsgrund.ausgabeAufNichtSparkonto:
      return false;
    case null:
      break;
  }
  if (z.stufe != 8 || !lage.mehrereMitAnfangsstand) return false;
  final zeile = _index(lage).zeilen[z.zeileId];
  if (zeile == null || zeile.betrag <= 0) return false;
  final konto = lage.konto(zeile.kontoId);
  if (konto == null) return false;
  return istSparkonto(konto.art) ||
      konto.art == kontoartKreditkarte ||
      (konto.art == kontoartGemeinschaftskonto && konto.id != lage.hauptkonto);
}

/// Was die Statusspalte an einer zurückgehaltenen Zeile zeigt.
enum Statuszeile { moeglicherUebertrag, gleichesStichwort, gleicherUmsatz, wieFrueher }

/// Die Statuszeile zum Halt der Zeile; null ohne Halt.
Statuszeile? statuszeile(Zuordnung z) => switch (z.halt) {
      Halt.moeglich || Halt.mehrdeutig => Statuszeile.moeglicherUebertrag,
      Halt.gleichesStichwort => Statuszeile.gleichesStichwort,
      Halt.gleicherUmsatz => Statuszeile.gleicherUmsatz,
      Halt.wieFrueher => Statuszeile.wieFrueher,
      Halt.keiner => null,
    };
