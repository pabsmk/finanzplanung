import 'package:finanzplanung/domain/vermoegen/jahresendstand.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime tag(int jahr, int monat, int t) => DateTime.utc(jahr, monat, t);

  group('Werte von jetzt', () {
    test('Summen, davon liquide, Girokonten und Sparziele', () {
      final werte = standwerte(
        positionen: const [
          (art: 'Girokonto', stand: 2000.5, liquide: true),
          (art: 'Girokonto', stand: 300, liquide: false),
          (art: 'Tagesgeld', stand: 12000, liquide: true),
          (art: 'Sachwerte', stand: 14500, liquide: false),
        ],
        bereitsGespart: const [800, 1250.25],
        artGirokonto: 'Girokonto',
      );
      expect(werte, (vermoegen: 28800.5, liquide: 14000.5, kontostand: 2300.5, sparziele: 2050.25));
    });

    test('ohne Girokonto und Sparziele bleiben diese leer, ein Stand von 0 nicht', () {
      expect(
        standwerte(positionen: const [], bereitsGespart: const [], artGirokonto: 'Girokonto'),
        (vermoegen: 0.0, liquide: 0.0, kontostand: null, sparziele: null),
      );
      expect(
        standwerte(
          positionen: const [(art: 'Girokonto', stand: 0, liquide: true)],
          bereitsGespart: const [0],
          artGirokonto: 'Girokonto',
        ),
        (vermoegen: 0.0, liquide: 0.0, kontostand: 0.0, sparziele: 0.0),
      );
    });
  });

  group('vorgeschlagenes Monatsende', () {
    final faelle = [
      (tag(2026, 12, 30), tag(2026, 11, 30)),
      (tag(2026, 12, 31), tag(2026, 12, 31)),
      (tag(2027, 1, 1), tag(2026, 12, 31)),
      (tag(2027, 2, 28), tag(2027, 2, 28)),
      (tag(2028, 2, 28), tag(2028, 1, 31)),
      (tag(2028, 2, 29), tag(2028, 2, 29)),
      (tag(2027, 3, 1), tag(2027, 2, 28)),
    ];
    for (final (stichtag, erwartet) in faelle) {
      test('am $stichtag: $erwartet', () {
        expect(vorgeschlagenesMonatsende(stichtag), erwartet);
      });
    }

    test('mit Uhrzeit und in Ortszeit zählt nur der Kalendertag', () {
      expect(vorgeschlagenesMonatsende(DateTime(2026, 12, 31, 23, 59)), tag(2026, 12, 31));
      expect(vorgeschlagenesMonatsende(DateTime(2027, 1, 1, 0, 1)), tag(2026, 12, 31));
    });
  });

  group('zulässiges Monatsende', () {
    final stichtag = tag(2026, 12, 6);
    final faelle = [
      (tag(2026, 11, 30), true),
      (tag(2026, 12, 31), true),
      (tag(2026, 12, 1), true),
      (tag(2027, 1, 31), false),
      (tag(2025, 12, 31), true),
    ];
    for (final (monat, erwartet) in faelle) {
      test('$monat am $stichtag: $erwartet', () {
        expect(monatsendeZulaessig(monat, stichtag), erwartet);
      });
    }
  });

  group('Tag der Schulden', () {
    final faelle = [
      // Monatsende, Stichtag, Tag der Schulden
      (tag(2026, 11, 30), tag(2026, 12, 6), tag(2026, 11, 30)),
      (tag(2026, 12, 31), tag(2026, 12, 6), tag(2026, 12, 6)),
      (tag(2026, 12, 31), tag(2026, 12, 31), tag(2026, 12, 31)),
      (tag(2026, 12, 31), tag(2027, 1, 2), tag(2026, 12, 31)),
      // Ein beliebiger Tag im Monat zählt als dessen Ende.
      (tag(2026, 10, 5), tag(2026, 12, 6), tag(2026, 10, 31)),
    ];
    for (final (monat, stichtag, erwartet) in faelle) {
      test('$monat am $stichtag: $erwartet', () {
        expect(schuldentag(monat, stichtag), erwartet);
      });
    }

    test('der Stichtag zählt ohne Uhrzeit', () {
      expect(schuldentag(tag(2026, 12, 31), DateTime(2026, 12, 6, 15)), tag(2026, 12, 6));
    });
  });

  test('Jahresende', () {
    expect(jahresende(2026), tag(2026, 12, 31));
  });

  group('Lage zum Jahresende', () {
    const Dezemberstand vonHand = (automatischAm: null);
    final vonSelbst = (automatischAm: tag(2027, 1, 2));
    const p = 2026;
    final faelle = <(DateTime, int, Dezemberstand?, bool, Jahresendlage)>[
      // Stichtag, Planjahr, Dezember-Stand, etwas festzuhalten, Lage
      (tag(2026, 12, 30), p, null, true, Jahresendlage.keine),
      (tag(2026, 12, 30), p, vonSelbst, true, Jahresendlage.keine),
      (tag(2026, 12, 31), p, null, true, Jahresendlage.festhalten),
      (tag(2026, 12, 31), p, vonHand, true, Jahresendlage.keine),
      (tag(2026, 12, 31), p, vonSelbst, true, Jahresendlage.pruefen),
      (tag(2026, 12, 31), p, null, false, Jahresendlage.keine),
      (tag(2027, 1, 1), p, null, true, Jahresendlage.festhalten),
      (tag(2027, 1, 1), p, vonSelbst, true, Jahresendlage.pruefen),
      (tag(2027, 1, 1), p, vonHand, true, Jahresendlage.keine),
      (tag(2027, 1, 1), p, vonSelbst, false, Jahresendlage.keine),
      (tag(2027, 12, 31), p, null, true, Jahresendlage.festhalten),
      (tag(2027, 12, 31), p, vonSelbst, true, Jahresendlage.pruefen),
      (tag(2028, 1, 1), p, null, true, Jahresendlage.keine),
      (tag(2028, 1, 1), p, vonSelbst, true, Jahresendlage.keine),
      // Planjahr = Jahr des Stichtags: Erst am 31.12. erinnert es.
      (tag(2027, 1, 1), 2027, null, true, Jahresendlage.keine),
      (tag(2027, 12, 30), 2027, null, true, Jahresendlage.keine),
      (tag(2027, 12, 31), 2027, null, true, Jahresendlage.festhalten),
      // Ein Planjahr in der Zukunft erinnert an nichts.
      (tag(2026, 12, 31), 2027, null, true, Jahresendlage.keine),
    ];
    for (final (stichtag, planjahr, stand, etwas, erwartet) in faelle) {
      test('am $stichtag, Planjahr $planjahr, Stand $stand, etwas: $etwas → $erwartet', () {
        expect(
          jahresendlage(
            stichtag: stichtag,
            planjahr: planjahr,
            dezemberstand: stand,
            etwasFestzuhalten: etwas,
            planjahrAbgeschlossen: false,
          ),
          erwartet,
        );
      });
    }

    test('mit Uhrzeit zählt nur der Kalendertag', () {
      expect(
        jahresendlage(
          stichtag: DateTime(2026, 12, 31, 0, 5),
          planjahr: 2026,
          dezemberstand: null,
          etwasFestzuhalten: true,
          planjahrAbgeschlossen: false,
        ),
        Jahresendlage.festhalten,
      );
    });

    // Ein Planjahr, das in den Einstellungen auf ein abgeschlossenes Jahr
    // zurückgestellt ist: Die Werte von heute gehören nicht zu jenem Ende.
    for (final (stichtag, stand) in [
      (tag(2026, 12, 31), null),
      (tag(2027, 1, 2), null),
      (tag(2027, 1, 2), vonSelbst),
      (tag(2027, 12, 31), null),
    ]) {
      test('am $stichtag, Stand $stand, Planjahr abgeschlossen → keine', () {
        expect(
          jahresendlage(
            stichtag: stichtag,
            planjahr: p,
            dezemberstand: stand,
            etwasFestzuhalten: true,
            planjahrAbgeschlossen: true,
          ),
          Jahresendlage.keine,
        );
      });
    }
  });

  group('von selbst festhalten fällig', () {
    const p = 2026;
    final faelle = <(DateTime, int, int?, bool, bool)>[
      // Stichtag, Planjahr, gemerktes Jahr, etwas festzuhalten, fällig
      (tag(2026, 12, 30), p, null, true, false),
      (tag(2026, 12, 31), p, null, true, false),
      (tag(2027, 1, 1), p, null, true, true),
      (tag(2027, 1, 1), p, 2025, true, true),
      (tag(2027, 1, 1), p, 2026, true, false),
      (tag(2027, 1, 1), p, null, false, false),
      (tag(2027, 12, 31), p, null, true, true),
      (tag(2027, 12, 31), p, 2026, true, false),
      (tag(2028, 1, 1), p, null, true, false),
      (tag(2028, 1, 1), p, 2025, true, false),
      // Planjahr = Jahr des Stichtags: Das Jahr ist noch nicht zu Ende.
      (tag(2027, 1, 1), 2027, null, true, false),
      (tag(2027, 12, 31), 2027, 2026, true, false),
      (tag(2028, 1, 1), 2027, 2026, true, true),
    ];
    for (final (stichtag, planjahr, gemerkt, etwas, erwartet) in faelle) {
      test('am $stichtag, Planjahr $planjahr, gemerkt $gemerkt, etwas: $etwas → $erwartet', () {
        expect(
          jahresendstandFaellig(
            stichtag: stichtag,
            planjahr: planjahr,
            gemerktesJahr: gemerkt,
            etwasFestzuhalten: etwas,
            planjahrAbgeschlossen: false,
          ),
          erwartet,
        );
      });
    }

    for (final (stichtag, gemerkt) in [
      (tag(2026, 12, 31), null),
      (tag(2027, 1, 1), null),
      (tag(2027, 1, 1), 2025),
      (tag(2027, 12, 31), null),
    ]) {
      test('am $stichtag, gemerkt $gemerkt, Planjahr abgeschlossen → nicht fällig', () {
        expect(
          jahresendstandFaellig(
            stichtag: stichtag,
            planjahr: p,
            gemerktesJahr: gemerkt,
            etwasFestzuhalten: true,
            planjahrAbgeschlossen: true,
          ),
          isFalse,
        );
      });
    }
  });

  test('das gemerkte Jahr aus der Einstellung', () {
    expect(gemerktesJahrAus('2026'), 2026);
    expect(gemerktesJahrAus(' 2026 '), 2026);
    expect(gemerktesJahrAus(''), isNull);
    expect(gemerktesJahrAus(null), isNull);
    expect(gemerktesJahrAus('kein Jahr'), isNull);
  });
}
