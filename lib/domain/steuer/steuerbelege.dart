import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../data/seed/steuerlisten.dart';
import '../konten/kontostand.dart' show centVon, istGueltigerBetrag;

/// Bereich, in den das Blatt Steuer einen Beleg rechnet (tblSteuerKat[Bereich]),
/// in der Reihenfolge der Summen neben der Belegtabelle.
enum Steuerbereich {
  werbungskosten('Werbungskosten'),
  gewerkschaft('Gewerkschaft'),
  werbungskostenRente('WK Rente'),
  altersvorsorge('Altersvorsorge'),
  basisKvPv('Basis KV/PV'),
  sonstigeVorsorge('Sonstige Vorsorge'),
  kirchensteuer('Kirchensteuer'),
  spenden('Spenden'),
  kinderbetreuung('Kinderbetreuung'),
  schulgeld('Schulgeld'),
  aussergewoehnlicheBelastung('Außergew. Belastung'),
  haushaltsnah('§35a Haushalt'),
  handwerker('§35a Handwerker'),

  /// Nur zur Information; geht nicht in die Schätzung ein.
  info('Info');

  const Steuerbereich(this.bezeichnung);

  final String bezeichnung;

  static Steuerbereich? von(String bezeichnung) {
    for (final b in values) {
      if (b.bezeichnung == bezeichnung) return b;
    }
    return null;
  }

  /// Die Bereiche, die in die Schätzung eingehen.
  static List<Steuerbereich> get wirksame => [
        for (final b in values)
          if (b != info) b,
      ];
}

/// Wem ein Beleg gehört (tblPersonSteuer). Gemeinsame Belege zählen bei
/// beiden Personen je zur Hälfte; gibt nur eine Person im Haushalt eine
/// Erklärung ab, zählen sie bei ihr ganz.
enum Belegperson {
  person1('Person 1'),
  person2('Person 2'),
  gemeinsam('Gemeinsam');

  const Belegperson(this.bezeichnung);

  final String bezeichnung;

  static Belegperson von(String bezeichnung) =>
      values.firstWhere((p) => p.bezeichnung == bezeichnung, orElse: () => gemeinsam);
}

/// Eine Steuerkategorie mit Bereich und Anlage (tblSteuerKat).
class Steuerkategorie {
  const Steuerkategorie(this.name, this.bereich, this.anlage);

  final String name;
  final Steuerbereich bereich;
  final String anlage;
}

/// Alle Steuerkategorien in der Reihenfolge der Finanzmappe.
final List<Steuerkategorie> steuerkategorienliste = [
  for (final k in steuerkategorien)
    Steuerkategorie(k.kategorie, Steuerbereich.von(k.bereich) ?? Steuerbereich.info, k.anlage),
];

/// Die Kategorie mit diesem Namen; `null`, wenn es sie nicht gibt.
Steuerkategorie? steuerkategorie(String name) {
  for (final k in steuerkategorienliste) {
    if (k.name == name) return k;
  }
  return null;
}

/// Ein steuerlich relevanter Beleg (Zeile in tblSteuerbelege).
class Steuerbeleg {
  const Steuerbeleg({
    required this.datum,
    required this.beschreibung,
    required this.kategorie,
    required this.person,
    required this.betrag,
    this.erstattung = 0,
    this.belegVorhanden = true,
    this.notiz = '',
    this.id,
    this.automatisch = false,
    this.gewaehltesSteuerjahr,
    this.herkunft,
    this.buchungId,
    this.zahlungId,
    this.anzeigezusatz = '',
    this.abrechnungId,
  });

  final DateTime datum;
  final String beschreibung;

  /// Name der Steuerkategorie, siehe [steuerkategorienliste].
  final String kategorie;
  final Belegperson person;
  final double betrag;

  /// Was z. B. die Krankenkasse oder eine Zusatzversicherung erstattet hat.
  final double erstattung;
  final bool belegVorhanden;
  final String notiz;

  /// Schlüssel des gespeicherten Belegs; `null` bei automatischen Belegen.
  final int? id;

  /// Aus einem anderen Modul übernommen (Nebenkostenabrechnung) und dort zu
  /// ändern.
  final bool automatisch;

  /// Für dieses Steuerjahr festgelegt; `null` heißt: das Jahr des Datums.
  final int? gewaehltesSteuerjahr;

  /// Woher ein gespeicherter Beleg stammt, z. B. „nebenkosten“; `null` bei
  /// einem von Hand erfassten.
  final String? herkunft;

  /// Nummer der Buchung oder der Vertragszahlung, zu der ein gespeicherter
  /// Beleg gehört, wie sie in der Datenbank steht. Ob es sie noch gibt, sagt
  /// die Nummer allein nicht.
  final int? buchungId;
  final int? zahlungId;

  /// Was die kleine Zeile der Belegliste über die Nebenkostenabrechnung ergänzt,
  /// etwa die Wohnung. Steht weder in der Datenbank noch in einer Ausgabe.
  final String anzeigezusatz;

  /// Nummer der Eckdaten, aus denen ein automatischer Beleg stammt, für den
  /// Sprung dorthin.
  final int? abrechnungId;

  /// Derselbe Beleg mit [zusatz] für die Belegliste.
  Steuerbeleg mitAnzeigezusatz(String zusatz) => Steuerbeleg(
        datum: datum,
        beschreibung: beschreibung,
        kategorie: kategorie,
        person: person,
        betrag: betrag,
        erstattung: erstattung,
        belegVorhanden: belegVorhanden,
        notiz: notiz,
        id: id,
        automatisch: automatisch,
        gewaehltesSteuerjahr: gewaehltesSteuerjahr,
        herkunft: herkunft,
        buchungId: buchungId,
        zahlungId: zahlungId,
        anzeigezusatz: zusatz,
        abrechnungId: abrechnungId,
      );

  /// Betrag abzüglich Erstattung, nie negativ (Spalte „Absetzbar“).
  double get absetzbar => math.max(0, betrag - erstattung);

  /// `null` bei einer unbekannten Kategorie („⚠ Kategorie prüfen“).
  Steuerbereich? get bereich => steuerkategorie(kategorie)?.bereich;

  String get anlage => steuerkategorie(kategorie)?.anlage ?? '';

  /// Das festgelegte Steuerjahr, sonst das Jahr des Belegdatums.
  int get steuerjahr => gewaehltesSteuerjahr ?? datum.year;
}

/// So viele Kalendertage darf ein Beleg höchstens von einer Zahlung entfernt
/// sein, um ihr ähnlich zu sein.
const aehnlicheBelegeTage = 31;

/// Die [belege], die schon zu einer Zahlung vom [datum] gehören könnten: ohne
/// Quelle ([hatQuelle]), mit einem der [centbetraege] und höchstens
/// [aehnlicheBelegeTage] Tage davor oder danach, auch über den Jahreswechsel.
/// Der nächstgelegene steht vorn, bei gleichem Abstand der mit der kleinsten
/// Nummer; Belege ohne Nummer stehen dann hinten.
List<Steuerbeleg> aehnlicheBelege(
  Iterable<Steuerbeleg> belege, {
  required DateTime datum,
  required Set<int> centbetraege,
  required bool Function(Steuerbeleg) hatQuelle,
}) {
  final treffer = [
    for (final (stelle, beleg) in belege.indexed)
      if (tageZwischen(datum, beleg.datum).abs() case final abstand
          when abstand <= aehnlicheBelegeTage &&
              // Ein beschädigter Betrag hat keine Cent und ist keinem gleich.
              istGueltigerBetrag(beleg.betrag) &&
              centbetraege.contains(centVon(beleg.betrag)) &&
              !hatQuelle(beleg))
        (beleg: beleg, abstand: abstand, stelle: stelle),
  ]..sort((a, b) {
      final nachAbstand = a.abstand.compareTo(b.abstand);
      if (nachAbstand != 0) return nachAbstand;
      return switch ((a.beleg.id, b.beleg.id)) {
        (final int x, final int y) => x.compareTo(y),
        (int(), null) => -1,
        (null, int()) => 1,
        (null, null) => a.stelle.compareTo(b.stelle),
      };
    });
  return [for (final t in treffer) t.beleg];
}

/// Summe eines Bereichs im Steuerjahr (Steuerbelege!O5:Q17).
typedef Belegsumme = ({Steuerbereich bereich, int anzahl, double absetzbar});

/// Die Belege eines Steuerjahres, nach Bereich und Person ausgewertet.
class Belegauswertung {
  Belegauswertung(Iterable<Steuerbeleg> belege, this.steuerjahr)
      : belege = [
          for (final b in belege)
            if (b.steuerjahr == steuerjahr) b,
        ];

  final int steuerjahr;

  /// Die Belege des Steuerjahres.
  final List<Steuerbeleg> belege;

  Iterable<Steuerbeleg> _von(Steuerbereich bereich, [Belegperson? person]) =>
      belege.where((b) => b.bereich == bereich && (person == null || b.person == person));

  static double _absetzbar(Iterable<Steuerbeleg> belege) =>
      belege.fold(0, (summe, b) => summe + b.absetzbar);

  /// Absetzbarer Betrag eines Bereichs über alle Personen.
  double summe(Steuerbereich bereich) => _absetzbar(_von(bereich));

  /// Absetzbarer Betrag der Belege, die genau dieser Person zugeordnet sind –
  /// bei [Belegperson.gemeinsam] nur die gemeinsamen.
  double summeVon(Steuerbereich bereich, Belegperson person) => _absetzbar(_von(bereich, person));

  /// Ob es im Steuerjahr irgendeinen Beleg dieser Person gibt – auch einen,
  /// der nicht in die Schätzung eingeht.
  bool hatBeleg(Belegperson person) => belege.any((b) => b.person == person);

  /// Ob ein Beleg dieser Person die Schätzung beeinflussen kann: Er gehört zu
  /// einem wirksamen Bereich, und von seinem Betrag bleibt etwas absetzbar.
  bool hatWirksamenBeleg(Belegperson person) => belege.any(
        (b) =>
            b.person == person &&
            b.bereich != null &&
            b.bereich != Steuerbereich.info &&
            b.absetzbar != 0,
      );

  /// Was einer Person aus einem Bereich zusteht: ihre eigenen Belege und die
  /// Hälfte der gemeinsamen.
  double anteil(Steuerbereich bereich, Belegperson person) =>
      _absetzbar(_von(bereich, person)) + _absetzbar(_von(bereich, Belegperson.gemeinsam)) / 2;

  /// Anzahl und Summe je Bereich, ohne die reinen Info-Kategorien.
  List<Belegsumme> get summen => [
        for (final bereich in Steuerbereich.wirksame)
          (bereich: bereich, anzahl: _von(bereich).length, absetzbar: summe(bereich)),
      ];

  /// Belege, zu denen der Nachweis noch fehlt.
  int get fehlendeBelege => belege.where((b) => !b.belegVorhanden).length;
}
