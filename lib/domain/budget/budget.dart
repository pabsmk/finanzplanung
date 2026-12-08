import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../posten/monatswert.dart';
import '../verlauf/verlauf.dart';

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

/// Setzt je Kategorie den Budgetverlauf zusammen: Ausgangswert ist
/// [ausgangswerte][k], fehlt er: 0; die Stände kommen aus [staende]. Die Map
/// enthält jede Kategorie, die in einer der beiden vorkommt.
Map<String, Verlauf<double>> budgetverlaeufe({
  required Map<String, double> ausgangswerte,
  required Map<String, List<Stand<double>>> staende,
}) =>
    {
      for (final k in {...ausgangswerte.keys, ...staende.keys})
        k: Verlauf<double>(ausgangswert: ausgangswerte[k] ?? 0, staende: staende[k] ?? const []),
    };

/// Das Budget je Kategorie im Monat von [monat] (`Verlauf.imMonat`) – die
/// Eingabe `budgets` für [berechneBudget]. Gleiche Schlüssel wie [verlaeufe].
Map<String, double> budgetsImMonat(Map<String, Verlauf<double>> verlaeufe, DateTime monat) =>
    {for (final e in verlaeufe.entries) e.key: e.value.imMonat(monat)};

/// Erster Tag der frühesten Budgetänderung über alle Kategorien; null ohne.
DateTime? ersteBudgetaenderung(Map<String, Verlauf<double>> verlaeufe) {
  DateTime? erste;
  for (final verlauf in verlaeufe.values) {
    if (verlauf.staende.isEmpty) continue;
    final tag = verlauf.staende.first.gueltigAb;
    if (erste == null || tag.isBefore(erste)) erste = tag;
  }
  return erste;
}

/// Eine Kategorie der Tabelle „Budget und Ist“ eines Jahres.
class Budgetjahreszeile {
  const Budgetjahreszeile({
    required this.kategorie,
    required this.monatsbudgets,
    required this.bisMonat,
    required this.istSeitJanuar,
  });

  final String kategorie;

  /// Das Budget jedes Monats Januar bis Dezember (12 Werte), aus dem Verlauf
  /// der Kategorie; 0 ohne Verlauf.
  final List<double> monatsbudgets;

  /// Wie [Budgetjahr.bisMonat].
  final int bisMonat;

  /// Summe der Ist-Ausgaben der Kategorie von Januar bis Ende von Monat
  /// [bisMonat]; 0, wenn [bisMonat] 0 ist.
  final double istSeitJanuar;

  /// Summe der Monatsbudgets Januar bis [bisMonat]; 0, wenn [bisMonat] 0 ist.
  double get budgetSeitJanuar => monatsbudgets.take(bisMonat).fold(0, (s, b) => s + b);

  /// Summe aller zwölf Monatsbudgets.
  double get budgetImJahr => monatsbudgets.fold(0, (s, b) => s + b);

  double get rest => budgetImJahr - istSeitJanuar;
}

/// Die Ansicht „Ganzes Jahr“ für ein Kalenderjahr.
class Budgetjahr {
  const Budgetjahr({
    required this.jahr,
    required this.bisMonat,
    required this.ersteAenderung,
    required this.zeilen,
  });

  final int jahr;

  /// Letzter Monat (1–12), den „seit Januar“ zählt: im Jahr des Stichtags der
  /// Stichtagsmonat, in früheren Jahren 12, in späteren 0.
  final int bisMonat;

  /// Erster Tag der frühesten Budgetänderung aller Kategorien; null ohne.
  final DateTime? ersteAenderung;

  /// Erst die Liste, dann Kategorien mit Budget im Jahr, dann solche mit Ist
  /// im Jahr, zuletzt „Kreditraten“.
  final List<Budgetjahreszeile> zeilen;

  /// Hat das Jahr am Stichtag begonnen?
  bool get begonnen => bisMonat > 0;

  /// Summenzeile: Monatsbudgets und Ist aller Zeilen addiert, Kategorie „Summe“.
  Budgetjahreszeile get summe => Budgetjahreszeile(
        kategorie: 'Summe',
        monatsbudgets: [
          for (var m = 0; m < 12; m++) zeilen.fold(0, (s, z) => s + z.monatsbudgets[m]),
        ],
        bisMonat: bisMonat,
        istSeitJanuar: zeilen.fold(0, (s, z) => s + z.istSeitJanuar),
      );
}

/// Budget und Ist seit Januar je Kategorie für [jahr]. Das Budget jedes
/// Monats kommt aus dem Verlauf der Kategorie, vor der ersten Budgetänderung
/// also der Ausgangswert – so zeigt jedes Jahr ein Budget.
Budgetjahr berechneBudgetjahr({
  required int jahr,
  required DateTime stichtag,
  required Iterable<String> kategorien,
  required Map<String, Verlauf<double>> verlaeufe,
  required Iterable<Istausgabe> istAusgaben,
}) {
  final bisMonat = jahr == stichtag.year
      ? stichtag.month
      : jahr < stichtag.year
          ? 12
          : 0;
  List<double> monatsbudgets(String kategorie) {
    final verlauf = verlaeufe[kategorie];
    return [
      for (var m = 1; m <= 12; m++) verlauf == null ? 0.0 : verlauf.imMonat(datum(jahr, m, 1)),
    ];
  }

  final imJahr = istAusgaben.where((i) => i.datum.year == jahr).toList();
  final namen = _zeilennamen(kategorien, [
    for (final k in verlaeufe.keys)
      if (monatsbudgets(k).any((b) => b > 0)) k,
    ...imJahr.map((i) => i.kategorie),
  ]);
  return Budgetjahr(
    jahr: jahr,
    bisMonat: bisMonat,
    ersteAenderung: ersteBudgetaenderung(verlaeufe),
    zeilen: [
      for (final name in namen)
        Budgetjahreszeile(
          kategorie: name,
          monatsbudgets: monatsbudgets(name),
          bisMonat: bisMonat,
          istSeitJanuar: imJahr
              .where((i) => i.kategorie == name && i.datum.month <= bisMonat)
              .fold(0, (s, i) => s + i.betrag),
        ),
    ],
  );
}
