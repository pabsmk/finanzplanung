// Abschnitte von Ausgaben und Verträgen, deren Geld auf einem eigenen Konto bleibt.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/jahresplan/eigene_konten.dart';
import 'package:finanzplanung/domain/jahresplan/jahresplan.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

const tagesgeldId = 4;

Planzielkonto tagesgeld({DateTime? ab, double stand = 10000, DateTime? geschlossenAm}) => (
      id: tagesgeldId,
      anfang: ab == null ? null : (stand: stand, am: ab),
      geschlossenAm: geschlossenAm,
    );

/// Die Sparrate über 300 € ohne Beginn und Ende.
const sparrate = (monatlich: 300.0, beginn: null, ende: null);

Zielkontoabschnitte aufTagesgeld(List<PlanPosten> abschnitte) =>
    (zielkontoId: tagesgeldId, abschnitte: abschnitte);

void main() {
  group('was nichts liefert', () {
    test('ohne Zielkonto', () {
      final ergebnis = abschnitteAufEigeneKonten(
        posten: [(zielkontoId: null, abschnitte: const [sparrate])],
        vertraege: [(zielkontoId: null, abschnitte: const [sparrate])],
        konten: [tagesgeld(ab: tag(2027, 1, 1))],
      );
      expect(ergebnis, isEmpty);
    });

    test('ein unbekanntes Zielkonto', () {
      final ergebnis = abschnitteAufEigeneKonten(
        posten: [(zielkontoId: 99, abschnitte: const [sparrate])],
        konten: [tagesgeld(ab: tag(2027, 1, 1))],
      );
      expect(ergebnis, isEmpty);
    });

    test('ein Zielkonto ohne Anfangsstand – auch wenn es geschlossen ist', () {
      expect(
        abschnitteAufEigeneKonten(posten: [aufTagesgeld([sparrate])], konten: [tagesgeld()]),
        isEmpty,
      );
      expect(
        abschnitteAufEigeneKonten(
          vertraege: [aufTagesgeld([sparrate])],
          konten: [tagesgeld(geschlossenAm: tag(2027, 9, 30))],
        ),
        isEmpty,
      );
    });

    test('ohne Konten', () {
      expect(
        abschnitteAufEigeneKonten(posten: [aufTagesgeld([sparrate])], konten: const []),
        isEmpty,
      );
    });
  });

  group('Beginn: erster Monat, an dessen Ende das Konto zählt', () {
    List<PlanPosten> ab(DateTime anfangsdatum, [PlanPosten abschnitt = sparrate]) =>
        abschnitteAufEigeneKonten(
          posten: [aufTagesgeld([abschnitt])],
          konten: [tagesgeld(ab: anfangsdatum)],
        );

    test('Anfangsdatum am 01.01.: das Konto zählt schon am 31.12. davor', () {
      expect(ab(tag(2027, 1, 1)), [(monatlich: 300.0, beginn: tag(2026, 12, 1), ende: null)]);
    });

    test('Anfangsdatum mitten im Juli: ab Juli', () {
      expect(ab(tag(2027, 7, 15)), [(monatlich: 300.0, beginn: tag(2027, 7, 1), ende: null)]);
      expect(ab(tag(2027, 7, 2)), [(monatlich: 300.0, beginn: tag(2027, 7, 1), ende: null)]);
      expect(ab(tag(2027, 7, 31)), [(monatlich: 300.0, beginn: tag(2027, 7, 1), ende: null)]);
    });

    test('Anfangsdatum am 01.07.: der Anfangsstand gilt schon am 30.06., also ab Juni', () {
      expect(ab(tag(2027, 7, 1)), [(monatlich: 300.0, beginn: tag(2027, 6, 1), ende: null)]);
    });

    test('ein späterer Beginn des Abschnitts bleibt', () {
      final abschnitt = (monatlich: 300.0, beginn: tag(2027, 9, 15), ende: tag(2028, 3, 31));
      expect(ab(tag(2027, 7, 15), abschnitt), [abschnitt]);
    });

    test('ein früherer Beginn rückt vor, das Ende bleibt', () {
      final abschnitt = (monatlich: 300.0, beginn: tag(2026, 4, 1), ende: tag(2027, 10, 31));
      expect(
        ab(tag(2027, 7, 15), abschnitt),
        [(monatlich: 300.0, beginn: tag(2027, 7, 1), ende: tag(2027, 10, 31))],
      );
    });

    test('ein Abschnitt, der endet, bevor das Konto zählt, fällt weg', () {
      final abschnitt = (monatlich: 300.0, beginn: null, ende: tag(2027, 5, 31));
      expect(ab(tag(2027, 7, 15), abschnitt), isEmpty);
      // Endet er im ersten gezählten Monat, zählt dieser Monat noch.
      final bisJuli = (monatlich: 300.0, beginn: null, ende: tag(2027, 7, 3));
      expect(
        ab(tag(2027, 7, 15), bisJuli),
        [(monatlich: 300.0, beginn: tag(2027, 7, 1), ende: tag(2027, 7, 3))],
      );
    });
  });

  group('Ende: letztes Monatsende, das nicht nach dem Schließtag liegt', () {
    List<PlanPosten> bis(DateTime geschlossenAm, [PlanPosten abschnitt = sparrate]) =>
        abschnitteAufEigeneKonten(
          posten: [aufTagesgeld([abschnitt])],
          konten: [tagesgeld(ab: tag(2027, 1, 1), geschlossenAm: geschlossenAm)],
        );

    test('geschlossen am 15.09.: der September zählt nicht mehr', () {
      expect(
        bis(tag(2027, 9, 15)),
        [(monatlich: 300.0, beginn: tag(2026, 12, 1), ende: tag(2027, 8, 31))],
      );
    });

    test('geschlossen am 30.09.: der September zählt noch', () {
      expect(
        bis(tag(2027, 9, 30)),
        [(monatlich: 300.0, beginn: tag(2026, 12, 1), ende: tag(2027, 9, 30))],
      );
    });

    test('geschlossen am 01.10.: der Oktober zählt nicht', () {
      expect(
        bis(tag(2027, 10, 1)),
        [(monatlich: 300.0, beginn: tag(2026, 12, 1), ende: tag(2027, 9, 30))],
      );
    });

    test('Ende im Februar eines Schaltjahrs', () {
      expect(
        bis(tag(2028, 2, 29)),
        [(monatlich: 300.0, beginn: tag(2026, 12, 1), ende: tag(2028, 2, 29))],
      );
      expect(
        bis(tag(2028, 2, 28)),
        [(monatlich: 300.0, beginn: tag(2026, 12, 1), ende: tag(2028, 1, 31))],
      );
    });

    test('eine Uhrzeit am Schließtag ändert den Tag nicht', () {
      expect(
        bis(DateTime.utc(2027, 9, 30, 18)),
        [(monatlich: 300.0, beginn: tag(2026, 12, 1), ende: tag(2027, 9, 30))],
      );
    });

    test('ein früheres Ende des Abschnitts bleibt', () {
      final abschnitt = (monatlich: 300.0, beginn: tag(2027, 2, 1), ende: tag(2027, 5, 31));
      expect(bis(tag(2027, 9, 15), abschnitt), [abschnitt]);
    });

    test('ein Abschnitt, der erst nach dem Schließen beginnt, fällt weg', () {
      final abschnitt = (monatlich: 300.0, beginn: tag(2027, 9, 1), ende: null);
      expect(bis(tag(2027, 9, 15), abschnitt), isEmpty);
    });
  });

  test('Beginn im Juli und Schließen im September zusammen', () {
    List<PlanPosten> mit(DateTime geschlossenAm) => abschnitteAufEigeneKonten(
          posten: [aufTagesgeld([sparrate])],
          konten: [tagesgeld(ab: tag(2027, 7, 15), geschlossenAm: geschlossenAm)],
        );
    expect(mit(tag(2027, 9, 15)), [
      (monatlich: 300.0, beginn: tag(2027, 7, 1), ende: tag(2027, 8, 31)),
    ]);
    expect(mit(tag(2027, 9, 30)), [
      (monatlich: 300.0, beginn: tag(2027, 7, 1), ende: tag(2027, 9, 30)),
    ]);
    // Geschlossen im Monat des Beginns: es bleibt kein Monat.
    expect(mit(tag(2027, 7, 20)), isEmpty);
  });

  test('Abschnitte eines Betragsverlaufs: jeder für sich', () {
    final ergebnis = abschnitteAufEigeneKonten(
      posten: [
        aufTagesgeld([
          (monatlich: 300.0, beginn: tag(2026, 1, 1), ende: tag(2027, 3, 31)),
          (monatlich: 350.0, beginn: tag(2027, 4, 1), ende: null),
        ]),
      ],
      konten: [tagesgeld(ab: tag(2027, 5, 15))],
    );
    expect(ergebnis, [(monatlich: 350.0, beginn: tag(2027, 5, 1), ende: null)]);
  });

  test('Posten zuerst, dann Verträge, je in ihrer Reihenfolge; je Eintrag sein Konto', () {
    const giro = 1;
    final ergebnis = abschnitteAufEigeneKonten(
      posten: [
        aufTagesgeld([(monatlich: 300.0, beginn: tag(2027, 1, 1), ende: null)]),
        (zielkontoId: null, abschnitte: const [(monatlich: 999.0, beginn: null, ende: null)]),
        aufTagesgeld([(monatlich: 50.0, beginn: tag(2027, 3, 1), ende: null)]),
      ],
      vertraege: [
        (
          zielkontoId: giro,
          abschnitte: const [(monatlich: 120.0, beginn: null, ende: null)],
        ),
      ],
      konten: [
        tagesgeld(ab: tag(2027, 1, 1)),
        (id: giro, anfang: (stand: 2000.0, am: tag(2026, 6, 10)), geschlossenAm: null),
      ],
    );
    expect(ergebnis, [
      (monatlich: 300.0, beginn: tag(2027, 1, 1), ende: null),
      (monatlich: 50.0, beginn: tag(2027, 3, 1), ende: null),
      (monatlich: 120.0, beginn: tag(2026, 6, 1), ende: null),
    ]);
  });

  test('die Kontoart zählt nicht: auch ein Konto mit negativem Stand nimmt Geld auf', () {
    // Das Zielkonto kennt nur id, Anfang und Schließtag. Wird ein Sparkonto
    // später zum Girokonto oder steht es im Minus, bleibt die Ausgabe neutral.
    final ergebnis = abschnitteAufEigeneKonten(
      posten: [aufTagesgeld([sparrate])],
      konten: [tagesgeld(ab: tag(2027, 1, 1), stand: -300)],
    );
    expect(ergebnis, [(monatlich: 300.0, beginn: tag(2026, 12, 1), ende: null)]);
  });

  test('Monat für Monat: zählt genau, wenn das Konto am Monatsende zählt', () {
    // Gegenprobe über den Zustand des Kontos statt über die Kappung.
    final abschnitte = <PlanPosten>[
      sparrate,
      (monatlich: 300.0, beginn: tag(2027, 4, 10), ende: tag(2027, 10, 5)),
    ];
    final anfaenge = [
      tag(2026, 11, 30), tag(2027, 1, 1), tag(2027, 3, 1), tag(2027, 3, 2), tag(2027, 6, 30),
    ];
    final schliesstage = <DateTime?>[
      null, tag(2027, 2, 28), tag(2027, 5, 31), tag(2027, 8, 1), tag(2027, 11, 29),
    ];
    for (final am in anfaenge) {
      for (final zu in schliesstage) {
        final konto = tagesgeld(ab: am, geschlossenAm: zu);
        for (final original in abschnitte) {
          final ergebnis = abschnitteAufEigeneKonten(
            posten: [aufTagesgeld([original])],
            konten: [konto],
          );
          for (var m = 1; m <= 12; m++) {
            final monat = tag(2027, m, 1);
            final ende = eomonth(monat);
            final erwartet =
                aktivImMonat(beginn: original.beginn, ende: original.ende, monat: monat) &&
                    kontozustandAm(konto.anfang, ende) == Kontozustand.zaehlt &&
                    (zu == null || !ende.isAfter(zu));
            final ist =
                ergebnis.any((a) => aktivImMonat(beginn: a.beginn, ende: a.ende, monat: monat));
            expect(ist, erwartet, reason: 'Anfang $am, geschlossen $zu, $original, Monat $m');
          }
        }
      }
    }
  });
}
