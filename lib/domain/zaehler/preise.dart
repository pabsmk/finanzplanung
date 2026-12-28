import '../../core/excel/datum.dart';

/// Wie ein Preisbestandteil berechnet wird.
enum Preisart {
  /// Je verbrauchter Einheit, z. B. Arbeitspreis, Abwasser, CO₂-Preis.
  jeEinheit('einheit'),

  /// Fester Betrag je Monat, z. B. Grundpreis.
  jeMonat('monat'),

  /// Fester Betrag je Jahr, z. B. Grundpreis, Leistungs- oder Messpreis.
  jeJahr('jahr');

  const Preisart(this.schluessel);

  /// So steht die Art in der Datenbank.
  final String schluessel;

  static Preisart aus(String schluessel) =>
      values.firstWhere((a) => a.schluessel == schluessel, orElse: () => Preisart.jeEinheit);
}

/// Ein Bestandteil eines Preises, z. B. „Arbeitspreis 0,32 € je kWh“.
class Preisbestandteil {
  const Preisbestandteil({
    required this.bezeichnung,
    required this.art,
    required this.betrag,
    this.zaehlwerk,
    this.ohneAbzugszaehler,
  });

  final String bezeichnung;
  final Preisart art;

  /// Euro je Abrechnungseinheit, je Monat oder je Jahr.
  final double betrag;

  /// Zählwerk, für das der Preis gilt. Wird nur weitergereicht, damit das
  /// Speichern eines Preisstands die Angabe nicht verliert.
  final int? zaehlwerk;

  /// Ob Abzugszähler die Menge mindern. Wird nur weitergereicht wie [zaehlwerk].
  final bool? ohneAbzugszaehler;
}

/// Was ab einem Tag für einen Zähler gilt: Preise, Abschlag, Anbieter und Tarif.
class Preisstand {
  const Preisstand({
    required this.gueltigAb,
    this.bestandteile = const [],
    this.abschlagMonat = 0,
    this.abschlaegeJahr,
    this.faktor = 1,
    this.anbieter = '',
    this.tarif = '',
    this.preisgarantieBis,
    this.mitgeteiltAm,
    this.notiz = '',
  });

  /// Ein Arbeitspreis und ein Grundpreis pro Monat – der Tarif der Finanzmappe.
  Preisstand.einfach({
    required DateTime gueltigAb,
    required double arbeitspreis,
    double grundpreisMonat = 0,
    double abschlagMonat = 0,
  }) : this(
          gueltigAb: gueltigAb,
          abschlagMonat: abschlagMonat,
          bestandteile: [
            Preisbestandteil(
              bezeichnung: 'Arbeitspreis',
              art: Preisart.jeEinheit,
              betrag: arbeitspreis,
            ),
            Preisbestandteil(
              bezeichnung: 'Grundpreis',
              art: Preisart.jeMonat,
              betrag: grundpreisMonat,
            ),
          ],
        );

  final DateTime gueltigAb;
  final List<Preisbestandteil> bestandteile;

  /// Betrag je Abschlag; bei zwölf Abschlägen im Jahr der Betrag je Monat.
  final double abschlagMonat;

  /// Zahl der Abschläge im Jahr: `null` heißt zwölf, 0 ausdrücklich ohne
  /// Abschlag.
  final int? abschlaegeJahr;

  /// Abrechnungseinheiten je Einheit des Zählers; beim Gas die kWh je m³
  /// (Zustandszahl mal Brennwert), sonst 1.
  final double faktor;
  final String anbieter;
  final String tarif;
  final DateTime? preisgarantieBis;

  /// Tag, an dem der Anbieter den Preis mitgeteilt hat. Wird nur
  /// weitergereicht, damit das Speichern die Angabe nicht verliert.
  final DateTime? mitgeteiltAm;
  final String notiz;

  double _summe(Preisart art) =>
      bestandteile.where((b) => b.art == art).fold(0, (s, b) => s + b.betrag);

  /// Euro je Abrechnungseinheit: alle verbrauchsabhängigen Bestandteile.
  double get jeAbrechnungseinheit => _summe(Preisart.jeEinheit);

  /// Euro je Einheit des Zählers.
  double get arbeitspreis => jeAbrechnungseinheit * faktor;

  /// Feste Kosten eines Jahres.
  double get grundpreisJahr => _summe(Preisart.jeJahr) + _summe(Preisart.jeMonat) * 12;

  /// Zahl der verbrauchsabhängigen Bestandteile.
  int get anzahlJeEinheit => bestandteile.where((b) => b.art == Preisart.jeEinheit).length;

  /// Ausdrücklich ohne Abschlag. Ein Abschlag von 0 € ohne diese Angabe ist
  /// dagegen ein Abschlag wie jeder andere.
  bool get ohneAbschlag => abschlaegeJahr == 0;

  /// Abschläge für [monate] Monate; zwölf im Jahr rechnen ohne Umweg.
  double abschlaegeFuer(int monate) {
    final anzahl = abschlaegeJahr;
    if (anzahl == null || anzahl == 12) return abschlagMonat * monate;
    if (anzahl == 0) return 0;
    return abschlagMonat * monate * anzahl / 12;
  }
}

/// Ein Stück eines Zeitraums, in dem derselbe Preisstand gilt; [bis] zählt
/// nicht mehr dazu.
typedef Preisabschnitt = ({DateTime von, DateTime bis, Preisstand stand});

int _tageImJahr(int jahr) => tageZwischen(DateTime.utc(jahr), DateTime.utc(jahr + 1));

/// Die Preisstände eines Zählers in zeitlicher Folge.
class Preisverlauf {
  Preisverlauf(Iterable<Preisstand> staende)
      : staende = staende.toList()..sort((a, b) => a.gueltigAb.compareTo(b.gueltigAb));

  /// Älteste zuerst.
  final List<Preisstand> staende;

  bool get istLeer => staende.isEmpty;

  /// Der Preisstand, der am [tag] gilt. Vor dem ersten gilt der erste: Wer
  /// keinen älteren Preis kennt, rechnet mit dem ältesten bekannten.
  Preisstand? am(DateTime tag) {
    if (staende.isEmpty) return null;
    var treffer = staende.first;
    for (final s in staende) {
      if (s.gueltigAb.isAfter(tag)) break;
      treffer = s;
    }
    return treffer;
  }

  /// Der Preisstand vor [stand]; `null` beim ersten.
  Preisstand? vorgaenger(Preisstand stand) {
    final i = staende.indexOf(stand);
    return i <= 0 ? null : staende[i - 1];
  }

  /// Der Tag, an dem [stand] abgelöst wird; `null` beim neuesten.
  DateTime? abgeloestAm(Preisstand stand) {
    final i = staende.indexOf(stand);
    return i < 0 || i + 1 >= staende.length ? null : staende[i + 1].gueltigAb;
  }

  /// Zerlegt den Zeitraum von [von] bis vor [bis] in Abschnitte gleichen
  /// Preisstands.
  List<Preisabschnitt> abschnitte(DateTime von, DateTime bis) {
    final ergebnis = <Preisabschnitt>[];
    for (final (i, s) in staende.indexed) {
      final start = i == 0 || s.gueltigAb.isBefore(von) ? von : s.gueltigAb;
      final naechster = i + 1 < staende.length ? staende[i + 1].gueltigAb : null;
      final ende = naechster != null && naechster.isBefore(bis) ? naechster : bis;
      if (start.isBefore(ende)) ergebnis.add((von: start, bis: ende, stand: s));
    }
    return ergebnis;
  }

  /// Kosten eines [verbrauch]s, der sich gleichmäßig über die Tage von [von]
  /// bis vor [bis] verteilt: Wechselt dazwischen der Preis, wird nach Tagen
  /// aufgeteilt – so rechnet auch ein Versorger ohne Zwischenablesung.
  double verbrauchskosten(DateTime von, DateTime bis, double verbrauch) {
    final tage = tageZwischen(von, bis);
    if (tage <= 0) return verbrauch * (am(bis)?.arbeitspreis ?? 0);
    var kosten = 0.0;
    for (final a in abschnitte(von, bis)) {
      kosten += verbrauch * (tageZwischen(a.von, a.bis) / tage) * a.stand.arbeitspreis;
    }
    return kosten;
  }

  /// Feste Kosten von [von] bis vor [bis], taggenau: Jeder Tag kostet den
  /// Jahresbetrag geteilt durch die Tage seines Kalenderjahres.
  double grundkosten(DateTime von, DateTime bis) {
    var kosten = 0.0;
    for (final a in abschnitte(von, bis)) {
      if (a.stand.grundpreisJahr == 0) continue;
      var start = a.von;
      var anteil = 0.0;
      while (start.isBefore(a.bis)) {
        final jahresende = DateTime.utc(start.year + 1);
        final ende = a.bis.isBefore(jahresende) ? a.bis : jahresende;
        anteil += tageZwischen(start, ende) / _tageImJahr(start.year);
        start = ende;
      }
      kosten += a.stand.grundpreisJahr * anteil;
    }
    return kosten;
  }

  /// Summe der Abschläge von [von] bis vor [bis]: Je Monat zählt der am
  /// Monatstag von [von] gültige Preisstand. Sind es weniger als zwölf
  /// Abschläge im Jahr, verteilen sie sich gleichmäßig auf die Monate.
  double abschlaege(DateTime von, DateTime bis) {
    // Gleiche Abschläge werden gezählt und einmal multipliziert – zwölf
    // gleiche ergeben so genau das Zwölffache.
    final anzahl = <Preisstand, int>{};
    for (var i = 0; edate(von, i).isBefore(bis); i++) {
      final stand = am(edate(von, i));
      if (stand != null) anzahl[stand] = (anzahl[stand] ?? 0) + 1;
    }
    var summe = 0.0;
    anzahl.forEach((stand, n) => summe += stand.abschlaegeFuer(n));
    return summe;
  }

  /// Ob von [von] bis vor [bis] nur Preisstände ohne Abschlag gelten; ohne
  /// Preisstand `false`.
  bool ohneAbschlag(DateTime von, DateTime bis) {
    final geltende = abschnitte(von, bis);
    return geltende.isNotEmpty && geltende.every((a) => a.stand.ohneAbschlag);
  }

  /// Derselbe Verlauf, aber mit eigenen Preisen je Einheit: Bei einem Vorrat
  /// ergibt sich der Preis aus den Lieferungen, die festen Kosten (etwa eine
  /// Tankmiete) bleiben die der Preisstände.
  Preisverlauf mitEinheitspreisen(List<({DateTime ab, double preis})> einheitspreise) {
    if (einheitspreise.isEmpty) return this;
    final preise = [...einheitspreise]..sort((a, b) => a.ab.compareTo(b.ab));
    double preisAm(DateTime tag) {
      var treffer = preise.first.preis;
      for (final p in preise) {
        if (p.ab.isAfter(tag)) break;
        treffer = p.preis;
      }
      return treffer;
    }

    final tage = <DateTime>{for (final p in preise) p.ab, for (final s in staende) s.gueltigAb};
    return Preisverlauf([
      for (final tag in tage)
        () {
          final fest = am(tag);
          return Preisstand(
            gueltigAb: tag,
            abschlagMonat: fest?.abschlagMonat ?? 0,
            abschlaegeJahr: fest?.abschlaegeJahr,
            mitgeteiltAm: fest?.mitgeteiltAm,
            anbieter: fest?.anbieter ?? '',
            tarif: fest?.tarif ?? '',
            bestandteile: [
              Preisbestandteil(
                bezeichnung: 'Vorrat',
                art: Preisart.jeEinheit,
                betrag: preisAm(tag),
              ),
              if (fest != null)
                for (final b in fest.bestandteile)
                  if (b.art != Preisart.jeEinheit) b,
            ],
          );
        }(),
    ]);
  }
}

/// Ein Bonus oder eine Gutschrift: mindert die Kosten des Abrechnungsjahres,
/// in das [datum] fällt.
typedef Gutschrift = ({DateTime datum, double betrag});

/// Summe der Gutschriften von [von] bis vor [bis].
double gutschriftenImZeitraum(Iterable<Gutschrift> gutschriften, DateTime von, DateTime bis) =>
    gutschriften
        .where((g) => !g.datum.isBefore(von) && g.datum.isBefore(bis))
        .fold(0, (s, g) => s + g.betrag);

/// Was eine Preisänderung im Jahr ausmacht.
class Preisaenderung {
  const Preisaenderung({
    required this.arbeitspreis,
    required this.grundpreisJahr,
    required this.mehrkostenJahr,
  });

  /// Änderung des Arbeitspreises als Anteil (0.078 = +7,8 %); `null`, wenn
  /// der alte Preis null war.
  final double? arbeitspreis;
  final double? grundpreisJahr;

  /// Mehr- oder Minderkosten im Jahr beim hochgerechneten Verbrauch; `null`
  /// ohne Hochrechnung.
  final double? mehrkostenJahr;

  /// Ob Arbeits- oder Grundpreis steigen.
  bool get erhoehung => (arbeitspreis ?? 0) > 0 || (grundpreisJahr ?? 0) > 0;
}

/// Vergleicht [neu] mit dem Preisstand [alt] davor.
Preisaenderung vergleichePreise(Preisstand alt, Preisstand neu, {double? jahresverbrauch}) {
  double? anteil(double vorher, double nachher) =>
      vorher == 0 ? null : (nachher - vorher) / vorher;
  return Preisaenderung(
    arbeitspreis: anteil(alt.arbeitspreis, neu.arbeitspreis),
    grundpreisJahr: anteil(alt.grundpreisJahr, neu.grundpreisJahr),
    mehrkostenJahr: jahresverbrauch == null
        ? null
        : (neu.arbeitspreis - alt.arbeitspreis) * jahresverbrauch +
            neu.grundpreisJahr -
            alt.grundpreisJahr,
  );
}

/// Ein Hinweis aus dem Preisverlauf, der bei den Terminen erscheint.
enum Preisterminart {
  /// Am Tag eines Preiswechsels fehlt die Ablesung.
  ablesungZumPreiswechsel,

  /// Vor einer Preiserhöhung desselben Anbieters lässt sich kündigen.
  sonderkuendigung,

  /// Die Preisgarantie läuft aus.
  preisgarantie,
}

typedef Preistermin = ({Preisterminart art, DateTime datum});

/// Die Termine, die sich aus dem Preisverlauf ergeben. [ablesetage] sind die
/// Tage, für die es schon eine Ablesung gibt.
List<Preistermin> berechnePreistermine(
  Preisverlauf preise, {
  required DateTime stichtag,
  required Set<DateTime> ablesetage,
}) {
  final termine = <Preistermin>[];
  for (final (i, neu) in preise.staende.indexed) {
    if (i == 0) continue;
    final alt = preise.staende[i - 1];
    if (neu.arbeitspreis != alt.arbeitspreis && !ablesetage.contains(neu.gueltigAb)) {
      termine.add((art: Preisterminart.ablesungZumPreiswechsel, datum: neu.gueltigAb));
    }
    // Wer den Anbieter wechselt, hat nicht wegen einer Erhöhung zu kündigen.
    if (neu.gueltigAb.isAfter(stichtag) &&
        neu.anbieter == alt.anbieter &&
        vergleichePreise(alt, neu).erhoehung) {
      termine.add((art: Preisterminart.sonderkuendigung, datum: plusTage(neu.gueltigAb, -1)));
    }
  }
  final garantie = preise.staende.lastOrNull?.preisgarantieBis;
  if (garantie != null) termine.add((art: Preisterminart.preisgarantie, datum: garantie));
  return termine;
}
