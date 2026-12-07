// Verträge zählen in Jahresplan und Budget vom Monat ihres Beginns bis zum
// Monat ihres Endes.
import 'package:finanzplanung/domain/budget/budget.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  List<double> vertraegeJeMonat(Jahresplan plan) => [for (final m in plan.monate) m.vertraege];

  double summe(Jahresplan plan) => plan.monate.fold(0, (s, m) => s + m.vertraege);

  group('Jahresplan', () {
    test('ein Vertrag mit Ende zählt bis zum Monat des Endes', () {
      final plan = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        vertraege: [(monatlich: 30, beginn: null, ende: tag(2026, 6, 15))],
      );
      expect(vertraegeJeMonat(plan), [...List.filled(6, 30.0), ...List.filled(6, 0.0)]);
      expect(summe(plan), closeTo(180, 1e-9));
      expect(plan.kontostandJahresende, closeTo(-180, 1e-9));
    });

    test('ein Vertrag mit Beginn und Ende zählt vom einen bis zum anderen Monat', () {
      final plan = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        vertraege: [(monatlich: 20, beginn: tag(2026, 3, 1), ende: tag(2026, 9, 30))],
      );
      expect(vertraegeJeMonat(plan), [
        0.0,
        0.0,
        ...List.filled(7, 20.0),
        0.0,
        0.0,
        0.0,
      ]);
      expect(summe(plan), closeTo(140, 1e-9));
    });

    test('in der Vorschau zählt ein Vertrag bis zu seinem Ende im Folgejahr', () {
      final vorschau = berechneFolgejahr(
        plan: berechneJahresplan(planjahr: 2026, anfangssaldo: 5000),
        vertraege: [
          (monatlich: 50, beginn: null, ende: tag(2027, 4, 30)),
          // Endet im Planjahr und fehlt in der Vorschau ganz.
          (monatlich: 40, beginn: null, ende: tag(2026, 12, 31)),
        ],
      );
      expect(vorschau.jahr, 2027);
      expect(vertraegeJeMonat(vorschau), [...List.filled(4, 50.0), ...List.filled(8, 0.0)]);
      expect(summe(vorschau), closeTo(200, 1e-9));
      expect(vorschau.kontostandJahresende, closeTo(4800, 1e-9));
    });

    test('ohne Ende rechnet er wie bisher', () {
      final ohneAlles = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        vertraege: [(monatlich: 25, beginn: null, ende: null)],
      );
      expect(vertraegeJeMonat(ohneAlles), List.filled(12, 25.0));
      expect(summe(ohneAlles), closeTo(300, 1e-9));

      final mitBeginn = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        vertraege: [(monatlich: 25, beginn: tag(2026, 4, 1), ende: null)],
      );
      expect(vertraegeJeMonat(mitBeginn), [...List.filled(3, 0.0), ...List.filled(9, 25.0)]);
      expect(summe(mitBeginn), closeTo(225, 1e-9));
    });
  });

  group('Budget', () {
    double plan(DateTime monat, Budgetvertrag vertrag) => berechneBudget(
          monat: monat,
          kategorien: ['Freizeit & Urlaub'],
          budgets: {},
          vertraege: [vertrag],
        ).zeilen.firstWhere((z) => z.kategorie == 'Freizeit & Urlaub').plan;

    test('ein Vertrag zählt vom Monat seines Beginns bis zum Monat seines Endes', () {
      final vertrag = (
        kategorie: 'Freizeit & Urlaub',
        monatlich: 29.9,
        beginn: tag(2026, 4, 15),
        ende: tag(2026, 9, 15),
      );
      expect(plan(tag(2026, 3, 1), vertrag), closeTo(0, 1e-9));
      expect(plan(tag(2026, 4, 1), vertrag), closeTo(29.9, 1e-9));
      expect(plan(tag(2026, 9, 1), vertrag), closeTo(29.9, 1e-9));
      expect(plan(tag(2026, 10, 1), vertrag), closeTo(0, 1e-9));
    });

    test('ohne Beginn und Ende zählt er wie bisher in jedem Monat', () {
      const vertrag = (kategorie: 'Freizeit & Urlaub', monatlich: 29.9, beginn: null, ende: null);
      expect(plan(tag(2026, 1, 1), vertrag), closeTo(29.9, 1e-9));
      expect(plan(tag(2026, 12, 1), vertrag), closeTo(29.9, 1e-9));
    });
  });
}
