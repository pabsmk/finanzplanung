import 'dart:math' as math;

import '../../core/excel/datum.dart';
import 'preise.dart';

/// Eine Ablesung: Zählerstand an einem Tag.
typedef Ablesung = ({DateTime datum, double stand});

/// Eine Ablesung, wie sie gespeichert ist. Wurde der Zähler an dem Tag
/// getauscht, ist [stand] der Endstand des alten und [neuerStand] der
/// Anfangsstand des neuen Zählers.
typedef Rohablesung = ({DateTime datum, double stand, double? neuerStand});

/// Rechnet Zählerwechsel heraus: Die Stände laufen durch, als wäre der erste
/// Zähler nie getauscht worden.
class Standreihe {
  Standreihe(Iterable<Rohablesung> ablesungen)
      : _roh = ablesungen.toList()..sort((a, b) => a.datum.compareTo(b.datum));

  final List<Rohablesung> _roh;

  /// Um so viel liegt die durchlaufende Zählung am [tag] über der des dann
  /// eingebauten Zählers. Eine Ablesung am Tag des Wechsels gehört noch zum
  /// alten Zähler.
  double _versatz(DateTime tag) => _roh
      .where((a) => a.neuerStand != null && a.datum.isBefore(tag))
      .fold(0, (s, a) => s + a.stand - a.neuerStand!);

  /// Ein am [tag] abgelesener [stand] in der durchlaufenden Zählung.
  double durchlaufend(DateTime tag, double stand) => stand + _versatz(tag);

  /// Alle Ablesungen in der durchlaufenden Zählung, älteste zuerst.
  List<Ablesung> get ablesungen =>
      [for (final a in _roh) (datum: a.datum, stand: durchlaufend(a.datum, a.stand))];
}

/// Eine Lieferung für einen Vorrat: Menge und bezahlter Betrag.
typedef Lieferung = ({DateTime datum, double menge, double betrag});

/// Ein Vorrat (Heizöl, Pellets …): Statt eines steigenden Zählerstands gibt
/// es Lieferungen und den gelegentlich abgelesenen Bestand.
class Vorratsrechnung {
  Vorratsrechnung({required Iterable<Ablesung> bestaende, required Iterable<Lieferung> lieferungen})
      : bestaende = bestaende.toList()..sort((a, b) => a.datum.compareTo(b.datum)),
        lieferungen = lieferungen.toList()..sort((a, b) => a.datum.compareTo(b.datum));

  /// Abgelesene Bestände, älteste zuerst. Ein Bestand vom Tag einer
  /// Lieferung gilt als nach der Lieferung abgelesen.
  final List<Ablesung> bestaende;
  final List<Lieferung> lieferungen;

  /// Bis einschließlich [tag] gelieferte Menge.
  double geliefertBis(DateTime tag) =>
      lieferungen.where((l) => !l.datum.isAfter(tag)).fold(0, (s, l) => s + l.menge);

  /// Der Stand eines gedachten Zählers am [tag], wenn dann [bestand] im
  /// Lager ist: alles bis dahin Gelieferte, das nicht mehr da ist.
  double alsZaehlerstand(DateTime tag, double bestand) => geliefertBis(tag) - bestand;

  /// Die Bestände als Stände des gedachten Zählers – damit rechnet ein
  /// Vorrat wie jeder andere Zähler.
  List<Ablesung> get alsZaehler =>
      [for (final b in bestaende) (datum: b.datum, stand: alsZaehlerstand(b.datum, b.stand))];

  /// Preis je Einheit, mit dem der Verbrauch bewertet wird, jeweils ab dem
  /// Tag einer Bestandsablesung: der Durchschnittspreis dessen, was in dem
  /// Abschnitt im Lager war (Bestand davor plus Lieferungen). Der Bestand
  /// vor der ersten Lieferung zählt zum Preis der ersten Lieferung.
  List<({DateTime ab, double preis})> get einheitspreise {
    final mitPreis = lieferungen.where((l) => l.menge > 0).toList();
    if (mitPreis.isEmpty) return const [];
    double preisVor(DateTime tag) {
      final frueher = mitPreis.where((l) => !l.datum.isAfter(tag)).lastOrNull;
      final l = frueher ?? mitPreis.first;
      return l.betrag / l.menge;
    }

    if (bestaende.isEmpty) {
      return [(ab: mitPreis.first.datum, preis: preisVor(mitPreis.first.datum))];
    }

    final ergebnis = <({DateTime ab, double preis})>[];
    var bestand = bestaende.first.stand;
    var schnitt = preisVor(bestaende.first.datum);
    for (var i = 0; i < bestaende.length; i++) {
      // Was zwischen dieser und der nächsten Ablesung kommt, mischt sich in
      // den Bestand; nach der letzten Ablesung alles, was noch geliefert wird.
      final von = bestaende[i].datum;
      final bis = i + 1 < bestaende.length ? bestaende[i + 1].datum : null;
      var menge = bestand;
      var wert = bestand * schnitt;
      for (final l in mitPreis) {
        if (!l.datum.isAfter(von) || (bis != null && l.datum.isAfter(bis))) continue;
        menge += l.menge;
        wert += l.betrag;
      }
      if (menge > 0) schnitt = wert / menge;
      ergebnis.add((ab: von, preis: schnitt));
      if (bis != null) bestand = bestaende[i + 1].stand;
    }
    return ergebnis;
  }
}

/// Angaben, die nur ein Vorrat hat.
typedef Vorratsangaben = ({
  /// Zuletzt abgelesener Bestand.
  double letzterBestand,

  /// Seit dieser Ablesung bis zum Stichtag gelieferte Menge.
  double seitherGeliefert,

  /// Bestand, unter dem nachbestellt werden soll.
  double? meldebestand,
});

/// Wie es um einen Vorrat steht.
class Vorratslage {
  const Vorratslage({
    required this.bestand,
    required this.reichtBis,
    required this.nachbestellenAm,
    required this.nachbestellen,
  });

  /// Geschätzter Bestand am Stichtag: letzte Ablesung plus Lieferungen
  /// seither, minus den durchschnittlichen Verbrauch der Tage seither.
  final double bestand;

  /// Tag, an dem der Vorrat bei durchschnittlichem Verbrauch aufgebraucht ist.
  final DateTime? reichtBis;

  /// Tag, an dem der Bestand unter den Meldebestand fällt.
  final DateTime? nachbestellenAm;

  /// Der Bestand liegt schon unter dem Meldebestand.
  final bool nachbestellen;
}

/// Bewertung eines Zählers (Spalte „Status“ von tblZaehler).
enum Zaehlerstatus {
  keineAblesung,

  /// Die letzte Ablesung liegt länger zurück als das Ableseintervall.
  ablesungFaellig,

  /// Es gibt Ablesungen, aber noch keine Hochrechnung – etwa weil
  /// Abrechnungsbeginn oder Anfangsstand fehlen.
  ohnePrognose,
  nachzahlung,
  guthaben,

  /// Vorrat: Der Bestand liegt unter dem Meldebestand.
  nachbestellen,

  /// Vorrat: Es ist genug da.
  vorratReicht,

  /// Die Kosten sind hochgerechnet, aber es wird ausdrücklich kein Abschlag
  /// gezahlt: Weder Nachzahlung noch Guthaben lassen sich erwarten.
  ohneAbschlag,
}

/// Ob ein Zähler mit dem letzten Tag [abgeschlossenAm] am [tag] noch läuft;
/// am letzten Tag selbst läuft er noch. Für Anzeige und Auswahl zählt dagegen
/// nur, ob ein letzter Tag eingetragen ist.
bool laeuftAm(DateTime? abgeschlossenAm, DateTime tag) =>
    abgeschlossenAm == null || !tag.isAfter(abgeschlossenAm);

/// Die berechneten Spalten eines Zählers.
class ZaehlerStand {
  const ZaehlerStand({
    required this.letzteAblesung,
    required this.letzterStand,
    required this.verbrauchSeitBeginn,
    required this.tageSeitBeginn,
    required this.prognoseJahresverbrauch,
    required this.prognoseJahreskosten,
    required this.abschlaegeJahr,
    required this.naechsteAblesung,
    required this.status,
    this.abrechnungsende,
    this.gutschriften = 0,
    this.vorrat,
    this.ohneAbschlag = false,
  });

  final DateTime? letzteAblesung;

  /// Letzter Stand in der durchlaufenden Zählung (siehe [Standreihe]).
  final double? letzterStand;
  final double? verbrauchSeitBeginn;
  final int? tageSeitBeginn;

  /// Verbrauch seit Abrechnungsbeginn, auf das Abrechnungsjahr hochgerechnet.
  final double? prognoseJahresverbrauch;

  /// Kosten des Abrechnungsjahres: der bisherige Verbrauch zu den Preisen
  /// seiner Tage, der Rest des Jahres hochgerechnet zu den dann gültigen
  /// Preisen, dazu die festen Kosten, abzüglich der Gutschriften.
  final double? prognoseJahreskosten;

  /// Die Abschläge des Abrechnungsjahres, zusammen in Euro.
  final double abschlaegeJahr;

  /// Letzte Ablesung plus Ableseintervall; so steht sie bei den Terminen.
  /// `null` ohne Ablesung oder wenn nicht erinnert wird.
  final DateTime? naechsteAblesung;
  final Zaehlerstatus status;

  /// Erster Tag nach dem Abrechnungsjahr: der Beginn ein Jahr später.
  final DateTime? abrechnungsende;

  /// Boni und Gutschriften im Abrechnungsjahr.
  final double gutschriften;

  /// Nur bei einem Vorrat mit Ablesung.
  final Vorratslage? vorrat;

  /// Im ganzen Abrechnungsjahr gelten nur Preisstände ausdrücklich ohne
  /// Abschlag. Beim Vorrat immer `false`: Er kennt keine Abschläge.
  final bool ohneAbschlag;

  /// Abschläge minus hochgerechnete Kosten: positiv ist ein Guthaben. Ein
  /// Vorrat hat keine Abschläge und damit kein Ergebnis, ebenso ein Zähler
  /// ausdrücklich ohne Abschlag.
  double? get prognoseErgebnis => prognoseJahreskosten == null || vorrat != null || ohneAbschlag
      ? null
      : abschlaegeJahr - prognoseJahreskosten!;
}

/// Berechnet einen Zähler aus Preisverlauf, Abrechnungsbeginn und seinen
/// Ablesungen. Mit [vorrat] gilt er als Vorrat; [ablesungen] und
/// [standBeiBeginn] sind dann die Stände des gedachten Zählers
/// ([Vorratsrechnung.alsZaehler]). Ohne [ableseintervallTage] wird nie an eine
/// Ablesung erinnert.
ZaehlerStand berechneZaehler({
  required Preisverlauf preise,
  required DateTime? abrechnungsbeginn,
  required double? standBeiBeginn,
  required Iterable<Ablesung> ablesungen,
  required DateTime stichtag,
  required int? ableseintervallTage,
  Iterable<Gutschrift> gutschriften = const [],
  Vorratsangaben? vorrat,
}) {
  final sortiert = ablesungen.toList()..sort((a, b) => a.datum.compareTo(b.datum));
  final letzte = sortiert.lastOrNull;
  final ende = abrechnungsbeginn == null ? null : edate(abrechnungsbeginn, 12);
  final abschlaege = abrechnungsbeginn == null
      ? preise.am(stichtag)?.abschlaegeFuer(12) ?? 0.0
      : preise.abschlaege(abrechnungsbeginn, ende!);
  final ohneAbschlag = vorrat == null &&
      (abrechnungsbeginn == null
          ? preise.am(stichtag)?.ohneAbschlag ?? false
          : preise.ohneAbschlag(abrechnungsbeginn, ende!));
  final boni = abrechnungsbeginn == null
      ? 0.0
      : gutschriftenImZeitraum(gutschriften, abrechnungsbeginn, ende!);

  double? verbrauch;
  int? tage;
  double? jahresverbrauch;
  double? jahreskosten;
  if (letzte != null && abrechnungsbeginn != null && standBeiBeginn != null) {
    verbrauch = letzte.stand - standBeiBeginn;
    tage = tageZwischen(abrechnungsbeginn, letzte.datum);
    if (tage > 0) {
      final jahrestage = tageZwischen(abrechnungsbeginn, ende!);
      jahresverbrauch = verbrauch / tage * jahrestage;

      // Bisher: jede Strecke zwischen zwei Ablesungen zu den Preisen ihrer Tage.
      var bisher = 0.0;
      Ablesung vorher = (datum: abrechnungsbeginn, stand: standBeiBeginn);
      for (final a in sortiert) {
        if (!a.datum.isAfter(abrechnungsbeginn)) continue;
        bisher += preise.verbrauchskosten(vorher.datum, a.datum, a.stand - vorher.stand);
        vorher = a;
      }
      final double verbrauchskosten;
      if (letzte.datum.isBefore(ende)) {
        // Rest des Jahres: der Tagesverbrauch zu den dann gültigen Preisen.
        final rest = verbrauch / tage * tageZwischen(letzte.datum, ende);
        verbrauchskosten = bisher + preise.verbrauchskosten(letzte.datum, ende, rest);
      } else {
        // Das Abrechnungsjahr ist schon vorbei: auf ein Jahr zurückgerechnet.
        verbrauchskosten = bisher / tage * jahrestage;
      }
      jahreskosten = verbrauchskosten + preise.grundkosten(abrechnungsbeginn, ende) - boni;
    }
  }

  Vorratslage? lage;
  if (vorrat != null && letzte != null) {
    final tagesverbrauch = verbrauch == null || (tage ?? 0) <= 0 ? null : verbrauch / tage!;
    final seither = math.max(0, tageZwischen(letzte.datum, stichtag));
    final bestand =
        vorrat.letzterBestand + vorrat.seitherGeliefert - (tagesverbrauch ?? 0) * seither;
    final melde = vorrat.meldebestand;
    DateTime? inTagen(double menge) => tagesverbrauch == null || tagesverbrauch <= 0
        ? null
        : plusTage(stichtag, (math.max(0, menge) / tagesverbrauch).floor());
    lage = Vorratslage(
      bestand: bestand,
      reichtBis: inTagen(bestand),
      nachbestellenAm: melde == null ? null : inTagen(bestand - melde),
      nachbestellen: melde != null && bestand <= melde,
    );
  }

  final faellig = letzte != null &&
      ableseintervallTage != null &&
      tageZwischen(letzte.datum, stichtag) > ableseintervallTage;
  final Zaehlerstatus status;
  if (letzte == null) {
    status = Zaehlerstatus.keineAblesung;
  } else if (vorrat != null) {
    status = lage!.nachbestellen
        ? Zaehlerstatus.nachbestellen
        : faellig
            ? Zaehlerstatus.ablesungFaellig
            : jahreskosten == null
                ? Zaehlerstatus.ohnePrognose
                : Zaehlerstatus.vorratReicht;
  } else if (faellig) {
    status = Zaehlerstatus.ablesungFaellig;
  } else if (jahreskosten == null) {
    status = Zaehlerstatus.ohnePrognose;
  } else if (ohneAbschlag) {
    status = Zaehlerstatus.ohneAbschlag;
  } else {
    status = abschlaege - jahreskosten < 0 ? Zaehlerstatus.nachzahlung : Zaehlerstatus.guthaben;
  }

  return ZaehlerStand(
    letzteAblesung: letzte?.datum,
    letzterStand: letzte?.stand,
    verbrauchSeitBeginn: verbrauch,
    tageSeitBeginn: tage,
    prognoseJahresverbrauch: jahresverbrauch,
    prognoseJahreskosten: jahreskosten,
    abschlaegeJahr: abschlaege,
    naechsteAblesung: letzte == null || ableseintervallTage == null
        ? null
        : plusTage(letzte.datum, ableseintervallTage),
    status: status,
    abrechnungsende: ende,
    gutschriften: boni,
    vorrat: lage,
    ohneAbschlag: ohneAbschlag,
  );
}

/// Eine Ablesung mit dem Verbrauch seit der vorherigen (Blatt Zählerstände).
class Verbrauchsablesung {
  const Verbrauchsablesung({
    required this.datum,
    required this.stand,
    required this.vorherige,
    required this.kosten,
    required this.grundkosten,
  });

  final DateTime datum;

  /// Stand in der durchlaufenden Zählung (siehe [Standreihe]).
  final double stand;

  /// Die Ablesung davor; `null` bei der ersten.
  final Ablesung? vorherige;

  /// Verbrauch zu den Preisen seiner Tage, ohne Grundpreis; `null` bei der
  /// ersten Ablesung.
  final double? kosten;

  /// Feste Kosten der Tage seit der vorherigen Ablesung.
  final double? grundkosten;

  double? get verbrauch => vorherige == null ? null : stand - vorherige!.stand;

  int? get tage => vorherige == null ? null : tageZwischen(vorherige!.datum, datum);

  double? get proTag => (tage ?? 0) == 0 ? null : verbrauch! / tage!;

  /// Verbrauch und fester Anteil zusammen.
  double? get gesamtkosten => kosten == null ? null : kosten! + (grundkosten ?? 0);

  /// Monat, dem der Verbrauch zugerechnet wird: Eine Ablesung am Ersten
  /// zählt zum Vormonat.
  DateTime get verbrauchsmonat => monatsanfang(plusTage(datum, -1));
}

/// Ordnet die Ablesungen eines Zählers nach Datum, stellt jeder ihre
/// vorherige zur Seite und bewertet den Verbrauch mit den Preisen seiner Tage.
List<Verbrauchsablesung> berechneAblesungen(
  Iterable<Ablesung> ablesungen, {
  required Preisverlauf preise,
}) {
  final sortiert = ablesungen.toList()..sort((a, b) => a.datum.compareTo(b.datum));
  return [
    for (final (i, a) in sortiert.indexed)
      () {
        final vorherige = i == 0 ? null : sortiert[i - 1];
        return Verbrauchsablesung(
          datum: a.datum,
          stand: a.stand,
          vorherige: vorherige,
          kosten: vorherige == null
              ? null
              : preise.verbrauchskosten(vorherige.datum, a.datum, a.stand - vorherige.stand),
          grundkosten: vorherige == null ? null : preise.grundkosten(vorherige.datum, a.datum),
        );
      }(),
  ];
}

/// Verbrauch und Kosten eines Zählers in den zwölf Monaten eines Jahres
/// (Blatt Verbrauchsanalyse).
class Jahresverbrauch {
  const Jahresverbrauch({
    required this.verbrauch,
    required this.kosten,
    required this.grundkosten,
  });

  /// Januar bis Dezember.
  final List<double> verbrauch;

  /// Verbrauchskosten ohne Grundpreis.
  final List<double> kosten;

  /// Feste Kosten der abgelesenen Zeiträume.
  final List<double> grundkosten;

  double get summeVerbrauch => verbrauch.fold(0, (s, v) => s + v);
  double get summeKosten => kosten.fold(0, (s, k) => s + k);
  double get summeGesamtkosten => summeKosten + grundkosten.fold(0, (s, k) => s + k);
}

/// Verteilt die Verbräuche der [ablesungen] auf die Monate von [jahr].
Jahresverbrauch berechneJahresverbrauch(Iterable<Verbrauchsablesung> ablesungen, int jahr) {
  final verbrauch = List<double>.filled(12, 0);
  final kosten = List<double>.filled(12, 0);
  final grundkosten = List<double>.filled(12, 0);
  for (final a in ablesungen) {
    final monat = a.verbrauchsmonat;
    if (monat.year != jahr || a.verbrauch == null) continue;
    verbrauch[monat.month - 1] += a.verbrauch!;
    kosten[monat.month - 1] += a.kosten!;
    grundkosten[monat.month - 1] += a.grundkosten ?? 0;
  }
  return Jahresverbrauch(verbrauch: verbrauch, kosten: kosten, grundkosten: grundkosten);
}

/// Eine festgehaltene Jahresabrechnung neben dem, was die App für denselben
/// Zeitraum rechnet.
class Abrechnungsvergleich {
  const Abrechnungsvergleich({
    required this.verbrauch,
    required this.tage,
    required this.kostenLautApp,
    required this.abschlaegeLautApp,
    required this.kostenLautAbrechnung,
    required this.abschlaegeGezahlt,
  });

  final double verbrauch;
  final int tage;

  /// Verbrauch zu den Preisen seiner Tage, feste Kosten, abzüglich Gutschriften.
  final double kostenLautApp;

  /// Die Abschläge, die laut Preisverlauf im Zeitraum fällig waren.
  final double abschlaegeLautApp;

  /// `null`, solange der Betrag der Abrechnung nicht eingetragen ist.
  final double? kostenLautAbrechnung;
  final double? abschlaegeGezahlt;

  double get kosten => kostenLautAbrechnung ?? kostenLautApp;
  double get abschlaege => abschlaegeGezahlt ?? abschlaegeLautApp;

  /// Abschläge minus Kosten: positiv ist ein Guthaben.
  double get ergebnis => abschlaege - kosten;

  /// Um so viel liegt die Abrechnung über der Rechnung der App.
  double? get abweichung =>
      kostenLautAbrechnung == null ? null : kostenLautAbrechnung! - kostenLautApp;
}

/// Rechnet den Zeitraum einer Abrechnung nach: von [von] bis einschließlich
/// [bis], vom [anfangsstand] zum [endstand] (beide durchlaufend gezählt).
Abrechnungsvergleich berechneAbrechnung({
  required DateTime von,
  required DateTime bis,
  required double anfangsstand,
  required double endstand,
  required Iterable<Ablesung> ablesungen,
  required Preisverlauf preise,
  Iterable<Gutschrift> gutschriften = const [],
  double? kosten,
  double? abschlaege,
}) {
  final ende = plusTage(bis, 1);
  final dazwischen = ablesungen
      .where((a) => a.datum.isAfter(von) && a.datum.isBefore(ende))
      .toList()
    ..sort((a, b) => a.datum.compareTo(b.datum));
  var verbrauchskosten = 0.0;
  Ablesung vorher = (datum: von, stand: anfangsstand);
  for (final a in [...dazwischen, (datum: ende, stand: endstand)]) {
    verbrauchskosten += preise.verbrauchskosten(vorher.datum, a.datum, a.stand - vorher.stand);
    vorher = a;
  }
  return Abrechnungsvergleich(
    verbrauch: endstand - anfangsstand,
    tage: tageZwischen(von, ende),
    kostenLautApp: verbrauchskosten +
        preise.grundkosten(von, ende) -
        gutschriftenImZeitraum(gutschriften, von, ende),
    abschlaegeLautApp: preise.abschlaege(von, ende),
    kostenLautAbrechnung: kosten,
    abschlaegeGezahlt: abschlaege,
  );
}
