/// Sätze des Budgets als reine Funktionen: die zweite Zeile der Spalte
/// „Budget“ und die Texte der Ansicht „Ganzes Jahr“.
library;

import 'dart:math';

import '../../core/excel/datum.dart';
import '../../core/excel/runden.dart';
import '../../core/format.dart';
import '../../domain/budget/budget.dart';
import '../../domain/verlauf/verlauf.dart';
import '../widgets/verlaufstexte.dart';

/// Steht für ein Budget von 0.
const _keinBudget = 'kein Budget';

/// Zweite Zeile der Spalte „Budget“ der Monatsansicht; null: einzeilig.
///
/// Kommt nach [monat] noch eine Budgetänderung, nennt sie die nächste
/// („ab 04/2027: 210,00 €“); sonst, wenn eine Budgetänderung mit einem Betrag
/// den Monat trägt, seit wann sie gilt („seit 01/2027“).
String? budgetZusatz(Verlauf<double>? verlauf, DateTime monat) {
  if (verlauf == null) return null;
  final ende = eomonth(monat);
  final naechster = verlauf.naechsterNach(ende);
  if (naechster != null) return naechsteAenderungText(naechster, nullText: _keinBudget);
  // Ohne Laufzeit ist jede Budgetänderung wirksam; der Ausgangswert hat
  // keinen Stand und bleibt darum einzeilig.
  final stand = verlauf.zerlege().abschnittAm(ende)?.stand;
  if (stand != null && stand.wert != 0) return 'seit ${monatText(stand.gueltigAb)}';
  return null;
}

/// „Januar bis März 2027“, „Januar bis Dezember 2026“, „Januar 2027“ oder
/// „2028 hat noch nicht begonnen“.
String budgetZeitraum(Budgetjahr jahr) => switch (jahr.bisMonat) {
      0 => '${jahr.jahr} hat noch nicht begonnen',
      1 => monatLang(datum(jahr.jahr, 1, 1)),
      final bis => 'Januar bis ${monatLang(datum(jahr.jahr, bis, 1))}',
    };

/// Text des Hinweisbands der Ansicht „Ganzes Jahr“; null: kein Band.
/// [jahr] ist das gezeigte Jahr, [ersteAenderung] der erste Tag der frühesten
/// Budgetänderung aller Kategorien (null ohne).
String? budgetjahrHinweis({
  required int jahr,
  required int planjahr,
  required DateTime? ersteAenderung,
}) {
  final e = ersteAenderung;
  if (e != null && e.year == jahr && e.month != 1) {
    return 'Bis ${monatLang(datum(e.year, e.month - 1, 1))} rechnet die Tabelle mit dem '
        'Monatsbudget ab Beginn – Budgetänderungen gibt es erst ab ${monatLang(e)}.';
  }
  if (jahr >= planjahr) return null;
  if (e == null) {
    return 'Für $jahr rechnet die Tabelle mit dem heutigen Monatsbudget – Budgetänderungen '
        'gibt es noch keine.';
  }
  if (e.year > jahr) {
    return 'Für $jahr rechnet die Tabelle mit dem Monatsbudget ab Beginn – Budgetänderungen '
        'gibt es erst ab ${monatLang(e)}.';
  }
  return null;
}

/// Die drei Kennzahlkarten der Ansicht „Ganzes Jahr“ als (Bezeichnung, Wert,
/// Zusatz), in der Reihenfolge der Karten. Ist ein Budgetwert 0, steht „–“.
List<(String, String, String)> budgetjahrKennzahlen(Budgetjahr jahr) {
  final s = jahr.summe;
  final zeitraum = budgetZeitraum(jahr);
  final nichtBegonnen = '${jahr.jahr} hat noch nicht begonnen';
  final ohneBudget = 'kein Budget für ${jahr.jahr}';
  final (String, String) budget;
  if (!jahr.begonnen) {
    budget = ('–', nichtBegonnen);
  } else if (s.budgetImJahr == 0) {
    budget = ('–', ohneBudget);
  } else if (s.budgetSeitJanuar == 0) {
    budget = ('–', zeitraum);
  } else {
    budget = (euro(s.budgetSeitJanuar), zeitraum);
  }
  final (String, String) ist;
  if (!jahr.begonnen) {
    ist = ('–', nichtBegonnen);
  } else if (s.budgetSeitJanuar > 0) {
    // Erstattungen können das Ist unter 0 drücken; der Anteil bleibt dann 0 %.
    final anteil = prozent(max(0, s.istSeitJanuar / s.budgetSeitJanuar));
    ist = (euro(s.istSeitJanuar), '$anteil des Budgets seit Januar');
  } else {
    ist = (euro(s.istSeitJanuar), zeitraum);
  }
  final (String, String) rest;
  if (s.budgetImJahr == 0) {
    rest = ('–', ohneBudget);
  } else if (round(s.rest, 2) < 0) {
    rest = (euro(s.rest), 'überzogen');
  } else {
    rest = (euro(s.rest), 'von ${euro(s.budgetImJahr)} im Jahr');
  }
  return [
    ('Budget seit Januar', budget.$1, budget.$2),
    ('Ist seit Januar', ist.$1, ist.$2),
    ('Rest fürs Jahr', rest.$1, rest.$2),
  ];
}
