import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:finanzplanung/ui/budget/budgettexte.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Stand<double> stand(DateTime ab, double wert) => Stand(gueltigAb: ab, wert: wert);

const liste = ['Lebensmittel', 'Drogerie', 'Energie', 'Mobilität', 'Freizeit', 'Geschenke'];

/// Ausgangswerte und Budgetänderungen der Beispieltabelle.
final verlaeufe = budgetverlaeufe(
  ausgangswerte: {
    'Lebensmittel': 600,
    'Drogerie': 80,
    'Energie': 180,
    'Mobilität': 250,
    'Freizeit': 150,
    'Kreditraten': 310,
  },
  staende: {
    'Lebensmittel': [stand(tag(2027, 1, 1), 650)],
    'Energie': [stand(tag(2027, 1, 1), 190), stand(tag(2027, 4, 1), 210)],
    'Geschenke': [stand(tag(2026, 11, 1), 120), stand(tag(2027, 1, 1), 0)],
  },
);

/// Je Kategorie eine Ist-Ausgabe am 10. Januar von [jahr].
List<Istausgabe> ist(int jahr, Map<String, double> betraege) => [
      for (final e in betraege.entries)
        (datum: tag(jahr, 1, 10), kategorie: e.key, betrag: e.value),
    ];

Budgetjahr leeresJahr(int jahr, int bisMonat) =>
    Budgetjahr(jahr: jahr, bisMonat: bisMonat, ersteAenderung: null, zeilen: const []);

void main() {
  group('Zweite Zeile der Spalte „Budget“', () {
    final maerz = tag(2027, 3, 1);

    test('nächste Budgetänderung, „seit …“ oder einzeilig', () {
      expect(budgetZusatz(verlaeufe['Lebensmittel'], maerz), 'seit 01/2027');
      expect(budgetZusatz(verlaeufe['Energie'], maerz), 'ab 04/2027: ${euro(210)}');
      expect(budgetZusatz(verlaeufe['Geschenke'], maerz), isNull);
      expect(budgetZusatz(verlaeufe['Drogerie'], maerz), isNull);
      expect(budgetZusatz(null, maerz), isNull);
      // Vor der ersten Budgetänderung nennt die Zeile die nächste.
      expect(budgetZusatz(verlaeufe['Lebensmittel'], tag(2026, 12, 1)), 'ab 01/2027: ${euro(650)}');
      // Mitten im Monat zählt der ganze Monat.
      expect(budgetZusatz(verlaeufe['Energie'], tag(2027, 4, 17)), 'seit 04/2027');
    });

    test('kein Budget als Wert der nächsten Budgetänderung', () {
      final geschenke = Verlauf(ausgangswert: 0.0, staende: [
        stand(tag(2026, 11, 1), 120),
        stand(tag(2027, 1, 1), 0),
        stand(tag(2027, 7, 1), 120),
      ]);
      expect(budgetZusatz(geschenke, tag(2027, 6, 1)), 'ab 07/2027: ${euro(120)}');
      final energie = Verlauf(ausgangswert: 180.0, staende: [
        stand(tag(2027, 1, 1), 190),
        stand(tag(2027, 4, 1), 0),
      ]);
      expect(budgetZusatz(energie, tag(2027, 3, 1)), 'ab 04/2027: kein Budget');
      expect(budgetZusatz(energie, tag(2027, 5, 1)), isNull);
    });

    test('ohne Budgetänderungen immer einzeilig', () {
      final drogerie = Verlauf(ausgangswert: 80.0);
      for (var m = 1; m <= 12; m++) {
        expect(budgetZusatz(drogerie, tag(2026, m, 1)), isNull);
      }
    });
  });

  group('Zeitraum „seit Januar“', () {
    test('je nach letztem Monat', () {
      expect(budgetZeitraum(leeresJahr(2028, 0)), '2028 hat noch nicht begonnen');
      expect(budgetZeitraum(leeresJahr(2027, 1)), 'Januar 2027');
      expect(budgetZeitraum(leeresJahr(2027, 3)), 'Januar bis März 2027');
      expect(budgetZeitraum(leeresJahr(2026, 12)), 'Januar bis Dezember 2026');
    });
  });

  group('Hinweisband der Ansicht „Ganzes Jahr“', () {
    test('erste Budgetänderung mitten im gezeigten Jahr', () {
      expect(
        budgetjahrHinweis(jahr: 2026, planjahr: 2027, ersteAenderung: tag(2026, 11, 1)),
        'Bis Oktober 2026 rechnet die Tabelle mit dem Monatsbudget ab Beginn – '
        'Budgetänderungen gibt es erst ab November 2026.',
      );
      // Auch im Planjahr selbst.
      expect(
        budgetjahrHinweis(jahr: 2026, planjahr: 2026, ersteAenderung: tag(2026, 11, 1)),
        startsWith('Bis Oktober 2026 rechnet'),
      );
    });

    test('ein früheres Jahr vor der ersten Budgetänderung', () {
      expect(
        budgetjahrHinweis(jahr: 2025, planjahr: 2027, ersteAenderung: tag(2026, 11, 1)),
        'Für 2025 rechnet die Tabelle mit dem Monatsbudget ab Beginn – Budgetänderungen gibt es '
        'erst ab November 2026.',
      );
      expect(
        budgetjahrHinweis(jahr: 2026, planjahr: 2027, ersteAenderung: tag(2027, 1, 1)),
        'Für 2026 rechnet die Tabelle mit dem Monatsbudget ab Beginn – Budgetänderungen gibt es '
        'erst ab Januar 2027.',
      );
    });

    test('ein früheres Jahr ohne jede Budgetänderung', () {
      expect(
        budgetjahrHinweis(jahr: 2025, planjahr: 2027, ersteAenderung: null),
        'Für 2025 rechnet die Tabelle mit dem heutigen Monatsbudget – Budgetänderungen gibt es '
        'noch keine.',
      );
    });

    test('sonst kein Band', () {
      // Die erste Budgetänderung im Januar des gezeigten Jahres.
      expect(budgetjahrHinweis(jahr: 2027, planjahr: 2027, ersteAenderung: tag(2027, 1, 1)),
          isNull);
      expect(budgetjahrHinweis(jahr: 2026, planjahr: 2027, ersteAenderung: tag(2026, 1, 1)),
          isNull);
      // Die erste Budgetänderung vor dem gezeigten Jahr.
      expect(budgetjahrHinweis(jahr: 2027, planjahr: 2027, ersteAenderung: tag(2026, 11, 1)),
          isNull);
      expect(budgetjahrHinweis(jahr: 2026, planjahr: 2027, ersteAenderung: tag(2025, 5, 1)),
          isNull);
      // Das Planjahr mit einer Budgetänderung danach oder ohne eine.
      expect(budgetjahrHinweis(jahr: 2026, planjahr: 2026, ersteAenderung: tag(2027, 1, 1)),
          isNull);
      expect(budgetjahrHinweis(jahr: 2026, planjahr: 2026, ersteAenderung: null), isNull);
      // Ein Jahr nach dem Planjahr.
      expect(budgetjahrHinweis(jahr: 2028, planjahr: 2027, ersteAenderung: null), isNull);
      expect(budgetjahrHinweis(jahr: 2028, planjahr: 2027, ersteAenderung: tag(2029, 1, 1)),
          isNull);
    });
  });

  group('Kennzahlkarten der Ansicht „Ganzes Jahr“', () {
    test('2027 bis März', () {
      final jahr = berechneBudgetjahr(
        jahr: 2027,
        stichtag: tag(2027, 3, 15),
        kategorien: liste,
        verlaeufe: verlaeufe,
        istAusgaben: ist(2027, {
          'Lebensmittel': 1712.40,
          'Drogerie': 221.30,
          'Energie': 555,
          'Mobilität': 802.60,
          'Freizeit': 198,
          'Geschenke': 35,
          'Kreditraten': 930,
        }),
      );
      expect(budgetjahrKennzahlen(jahr), [
        ('Budget seit Januar', euro(4890), 'Januar bis März 2027'),
        ('Ist seit Januar', euro(4454.30), '${prozent(0.91)} des Budgets seit Januar'),
        ('Rest fürs Jahr', euro(15285.70), 'von ${euro(19740)} im Jahr'),
      ]);
      expect(euro(4454.30), startsWith('4.454,30'));
      expect(prozent(0.91), startsWith('91'));
    });

    test('überzogen', () {
      final jahr = berechneBudgetjahr(
        jahr: 2026,
        stichtag: tag(2027, 3, 15),
        kategorien: ['Mobilität'],
        verlaeufe: budgetverlaeufe(ausgangswerte: {'Mobilität': 250}, staende: {}),
        istAusgaben: ist(2026, {'Mobilität': 3100}),
      );
      expect(budgetjahrKennzahlen(jahr), [
        ('Budget seit Januar', euro(3000), 'Januar bis Dezember 2026'),
        ('Ist seit Januar', euro(3100), '${prozent(1.03)} des Budgets seit Januar'),
        ('Rest fürs Jahr', euro(-100), 'überzogen'),
      ]);
      expect(prozent(1.03), startsWith('103'));
      expect(euro(-100), startsWith('-100,00'));
    });

    test('ein Jahr, das noch nicht begonnen hat', () {
      final jahr = berechneBudgetjahr(
        jahr: 2028,
        stichtag: tag(2027, 3, 15),
        kategorien: liste,
        verlaeufe: verlaeufe,
        istAusgaben: const [],
      );
      expect(budgetjahrKennzahlen(jahr), [
        ('Budget seit Januar', '–', '2028 hat noch nicht begonnen'),
        ('Ist seit Januar', '–', '2028 hat noch nicht begonnen'),
        ('Rest fürs Jahr', euro(19800), 'von ${euro(19800)} im Jahr'),
      ]);
    });

    test('ein Jahr ganz ohne Budget', () {
      final jahr = berechneBudgetjahr(
        jahr: 2026,
        stichtag: tag(2026, 12, 3),
        kategorien: liste,
        verlaeufe: budgetverlaeufe(ausgangswerte: {}, staende: {}),
        istAusgaben: ist(2026, {'Lebensmittel': 1000, 'Drogerie': 250}),
      );
      expect(budgetjahrKennzahlen(jahr), [
        ('Budget seit Januar', '–', 'kein Budget für 2026'),
        ('Ist seit Januar', euro(1250), 'Januar bis Dezember 2026'),
        ('Rest fürs Jahr', '–', 'kein Budget für 2026'),
      ]);
    });

    test('Budget erst später im Jahr: seit Januar noch keines', () {
      final jahr = berechneBudgetjahr(
        jahr: 2027,
        stichtag: tag(2027, 3, 15),
        kategorien: ['Freizeit'],
        verlaeufe: budgetverlaeufe(ausgangswerte: {}, staende: {
          'Freizeit': [stand(tag(2027, 7, 1), 100)],
        }),
        istAusgaben: ist(2027, {'Freizeit': 40}),
      );
      expect(budgetjahrKennzahlen(jahr), [
        ('Budget seit Januar', '–', 'Januar bis März 2027'),
        ('Ist seit Januar', euro(40), 'Januar bis März 2027'),
        ('Rest fürs Jahr', euro(560), 'von ${euro(600)} im Jahr'),
      ]);
    });

    test('ein negatives Ist zählt als 0 % des Budgets', () {
      final jahr = berechneBudgetjahr(
        jahr: 2027,
        stichtag: tag(2027, 1, 20),
        kategorien: ['Drogerie'],
        verlaeufe: budgetverlaeufe(ausgangswerte: {'Drogerie': 80}, staende: {}),
        istAusgaben: ist(2027, {'Drogerie': -15}),
      );
      expect(budgetjahrKennzahlen(jahr), [
        ('Budget seit Januar', euro(80), 'Januar 2027'),
        ('Ist seit Januar', euro(-15), '${prozent(0)} des Budgets seit Januar'),
        ('Rest fürs Jahr', euro(975), 'von ${euro(960)} im Jahr'),
      ]);
      expect(prozent(0), startsWith('0'));
    });
  });
}
