import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/feiertage.dart' show naechsterWerktag;
import '../../core/format.dart' show datumText, euro;
import '../konten/kontostand.dart' show istGueltigerBetrag;
import '../termine/zahltermine.dart';
import 'abgabe.dart' show ueberschritten;
import 'aufteilung.dart' show haelften;
import 'erklaerung.dart' show Steuerform, summeAufCent;
import 'steuerbelege.dart' show Belegperson;

/// Wie weit eine Rate am Stichtag ist.
enum Ratenstand { offen, ueberfaellig, bezahlt }

/// Ein Betrag je Steuerart.
typedef Steuerbetraege = ({double einkommensteuer, double soli, double kirchensteuer});

const Steuerbetraege keineSteuerbetraege = (einkommensteuer: 0, soli: 0, kirchensteuer: 0);

/// Die Summe der drei Steuerarten auf den Cent.
double summeVon(Steuerbetraege b) => summeAufCent([b.einkommensteuer, b.soli, b.kirchensteuer]);

/// Ob sich alle drei Beträge in Cent ausdrücken lassen.
bool gueltigeBetraege(Steuerbetraege b) =>
    istGueltigerBetrag(b.einkommensteuer) &&
    istGueltigerBetrag(b.soli) &&
    istGueltigerBetrag(b.kirchensteuer);

Steuerbetraege _addiert(Iterable<Steuerbetraege> betraege) => (
      einkommensteuer: summeAufCent([for (final b in betraege) b.einkommensteuer]),
      soli: summeAufCent([for (final b in betraege) b.soli]),
      kirchensteuer: summeAufCent([for (final b in betraege) b.kirchensteuer]),
    );

/// Eine Rate der Vorauszahlungen ans Finanzamt (§ 37 EStG).
class Vorauszahlung {
  const Vorauszahlung({
    required this.id,
    required this.steuerjahr,
    required this.person,
    required this.faelligAm,
    required this.betraege,
    this.bezahltAm,
    this.ausgabeId,
    this.notiz = '',
  });

  final int id;

  /// Das Jahr, für das gezahlt wird.
  final int steuerjahr;
  final Belegperson person;

  /// Der Tag aus dem Bescheid, nie der verschobene Werktag.
  final DateTime faelligAm;
  final Steuerbetraege betraege;

  /// `null`, solange die Rate nicht als bezahlt eingetragen ist.
  final DateTime? bezahltAm;

  /// Die zugeordnete wiederkehrende Ausgabe. Es kann sie inzwischen nicht mehr
  /// geben; die Rate zählt dann wie jede andere.
  final int? ausgabeId;
  final String notiz;

  double get summe => summeVon(betraege);

  /// Noch nicht als bezahlt eingetragen, und es ist etwas zu zahlen. Ein
  /// beschädigter Betrag gilt als einer; er lässt sich nur nicht summieren.
  bool get offenMitBetrag => bezahltAm == null && (!gueltigeBetraege(betraege) || summe > 0);

  /// Der Tag, an dem zu zahlen ist: am Wochenende oder an einem bundesweiten
  /// Feiertag der nächste Werktag. Ihn zeigen Karte und Termin.
  DateTime get zahltag => naechsterWerktag(faelligAm);

  /// Ob die Rate erst nach dem Ende ihres Steuerjahres fällig ist.
  bool get nachSteuerjahr => faelligAm.year > steuerjahr;

  /// Am [zahltag] selbst ist eine offene Rate noch nicht überfällig.
  Ratenstand standAm(DateTime stichtag) => bezahltAm != null
      ? Ratenstand.bezahlt
      : ueberschritten(zahltag, stichtag)
          ? Ratenstand.ueberfaellig
          : Ratenstand.offen;
}

/// Eine Rate mit dem Namen für Termin und Verlauf.
class Vorauszahlungslage {
  const Vorauszahlungslage({required this.rate, this.name});

  final Vorauszahlung rate;

  /// Der Anzeigename der Person; `null`, wenn er nicht genannt wird.
  final String? name;

  /// „Steuervorauszahlung 2027 (275,00 €)“, mit Namen
  /// „Steuervorauszahlung 2027 – Petra (275,00 €)“.
  String get bezeichnung {
    final wer = name == null ? '' : ' – $name';
    return 'Steuervorauszahlung ${rate.steuerjahr}$wer (${euro(rate.summe)})';
  }

  /// Ob die Rate einen Termin bekommt: Sie ist offen, und es ist etwas zu zahlen.
  bool get hatTermin => rate.bezahltAm == null && rate.summe > 0;
}

/// Die Reihenfolge jeder Liste von Raten: nach Zahltag, am selben Tag nach
/// Nummer.
List<Vorauszahlung> ratenSortiert(Iterable<Vorauszahlung> raten) =>
    [...raten]..sort((a, b) {
        final nachTag = a.zahltag.compareTo(b.zahltag);
        return nachTag != 0 ? nachTag : a.id.compareTo(b.id);
      });

/// Die vier üblichen Termine: der 10. März, Juni, September und Dezember, ohne
/// Verschiebung auf einen Werktag.
List<DateTime> regeltermine(int jahr) => [for (final m in const [3, 6, 9, 12]) datum(jahr, m, 10)];

/// Wem eine neue Rate gehören darf; [form] ist die Form ihres Steuerjahres.
///
/// [mitPerson2] zählt nur bei „allein“ und ist dort wahr, solange die Form bloß
/// angenommen ist.
List<Belegperson> ratenpersonen(Steuerform form, {required bool mitPerson2}) => switch (form) {
      Steuerform.zusammen ||
      Steuerform.einzeln =>
        const [Belegperson.gemeinsam, Belegperson.person1, Belegperson.person2],
      Steuerform.unverheiratet => const [Belegperson.person1, Belegperson.person2],
      Steuerform.allein => [Belegperson.person1, if (mitPerson2) Belegperson.person2],
    };

/// Ob eine Rate von [person] zum Haushalt passt; [form] ist die Form ihres
/// eigenen Steuerjahres. Was nicht passt, zählt nirgends.
///
/// Eine gemeinsame Rate passt auch bei nur einer Person und zählt dort ganz.
bool passtZumHaushalt(Belegperson person, Steuerform form) => switch (form) {
      Steuerform.zusammen || Steuerform.einzeln => true,
      Steuerform.unverheiratet => person != Belegperson.gemeinsam,
      Steuerform.allein => person != Belegperson.person2,
    };

/// Ob [rate] zur Erklärung von [erklaerung] gehört: bei „Gemeinsam“ jede, sonst
/// die eigene und die gemeinsame.
bool gehoertZu(Vorauszahlung rate, Belegperson erklaerung) =>
    erklaerung == Belegperson.gemeinsam ||
    rate.person == erklaerung ||
    rate.person == Belegperson.gemeinsam;

/// Was einer Person oder Erklärung an Raten zugerechnet wird.
class Ratenanteil {
  const Ratenanteil({this.gezahlt = keineSteuerbetraege, this.geplant = keineSteuerbetraege});

  /// Aus Raten, die als bezahlt eingetragen sind.
  final Steuerbetraege gezahlt;

  /// Aus offenen Raten, solange ihr Steuerjahr läuft.
  final Steuerbetraege geplant;

  double get summe => summeAufCent([summeVon(gezahlt), summeVon(geplant)]);
  double get davonGeplant => summeVon(geplant);
  bool get leer => summe == 0;

  Ratenanteil operator +(Ratenanteil andere) => Ratenanteil(
        gezahlt: _addiert([gezahlt, andere.gezahlt]),
        geplant: _addiert([geplant, andere.geplant]),
      );
}

/// Kirchensteuer aus Raten, die als Sonderausgabe zählt.
typedef Kirchensteueranteil = ({double gezahlt, double geplant});

const Kirchensteueranteil keinKirchensteueranteil = (gezahlt: 0, geplant: 0);

/// Was die Raten für die Schätzung eines Steuerjahres bedeuten, siehe
/// [ratenlage]. Alle Listen stehen nach Zahltag, dann nach Nummer.
class Ratenlage {
  const Ratenlage({
    this.gemeinsam = const Ratenanteil(),
    this.person1 = const Ratenanteil(),
    this.person2 = const Ratenanteil(),
    this.sonderausgabe1 = keinKirchensteueranteil,
    this.sonderausgabe2 = keinKirchensteueranteil,
    this.passend = const [],
    this.offenNachJahresende = const [],
    this.unpassend = const [],
  });

  /// Ein Jahr ohne Raten.
  static const keine = Ratenlage();

  /// Die angerechneten Raten nach der Person, der sie gehören; gemeinsame sind
  /// noch nicht aufgeteilt.
  final Ratenanteil gemeinsam;
  final Ratenanteil person1;
  final Ratenanteil person2;

  /// Die im Steuerjahr gezahlte oder noch erwartete Kirchensteuer je Person,
  /// gleich für welches Jahr die Rate ist. Glatte Centbeträge, außer bei der
  /// gemeinsamen Erklärung: Dort ist die Hälfte der gemeinsamen ungerundet.
  final Kirchensteueranteil sonderausgabe1;
  final Kirchensteueranteil sonderausgabe2;

  /// Die Raten dieses Steuerjahres, die zum Haushalt passen.
  final List<Vorauszahlung> passend;

  /// Aus [passend] die offenen mit einem Betrag, deren Steuerjahr vorbei ist:
  /// Sie zählen nicht mehr mit.
  final List<Vorauszahlung> offenNachJahresende;

  /// Die Raten dieses Steuerjahres, die nicht zum Haushalt passen.
  final List<Vorauszahlung> unpassend;

  Ratenanteil von(Belegperson person) => switch (person) {
        Belegperson.gemeinsam => gemeinsam,
        Belegperson.person1 => person1,
        Belegperson.person2 => person2,
      };

  /// Ob eigene angerechnete Raten von [person] ihre Erklärung tragen;
  /// gemeinsame tragen nie.
  bool traegt(Belegperson person) => person != Belegperson.gemeinsam && von(person).summe > 0;

  /// Wie viele eigene Raten von [person] nach dem Ende des Steuerjahres noch
  /// offen sind.
  int offeneEigene(Belegperson person) => person == Belegperson.gemeinsam
      ? 0
      : offenNachJahresende.where((r) => r.person == person).length;
}

/// Was die [raten] für die Schätzung von [jahr] bedeuten. Nötig sind die Raten
/// aller Jahre, weil ihre Kirchensteuer nach dem Tag der Zahlung zählt.
///
/// Angerechnet wird, was für [jahr] gezahlt ist, gleich wann. Offene Raten
/// zählen als geplant, bis das Steuerjahr vorbei ist. Als Sonderausgabe zählt
/// die Kirchensteuer im Kalenderjahr der Zahlung; die einer offenen Rate zählt
/// nur im laufenden Kalenderjahr und nur mit Zahltag darin – eine Annahme der App.
///
/// [formVon] nennt die Form eines beliebigen Steuerjahres und wird je Jahr
/// höchstens einmal gefragt: Ob eine Rate passt, sagt die Form ihres eigenen
/// Jahres; verteilt wird die Kirchensteuer nach der Form von [jahr]. Rechnet
/// dort nur Person 1, geht eine Rate von Person 2 aus einem anderen Steuerjahr
/// nirgends ein.
///
/// Wirft [UnsupportedError], wenn der Betrag einer Rate, die hier angerechnet,
/// geplant oder als Kirchensteuer gezählt wird, ungültig ist. Was nicht
/// mitrechnet, steht auch beschädigt in seiner Liste: Die Schätzung hängt nicht
/// daran.
Ratenlage ratenlage(
  Iterable<Vorauszahlung> raten, {
  required int jahr,
  required Steuerform Function(int steuerjahr) formVon,
  required DateTime stichtag,
}) {
  final formen = <int, Steuerform>{};
  Steuerform form(int j) => formen.putIfAbsent(j, () => formVon(j));
  bool passt(Vorauszahlung r) => passtZumHaushalt(r.person, form(r.steuerjahr));

  final vorbei = stichtag.year > jahr;
  final sortiert = ratenSortiert(raten);
  final passend = <Vorauszahlung>[];
  final unpassend = <Vorauszahlung>[];
  for (final r in sortiert) {
    if (r.steuerjahr != jahr) continue;
    if (!passt(r)) {
      unpassend.add(r);
      continue;
    }
    final zaehlt = r.bezahltAm != null || !vorbei;
    if (zaehlt && !gueltigeBetraege(r.betraege)) throw ungueltigeRate(r);
    passend.add(r);
  }

  Ratenanteil anteil(Belegperson person) {
    final eigene = passend.where((r) => r.person == person);
    return Ratenanteil(
      gezahlt: _addiert([
        for (final r in eigene)
          if (r.bezahltAm != null) r.betraege,
      ]),
      geplant: _addiert([
        for (final r in eigene)
          if (r.bezahltAm == null && !vorbei) r.betraege,
      ]),
    );
  }

  final sonderausgaben = <Vorauszahlung>[];
  for (final r in sortiert) {
    if (r.betraege.kirchensteuer == 0) continue;
    final bezahltAm = r.bezahltAm;
    final zaehlt = bezahltAm != null
        ? bezahltAm.year == jahr
        : stichtag.year == jahr && r.zahltag.year == jahr;
    if (!zaehlt || !passt(r)) continue;
    if (form(jahr) == Steuerform.allein && r.person == Belegperson.person2) continue;
    if (!istGueltigerBetrag(r.betraege.kirchensteuer)) throw ungueltigeRate(r);
    sonderausgaben.add(r);
  }
  final (sonderausgabe1, sonderausgabe2) = sonderausgaben.isEmpty
      ? (keinKirchensteueranteil, keinKirchensteueranteil)
      : _kirchensteuerJePerson(sonderausgaben, form(jahr));

  return Ratenlage(
    gemeinsam: anteil(Belegperson.gemeinsam),
    person1: anteil(Belegperson.person1),
    person2: anteil(Belegperson.person2),
    sonderausgabe1: sonderausgabe1,
    sonderausgabe2: sonderausgabe2,
    passend: passend,
    offenNachJahresende: [
      if (vorbei)
        for (final r in passend)
          if (r.offenMitBetrag) r,
    ],
    unpassend: unpassend,
  );
}

/// Der Fehler zu einer Rate, deren Betrag sich nicht in Cent ausdrücken lässt.
UnsupportedError ungueltigeRate(Vorauszahlung r) => UnsupportedError(
    'Die Vorauszahlung vom ${datumText(r.faelligAm)} hat keinen gültigen Betrag');

/// Die Kirchensteuer der [raten] je Person: die eigene ganz, die gemeinsame wie
/// ein gemeinsamer Beleg bei dieser [form] – ungerundet je zur Hälfte bei der
/// gemeinsamen Erklärung, in Cent geteilt bei zwei Erklärungen, sonst ganz bei
/// Person 1.
(Kirchensteueranteil, Kirchensteueranteil) _kirchensteuerJePerson(
  List<Vorauszahlung> raten,
  Steuerform form,
) {
  Kirchensteueranteil von(Belegperson person) {
    double summe({required bool bezahlt}) => summeAufCent([
          for (final r in raten)
            if (r.person == person && (r.bezahltAm != null) == bezahlt) r.betraege.kirchensteuer,
        ]);
    return (gezahlt: summe(bezahlt: true), geplant: summe(bezahlt: false));
  }

  double addiert(double a, double b) =>
      form == Steuerform.zusammen ? a + b : summeAufCent([a, b]);
  Kirchensteueranteil plus(Kirchensteueranteil a, Kirchensteueranteil b) =>
      (gezahlt: addiert(a.gezahlt, b.gezahlt), geplant: addiert(a.geplant, b.geplant));

  final gemeinsam = von(Belegperson.gemeinsam);
  final (teil1, teil2) = switch (form) {
    Steuerform.zusammen => () {
        final haelfte = (gezahlt: gemeinsam.gezahlt / 2, geplant: gemeinsam.geplant / 2);
        return (haelfte, haelfte);
      }(),
    Steuerform.einzeln ||
    Steuerform.unverheiratet =>
      _mitGeplantem(gemeinsam.gezahlt, gemeinsam.geplant, haelften),
    Steuerform.allein => (gemeinsam, keinKirchensteueranteil),
  };
  return (
    plus(von(Belegperson.person1), teil1),
    plus(von(Belegperson.person2), teil2),
  );
}

/// Teilt den gemeinsamen [betrag] einer Steuerart auf zwei Erklärungen; die
/// Summe beider Anteile ist immer genau der Betrag.
///
/// Zuerst wird gedeckt, was jede Person noch schuldet, der Überschuss geht je
/// zur Hälfte an beide. Reicht der Betrag nicht, bekommt jede ihre Hälfte, höchstens
/// ihre Restschuld, und der Rest geht an die andere. Einen einzelnen Cent
/// bekommt Person 1. [restschuld1] und [restschuld2] sind schon mindestens 0 und
/// auf den Cent gerundet.
(double, double) teileGemeinsam(
  double betrag, {
  required double restschuld1,
  required double restschuld2,
}) {
  final (haelfte1, haelfte2) = haelften(betrag);
  final glatt = round(betrag, 2);
  if (glatt >= round(restschuld1 + restschuld2, 2)) {
    final (ueber1, _) = haelften(glatt - restschuld1 - restschuld2);
    final anteil1 = round(restschuld1 + ueber1, 2);
    return (anteil1, _rest(glatt, anteil1));
  }
  // Höchstens eine Hälfte liegt über ihrer Restschuld, sonst reichte der Betrag.
  if (haelfte1 > restschuld1) return (restschuld1, _rest(glatt, restschuld1));
  if (haelfte2 > restschuld2) return (_rest(glatt, restschuld2), restschuld2);
  return (haelfte1, haelfte2);
}

/// [betrag] ohne [teil] auf den Cent; „+ 0.0“ macht aus -0 eine 0.
double _rest(double betrag, double teil) => round(betrag - teil, 2) + 0.0;

/// Teilt [gezahlt] und [geplant] zusammen mit [teile] und nennt je Anteil, was
/// davon geplant ist: im Verhältnis der Anteile, nie mehr als der Anteil selbst.
(Kirchensteueranteil, Kirchensteueranteil) _mitGeplantem(
  double gezahlt,
  double geplant,
  (double, double) Function(double betrag) teile,
) {
  final betrag = summeAufCent([gezahlt, geplant]);
  final (anteil1, anteil2) = teile(betrag);
  final double geplant1;
  // Bei 0 und bei gegenläufigen Beträgen aus fremden Daten gibt es kein Verhältnis.
  if (betrag <= 0 || geplant > betrag) {
    geplant1 = haelften(geplant).$1;
  } else {
    geplant1 = math.min(
      math.max(round(geplant * anteil1 / betrag, 2), _rest(geplant, anteil2)),
      anteil1,
    );
  }
  final geplant2 = _rest(geplant, geplant1);
  return (
    (gezahlt: _rest(anteil1, geplant1), geplant: geplant1),
    (gezahlt: _rest(anteil2, geplant2), geplant: geplant2),
  );
}

/// Teilt die gemeinsamen Raten auf zwei Erklärungen, jede Steuerart für sich
/// mit [teileGemeinsam] – eine vereinfachte Aufteilung.
(Ratenanteil, Ratenanteil) teileGemeinsameRaten(
  Ratenanteil gemeinsam, {
  required Steuerbetraege restschuld1,
  required Steuerbetraege restschuld2,
}) {
  (Kirchensteueranteil, Kirchensteueranteil) art(double Function(Steuerbetraege) von) =>
      _mitGeplantem(
        von(gemeinsam.gezahlt),
        von(gemeinsam.geplant),
        (betrag) => teileGemeinsam(
          betrag,
          restschuld1: von(restschuld1),
          restschuld2: von(restschuld2),
        ),
      );

  final (est1, est2) = art((b) => b.einkommensteuer);
  final (soli1, soli2) = art((b) => b.soli);
  final (kirche1, kirche2) = art((b) => b.kirchensteuer);
  Ratenanteil anteil(
    Kirchensteueranteil est,
    Kirchensteueranteil soli,
    Kirchensteueranteil kirche,
  ) =>
      Ratenanteil(
        gezahlt: (
          einkommensteuer: est.gezahlt,
          soli: soli.gezahlt,
          kirchensteuer: kirche.gezahlt,
        ),
        geplant: (
          einkommensteuer: est.geplant,
          soli: soli.geplant,
          kirchensteuer: kirche.geplant,
        ),
      );
  return (anteil(est1, soli1, kirche1), anteil(est2, soli2, kirche2));
}

/// Der Zahltag einer Ausgabe, den eine Rate deckt; `kette` ist der Index in der
/// übergebenen Liste.
typedef Zahltagdeckung = ({int kette, Ausgabenzahltag zahltag});

/// Weiter weg darf ein gedeckter Zahltag nie liegen.
const _hoechstensTage = 45;

/// Der Zahltag, den [rate] deckt; `null`, wenn sie keinen deckt.
///
/// Es ist der nächstgelegene aller [ketten], in denen ihre Ausgabe steht, bei
/// gleichem Abstand der frühere, dann der aus der ersten Kette. Liegt er zu weit
/// weg – mehr als 45 Tage oder mehr als der halbe Abstand zweier Zahlungen –,
/// deckt sie nichts und weicht auch nicht aus. Gemessen wird ab dem Tag aus dem
/// Bescheid, damit das Ergebnis nicht am Wochentag hängt.
///
/// Eine Rate, die erst nach ihrem Steuerjahr fällig ist, deckt nichts: Sie ist
/// nachträglich festgesetzt und nicht die übliche Zahlung. Ob sie bezahlt ist,
/// spielt keine Rolle.
Zahltagdeckung? gedeckterZahltag(Vorauszahlung rate, List<Ausgabenkette> ketten) {
  final ausgabe = rate.ausgabeId;
  if (ausgabe == null || rate.nachSteuerjahr) return null;
  Zahltagdeckung? naechster;
  var abstand = 0;
  for (final (i, kette) in ketten.indexed) {
    if (!kette.ausgaben.contains(ausgabe)) continue;
    for (final zahltag in kette.zahltage) {
      final tage = tageZwischen(rate.faelligAm, zahltag.tag).abs();
      if (naechster == null ||
          tage < abstand ||
          tage == abstand &&
              nurDatum(zahltag.tag).isBefore(nurDatum(naechster.zahltag.tag))) {
        naechster = (kette: i, zahltag: zahltag);
        abstand = tage;
      }
    }
  }
  if (naechster == null || abstand > _hoechstensTage) return null;
  // Der halbe Abstand zweier Zahlungen: 365 Tage ÷ 12 × Monate ÷ 2.
  return abstand * 24 <= 365 * ketten[naechster.kette].abstandMonate ? naechster : null;
}

/// Die Zahltage aus [ketten], die [raten] decken. Zwei Raten dürfen denselben
/// decken; ein anderer rückt dafür nicht nach.
Set<({int kette, DateTime tag})> gedeckteZahltage(
  Iterable<Vorauszahlung> raten,
  List<Ausgabenkette> ketten,
) =>
    {
      for (final rate in raten)
        if (gedeckterZahltag(rate, ketten) case final d?)
          (kette: d.kette, tag: nurDatum(d.zahltag.tag)),
    };

/// Die Raten mit demselben Steuerjahr, derselben Person und demselben Tag aus
/// dem Bescheid; [ausser] ist die Nummer der Rate, die gerade geändert wird.
/// Doppelte sind erlaubt, sollen aber auffallen.
List<Vorauszahlung> gleicheRaten(
  Iterable<Vorauszahlung> raten, {
  required int steuerjahr,
  required Belegperson person,
  required DateTime faelligAm,
  int? ausser,
}) =>
    ratenSortiert(raten.where((r) =>
        r.id != ausser &&
        r.steuerjahr == steuerjahr &&
        r.person == person &&
        nurDatum(r.faelligAm) == nurDatum(faelligAm)));

/// Der Fehler am Feld „Fällig am“; `null`, wenn der [tag] geht: vom Beginn des
/// Steuerjahres bis zum Ende des übernächsten Jahres.
String? faelligAmPruefen(DateTime tag, int steuerjahr) {
  final von = datum(steuerjahr, 1, 1);
  final bis = datum(steuerjahr + 2, 12, 31);
  final t = nurDatum(tag);
  return t.isBefore(von) || t.isAfter(bis)
      ? 'Der Tag muss zwischen dem ${datumText(von)} und dem ${datumText(bis)} liegen.'
      : null;
}

/// Der Fehler an den Betragsfeldern; `null`, wenn alles stimmt.
String? betraegePruefen(Steuerbetraege b) {
  if (!gueltigeBetraege(b)) return 'Bitte eine Zahl angeben';
  if ([b.einkommensteuer, b.soli, b.kirchensteuer].any((x) => round(x, 2) < 0)) {
    return 'Der Wert darf nicht negativ sein';
  }
  return summeVon(b) > 0 ? null : 'Trag mindestens einen Betrag ein.';
}

/// Anfang des Satzes, warum die Erklärung von [name] nicht zählt, ohne Punkt.
/// [offeneRaten] sind ihre eigenen Raten, die nach dem Ende des Steuerjahres
/// noch offen sind.
String nichtsEigenes(String name, {required int offeneRaten}) => switch (offeneRaten) {
      0 => 'Für $name ist nichts Eigenes eingetragen',
      1 => 'Für $name zählt noch nichts Eigenes: '
          'Eine eigene Rate ist nicht als bezahlt eingetragen',
      _ => 'Für $name zählt noch nichts Eigenes: '
          '$offeneRaten eigene Raten sind nicht als bezahlt eingetragen',
    };
