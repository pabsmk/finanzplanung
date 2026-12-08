import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Stand<double> stand(DateTime ab, double wert) => Stand(gueltigAb: ab, wert: wert);

const liste = ['Lebensmittel', 'Drogerie', 'Energie', 'Mobilität', 'Freizeit', 'Geschenke'];

/// Ausgangswerte der Beispieltabelle; „Geschenke“ hat keine Zeile.
const ausgangswerte = {
  'Lebensmittel': 600.0,
  'Drogerie': 80.0,
  'Energie': 180.0,
  'Mobilität': 250.0,
  'Freizeit': 150.0,
  'Kreditraten': 310.0,
};

/// Budgetänderungen der Beispieltabelle; die früheste liegt am 01.11.2026.
final staende = {
  'Lebensmittel': [stand(tag(2027, 1, 1), 650)],
  'Energie': [stand(tag(2027, 1, 1), 190), stand(tag(2027, 4, 1), 210)],
  'Geschenke': [stand(tag(2026, 11, 1), 120), stand(tag(2027, 1, 1), 0)],
};

/// Je Kategorie eine Ist-Ausgabe am 10. Januar von [jahr].
List<Istausgabe> ist(int jahr, Map<String, double> betraege) => [
      for (final e in betraege.entries)
        (datum: tag(jahr, 1, 10), kategorie: e.key, betrag: e.value),
    ];

/// Die Zeile als (Budget seit Januar, Ist seit Januar, Budget im Jahr, Rest).
(double, double, double, double) werte(Budgetjahreszeile z) =>
    (z.budgetSeitJanuar, z.istSeitJanuar, z.budgetImJahr, z.rest);

Matcher etwa(double a, double b, double c, double d) => predicate<(double, double, double, double)>(
      (w) =>
          (w.$1 - a).abs() < 0.005 &&
          (w.$2 - b).abs() < 0.005 &&
          (w.$3 - c).abs() < 0.005 &&
          (w.$4 - d).abs() < 0.005,
      '($a, $b, $c, $d)',
    );

Budgetjahreszeile zeile(Budgetjahr jahr, String kategorie) =>
    jahr.zeilen.singleWhere((z) => z.kategorie == kategorie);

void main() {
  final verlaeufe = budgetverlaeufe(ausgangswerte: ausgangswerte, staende: staende);

  group('Budget im Monat', () {
    test('das Budget eines Monats folgt dem Verlauf', () {
      final energie = verlaeufe['Energie']!;
      expect(energie.imMonat(tag(2026, 12, 1)), 180);
      expect(energie.imMonat(tag(2027, 3, 1)), 190);
      expect(energie.imMonat(tag(2027, 4, 1)), 210);
      final geschenke = verlaeufe['Geschenke']!;
      expect(geschenke.ausgangswert, 0);
      expect(geschenke.imMonat(tag(2026, 10, 1)), 0);
      expect(geschenke.imMonat(tag(2026, 11, 1)), 120);
      expect(geschenke.imMonat(tag(2027, 3, 1)), 0);

      final maerz = budgetsImMonat(verlaeufe, tag(2027, 3, 1));
      expect(maerz['Energie'], 190);
      expect(maerz['Lebensmittel'], 650);
      expect(maerz['Geschenke'], 0);
      expect(budgetsImMonat(verlaeufe, tag(2026, 11, 1))['Geschenke'], 120);
      expect(verlaeufe.keys, unorderedEquals([...ausgangswerte.keys, 'Geschenke']));
    });

    test('die früheste Budgetänderung', () {
      expect(ersteBudgetaenderung(verlaeufe), tag(2026, 11, 1));
      expect(ersteBudgetaenderung(budgetverlaeufe(ausgangswerte: ausgangswerte, staende: {})),
          isNull);
      expect(ersteBudgetaenderung({}), isNull);
    });

    test('ohne Budgetänderungen sind die Budgets jedes Monats die Ausgangswerte', () {
      final ohne = budgetverlaeufe(ausgangswerte: ausgangswerte, staende: {});
      for (var j = 2025; j <= 2028; j++) {
        for (var m = 1; m <= 12; m++) {
          expect(budgetsImMonat(ohne, tag(j, m, 1)), ausgangswerte, reason: '$m/$j');
        }
      }
    });

    test('eine Kategorie nur mit Budgetänderungen steht vor ihnen mit 0 da, ohne Zeile', () {
      final budgets = budgetsImMonat(
        budgetverlaeufe(
          ausgangswerte: {'Drogerie': 80},
          staende: {
            'Geschenke': [stand(tag(2026, 11, 1), 120)],
          },
        ),
        tag(2026, 10, 1),
      );
      expect(budgets, {'Drogerie': 80.0, 'Geschenke': 0.0});

      final vergleich = berechneBudget(
        monat: tag(2026, 10, 1),
        kategorien: ['Drogerie'],
        budgets: budgets,
      );
      expect(vergleich.zeilen.map((z) => z.kategorie), ['Drogerie', 'Kreditraten']);
    });
  });

  group('Budget und Ist eines Jahres', () {
    test('2027 bis März: alle Zeilen und die Summe', () {
      final jahr = berechneBudgetjahr(
        jahr: 2027,
        stichtag: tag(2027, 3, 15),
        kategorien: liste,
        verlaeufe: verlaeufe,
        istAusgaben: [
          ...ist(2027, {
            'Lebensmittel': 1712.40,
            'Drogerie': 221.30,
            'Energie': 555,
            'Mobilität': 802.60,
            'Freizeit': 198,
            'Geschenke': 35,
            'Kreditraten': 930,
          }),
          // Nach dem Stichtagsmonat zählt eine Ausgabe nicht.
          (datum: tag(2027, 4, 2), kategorie: 'Lebensmittel', betrag: 500),
          // Ein anderes Jahr ebenso wenig.
          (datum: tag(2026, 12, 30), kategorie: 'Drogerie', betrag: 40),
        ],
      );
      expect(jahr.bisMonat, 3);
      expect(jahr.begonnen, isTrue);
      expect(jahr.ersteAenderung, tag(2026, 11, 1));
      expect(jahr.zeilen.map((z) => z.kategorie), [...liste, 'Kreditraten']);
      expect(zeile(jahr, 'Energie').monatsbudgets,
          [190, 190, 190, 210, 210, 210, 210, 210, 210, 210, 210, 210]);
      expect(werte(zeile(jahr, 'Energie')), etwa(570, 555, 2460, 1905));
      expect(werte(zeile(jahr, 'Lebensmittel')), etwa(1950, 1712.40, 7800, 6087.60));
      expect(werte(zeile(jahr, 'Drogerie')), etwa(240, 221.30, 960, 738.70));
      expect(werte(zeile(jahr, 'Mobilität')), etwa(750, 802.60, 3000, 2197.40));
      expect(werte(zeile(jahr, 'Freizeit')), etwa(450, 198, 1800, 1602));
      expect(werte(zeile(jahr, 'Geschenke')), etwa(0, 35, 0, -35));
      expect(werte(zeile(jahr, 'Kreditraten')), etwa(930, 930, 3720, 2790));
      expect(jahr.summe.kategorie, 'Summe');
      expect(werte(jahr.summe), etwa(4890, 4454.30, 19740, 15285.70));
    });

    test('eine Budgetänderung zum Folgejahr lässt das Jahr davor unverändert', () {
      Budgetjahr rechne(Map<String, List<Stand<double>>> staende) => berechneBudgetjahr(
            jahr: 2026,
            stichtag: tag(2026, 12, 3),
            kategorien: ['Lebensmittel'],
            verlaeufe: budgetverlaeufe(ausgangswerte: {'Lebensmittel': 600}, staende: staende),
            istAusgaben: ist(2026, {'Lebensmittel': 6950}),
          );
      final ohne = rechne({});
      final mit = rechne({
        'Lebensmittel': [stand(tag(2027, 1, 1), 650)],
      });
      for (final jahr in [ohne, mit]) {
        expect(jahr.bisMonat, 12);
        expect(werte(zeile(jahr, 'Lebensmittel')), etwa(7200, 6950, 7200, 250));
      }
      expect(mit.ersteAenderung, tag(2027, 1, 1));
      expect(ohne.ersteAenderung, isNull);
    });

    test('2026 mit der ersten Budgetänderung im November', () {
      final jahr = berechneBudgetjahr(
        jahr: 2026,
        stichtag: tag(2027, 3, 15),
        kategorien: liste,
        verlaeufe: verlaeufe,
        istAusgaben: ist(2026, {
          'Lebensmittel': 7344.20,
          'Drogerie': 921.60,
          'Energie': 2160,
          'Mobilität': 2874.90,
          'Freizeit': 1512,
          'Geschenke': 310,
          'Kreditraten': 3720,
        }),
      );
      expect(jahr.bisMonat, 12);
      expect(werte(zeile(jahr, 'Lebensmittel')), etwa(7200, 7344.20, 7200, -144.20));
      expect(werte(zeile(jahr, 'Drogerie')), etwa(960, 921.60, 960, 38.40));
      expect(werte(zeile(jahr, 'Energie')), etwa(2160, 2160, 2160, 0));
      expect(werte(zeile(jahr, 'Mobilität')), etwa(3000, 2874.90, 3000, 125.10));
      expect(werte(zeile(jahr, 'Freizeit')), etwa(1800, 1512, 1800, 288));
      expect(werte(zeile(jahr, 'Geschenke')), etwa(240, 310, 240, -70));
      expect(werte(zeile(jahr, 'Kreditraten')), etwa(3720, 3720, 3720, 0));
      expect(werte(jahr.summe), etwa(19080, 18842.70, 19080, 237.30));
    });

    test('2025 rechnet mit den Ausgangswerten, Geschenke ohne Budget', () {
      final jahr = berechneBudgetjahr(
        jahr: 2025,
        stichtag: tag(2027, 3, 15),
        kategorien: liste,
        verlaeufe: verlaeufe,
        istAusgaben: ist(2025, {
          'Lebensmittel': 7120,
          'Drogerie': 905.40,
          'Energie': 2160,
          'Mobilität': 2950.10,
          'Freizeit': 1427,
          'Geschenke': 1200,
          'Kreditraten': 1720,
        }),
      );
      expect(jahr.bisMonat, 12);
      expect(werte(zeile(jahr, 'Geschenke')), etwa(0, 1200, 0, -1200));
      expect(werte(zeile(jahr, 'Lebensmittel')), etwa(7200, 7120, 7200, 80));
      expect(werte(jahr.summe), etwa(18840, 17482.50, 18840, 1357.50));
    });

    test('2028 hat noch nicht begonnen und zeigt nur das Budget im Jahr', () {
      final jahr = berechneBudgetjahr(
        jahr: 2028,
        stichtag: tag(2027, 3, 15),
        kategorien: liste,
        verlaeufe: verlaeufe,
        istAusgaben: [(datum: tag(2028, 1, 5), kategorie: 'Lebensmittel', betrag: 99)],
      );
      expect(jahr.bisMonat, 0);
      expect(jahr.begonnen, isFalse);
      expect(werte(zeile(jahr, 'Lebensmittel')), etwa(0, 0, 7800, 7800));
      expect(werte(zeile(jahr, 'Energie')), etwa(0, 0, 2520, 2520));
      expect(werte(jahr.summe), etwa(0, 0, 19800, 19800));
    });

    test('„seit Januar“ endet je nach Stichtag im März, im Dezember oder gar nicht', () {
      int bisMonat(int jahr) => berechneBudgetjahr(
            jahr: jahr,
            stichtag: tag(2027, 3, 15),
            kategorien: liste,
            verlaeufe: verlaeufe,
            istAusgaben: const [],
          ).bisMonat;
      expect(bisMonat(2027), 3);
      expect(bisMonat(2026), 12);
      expect(bisMonat(2028), 0);
    });

    test('Reihenfolge: Liste, dann mit Budget im Jahr, dann mit Ist im Jahr, zuletzt Kreditraten',
        () {
      final jahr = berechneBudgetjahr(
        jahr: 2027,
        stichtag: tag(2027, 3, 15),
        kategorien: ['Lebensmittel', 'Drogerie'],
        verlaeufe: budgetverlaeufe(
          ausgangswerte: {'Kreditraten': 310, 'Lebensmittel': 600},
          staende: {
            'Urlaub': [stand(tag(2027, 7, 1), 100)],
            // Budget nur in einem anderen Jahr.
            'Später': [stand(tag(2028, 1, 1), 100)],
            'Früher': [stand(tag(2025, 1, 1), 90), stand(tag(2026, 1, 1), 0)],
          },
        ),
        istAusgaben: [
          (datum: tag(2027, 2, 1), kategorie: 'Kino', betrag: 12),
          (datum: tag(2027, 2, 1), kategorie: 'Drogerie', betrag: 20),
          (datum: tag(2027, 2, 3), kategorie: 'Urlaub', betrag: 30),
          // Nach dem Stichtagsmonat, aber im Kalenderjahr: die Zeile steht mit 0.
          (datum: tag(2027, 11, 1), kategorie: 'Bücher', betrag: 15),
          // In einem anderen Jahr: keine Zeile.
          (datum: tag(2026, 2, 1), kategorie: 'Garten', betrag: 40),
        ],
      );
      expect(jahr.zeilen.map((z) => z.kategorie),
          ['Lebensmittel', 'Drogerie', 'Urlaub', 'Kino', 'Bücher', 'Kreditraten']);
      expect(zeile(jahr, 'Bücher').istSeitJanuar, 0);
      expect(zeile(jahr, 'Urlaub').istSeitJanuar, closeTo(30, 0.005));
    });
  });
}
