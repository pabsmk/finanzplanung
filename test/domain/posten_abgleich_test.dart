// Abgleich der wiederkehrenden Einnahmen und Ausgaben mit dem Jahresplan
// und dem Dashboard der Original-Finanzmappe.
import 'package:finanzplanung/data/seed/listen.dart';
import 'package:finanzplanung/domain/posten/betragsaenderung.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final jahresplan = mappe.bereich('jahresplan') as Map<String, dynamic>;

  double monatlich(Map<String, dynamic> z) =>
      monatswert((z['Betrag'] as num).toDouble(), intervalle[z['Intervall']]);

  group('Jahresplan: Summe je Monat des Planjahres', () {
    for (final (tabelle, zeile) in [('tblEinnahmen', 'einnahmen'), ('tblAusgaben', 'laufendeAusgaben')]) {
      test('$tabelle ergibt die Zeile „$zeile“', () {
        final soll = (jahresplan[zeile]['monate'] as List).cast<num>();
        for (var monat = 1; monat <= 12; monat++) {
          final summe = mappe
              .zeilen(tabelle)
              .where((z) => aktivImMonat(
                    beginn: datumAus(z['Beginn']),
                    ende: datumAus(z['Ende']),
                    monat: DateTime.utc(mappe.planjahr, monat),
                  ))
              .fold<double>(0, (s, z) => s + monatlich(z));
          expect(summe, closeTo(soll[monat - 1].toDouble(), 1e-6), reason: 'Monat $monat');
        }
      });
    }
  });

  group('Dashboard: laufende Ausgaben zum Stichtag', () {
    final dashboard = mappe.bereich('dashboardKategorien') as Map<String, dynamic>;
    final aktiv = mappe.zeilen('tblAusgaben').where((z) =>
        postenstatus(beginn: datumAus(z['Beginn']), ende: datumAus(z['Ende']), tag: mappe.stichtag) ==
        Postenstatus.aktiv);

    test('Summe', () {
      final summe = aktiv.fold<double>(0, (s, z) => s + monatlich(z));
      expect(summe, closeTo((dashboard['summeAusgaben'] as num).toDouble(), 1e-6));
    });

    for (final k in (dashboard['zeilen'] as List).cast<Map<String, dynamic>>()) {
      test('Kategorie ${k['kategorie']}', () {
        final summe = aktiv
            .where((z) => z['Kategorie'] == k['kategorie'])
            .fold<double>(0, (s, z) => s + monatlich(z));
        expect(summe, closeTo((k['ausgaben'] as num).toDouble(), 1e-6));
      });
    }
  });

  group('Status eines Postens am Stichtag', () {
    final tag = DateTime.utc(2026, 12, 3);

    test('ohne Beginn und Ende ist ein Posten immer aktiv', () {
      expect(postenstatus(tag: tag), Postenstatus.aktiv);
    });

    test('Beginn und Ende zählen selbst noch mit', () {
      expect(postenstatus(beginn: tag, tag: tag), Postenstatus.aktiv);
      expect(postenstatus(ende: tag, tag: tag), Postenstatus.aktiv);
    });

    test('vor dem Beginn zukünftig, nach dem Ende beendet', () {
      expect(postenstatus(beginn: DateTime.utc(2026, 12, 4), tag: tag), Postenstatus.zukuenftig);
      expect(postenstatus(ende: DateTime.utc(2026, 12, 2), tag: tag), Postenstatus.beendet);
      // Der befristete Nebenjob der Finanzmappe endete am 30.06.2026.
      expect(postenstatus(ende: DateTime.utc(2026, 6, 30), tag: tag), Postenstatus.beendet);
    });
  });

  group('Monate eines Postens im Jahr', () {
    test('ohne Beginn und Ende zählen alle zwölf Monate', () {
      expect(monateImJahr(jahr: 2026), 12);
    });

    test('Beginn und Ende zählen mit ihrem Monat', () {
      expect(monateImJahr(beginn: DateTime.utc(2026, 3, 15), jahr: 2026), 10);
      // Der befristete Nebenjob der Finanzmappe endete am 30.06.2026.
      expect(monateImJahr(ende: DateTime.utc(2026, 6, 30), jahr: 2026), 6);
      expect(
        monateImJahr(beginn: DateTime.utc(2026, 7), ende: DateTime.utc(2026, 9, 30), jahr: 2026),
        3,
      );
    });

    test('außerhalb der Laufzeit zählt kein Monat', () {
      expect(monateImJahr(beginn: DateTime.utc(2027), jahr: 2026), 0);
      expect(monateImJahr(beginn: DateTime.utc(2027), jahr: 2027), 12);
      expect(monateImJahr(ende: DateTime.utc(2025, 12, 31), jahr: 2026), 0);
      expect(monateImJahr(ende: DateTime.utc(2025, 12, 31), jahr: 2025), 12);
    });

    test('nach einer Betragsänderung ergänzen sich beide Einträge zu zwölf Monaten', () {
      final t = teileZeitraum(ab: DateTime.utc(2026, 7, 15));
      final bisher = monateImJahr(ende: t.endeBisher, jahr: 2026);
      final neu = monateImJahr(beginn: t.beginnNeu, jahr: 2026);
      expect(bisher + neu, 12);
    });

    test('die Einnahmen der Mappe ergeben die Jahressumme des Jahresplans', () {
      final summe = mappe.zeilen('tblEinnahmen').fold<double>(
            0,
            (s, z) =>
                s +
                monatlich(z) *
                    monateImJahr(
                      beginn: datumAus(z['Beginn']),
                      ende: datumAus(z['Ende']),
                      jahr: mappe.planjahr,
                    ),
          );
      expect(summe, closeTo((jahresplan['einnahmen']['jahr'] as num).toDouble(), 1e-6));
      expect(summe, closeTo(82670.32, 1e-6));
    });
  });

  group('Betrag eines Postens im Jahr', () {
    double imJahr(
      int jahr, {
      double betrag = 600,
      int? zahlungen = 1,
      DateTime? beginn,
      DateTime? ende,
    }) =>
        betragImJahr(
          betrag: betrag,
          zahlungenProJahr: zahlungen,
          beginn: beginn,
          ende: ende,
          jahr: jahr,
        );

    test('jährlich ab dem 01.12. zählt die ganze Zahlung in jedem Jahr', () {
      final beginn = DateTime.utc(2026, 12);
      expect(imJahr(2025, beginn: beginn), 0);
      expect(imJahr(2026, beginn: beginn), 600);
      expect(imJahr(2027, beginn: beginn), 600);
    });

    test('jährlich mit Ende zählt die Zahlung nur, wenn ihr Termin nicht danach liegt', () {
      final beginn = DateTime.utc(2025, 10, 15);
      // Termine am 15.10.: Endet der Posten vorher, fällt 2026 keine Zahlung an.
      expect(imJahr(2026, beginn: beginn, ende: DateTime.utc(2026, 9, 30)), 0);
      expect(imJahr(2026, beginn: beginn, ende: DateTime.utc(2026, 10, 15)), 600);
      expect(imJahr(2026, beginn: beginn, ende: DateTime.utc(2026, 11, 30)), 600);
      expect(imJahr(2027, beginn: beginn, ende: DateTime.utc(2026, 11, 30)), 0);
    });

    test('vierteljährlich ab November: eine Zahlung im ersten Jahr, vier im nächsten', () {
      final beginn = DateTime.utc(2026, 11, 30);
      expect(imJahr(2026, betrag: 150, zahlungen: 4, beginn: beginn), 150);
      // 28.02. ist nur der Termin im kurzen Monat; danach wieder der 30.
      expect(imJahr(2027, betrag: 150, zahlungen: 4, beginn: beginn), 600);
      expect(
        imJahr(2027, betrag: 150, zahlungen: 4, beginn: beginn, ende: DateTime.utc(2027, 5, 30)),
        300,
      );
      // Der Mai-Termin ist der 30., nicht der 28. – endet der Posten am 29.05.,
      // fällt er weg.
      expect(
        imJahr(2027, betrag: 150, zahlungen: 4, beginn: beginn, ende: DateTime.utc(2027, 5, 29)),
        150,
      );
    });

    test('halbjährlich zählt die Termine im Abstand von sechs Monaten', () {
      final beginn = DateTime.utc(2026, 8);
      expect(imJahr(2026, betrag: 300, zahlungen: 2, beginn: beginn), 300);
      expect(imJahr(2027, betrag: 300, zahlungen: 2, beginn: beginn), 600);
      expect(
        imJahr(2027, betrag: 300, zahlungen: 2, beginn: beginn, ende: DateTime.utc(2027, 7, 31)),
        300,
      );
    });

    test('ohne Beginn zählt der Posten nach Monaten, ganzjährig mit dem vollen Jahreswert', () {
      expect(imJahr(2026), 600);
      expect(imJahr(2026, betrag: 150, zahlungen: 4), 600);
      // Mit Ende im Jahr: wann gezahlt wird, ist ohne Beginn unbekannt – drei
      // von zwölf Monaten.
      expect(imJahr(2026, ende: DateTime.utc(2026, 3, 31)), 150);
      expect(imJahr(2027, ende: DateTime.utc(2026, 3, 31)), 0);
      // 320 € jährlich, Ende 30.09.: neun Monate zu 26,67 €.
      expect(imJahr(2026, betrag: 320, ende: DateTime.utc(2026, 9, 30)), closeTo(240, 1e-9));
    });

    test('monatlich zählt wie bisher je Monat, in dem der Posten läuft', () {
      expect(imJahr(2026, betrag: 50, zahlungen: 12, beginn: DateTime.utc(2026, 12)), 50);
      expect(imJahr(2026, betrag: 50, zahlungen: 12, ende: DateTime.utc(2026, 9, 30)), 450);
      expect(imJahr(2026, betrag: 50, zahlungen: 12), 600);
    });

    test('ein Intervall ohne ganze Monate zählt wie bisher je Monat', () {
      // 52 Zahlungen im Jahr: Monatswert 52 × 12 / 12 = 52 € je Monat.
      expect(imJahr(2026, betrag: 12, zahlungen: 52, beginn: DateTime.utc(2026, 11)), 104);
      // Fünf Zahlungen im Jahr gehen nicht in ganzen Monaten auf.
      expect(imJahr(2026, betrag: 120, zahlungen: 5, beginn: DateTime.utc(2026, 12)), 50);
      // Ein unbekanntes Intervall ergibt wie der Monatswert nichts.
      expect(imJahr(2026, zahlungen: null), 0);
    });
  });

  group('Betrag im Jahr nach „Betrag ändern ab …“', () {
    Zahlungsposten posten(
      double betrag, {
      String bezeichnung = 'Zinsen',
      String intervall = 'jährlich',
      DateTime? beginn,
      DateTime? ende,
    }) =>
        (
          posten: null,
          bezeichnung: bezeichnung,
          intervall: intervall,
          zahlungenProJahr: intervalle[intervall],
          betrag: betrag,
          beginn: beginn,
          ende: ende,
        );
    void gleich(List<Zahlungsposten> liste, int jahr, List<double> soll) => expect(
          betraegeImJahr(liste, jahr: jahr),
          [for (final s in soll) closeTo(s, 1e-9)],
          reason: 'Jahr $jahr',
        );
    // „Betrag ändern ab 01.03.2026“: Der bisherige Eintrag endet am 28.02.
    final maerz = teileZeitraum(ab: DateTime.utc(2026, 3));

    test('600 € jährlich ab 01.12.2026 zählen 2026 ganz', () {
      gleich([posten(600, beginn: DateTime.utc(2026, 12))], 2026, [600]);
    });

    test('ohne Beginn auf 400 € geändert: beide Glieder nach Monaten', () {
      final kette = [
        posten(320, ende: maerz.endeBisher),
        posten(400, beginn: maerz.beginnNeu),
      ];
      gleich(kette, 2025, [320, 0]);
      // 2/12 × 320 + 10/12 × 400 = 53,33 + 333,33 = 386,67 €.
      gleich(kette, 2026, [320 * 2 / 12, 400 * 10 / 12]);
      expect(betraegeImJahr(kette, jahr: 2026).reduce((a, b) => a + b), closeTo(386.67, 0.005));
      gleich(kette, 2027, [0, 400]);
    });

    test('mit Beginn 01.12.2024 auf 400 € geändert: Termin bleibt der 01.12.', () {
      final kette = [
        posten(320, beginn: DateTime.utc(2024, 12), ende: maerz.endeBisher),
        posten(400, beginn: maerz.beginnNeu),
      ];
      gleich(kette, 2024, [320, 0]);
      gleich(kette, 2025, [320, 0]);
      // Termin 01.12.2026 – der 01.03. ist kein Zahltermin.
      gleich(kette, 2026, [0, 400]);
      gleich(kette, 2027, [0, 400]);
    });

    test('320 € jährlich ohne Beginn mit Ende 30.09.2026 zählen 240 €', () {
      gleich([posten(320, ende: DateTime.utc(2026, 9, 30))], 2026, [240]);
    });

    // Vierteljährlich ab 15.01.2026, ab Mai 120 €, ab September 150 €:
    // Termine 15.01., 15.04., 15.07. und 15.10.
    final dreiGlieder = [
      posten(
        100,
        intervall: 'vierteljährlich',
        beginn: DateTime.utc(2026, 1, 15),
        ende: DateTime.utc(2026, 4, 30),
      ),
      posten(
        120,
        intervall: 'vierteljährlich',
        beginn: DateTime.utc(2026, 5),
        ende: DateTime.utc(2026, 8, 31),
      ),
      posten(150, intervall: 'vierteljährlich', beginn: DateTime.utc(2026, 9)),
    ];

    test('eine Kette mit drei Gliedern zahlt im Rhythmus des ersten', () {
      // Jedes Glied für sich hätte 200 + 240 + 300 € ergeben.
      gleich(dreiGlieder, 2026, [200, 120, 150]);
      gleich(dreiGlieder, 2027, [0, 0, 600]);
    });

    test('die Termine einer Kette rechnen vom ersten Beginn, auch am Monatsende', () {
      // Termine 31.01., 30.04., 31.07., 31.10. – schrittweise gerechnet wären
      // es 30.07. und 30.10., und der letzte fiele noch vor das Ende.
      final kette = [
        posten(
          150,
          intervall: 'vierteljährlich',
          beginn: DateTime.utc(2026, 1, 31),
          ende: DateTime.utc(2026, 5, 31),
        ),
        posten(
          180,
          intervall: 'vierteljährlich',
          beginn: DateTime.utc(2026, 6),
          ende: DateTime.utc(2026, 10, 30),
        ),
      ];
      gleich(kette, 2026, [300, 180]);
    });

    test('verschiedene Intervalle oder Bezeichnungen bilden keine Kette', () {
      gleich([
        posten(600, beginn: DateTime.utc(2025, 12), ende: maerz.endeBisher),
        posten(300, intervall: 'halbjährlich', beginn: maerz.beginnNeu),
      ], 2026, [0, 600]);
      gleich([
        posten(320, ende: maerz.endeBisher),
        posten(400, bezeichnung: 'Festgeld', beginn: maerz.beginnNeu),
      ], 2026, [320 * 2 / 12, 400]);
    });

    test('beginnt der Nachfolger zwei Tage nach dem Ende, ist es keine Kette', () {
      gleich([
        posten(600, ende: maerz.endeBisher),
        posten(600, beginn: DateTime.utc(2026, 3, 2)),
      ], 2026, [100, 600]);
      // Zum Vergleich mit Beginn am Folgetag: 10 von 12 Monaten.
      gleich([
        posten(600, ende: maerz.endeBisher),
        posten(600, beginn: maerz.beginnNeu),
      ], 2026, [100, 500]);
    });

    test('bei zwei möglichen Nachfolgern oder Vorgängern zählt jeder für sich', () {
      gleich([
        posten(600, ende: maerz.endeBisher),
        posten(400, beginn: maerz.beginnNeu),
        posten(500, beginn: maerz.beginnNeu),
      ], 2026, [100, 400, 500]);
      gleich([
        posten(600, ende: maerz.endeBisher),
        posten(300, ende: maerz.endeBisher),
        posten(400, beginn: maerz.beginnNeu),
      ], 2026, [100, 50, 400]);
    });

    test('die Reihenfolge der Liste ändert nichts', () {
      const soll = [200.0, 120.0, 150.0];
      for (final folge in [
        [0, 1, 2],
        [0, 2, 1],
        [1, 0, 2],
        [1, 2, 0],
        [2, 0, 1],
        [2, 1, 0],
      ]) {
        gleich([for (final i in folge) dreiGlieder[i]], 2026, [for (final i in folge) soll[i]]);
      }
    });

    test('eine monatliche Kette zählt wie bisher je Monat', () {
      final kette = [
        posten(
          50,
          intervall: 'monatlich',
          beginn: DateTime.utc(2026, 1, 15),
          ende: DateTime.utc(2026, 4, 30),
        ),
        posten(60, intervall: 'monatlich', beginn: DateTime.utc(2026, 5)),
      ];
      gleich(kette, 2026, [200, 480]);
      gleich(kette, 2026, [
        for (final p in kette)
          betragImJahr(
            betrag: p.betrag,
            zahlungenProJahr: p.zahlungenProJahr,
            beginn: p.beginn,
            ende: p.ende,
            jahr: 2026,
          ),
      ]);
    });

    test('endet das letzte Glied vor dem Zahltermin, zählt nichts mehr', () {
      final bisher = posten(500, beginn: DateTime.utc(2025, 7), ende: DateTime.utc(2025, 12, 31));
      final neu = DateTime.utc(2026);
      gleich([bisher, posten(600, beginn: neu, ende: DateTime.utc(2026, 6, 30))], 2025, [500, 0]);
      // Termin 01.07.2026 – einen Tag nach dem Ende.
      gleich([bisher, posten(600, beginn: neu, ende: DateTime.utc(2026, 6, 30))], 2026, [0, 0]);
      // Ein Termin genau am Ende-Tag zählt mit.
      gleich([bisher, posten(600, beginn: neu, ende: DateTime.utc(2026, 7))], 2026, [0, 600]);
    });

    test('ein einzelner Posten ergibt dasselbe wie betragImJahr', () {
      for (final p in [
        posten(600, beginn: DateTime.utc(2026, 12)),
        posten(600, beginn: DateTime.utc(2025, 10, 15), ende: DateTime.utc(2026, 9, 30)),
        posten(150, intervall: 'vierteljährlich', beginn: DateTime.utc(2026, 11, 30)),
        posten(320, ende: DateTime.utc(2026, 9, 30)),
        posten(320),
        posten(50, intervall: 'monatlich', beginn: DateTime.utc(2026, 12)),
      ]) {
        for (final jahr in [2025, 2026, 2027]) {
          expect(
            betraegeImJahr([p], jahr: jahr).single,
            betragImJahr(
              betrag: p.betrag,
              zahlungenProJahr: p.zahlungenProJahr,
              beginn: p.beginn,
              ende: p.ende,
              jahr: jahr,
            ),
          );
        }
      }
    });
  });
}
