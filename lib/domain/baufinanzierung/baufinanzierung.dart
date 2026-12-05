import 'dart:math' as math;

import '../../core/excel/datum.dart';
import '../../core/excel/finanzmathe.dart';
import '../../core/excel/runden.dart';

/// Zinssätze, für die das Blatt Baufinanzierung die Anschlussrate zeigt.
const anschlussZinssaetze = [0.03, 0.035, 0.04, 0.045, 0.05, 0.06, 0.07];

/// So viele Darlehensjahre zeigt der Tilgungsverlauf höchstens.
const maxVerlaufsjahre = 40;

/// Ab so vielen Monaten vor dem Ende der Zinsbindung lohnt der Vergleich von
/// Anschlussangeboten (Forward-Darlehen).
const anschlussVergleichAbMonate = 60;

/// So viele Monate vor dem Ende der Zinsbindung erinnert ein Termin an das
/// Forward-Darlehen.
const forwardVorlaufMonate = 36;

/// Reste unter einem halben Cent gelten als getilgt.
const _getilgtUnter = 0.005;

/// Die Eingaben zum Annuitätendarlehen und zur Anschlussfinanzierung
/// (Abschnitte 1 und 2 des Blatts Baufinanzierung).
class Baudarlehen {
  const Baudarlehen({
    this.aktiv = false,
    required this.darlehen,
    required this.sollzins,
    required this.tilgung,
    required this.ersteRate,
    required this.bindungJahre,
    this.sondertilgung = 0,
    this.restlaufzeitJahre = 15,
    this.stressZins = 0.05,
    this.anschlussZins = 0.04,
  });

  /// Ob die Baufinanzierung in Termine, Dashboard und Szenarien einfließt.
  final bool aktiv;
  final double darlehen;

  /// Sollzins pro Jahr als Anteil (0,034 = 3,4 %).
  final double sollzins;

  /// Anfängliche Tilgung pro Jahr als Anteil.
  final double tilgung;
  final DateTime ersteRate;
  final int bindungJahre;

  /// Sondertilgung jeweils am Ende eines Darlehensjahres, nur in der Zinsbindung.
  final double sondertilgung;

  /// Gewünschte Restlaufzeit nach dem Ende der Zinsbindung.
  final int restlaufzeitJahre;

  /// Zins, mit dem der Szenariorechner die Anschlussrate ansetzt.
  final double stressZins;

  /// Zins, mit dem der Tilgungsverlauf nach der Zinsbindung weiterrechnet.
  final double anschlussZins;
}

/// Wo die Zinsbindung zum Stichtag steht.
enum Bindungsstatus {
  /// Die Zinsbindung ist vorbei – die Konditionen gehören geprüft.
  abgelaufen,

  /// Höchstens fünf Jahre bis zum Ende: Anschlussangebote vergleichen.
  anschlussVergleichen,

  /// Noch mehr als fünf Jahre Zinsbindung.
  laeuft,
}

/// Anschlussfinanzierung der Restschuld zu einem Zinssatz.
class Anschlussvariante {
  const Anschlussvariante({
    required this.zins,
    required this.rate,
    required this.differenz,
    required this.rateGleicheTilgung,
    required this.laufzeitJahre,
    required this.zinskosten,
    required this.heutigerZins,
    required this.anschlussZins,
    required this.stressZins,
  });

  final double zins;

  /// Rate, mit der die Restschuld in der gewünschten Restlaufzeit getilgt ist.
  final double rate;

  /// Mehr (positiv) oder weniger als die heutige Rate.
  final double differenz;

  /// Rate, wenn die anfängliche Tilgung gleich bleibt.
  final double rateGleicheTilgung;

  /// Laufzeit in Jahren, wenn die heutige Rate weitergezahlt wird; `null`,
  /// wenn sie nicht einmal die Zinsen deckt.
  final double? laufzeitJahre;

  /// Zinsen über die gewünschte Restlaufzeit.
  final double zinskosten;

  /// Die erste Zeile: der Zins, zu dem das Darlehen heute läuft.
  final bool heutigerZins;

  /// Der für den Tilgungsverlauf gewählte Anschlusszins.
  final bool anschlussZins;

  /// Der Stress-Zins des Szenariorechners.
  final bool stressZins;
}

/// Ein Darlehensjahr im Tilgungsverlauf.
class Verlaufsjahr {
  const Verlaufsjahr({
    required this.nr,
    required this.jahr,
    required this.zins,
    required this.rate,
    required this.raten,
    required this.zinsen,
    required this.tilgung,
    required this.restschuld,
    required this.inZinsbindung,
  });

  /// Darlehensjahr, beginnend mit 1.
  final int nr;

  /// Kalenderjahr, in dem das Darlehensjahr beginnt.
  final int jahr;
  final double zins;
  final double rate;

  /// Monatsraten in diesem Jahr: zwölf, im letzten Jahr so viele wie nötig.
  final int raten;
  final double zinsen;

  /// Tilgung einschließlich Sondertilgung.
  final double tilgung;

  /// Restschuld am Ende des Darlehensjahres.
  final double restschuld;
  final bool inZinsbindung;
}

/// Alles, was das Blatt Baufinanzierung aus den Eingaben berechnet.
class Baufinanzierung {
  const Baufinanzierung({
    required this.darlehen,
    required this.rate,
    required this.endeZinsbindung,
    required this.gezahlteRaten,
    required this.restschuldHeute,
    required this.monateBisEnde,
    required this.restschuldEnde,
    required this.zinsenBindung,
    required this.status,
    required this.stressRate,
    required this.anschlussrate,
    required this.anschluss,
    required this.verlauf,
  });

  final Baudarlehen darlehen;

  /// Monatsrate während der Zinsbindung.
  final double rate;
  final DateTime endeZinsbindung;

  /// Bis zum Stichtag fällige Raten, höchstens die der Zinsbindung.
  final int gezahlteRaten;
  final double restschuldHeute;

  /// Volle Monate bis zum Ende der Zinsbindung; 0, wenn sie vorbei ist.
  final int monateBisEnde;
  final double restschuldEnde;
  final double zinsenBindung;
  final Bindungsstatus status;

  /// Anschlussrate beim Stress-Zins (`BF_StressRate`).
  final double stressRate;

  /// Anschlussrate beim gewählten Anschlusszins.
  final double anschlussrate;
  final List<Anschlussvariante> anschluss;
  final List<Verlaufsjahr> verlauf;

  int get ratenZinsbindung => darlehen.bindungJahre * 12;

  /// Anteil des Darlehens, der am Ende der Zinsbindung getilgt ist.
  double get getilgt => darlehen.darlehen == 0 ? 0 : 1 - restschuldEnde / darlehen.darlehen;

  /// Restliche Zinsbindung in Jahren, auf eine Stelle gerundet.
  double get jahreBisEnde => round(monateBisEnde / 12, 1);

  /// Mehr (positiv) oder weniger als heute, wenn der Stress-Zins eintritt.
  double get stressMehrbelastung => stressRate - rate;

  /// Ab wann sich der Vergleich von Forward-Darlehen lohnt.
  DateTime get forwardVergleichAb => edate(endeZinsbindung, -forwardVorlaufMonate);

  /// Monat der letzten Rate laut Tilgungsverlauf; `null`, wenn das Darlehen
  /// in [maxVerlaufsjahre] Jahren nicht getilgt ist.
  DateTime? get letzteRate {
    final letztes = verlauf.lastOrNull;
    if (letztes == null || letztes.restschuld > 0 || letztes.raten == 0) return null;
    return edate(darlehen.ersteRate, (letztes.nr - 1) * 12 + letztes.raten - 1);
  }

  /// Zinsen über die gesamte Laufzeit laut Tilgungsverlauf.
  double get zinsenGesamt => verlauf.fold(0, (summe, j) => summe + j.zinsen);
}

/// Restschuld nach [raten] Monatsraten; jede Sondertilgung am Ende eines
/// vollen Darlehensjahres spart seitdem Zinsen.
double _restschuldNach(Baudarlehen d, double rate, int raten) {
  final zm = d.sollzins / 12;
  final jahre = raten ~/ 12;
  final ohneSonder = -fv(zm, raten, -rate, d.darlehen);
  final double aufgezinst;
  if (jahre == 0) {
    aufgezinst = 0;
  } else if (zm == 0) {
    aufgezinst = jahre.toDouble();
  } else {
    aufgezinst = (math.pow(1 + zm, raten) - math.pow(1 + zm, raten - 12 * jahre)) /
        (math.pow(1 + zm, 12) - 1);
  }
  return math.max(0, ohneSonder - d.sondertilgung * aufgezinst);
}

/// Laufzeit in Jahren, bis [rate] die [schuld] getilgt hat; `null` für „nie“.
double? _laufzeitJahre(double zins, double rate, double schuld) {
  if (schuld <= 0) return 0;
  if (rate <= 0) return null;
  try {
    return nper(zins / 12, -rate, schuld) / 12;
  } on ArgumentError {
    return null;
  }
}

bool _gleich(double a, double b) => (a - b).abs() < 1e-9;

List<Anschlussvariante> _anschluss(Baudarlehen d, double rate, double restschuld, int monate) {
  // Erst der heutige Zins, dann die üblichen Sätze; eigene Sätze kommen dazu.
  final weitere = <double>[...anschlussZinssaetze];
  for (final eigener in [d.anschlussZins, d.stressZins]) {
    if (!weitere.any((z) => _gleich(z, eigener))) weitere.add(eigener);
  }
  weitere
    ..removeWhere((z) => _gleich(z, d.sollzins))
    ..sort();
  return [
    for (final (i, zins) in [d.sollzins, ...weitere].indexed)
      () {
        final neu = pmt(zins / 12, monate, -restschuld);
        return Anschlussvariante(
          zins: zins,
          rate: neu,
          differenz: neu - rate,
          rateGleicheTilgung: round(restschuld * (zins + d.tilgung) / 12, 2),
          laufzeitJahre: _laufzeitJahre(zins, rate, restschuld),
          zinskosten: neu * monate - restschuld,
          heutigerZins: i == 0,
          anschlussZins: _gleich(zins, d.anschlussZins),
          stressZins: _gleich(zins, d.stressZins),
        );
      }(),
  ];
}

List<Verlaufsjahr> _verlauf(Baudarlehen d, double rate, double anschlussrate) {
  final jahre = <Verlaufsjahr>[];
  var rest = d.darlehen;
  for (var nr = 1; nr <= maxVerlaufsjahre && (nr == 1 || rest > 0); nr++) {
    final inBindung = nr <= d.bindungJahre;
    final zins = inBindung ? d.sollzins : d.anschlussZins;
    final monatsrate = inBindung ? rate : anschlussrate;
    final sonder = inBindung ? d.sondertilgung : 0.0;
    final zm = zins / 12;
    final qq = math.pow(1 + zm, 12).toDouble();
    final rentenfaktor = zm == 0 ? 12.0 : (qq - 1) / zm;
    var ende = math.max(0.0, rest * qq - monatsrate * rentenfaktor - sonder);
    if (ende < _getilgtUnter) ende = 0;
    var monate = 12;
    var zinsen = math.max(0.0, monatsrate * 12 + sonder - (rest - ende));
    if (ende == 0) {
      // Im letzten Jahr fallen nur noch so viele Raten an, wie die Schuld
      // braucht, und die Schlussrate ist so hoch wie der Rest. Was nach zwölf
      // Raten bleibt, begleicht die Sondertilgung.
      var offen = rest;
      monate = 0;
      zinsen = 0;
      while (monate < 12 && offen >= _getilgtUnter) {
        final zins = offen * zm;
        zinsen += zins;
        offen = math.max(0, offen + zins - monatsrate);
        monate++;
      }
    }
    jahre.add(Verlaufsjahr(
      nr: nr,
      jahr: d.ersteRate.year + nr - 1,
      zins: zins,
      rate: monatsrate,
      raten: monate,
      zinsen: zinsen,
      tilgung: rest - ende,
      restschuld: ende,
      inZinsbindung: inBindung,
    ));
    rest = ende;
  }
  return jahre;
}

/// Rechnet die Baufinanzierung zum [stichtag] wie das Blatt Baufinanzierung.
Baufinanzierung berechneBaufinanzierung({
  required Baudarlehen darlehen,
  required DateTime stichtag,
}) {
  final d = darlehen;
  final ratenBindung = d.bindungJahre * 12;
  final rate = round(d.darlehen * (d.sollzins + d.tilgung) / 12, 2);
  final ende = plusTage(edate(d.ersteRate, ratenBindung), -1);
  final gezahlt = stichtag.isBefore(d.ersteRate)
      ? 0
      : math.min(ratenBindung, datedifMonate(d.ersteRate, stichtag) + 1);
  final abgelaufen = !ende.isAfter(stichtag);
  final monateBisEnde = abgelaufen ? 0 : datedifMonate(stichtag, ende);
  final restEnde = _restschuldNach(d, rate, ratenBindung);
  final anschlussMonate = math.max(1, d.restlaufzeitJahre) * 12;
  final anschlussrate = pmt(d.anschlussZins / 12, anschlussMonate, -restEnde);
  final verlauf = _verlauf(d, rate, anschlussrate);

  return Baufinanzierung(
    darlehen: d,
    rate: rate,
    endeZinsbindung: ende,
    gezahlteRaten: gezahlt,
    restschuldHeute: _restschuldNach(d, rate, gezahlt),
    monateBisEnde: monateBisEnde,
    restschuldEnde: restEnde,
    // Wie Rate × Monate + Sondertilgungen − Tilgung, aber auch dann richtig,
    // wenn das Darlehen schon vor dem Ende der Zinsbindung getilgt ist.
    zinsenBindung:
        verlauf.where((j) => j.inZinsbindung).fold(0, (summe, j) => summe + j.zinsen),
    status: abgelaufen
        ? Bindungsstatus.abgelaufen
        : monateBisEnde <= anschlussVergleichAbMonate
            ? Bindungsstatus.anschlussVergleichen
            : Bindungsstatus.laeuft,
    stressRate: pmt(d.stressZins / 12, anschlussMonate, -restEnde),
    anschlussrate: anschlussrate,
    anschluss: _anschluss(d, rate, restEnde, anschlussMonate),
    verlauf: verlauf,
  );
}
