// Kontostand des Jahresplans über alle Konten: geplante Ausgaben mit Zielkonto.
import 'package:finanzplanung/domain/jahresplan/eigene_konten.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

/// Vergleicht zwei Beträge bis aufs letzte Bit: `==` hält −0,0 und 0,0 für
/// gleich, `identical` unterscheidet sie.
void erwarteBitgleich(double? ist, double? soll, String grund) {
  expect(ist, soll, reason: grund);
  expect(identical(ist, soll), isTrue, reason: '$grund: $ist und $soll sind nicht bitgleich');
}

/// Der Kontostand jedes Monats auf dem Rechenweg ohne eigene Konten:
/// Einnahmen minus Ausgaben plus Abrechnungen, in dieser Reihenfolge.
List<double> kontostandOhneEigeneKonten(Jahresplan plan) {
  var kontostand = plan.anfangssaldo;
  return [
    for (final m in plan.monate) kontostand += m.einnahmen - m.ausgabenGesamt + m.abrechnungen,
  ];
}

/// Vergleicht zwei Pläne Feld für Feld mit `==` – bis aufs letzte Bit.
void erwarteGleich(Jahresplan ist, Jahresplan soll) {
  expect(ist.jahr, soll.jahr);
  erwarteBitgleich(ist.anfangssaldo, soll.anfangssaldo, 'Anfangssaldo');
  expect(ist.monate.length, soll.monate.length);
  for (var i = 0; i < soll.monate.length; i++) {
    final a = ist.monate[i];
    final b = soll.monate[i];
    final grund = 'Monat ${i + 1}';
    expect(a.monat, b.monat, reason: grund);
    expect(a.einnahmen, b.einnahmen, reason: grund);
    expect(a.laufendeAusgaben, b.laufendeAusgaben, reason: grund);
    expect(a.vertraege, b.vertraege, reason: grund);
    expect(a.kreditraten, b.kreditraten, reason: grund);
    expect(a.abrechnungen, b.abrechnungen, reason: grund);
    expect(a.aufEigeneKonten, b.aufEigeneKonten, reason: grund);
    erwarteBitgleich(a.kontostand, b.kontostand, grund);
    expect(a.istEinnahmen, b.istEinnahmen, reason: grund);
    expect(a.istAusgaben, b.istAusgaben, reason: grund);
    expect(a.abweichungEinnahmen, b.abweichungEinnahmen, reason: grund);
    expect(a.abweichungAusgaben, b.abweichungAusgaben, reason: grund);
    expect(a.ausgabenGesamt, b.ausgabenGesamt, reason: grund);
    expect(a.saldo, b.saldo, reason: grund);
    expect(a.istSaldo, b.istSaldo, reason: grund);
  }
  erwarteBitgleich(ist.kontostandJahresende, soll.kontostandJahresende, 'Jahresende');
  expect(ist.sparquote, soll.sparquote);
  expect(ist.abweichungEinnahmen, soll.abweichungEinnahmen);
  expect(ist.abweichungAusgaben, soll.abweichungAusgaben);
}

// Der Haushalt aus dem Beispiel: Konten zum 01.01.2027 – Giro 2.000,
// Haushaltskonto 500, Visa −300, Tagesgeld 10.000. Der Anfangssaldo ist noch
// der alte des Girokontos.
const giroId = 1;
const haushaltskontoId = 2;
const visaId = 3;
const tagesgeldId = 4;

List<Planzielkonto> konten({
  DateTime? tagesgeldAb,
  DateTime? tagesgeldZu,
  bool tagesgeldOhneAnfang = false,
}) =>
    [
      (id: giroId, anfang: (stand: 2000.0, am: tag(2027, 1, 1)), geschlossenAm: null),
      (id: haushaltskontoId, anfang: (stand: 500.0, am: tag(2027, 1, 1)), geschlossenAm: null),
      (id: visaId, anfang: (stand: -300.0, am: tag(2027, 1, 1)), geschlossenAm: null),
      (
        id: tagesgeldId,
        anfang: tagesgeldOhneAnfang ? null : (stand: 10000.0, am: tagesgeldAb ?? tag(2027, 1, 1)),
        geschlossenAm: tagesgeldZu,
      ),
    ];

const einnahmen = <PlanPosten>[(monatlich: 4000, beginn: null, ende: null)];
const sparrate = (monatlich: 300.0, beginn: null, ende: null);
const ausgaben = <PlanPosten>[
  (monatlich: 1200, beginn: null, ende: null), // Miete
  (monatlich: 700, beginn: null, ende: null), // Lebensmittel
  (monatlich: 500, beginn: null, ende: null), // Sonstiges
  sparrate,
];

/// Der Plan 2027 mit der Sparrate auf [zielkontoId] bei den Konten [k].
Jahresplan plan2027({int? zielkontoId = tagesgeldId, List<Planzielkonto>? k}) =>
    berechneJahresplan(
      planjahr: 2027,
      anfangssaldo: 2000,
      einnahmen: einnahmen,
      ausgaben: ausgaben,
      aufEigeneKonten: abschnitteAufEigeneKonten(
        posten: [
          (zielkontoId: zielkontoId, abschnitte: const [sparrate]),
          for (final p in ausgaben.take(3)) (zielkontoId: null, abschnitte: [p]),
        ],
        konten: k ?? konten(),
      ),
    );

final ohneZielkonto = berechneJahresplan(
  planjahr: 2027,
  anfangssaldo: 2000,
  einnahmen: einnahmen,
  ausgaben: ausgaben,
);

void main() {
  group('ohne Zielkonto bitgenau wie bisher', () {
    // Krumme Beträge, Abrechnungen, Kredite, Verträge und Ist, damit jede
    // Umstellung des Rechenwegs in den letzten Bits auffiele.
    final eingaben = (
      einnahmen: <PlanPosten>[
        (monatlich: 3123.37, beginn: null, ende: null),
        (monatlich: 451.1, beginn: null, ende: tag(2026, 6, 30)),
      ],
      ausgaben: <PlanPosten>[
        (monatlich: 1210.07, beginn: null, ende: null),
        (monatlich: 0.1, beginn: tag(2026, 3, 1), ende: null),
        (monatlich: 0.2, beginn: null, ende: tag(2026, 9, 30)),
      ],
      vertraege: <PlanVertrag>[
        (monatlich: 49.99, beginn: tag(2026, 4, 1), ende: null),
        (monatlich: 17.333333333333332, beginn: null, ende: null),
      ],
      kredite: <PlanKredit>[
        (monatsrate: 312.45, ersteRate: tag(2024, 1, 1), letzteRate: tag(2026, 5, 31)),
      ],
      abrechnungen: <Abrechnung>[
        (faelligAm: tag(2026, 3, 15), betrag: 180.3, beruecksichtigen: true),
        (faelligAm: tag(2026, 11, 14), betrag: -242.17, beruecksichtigen: true),
        (faelligAm: tag(2026, 2, 10), betrag: -35, beruecksichtigen: false),
      ],
    );
    final buchungen = <({DateTime datum, bool einnahme, double betrag})>[
      (datum: tag(2026, 1, 3), einnahme: true, betrag: 3100.01),
      (datum: tag(2026, 1, 20), einnahme: false, betrag: 1333.33),
      (datum: tag(2026, 2, 5), einnahme: false, betrag: 0.3),
      (datum: tag(2026, 7, 31), einnahme: true, betrag: 451.1),
    ];
    final zahlungen = <Zahlung>[
      (datum: tag(2026, 2, 1), betrag: 49.99),
      (datum: tag(2026, 8, 1), betrag: 312.45),
    ];

    Jahresplan rechne({Iterable<PlanPosten>? aufEigeneKonten}) => aufEigeneKonten == null
        ? berechneJahresplan(
            planjahr: 2026,
            anfangssaldo: 1234.56,
            einnahmen: eingaben.einnahmen,
            ausgaben: eingaben.ausgaben,
            vertraege: eingaben.vertraege,
            kredite: eingaben.kredite,
            abrechnungen: eingaben.abrechnungen,
            buchungen: buchungen,
            zahlungen: zahlungen,
          )
        : berechneJahresplan(
            planjahr: 2026,
            anfangssaldo: 1234.56,
            einnahmen: eingaben.einnahmen,
            ausgaben: eingaben.ausgaben,
            vertraege: eingaben.vertraege,
            kredite: eingaben.kredite,
            abrechnungen: eingaben.abrechnungen,
            buchungen: buchungen,
            zahlungen: zahlungen,
            aufEigeneKonten: aufEigeneKonten,
          );

    test('leere Abschnitte auf eigene Konten == ohne den Parameter', () {
      final ohne = rechne();
      erwarteGleich(rechne(aufEigeneKonten: const []), ohne);
      for (final m in ohne.monate) {
        expect(m.aufEigeneKonten, 0);
      }
    });

    test('ohne eigene Konten rechnet der Kontostand wie bisher, Summand für Summand', () {
      final plan = rechne();
      final bisher = kontostandOhneEigeneKonten(plan);
      for (final (i, m) in plan.monate.indexed) {
        erwarteBitgleich(m.kontostand, bisher[i], 'Monat ${i + 1}');
      }
    });

    test('Anfangssaldo −0,0 und Monate ohne Plan bleiben bitgleich', () {
      // Nur eine Abrechnung im März; die übrigen Monate haben keinen Posten.
      Jahresplan leer({Iterable<PlanPosten>? aufEigeneKonten}) => berechneJahresplan(
            planjahr: 2026,
            anfangssaldo: -0.0,
            abrechnungen: [(faelligAm: tag(2026, 3, 15), betrag: -0.0, beruecksichtigen: true)],
            aufEigeneKonten: aufEigeneKonten ?? const [],
          );
      final ohne = leer();
      final ohneZiel = abschnitteAufEigeneKonten(
        posten: [(zielkontoId: null, abschnitte: const [sparrate])],
        konten: konten(),
      );
      erwarteGleich(leer(aufEigeneKonten: ohneZiel), ohne);
      final bisher = kontostandOhneEigeneKonten(ohne);
      for (final (i, m) in ohne.monate.indexed) {
        erwarteBitgleich(m.kontostand, bisher[i], 'Monat ${i + 1}');
      }
      erwarteBitgleich(ohne.anfangssaldo, -0.0, 'Anfangssaldo');
    });

    test('ein Zielkonto, das im Planjahr nie zählt, ändert nichts', () {
      final abschnitte = abschnitteAufEigeneKonten(
        posten: [
          (zielkontoId: tagesgeldId, abschnitte: eingaben.ausgaben),
          (zielkontoId: 99, abschnitte: eingaben.ausgaben),
        ],
        vertraege: [(zielkontoId: tagesgeldId, abschnitte: eingaben.vertraege)],
        konten: [(id: tagesgeldId, anfang: (stand: 1, am: tag(2027, 1, 2)), geschlossenAm: null)],
      );
      erwarteGleich(rechne(aufEigeneKonten: abschnitte), rechne());
    });

    test('die Vorschau ohne Zielkonto bleibt ebenso gleich', () {
      final plan = rechne();
      final ohne = berechneFolgejahr(
        plan: plan,
        einnahmen: eingaben.einnahmen,
        ausgaben: eingaben.ausgaben,
        vertraege: eingaben.vertraege,
        kredite: eingaben.kredite,
        abrechnungen: eingaben.abrechnungen,
      );
      final leer = berechneFolgejahr(
        plan: plan,
        einnahmen: eingaben.einnahmen,
        ausgaben: eingaben.ausgaben,
        vertraege: eingaben.vertraege,
        kredite: eingaben.kredite,
        abrechnungen: eingaben.abrechnungen,
        aufEigeneKonten: const [],
      );
      erwarteGleich(leer, ohne);
    });

    test('mit Zielkonto bleibt alles außer dem Kontostand bitgenau', () {
      final ohne = rechne();
      final mit = rechne(aufEigeneKonten: [(monatlich: 0.1, beginn: tag(2026, 3, 1), ende: null)]);
      for (var i = 0; i < 12; i++) {
        final a = mit.monate[i];
        final b = ohne.monate[i];
        expect(a.einnahmen, b.einnahmen);
        expect(a.ausgabenGesamt, b.ausgabenGesamt);
        expect(a.saldo, b.saldo);
        expect(a.istSaldo, b.istSaldo);
        expect(a.abweichungAusgaben, b.abweichungAusgaben);
        expect(a.aufEigeneKonten, i < 2 ? 0 : 0.1);
      }
      expect(mit.sparquote, ohne.sparquote);
      expect(mit.monate[1].kontostand, ohne.monate[1].kontostand);
      expect(mit.monate[2].kontostand, isNot(ohne.monate[2].kontostand));
    });

    test('die eigenen Konten kommen als letzter Summand in die Fortschreibung', () {
      final eigene = <PlanPosten>[(monatlich: 0.7, beginn: null, ende: null)];
      final plan = rechne(aufEigeneKonten: eigene);
      var kontostand = 1234.56;
      for (final m in plan.monate) {
        kontostand += m.einnahmen - m.ausgabenGesamt + m.abrechnungen + m.aufEigeneKonten;
        expect(m.kontostand, kontostand, reason: '${m.monat}');
      }
    });

    test('mit Beträgen, bei denen die Reihenfolge der Summanden zählt', () {
      // 0,1 − 0,1 + 0,3 + 0,3 ergibt in dieser Reihenfolge genau 0,6, mit den
      // eigenen Konten vorn aber 0,6000000000000001.
      final plan = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        einnahmen: const [(monatlich: 0.1, beginn: null, ende: null)],
        ausgaben: const [(monatlich: 0.1, beginn: null, ende: null)],
        abrechnungen: [(faelligAm: tag(2026, 3, 15), betrag: 0.3, beruecksichtigen: true)],
        aufEigeneKonten: const [(monatlich: 0.3, beginn: null, ende: null)],
      );
      var kontostand = 0.0;
      for (final m in plan.monate) {
        kontostand += m.einnahmen - m.ausgabenGesamt + m.abrechnungen + m.aufEigeneKonten;
        erwarteBitgleich(m.kontostand, kontostand, '${m.monat}');
      }
      expect(plan.monate[0].kontostand, 0.3);
    });
  });

  group('Sparrate mit Zielkonto Tagesgeld', () {
    test('ohne Zielkonto: Dezember 17.600', () {
      expect(ohneZielkonto.kontostandJahresende, closeTo(17600, 1e-9));
      erwarteGleich(plan2027(zielkontoId: null), ohneZielkonto);
    });

    test('Dezember 21.200 statt 17.600, je Monat 300 auf eigene Konten', () {
      final plan = plan2027();
      for (final (i, m) in plan.monate.indexed) {
        expect(m.aufEigeneKonten, closeTo(300, 1e-9), reason: 'Monat ${i + 1}');
        expect(m.saldo, closeTo(1300, 1e-9), reason: 'Monat ${i + 1}');
        expect(m.ausgabenGesamt, closeTo(2700, 1e-9), reason: 'Monat ${i + 1}');
        expect(m.kontostand, closeTo(2000 + (i + 1) * 1600, 1e-9), reason: 'Monat ${i + 1}');
      }
      expect(plan.kontostandJahresende, closeTo(21200, 1e-9));
      expect(plan.summe((m) => m.aufEigeneKonten), closeTo(3600, 1e-9));
    });

    test('Sparquote 32,5 % – mit und ohne Zielkonto gleich', () {
      expect(plan2027().sparquote, closeTo(0.325, 1e-12));
      expect(plan2027().sparquote, ohneZielkonto.sparquote);
      expect(plan2027().summe((m) => m.saldo), ohneZielkonto.summe((m) => m.saldo));
    });

    test('Tagesgeld ohne Anfangsstand: das Zielkonto wirkt nicht, Dezember 17.600', () {
      final plan = plan2027(k: konten(tagesgeldOhneAnfang: true));
      expect(plan.kontostandJahresende, closeTo(17600, 1e-9));
      for (final m in plan.monate) {
        expect(m.aufEigeneKonten, 0);
      }
    });

    test('Tagesgeld beginnt am 15.07.: ab Juli, Dezember 19.400', () {
      final plan = plan2027(k: konten(tagesgeldAb: tag(2027, 7, 15)));
      expect(
        [for (final m in plan.monate) m.aufEigeneKonten],
        [0, 0, 0, 0, 0, 0, 300, 300, 300, 300, 300, 300],
      );
      expect(plan.monate[5].kontostand, closeTo(2000 + 6 * 1300, 1e-9));
      expect(plan.monate[6].kontostand, closeTo(2000 + 7 * 1300 + 300, 1e-9));
      expect(plan.kontostandJahresende, closeTo(19400, 1e-9));
    });

    test('Tagesgeld beginnt am 01.07.: es zählt schon Ende Juni, Dezember 19.700', () {
      final plan = plan2027(k: konten(tagesgeldAb: tag(2027, 7, 1)));
      expect(
        [for (final m in plan.monate) m.aufEigeneKonten],
        [0, 0, 0, 0, 0, 300, 300, 300, 300, 300, 300, 300],
      );
      expect(plan.kontostandJahresende, closeTo(19700, 1e-9));
    });

    test('beginnt im Juli, geschlossen am 15.09.: nur Juli und August, Dezember 18.200', () {
      final plan = plan2027(
        k: konten(tagesgeldAb: tag(2027, 7, 15), tagesgeldZu: tag(2027, 9, 15)),
      );
      expect(
        [for (final m in plan.monate) m.aufEigeneKonten],
        [0, 0, 0, 0, 0, 0, 300, 300, 0, 0, 0, 0],
      );
      expect(plan.kontostandJahresende, closeTo(18200, 1e-9));
    });

    test('beginnt im Juli, geschlossen am 30.09.: Juli bis September, Dezember 18.500', () {
      final plan = plan2027(
        k: konten(tagesgeldAb: tag(2027, 7, 15), tagesgeldZu: tag(2027, 9, 30)),
      );
      expect(
        [for (final m in plan.monate) m.aufEigeneKonten],
        [0, 0, 0, 0, 0, 0, 300, 300, 300, 0, 0, 0],
      );
      expect(plan.kontostandJahresende, closeTo(18500, 1e-9));
    });

    test('ab Januar, geschlossen am 15.09.: Januar bis August, Dezember 20.000', () {
      final plan = plan2027(k: konten(tagesgeldZu: tag(2027, 9, 15)));
      expect(plan.monate[7].aufEigeneKonten, 300);
      expect(plan.monate[8].aufEigeneKonten, 0);
      expect(plan.kontostandJahresende, closeTo(20000, 1e-9));
    });

    test('unbekanntes Zielkonto: wie ohne', () {
      erwarteGleich(plan2027(zielkontoId: 99), ohneZielkonto);
    });

    test('Zielkonto ist inzwischen ein Girokonto: bleibt neutral, Dezember 21.200', () {
      // Die Rechnung kennt die Kontoart nicht; auch das Giro als Zielkonto
      // hält das Geld in der Summe der Konten.
      expect(plan2027(zielkontoId: giroId).kontostandJahresende, closeTo(21200, 1e-9));
    });

    test('Sparrate als Vertrag: wie als Ausgabe', () {
      final plan = berechneJahresplan(
        planjahr: 2027,
        anfangssaldo: 2000,
        einnahmen: einnahmen,
        ausgaben: ausgaben.take(3),
        vertraege: const [sparrate],
        aufEigeneKonten: abschnitteAufEigeneKonten(
          vertraege: [(zielkontoId: tagesgeldId, abschnitte: const [sparrate])],
          konten: konten(),
        ),
      );
      expect(plan.kontostandJahresende, closeTo(21200, 1e-9));
      expect(plan.sparquote, closeTo(0.325, 1e-12));
    });
  });

  group('Vorschau auf das Folgejahr', () {
    final eigene = abschnitteAufEigeneKonten(
      posten: [(zielkontoId: tagesgeldId, abschnitte: const [sparrate])],
      konten: konten(),
    );

    test('beginnt mit dem Plan-Kontostand und endet um 12 × Sparrate höher', () {
      final plan = plan2027();
      final ohne = berechneFolgejahr(plan: plan, einnahmen: einnahmen, ausgaben: ausgaben);
      final mit = berechneFolgejahr(
        plan: plan,
        einnahmen: einnahmen,
        ausgaben: ausgaben,
        aufEigeneKonten: eigene,
      );
      expect(mit.jahr, 2028);
      expect(mit.anfangssaldo, plan.kontostandJahresende);
      expect(mit.anfangssaldo, closeTo(21200, 1e-9));
      expect(ohne.kontostandJahresende, closeTo(36800, 1e-9));
      expect(mit.kontostandJahresende, closeTo(40400, 1e-9));
      expect(mit.kontostandJahresende - ohne.kontostandJahresende, closeTo(12 * 300, 1e-9));
      expect(mit.sparquote, ohne.sparquote);
      for (final m in mit.monate) {
        expect(m.aufEigeneKonten, closeTo(300, 1e-9));
      }
    });

    test('ohne Zielkonto: von 17.600 auf 33.200', () {
      final vorschau = berechneFolgejahr(
        plan: ohneZielkonto,
        einnahmen: einnahmen,
        ausgaben: ausgaben,
      );
      expect(vorschau.anfangssaldo, closeTo(17600, 1e-9));
      expect(vorschau.kontostandJahresende, closeTo(33200, 1e-9));
    });
  });
}
