import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/data/posten_repository.dart';
import 'package:finanzplanung/domain/posten/abbuchungscheck.dart';
import 'package:finanzplanung/domain/posten/einnahmencheck.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final stichtag = datum(2026, 12, 3);

  GeplanteAusgabe ausgabe(
    int id,
    String kategorie,
    double betrag, {
    int? zahlungen = 12,
    DateTime? beginn,
    DateTime? ende,
  }) =>
      (
        id: id,
        kategorie: kategorie,
        betrag: betrag,
        zahlungenProJahr: zahlungen,
        beginn: beginn,
        ende: ende,
      );

  Ausgabebuchung buchung(
    DateTime tag,
    String kategorie,
    double betrag, [
    String beschreibung = 'Abbuchung',
  ]) =>
      (datum: tag, kategorie: kategorie, betrag: betrag, beschreibung: beschreibung);

  Map<int, Abbuchung> abgleich(List<GeplanteAusgabe> plan, List<Ausgabebuchung> buchungen) =>
      gleicheAusgabenAb(ausgaben: plan, buchungen: buchungen, stichtag: stichtag);

  group('Abgleich fester Ausgaben mit dem Haushaltsbuch', () {
    test('die festen Ausgaben der Mappe sind im November wie geplant abgebucht', () {
      final mappe = Finanzmappe.laden();
      const zahlungen = {'monatlich': 12, 'vierteljährlich': 4, 'jährlich': 1};
      final zeilen = mappe.zeilen('tblAusgaben');
      final plan = [
        for (final (i, z) in zeilen.indexed)
          if (z['Art'] == kostenartFix)
            ausgabe(
              i,
              z['Kategorie'] as String,
              (z['Betrag'] as num).toDouble(),
              zahlungen: zahlungen[z['Intervall']],
            ),
      ];
      final buchungen = [
        for (final z in mappe.zeilen('tblBuchungen'))
          if (z['Typ'] == buchungstypAusgabe)
            buchung(
              datumAus(z['Datum'])!,
              z['Kategorie'] as String,
              (z['Betrag'] as num).toDouble(),
              z['Beschreibung'] as String,
            ),
      ];
      final ergebnis = abgleich(plan, buchungen);
      String name(int id) => zeilen[id]['Bezeichnung'] as String;
      expect(
        {for (final MapEntry(:key, :value) in ergebnis.entries) name(key): value.beschreibung},
        {
          'Warmmiete': 'Miete November',
          'Deutschlandticket': 'Deutschlandticket',
          'Kita-Beitrag': 'Kita',
          'ETF-Sparplan': 'ETF-Sparplan',
        },
      );
      for (final a in ergebnis.values) {
        expect(a.monat, datum(2026, 11, 1));
        expect(a.betrag, a.geplant);
        expect(a.abweichend, isFalse);
      }
    });

    test('die Tankbuchungen liegen mehr als ein Viertel neben dem Deutschlandticket', () {
      final ergebnis = abgleich(
        [ausgabe(1, 'Mobilität', 63)],
        [
          buchung(datum(2026, 10, 12), 'Mobilität', 88.2, 'Tankstelle'),
          buchung(datum(2026, 11, 14), 'Mobilität', 94.6, 'Tankstelle'),
        ],
      );
      expect(ergebnis, isEmpty);
    });

    test('vierteljährlich, ohne Betrag oder erst nach dem Stichtag nimmt nicht teil', () {
      final ergebnis = abgleich(
        [
          ausgabe(1, 'Medien', 55.08, zahlungen: 4),
          ausgabe(2, 'Wohnen', 0),
          ausgabe(3, 'Kinder', 220, beginn: datum(2027, 1, 1)),
        ],
        [
          buchung(datum(2026, 11, 15), 'Medien', 55.08),
          buchung(datum(2026, 11, 2), 'Wohnen', 0),
          buchung(datum(2026, 11, 5), 'Kinder', 220),
        ],
      );
      expect(ergebnis, isEmpty);
    });

    test('eine Buchung nach dem Stichtag zählt nicht', () {
      final plan = [ausgabe(1, 'Wohnen', 1150)];
      expect(abgleich(plan, [buchung(datum(2026, 12, 4), 'Wohnen', 1150)]), isEmpty);
      expect(abgleich(plan, [buchung(datum(2026, 12, 3), 'Wohnen', 1150)])[1]!.monat,
          datum(2026, 12, 1));
    });

    test('genau ein Viertel Abweichung passt noch, ab einem Euro ist sie abweichend', () {
      final plan = [ausgabe(1, 'Wohnen', 100)];
      expect(abgleich(plan, [buchung(datum(2026, 11, 2), 'Wohnen', 125)])[1]!.betrag, 125);
      expect(abgleich(plan, [buchung(datum(2026, 11, 2), 'Wohnen', 75)])[1]!.betrag, 75);
      expect(abgleich(plan, [buchung(datum(2026, 11, 2), 'Wohnen', 125.01)]), isEmpty);

      final knapp = abgleich(plan, [buchung(datum(2026, 11, 2), 'Wohnen', 100.99)])[1]!;
      expect(knapp.abweichung, 0.99);
      expect(knapp.abweichend, isFalse);
      final drueber = abgleich(plan, [buchung(datum(2026, 11, 2), 'Wohnen', 101)])[1]!;
      expect(drueber.abweichung, 1);
      expect(drueber.abweichend, isTrue);
    });

    test('zwei Posten einer Kategorie bekommen je die nächstliegende Buchung', () {
      final ergebnis = abgleich(
        [ausgabe(1, 'Versicherungen', 40), ausgabe(2, 'Versicherungen', 90)],
        [
          buchung(datum(2026, 11, 20), 'Versicherungen', 92, 'Hausrat'),
          buchung(datum(2026, 11, 10), 'Versicherungen', 41, 'Haftpflicht'),
        ],
      );
      expect(ergebnis[1]!.betrag, 41);
      expect(ergebnis[1]!.beschreibung, 'Haftpflicht');
      expect(ergebnis[2]!.betrag, 92);
      expect(ergebnis[2]!.beschreibung, 'Hausrat');
    });

    test('ohne Buchung in den letzten drei Monaten gibt es kein Ergebnis', () {
      final plan = [ausgabe(1, 'Kinder', 220)];
      expect(abgleich(plan, []), isEmpty);
      expect(abgleich(plan, [buchung(datum(2026, 9, 5), 'Kinder', 220)]), isEmpty);
      expect(abgleich(plan, [buchung(datum(2026, 10, 5), 'Kinder', 220)])[1]!.monat,
          datum(2026, 10, 1));
    });

    test('Kern und Abgleich der Einnahmen ordnen die Paare zu wie bisher', () {
      final posten = [
        ausgabe(1, 'Gehalt', 3250),
        ausgabe(2, 'Gehalt', 1850),
        ausgabe(3, 'Rente', 1000, beginn: datum(2026, 12, 1)),
        ausgabe(4, 'Miete', 500),
      ];
      final buchungen = <Einnahmebuchung>[
        (datum: datum(2026, 12, 1), kategorie: 'Gehalt', betrag: 1400),
        (datum: datum(2026, 11, 2), kategorie: 'Gehalt', betrag: 3250),
        (datum: datum(2026, 11, 2), kategorie: 'Gehalt', betrag: 1850),
        (datum: datum(2026, 11, 30), kategorie: 'Rente', betrag: 1000),
        (datum: datum(2026, 10, 1), kategorie: 'Miete', betrag: 500),
        (datum: datum(2026, 10, 1), kategorie: 'Miete', betrag: 500),
      ];
      final kern =
          postenbuchungenZuordnen(posten: posten, buchungen: buchungen, stichtag: stichtag);
      final einnahmen =
          gleicheEinnahmenAb(einnahmen: posten, buchungen: buchungen, stichtag: stichtag);
      // Fest eingetragen, wie der Abgleich der Einnahmen vor dem gemeinsamen Kern
      // zuordnete: je Posten Monat, Betrag der Buchung und geplanter Betrag. Die
      // Rente beginnt erst im Dezember und hat dort keine Buchung.
      final erwartet = {
        1: (datum(2026, 11, 1), 3250.0, 3250.0),
        2: (datum(2026, 12, 1), 1400.0, 1850.0),
        4: (datum(2026, 10, 1), 500.0, 500.0),
      };
      expect(kern.keys, unorderedEquals(erwartet.keys));
      expect(einnahmen.keys, unorderedEquals(erwartet.keys));
      for (final MapEntry(key: id, value: (monat, betrag, geplant)) in erwartet.entries) {
        expect(kern[id]!.monat, monat, reason: 'Kern, Posten $id');
        expect(buchungen[kern[id]!.buchung].betrag, closeTo(betrag, 0.005));
        expect(kern[id]!.geplant, closeTo(geplant, 0.005));
        expect(einnahmen[id]!.monat, monat, reason: 'Einnahmen, Posten $id');
        expect(einnahmen[id]!.betrag, closeTo(betrag, 0.005));
        expect(einnahmen[id]!.geplant, closeTo(geplant, 0.005));
      }
      expect(kern[2]!.monat, datum(2026, 12, 1));
      expect(kern[2]!.buchung, 0);
      expect(kern[1]!.buchung, 1);
      expect(kern[4]!.monat, datum(2026, 10, 1));
      expect(kern.containsKey(3), isFalse);
    });

    test('teilen sich Posten eine Kategorie, gilt der nächste Betrag, jede Buchung nur einmal',
        () {
      final posten = [
        ausgabe(5, 'Gehalt', 1000),
        ausgabe(6, 'Gehalt', 1100),
        ausgabe(7, 'Rente', 1000),
        ausgabe(8, 'Rente', 1100),
      ];
      final buchungen = <Einnahmebuchung>[
        (datum: datum(2026, 12, 1), kategorie: 'Gehalt', betrag: 1080),
        (datum: datum(2026, 12, 2), kategorie: 'Gehalt', betrag: 1000),
        (datum: datum(2026, 12, 1), kategorie: 'Rente', betrag: 1040),
        (datum: datum(2026, 11, 2), kategorie: 'Rente', betrag: 1100),
      ];
      final kern =
          postenbuchungenZuordnen(posten: posten, buchungen: buchungen, stichtag: stichtag);
      final einnahmen =
          gleicheEinnahmenAb(einnahmen: posten, buchungen: buchungen, stichtag: stichtag);
      // Fest eingetragen, wie der Abgleich der Einnahmen vor dem gemeinsamen Kern
      // zuordnete. Die einzige Rente im Dezember liegt näher an 1.000; die zweite
      // Rente sucht deshalb im November weiter.
      final erwartet = {
        5: (datum(2026, 12, 1), 1000.0, 1000.0),
        6: (datum(2026, 12, 1), 1080.0, 1100.0),
        7: (datum(2026, 12, 1), 1040.0, 1000.0),
        8: (datum(2026, 11, 1), 1100.0, 1100.0),
      };
      expect(kern.keys, unorderedEquals(erwartet.keys));
      expect(einnahmen.keys, unorderedEquals(erwartet.keys));
      for (final MapEntry(key: id, value: (monat, betrag, geplant)) in erwartet.entries) {
        expect(kern[id]!.monat, monat, reason: 'Kern, Posten $id');
        expect(buchungen[kern[id]!.buchung].betrag, closeTo(betrag, 0.005),
            reason: 'Kern, Posten $id');
        expect(kern[id]!.geplant, closeTo(geplant, 0.005));
        expect(einnahmen[id]!.monat, monat, reason: 'Einnahmen, Posten $id');
        expect(einnahmen[id]!.betrag, closeTo(betrag, 0.005), reason: 'Einnahmen, Posten $id');
        expect(einnahmen[id]!.geplant, closeTo(geplant, 0.005));
      }
    });
  });

  group('Beschreibung der Abbuchung', () {
    test('bis 60 Zeichen bleibt sie ganz, darüber wird sie mit „…“ gekürzt', () {
      final sechzig = 'a' * 60;
      expect(abbuchungsbeschreibung(sechzig), sechzig);
      expect(abbuchungsbeschreibung('${sechzig}b'), '$sechzig…');
    });

    test('Leerraum wird zusammengezogen und am Rand entfernt', () {
      expect(abbuchungsbeschreibung('  Miete\n12/2026  '), 'Miete 12/2026');
      expect(abbuchungsbeschreibung('Miete \t  Dezember'), 'Miete Dezember');
      expect(abbuchungsbeschreibung(' \n\t '), '');
    });

    test('ein Emoji zählt als ein Zeichen', () {
      final text = '${'a' * 59}👨‍👩‍👧';
      expect(abbuchungsbeschreibung(text), text);
      expect(abbuchungsbeschreibung('${text}x'), '$text…');
    });
  });
}
