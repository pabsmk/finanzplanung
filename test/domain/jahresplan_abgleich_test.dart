// Abgleich des Jahresplans mit dem Blatt „Jahresplan“ der Original-Finanzmappe.
import 'package:finanzplanung/domain/haushaltsbuch/istsummen.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import '../fixtures/mappe_rechnung.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('jahresplan') as Map<String, dynamic>;

  double zahl(Object? wert) => (wert as num).toDouble();
  final plan = jahresplanAus(mappe);

  group('Jahresplan der Finanzmappe', () {
    final zeilen = <String, double Function(JahresplanMonat)>{
      'einnahmen': (m) => m.einnahmen,
      'laufendeAusgaben': (m) => m.laufendeAusgaben,
      'vertraege': (m) => m.vertraege,
      'kreditraten': (m) => m.kreditraten,
      'abrechnungen': (m) => m.abrechnungen,
      'ausgabenGesamt': (m) => m.ausgabenGesamt,
      'saldo': (m) => m.saldo,
      'kontostand': (m) => m.kontostand,
      'istEinnahmen': (m) => m.istEinnahmen,
      'istAusgaben': (m) => m.istAusgaben,
      'istSaldo': (m) => m.istSaldo,
    };

    for (final MapEntry(key: name, value: wert) in zeilen.entries) {
      test('Zeile „$name“: zwölf Monate und Jahreswert', () {
        final monate = (soll[name]['monate'] as List).cast<num>();
        for (final (i, monat) in plan.monate.indexed) {
          expect(wert(monat), closeTo(monate[i].toDouble(), 1e-6), reason: 'Monat ${i + 1}');
        }
        // Die Spalte „Summe Jahr“ zeigt beim Kontostand den Stand am 31.12.
        final jahr = name == 'kontostand' ? plan.kontostandJahresende : plan.summe(wert);
        expect(jahr, closeTo(zahl(soll[name]['jahr']), 1e-6));
      });
    }

    test('Abweichung der Ausgaben nur in Monaten mit Buchungen', () {
      final monate = soll['abweichungAusgaben']['monate'] as List;
      for (final (i, monat) in plan.monate.indexed) {
        final erwartet = monate[i];
        if (erwartet is num) {
          expect(monat.abweichungAusgaben, closeTo(erwartet.toDouble(), 1e-6),
              reason: 'Monat ${i + 1}');
        } else {
          expect(monat.abweichungAusgaben, isNull, reason: 'Monat ${i + 1}');
        }
      }
      expect(plan.abweichungAusgaben, closeTo(zahl(soll['abweichungAusgaben']['jahr']), 1e-6));
    });

    test('Testfälle 11 und 12 der Spezifikation', () {
      expect(plan.summe((m) => m.saldo), closeTo(31705.15, 0.005)); // Jahressaldo Plan
      expect(plan.kontostandJahresende, closeTo(34205.15, 0.005)); // Kontostand 31.12.
    });

    test('Sparquote wie im Dashboard', () {
      expect(plan.sparquote, closeTo(0.3835, 0.0001));
    });
  });

  group('Jahresplan ohne Excel-Vorlage', () {
    test('ohne Eingaben bleibt der Kontostand beim Anfangssaldo', () {
      final leer = berechneJahresplan(planjahr: 2026, anfangssaldo: 1200);
      expect(leer.monate, hasLength(12));
      expect(leer.monate.every((m) => m.kontostand == 1200 && m.saldo == 0), isTrue);
      expect(leer.sparquote, 0);
      expect(leer.abweichungAusgaben, isNull);
    });

    test('Abrechnungen zählen in jedem Monat – auch dort, wo die Mappe sie übergeht', () {
      // Die Formel der Mappe greift nur im Januar, Juni und November auf die richtigen Spalten.
      final plan = berechneJahresplan(planjahr: 2026, anfangssaldo: 0, abrechnungen: [
        (faelligAm: DateTime.utc(2026, 2, 15), betrag: -300, beruecksichtigen: true),
        (faelligAm: DateTime.utc(2026, 8, 31), betrag: 120, beruecksichtigen: true),
      ]);
      expect(plan.monate[1].abrechnungen, -300);
      expect(plan.monate[7].abrechnungen, 120);
      expect(plan.kontostandJahresende, -180);
    });

    test('abgewählte, undatierte und fremde Jahre zählen nicht', () {
      final plan = berechneJahresplan(planjahr: 2026, anfangssaldo: 0, abrechnungen: [
        (faelligAm: DateTime.utc(2026, 10, 15), betrag: -35, beruecksichtigen: false),
        (faelligAm: null, betrag: 500, beruecksichtigen: true),
        (faelligAm: DateTime.utc(2027, 6, 30), betrag: 4621.25, beruecksichtigen: true),
      ]);
      expect(plan.summe((m) => m.abrechnungen), 0);
    });

    test('Kreditraten enden mit der planmäßig letzten Rate', () {
      final plan = berechneJahresplan(planjahr: 2026, anfangssaldo: 0, kredite: [
        (
          monatsrate: 100,
          ersteRate: DateTime.utc(2026, 3, 15),
          letzteRate: DateTime.utc(2026, 8, 15),
        ),
      ]);
      expect([for (final m in plan.monate) m.kreditraten],
          [0, 0, 100, 100, 100, 100, 100, 100, 0, 0, 0, 0]);
    });

    test('Zahlungen zählen zu den Ist-Ausgaben, begründen aber keine Abweichung', () {
      final plan = berechneJahresplan(
        planjahr: 2026,
        anfangssaldo: 0,
        zahlungen: [(datum: DateTime.utc(2026, 1, 2), betrag: 540)],
        buchungen: <Buchung>[(datum: DateTime.utc(2026, 3, 9), einnahme: false, betrag: 80)],
      );
      expect(plan.monate[0].istAusgaben, 540);
      expect(plan.monate[0].abweichungAusgaben, isNull);
      expect(plan.monate[2].abweichungAusgaben, 80);
    });
  });
}
