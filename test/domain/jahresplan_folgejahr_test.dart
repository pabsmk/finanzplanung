// Vorschau auf das Jahr nach dem Planjahr.
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

  /// Ein Plan 2026 ohne Eingaben endet mit seinem Anfangssaldo.
  final plan2026 = berechneJahresplan(planjahr: 2026, anfangssaldo: 5000);

  group('Zahlenbeispiel', () {
    final vorschau = berechneFolgejahr(
      plan: plan2026,
      einnahmen: [
        (monatlich: 3000, beginn: null, ende: null),
        // Der Nebenjob endet im Planjahr und fehlt in der Vorschau.
        (monatlich: 450, beginn: null, ende: tag(2026, 6, 30)),
      ],
      ausgaben: [(monatlich: 1200, beginn: null, ende: null)],
      vertraege: [(monatlich: 50, beginn: tag(2027, 4, 1), ende: null)],
      kredite: [
        (monatsrate: 300, ersteRate: tag(2024, 1, 1), letzteRate: tag(2027, 5, 31)),
      ],
      abrechnungen: [
        (faelligAm: tag(2027, 3, 15), betrag: 180, beruecksichtigen: true),
        (faelligAm: tag(2026, 11, 14), betrag: -242, beruecksichtigen: true),
        (faelligAm: tag(2027, 2, 10), betrag: -35, beruecksichtigen: false),
      ],
    );

    test('Jahr und Anfangssaldo', () {
      expect(vorschau.jahr, 2027);
      expect(vorschau.anfangssaldo, 5000);
      expect(vorschau.monate.first.monat, tag(2027, 1, 1));
    });

    test('zwölf Monate', () {
      const einnahmen = 3000.0;
      const ausgabenGesamt = [
        1500, 1500, 1500, 1550, 1550, 1250, 1250, 1250, 1250, 1250, 1250, 1250,
      ];
      const abrechnungen = [0, 0, 180, 0, 0, 0, 0, 0, 0, 0, 0, 0];
      const saldo = [1500, 1500, 1680, 1450, 1450, 1750, 1750, 1750, 1750, 1750, 1750, 1750];
      const kontostand = [
        6500, 8000, 9680, 11130, 12580, 14330, 16080, 17830, 19580, 21330, 23080, 24830,
      ];
      for (final (i, m) in vorschau.monate.indexed) {
        final grund = 'Monat ${i + 1}';
        expect(m.einnahmen, einnahmen, reason: grund);
        expect(m.ausgabenGesamt, ausgabenGesamt[i], reason: grund);
        expect(m.abrechnungen, abrechnungen[i], reason: grund);
        expect(m.saldo, saldo[i], reason: grund);
        expect(m.kontostand, kontostand[i], reason: grund);
      }
    });

    test('Jahreswerte', () {
      expect(vorschau.summe((m) => m.einnahmen), 36000);
      expect(vorschau.summe((m) => m.ausgabenGesamt), 16350);
      expect(vorschau.summe((m) => m.laufendeAusgaben), 14400);
      expect(vorschau.summe((m) => m.vertraege), 450);
      expect(vorschau.summe((m) => m.kreditraten), 1500);
      expect(vorschau.summe((m) => m.abrechnungen), 180);
      expect(vorschau.summe((m) => m.saldo), 19830);
      expect(vorschau.kontostandJahresende, 24830);
    });

    test('kein Ist und keine Abweichung', () {
      for (final m in vorschau.monate) {
        expect(m.istEinnahmen, 0);
        expect(m.istAusgaben, 0);
        expect(m.abweichungAusgaben, isNull);
      }
      expect(vorschau.abweichungAusgaben, isNull);
    });
  });

  test('beginnt mit dem geplanten Kontostand am 31.12., nicht mit dem Ist', () {
    final plan = berechneJahresplan(
      planjahr: 2026,
      anfangssaldo: 2500,
      einnahmen: [(monatlich: 1000, beginn: null, ende: null)],
      abrechnungen: [(faelligAm: tag(2026, 11, 14), betrag: -242.25, beruecksichtigen: true)],
      buchungen: [(datum: tag(2026, 11, 3), einnahme: false, betrag: 5000)],
      zahlungen: [(datum: tag(2026, 12, 1), betrag: 700)],
    );
    final vorschau = berechneFolgejahr(plan: plan);

    expect(plan.kontostandJahresende, closeTo(14257.75, 1e-9));
    expect(vorschau.anfangssaldo, plan.kontostandJahresende);
    expect(vorschau.jahr, 2027);
  });

  test('„Im Plan: Nein“ zählt nicht', () {
    final vorschau = berechneFolgejahr(
      plan: plan2026,
      abrechnungen: [(faelligAm: tag(2027, 2, 10), betrag: -35, beruecksichtigen: false)],
    );
    expect(vorschau.summe((m) => m.abrechnungen), 0);
    expect(vorschau.kontostandJahresende, 5000);
  });

  test('ohne Eingaben bleibt jeder Monat leer und der Kontostand beim Anfangssaldo', () {
    final vorschau = berechneFolgejahr(plan: plan2026);
    expect(vorschau.monate, hasLength(12));
    for (final m in vorschau.monate) {
      expect(m.einnahmen, 0);
      expect(m.ausgabenGesamt, 0);
      expect(m.abrechnungen, 0);
      expect(m.saldo, 0);
      expect(m.kontostand, 5000);
    }
    expect(vorschau.sparquote, 0);
  });
}
