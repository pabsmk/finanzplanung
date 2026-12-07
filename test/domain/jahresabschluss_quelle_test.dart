// Quelle der Einnahmen und Ausgaben beim Jahresabschluss: Plan, Ist und
// Ist + Plan, die Monatsdaten und das Ist eines beliebigen Jahres.
import 'package:finanzplanung/domain/haushaltsbuch/istsummen.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/jahresabschluss/jahresabschluss.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

/// Der Abschluss zu [plan]; Vermögen und weitere Werte spielen hier keine Rolle.
Jahresabschluss _abschluss(Jahresplan plan) => berechneJahresabschluss(
      plan: plan,
      gesamtvermoegen: 0,
      liquide: 0,
      schulden: 0,
      zinskosten: 0,
      tilgung: 0,
      sparzieleAngespart: 0,
    );

/// Das Zahlenbeispiel: Plan je Monat 4.000 € Einnahmen und 3.000 € Ausgaben,
/// eine Abrechnung über +300 € im Monat [abrechnungImMonat]. Januar bis
/// September gibt es Buchungen (4.100 € Einnahmen, 3.200 € Ausgaben), Oktober
/// bis Dezember nur Kreditzahlungen über 800 €.
Jahresplan _beispiel({int abrechnungImMonat = 3}) => berechneJahresplan(
      planjahr: 2026,
      anfangssaldo: 0,
      einnahmen: [(monatlich: 4000, beginn: null, ende: null)],
      ausgaben: [(monatlich: 3000, beginn: null, ende: null)],
      abrechnungen: [
        (faelligAm: DateTime.utc(2026, abrechnungImMonat, 15), betrag: 300, beruecksichtigen: true),
      ],
      buchungen: [
        for (var m = 1; m <= 9; m++) ...[
          (datum: DateTime.utc(2026, m, 5), einnahme: true, betrag: 4100.0),
          (datum: DateTime.utc(2026, m, 6), einnahme: false, betrag: 3200.0),
        ],
      ],
      zahlungen: [
        for (var m = 10; m <= 12; m++) (datum: DateTime.utc(2026, m, 1), betrag: 800.0),
      ],
    );

/// Ein Plan mit [monate] Monaten, die Ist-Daten haben.
Jahresplan _mitIstMonaten(int monate) => berechneJahresplan(
      planjahr: 2026,
      anfangssaldo: 1500,
      einnahmen: [(monatlich: 3800.5, beginn: null, ende: null)],
      ausgaben: [(monatlich: 2950.25, beginn: null, ende: null)],
      abrechnungen: [
        (faelligAm: DateTime.utc(2026, 6, 30), betrag: -212.4, beruecksichtigen: true),
      ],
      buchungen: [
        for (var m = 1; m <= monate; m++) ...[
          (datum: DateTime.utc(2026, m, 3), einnahme: true, betrag: 3790.0 + m),
          (datum: DateTime.utc(2026, m, 9), einnahme: false, betrag: 2801.33 * m / 3),
        ],
      ],
    );

void main() {
  final mappe = Finanzmappe.laden();

  group('Vorschlag wie bisher', () {
    test('Ist ab zwölf Monaten mit Ist-Daten, sonst Plan', () {
      expect(vorgabequelle(0), Archivquelle.plan);
      expect(vorgabequelle(11), Archivquelle.plan);
      expect(vorgabequelle(12), Archivquelle.ist);
    });

    test('mit der vorgeschlagenen Quelle gleichen die Werte der Zeile des Planjahres', () {
      for (final (name, plan) in [
        ('Mappe', jahresplanAus(mappe)),
        for (final n in [0, 5, 11, 12]) ('$n Monate', _mitIstMonaten(n)),
      ]) {
        final a = _abschluss(plan);
        final werte = werteNachQuelle(vorgabequelle(a.istMonate), plan);
        // Genau gleich, nicht nur ungefähr: Der Mappenabgleich darf nicht kippen.
        expect(werte.einnahmen, a.jahreswerte.einnahmen, reason: name);
        expect(werte.ausgaben, a.jahreswerte.ausgaben, reason: name);
      }
      expect(_abschluss(jahresplanAus(mappe)).istMonate, 5);
      expect(_abschluss(_mitIstMonaten(12)).istMonate, 12);
    });
  });

  group('Zahlenbeispiel mit drei Monaten nur mit Zahlungen', () {
    final plan = _beispiel();

    test('alle zwölf Monate haben Ist-Daten – vorgeschlagen ist das Ist', () {
      expect(_abschluss(plan).istMonate, 12);
      expect(vorgabequelle(_abschluss(plan).istMonate), Archivquelle.ist);
    });

    test('Plan, Ist und Ist + Plan', () {
      expect(werteNachQuelle(Archivquelle.plan, plan),
          (einnahmen: 48300.0, ausgaben: 36000.0, istMaske: 0));
      expect(werteNachQuelle(Archivquelle.ist, plan),
          (einnahmen: 36900.0, ausgaben: 31200.0, istMaske: 4095));
      expect(werteNachQuelle(Archivquelle.istPlusPlan, plan),
          (einnahmen: 48900.0, ausgaben: 37800.0, istMaske: 511));
      expect(monateInMaske(werteNachQuelle(Archivquelle.istPlusPlan, plan).istMaske), 9);
    });

    test('eine Abrechnung zählt bei Ist + Plan nur in einem Monat aus dem Plan', () {
      // Im März steckt sie in den Buchungen, im November kommt sie aus dem Plan.
      expect(werteNachQuelle(Archivquelle.istPlusPlan, _beispiel()).einnahmen, 48900);
      expect(
        werteNachQuelle(Archivquelle.istPlusPlan, _beispiel(abrechnungImMonat: 11)).einnahmen,
        49200,
      );
      // Beim Plan zählt sie immer.
      expect(werteNachQuelle(Archivquelle.plan, _beispiel(abrechnungImMonat: 11)).einnahmen,
          48300);
    });
  });

  group('Monatsdaten', () {
    test('Buchungen, nur Zahlungen oder keine', () {
      expect(monatsdatenAus(_beispiel()), [
        for (var m = 1; m <= 9; m++) Monatsdaten.buchungen,
        for (var m = 10; m <= 12; m++) Monatsdaten.nurZahlungen,
      ]);
      final leer = berechneJahresplan(planjahr: 2026, anfangssaldo: 0);
      expect(monatsdatenAus(leer), List.filled(12, Monatsdaten.keine));
    });

    test('eine Buchung über 0 € zählt als Buchung, auch neben einer Zahlung', () {
      final plan = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        buchungen: [(datum: DateTime.utc(2026, 2, 1), einnahme: false, betrag: 0.0)],
        zahlungen: [
          (datum: DateTime.utc(2026, 2, 1), betrag: 120.0),
          (datum: DateTime.utc(2026, 4, 1), betrag: 120.0),
        ],
      );
      final daten = monatsdatenAus(plan);
      expect(daten[0], Monatsdaten.keine);
      expect(daten[1], Monatsdaten.buchungen);
      expect(daten[3], Monatsdaten.nurZahlungen);
      // Ohne Ist-Beträge zählt der Monat nicht als Monat mit Ist-Daten.
      final nurNull = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        buchungen: [(datum: DateTime.utc(2026, 2, 1), einnahme: false, betrag: 0.0)],
      );
      expect(monatsdatenAus(nurNull)[1], Monatsdaten.buchungen);
      expect(_abschluss(nurNull).istMonate, 0);
    });
  });

  group('Ist eines Jahres', () {
    List<Buchung> buchungenDerMappe() => [
          for (final z in mappe.zeilen('tblBuchungen'))
            (
              datum: datumAus(z['Datum'])!,
              einnahme: z['Typ'] == 'Einnahme',
              betrag: (z['Betrag'] as num).toDouble(),
            ),
        ];
    List<Zahlung> zahlungenDerMappe() => [
          for (final z in mappe.zeilen('tblZahlungen'))
            (datum: datumAus(z['Datum'])!, betrag: (z['Betrag'] as num).toDouble()),
        ];

    test('für das Planjahr genau das Ist des Jahresplans', () {
      final plan = jahresplanAus(mappe);
      final ist = istjahr(
        mappe.planjahr,
        buchungen: buchungenDerMappe(),
        zahlungen: zahlungenDerMappe(),
      );
      expect(ist.jahr, mappe.planjahr);
      expect(ist.einnahmen, plan.summe((m) => m.istEinnahmen));
      expect(ist.ausgaben, plan.summe((m) => m.istAusgaben));
      expect(ist.istMonate, _abschluss(plan).istMonate);
      expect(ist.monate, monatsdatenAus(plan));
      expect(werteNachQuelle(Archivquelle.ist, plan).einnahmen, ist.einnahmen);
    });

    test('zählt nur Buchungen und Zahlungen seines Jahres', () {
      final ist = istjahr(
        2025,
        buchungen: [
          (datum: DateTime.utc(2024, 12, 31), einnahme: true, betrag: 999.0),
          (datum: DateTime.utc(2025, 1, 1), einnahme: true, betrag: 2000.0),
          (datum: DateTime.utc(2025, 12, 31), einnahme: false, betrag: 450.5),
          (datum: DateTime.utc(2026, 1, 1), einnahme: false, betrag: 777.0),
        ],
        zahlungen: [
          (datum: DateTime.utc(2025, 6, 1), betrag: 300.0),
          (datum: DateTime.utc(2026, 6, 1), betrag: 300.0),
        ],
      );
      expect((ist.einnahmen, ist.ausgaben, ist.istMonate), (2000.0, 750.5, 3));
      expect(ist.monate[0], Monatsdaten.buchungen);
      expect(ist.monate[5], Monatsdaten.nurZahlungen);
      expect(ist.monate[11], Monatsdaten.buchungen);
      expect(ist.monate.where((m) => m == Monatsdaten.keine), hasLength(9));
    });

    test('ohne Buchungen und Zahlungen ist alles leer', () {
      final ist = istjahr(2024);
      expect((ist.einnahmen, ist.ausgaben, ist.istMonate), (0.0, 0.0, 0));
      expect(ist.monate, List.filled(12, Monatsdaten.keine));
    });
  });
}
