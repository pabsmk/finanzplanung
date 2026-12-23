/// Die Prognose des Kontostands und ihre Überleitung zum Haushaltsbuch.
///
/// Die Prognose nimmt für vergangene Monate die Summe der geführten Konten,
/// schreibt sie danach mit dem Plan fort und rechnet überfällige einmalige
/// Posten im laufenden Monat mit. Die Überleitung zeigt, welcher Teil
/// der Entwicklung der Konten sich nicht aus dem Haushaltsbuch erklärt. Beträge
/// über Konten werden in ganzen Cent verglichen. Die Datei hängt weder von
/// drift noch von der Datenbank ab.
library;

import '../../core/excel/datum.dart';
import '../konten/kontensumme.dart';
import '../konten/kontostand.dart';
import 'einmalige_posten.dart' show UeberfaelligerPosten, ueberfaelligeSumme;
import 'jahresplan.dart';

/// Wie viele Monate des Planjahres [planjahr] am [stichtag] schon vorbei sind
/// (Ist-Monate, von Januar an gezählt): alle zwölf in einem vergangenen Jahr,
/// im laufenden Jahr die Monate vor dem Monat des Stichtags, in einem späteren
/// Jahr keiner. Ein Monat gilt erst als vorbei, wenn auch sein letzter Tag
/// vorbei ist.
int anzahlIstMonate(int planjahr, DateTime stichtag) {
  if (planjahr < stichtag.year) return 12;
  if (planjahr == stichtag.year) return stichtag.month - 1;
  return 0;
}

/// Die Prognose des Kontostands am Ende jedes Monats von [plan], Januar bis
/// Dezember; `null`, wenn es dafür noch keine Grundlage gibt.
///
/// [summen] sind die zwölf rechnerischen Summen der Konten an den Monatsenden
/// (`kontensummeAm(…).rechnerisch`), `null`, wo es keine vollständige Summe
/// gibt. Ein vorbeigegangener Monat ([anzahlIstMonate]) mit Summe nimmt die
/// Summe. Jeder andere Monat schreibt den Vormonat mit dem Plan fort: Saldo
/// plus Ausgaben auf eigene Konten, denn auch diese bleiben in der Summe. Vor
/// Januar steht der Anfangssaldo. Hat kein vorbeigegangener Monat eine Summe,
/// wäre die Prognose nur der Plan – dann gibt es keine.
///
/// [ueberfaellig] sind die überfälligen einmaligen Posten, die im Plan zählen.
/// Wer davon in einem Monat fällig war, den schon die Summe der Konten
/// ersetzt, oder vor dem Planjahr, zählt im laufenden Monat (siehe
/// [prognosenachtrag]): Die Summe enthält ihn nicht, weil er noch nicht
/// bezahlt ist.
List<double>? berechneKontostandprognose(
  Jahresplan plan,
  DateTime stichtag,
  List<double?> summen, {
  Iterable<UeberfaelligerPosten> ueberfaellig = const [],
}) {
  final nachtrag = prognosenachtrag(plan, stichtag, summen, ueberfaellig);
  final ist = anzahlIstMonate(plan.jahr, stichtag);
  var mitSumme = false;
  var vorwert = plan.anfangssaldo;
  final werte = <double>[];
  for (var i = 0; i < 12; i++) {
    final summe = summen[i];
    final m = plan.monate[i];
    if (i < ist && summe != null) {
      mitSumme = true;
      vorwert = summe;
    } else {
      vorwert = vorwert + m.saldo + m.aufEigeneKonten;
    }
    // Nur mit Nachtrag wird addiert – ohne bleibt jeder Wert bis aufs letzte
    // Bit derselbe.
    if (nachtrag != null && i == ist) vorwert += nachtrag.summe;
    werte.add(vorwert);
  }
  return mitSumme ? werte : null;
}

/// Was überfällige einmalige Posten im laufenden Monat an der Prognose
/// ändern: [monat] ist dessen Erster, [summe] die Summe der Beträge mit
/// Vorzeichen.
typedef Prognosenachtrag = ({DateTime monat, int anzahl, double summe});

/// Der Nachtrag der überfälligen einmaligen Posten zur Prognose von [plan];
/// `null`, wenn es keinen gibt.
///
/// [ueberfaellig] sind die überfälligen einmaligen Posten, die im Plan zählen.
/// Einen Nachtrag gibt es nur, wenn das Planjahr das Jahr des [stichtag]s ist,
/// schon ein Monat vorbei ist und ein vorbeigegangener Monat eine Summe in
/// [summen] hat. Ist L der letzte davon, zählen die Posten, die vor dem
/// Planjahr oder im Planjahr bis einschließlich L fällig waren: Die Summe der
/// Konten hat ihren Monat ersetzt und enthält sie nicht, weil sie noch nicht
/// bezahlt sind. Wer nach L fällig war, steckt schon in der Fortschreibung
/// mit dem Plan. Der Nachtrag kommt im laufenden Monat dazu und wirkt auf alle
/// folgenden.
Prognosenachtrag? prognosenachtrag(
  Jahresplan plan,
  DateTime stichtag,
  List<double?> summen,
  Iterable<UeberfaelligerPosten> ueberfaellig,
) {
  if (summen.length != 12) {
    throw ArgumentError('Es braucht zwölf Monatssummen, nicht ${summen.length}.');
  }
  if (plan.jahr != stichtag.year) return null;
  final ist = anzahlIstMonate(plan.jahr, stichtag);
  // Im Januar ist noch kein Monat vorbei; nach dem Dezember gibt es keinen
  // laufenden Monat mehr. Bei gleichem Jahr kommt das Zweite nicht vor – die
  // Bedingung steht trotzdem hier, damit die Regel lesbar bleibt.
  if (ist == 0 || ist >= 12) return null;
  int? mitSumme;
  for (var i = 0; i < ist; i++) {
    if (summen[i] != null) mitSumme = i;
  }
  final letzter = mitSumme;
  if (letzter == null) return null;
  final jahresbeginn = DateTime.utc(plan.jahr);
  bool zaehlt(UeberfaelligerPosten p) {
    final faellig = nurDatum(p.faelligAm);
    return faellig.isBefore(jahresbeginn) ||
        (faellig.year == plan.jahr && faellig.month - 1 <= letzter);
  }

  final passend = ueberfaellig.where(zaehlt).toList();
  if (passend.isEmpty) return null;
  final s = ueberfaelligeSumme(passend);
  return (monat: DateTime.utc(plan.jahr, ist + 1), anzahl: s.anzahl, summe: s.summe);
}

/// Ein Konto, das im Planjahr zur Summe der Konten hinzukommt: [am] ist sein
/// Anfangsdatum, [anfangsstandCent] sein Anfangsstand in Cent.
typedef BegonnenesKonto = ({int id, String name, DateTime am, int anfangsstandCent});

/// Was die Überleitung zwischen der Summe der Konten und dem Haushaltsbuch
/// ergibt.
class Ueberleitung {
  const Ueberleitung({
    this.restmonat,
    required this.restCentJeMonat,
    this.begonnen = const [],
    this.geschlossenMitStand = const [],
    this.startdifferenzCent,
    this.startdifferenzKonten = const [],
  });

  /// Erster Tag des letzten vorbeigegangenen Monats, für den sich der Rest
  /// rechnen lässt; der Rest gilt bis zu seinem Ende. `null`, wenn es für
  /// keinen Monat einen Rest gibt – etwa wenn erst am Ende des einzigen
  /// vorbeigegangenen Monats ein Konto hinzugekommen ist.
  final DateTime? restmonat;

  /// Januar bis Dezember der Rest in Cent; `null` in Monaten, die noch nicht
  /// vorbei sind, für die eine Summe fehlt oder an deren Ende ein Konto
  /// hinzukommt.
  final List<int?> restCentJeMonat;

  /// Die Konten, die vom Jahresbeginn bis zum Ende des letzten
  /// vorbeigegangenen Monats mit Summe hinzugekommen sind; dort springt die
  /// Prognose.
  final List<BegonnenesKonto> begonnen;

  /// Die Konten, die am Ende des letzten vorbeigegangenen Monats mit Summe
  /// geschlossen sind, rechnerisch aber nicht bei 0 stehen. Im Haushaltsbuch
  /// fehlt dann noch eine Bewegung.
  final List<GeschlossenesKontoMitStand> geschlossenMitStand;

  /// Um wie viel die Konten am 31.12. des Vorjahres rechnerisch über dem
  /// Anfangssaldo liegen, in Cent (mit Vorzeichen); `null`, wenn es dazu
  /// nichts zu sagen gibt.
  final int? startdifferenzCent;

  /// Die Konten, deren rechnerischer Stand am 31.12. des Vorjahres vom Stand
  /// laut Bank abweicht – daher kommt die Startdifferenz.
  final List<Kontoname> startdifferenzKonten;

  /// Der Rest des [restmonat]s in Cent; `null` ohne [restmonat].
  int? get restCent => switch (restmonat) {
        final monat? => restCentJeMonat[monat.month - 1]!,
        null => null,
      };

  /// [restCent] in Euro.
  double? get rest => switch (restCent) {
        final cent? => cent / 100,
        null => null,
      };

  /// [startdifferenzCent] in Euro.
  double? get startdifferenz => startdifferenzCent == null ? null : startdifferenzCent! / 100;

  /// Ob es etwas zu melden gibt: ein Rest ab einem Cent, ein geschlossenes
  /// Konto mit Stand oder eine Startdifferenz. Hinzugekommene Konten ergänzen
  /// die Erklärung, sind allein aber kein Anlass.
  bool get zeigen =>
      (restCent ?? 0) != 0 || geschlossenMitStand.isNotEmpty || startdifferenzCent != null;
}

/// Wie weit sich die Entwicklung der Konten im Planjahr von [plan] aus dem
/// Haushaltsbuch erklärt; `null`, solange kein vorbeigegangener Monat eine
/// vollständige Summe hat – genau dann, wenn es auch keine Prognose gibt.
///
/// [vorjahresende] ist die Summe der [konten] am 31.12. des Vorjahres,
/// [monatsenden] die zwölf Summen an den Monatsenden des Planjahres
/// (`kontensummeAm`). Je Monat kommen dazu, in Euro:
/// - [istAufEigeneKonten]: was das Haushaltsbuch als Ausgabe zählt, das aber
///   auf einem der Konten geblieben ist (Ausgaben mit Gegenkonto und Zahlungen
///   auf Verträge mit Zielkonto; Einnahmen und Erstattungen mit Gegenkonto
///   und Eingänge darunter mit Minus).
/// - [zuflussZahlungen]: die Zahlungen, die als Eingang aufs Konto kamen. Das
///   Ist zählt sie als Ausgabe, das Konto als Eingang; sie stehen deshalb
///   doppelt in der Erwartung.
///
/// Der Rest eines vorbeigegangenen Monats M ist die Änderung der Summe seit
/// dem Bezugsmonat minus dem, was das Haushaltsbuch für die Monate danach bis
/// M erwarten lässt: Ist-Saldo plus Ausgaben auf eigene Konten plus doppelt
/// die Eingänge aus Zahlungen. Bezug ist das späteste Monatsende bis M, an dem
/// ein Konto hinzugekommen ist, sonst der 31.12. des Vorjahres – ein neues
/// Konto bringt seinen Anfangsstand mit, den das Haushaltsbuch nicht kennt.
/// Ein Konto, das erst nach M hinzukommt, verschiebt den Bezug für M nicht.
/// Kommt am Ende von M selbst ein Konto hinzu, ist M der Bezug und hat keinen
/// Rest; ein Rest aus den Monaten davor bleibt dann maßgeblich. Fehlt eine
/// der beiden Summen, gibt es für M keinen Rest. Maßgeblich ist der letzte
/// Monat mit Rest.
///
/// Hinzugekommene und geschlossene Konten gelten am Ende des letzten
/// vorbeigegangenen Monats mit Summe – bis dorthin nimmt die Prognose die
/// Summe der Konten.
///
/// Die Startdifferenz ist der rechnerische Stand der Konten am 31.12. des
/// Vorjahres minus Anfangssaldo. Sie wird nur genannt, wenn sie mindestens
/// einen Cent beträgt und der Vergleich mit dem Anfangssaldo
/// ([anfangssaldoVergleich]) keine Abweichung meldet – sonst sagt das schon
/// jener Hinweis. Sie zählt auch dann, wenn der Rest 0 ist, denn die Prognose
/// trägt sie das ganze Jahr mit.
Ueberleitung? ueberleitung({
  required Jahresplan plan,
  required DateTime stichtag,
  required Iterable<Summenkonto> konten,
  required Kontensumme vorjahresende,
  required List<Kontensumme> monatsenden,
  required List<double> istAufEigeneKonten,
  required List<double> zuflussZahlungen,
}) {
  if ([monatsenden, istAufEigeneKonten, zuflussZahlungen].any((l) => l.length != 12)) {
    throw ArgumentError('Es braucht je Monat einen Wert, zwölf insgesamt.');
  }
  // Index 0 ist der 31.12. des Vorjahres, 1 bis 12 die Monatsenden.
  final summen = [vorjahresende, ...monatsenden];
  Set<int> ids(Kontensumme s) => {for (final k in s.zaehlt) k.id};
  bool geaendert(int i) {
    final vorher = ids(summen[i - 1]);
    final nachher = ids(summen[i]);
    return vorher.length != nachher.length || !vorher.containsAll(nachher);
  }

  int erwartetCent(int monat) {
    final m = plan.monate[monat - 1];
    return centVon(m.istSaldo) +
        centVon(istAufEigeneKonten[monat - 1]) +
        2 * centVon(zuflussZahlungen[monat - 1]);
  }

  final rest = List<int?>.filled(12, null);
  var bezug = 0;
  int? letzterMitSumme;
  int? letzterMitRest;
  for (var monat = 1; monat <= anzahlIstMonate(plan.jahr, stichtag); monat++) {
    final jetzt = summen[monat].rechnerischCent;
    if (jetzt != null) letzterMitSumme = monat;
    if (geaendert(monat)) {
      bezug = monat;
      continue;
    }
    final davor = summen[bezug].rechnerischCent;
    if (jetzt == null || davor == null) continue;
    var erwartet = 0;
    for (var i = bezug + 1; i <= monat; i++) {
      erwartet += erwartetCent(i);
    }
    rest[monat - 1] = jetzt - davor - erwartet;
    letzterMitRest = monat;
  }
  if (letzterMitSumme == null) return null;

  final ende = summen[letzterMitSumme];
  final amJahresbeginn = ids(vorjahresende);
  final anfaenge = {for (final k in konten) k.id: k.anfang};
  final begonnen = <BegonnenesKonto>[
    for (final k in ende.zaehlt)
      if (!amJahresbeginn.contains(k.id))
        if (anfaenge[k.id] case final anfang?)
          (
            id: k.id,
            name: k.name,
            am: nurDatum(anfang.am),
            anfangsstandCent: centVon(anfang.stand),
          ),
  ];

  int? startdifferenz;
  var startdifferenzKonten = const <Kontoname>[];
  final vorjahrCent = vorjahresende.rechnerischCent;
  if (vorjahrCent != null) {
    final differenz = vorjahrCent - centVon(plan.anfangssaldo);
    final vergleich = anfangssaldoVergleich(
      anfangssaldo: plan.anfangssaldo,
      summe: vorjahresende,
      stichtag: stichtag,
    );
    if (differenz != 0 && vergleich is! AnfangssaldoWeichtAb) {
      startdifferenz = differenz;
      startdifferenzKonten = [
        for (final k in vorjahresende.zaehlt)
          if (k.lautBankCent case final bank? when bank != k.rechnerischCent)
            (id: k.id, name: k.name),
      ];
    }
  }

  return Ueberleitung(
    restmonat: letzterMitRest == null ? null : DateTime.utc(plan.jahr, letzterMitRest),
    restCentJeMonat: rest,
    begonnen: begonnen,
    geschlossenMitStand: ende.geschlossenMitStand,
    startdifferenzCent: startdifferenz,
    startdifferenzKonten: startdifferenzKonten,
  );
}
