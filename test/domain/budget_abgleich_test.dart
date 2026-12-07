// Abgleich des Soll/Ist-Vergleichs mit dem Blatt „Budget“ der
// Original-Finanzmappe.
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('budget') as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();
  final sollZeilen = (soll['zeilen'] as List).cast<Map<String, dynamic>>();

  final kategorien = [
    for (final z in mappe.zeilen('tblKatAusgaben')) z['Kategorie Ausgaben'] as String,
  ];
  // Buchungen des Haushaltsbuchs und Zahlungen mit der Kategorie, die die
  // Mappe ihnen zuordnet. Sondertilgungen zählen dort nicht zum Budget.
  final istAusgaben = <Istausgabe>[
    for (final z in mappe.zeilen('tblBuchungen'))
      if (z['Typ'] == 'Ausgabe')
        (datum: datumAus(z['Datum'])!, kategorie: z['Kategorie'] as String, betrag: zahl(z['Betrag'])),
    for (final z in mappe.zeilen('tblZahlungen'))
      if (z['Kategorie'] != 'Sondertilgung')
        (datum: datumAus(z['Datum'])!, kategorie: z['Kategorie'] as String, betrag: zahl(z['Betrag'])),
  ];

  group('Soll/Ist-Vergleich (Zeilen 7–19)', () {
    final vergleich = berechneBudget(
      monat: datumAus(soll['monat'])!,
      kategorien: kategorien,
      budgets: {for (final s in sollZeilen) s['kategorie'] as String: zahl(s['budget'])},
      ausgaben: [
        for (final z in mappe.zeilen('tblAusgaben'))
          (
            kategorie: z['Kategorie'] as String,
            monatlich: monatlichAus(z),
            beginn: datumAus(z['Beginn']),
            ende: datumAus(z['Ende']),
          ),
      ],
      vertraege: [
        for (final z in mappe.zeilen('tblVertraege'))
          (
            kategorie: z['Kategorie'] as String,
            monatlich: z['Status'] == 'Aktiv' ? monatlichAus(z) : 0.0,
            beginn: null,
            ende: null,
          ),
      ],
      kredite: [
        for (final k in kreditrechnungenAus(mappe))
          (
            monatsrate: k.stand.monatsrate,
            ersteRate: k.kredit.ersteRate,
            letzteRate: k.stand.letzteRate,
          ),
      ],
      istAusgaben: istAusgaben,
    );
    const status = {
      '✔ Im Rahmen': Budgetstatus.imRahmen,
      '● Knapp': Budgetstatus.knapp,
      '⚠ Überschritten': Budgetstatus.ueberschritten,
    };

    test('jede Kategorie: Plan, Budget, Ist, Rest, Anteil und Status', () {
      expect(vergleich.zeilen, hasLength(sollZeilen.length));
      for (final (i, s) in sollZeilen.indexed) {
        final z = vergleich.zeilen[i];
        final grund = s['kategorie'] as String;
        expect(z.kategorie, grund);
        expect(z.plan, closeTo(zahl(s['plan']), 1e-6), reason: grund);
        expect(z.budget, zahl(s['budget']), reason: grund);
        expect(z.ist, closeTo(zahl(s['ist']), 1e-6), reason: grund);
        expect(z.rest, closeTo(zahl(s['rest']), 1e-6), reason: grund);
        expect(z.ausgeschoepft, closeTo(zahl(s['ausgeschoepft']), 1e-9), reason: grund);
        expect(z.status, status[s['status']], reason: grund);
      }
    });

    test('Summenzeile und Kennzahlen des Dashboards', () {
      final s = soll['summe'] as Map<String, dynamic>;
      final summe = vergleich.summe;
      expect(summe.plan, closeTo(zahl(s['plan']), 1e-6));
      expect(summe.budget, zahl(s['budget']));
      expect(summe.ist, closeTo(zahl(s['ist']), 1e-6));
      expect(summe.rest, closeTo(zahl(s['rest']), 1e-6));
      expect(vergleich.summenstatus, status[s['status']]);
      expect(summe.ausgeschoepft, closeTo(zahl(soll['genutzt']), 1e-9));
      expect(vergleich.ueberBudget, soll['ueberBudget']);
      expect(vergleich.hatBudget, isTrue);
    });
  });

  group('Ist-Ausgaben je Kategorie und Monat (Zeilen 24–36)', () {
    final matrix = berechneIstJeMonat(
      jahr: mappe.planjahr,
      kategorien: kategorien,
      istAusgaben: istAusgaben,
      buchungstage: [
        for (final z in mappe.zeilen('tblBuchungen'))
          if (z['Typ'] == 'Ausgabe') datumAus(z['Datum'])!,
      ],
    );
    final sollMatrix = (soll['matrix'] as List).cast<Map<String, dynamic>>();

    void vergleiche(IstJahreszeile zeile, Map<String, dynamic> s) {
      final grund = s['kategorie'] as String;
      final monate = (s['monate'] as List).cast<num>();
      for (var m = 0; m < 12; m++) {
        expect(zeile.monate[m], closeTo(monate[m].toDouble(), 1e-6), reason: '$grund, Monat ${m + 1}');
      }
      expect(zeile.summe, closeTo(zahl(s['summe']), 1e-6), reason: grund);
      expect(zeile.durchschnitt, closeTo(zahl(s['durchschnitt']), 1e-6), reason: grund);
    }

    test('jede Kategorie: zwölf Monate, Summe und Durchschnitt', () {
      // Die letzte Zeile der Mappe ist die Summe.
      expect(matrix.zeilen, hasLength(sollMatrix.length - 1));
      for (final (i, zeile) in matrix.zeilen.indexed) {
        expect(zeile.kategorie, sollMatrix[i]['kategorie']);
        vergleiche(zeile, sollMatrix[i]);
      }
    });

    test('Summenzeile', () => vergleiche(matrix.summe, sollMatrix.last));
  });

  group('Sonderfälle', () {
    final november = DateTime.utc(2026, 11);
    Budgetzeile zeile(double budget, double ist) =>
        Budgetzeile(kategorie: 'Test', plan: 0, budget: budget, ist: ist);

    test('Status an den Grenzen', () {
      expect(zeile(0, 50).status, Budgetstatus.keinBudget);
      expect(zeile(100, 89.99).status, Budgetstatus.imRahmen);
      expect(zeile(100, 90).status, Budgetstatus.knapp);
      expect(zeile(100, 99.99).status, Budgetstatus.knapp);
      // Genau ausgeschöpft ist noch im Rahmen.
      expect(zeile(100, 100).status, Budgetstatus.imRahmen);
      expect(zeile(100, 100.01).status, Budgetstatus.ueberschritten);
      // Rundungsreste unter einem Cent lösen keine Warnung aus.
      expect(zeile(100, 100.0000001).status, Budgetstatus.imRahmen);
    });

    test('ohne Budget ist nichts ausgeschöpft', () {
      expect(zeile(0, 50).ausgeschoepft, 0);
      expect(zeile(0, 50).rest, -50);
    });

    test('eine Kategorie außerhalb der Liste bekommt eine eigene Zeile vor den Kreditraten', () {
      final vergleich = berechneBudget(
        monat: november,
        kategorien: const ['Wohnen'],
        budgets: const {'Wohnen': 1000},
        istAusgaben: [
          (datum: DateTime.utc(2026, 11, 5), kategorie: 'Haustier', betrag: 40),
          (datum: DateTime.utc(2026, 10, 5), kategorie: 'Garten', betrag: 20),
        ],
      );
      expect([for (final z in vergleich.zeilen) z.kategorie], ['Wohnen', 'Haustier', 'Kreditraten']);
      expect(vergleich.zeilen[1].status, Budgetstatus.keinBudget);
      expect(vergleich.ueberBudget, 0);
    });

    test('der Plan zählt nur, was im Monat läuft', () {
      final vergleich = berechneBudget(
        monat: november,
        kategorien: const ['Wohnen'],
        budgets: const {},
        ausgaben: [
          (kategorie: 'Wohnen', monatlich: 900, beginn: null, ende: null),
          (kategorie: 'Wohnen', monatlich: 50, beginn: DateTime.utc(2026, 12, 1), ende: null),
          (kategorie: 'Wohnen', monatlich: 70, beginn: null, ende: DateTime.utc(2026, 10, 31)),
          (kategorie: 'Wohnen', monatlich: 30, beginn: DateTime.utc(2026, 11, 30), ende: null),
        ],
        kredite: [
          (monatsrate: 200, ersteRate: DateTime.utc(2026, 11, 15), letzteRate: DateTime.utc(2027, 10, 15)),
          (monatsrate: 100, ersteRate: DateTime.utc(2025, 1, 1), letzteRate: DateTime.utc(2026, 10, 1)),
        ],
      );
      expect(vergleich.zeilen.first.plan, 930);
      expect(vergleich.zeilen.last.plan, 200);
      expect(vergleich.hatBudget, isFalse);
      expect(vergleich.summenstatus, Budgetstatus.imRahmen);
    });

    test('ohne Buchungen teilt der Durchschnitt durch 1', () {
      final matrix = berechneIstJeMonat(
        jahr: 2026,
        kategorien: const ['Wohnen'],
        istAusgaben: [(datum: DateTime.utc(2026, 3, 1), kategorie: kategorieKreditraten, betrag: 300)],
        buchungstage: const [],
      );
      expect(matrix.zeilen.last.monate[2], 300);
      expect(matrix.zeilen.last.durchschnitt, 300);
      expect(matrix.summe.summe, 300);
    });
  });
}
