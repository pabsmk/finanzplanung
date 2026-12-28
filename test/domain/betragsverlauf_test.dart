import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/domain/posten/betragsaenderung.dart';
import 'package:finanzplanung/domain/posten/betragsverlauf.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Stand<double> stand(DateTime ab, double wert) => Stand(gueltigAb: ab, wert: wert);

/// Die Glieder, die das frühere Teilen eines Postens am Monat von [ab]
/// erzeugt hat.
List<Postenabschnitt> geteilt({
  required double betrag,
  required double neu,
  required int n,
  DateTime? beginn,
  DateTime? ende,
  required DateTime ab,
}) {
  final t = teileZeitraum(ende: ende, ab: ab);
  return [
    (beginn: beginn, ende: t.endeBisher, betrag: betrag, monatlich: monatswert(betrag, n)),
    (beginn: t.beginnNeu, ende: t.endeNeu, betrag: neu, monatlich: monatswert(neu, n)),
  ];
}

List<Zahlungsposten> glieder(
  String bezeichnung,
  String intervall,
  int n,
  Iterable<Postenabschnitt> abschnitte, {
  int? posten,
}) =>
    [
      for (final a in abschnitte)
        (
          posten: posten,
          bezeichnung: bezeichnung,
          intervall: intervall,
          zahlungenProJahr: n,
          betrag: a.betrag,
          beginn: a.beginn,
          ende: a.ende,
        ),
    ];

/// Wie die Steuer erkennt, ob nur ein Teil eines Jahreswerts anfällt.
bool anteilig(List<Postenabschnitt> abschnitte, List<double> imJahr, int jahr) => [
      for (final (i, a) in abschnitte.indexed)
        monateImJahr(beginn: a.beginn, ende: a.ende, jahr: jahr) > 0 &&
            (imJahr[i] - a.monatlich * 12).abs() > 0.005,
    ].any((abweichend) => abweichend);

double summe(Iterable<double> werte) => werte.fold(0, (s, w) => s + w);

void main() {
  group('ohne Stände', () {
    test('gibt es genau einen Abschnitt mit denselben Datumswerten wie der Posten', () {
      final beginn = DateTime(2025, 3, 15, 10, 30);
      final ende = DateTime(2027, 9, 30);
      final verlauf = Betragsverlauf(
        betrag: 300,
        zahlungenProJahr: 4,
        beginn: beginn,
        ende: ende,
      );
      final a = verlauf.abschnitte.single;
      expect(a, (beginn: beginn, ende: ende, betrag: 300.0, monatlich: monatswert(300, 4)));
      expect(identical(a.beginn, beginn), isTrue);
      expect(identical(a.ende, ende), isTrue);
      expect(verlauf.staende, isEmpty);
      expect(verlauf.ruhend, isEmpty);
      expect(verlauf.naechsterNach(tag(2020, 1, 1)), isNull);
    });

    test('auch ohne Beginn und Ende und mit unbekanntem Intervall', () {
      final verlauf = Betragsverlauf(betrag: 80, zahlungenProJahr: null);
      expect(verlauf.abschnitte, [(beginn: null, ende: null, betrag: 80.0, monatlich: 0.0)]);
      expect(verlauf.betragAm(tag(2026, 12, 3)), 80);
      expect(verlauf.monatlichAm(tag(2026, 12, 3)), 0);
    });
  });

  group('mit Stand rechnet jeder Leser wie mit den geteilten Einträgen', () {
    final beginn = tag(2025, 3, 1);
    final ende = tag(2027, 9, 30);
    final verlauf = Betragsverlauf(
      betrag: 1000,
      zahlungenProJahr: 12,
      beginn: beginn,
      ende: ende,
      staende: [stand(tag(2026, 7, 1), 1100)],
    );
    final alt = geteilt(betrag: 1000, neu: 1100, n: 12, beginn: beginn, ende: ende,
        ab: tag(2026, 7, 1));

    test('die Abschnitte haben genau die Form der Glieder', () {
      expect(verlauf.abschnitte, alt);
    });

    test('Jahresplan 2025 bis 2027', () {
      List<PlanPosten> plan(List<Postenabschnitt> abschnitte) => [
            for (final a in abschnitte) (monatlich: a.monatlich, beginn: a.beginn, ende: a.ende),
          ];
      for (final jahr in [2025, 2026, 2027]) {
        final neu = berechneJahresplan(
          planjahr: jahr,
          anfangssaldo: 0,
          einnahmen: plan(verlauf.abschnitte),
          ausgaben: plan(verlauf.abschnitte),
        );
        final vorher = berechneJahresplan(
          planjahr: jahr,
          anfangssaldo: 0,
          einnahmen: plan(alt),
          ausgaben: plan(alt),
        );
        for (var m = 0; m < 12; m++) {
          expect(neu.monate[m].einnahmen, vorher.monate[m].einnahmen, reason: '$jahr/${m + 1}');
          expect(neu.monate[m].laufendeAusgaben, vorher.monate[m].laufendeAusgaben);
        }
      }
      final plan2026 = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        einnahmen: plan(verlauf.abschnitte),
      );
      expect(plan2026.monate[5].einnahmen, closeTo(1000, 0.001));
      expect(plan2026.monate[6].einnahmen, closeTo(1100, 0.001));
    });

    test('Budget in jedem Monat 2026', () {
      Budgetvergleich budget(List<Postenabschnitt> abschnitte, int monat) => berechneBudget(
            monat: tag(2026, monat, 1),
            kategorien: const ['Wohnen'],
            budgets: const {},
            ausgaben: [
              for (final a in abschnitte)
                (kategorie: 'Wohnen', monatlich: a.monatlich, beginn: a.beginn, ende: a.ende),
            ],
          );
      for (var m = 1; m <= 12; m++) {
        expect(budget(verlauf.abschnitte, m).zeilen.first.plan,
            budget(alt, m).zeilen.first.plan, reason: 'Monat $m');
        expect(budget(verlauf.abschnitte, m).zeilen.first.plan,
            closeTo(m < 7 ? 1000 : 1100, 0.001));
      }
    });

    test('Beträge im Jahr eines jährlichen Postens', () {
      final zinsen = Betragsverlauf(
        betrag: 300,
        zahlungenProJahr: 1,
        beginn: tag(2024, 3, 1),
        staende: [stand(tag(2026, 7, 1), 360)],
      );
      final zinsenAlt =
          geteilt(betrag: 300, neu: 360, n: 1, beginn: tag(2024, 3, 1), ab: tag(2026, 7, 1));
      expect(zinsen.abschnitte, zinsenAlt);
      for (final jahr in [2024, 2025, 2026, 2027, 2028]) {
        expect(
          betraegeImJahr(glieder('Zinsen', 'jährlich', 1, zinsen.abschnitte), jahr: jahr),
          betraegeImJahr(glieder('Zinsen', 'jährlich', 1, zinsenAlt), jahr: jahr),
          reason: '$jahr',
        );
      }
      final imJahr2027 =
          betraegeImJahr(glieder('Zinsen', 'jährlich', 1, zinsen.abschnitte), jahr: 2027);
      expect(summe(imJahr2027), closeTo(360, 0.001));
    });

    void jederMonatGenauEinmal(Betragsverlauf v, {required int bisMonat}) {
      for (var m = 1; m <= 12; m++) {
        final aktiv = v.abschnitte
            .where((a) => aktivImMonat(beginn: a.beginn, ende: a.ende, monat: tag(2026, m, 1)))
            .length;
        expect(aktiv, m <= bisMonat ? 1 : 0, reason: 'Monat $m');
      }
    }

    test('ein Stand genau am Ende zählt seinen Monat genau einmal', () {
      final v = Betragsverlauf(
        betrag: 50,
        zahlungenProJahr: 12,
        beginn: tag(2026, 1, 1),
        ende: tag(2026, 7, 1),
        staende: [stand(tag(2026, 7, 1), 60)],
      );
      expect(
        v.abschnitte,
        geteilt(betrag: 50, neu: 60, n: 12, beginn: tag(2026, 1, 1), ende: tag(2026, 7, 1),
            ab: tag(2026, 7, 1)),
      );
      expect(v.abschnitte.last, (beginn: tag(2026, 7, 1), ende: tag(2026, 7, 1), betrag: 60.0,
          monatlich: 60.0));
      jederMonatGenauEinmal(v, bisMonat: 7);
    });

    test('ein Ende im Monat eines Stands zählt den Monat genau einmal', () {
      final v = Betragsverlauf(
        betrag: 50,
        zahlungenProJahr: 12,
        beginn: tag(2026, 1, 1),
        ende: tag(2026, 7, 15),
        staende: [stand(tag(2026, 7, 1), 60)],
      );
      expect(
        v.abschnitte,
        geteilt(betrag: 50, neu: 60, n: 12, beginn: tag(2026, 1, 1), ende: tag(2026, 7, 15),
            ab: tag(2026, 7, 1)),
      );
      jederMonatGenauEinmal(v, bisMonat: 7);
    });
  });

  group('früher geteilte Einträge verketten mit den Abschnitten', () {
    // Zwei jährliche Einträge „Zinsen“, die das frühere Teilen erzeugt hat.
    final a = (beginn: tag(2024, 12, 1), ende: tag(2025, 5, 31), betrag: 100.0);
    final b = (beginn: tag(2025, 6, 1), ende: tag(2026, 10, 31), betrag: 120.0);

    Betragsverlauf verlauf(
      ({DateTime beginn, DateTime ende, double betrag}) p, [
      List<Stand<double>> staende = const [],
    ]) =>
        Betragsverlauf(
          betrag: p.betrag,
          zahlungenProJahr: 1,
          beginn: p.beginn,
          ende: p.ende,
          staende: staende,
        );

    double imJahr(List<Postenabschnitt> abschnitte, int jahr) =>
        summe(betraegeImJahr(glieder('Zinsen', 'jährlich', 1, abschnitte), jahr: jahr));

    test('ein Stand am letzten Glied', () {
      final abschnitte = [
        ...verlauf(a).abschnitte,
        ...verlauf(b, [stand(tag(2026, 3, 1), 150)]).abschnitte,
      ];
      expect(abschnitte, hasLength(3));
      expect(imJahr(abschnitte, 2024), closeTo(100, 0.001));
      expect(imJahr(abschnitte, 2025), closeTo(120, 0.001));
      // Der Termin 01.12.2026 liegt nach dem Ende der Kette.
      expect(imJahr(abschnitte, 2026), closeTo(0, 0.001));
    });

    test('ein Stand am ersten Glied', () {
      final abschnitte = [
        ...verlauf(a, [stand(tag(2025, 3, 1), 110)]).abschnitte,
        ...verlauf(b).abschnitte,
      ];
      expect(abschnitte, hasLength(3));
      expect(imJahr(abschnitte, 2024), closeTo(100, 0.001));
      // Am 01.12.2025 zahlt das letzte Glied; der Stand am 01.03.2025 ist
      // kein Zahltermin.
      expect(imJahr(abschnitte, 2025), closeTo(120, 0.001));
    });
  });

  group('zwei gleichnamige Einnahmen', () {
    List<double> rechne(
      String intervall,
      int n, {
      required bool zweite,
      (int?, int?) nummern = (1, 2),
    }) {
      final erste = Betragsverlauf(
        betrag: 320,
        zahlungenProJahr: n,
        staende: [stand(tag(2026, 3, 1), 400)],
      ).abschnitte;
      final andere = Betragsverlauf(
        betrag: 120,
        zahlungenProJahr: n,
        ende: tag(2026, 2, 28),
      ).abschnitte;
      final werte = betraegeImJahr([
        ...glieder('Zinsen', intervall, n, erste, posten: nummern.$1),
        if (zweite) ...glieder('Zinsen', intervall, n, andere, posten: nummern.$2),
      ], jahr: 2026);
      return [
        summe(werte.take(erste.length)),
        if (zweite) summe(werte.skip(erste.length)),
      ];
    }

    test('jährlich zählt jede wie allein: Ihre Abschnitte hängen über die Nummer zusammen', () {
      expect(rechne('jährlich', 1, zweite: false).single, closeTo(386.67, 0.005));
      // 2/12 × 320 € + 10/12 × 400 € und 2/12 × 120 €.
      final beide = rechne('jährlich', 1, zweite: true);
      expect(beide[0], closeTo(386.67, 0.005));
      expect(beide[1], closeTo(20, 0.005));
    });

    test('jährlich ohne Nummern reißt die Kette, und jede Seite zählt für sich', () {
      final beide = rechne('jährlich', 1, zweite: true, nummern: (null, null));
      expect(beide[0], closeTo(453.33, 0.005));
      expect(beide[1], closeTo(20, 0.005));
    });

    test('monatlich ohne Unterschied', () {
      final allein = rechne('monatlich', 12, zweite: false).single;
      final beide = rechne('monatlich', 12, zweite: true);
      expect(allein, closeTo(2 * 320 + 10 * 400, 0.001));
      expect(beide[0], closeTo(allein, 0.001));
      expect(beide[1], closeTo(240, 0.001));
    });
  });

  group('Werte an einem Tag', () {
    final verlauf = Betragsverlauf(
      betrag: 100,
      zahlungenProJahr: 4,
      beginn: tag(2026, 1, 1),
      ende: tag(2026, 12, 31),
      staende: [
        // Am Beginn: ruht.
        stand(tag(2026, 1, 1), 90),
        stand(tag(2026, 7, 1), 120),
        // Nach dem Ende: ruht.
        stand(tag(2027, 3, 1), 150),
      ],
    );

    test('der nächste Stand zählt nur wirksame', () {
      expect(verlauf.naechsterNach(tag(2025, 6, 1)), stand(tag(2026, 7, 1), 120));
      expect(verlauf.naechsterNach(tag(2026, 3, 15)), stand(tag(2026, 7, 1), 120));
      expect(verlauf.naechsterNach(tag(2026, 7, 1)), isNull);
      expect(verlauf.naechsterNach(tag(2026, 12, 31)), isNull);
      expect(verlauf.staende, hasLength(3));
      expect(verlauf.ruhend, [stand(tag(2026, 1, 1), 90), stand(tag(2027, 3, 1), 150)]);
    });

    test('vor dem Beginn der Ausgangswert, nach dem Ende der letzte, sonst der geltende', () {
      expect(verlauf.betragAm(tag(2025, 12, 31)), 100);
      expect(verlauf.betragAm(tag(2026, 6, 30)), 100);
      expect(verlauf.betragAm(tag(2026, 7, 1)), 120);
      expect(verlauf.betragAm(tag(2027, 6, 1)), 120);
      expect(verlauf.monatlichAm(tag(2025, 12, 31)), closeTo(100 * 4 / 12, 1e-9));
      expect(verlauf.monatlichAm(tag(2026, 8, 1)), closeTo(40, 1e-9));
      expect(verlauf.monatlichAm(tag(2027, 6, 1)), closeTo(40, 1e-9));
    });

    test('der Abschnitt an einem Tag; außerhalb der Laufzeit keiner', () {
      expect(verlauf.abschnittAm(tag(2025, 12, 31)), isNull);
      expect(verlauf.abschnittAm(tag(2027, 1, 1)), isNull);
      final erster = verlauf.abschnittAm(tag(2026, 3, 1))!;
      expect(erster.beginn, tag(2026, 1, 1));
      expect(erster.ende, tag(2026, 6, 30));
      expect(erster.betrag, 100);
      expect(erster.monatlich, closeTo(100 / 3, 1e-9));
      final zweiter = verlauf.abschnittAm(tag(2026, 7, 1))!;
      expect(zweiter.beginn, tag(2026, 7, 1));
      expect(zweiter.ende, tag(2026, 12, 31));
      expect(zweiter.betrag, 120);
    });
  });

  test('nur der Teil eines Jahreswerts, der im Jahr anfällt', () {
    final abschnitte = Betragsverlauf(
      betrag: 320,
      zahlungenProJahr: 1,
      staende: [stand(tag(2026, 3, 1), 400)],
    ).abschnitte;
    final im2026 = betraegeImJahr(glieder('Tagesgeld-Zinsen', 'jährlich', 1, abschnitte),
        jahr: 2026);
    final im2027 = betraegeImJahr(glieder('Tagesgeld-Zinsen', 'jährlich', 1, abschnitte),
        jahr: 2027);
    expect(summe(im2026), closeTo(386.67, 0.005));
    expect(anteilig(abschnitte, im2026, 2026), isTrue);
    expect(summe(im2027), closeTo(400, 0.001));
    expect(anteilig(abschnitte, im2027, 2027), isFalse);
  });
}
