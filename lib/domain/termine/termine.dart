import '../../core/excel/datum.dart';

/// Termine, die höchstens so viele Tage zurückliegen, bleiben in der Liste.
const rueckschauTage = 30;

/// Bis zu dieser Zahl von Tagen gilt ein Termin als dringend („⚠“).
const dringendBisTage = 30;

/// Bis zu dieser Zahl von Tagen steht ein Termin bald an („●“).
const baldBisTage = 90;

/// Woher ein Termin stammt – in der Reihenfolge, in der das Blatt
/// „Termine & Fristen“ seine Quellen untereinander stapelt. Termine am selben
/// Tag bleiben in dieser Reihenfolge.
enum Terminquelle {
  vertraege('Verträge'),
  zaehler('Zähler'),
  kredite('Kredite'),
  sparziele('Sparziele'),
  abrechnungen('Abrechnungen'),

  /// Eigene Termine tragen einen frei gewählten Bereich.
  eigene('Sonstiges'),
  steuer('Steuer'),
  nebenkosten('Nebenkosten'),
  baufinanzierung('Baufinanzierung'),
  rente('Rente');

  const Terminquelle(this.bereich);

  /// Bereich, unter dem die Termine dieser Quelle in der Liste stehen.
  final String bereich;
}

/// Ein Termin oder eine Frist, bevor die Liste gefiltert und sortiert wird.
class Termineintrag {
  const Termineintrag({
    required this.quelle,
    required this.datum,
    required this.bezeichnung,
    this._bereich,
    this.eigenerTerminId,
  });

  /// Kündigungsfrist eines Vertrags; gekündigte Verträge haben keine mehr.
  const Termineintrag.kuendigungsfrist({
    required String vertrag,
    required bool aktiv,
    required DateTime? kuendigenBis,
  }) : this(
          quelle: Terminquelle.vertraege,
          datum: aktiv ? kuendigenBis : null,
          bezeichnung: 'Kündigungsfrist: $vertrag',
        );

  /// Letzter Tag eines Vertrags mit Enddatum, siehe [vertragsendetag].
  const Termineintrag.vertragsende({required String vertrag, required DateTime? datum})
      : this(quelle: Terminquelle.vertraege, datum: datum, bezeichnung: 'Vertrag endet: $vertrag');

  /// Erinnerung an das Sonderkündigungsrecht vor einer Erhöhung durch den
  /// Anbieter, siehe [sonderkuendigungstag].
  const Termineintrag.sonderkuendigungVertrag({required String vertrag, required DateTime? datum})
      : this(
          quelle: Terminquelle.vertraege,
          datum: datum,
          bezeichnung: 'Sonderkündigung prüfen: $vertrag',
        );

  /// Voraussichtlich letzte Rate eines Kredits, solange er läuft.
  const Termineintrag.letzteRate({
    required String kredit,
    required bool laeuft,
    required DateTime? voraussichtlichesEnde,
  }) : this(
          quelle: Terminquelle.kredite,
          datum: laeuft ? voraussichtlichesEnde : null,
          bezeichnung: 'Letzte Rate: $kredit',
        );

  /// Fälligkeit einer Abrechnung, die im Jahresplan berücksichtigt wird.
  const Termineintrag.abrechnung({
    required String name,
    required bool beruecksichtigen,
    required DateTime? faelligAm,
  }) : this(
          quelle: Terminquelle.abrechnungen,
          datum: beruecksichtigen ? faelligAm : null,
          bezeichnung: 'Abrechnung: $name',
        );

  /// Nächste Ablesung eines Zählers: letzte Ablesung plus Ableseintervall.
  const Termineintrag.zaehlerablesung({required String zaehler, required DateTime? naechste})
      : this(
          quelle: Terminquelle.zaehler,
          datum: naechste,
          bezeichnung: 'Zählerablesung: $zaehler',
        );

  /// Nächste Bestandsablesung eines Vorrats.
  const Termineintrag.bestandsablesung({required String vorrat, required DateTime? naechste})
      : this(
          quelle: Terminquelle.zaehler,
          datum: naechste,
          bezeichnung: 'Bestand ablesen: $vorrat',
        );

  /// Am Tag eines Preiswechsels fehlt noch die Ablesung – mit ihr wird der
  /// Verbrauch genau statt nach Tagen aufgeteilt.
  const Termineintrag.ablesungZumPreiswechsel({required String zaehler, required DateTime datum})
      : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Zählerstand zum Preiswechsel ablesen: $zaehler',
        );

  /// Letzter Tag vor einer Preiserhöhung: Bis dahin lässt sich meist
  /// außerordentlich kündigen.
  const Termineintrag.sonderkuendigung({required String zaehler, required DateTime datum})
      : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Sonderkündigung wegen Preiserhöhung prüfen: $zaehler',
        );

  /// Ende der Preisgarantie des laufenden Tarifs.
  const Termineintrag.preisgarantie({required String zaehler, required DateTime datum})
      : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Preisgarantie endet: $zaehler',
        );

  /// Der Bestand eines Vorrats fällt voraussichtlich unter den Meldebestand.
  const Termineintrag.nachbestellen({required String vorrat, required DateTime? datum})
      : this(quelle: Terminquelle.zaehler, datum: datum, bezeichnung: 'Nachbestellen: $vorrat');

  /// Ein Vorrat ohne Meldebestand ist voraussichtlich aufgebraucht.
  const Termineintrag.vorratAufgebraucht({required String vorrat, required DateTime? datum})
      : this(
          quelle: Terminquelle.zaehler,
          datum: datum,
          bezeichnung: 'Vorrat voraussichtlich aufgebraucht: $vorrat',
        );

  /// Ende der Frist für Einwendungen gegen die Nebenkostenabrechnung.
  const Termineintrag.einwendungsfrist(DateTime? einwendungenBis)
      : this(
          quelle: Terminquelle.nebenkosten,
          datum: einwendungenBis,
          bezeichnung: 'Einwendungsfrist Nebenkostenabrechnung',
        );

  /// Ende der Zinsbindung, solange die Baufinanzierung berücksichtigt wird.
  const Termineintrag.endeZinsbindung({required bool aktiv, required DateTime? ende})
      : this(
          quelle: Terminquelle.baufinanzierung,
          datum: aktiv ? ende : null,
          bezeichnung: 'Ende Zinsbindung Baufinanzierung',
        );

  /// Erinnerung, drei Jahre vor dem Ende der Zinsbindung Anschlussangebote
  /// zu vergleichen.
  const Termineintrag.forwardDarlehen({required bool aktiv, required DateTime? vergleichAb})
      : this(
          quelle: Terminquelle.baufinanzierung,
          datum: aktiv ? vergleichAb : null,
          bezeichnung: 'Forward-Darlehen vergleichen',
        );

  /// Abgabefrist der Steuererklärung: bei Pflicht der 31.07. des Folgejahres,
  /// sonst vier Jahre Zeit.
  const Termineintrag.steuererklaerung({
    required int steuerjahr,
    required bool pflicht,
    required DateTime frist,
  }) : this(
          quelle: Terminquelle.steuer,
          datum: frist,
          bezeichnung: 'Steuererklärung $steuerjahr '
              '${pflicht ? '(Pflichtabgabe)' : '(freiwillig, 4 Jahre Zeit)'}',
        );

  /// Zieldatum eines Sparziels.
  const Termineintrag.sparziel({required String name, required DateTime? zieldatum})
      : this(quelle: Terminquelle.sparziele, datum: zieldatum, bezeichnung: 'Sparziel: $name');

  /// Ein selbst eingetragener Termin (tblTermine).
  const Termineintrag.eigener({
    required int id,
    required DateTime datum,
    required String termin,
    required String bereich,
  }) : this(
          quelle: Terminquelle.eigene,
          datum: datum,
          bezeichnung: termin,
          bereich: bereich,
          eigenerTerminId: id,
        );

  final Terminquelle quelle;

  /// `null`, wenn es den Termin derzeit nicht gibt.
  final DateTime? datum;
  final String bezeichnung;
  final String? _bereich;

  /// Schlüssel des eigenen Termins; nur diese lassen sich hier ändern.
  final int? eigenerTerminId;

  String get bereich => _bereich ?? quelle.bereich;
}

/// Wie bald ein Termin ansteht.
enum Dringlichkeit {
  /// Das Datum liegt vor dem Stichtag.
  ueberfaellig,

  /// Heute oder in höchstens [dringendBisTage] Tagen.
  dringend,

  /// In höchstens [baldBisTage] Tagen.
  bald,

  /// Später.
  geplant,
}

/// Dringlichkeit eines Termins, der in [tage] Tagen ansteht.
Dringlichkeit dringlichkeitFuer(int tage) => switch (tage) {
      < 0 => Dringlichkeit.ueberfaellig,
      <= dringendBisTage => Dringlichkeit.dringend,
      <= baldBisTage => Dringlichkeit.bald,
      _ => Dringlichkeit.geplant,
    };

/// Ob [datum] in der Vorschau liegt: höchstens [rueckschauTage] Tage vor dem
/// Stichtag und höchstens [horizontMonate] Monate danach.
bool inVorschau(DateTime datum, {required DateTime stichtag, required int horizontMonate}) =>
    !datum.isBefore(plusTage(stichtag, -rueckschauTage)) &&
    !datum.isAfter(edate(stichtag, horizontMonate));

/// Ein Termin der Liste mit seinem Abstand zum Stichtag.
class Termin {
  const Termin({required this.eintrag, required this.datum, required this.tage});

  final Termineintrag eintrag;
  final DateTime datum;

  /// Tage bis zum Termin; negativ, wenn er zurückliegt.
  final int tage;

  Dringlichkeit get dringlichkeit => dringlichkeitFuer(tage);
}

/// Alle Termine der Vorschau, nach Datum sortiert.
class Terminliste {
  const Terminliste(this.termine);

  final List<Termin> termine;

  int anzahl(Dringlichkeit d) => termine.where((t) => t.dringlichkeit == d).length;

  /// Überfällig oder in höchstens 30 Tagen fällig – die Kennzahl
  /// `FR_Dringend`, die auch das Dashboard zeigt.
  int get dringend => anzahl(Dringlichkeit.ueberfaellig) + anzahl(Dringlichkeit.dringend);

  int get bald => anzahl(Dringlichkeit.bald);

  int get geplant => anzahl(Dringlichkeit.geplant);

  /// Der nächste Termin, der noch nicht verstrichen ist.
  Termin? get naechster => termine.where((t) => t.tage >= 0).firstOrNull;
}

/// Tag des Termins „Vertrag endet“: das Enddatum, bis einschließlich dieses
/// Tags. Danach ist nichts mehr zu tun, deshalb verschwindet der Termin schon
/// am Folgetag statt erst nach der üblichen Rückschau.
DateTime? vertragsendetag({required DateTime? endetAm, required DateTime stichtag}) {
  if (endetAm == null) return null;
  final ende = nurDatum(endetAm);
  return nurDatum(stichtag).isAfter(ende) ? null : ende;
}

/// Tag des Termins „Sonderkündigung prüfen“ vor einer Erhöhung, die ab
/// [gueltigAb] gilt: erst einen Monat vorher, damit Zeit zum Kündigen bleibt;
/// ist der vorbei, der Vortag des Wirksamwerdens. Ab dann gibt es keinen
/// Termin mehr – er ist nie überfällig.
DateTime? sonderkuendigungstag({required DateTime gueltigAb, required DateTime stichtag}) {
  final ab = nurDatum(gueltigAb);
  final heute = nurDatum(stichtag);
  final monatVorher = edate(ab, -1);
  if (!heute.isAfter(monatVorher)) return monatVorher;
  if (heute.isBefore(ab)) return plusTage(ab, -1);
  return null;
}

/// Sammelt die Termine aller Quellen wie das Blatt „Termine & Fristen“:
/// Einträge ohne Datum und außerhalb der Vorschau entfallen, der Rest ist
/// nach Datum sortiert.
Terminliste berechneTermine({
  required DateTime stichtag,
  required int horizontMonate,
  required Iterable<Termineintrag> eintraege,
}) {
  final termine = <(int, Termin)>[];
  for (final (i, eintrag) in eintraege.indexed) {
    final datum = eintrag.datum;
    if (datum == null ||
        !inVorschau(datum, stichtag: stichtag, horizontMonate: horizontMonate)) {
      continue;
    }
    termine.add((i, Termin(eintrag: eintrag, datum: datum, tage: tageZwischen(stichtag, datum))));
  }
  // Wie SORTBY in Excel: bei gleichem Datum bleibt die Reihenfolge der Quellen.
  termine.sort((a, b) {
    final nachDatum = a.$2.datum.compareTo(b.$2.datum);
    if (nachDatum != 0) return nachDatum;
    final nachQuelle = a.$2.eintrag.quelle.index.compareTo(b.$2.eintrag.quelle.index);
    return nachQuelle != 0 ? nachQuelle : a.$1.compareTo(b.$1);
  });
  return Terminliste([for (final (_, termin) in termine) termin]);
}
