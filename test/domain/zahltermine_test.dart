import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/termine/zahltermine.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

final stichtag = tag(2026, 12, 3);

const jaehrlich = 1;
const halbjaehrlich = 2;
const vierteljaehrlich = 4;
const monatlich = 12;

Beitragstermin? beitrag({
  int? zahlungenProJahr = jaehrlich,
  bool laeuft = true,
  DateTime? beginn,
  DateTime? vertragsjahrAb,
  DateTime? endetAm,
  DateTime? letzteZahlung,
  DateTime? am,
}) =>
    naechsterBeitragstermin(
      zahlungenProJahr: zahlungenProJahr,
      laeuft: laeuft,
      beginn: beginn,
      vertragsjahrAb: vertragsjahrAb,
      endetAm: endetAm,
      letzteZahlung: letzteZahlung,
      stichtag: am ?? stichtag,
    );

Zahlungsposten glied(
  String bezeichnung, {
  String intervall = 'jährlich',
  int? zahlungenProJahr = jaehrlich,
  double betrag = 100,
  DateTime? beginn,
  DateTime? ende,
  int? posten,
}) =>
    (
      posten: posten,
      bezeichnung: bezeichnung,
      intervall: intervall,
      zahlungenProJahr: zahlungenProJahr,
      betrag: betrag,
      beginn: beginn,
      ende: ende,
    );

void main() {
  group('Rhythmus in Monaten', () {
    test('vierteljährlich 3, halbjährlich 6, jährlich 12', () {
      expect(rhythmusMonate(vierteljaehrlich), 3);
      expect(rhythmusMonate(halbjaehrlich), 6);
      expect(rhythmusMonate(jaehrlich), 12);
    });

    test('monatlich, unbekannt und ohne ganze Monate kein Rhythmus', () {
      for (final n in [monatlich, null, 0, 5, 24]) {
        expect(rhythmusMonate(n), isNull, reason: '$n');
      }
    });
  });

  group('Zahltag im Rhythmus', () {
    test('ein Monatsende wandert nicht über einen kurzen Monat', () {
      DateTime ab(DateTime grenze) =>
          zahltagImRhythmus(anker: tag(2026, 1, 31), abstandMonate: 3, ab: grenze);
      expect(ab(tag(2026, 3, 1)), tag(2026, 4, 30));
      expect(ab(tag(2026, 5, 1)), tag(2026, 7, 31));
      expect(ab(tag(2026, 8, 1)), tag(2026, 10, 31));
      expect(ab(tag(2026, 11, 1)), tag(2027, 1, 31));
    });

    test('der 29.02. jährlich: der 28.02., im Schaltjahr wieder der 29.', () {
      DateTime ab(DateTime grenze) =>
          zahltagImRhythmus(anker: tag(2024, 2, 29), abstandMonate: 12, ab: grenze);
      expect(ab(tag(2024, 3, 1)), tag(2025, 2, 28));
      expect(ab(tag(2025, 3, 1)), tag(2026, 2, 28));
      expect(ab(tag(2027, 3, 1)), tag(2028, 2, 29));
    });

    test('genau auf einem Rhythmustag gilt dieser Tag', () {
      expect(
        zahltagImRhythmus(anker: tag(2026, 1, 31), abstandMonate: 3, ab: tag(2026, 7, 31)),
        tag(2026, 7, 31),
      );
      expect(
        zahltagImRhythmus(anker: tag(2026, 1, 31), abstandMonate: 3, ab: tag(2026, 1, 31)),
        tag(2026, 1, 31),
      );
    });

    test('vor dem Anker der Anker selbst', () {
      expect(
        zahltagImRhythmus(anker: tag(2027, 3, 15), abstandMonate: 12, ab: tag(2026, 12, 3)),
        tag(2027, 3, 15),
      );
    });

    test('mit erstem Schritt 1 frühestens ein Intervall nach dem Anker', () {
      expect(
        zahltagImRhythmus(
          anker: tag(2026, 1, 2),
          abstandMonate: 12,
          ab: tag(2026, 1, 1),
          ersterSchritt: 1,
        ),
        tag(2027, 1, 2),
      );
    });

    test('die Uhrzeit der Grenze zählt nicht', () {
      expect(
        zahltagImRhythmus(
          anker: tag(2026, 1, 31),
          abstandMonate: 3,
          ab: DateTime(2026, 7, 31, 18, 45),
        ),
        tag(2026, 7, 31),
      );
    });

    test('ohne Abstand ein Fehler statt einer endlosen Suche', () {
      expect(
        () => zahltagImRhythmus(anker: tag(2026, 1, 1), abstandMonate: 0, ab: stichtag),
        throwsArgumentError,
      );
    });
  });

  group('Beitrag fällig', () {
    test('ein Intervall nach der letzten Zahlung', () {
      expect(
        beitrag(letzteZahlung: tag(2026, 1, 2)),
        (datum: tag(2027, 1, 2), herkunft: Beitragsherkunft.letzteZahlung),
      );
    });

    test('genau 30 Tage zurück bleibt er stehen, 31 Tage zurück rückt er weiter', () {
      expect(beitrag(letzteZahlung: tag(2025, 11, 3))?.datum, tag(2026, 11, 3));
      expect(
        beitrag(letzteZahlung: tag(2025, 11, 3), am: tag(2026, 12, 4))?.datum,
        tag(2027, 11, 3),
      );
    });

    test('nie wieder erfasste Zahlung: ein Termin im Rhythmus ab dem Stichtag', () {
      expect(beitrag(letzteZahlung: tag(2023, 7, 1))?.datum, tag(2027, 7, 1));
    });

    test('nach einer verspäteten Zahlung wandert der Rhythmus mit', () {
      expect(
        beitrag(letzteZahlung: tag(2027, 1, 10), am: tag(2027, 1, 11))?.datum,
        tag(2028, 1, 10),
      );
    });

    test('ohne Zahlung zuerst das Vertragsjahr, dann der Beginn', () {
      expect(
        beitrag(vertragsjahrAb: tag(2025, 1, 1), beginn: tag(2024, 3, 15)),
        (datum: tag(2027, 1, 1), herkunft: Beitragsherkunft.vertragsjahr),
      );
      expect(
        beitrag(beginn: tag(2024, 3, 15)),
        (datum: tag(2027, 3, 15), herkunft: Beitragsherkunft.beginn),
      );
    });

    test('eine erfasste Zahlung geht Vertragsjahr und Beginn vor', () {
      expect(
        beitrag(
          letzteZahlung: tag(2026, 7, 1),
          vertragsjahrAb: tag(2025, 1, 1),
          beginn: tag(2024, 3, 15),
        ),
        (datum: tag(2027, 7, 1), herkunft: Beitragsherkunft.letzteZahlung),
      );
    });

    test('ein künftiger Beginn ist der erste Zahltag', () {
      expect(
        beitrag(beginn: tag(2026, 12, 15)),
        (datum: tag(2026, 12, 15), herkunft: Beitragsherkunft.beginn),
      );
    });

    test('ein Rhythmustag vor einem künftigen Beginn rückt weiter und entfällt nicht', () {
      expect(
        beitrag(vertragsjahrAb: tag(2025, 1, 1), beginn: tag(2027, 3, 15)),
        (datum: tag(2028, 1, 1), herkunft: Beitragsherkunft.vertragsjahr),
      );
    });

    test('auch nach einer Zahlung liegt vor einem künftigen Beginn kein Termin', () {
      expect(
        beitrag(letzteZahlung: tag(2026, 1, 2), beginn: tag(2027, 3, 15)),
        (datum: tag(2028, 1, 2), herkunft: Beitragsherkunft.letzteZahlung),
      );
    });

    test('monatlich oder mit unbekanntem Intervall keiner', () {
      expect(beitrag(zahlungenProJahr: monatlich, letzteZahlung: tag(2026, 11, 1)), isNull);
      expect(beitrag(zahlungenProJahr: null, letzteZahlung: tag(2026, 11, 1)), isNull);
    });

    test('ein Vertrag, der am Stichtag nicht läuft, bekommt keinen', () {
      expect(beitrag(laeuft: false, letzteZahlung: tag(2026, 1, 2)), isNull);
    });

    test('das Enddatum begrenzt, der Endtag selbst zählt', () {
      expect(beitrag(letzteZahlung: tag(2026, 7, 1), endetAm: tag(2027, 6, 30)), isNull);
      expect(
        beitrag(letzteZahlung: tag(2026, 7, 1), endetAm: tag(2027, 7, 1))?.datum,
        tag(2027, 7, 1),
      );
    });

    test('ohne Zahlung, Vertragsjahr und Beginn keiner', () {
      expect(beitrag(), isNull);
    });

    test('halbjährlich vom 31.08. aus der Monatsletzte im Februar', () {
      expect(
        beitrag(zahlungenProJahr: halbjaehrlich, letzteZahlung: tag(2026, 8, 31))?.datum,
        tag(2027, 2, 28),
      );
    });

    test('vierteljährlich 49 Tage zurück rückt einen Schritt weiter', () {
      expect(
        beitrag(zahlungenProJahr: vierteljaehrlich, letzteZahlung: tag(2026, 7, 15))?.datum,
        tag(2027, 1, 15),
      );
    });

    test('vierteljährlich vom 31.08. aus jeder Tag vom Anker gerechnet', () {
      expect(
        beitrag(
          zahlungenProJahr: vierteljaehrlich,
          beginn: tag(2026, 8, 31),
          am: tag(2027, 3, 1),
        ),
        (datum: tag(2027, 2, 28), herkunft: Beitragsherkunft.beginn),
      );
      expect(
        beitrag(zahlungenProJahr: vierteljaehrlich, beginn: tag(2026, 8, 31), am: tag(2027, 4, 1))
            ?.datum,
        tag(2027, 5, 31),
      );
    });
  });

  group('Einnahmen und Ausgaben fällig', () {
    test('am Zahltag selbst steht er, am Folgetag der nächste', () {
      final posten = [glied('Weihnachtsgeld', beginn: tag(2025, 4, 15))];
      expect(postenZahltermine(posten, stichtag: tag(2026, 4, 15)), [
        (glied: 0, datum: tag(2026, 4, 15)),
      ]);
      expect(postenZahltermine(posten, stichtag: tag(2026, 4, 16)), [
        (glied: 0, datum: tag(2027, 4, 15)),
      ]);
    });

    test('nach dem Ende kein Termin', () {
      final posten = [
        glied(
          'Gartenpflege',
          intervall: 'vierteljährlich',
          zahlungenProJahr: vierteljaehrlich,
          beginn: tag(2026, 1, 15),
          ende: tag(2026, 9, 30),
        ),
      ];
      expect(postenZahltermine(posten, stichtag: tag(2026, 8, 1)), isEmpty);
    });

    test('in einer Kette zahlt das Glied, das am Zahltag läuft', () {
      final posten = [
        glied('Kfz-Steuer', betrag: 160, beginn: tag(2024, 3, 10), ende: tag(2026, 3, 9)),
        glied('Kfz-Steuer', betrag: 180, beginn: tag(2026, 3, 10)),
      ];
      expect(postenZahltermine(posten, stichtag: stichtag), [
        (glied: 1, datum: tag(2027, 3, 10)),
      ]);
    });

    test('nach einer Betragsänderung zählt der Betrag am Zahltag', () {
      final posten = [
        glied('Vereinsbeitrag', beginn: tag(2025, 4, 15), ende: tag(2026, 12, 31)),
        glied('Vereinsbeitrag', betrag: 120, beginn: tag(2027, 1, 1)),
      ];
      final termine = postenZahltermine(posten, stichtag: stichtag);
      expect(termine, [(glied: 1, datum: tag(2027, 4, 15))]);
      expect(posten[termine.single.glied].betrag, 120);
    });

    test('monatlich kein Termin', () {
      final posten = [
        glied(
          'Miete',
          intervall: 'monatlich',
          zahlungenProJahr: monatlich,
          beginn: tag(2025, 1, 1),
        ),
      ];
      expect(postenZahltermine(posten, stichtag: stichtag), isEmpty);
    });

    test('ohne Beginn kein Termin', () {
      expect(postenZahltermine([glied('Urlaub')], stichtag: stichtag), isEmpty);
    });

    test('ohne Beginn auch dann keiner, wenn sich zwei gleichnamige am selben Tag ändern', () {
      final posten = [
        for (final nummer in [1, 2]) ...[
          glied('Urlaub', ende: tag(2027, 6, 30), posten: nummer),
          glied('Urlaub', betrag: 120, beginn: tag(2027, 7, 1), posten: nummer),
        ],
      ];
      // Der Tag der Änderung ist kein Beginn, ab dem ein Rhythmus liefe.
      for (final am in [tag(2027, 2, 10), tag(2027, 7, 1), tag(2028, 1, 3)]) {
        expect(postenZahltermine(posten, stichtag: am), isEmpty, reason: '$am');
      }
    });

    test('mit Betrag 0 kein Termin', () {
      final posten = [glied('Ruhender Beitrag', betrag: 0, beginn: tag(2025, 1, 1))];
      expect(postenZahltermine(posten, stichtag: stichtag), isEmpty);
    });

    test('ein Betrag bis 0,005 gilt als 0, ab 0,01 entsteht ein Termin', () {
      final posten = [
        glied('Rundungsrest', betrag: 0.005, beginn: tag(2025, 1, 1)),
        glied('Kleinstbeitrag', betrag: 0.01, beginn: tag(2025, 1, 1)),
      ];
      expect(postenZahltermine(posten, stichtag: stichtag), [
        (glied: 1, datum: tag(2027, 1, 1)),
      ]);
    });

    test('ein Ende mit Uhrzeit am Zahltag zählt wie der Tag selbst', () {
      final posten = [
        glied('Gartenpflege', beginn: tag(2025, 9, 30), ende: DateTime(2026, 9, 30)),
      ];
      expect(postenZahltermine(posten, stichtag: tag(2026, 8, 1)), [
        (glied: 0, datum: tag(2026, 9, 30)),
      ]);
    });

    test('ein Monatsende als Beginn bleibt Monatsende', () {
      final posten = [
        glied(
          'Wartung',
          intervall: 'vierteljährlich',
          zahlungenProJahr: vierteljaehrlich,
          beginn: tag(2026, 1, 31),
        ),
      ];
      expect(postenZahltermine(posten, stichtag: tag(2026, 5, 1)), [
        (glied: 0, datum: tag(2026, 7, 31)),
      ]);
    });

    test('ein künftiger Beginn ist der erste Zahltag', () {
      final posten = [glied('Neues Abo', beginn: tag(2027, 2, 1))];
      expect(postenZahltermine(posten, stichtag: stichtag), [
        (glied: 0, datum: tag(2027, 2, 1)),
      ]);
    });

    test('je Kette ein Termin, in der Reihenfolge der Ketten', () {
      final posten = [
        glied('Kfz-Steuer', betrag: 160, beginn: tag(2024, 3, 10), ende: tag(2026, 3, 9)),
        glied('Weihnachtsgeld', beginn: tag(2024, 11, 30)),
        glied('Kfz-Steuer', betrag: 180, beginn: tag(2026, 3, 10)),
      ];
      expect(postenZahltermine(posten, stichtag: stichtag), [
        (glied: 2, datum: tag(2027, 3, 10)),
        (glied: 1, datum: tag(2027, 11, 30)),
      ]);
    });
  });

  group('Einnahmen und Ausgaben enden', () {
    test('in einer Kette nur das letzte Glied, und nur mit Ende', () {
      final mitEnde = [
        glied('Nebenjob', beginn: tag(2025, 1, 1), ende: tag(2026, 6, 30)),
        glied('Nebenjob', beginn: tag(2026, 7, 1), ende: tag(2027, 6, 30)),
      ];
      expect(postenOhneNachfolger(mitEnde), [1]);
      final ohneEnde = [
        glied('Nebenjob', beginn: tag(2025, 1, 1), ende: tag(2026, 6, 30)),
        glied('Nebenjob', beginn: tag(2026, 7, 1)),
      ];
      expect(postenOhneNachfolger(ohneEnde), isEmpty);
    });

    test('ein einzelner Posten mit Ende endet, ohne Ende nicht', () {
      expect(postenOhneNachfolger([glied('Nebenjob', ende: tag(2026, 12, 31))]), [0]);
      expect(postenOhneNachfolger([glied('Nebenjob')]), isEmpty);
    });

    test('auch zwei Nachfolger zählen: die Zahlung läuft weiter', () {
      final posten = [
        glied('Pflege', beginn: tag(2025, 1, 1), ende: tag(2026, 6, 30)),
        glied('Pflege', beginn: tag(2026, 7, 1)),
        glied('Pflege', beginn: tag(2026, 7, 1)),
      ];
      expect(postenOhneNachfolger(posten), isEmpty);
    });

    test('gleiche Bezeichnung mit anderem Intervall ist kein Nachfolger', () {
      final posten = [
        glied('Nebenjob', beginn: tag(2025, 1, 1), ende: tag(2026, 6, 30)),
        glied(
          'Nebenjob',
          intervall: 'monatlich',
          zahlungenProJahr: monatlich,
          beginn: tag(2026, 7, 1),
        ),
      ];
      expect(postenOhneNachfolger(posten), [0]);
    });

    test('andere Bezeichnung am Folgetag ist kein Nachfolger', () {
      final posten = [
        glied('Gehalt', beginn: tag(2024, 1, 1), ende: tag(2026, 12, 31)),
        glied('Rente', beginn: tag(2027, 1, 1)),
      ];
      expect(postenOhneNachfolger(posten), [0]);
    });

    test('ein Ende am Zahltag ergibt Zahltermin und Ende am selben Tag', () {
      final posten = [
        glied('Weihnachtsgeld', beginn: tag(2024, 11, 30), ende: tag(2027, 11, 30)),
      ];
      expect(postenZahltermine(posten, stichtag: stichtag), [
        (glied: 0, datum: tag(2027, 11, 30)),
      ]);
      expect(postenOhneNachfolger(posten), [0]);
    });
  });

  group('Zahltage einer Kette in einem Zeitraum', () {
    Zahlungsposten quartal(
      String name, {
      double betrag = 300,
      DateTime? beginn,
      DateTime? ende,
      int? posten,
    }) =>
        glied(
          name,
          intervall: 'vierteljährlich',
          zahlungenProJahr: vierteljaehrlich,
          betrag: betrag,
          beginn: beginn,
          ende: ende,
          posten: posten,
        );

    /// Die Tage der einzigen Kette.
    List<DateTime> tage(List<Zahlungsposten> posten, DateTime von, DateTime bis) =>
        [for (final t in zahltageJeKette(posten, von: von, bis: bis).single.tage) t.datum];

    test('vierteljährlich ab dem 15.02.2027 alle Tage des Zeitraums', () {
      final posten = [quartal('Finanzamt', beginn: tag(2027, 2, 15))];
      final kette =
          zahltageJeKette(posten, von: tag(2027, 1, 9), bis: tag(2028, 2, 8)).single;

      expect(kette.glieder, [0]);
      expect(kette.abstandMonate, 3);
      expect(kette.tage, [
        (glied: 0, datum: tag(2027, 2, 15)),
        (glied: 0, datum: tag(2027, 5, 15)),
        (glied: 0, datum: tag(2027, 8, 15)),
        (glied: 0, datum: tag(2027, 11, 15)),
      ]);
    });

    test('jeder Tag vom Beginn aus gerechnet: ein Monatsende bleibt Monatsende', () {
      final posten = [quartal('Finanzamt', beginn: tag(2026, 8, 31))];
      expect(tage(posten, tag(2026, 11, 1), tag(2027, 5, 31)),
          [tag(2026, 11, 30), tag(2027, 2, 28), tag(2027, 5, 31)]);
    });

    test('beide Randtage zählen mit, einen Tag daneben nicht mehr', () {
      final posten = [quartal('Finanzamt', beginn: tag(2027, 2, 15))];
      expect(tage(posten, tag(2027, 5, 15), tag(2027, 8, 15)),
          [tag(2027, 5, 15), tag(2027, 8, 15)]);
      expect(tage(posten, tag(2027, 5, 16), tag(2027, 8, 14)), isEmpty);
      // Die Uhrzeit der Ränder zählt nicht.
      expect(tage(posten, DateTime(2027, 5, 15, 18), DateTime(2027, 8, 15)),
          [tag(2027, 5, 15), tag(2027, 8, 15)]);
    });

    test('eine Kette nennt alle Glieder und je Tag das zahlende', () {
      final posten = [
        quartal('Finanzamt', beginn: tag(2027, 2, 15), ende: tag(2027, 6, 30)),
        glied('Kfz-Steuer', beginn: tag(2027, 3, 10)),
        quartal('Finanzamt', betrag: 350, beginn: tag(2027, 7, 1)),
      ];
      final ketten = zahltageJeKette(posten, von: tag(2027, 1, 1), bis: tag(2027, 12, 31));

      expect([for (final k in ketten) k.glieder], [
        [0, 2],
        [1],
      ]);
      expect([for (final k in ketten) k.abstandMonate], [3, 12]);
      expect(ketten.first.tage, [
        (glied: 0, datum: tag(2027, 2, 15)),
        (glied: 0, datum: tag(2027, 5, 15)),
        (glied: 2, datum: tag(2027, 8, 15)),
        (glied: 2, datum: tag(2027, 11, 15)),
      ]);
      expect(ketten.last.tage, [(glied: 1, datum: tag(2027, 3, 10))]);
    });

    test('nach dem Ende kommt nichts mehr, der Endtag selbst zählt', () {
      List<DateTime> bisEnde(DateTime ende) => tage(
            [quartal('Finanzamt', beginn: tag(2027, 2, 15), ende: ende)],
            tag(2027, 1, 1),
            tag(2028, 12, 31),
          );
      expect(bisEnde(tag(2027, 8, 14)), [tag(2027, 2, 15), tag(2027, 5, 15)]);
      expect(bisEnde(tag(2027, 8, 15)), [tag(2027, 2, 15), tag(2027, 5, 15), tag(2027, 8, 15)]);
      expect(
          bisEnde(DateTime(2027, 8, 15)), [tag(2027, 2, 15), tag(2027, 5, 15), tag(2027, 8, 15)]);
    });

    test('ein Betrag von 0 lässt nur seinen Tag aus', () {
      final posten = [
        quartal('Finanzamt', beginn: tag(2027, 2, 15), ende: tag(2027, 4, 30)),
        quartal('Finanzamt', betrag: 0.005, beginn: tag(2027, 5, 1), ende: tag(2027, 7, 31)),
        quartal('Finanzamt', betrag: 0.01, beginn: tag(2027, 8, 1)),
      ];
      expect(tage(posten, tag(2027, 1, 1), tag(2027, 12, 31)),
          [tag(2027, 2, 15), tag(2027, 8, 15), tag(2027, 11, 15)]);
      // Ist es der nächste Tag, nennt der einzelne Zahltermin dagegen keinen.
      expect(postenZahltermine(posten, stichtag: tag(2027, 3, 1)), isEmpty);
      expect(tage(posten, tag(2027, 3, 1), tag(2027, 8, 31)), [tag(2027, 8, 15)]);
    });

    test('monatlich, unbekannt und ohne Beginn fehlen, ohne Tag im Zeitraum bleibt sie leer', () {
      final posten = [
        glied('Miete',
            intervall: 'monatlich', zahlungenProJahr: monatlich, beginn: tag(2027, 1, 1)),
        glied('Unbekannt', intervall: 'ab und zu', zahlungenProJahr: null, beginn: tag(2027, 1, 1)),
        quartal('Ohne Beginn'),
        glied('Später', beginn: tag(2029, 1, 1)),
      ];
      final ketten = zahltageJeKette(posten, von: tag(2027, 1, 1), bis: tag(2027, 12, 31));
      expect(ketten.single.glieder, [3]);
      expect(ketten.single.tage, isEmpty);
    });

    test('endet der Zeitraum vor seinem Beginn, sind die Listen leer', () {
      final posten = [quartal('Finanzamt', beginn: tag(2027, 2, 15))];
      expect(tage(posten, tag(2027, 5, 15), tag(2027, 5, 14)), isEmpty);
      expect(tage(posten, tag(2027, 8, 16), tag(2027, 5, 1)), isEmpty);
    });

    test('zwei gleichnamige Ausgaben mit Änderung am selben Tag bilden vier Ketten', () {
      final posten = [
        quartal('Finanzamt', beginn: tag(2027, 2, 15), ende: tag(2027, 6, 30)),
        quartal('Finanzamt', betrag: 350, beginn: tag(2027, 7, 1)),
        quartal('Finanzamt', beginn: tag(2027, 2, 15), ende: tag(2027, 6, 30)),
        quartal('Finanzamt', betrag: 350, beginn: tag(2027, 7, 1)),
      ];
      final ketten = zahltageJeKette(posten, von: tag(2027, 1, 1), bis: tag(2027, 12, 31));
      expect([for (final k in ketten) k.glieder], [
        [0],
        [1],
        [2],
        [3],
      ]);
      for (final i in [0, 2]) {
        expect([for (final t in ketten[i].tage) t.datum], [tag(2027, 2, 15), tag(2027, 5, 15)]);
        expect([for (final t in ketten[i + 1].tage) t.datum], [tag(2027, 7, 1), tag(2027, 10, 1)]);
      }
    });

    test('mit ihren Nummern bilden dieselben zwei Ausgaben je eine Kette im alten Rhythmus', () {
      final posten = [
        for (final nummer in [1, 2]) ...[
          quartal('Finanzamt',
              beginn: tag(2027, 2, 15), ende: tag(2027, 6, 30), posten: nummer),
          quartal('Finanzamt', betrag: 350, beginn: tag(2027, 7, 1), posten: nummer),
        ],
      ];
      final ketten = zahltageJeKette(posten, von: tag(2027, 1, 1), bis: tag(2027, 12, 31));
      expect([for (final k in ketten) k.glieder], [
        [0, 1],
        [2, 3],
      ]);
      for (final (i, erstes) in [0, 2].indexed) {
        expect(ketten[i].tage, [
          (glied: erstes, datum: tag(2027, 2, 15)),
          (glied: erstes, datum: tag(2027, 5, 15)),
          (glied: erstes + 1, datum: tag(2027, 8, 15)),
          (glied: erstes + 1, datum: tag(2027, 11, 15)),
        ]);
      }
      // Am Tag der Änderung ist nichts fällig, erst am 15.08.
      expect(postenZahltermine(posten, stichtag: tag(2027, 7, 1)), [
        (glied: 1, datum: tag(2027, 8, 15)),
        (glied: 3, datum: tag(2027, 8, 15)),
      ]);
    });

    test('an 400 Stichtagen ist der erste Tag jeder Kette der einzelne Zahltermin', () {
      final listen = [
        [quartal('Finanzamt', beginn: tag(2026, 8, 31))],
        [
          glied('Versicherung', beginn: tag(2024, 2, 29)),
          quartal('Garten', beginn: tag(2027, 5, 1)),
        ],
        [
          quartal('Finanzamt', beginn: tag(2026, 2, 15), ende: tag(2027, 6, 30)),
          glied('Abo', beginn: tag(2025, 3, 10), ende: tag(2027, 9, 30)),
          quartal('Finanzamt', betrag: 350, beginn: tag(2027, 7, 1), ende: tag(2027, 11, 15)),
        ],
        [
          quartal('Finanzamt', beginn: tag(2027, 2, 15), ende: tag(2027, 6, 30)),
          quartal('Finanzamt', betrag: 350, beginn: tag(2027, 7, 1)),
          quartal('Finanzamt', beginn: tag(2027, 2, 15), ende: tag(2027, 6, 30)),
          quartal('Finanzamt', betrag: 350, beginn: tag(2027, 7, 1)),
        ],
        [
          for (final nummer in [1, 2]) ...[
            quartal('Finanzamt',
                beginn: tag(2027, 2, 15), ende: tag(2027, 6, 30), posten: nummer),
            quartal('Finanzamt', betrag: 350, beginn: tag(2027, 7, 1), posten: nummer),
          ],
        ],
      ];
      for (final (nr, posten) in listen.indexed) {
        for (var i = 0; i < 400; i++) {
          final am = tag(2026, 12, 3 + i);
          expect(
            [
              for (final k in zahltageJeKette(posten, von: am, bis: tag(2030, 12, 31)))
                if (k.tage.isNotEmpty) k.tage.first,
            ],
            postenZahltermine(posten, stichtag: am),
            reason: 'Liste $nr am $am',
          );
        }
      }
    });
  });
}
