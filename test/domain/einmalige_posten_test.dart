import 'dart:typed_data';

import 'package:finanzplanung/domain/jahresplan/einmalige_posten.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t, [int stunde = 0, int minute = 0]) =>
    DateTime.utc(j, m, t, stunde, minute);

/// Die Bits einer Zahl – so fällt auch der Unterschied zwischen 0.0 und -0.0
/// auf.
int bits(double d) => (ByteData(8)..setFloat64(0, d)).getInt64(0);

void main() {
  // Stichtag und Tag „offen ab“ der Grenzfälle.
  final s = tag(2026, 12, 20);
  final a = tag(2026, 12, 1);

  Postenzustand zustand(
    DateTime? faellig, {
    DateTime? bezahlt,
    DateTime? stichtag,
    DateTime? offenAb,
    bool ohneOffenAb = false,
  }) =>
      postenzustand(
        faelligAm: faellig,
        bezahltAm: bezahlt,
        stichtag: stichtag ?? s,
        offenAb: ohneOffenAb ? null : offenAb ?? a,
      );

  group('Zustand nach der Regeltabelle', () {
    test('mit „bezahlt am“ ist der Posten bezahlt – vor allen anderen Regeln', () {
      expect(zustand(tag(2026, 12, 19), bezahlt: tag(2026, 12, 19)), Postenzustand.bezahlt);
      expect(zustand(tag(2026, 11, 30), bezahlt: tag(2026, 12, 2)), Postenzustand.bezahlt);
      expect(zustand(tag(2027, 1, 5), bezahlt: tag(2026, 12, 2)), Postenzustand.bezahlt);
      expect(
        zustand(tag(2026, 12, 19), bezahlt: tag(2026, 12, 19), ohneOffenAb: true),
        Postenzustand.bezahlt,
      );
    });

    test('ohne Fälligkeit und ohne „bezahlt am“ offen', () {
      expect(zustand(null), Postenzustand.offen);
      expect(zustand(null, ohneOffenAb: true), Postenzustand.offen);
    });

    test('Fälligkeit am Stichtag oder später: offen', () {
      expect(zustand(tag(2026, 12, 20)), Postenzustand.offen);
      expect(zustand(tag(2026, 12, 21)), Postenzustand.offen);
      expect(zustand(tag(2026, 12, 21), ohneOffenAb: true), Postenzustand.offen);
    });

    test('ohne Tag „offen ab“ ist ein vergangener Posten früher', () {
      expect(zustand(tag(2026, 12, 19), ohneOffenAb: true), Postenzustand.frueher);
    });

    test('Fälligkeit vor dem Tag „offen ab“: früher', () {
      expect(zustand(tag(2026, 11, 30)), Postenzustand.frueher);
    });

    test('Fälligkeit ab dem Tag „offen ab“ und vor dem Stichtag: überfällig', () {
      expect(zustand(tag(2026, 12, 1)), Postenzustand.ueberfaellig);
      expect(zustand(tag(2026, 12, 19)), Postenzustand.ueberfaellig);
    });
  });

  group('Grenzfälle am 20.12.2026 mit „offen ab“ 01.12.2026', () {
    test('fällig 30.11., nicht bezahlt: früher', () {
      expect(zustand(tag(2026, 11, 30)), Postenzustand.frueher);
    });

    test('fällig am Tag „offen ab“, nicht bezahlt: überfällig', () {
      expect(zustand(tag(2026, 12, 1)), Postenzustand.ueberfaellig);
    });

    test('fällig gestern, nicht bezahlt: überfällig', () {
      expect(zustand(tag(2026, 12, 19)), Postenzustand.ueberfaellig);
    });

    test('fällig am Stichtag: offen', () {
      expect(zustand(tag(2026, 12, 20)), Postenzustand.offen);
    });

    test('fällig im nächsten Jahr: offen', () {
      expect(zustand(tag(2027, 1, 5)), Postenzustand.offen);
    });

    test('ohne Fälligkeit, nicht bezahlt: offen', () {
      expect(zustand(null), Postenzustand.offen);
    });

    test('ohne Fälligkeit, bezahlt: bezahlt', () {
      expect(zustand(null, bezahlt: tag(2026, 12, 3)), Postenzustand.bezahlt);
    });

    test('bezahlt vor der Fälligkeit: bezahlt', () {
      expect(zustand(tag(2026, 12, 10), bezahlt: tag(2026, 11, 28)), Postenzustand.bezahlt);
    });

    test('bezahlt an einem künftigen Tag im Folgejahr: bezahlt', () {
      expect(zustand(tag(2026, 12, 10), bezahlt: tag(2027, 1, 2)), Postenzustand.bezahlt);
    });

    test('Tag „offen ab“ fehlt oder ist unlesbar: früher', () {
      expect(zustand(tag(2026, 12, 19), ohneOffenAb: true), Postenzustand.frueher);
      for (final text in ['', '2026-02-30', ' 2026-12-01']) {
        expect(
          postenzustand(
            faelligAm: tag(2026, 12, 19),
            bezahltAm: null,
            stichtag: s,
            offenAb: offenAbAusText(text),
          ),
          Postenzustand.frueher,
          reason: '„$text“',
        );
      }
    });

    test('„offen ab“ nach dem Stichtag: vergangen ist früher, künftig offen', () {
      final spaeter = tag(2027, 2, 1);
      expect(zustand(tag(2026, 12, 19), offenAb: spaeter), Postenzustand.frueher);
      expect(zustand(tag(2026, 12, 28), offenAb: spaeter), Postenzustand.offen);
    });

    test('„offen ab“ gleich der Fälligkeit: überfällig', () {
      expect(
        zustand(tag(2026, 12, 10), offenAb: tag(2026, 12, 10)),
        Postenzustand.ueberfaellig,
      );
    });

    test('„offen ab“ gleich dem Stichtag: gestern fällig ist früher', () {
      expect(zustand(tag(2026, 12, 19), offenAb: s), Postenzustand.frueher);
      expect(zustand(tag(2026, 12, 20), offenAb: s), Postenzustand.offen);
    });
  });

  group('Jahreswechsel und Schaltjahr', () {
    test('am 1. Januar ist ein Posten vom 31. Dezember überfällig', () {
      expect(
        zustand(tag(2026, 12, 31), stichtag: tag(2027, 1, 1), offenAb: tag(2026, 12, 31)),
        Postenzustand.ueberfaellig,
      );
    });

    test('„offen ab“ am 29. Februar: der Tag davor ist früher', () {
      final stichtag = tag(2028, 3, 1);
      final offenAb = tag(2028, 2, 29);
      expect(
        zustand(tag(2028, 2, 29), stichtag: stichtag, offenAb: offenAb),
        Postenzustand.ueberfaellig,
      );
      expect(
        zustand(tag(2028, 2, 28), stichtag: stichtag, offenAb: offenAb),
        Postenzustand.frueher,
      );
    });
  });

  group('Uhrzeiten zählen nicht', () {
    test('Uhrzeit am Stichtag: am Stichtag fällig bleibt offen', () {
      expect(
        zustand(tag(2026, 12, 20), stichtag: tag(2026, 12, 20, 18)),
        Postenzustand.offen,
      );
    });

    test('Uhrzeit an der Fälligkeit: morgens fällig, abends Stichtag – offen', () {
      expect(
        zustand(tag(2026, 12, 20, 10), stichtag: tag(2026, 12, 20, 12)),
        Postenzustand.offen,
      );
      expect(zustand(tag(2026, 11, 30, 23, 59)), Postenzustand.frueher);
      expect(zustand(tag(2026, 12, 19, 23, 59)), Postenzustand.ueberfaellig);
    });

    test('Uhrzeit am Tag „offen ab“: am selben Tag fällig ist überfällig', () {
      expect(
        zustand(tag(2026, 12, 1), offenAb: tag(2026, 12, 1, 12)),
        Postenzustand.ueberfaellig,
      );
      expect(
        zustand(tag(2026, 12, 1, 6), offenAb: tag(2026, 12, 1, 12)),
        Postenzustand.ueberfaellig,
      );
    });

    test('ein Tag in Ortszeit gilt mit seinem Kalendertag', () {
      expect(
        zustand(DateTime(2026, 12, 20, 8), stichtag: DateTime(2026, 12, 20, 22)),
        Postenzustand.offen,
      );
      expect(
        zustand(DateTime(2026, 12, 1), offenAb: DateTime(2026, 12, 1, 23)),
        Postenzustand.ueberfaellig,
      );
    });
  });

  group('Vorbelegung von „Bezahlt am“', () {
    DateTime vorgabe(DateTime? faellig, {DateTime? bezahlt, DateTime? stichtag}) {
      final heute = stichtag ?? s;
      return vorgabeBezahltAm(
        faelligAm: faellig,
        bezahltAm: bezahlt,
        zustand: zustand(faellig, bezahlt: bezahlt, stichtag: heute),
        stichtag: heute,
      );
    }

    test('früher: die Fälligkeit', () {
      expect(zustand(tag(2026, 11, 14)), Postenzustand.frueher);
      expect(vorgabe(tag(2026, 11, 14)), tag(2026, 11, 14));
    });

    test('überfällig: heute', () {
      expect(zustand(tag(2026, 12, 5)), Postenzustand.ueberfaellig);
      expect(vorgabe(tag(2026, 12, 5)), tag(2026, 12, 20));
    });

    test('offen: heute, auch ohne Fälligkeit', () {
      expect(vorgabe(tag(2027, 1, 15)), tag(2026, 12, 20));
      expect(vorgabe(null), tag(2026, 12, 20));
    });

    test('bezahlt: der eingetragene Tag', () {
      expect(vorgabe(tag(2026, 12, 10), bezahlt: tag(2026, 12, 3)), tag(2026, 12, 3));
    });

    test('immer ohne Uhrzeit', () {
      final heute = DateTime(2026, 12, 20, 21, 30);
      final ueberfaellig = vorgabe(tag(2026, 12, 5), stichtag: heute);
      expect(ueberfaellig, tag(2026, 12, 20));
      expect(ueberfaellig.isUtc, isTrue);
      expect(vorgabe(null, stichtag: heute), tag(2026, 12, 20));
      expect(vorgabe(tag(2026, 11, 14, 9, 15)), tag(2026, 11, 14));
      expect(vorgabe(null, bezahlt: DateTime(2026, 12, 3, 17, 45)), tag(2026, 12, 3));
    });
  });

  group('wirksamer Tag', () {
    test('ohne „bezahlt am“ die Fälligkeit', () {
      expect(wirksamerTag(faelligAm: tag(2026, 3, 15), bezahltAm: null), tag(2026, 3, 15));
      expect(wirksamerTag(faelligAm: null, bezahltAm: null), isNull);
    });

    test('mit „bezahlt am“ der Tag der Zahlung, auch ohne Fälligkeit', () {
      expect(
        wirksamerTag(faelligAm: tag(2026, 12, 15), bezahltAm: tag(2027, 1, 10)),
        tag(2027, 1, 10),
      );
      expect(wirksamerTag(faelligAm: null, bezahltAm: tag(2026, 4, 2)), tag(2026, 4, 2));
    });
  });

  group('wirksamer Betrag', () {
    void gleichesBit(double ergebnis, double erwartet) {
      expect(identical(ergebnis, erwartet), isTrue);
      expect(bits(ergebnis), bits(erwartet));
    }

    test('ohne „bezahlt am“ der Plan, Bit für Bit', () {
      for (final plan in [-200.0, 0.1 + 0.2, -0.0, 0.0, 1e-300, -242.25]) {
        gleichesBit(wirksamerBetrag(betrag: plan, bezahltAm: null, istBetrag: null), plan);
      }
    });

    test('ein tatsächlicher Betrag ohne „bezahlt am“ wird übergangen', () {
      for (final plan in [-200.0, 0.1 + 0.2, -0.0]) {
        gleichesBit(wirksamerBetrag(betrag: plan, bezahltAm: null, istBetrag: -238.9), plan);
      }
    });

    test('bezahlt ohne tatsächlichen Betrag: der Plan, Bit für Bit', () {
      for (final plan in [-200.0, 0.1 + 0.2, -0.0]) {
        gleichesBit(
          wirksamerBetrag(betrag: plan, bezahltAm: tag(2026, 5, 20), istBetrag: null),
          plan,
        );
      }
    });

    test('bezahlt mit tatsächlichem Betrag: dieser', () {
      expect(
        wirksamerBetrag(betrag: -400, bezahltAm: tag(2026, 5, 20), istBetrag: -430),
        -430,
      );
      gleichesBit(
        wirksamerBetrag(betrag: -200, bezahltAm: tag(2026, 5, 20), istBetrag: -0.0),
        -0.0,
      );
    });

    test('ein tatsächlicher Betrag von 0 zählt als 0', () {
      gleichesBit(
        wirksamerBetrag(betrag: -200, bezahltAm: tag(2026, 5, 20), istBetrag: 0.0),
        0.0,
      );
    });

    test('ein Guthaben statt der geplanten Nachzahlung zählt mit seinem Vorzeichen', () {
      expect(wirksamerBetrag(betrag: -200, bezahltAm: tag(2026, 5, 20), istBetrag: 30), 30);
    });
  });

  group('Unterschied zwischen Ist und Plan', () {
    test('nicht bezahlt: keiner', () {
      expect(postenunterschied(betrag: -200, bezahltAm: null, istBetrag: null), isNull);
      expect(postenunterschied(betrag: -200, bezahltAm: null, istBetrag: -238.9), isNull);
    });

    test('bezahlt wie geplant: 0', () {
      expect(postenunterschied(betrag: -200, bezahltAm: tag(2026, 12, 3), istBetrag: null), 0);
    });

    test('mehr nachgezahlt: negativ', () {
      expect(
        postenunterschied(betrag: -200, bezahltAm: tag(2026, 12, 3), istBetrag: -238.9),
        closeTo(-38.9, 1e-9),
      );
    });

    test('Guthaben statt Nachzahlung: positiv', () {
      expect(postenunterschied(betrag: -200, bezahltAm: tag(2026, 12, 3), istBetrag: 30), 230);
    });

    test('tatsächlich 0 statt einer Nachzahlung: der Plan ohne Vorzeichen', () {
      expect(postenunterschied(betrag: -200, bezahltAm: tag(2026, 12, 3), istBetrag: 0), 200);
    });
  });

  group('Unterschied bei einem Plan mit mehr Nachkommastellen', () {
    final bezahlt = tag(2026, 12, 3);
    double? unterschied(double plan, double? ist) =>
        postenunterschied(betrag: plan, bezahltAm: bezahlt, istBetrag: ist);

    test('gleich aussehende Beträge: 0', () {
      expect(unterschied(-100.005, -100), 0);
      expect(unterschied(100.005, 100), 0);
      expect(unterschied(60.125, 60.13), 0);
      expect(unterschied(-242.2537, null), 0);
    });

    test('sonst der Unterschied dessen, was dasteht – nie unter einem Cent', () {
      // -1,125 steht als -1,13 da, ungerundet läge -1,12 nur 0,0049999… weg.
      expect(unterschied(-1.125, -1.12), closeTo(0.01, 1e-9));
      expect(unterschied(1.125, 1.12), closeTo(-0.01, 1e-9));
      expect(unterschied(-100.005, -100.01), closeTo(-0.01, 1e-9));
      expect(unterschied(-242.2537, -260), closeTo(-17.75, 1e-9));
    });

    test('0 genau dann, wenn keine Abweichung gesehen wird', () {
      for (final plan in [-100.005, -99.995, -1.125, 1.125, 0.375, 2.675, -242.2537, 1e9 + 0.005]) {
        for (final schritt in [-2, -1, 0, 1, 2]) {
          final ist = (plan * 100).roundToDouble() / 100 + schritt / 100;
          expect(
            unterschied(plan, ist) == 0,
            !weichtVomPlanAb(betrag: plan, istBetrag: ist),
            reason: 'Plan $plan, Ist $ist',
          );
        }
      }
    });
  });

  group('Abweichung vom Plan', () {
    bool weicht(double plan, double? ist) => weichtVomPlanAb(betrag: plan, istBetrag: ist);

    test('ohne tatsächlichen Betrag nie', () {
      expect(weicht(-200, null), isFalse);
    });

    test('verglichen auf den Cent gerundet', () {
      expect(weicht(-200, -200), isFalse);
      expect(weicht(-200, -200.004), isFalse);
      expect(weicht(-200, -200.01), isTrue);
      expect(weicht(-200, -199.99), isTrue);
      expect(weicht(-200, 0), isTrue);
      expect(weicht(-200, 200), isTrue);
    });

    test('ein Plan mit drei Nachkommastellen gegen ein gleich aussehendes Ist: keine', () {
      // -100,005 liegt als Gleitkommazahl knapp über -100,005 und steht als
      // -100,00 da; der Unterschied zu -100 ist 0,0049999… .
      expect(weicht(-100.005, -100), isFalse);
      expect(weicht(100.005, 100), isFalse);
      expect(weicht(-100.005, -100.01), isTrue);
      expect(weicht(60.125, 60.13), isFalse);
      expect(weicht(60.125, 60.12), isTrue);
    });
  });

  group('Betrag bei der Übernahme ins Folgejahr', () {
    final bezahlt = tag(2026, 12, 3);

    test('nicht bezahlt: der Plan', () {
      expect(uebernahmebetrag(betrag: -200, bezahltAm: null, istBetrag: null), -200);
    });

    test('ein tatsächlicher Betrag ohne „bezahlt am“ zählt nicht', () {
      expect(uebernahmebetrag(betrag: -200, bezahltAm: null, istBetrag: -238.9), -200);
    });

    test('bezahlt wie geplant: der Plan', () {
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: null), -200);
    });

    test('bezahlt mit tatsächlichem Betrag: dieser', () {
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: -238.9), -238.9);
    });

    test('tatsächlich 0: der Plan', () {
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: 0), -200);
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: -0.0), -200);
    });

    test('anderes Vorzeichen als geplant: der tatsächliche Betrag', () {
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: 30), 30);
    });

    test('ab einem halben Cent zählt der tatsächliche Betrag', () {
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: 0.005), 0.005);
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: -0.005), -0.005);
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: 0.0049), -200);
      expect(uebernahmebetrag(betrag: -200, bezahltAm: bezahlt, istBetrag: -0.0049), -200);
    });
  });

  group('Tag „offen ab“ aus dem Text', () {
    test('ein gültiger Tag', () {
      final t = offenAbAusText('2026-12-20');
      expect(t, tag(2026, 12, 20));
      expect(t!.isUtc, isTrue);
    });

    test('ohne Wert oder leer: keiner', () {
      expect(offenAbAusText(null), isNull);
      expect(offenAbAusText(''), isNull);
    });

    test('Leerzeichen davor oder dahinter: keiner', () {
      expect(offenAbAusText(' 2026-12-20'), isNull);
      expect(offenAbAusText('2026-12-20 '), isNull);
      expect(offenAbAusText(' 2026-12-20 '), isNull);
      expect(offenAbAusText('2026-12-20\n'), isNull);
    });

    test('kein echter Kalendertag: keiner', () {
      expect(offenAbAusText('2026-02-30'), isNull);
      expect(offenAbAusText('2026-13-01'), isNull);
    });

    test('29. Februar nur im Schaltjahr', () {
      expect(offenAbAusText('2028-02-29'), tag(2028, 2, 29));
      expect(offenAbAusText('2027-02-29'), isNull);
    });

    test('falsches Format: keiner', () {
      expect(offenAbAusText('20.12.2026'), isNull);
      expect(offenAbAusText('2026-12-2'), isNull);
      expect(offenAbAusText('2026/12/20'), isNull);
    });

    test('mit angehängter Uhrzeit: keiner', () {
      expect(offenAbAusText('2026-12-20T10:00'), isNull);
      expect(offenAbAusText('2026-12-20 10:00:00'), isNull);
    });
  });

  group('Summe der überfälligen Posten', () {
    test('leer: 0 Posten, 0,00', () {
      final summe = ueberfaelligeSumme(const []);
      expect(summe.anzahl, 0);
      expect(bits(summe.summe), bits(0.0));
    });

    test('gemischte Vorzeichen: Nachzahlung und Guthaben', () {
      final summe = ueberfaelligeSumme([
        (faelligAm: tag(2026, 10, 15), betrag: -300),
        (faelligAm: tag(2026, 11, 2), betrag: 50),
      ]);
      expect(summe, (anzahl: 2, summe: -250.0));
    });

    test('addiert in der gegebenen Reihenfolge', () {
      UeberfaelligerPosten p(double betrag) => (faelligAm: tag(2026, 10, 15), betrag: betrag);
      final vorn = ueberfaelligeSumme([p(0.1), p(0.2), p(0.3)]);
      final hinten = ueberfaelligeSumme([p(0.3), p(0.2), p(0.1)]);
      expect(bits(vorn.summe), bits((0.1 + 0.2) + 0.3));
      expect(bits(hinten.summe), bits((0.3 + 0.2) + 0.1));
      expect(vorn.summe, isNot(hinten.summe));
      expect(vorn.anzahl, 3);
    });
  });
}
