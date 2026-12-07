import 'package:finanzplanung/domain/posten/monatswert.dart';
import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:finanzplanung/domain/versicherungen/versicherungscheck.dart';
import 'package:finanzplanung/domain/vertraege/vertragslauf.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Stand<double> stand(DateTime ab, double wert) => Stand(gueltigAb: ab, wert: wert);

final stichtag = tag(2026, 12, 3);

Vertragslauf lauf({
  double betrag = 100,
  int? zahlungenProJahr = 12,
  DateTime? beginn,
  DateTime? endetAm,
  bool statusAktiv = true,
  List<Stand<double>> staende = const [],
  DateTime? am,
  int planjahr = 2026,
  int toleranzTage = 7,
}) =>
    Vertragslauf(
      betrag: betrag,
      zahlungenProJahr: zahlungenProJahr,
      beginn: beginn,
      endetAm: endetAm,
      statusAktiv: statusAktiv,
      staende: staende,
      stichtag: am ?? stichtag,
      planjahr: planjahr,
      toleranzTage: toleranzTage,
    );

void main() {
  group('Abschnitte', () {
    test('ohne Beitragsänderungen genau einer mit Monatswert und Beginn', () {
      final beginn = tag(2024, 5, 1);
      final l = lauf(betrag: 540, zahlungenProJahr: 1, beginn: beginn);
      expect(l.abschnitte, [(monatlich: monatswert(540, 1), beginn: beginn, ende: null)]);
      expect(identical(l.abschnitte.single.beginn, beginn), isTrue);
      expect(l.staende, isEmpty);
      expect(l.naechsteAenderung, isNull);
    });

    test('mit einer Beitragsänderung ab 01.07.2026 zwei', () {
      final l = lauf(
        betrag: 30,
        beginn: tag(2025, 1, 1),
        staende: [stand(tag(2026, 7, 1), 35)],
      );
      expect(l.abschnitte, [
        (monatlich: 30.0, beginn: tag(2025, 1, 1), ende: tag(2026, 6, 30)),
        (monatlich: 35.0, beginn: tag(2026, 7, 1), ende: null),
      ]);
    });

    test('eine Beitragsänderung am Beginn ruht', () {
      final l = lauf(
        betrag: 30,
        beginn: tag(2026, 7, 1),
        staende: [stand(tag(2026, 7, 1), 35)],
      );
      expect(l.abschnitte, [(monatlich: 30.0, beginn: tag(2026, 7, 1), ende: null)]);
      expect(l.ruhend, [stand(tag(2026, 7, 1), 35)]);
      expect(l.staende, [stand(tag(2026, 7, 1), 35)]);
    });

    test('das Ende begrenzt den letzten Abschnitt', () {
      final l = lauf(
        betrag: 30,
        endetAm: tag(2026, 12, 31),
        staende: [stand(tag(2026, 7, 1), 35)],
      );
      expect(
        l.abschnitte.last,
        (monatlich: 35.0, beginn: tag(2026, 7, 1), ende: tag(2026, 12, 31)),
      );
    });

    test('ein gekündigter Vertrag ohne Ende zählt nirgends', () {
      final l = lauf(betrag: 7.99, statusAktiv: false, staende: [stand(tag(2026, 7, 1), 8.99)]);
      expect(l.zaehlt, isFalse);
      expect(l.abschnitte, isEmpty);
      expect(l.laeuftAmStichtag, isFalse);
      expect(l.monatlichAmStichtag, 0);
      expect(l.monatlichImMonat(tag(2026, 3, 1)), 0);
      expect(l.sollImPlanjahr, 0);
    });
  });

  group('läuft an einem Tag', () {
    test('bis einschließlich zum Ende, danach nicht mehr', () {
      final l = lauf(statusAktiv: false, endetAm: tag(2026, 12, 31));
      expect(l.zaehlt, isTrue);
      expect(l.laeuftAm(tag(2026, 12, 31)), isTrue);
      expect(l.laeuftAm(tag(2027, 1, 1)), isFalse);
      expect(l.laeuftAm(tag(2027, 6, 1)), isFalse);
    });

    test('ein Vertrag, der erst noch beginnt, läuft am Stichtag schon', () {
      final l = lauf(beginn: tag(2027, 2, 1));
      expect(l.laeuftAmStichtag, isTrue);
      expect(l.monatlichAmStichtag, 100);
    });

    test('Zeitschriften-Abo: gekündigt ohne Ende 0, mit Ende 31.12.2026 der Monatswert', () {
      expect(lauf(betrag: 7.99, statusAktiv: false).monatlichAmStichtag, 0);
      expect(
        lauf(betrag: 7.99, statusAktiv: false, endetAm: tag(2026, 12, 31)).monatlichAmStichtag,
        closeTo(7.99, 1e-9),
      );
      expect(
        lauf(betrag: 7.99, statusAktiv: false, endetAm: tag(2026, 12, 31), am: tag(2027, 1, 1))
            .monatlichAmStichtag,
        0,
      );
    });

    test('der Monatswert am Stichtag folgt den Beitragsänderungen', () {
      final l = lauf(
        betrag: 120,
        zahlungenProJahr: 4,
        staende: [stand(tag(2026, 11, 1), 150), stand(tag(2027, 3, 1), 180)],
      );
      expect(l.betragAmStichtag, 150);
      expect(l.monatlichAmStichtag, closeTo(50, 1e-9));
    });
  });

  test('Fitnessstudio zählt im Monat erst ab seinem Beginn', () {
    final l = lauf(betrag: 29.9, beginn: tag(2026, 4, 1));
    expect(l.monatlichImMonat(tag(2026, 3, 15)), 0);
    expect(l.monatlichImMonat(tag(2026, 4, 15)), closeTo(29.9, 1e-9));
    expect(l.monatlichImMonat(tag(2026, 12, 31)), closeTo(29.9, 1e-9));
  });

  test('im Monat einer Beitragsänderung zählt genau ein Abschnitt', () {
    final l = lauf(betrag: 30, endetAm: tag(2027, 1, 31), staende: [stand(tag(2026, 7, 1), 35)]);
    expect(l.monatlichImMonat(tag(2026, 6, 1)), 30);
    expect(l.monatlichImMonat(tag(2026, 7, 1)), 35);
    expect(l.monatlichImMonat(tag(2027, 1, 1)), 35);
    expect(l.monatlichImMonat(tag(2027, 2, 1)), 0);
  });

  group('Summe im Jahr', () {
    test('BU mit Ende 30.06.2026 im Planjahr 2026', () {
      final l = lauf(betrag: 85, endetAm: tag(2026, 6, 30));
      expect(l.sollImPlanjahr, closeTo(510, 1e-9));
      expect(summeImJahr(l.abschnitte, 2026), l.sollImPlanjahr);
      expect(summeImJahr(l.abschnitte, 2027), 0);
    });

    test('Kfz-Versicherung jährlich ohne Beginn', () {
      expect(lauf(betrag: 540, zahlungenProJahr: 1).sollImPlanjahr, closeTo(540, 1e-9));
    });

    test('mit Beitragsänderung und Beginn im Jahr', () {
      final l = lauf(
        betrag: 30,
        beginn: tag(2026, 3, 1),
        staende: [stand(tag(2026, 7, 1), 35)],
      );
      expect(l.sollImPlanjahr, closeTo(4 * 30 + 6 * 35, 1e-9));
      expect(lauf(betrag: 30, beginn: tag(2026, 3, 1), planjahr: 2027).sollImPlanjahr,
          closeTo(360, 1e-9));
    });

    test('addiert Monat für Monat ab 0', () {
      // Zwölfmal ein Zwölftel addiert trifft die letzte Stelle anders als mal
      // zwölf.
      expect(lauf(betrag: 98, zahlungenProJahr: 1).sollImPlanjahr, 98.00000000000001);
      expect(lauf(betrag: 65, zahlungenProJahr: 1).sollImPlanjahr, 64.99999999999999);
    });
  });

  test('die nächste Beitragsänderung überspringt ruhende', () {
    final l = lauf(
      beginn: tag(2026, 1, 1),
      endetAm: tag(2027, 6, 30),
      staende: [
        stand(tag(2026, 1, 1), 90),
        stand(tag(2027, 3, 1), 110),
        stand(tag(2027, 9, 1), 120),
      ],
    );
    expect(l.naechsteAenderung, stand(tag(2027, 3, 1), 110));
    expect(lauf(endetAm: tag(2027, 1, 31), staende: [stand(tag(2027, 3, 1), 110)])
        .naechsteAenderung, isNull);
    expect(lauf(beginn: tag(2027, 3, 1), staende: [stand(tag(2027, 3, 1), 110)])
        .naechsteAenderung, isNull);
  });

  test('eine Zahlung kurz vor einer Beitragsänderung darf schon dem neuen Betrag gelten', () {
    final l = lauf(betrag: 39.99, staende: [stand(tag(2027, 7, 1), 44.99)], toleranzTage: 7);
    // Vereinbart ist am Zahlungstag noch der bisherige Beitrag.
    expect(l.betragAm(tag(2027, 6, 25)), 39.99);
    // Sieben Tage später gilt schon der neue: Beide Beträge passen.
    expect(l.abweichungFuerZahlung(44.99, tag(2027, 6, 25)), 0);
    expect(l.abweichungFuerZahlung(39.99, tag(2027, 6, 25)), 0);
    // Am 23.06. reicht die Toleranz nur bis zum 30.06.
    expect(l.abweichungFuerZahlung(44.99, tag(2027, 6, 23)), closeTo(5, 1e-9));
    // Nach der Änderung passt der bisherige Beitrag noch bis sieben Tage danach.
    expect(l.abweichungFuerZahlung(39.99, tag(2027, 7, 7)), 0);
    expect(l.abweichungFuerZahlung(39.99, tag(2027, 7, 8)), closeTo(-5, 1e-9));
  });

  test('ohne Beitragsänderungen ist die Abweichung der Unterschied zum Betrag', () {
    final l = lauf(betrag: 39.99);
    expect(l.abweichungFuerZahlung(39.99, tag(2026, 11, 30)), 0);
    expect(l.abweichungFuerZahlung(42, tag(2026, 11, 30)), closeTo(2.01, 1e-9));
    expect(l.abweichungFuerZahlung(39.98, tag(2026, 11, 30)), closeTo(-0.01, 1e-9));
  });

  test('bei gleich großer Abweichung gilt der Zahlungstag, danach der spätere Tag', () {
    // 40,00 € bis Dezember, im Januar 50,00 €, ab Februar 44,00 €; Toleranz 31 Tage:
    // Am 15.01.2027 gelten 50,00 €, am 15.02.2027 44,00 €, am 15.12.2026 40,00 €.
    final l = lauf(
      betrag: 40,
      staende: [stand(tag(2027, 1, 1), 50), stand(tag(2027, 2, 1), 44)],
      toleranzTage: 31,
    );
    // 47,00 €: −3,00 am Zahlungstag, +3,00 später, +7,00 früher.
    expect(l.abweichungFuerZahlung(47, tag(2027, 1, 15)), closeTo(-3, 1e-9));
    // 42,00 €: −8,00 am Zahlungstag, −2,00 später, +2,00 früher.
    expect(l.abweichungFuerZahlung(42, tag(2027, 1, 15)), closeTo(-2, 1e-9));
  });

  group('Versicherungsbeiträge im Jahr', () {
    test('zählen nur die Kategorie „Versicherungen“, gleich wie geschrieben', () {
      expect(
        versicherungsbeitraegeImJahr([
          (kategorie: 'Versicherungen', imJahr: 100),
          (kategorie: 'versicherungen', imJahr: 20),
          (kategorie: 'Mobilität', imJahr: 500),
          (kategorie: 'Versicherungen & Co', imJahr: 7),
        ]),
        closeTo(120, 1e-9),
      );
      expect(versicherungsbeitraegeImJahr(const []), 0);
    });

    test('in Listenreihenfolge addiert', () {
      final vertraege = [
        lauf(betrag: 85),
        lauf(betrag: 98, zahlungenProJahr: 1),
        lauf(betrag: 540, zahlungenProJahr: 1),
        lauf(betrag: 65, zahlungenProJahr: 1),
      ];
      expect(
        versicherungsbeitraegeImJahr([
          for (final l in vertraege) (kategorie: 'Versicherungen', imJahr: l.sollImPlanjahr),
        ]),
        equals(1723.0),
      );
    });
  });
}
