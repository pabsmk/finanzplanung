// Aufteilung gemeinsamer Belege und Kapitalerträge auf zwei Erklärungen.
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/steuer/aufteilung.dart';
import 'package:finanzplanung/domain/steuer/erklaerung.dart';
import 'package:finanzplanung/domain/steuer/steuerbelege.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:flutter_test/flutter_test.dart';

const _p1 = Belegperson.person1;
const _p2 = Belegperson.person2;
const _gemeinsam = Belegperson.gemeinsam;
const _spende = 'Spenden & Mitgliedsbeiträge';

Steuerbeleg _beleg(
  String kategorie,
  double betrag, {
  Belegperson person = _gemeinsam,
  double erstattung = 0,
  int jahr = 2026,
  int? steuerjahr,
}) =>
    Steuerbeleg(
      datum: DateTime.utc(jahr, 5, 1),
      beschreibung: kategorie,
      kategorie: kategorie,
      person: person,
      betrag: betrag,
      erstattung: erstattung,
      gewaehltesSteuerjahr: steuerjahr,
    );

void main() {
  test('Hälften auf den Cent, der letzte Cent geht an Person 1', () {
    expect(haelften(0), (0, 0));
    expect(haelften(0.01), (0.01, 0));
    expect(haelften(25.01), (12.51, 12.5));
    expect(haelften(2500.37), (1250.19, 1250.18));
    expect(haelften(-0.01), (-0.01, 0));
    expect(haelften(-25.01), (-12.51, -12.5));
    // 1,005 € sind gerundet 1,01 €.
    expect(haelften(1.005), (0.51, 0.5));
    for (var cent = -205; cent <= 205; cent++) {
      final (a, b) = haelften(cent / 100);
      expect((a * 100).round() + (b * 100).round(), cent);
    }
  });

  test('auch sehr große Beträge werden richtig halbiert', () {
    // In Cent passt keiner dieser Beträge mehr in eine ganze Zahl von 64 Bit.
    for (final betrag in [1e17, 1e18, 1e300, -1e17]) {
      expect(haelften(betrag), (betrag / 2, betrag / 2), reason: '$betrag');
    }
    expect(kapitalAufteilen(haushalt: 1e17, person1: null, person2: null), (5e16, 5e16));
  });

  test('ein Bruchteil eines Cents unter null ergibt keine Hälfte mit Minus', () {
    final (a, b) = haelften(-0.001);
    expect((a.isNegative, b.isNegative), (false, false));
    expect(haelften(-0.01).$2.isNegative, isFalse);
  });

  test('ein Betrag, der sich nicht in Cent ausdrücken lässt, wird nicht geteilt', () {
    for (final betrag in [double.infinity, double.negativeInfinity, double.nan, 1e308]) {
      expect(() => haelften(betrag), throwsUnsupportedError, reason: '$betrag');
    }
  });

  group('Kapitalbeträge', () {
    test('ohne eigene Beträge je zur Hälfte', () {
      expect(kapitalAufteilen(haushalt: 1600, person1: null, person2: null), (800, 800));
      expect(kapitalAufteilen(haushalt: 2500.37, person1: null, person2: null), (1250.19, 1250.18));
    });

    test('mit einem eigenen Betrag bekommt die andere Person den Rest', () {
      expect(kapitalAufteilen(haushalt: 1800, person1: 1200, person2: null), (1200, 600));
      expect(kapitalAufteilen(haushalt: 1800, person1: null, person2: 1200), (600, 1200));
      expect(kapitalAufteilen(haushalt: 1800, person1: 0, person2: null), (0, 1800));
      expect(
        kapitalAufteilen(haushalt: 2500.37, person1: 1899.99, person2: null),
        (1899.99, 600.38),
      );
      // Mehr als im Haushalt: Der Rest ist 0, nicht negativ.
      expect(kapitalAufteilen(haushalt: 1800, person1: 2000, person2: null), (2000, 0));
    });

    test('zwei eigene Beträge gelten, auf den Cent gerundet', () {
      expect(kapitalAufteilen(haushalt: 1800, person1: 0, person2: 0), (0, 0));
      expect(kapitalAufteilen(haushalt: 1800, person1: 1500.005, person2: 700), (1500.01, 700));
    });
  });

  group('Belege je Form', () {
    final belege = Belegauswertung([
      _beleg(_spende, 10.01),
      _beleg(_spende, 10.01),
      _beleg(_spende, 0.01),
      _beleg(_spende, 100, person: _p1),
      _beleg(_spende, 40, person: _p2),
      _beleg('Schulgeld', 7.01),
    ], 2026);
    double spende(Belegperson person, Steuerform form) =>
        belegeFuer(belege, person, form)(Steuerbereich.spenden);

    test('gemeinsame Erklärung: ungerundete Hälfte', () {
      expect(spende(_p1, Steuerform.zusammen), belege.anteil(Steuerbereich.spenden, _p1));
      expect(spende(_p1, Steuerform.zusammen), closeTo(110.015, 1e-9));
      expect(spende(_p2, Steuerform.zusammen), closeTo(50.015, 1e-9));
    });

    test('zwei Erklärungen: die Summe des Bereichs wird geteilt, nicht jeder Beleg', () {
      // 20,03 € gemeinsam → 10,02 € und 10,01 €; je Beleg geteilt wären es 10,03 €.
      for (final form in [Steuerform.einzeln, Steuerform.unverheiratet]) {
        expect(spende(_p1, form), closeTo(110.02, 1e-9));
        expect(spende(_p2, form), closeTo(50.01, 1e-9));
        expect(belegeFuer(belege, _p2, form)(Steuerbereich.schulgeld), 3.5);
      }
      final zwei = Belegauswertung([_beleg(_spende, 10.01), _beleg(_spende, 10.01)], 2026);
      for (final person in [_p1, _p2]) {
        expect(
          belegeFuer(zwei, person, Steuerform.unverheiratet)(Steuerbereich.spenden),
          10.01,
        );
      }
    });

    test('eine Person: gemeinsame Belege zählen ganz bei Person 1', () {
      expect(spende(_p1, Steuerform.allein), closeTo(120.03, 1e-9));
      expect(spende(_p2, Steuerform.allein), 40);
    });
  });

  group('Belegauswertung', () {
    test('Summe genau einer Zuordnung', () {
      final a = Belegauswertung([
        _beleg(_spende, 100, erstattung: 30),
        _beleg(_spende, 50, person: _p1),
        _beleg('Schulgeld', 500),
      ], 2026);
      expect(a.summeVon(Steuerbereich.spenden, _gemeinsam), 70);
      expect(a.summeVon(Steuerbereich.spenden, _p1), 50);
      expect(a.summeVon(Steuerbereich.spenden, _p2), 0);
    });

    test('irgendein Beleg und ein Beleg mit Wirkung', () {
      (bool, bool) hat(Steuerbeleg beleg) {
        final a = Belegauswertung([beleg], 2026);
        expect(a.hatBeleg(_p1), isFalse);
        expect(a.hatWirksamenBeleg(_p1), isFalse);
        return (a.hatBeleg(_p2), a.hatWirksamenBeleg(_p2));
      }

      expect(hat(_beleg(_spende, 50, person: _p2)), (true, true));
      expect(hat(_beleg(_spende, 0.01, person: _p2)), (true, true));
      // Info, unbekannte Kategorie, ganz erstattet, 0 €: ein Beleg ohne Wirkung.
      expect(hat(_beleg('Riester-Beiträge', 1200, person: _p2)), (true, false));
      expect(hat(_beleg('Gibt es nicht', 1200, person: _p2)), (true, false));
      expect(hat(_beleg('Krankheitskosten', 80, person: _p2, erstattung: 80)), (true, false));
      expect(hat(_beleg(_spende, 0, person: _p2)), (true, false));
      // Gemeinsame Belege und andere Jahre sind keine eigenen.
      expect(hat(_beleg(_spende, 50)), (false, false));
      expect(hat(_beleg(_spende, 50, person: _p2, jahr: 2025)), (false, false));
    });

    test('ein festgelegtes Steuerjahr geht dem Datum vor', () {
      final festgelegt = _beleg(_spende, 50, jahr: 2026, steuerjahr: 2025);
      expect(festgelegt.steuerjahr, 2025);
      expect(_beleg(_spende, 50).steuerjahr, 2026);
      expect(Belegauswertung([festgelegt], 2025).summe(Steuerbereich.spenden), 50);
      expect(Belegauswertung([festgelegt], 2026).belege, isEmpty);
      expect(festgelegt.herkunft, isNull);
    });
  });

  group('Hinweise zu den Kapitalerträgen', () {
    Steuerschaetzung schaetzung({
      double? ertraege1,
      double? ertraege2,
      double? steuer1,
      double? steuer2,
      double ertraege = 1800,
      double steuer = 450,
      Steuerform form = Steuerform.unverheiratet,
    }) =>
        Steuerschaetzung.berechne(
          haushalt: Haushaltsangaben(
            steuerjahr: 2026,
            form: form,
            kapitalertraege: ertraege,
            einbehalteneKapitalertragsteuer: steuer,
          ),
          person1: Personenangaben(
            bruttolohn: 20000,
            kapitalertraege: ertraege1,
            kapitalertragsteuer: steuer1,
          ),
          person2: Personenangaben(
            bruttolohn: 20000,
            kapitalertraege: ertraege2,
            kapitalertragsteuer: steuer2,
          ),
          belege: const [],
          parameter: Parametersatz.ausSeed(2026, steuerparameter2026),
        );
    List<(double, double)> anteile(Steuerschaetzung s) => [
          for (final e in s.erklaerungen) (e.kapitalertraege, e.einbehalteneKapitalertragsteuer),
        ];

    test('ohne eigene Beträge bekommt jede Person die Hälfte', () {
      final s = schaetzung();
      expect(anteile(s), [(900, 225), (900, 225)]);
    });

    test('nur Erträge zugeordnet: Die Steuer bleibt je zur Hälfte', () {
      final s = schaetzung(ertraege1: 1200);
      expect(anteile(s), [(1200, 225), (600, 225)]);
    });

    test('nur Steuer zugeordnet: Die Erträge bleiben je zur Hälfte', () {
      final s = schaetzung(steuer2: 50);
      expect(anteile(s), [(900, 400), (900, 50)]);
    });

    test('eigene Beträge gelten, auch wenn ihre Summe vom Haushalt abweicht', () {
      final s = schaetzung(ertraege1: 1500, ertraege2: 500, steuer1: 100, steuer2: 300.5);
      expect(anteile(s), [(1500, 100), (500, 300.5)]);
      // Auch ein einziger Betrag über dem des Haushalts bleibt, wie er ist.
      expect(anteile(schaetzung(ertraege1: 2000)), [(2000, 225), (0, 225)]);
    });

    test('der Rest eines Betrags mit halbem Cent ist auf den Cent gerundet', () {
      final s = schaetzung(ertraege: 1500.375, steuer: 100.125, ertraege1: 5, steuer2: 5);
      expect(anteile(s), [(5, 95.13), (1495.38, 5)]);
    });

    test('bei einer Erklärung gelten allein die Beträge des Haushalts', () {
      for (final form in [Steuerform.zusammen, Steuerform.allein]) {
        final s = schaetzung(form: form, ertraege1: 50, steuer1: 7);
        expect(anteile(s), [(1800, 450)]);
      }
    });
  });
}
