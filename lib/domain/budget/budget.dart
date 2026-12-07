import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../posten/monatswert.dart';

/// Zeile, unter der die Raten aller Kredite im Budget stehen.
const kategorieKreditraten = 'Kreditraten';

/// Ab diesem Anteil am Budget gilt eine Kategorie als knapp.
const knappAb = 0.9;

/// Bewertung einer Kategorie im Soll/Ist-Vergleich (Spalte „Status“).
enum Budgetstatus {
  /// Für die Kategorie ist kein Budget festgelegt.
  keinBudget,
  imRahmen,

  /// Mindestens 90 % des Budgets sind verbraucht.
  knapp,
  ueberschritten,
}

/// Eine Kategorie im Soll/Ist-Vergleich eines Monats.
class Budgetzeile {
  const Budgetzeile({
    required this.kategorie,
    required this.plan,
    required this.budget,
    required this.ist,
  });

  final String kategorie;

  /// Was laut den wiederkehrenden Ausgaben und Verträgen im Monat anfällt.
  final double plan;

  /// Das festgelegte Monatsbudget; 0 bedeutet: keines.
  final double budget;

  /// Ausgaben laut Haushaltsbuch und erfassten Zahlungen.
  final double ist;

  double get rest => budget - ist;

  /// Anteil des Budgets, der verbraucht ist; 0 ohne Budget.
  double get ausgeschoepft => budget == 0 ? 0 : ist / budget;

  /// Auf den Cent genau verglichen, damit Rundungsreste nicht warnen.
  bool get _ueberBudget => round(ist, 2) > round(budget, 2);

  Budgetstatus get status {
    if (budget == 0) return Budgetstatus.keinBudget;
    if (_ueberBudget) return Budgetstatus.ueberschritten;
    return ausgeschoepft >= knappAb && ausgeschoepft < 1
        ? Budgetstatus.knapp
        : Budgetstatus.imRahmen;
  }
}

/// Soll/Ist-Vergleich aller Kategorien für einen Monat (Blatt Budget).
class Budgetvergleich {
  const Budgetvergleich({required this.monat, required this.zeilen});

  /// Erster Tag des ausgewerteten Monats.
  final DateTime monat;

  /// Kategorien in der Reihenfolge der Liste, zuletzt die Kreditraten.
  final List<Budgetzeile> zeilen;

  /// Die Summenzeile.
  Budgetzeile get summe => Budgetzeile(
        kategorie: 'Summe',
        plan: zeilen.fold(0, (s, z) => s + z.plan),
        budget: zeilen.fold(0, (s, z) => s + z.budget),
        ist: zeilen.fold(0, (s, z) => s + z.ist),
      );

  /// Die Summe kennt nur „überschritten“ oder „im Rahmen“.
  Budgetstatus get summenstatus =>
      summe._ueberBudget ? Budgetstatus.ueberschritten : Budgetstatus.imRahmen;

  /// Zahl der Kategorien über ihrem Budget.
  int get ueberBudget => zeilen.where((z) => z.status == Budgetstatus.ueberschritten).length;

  /// Ob überhaupt ein Budget festgelegt ist.
  bool get hatBudget => zeilen.any((z) => z.budget != 0);
}

/// Eine wiederkehrende Ausgabe mit Kategorie und Laufzeit.
typedef Budgetposten = ({String kategorie, double monatlich, DateTime? beginn, DateTime? ende});

/// Ein Vertrag mit Kategorie und Monatswert (0 bei gekündigten).
typedef Budgetvertrag = ({
  String kategorie,
  double monatlich,
  DateTime? beginn,
  DateTime? ende,
});

/// Ein Kredit mit Rate und Laufzeit.
typedef Budgetkredit = ({double monatsrate, DateTime ersteRate, DateTime letzteRate});

/// Eine tatsächliche Ausgabe: Buchung des Haushaltsbuchs oder erfasste
/// Zahlung, einsortiert in ihre Kategorie.
typedef Istausgabe = ({DateTime datum, String kategorie, double betrag});

/// Die Zeilen von Vergleich und Jahresmatrix: erst die Liste, dann Kategorien,
/// die nur in Daten vorkommen, zuletzt die Kreditraten.
List<String> _zeilennamen(Iterable<String> kategorien, Iterable<String> weitere) => [
      ...{...kategorien, ...weitere}.where((k) => k != kategorieKreditraten),
      kategorieKreditraten,
    ];

/// Stellt für [monat] Plan, Budget und Ist je Kategorie gegenüber.
Budgetvergleich berechneBudget({
  required DateTime monat,
  required Iterable<String> kategorien,
  required Map<String, double> budgets,
  Iterable<Budgetposten> ausgaben = const [],
  Iterable<Budgetvertrag> vertraege = const [],
  Iterable<Budgetkredit> kredite = const [],
  Iterable<Istausgabe> istAusgaben = const [],
}) {
  final anfang = monatsanfang(monat);
  final ende = eomonth(anfang);
  final imMonat = istAusgaben.where((i) => monatsanfang(i.datum) == anfang).toList();

  double plan(String kategorie) {
    if (kategorie == kategorieKreditraten) {
      return kredite
          .where((k) => !k.ersteRate.isAfter(ende) && !k.letzteRate.isBefore(anfang))
          .fold(0, (s, k) => s + k.monatsrate);
    }
    final laufend = ausgaben
        .where((a) =>
            a.kategorie == kategorie && aktivImMonat(beginn: a.beginn, ende: a.ende, monat: anfang))
        .fold<double>(0, (s, a) => s + a.monatlich);
    return laufend +
        vertraege
            .where((v) =>
                v.kategorie == kategorie &&
                aktivImMonat(beginn: v.beginn, ende: v.ende, monat: anfang))
            .fold<double>(0, (s, v) => s + v.monatlich);
  }

  final namen = _zeilennamen(kategorien, [
    ...budgets.entries.where((b) => b.value != 0).map((b) => b.key),
    ...imMonat.map((i) => i.kategorie),
  ]);
  return Budgetvergleich(
    monat: anfang,
    zeilen: [
      for (final name in namen)
        Budgetzeile(
          kategorie: name,
          plan: plan(name),
          budget: budgets[name] ?? 0,
          ist: imMonat.where((i) => i.kategorie == name).fold(0, (s, i) => s + i.betrag),
        ),
    ],
  );
}

/// Ist-Ausgaben einer Kategorie in den zwölf Monaten eines Jahres.
class IstJahreszeile {
  const IstJahreszeile({required this.kategorie, required this.monate, required this.durchschnitt});

  final String kategorie;

  /// Januar bis Dezember.
  final List<double> monate;

  /// Mittel über die Monate, in denen das Haushaltsbuch Ausgaben enthält.
  final double durchschnitt;

  double get summe => monate.fold(0, (s, m) => s + m);
}

/// Die Tabelle „Ist-Ausgaben je Kategorie und Monat“.
class IstJahresmatrix {
  const IstJahresmatrix({required this.jahr, required this.zeilen});

  final int jahr;
  final List<IstJahreszeile> zeilen;

  /// Die Summenzeile.
  IstJahreszeile get summe => IstJahreszeile(
        kategorie: 'Summe',
        monate: [
          for (var m = 0; m < 12; m++) zeilen.fold(0, (s, z) => s + z.monate[m]),
        ],
        durchschnitt: zeilen.fold(0, (s, z) => s + z.durchschnitt),
      );
}

/// Verteilt die [istAusgaben] des Jahres auf Kategorien und Monate.
///
/// Der Durchschnitt teilt durch die Zahl der Monate, in denen das
/// Haushaltsbuch Ausgaben enthält ([buchungstage]) – mindestens durch 1.
IstJahresmatrix berechneIstJeMonat({
  required int jahr,
  required Iterable<String> kategorien,
  required Iterable<Istausgabe> istAusgaben,
  required Iterable<DateTime> buchungstage,
}) {
  final imJahr = istAusgaben.where((i) => i.datum.year == jahr).toList();
  final monateMitBuchungen =
      {for (final tag in buchungstage) if (tag.year == jahr) tag.month}.length;
  final teiler = monateMitBuchungen < 1 ? 1 : monateMitBuchungen;

  return IstJahresmatrix(
    jahr: jahr,
    zeilen: [
      for (final name in _zeilennamen(kategorien, imJahr.map((i) => i.kategorie)))
        () {
          final monate = [
            for (var m = 1; m <= 12; m++)
              imJahr
                  .where((i) => i.kategorie == name && i.datum.month == m)
                  .fold<double>(0, (s, i) => s + i.betrag),
          ];
          return IstJahreszeile(
            kategorie: name,
            monate: monate,
            durchschnitt: monate.fold<double>(0, (s, m) => s + m) / teiler,
          );
        }(),
    ],
  );
}
