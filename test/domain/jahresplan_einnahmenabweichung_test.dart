// Die Zeile „Abweichung Einnahmen“ des Jahresplans: Ist-Einnahmen minus
// geplante Einnahmen, nur in Monaten mit Buchungen.
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

void main() {
  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  test('die Mappe weicht im Oktober und November um die nicht gebuchten Einnahmen ab', () {
    final plan = jahresplanAus(Finanzmappe.laden());
    for (final (i, m) in plan.monate.indexed) {
      if (i == 9 || i == 10) {
        // 5.359 € gebucht, 6.664,19 € geplant.
        expect(m.abweichungEinnahmen, closeTo(-1305.1933, 0.005), reason: 'Monat ${i + 1}');
        expect(m.abweichungEinnahmen, closeTo(m.istEinnahmen - m.einnahmen, 1e-9));
      } else {
        expect(m.abweichungEinnahmen, isNull, reason: 'Monat ${i + 1}');
      }
    }
    // Summe der ungerundeten Monatswerte, nicht der gerundeten (-2.610,38).
    expect(plan.abweichungEinnahmen, closeTo(-2610.3867, 0.005));
    expect(plan.abweichungEinnahmen! < -2610.385, isTrue);
  });

  test('ein Monat nur mit Ausgaben weicht um die ganzen geplanten Einnahmen ab', () {
    final plan = berechneJahresplan(
      planjahr: 2026,
      anfangssaldo: 0,
      einnahmen: [(monatlich: 3000, beginn: null, ende: null)],
      ausgaben: [(monatlich: 1000, beginn: null, ende: null)],
      buchungen: [(datum: tag(2026, 3, 5), einnahme: false, betrag: 80)],
    );
    expect(plan.monate[2].abweichungEinnahmen, closeTo(-3000, 0.001));
    expect(plan.monate[2].abweichungAusgaben, closeTo(-920, 0.001));
    for (final (i, m) in plan.monate.indexed) {
      if (i != 2) expect(m.abweichungEinnahmen, isNull, reason: 'Monat ${i + 1}');
    }
    expect(plan.abweichungEinnahmen, closeTo(-3000, 0.001));
  });

  test('ohne Buchungen gibt es keinen Wert, auch nicht im Jahr', () {
    final plan = berechneJahresplan(
      planjahr: 2026,
      anfangssaldo: 0,
      einnahmen: [(monatlich: 3000, beginn: null, ende: null)],
      // Zahlungen allein machen keinen Monat mit Buchungen.
      zahlungen: [(datum: tag(2026, 5, 1), betrag: 200)],
    );
    expect([for (final m in plan.monate) m.abweichungEinnahmen], everyElement(isNull));
    expect(plan.abweichungEinnahmen, isNull);
  });

  test('die Vorschau aufs Folgejahr kennt keine Abweichung', () {
    final plan = berechneJahresplan(
      planjahr: 2026,
      anfangssaldo: 0,
      einnahmen: [(monatlich: 3000, beginn: null, ende: null)],
      buchungen: [(datum: tag(2026, 11, 2), einnahme: true, betrag: 3100)],
    );
    expect(plan.monate[10].abweichungEinnahmen, closeTo(100, 0.001));
    final folgejahr = berechneFolgejahr(
      plan: plan,
      einnahmen: [(monatlich: 3000, beginn: null, ende: null)],
    );
    expect([for (final m in folgejahr.monate) m.abweichungEinnahmen], everyElement(isNull));
    expect(folgejahr.abweichungEinnahmen, isNull);
  });
}
