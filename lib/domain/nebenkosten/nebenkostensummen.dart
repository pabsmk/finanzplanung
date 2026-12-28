import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../konten/kontostand.dart' show istGueltigerBetrag;
import '../steuer/erklaerung.dart' show summeAufCent;
import 'nebenkosten.dart';
import 'nebenkostentexte.dart' show textNichtRechenbar;
import 'zeitanteil.dart';

/// Eine Abrechnung, wie sie aus der Datenbank kommt, oder ihr Lesefehler.
sealed class Nebenkostenstand {
  const Nebenkostenstand();

  /// Nummer der Eckdaten.
  int get id;

  /// Die Wohnung; `null`, wenn sie nicht bekannt ist.
  int? get wohnungId;

  /// Die Abrechnung, die diese berichtigt.
  int? get berichtigtId;
}

class Nebenkostenabrechnung extends Nebenkostenstand {
  const Nebenkostenabrechnung({
    required this.id,
    required this.wohnungId,
    this.berichtigtId,
    required this.ergebnis,
  });

  @override
  final int id;
  @override
  final int? wohnungId;
  @override
  final int? berichtigtId;
  final Nebenkostenergebnis ergebnis;

  Eckdaten get eckdaten => ergebnis.eckdaten;

  /// Weder Positionen noch ein Betrag laut Abrechnung: nur angelegt.
  bool get leer => ergebnis.positionen.isEmpty && eckdaten.ergebnisLautAbrechnung == null;
}

class UnlesbareNebenkosten extends Nebenkostenstand {
  const UnlesbareNebenkosten({
    required this.id,
    this.wohnungId,
    this.berichtigtId,
    required this.fehler,
  });

  @override
  final int id;
  @override
  final int? wohnungId;
  @override
  final int? berichtigtId;
  final Object fehler;
}

/// Ein Betrag einer Abrechnung ist unendlich, keine Zahl oder zu groß – so
/// eingetragen oder erst in der Rechnung entstanden.
class NebenkostenNichtRechenbar implements Exception {
  const NebenkostenNichtRechenbar();

  @override
  String toString() => textNichtRechenbar;
}

typedef Nebenkosteneingabe = ({
  int id,
  int? wohnungId,
  int? berichtigtId,
  Eckdaten eckdaten,
  List<Kostenposition> positionen,
  Paragraf35aSaetze saetze,
});

/// Rechnet alle Abrechnungen samt Vorjahreswerten. Scheitert eine, wird aus ihr
/// eine [UnlesbareNebenkosten]; die übrigen bleiben. Die Reihenfolge folgt der Nummer.
List<Nebenkostenstand> berechneAbrechnungen(
  Iterable<Nebenkosteneingabe> eingaben, {
  Iterable<UnlesbareNebenkosten> unlesbar = const [],
}) {
  // Der automatische Vergleichswert ist ein gerechneter Anteil und hängt selbst
  // an keinem Vorjahr; ein zweiter Durchgang genügt deshalb.
  final liste = [...eingaben];
  final ohneVorjahr = [
    ...unlesbar,
    for (final e in liste) _rechne(e, const []),
  ];
  final lesbar = {
    for (final s in ohneVorjahr)
      if (s is Nebenkostenabrechnung) s.id,
  };
  return [
    for (final s in ohneVorjahr)
      if (!lesbar.contains(s.id)) s,
    for (final e in liste)
      if (lesbar.contains(e.id)) _rechne(e, _vorjahreswerte(e, ohneVorjahr)),
  ]..sort((a, b) => a.id.compareTo(b.id));
}

Nebenkostenstand _rechne(Nebenkosteneingabe e, List<Vorjahreswert?> vorjahr) {
  try {
    final ergebnis = berechneNebenkosten(
      eckdaten: e.eckdaten,
      positionen: e.positionen,
      saetze: e.saetze,
      vorjahr: vorjahr,
    );
    if (!_istRechenbar(ergebnis)) throw const NebenkostenNichtRechenbar();
    return Nebenkostenabrechnung(
      id: e.id,
      wohnungId: e.wohnungId,
      berichtigtId: e.berichtigtId,
      ergebnis: ergebnis,
    );
  } on Object catch (fehler) {
    return UnlesbareNebenkosten(
      id: e.id,
      wohnungId: e.wohnungId,
      berichtigtId: e.berichtigtId,
      fehler: fehler,
    );
  }
}

/// Ob sich jeder Betrag der Abrechnung in Cent ausdrücken lässt.
bool _istRechenbar(Nebenkostenergebnis e) => [
      for (final p in e.positionen) ...[
        p.meinAnteil,
        p.geltenderAnteil,
        p.betrag35a,
        ?p.vorjahr?.betrag,
      ],
      e.kostenHaus,
      e.kostenGesamt,
      e.ausRuecklage,
      e.herausgerechnet,
      e.abrechenbar,
      e.vorjahrGesamt,
      e.vereinbart,
      e.angerechnet,
      ?e.eckdaten.vorauszahlungRuecklage,
      e.nachgerechnet,
      ?e.ohneHerausrechnen,
      ?e.ergebnisAbrechnung,
      ?e.ergebnisHaushalt,
      ?e.rechnerischeVorauszahlung,
      ?e.anpassung,
      e.kostenProQmMonat,
      for (final art in Paragraf35a.values) ...[e.summe35a(art), e.betrag35a(art)],
      ?e.steuerermaessigung,
    ].every(istGueltigerBetrag);

/// So werden Namen von Kostenarten verglichen.
String _namensform(String kostenart) => kostenart.trim().toLowerCase();

/// Die Vergleichswerte zu den Positionen von [e] aus der Abrechnung davor, der
/// Reihe nach; leer, wenn es keine gibt.
List<Vorjahreswert?> _vorjahreswerte(Nebenkosteneingabe e, List<Nebenkostenstand> alle) {
  final davor = abrechnungDavor(e, alle);
  if (davor == null) return const [];
  final eigeneNamen = [for (final p in e.positionen) _namensform(p.kostenart)];
  final positionen = davor.ergebnis.positionen;
  final namenDavor = [for (final p in positionen) _namensform(p.position.kostenart)];

  Vorjahreswert? wert(String name) {
    if (eigeneNamen.where((n) => n == name).length != 1) return null;
    if (namenDavor.where((n) => n == name).length != 1) return null;
    final anteil = positionen[namenDavor.indexOf(name)].meinAnteil;
    final (betrag, tage) = _umgerechnet(anteil, von: davor.eckdaten, auf: e.eckdaten);
    if (!istGueltigerBetrag(betrag) || round(betrag, 2) == 0) return null;
    return (betrag: betrag, jahr: davor.eckdaten.jahr, umgerechnetAufTage: tage);
  }

  return [for (final name in eigeneNamen) wert(name)];
}

/// [betrag] aus der Zeit der Nutzung in [von], umgerechnet auf die in [auf],
/// samt deren Tagen. Unverändert und ohne Tage, wenn beide gleich viele Monate
/// umfassen oder eine der Zeiten nicht bekannt ist.
(double, int?) _umgerechnet(double betrag, {required Eckdaten von, required Eckdaten auf}) {
  final alt = _genutzteZeit(von);
  final neu = _genutzteZeit(auf);
  if (alt == null || neu == null || gleichLang(alt, neu)) return (betrag, null);
  int tage(Tagesspanne s) => tageZwischen(s.von, s.bis) + 1;
  return (betrag * tage(neu) / tage(alt), tage(neu));
}

Tagesspanne? _genutzteZeit(Eckdaten e) {
  final von = e.von;
  final bis = e.bis;
  if (von == null || bis == null || bis.isBefore(von)) return null;
  return e.nutzungszeitraum ?? (von: von, bis: bis);
}

/// Die Verweise „berichtigt“, die wirken. Einer auf sich selbst oder ins Leere
/// wirkt nicht; nennen sich Abrechnungen im Kreis, bleibt darin der Verweis der
/// kleinsten Nummer ohne Wirkung. So verschwinden nie alle.
Map<int, int> _wirksameVerweise(Iterable<({int id, int? berichtigtId})> alle) {
  final nummern = {for (final a in alle) a.id};
  final verweise = {
    for (final a in alle)
      if (a.berichtigtId case final ziel? when ziel != a.id && nummern.contains(ziel)) a.id: ziel,
  };
  for (final start in [...verweise.keys]) {
    final weg = <int>[];
    int? nummer = start;
    while (nummer != null && !weg.contains(nummer)) {
      weg.add(nummer);
      nummer = verweise[nummer];
    }
    if (nummer == null) continue;
    final ring = weg.sublist(weg.indexOf(nummer));
    verweise.remove(ring.reduce((a, b) => a < b ? a : b));
  }
  return verweise;
}

/// Die Nummern der zählenden Abrechnungen – die einzige Stelle dafür. Es zählt,
/// was keine andere berichtigt; [alle] enthält auch die unlesbaren.
Set<int> zaehlendeAbrechnungen(Iterable<({int id, int? berichtigtId})> alle) {
  final liste = [...alle];
  final ersetzt = _wirksameVerweise(liste).values.toSet();
  return {
    for (final a in liste)
      if (!ersetzt.contains(a.id)) a.id,
  };
}

/// Die Abrechnungen, die [id] unmittelbar oder über eine Kette berichtigt,
/// die unmittelbar berichtigte zuerst.
List<int> berichtigteKette(int id, Iterable<({int id, int? berichtigtId})> alle) {
  final verweise = _wirksameVerweise([...alle]);
  final kette = <int>[];
  for (var ziel = verweise[id]; ziel != null; ziel = verweise[ziel]) {
    kette.add(ziel);
  }
  return kette;
}

/// Nummer und Verweis jeder Abrechnung, so wie [zaehlendeAbrechnungen] sie
/// braucht.
Iterable<({int id, int? berichtigtId})> verweiseVon(Iterable<Nebenkostenstand> alle) =>
    alle.map((s) => (id: s.id, berichtigtId: s.berichtigtId));

/// Summe der zählenden Abrechnungen eines Jahres.
class Nebenkostensumme {
  const Nebenkostensumme({
    required this.jahr,
    required this.betrag,
    required this.vorauszahlungen,
    required this.abrechnungen,
    required this.ohneErgebnis,
    required this.ohneBeschluss,
    required this.unlesbar,
    required this.pruefungOffen,
  });

  /// `null` steht für Abrechnungen ohne Ende des Zeitraums.
  final int? jahr;

  /// Ergebnis des Haushalts; `null`, wenn keine ein Ergebnis hat.
  final double? betrag;

  /// Vorauszahlungen des Haushalts, je Abrechnung × wirksame Quote und auf den
  /// Cent gerundet; ohne Ergebnis zählt eine Abrechnung auch hier nicht mit.
  final double vorauszahlungen;
  final List<Nebenkostenabrechnung> abrechnungen;
  final int ohneErgebnis;

  /// Hausgeldabrechnungen, über die noch nicht beschlossen ist.
  final int ohneBeschluss;

  /// Alle zählenden Abrechnungen, die sich nicht lesen lassen: Ihr Jahr ist
  /// nicht bekannt.
  final int unlesbar;

  /// Abrechnungen, deren Prüfung nicht abgeschlossen ist.
  final int pruefungOffen;

  bool get endgueltig =>
      abrechnungen.isNotEmpty && ohneErgebnis == 0 && ohneBeschluss == 0 && unlesbar == 0;
}

/// Summe der Abrechnungen, die in [jahr] enden; `null` sucht die ohne Ende.
Nebenkostensumme nebenkostensumme(Iterable<Nebenkostenstand> alle, int? jahr) {
  final zaehlend = _zaehlende(alle);
  final abrechnungen = [
    for (final s in zaehlend)
      if (s is Nebenkostenabrechnung && s.eckdaten.jahr == jahr) s,
  ];
  final mitErgebnis = [
    for (final a in abrechnungen)
      if (a.ergebnis.ergebnisHaushalt != null) a,
  ];
  final betraege = [for (final a in mitErgebnis) a.ergebnis.ergebnisHaushalt!];
  return Nebenkostensumme(
    jahr: jahr,
    betrag: switch (betraege) {
      [] => null,
      [final einziger] => einziger,
      _ => summeAufCent(betraege),
    },
    vorauszahlungen: summeAufCent([
      for (final a in mitErgebnis)
        a.ergebnis.vorauszahlungen * (a.eckdaten.wirksameQuote ?? 1),
    ]),
    abrechnungen: abrechnungen,
    ohneErgebnis: abrechnungen.length - mitErgebnis.length,
    ohneBeschluss: abrechnungen
        .where((a) => a.eckdaten.istHausgeld && a.eckdaten.beschlussAm == null)
        .length,
    unlesbar: zaehlend.whereType<UnlesbareNebenkosten>().length,
    pruefungOffen: abrechnungen.where((a) => a.eckdaten.erledigtAm == null).length,
  );
}

/// Was Startseite und Jahresabschluss vor dem Abschluss zeigen: das Planjahr,
/// sonst das jüngste Jahr mit Ergebnis, sonst Abrechnungen ohne Zeitraum. Ohne
/// jedes Ergebnis bleibt der Betrag leer; ohne Abrechnung gibt es nichts.
Nebenkostensumme? laufendeSumme(Iterable<Nebenkostenstand> alle, {required int planjahr}) {
  final liste = [...alle];
  if (liste.isEmpty) return null;
  final jahre = {
    for (final s in _zaehlende(liste))
      if (s is Nebenkostenabrechnung) ?s.eckdaten.jahr,
  }.toList()
    ..sort((a, b) => b.compareTo(a));
  for (final jahr in [planjahr, ...jahre, null]) {
    final summe = nebenkostensumme(liste, jahr);
    if (summe.betrag != null) return summe;
  }
  if (jahre.isNotEmpty) return nebenkostensumme(liste, jahre.first);
  final ohneEnde = nebenkostensumme(liste, null);
  return ohneEnde.abrechnungen.isEmpty ? nebenkostensumme(liste, planjahr) : ohneEnde;
}

/// Die zählende Abrechnung davor: dieselbe Wohnung und Art, das späteste Ende
/// vor dem Beginn von [e]; [alle] enthält auch die unlesbaren.
Nebenkostenabrechnung? abrechnungDavor(
  Nebenkosteneingabe e,
  Iterable<Nebenkostenstand> alle,
) {
  final von = e.eckdaten.von;
  if (von == null || e.wohnungId == null) return null;
  Nebenkostenabrechnung? davor;
  for (final s in _zaehlende(alle)) {
    if (s is! Nebenkostenabrechnung || s.id == e.id || s.wohnungId != e.wohnungId) continue;
    if (s.eckdaten.wirksameArt != e.eckdaten.wirksameArt) continue;
    final bis = s.eckdaten.bis;
    if (bis == null || !nurDatum(bis).isBefore(nurDatum(von))) continue;
    final bisher = davor?.eckdaten.bis;
    final vergleich = bisher == null ? 1 : nurDatum(bis).compareTo(nurDatum(bisher));
    if (vergleich > 0 || vergleich == 0 && s.id > davor!.id) davor = s;
  }
  return davor;
}

/// Die zählenden unter [alle], nach der Nummer geordnet.
List<Nebenkostenstand> _zaehlende(Iterable<Nebenkostenstand> alle) {
  final liste = [...alle];
  final nummern = zaehlendeAbrechnungen(verweiseVon(liste));
  return [
    for (final s in liste)
      if (nummern.contains(s.id)) s,
  ]..sort((a, b) => a.id.compareTo(b.id));
}
