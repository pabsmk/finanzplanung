import 'package:finanzplanung/domain/verlauf/verlauf.dart';
import 'package:finanzplanung/domain/vertraege/vertragslauf.dart';
import 'package:finanzplanung/domain/vertraege/zahlungscheck.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

final stichtag = tag(2026, 12, 3);

Zahlungsstand pruefe({
  double betrag = 50,
  int? zahlungenProJahr = 12,
  bool aktiv = true,
  List<Vertragszahlung> zahlungen = const [],
  DateTime? am,
  DateTime? ende,
  double Function(double betrag, DateTime zahlungstag)? abweichungFuerZahlung,
  double? betragstoleranz,
}) =>
    berechneZahlungsstand(
      betrag: betrag,
      zahlungenProJahr: zahlungenProJahr,
      aktiv: aktiv,
      zahlungen: zahlungen,
      stichtag: am ?? stichtag,
      planjahr: 2026,
      toleranzTage: 7,
      ende: ende,
      abweichungFuerZahlung: abweichungFuerZahlung,
      betragstoleranz: betragstoleranz,
    );

void main() {
  group('ohne Ende, Betrag am Zahlungstag und Toleranz wie bisher', () {
    test('gekündigt: nicht geprüft', () {
      final s = pruefe(aktiv: false, zahlungen: [(datum: tag(2026, 11, 1), betrag: 50)]);
      expect(s.check, Zahlungscheck.nichtAktiv);
      expect(s.naechsteFaelligkeit, isNull);
      expect(s.abweichung, 0);
    });

    test('ohne Zahlung, überfällig, Abweichung um einen Cent, in Ordnung', () {
      expect(pruefe().check, Zahlungscheck.keineZahlung);
      expect(pruefe(zahlungen: [(datum: tag(2026, 10, 1), betrag: 50)]).check,
          Zahlungscheck.ueberfaellig);
      final cent = pruefe(zahlungen: [(datum: tag(2026, 11, 28), betrag: 50.01)]);
      expect(cent.abweichung, closeTo(0.01, 1e-9));
      expect(cent.check, Zahlungscheck.betragWeichtAb);
      final ok = pruefe(zahlungen: [(datum: tag(2026, 11, 28), betrag: 50)]);
      expect(ok.check, Zahlungscheck.ok);
      expect(ok.naechsteFaelligkeit, tag(2026, 12, 28));
    });
  });

  group('mit Ende', () {
    final zahlungen = [(datum: tag(2026, 11, 28), betrag: 50.0)];

    test('nach dem Ende nicht mehr geprüft', () {
      final s = pruefe(zahlungen: zahlungen, ende: tag(2026, 11, 30));
      expect(s.check, Zahlungscheck.nichtAktiv);
      expect(s.naechsteFaelligkeit, isNull);
      // Was bezahlt wurde, bleibt sichtbar.
      expect(s.letzteZahlung, tag(2026, 11, 28));
      expect(s.gezahltImPlanjahr, 50);
    });

    test('am letzten Tag noch geprüft', () {
      final s = pruefe(zahlungen: zahlungen, ende: tag(2026, 12, 31), am: tag(2026, 12, 31));
      expect(s.check, Zahlungscheck.ok);
      expect(s.naechsteFaelligkeit, tag(2026, 12, 28));
    });

    test('ohne Zahlung bis zum Ende „keine Zahlung“, danach nicht mehr geprüft', () {
      expect(pruefe(ende: tag(2026, 12, 31)).check, Zahlungscheck.keineZahlung);
      expect(pruefe(ende: tag(2026, 12, 31), am: tag(2027, 1, 1)).check,
          Zahlungscheck.nichtAktiv);
    });

    test('eine nächste Fälligkeit nach dem Ende entfällt, und nichts ist überfällig', () {
      final jaehrlich = [(datum: tag(2026, 1, 15), betrag: 540.0)];
      final ohneEnde = pruefe(betrag: 540, zahlungenProJahr: 1, zahlungen: jaehrlich);
      expect(ohneEnde.naechsteFaelligkeit, tag(2027, 1, 15));
      final s = pruefe(
        betrag: 540,
        zahlungenProJahr: 1,
        zahlungen: jaehrlich,
        ende: tag(2026, 12, 31),
      );
      expect(s.naechsteFaelligkeit, isNull);
      expect(s.check, Zahlungscheck.ok);

      // Monatlich mit Ende im Monat der Fälligkeit: Sie liegt danach.
      final monatlich = pruefe(
        zahlungen: [(datum: tag(2026, 11, 20), betrag: 50)],
        ende: tag(2026, 12, 15),
        am: tag(2026, 12, 15),
      );
      expect(monatlich.naechsteFaelligkeit, isNull);
      expect(monatlich.check, Zahlungscheck.ok);
    });
  });

  group('Betrag am Zahlungstag', () {
    double betragAm(DateTime t) => t.isBefore(tag(2026, 7, 1)) ? 39.99 : 44.99;
    double abweichungAm(double betrag, DateTime t) => betrag - betragAm(t);

    test('die Abweichung zählt gegen den Betrag, der für die Zahlung gilt', () {
      final neu = pruefe(
        betrag: 39.99,
        zahlungen: [(datum: tag(2026, 11, 30), betrag: 44.99)],
        abweichungFuerZahlung: abweichungAm,
      );
      expect(neu.abweichung, 0);
      expect(neu.check, Zahlungscheck.ok);

      final alt = pruefe(
        betrag: 39.99,
        zahlungen: [(datum: tag(2026, 6, 15), betrag: 44.99)],
        abweichungFuerZahlung: abweichungAm,
        am: tag(2026, 6, 20),
      );
      expect(alt.abweichung, closeTo(5, 1e-9));
      expect(alt.check, Zahlungscheck.betragWeichtAb);

      // Ohne Verlauf zählt der Betrag des Vertrags.
      expect(pruefe(betrag: 39.99, zahlungen: [(datum: tag(2026, 11, 30), betrag: 44.99)])
          .abweichung, closeTo(5, 1e-9));
    });
  });

  group('Zahlung um eine Beitragsänderung herum', () {
    // 39,99 € monatlich, ab 01.01.2027 44,99 €; Toleranz 7 Tage.
    final lauf = Vertragslauf(
      betrag: 39.99,
      zahlungenProJahr: 12,
      beginn: tag(2024, 1, 1),
      endetAm: null,
      statusAktiv: true,
      staende: [Stand(gueltigAb: tag(2027, 1, 1), wert: 44.99)],
      stichtag: tag(2027, 1, 5),
      planjahr: 2026,
      toleranzTage: 7,
    );

    Zahlungsstand zahlung(DateTime datum, double betrag) => pruefe(
          betrag: 39.99,
          zahlungen: [(datum: datum, betrag: betrag)],
          am: tag(2027, 1, 5),
          abweichungFuerZahlung: lauf.abweichungFuerZahlung,
        );

    test('es zählt die kleinste Abweichung zum Beitrag am Tag, eine Toleranz später oder früher',
        () {
      for (final (datum, betrag, abweichung, check) in [
        (tag(2026, 12, 28), 39.99, 0.0, Zahlungscheck.ok),
        (tag(2026, 12, 28), 44.99, 0.0, Zahlungscheck.ok),
        (tag(2026, 12, 28), 42.00, 2.01, Zahlungscheck.betragWeichtAb),
        (tag(2027, 1, 3), 39.99, 0.0, Zahlungscheck.ok),
        (tag(2026, 12, 20), 44.99, 5.0, Zahlungscheck.betragWeichtAb),
      ]) {
        final s = zahlung(datum, betrag);
        expect(s.abweichung, closeTo(abweichung, 1e-9), reason: '$datum über $betrag');
        expect(s.check, check, reason: '$datum über $betrag');
      }
    });
  });

  group('erlaubte Abweichung', () {
    test('Strom zahlt 10,00 € mehr', () {
      expect(weichtAb(10), isTrue);
      expect(weichtAb(10, toleranz: 10), isFalse);
      expect(weichtAb(10, toleranz: 5), isTrue);
      expect(weichtAb(10, toleranz: -1), isTrue);
      expect(weichtAb(-10, toleranz: 10), isFalse);
      expect(weichtAb(-10.01, toleranz: 10), isTrue);
    });

    test('ohne Toleranz zählt jeder volle Cent, Rundungsreste nicht', () {
      expect(weichtAb(0), isFalse);
      expect(weichtAb(0.005), isFalse);
      expect(weichtAb(0.01), isTrue);
      expect(weichtAb(-0.01, toleranz: -1), isTrue);
    });

    test('der Zahlungscheck folgt demselben Urteil', () {
      final zahlungen = [(datum: tag(2026, 11, 28), betrag: 60.0)];
      expect(pruefe(zahlungen: zahlungen).check, Zahlungscheck.betragWeichtAb);
      expect(pruefe(zahlungen: zahlungen, betragstoleranz: 10).check, Zahlungscheck.ok);
      expect(pruefe(zahlungen: zahlungen, betragstoleranz: 5).check, Zahlungscheck.betragWeichtAb);
      expect(pruefe(zahlungen: zahlungen, betragstoleranz: -1).check,
          Zahlungscheck.betragWeichtAb);
      // Die Abweichung wird trotzdem genannt.
      expect(pruefe(zahlungen: zahlungen, betragstoleranz: 10).abweichung, closeTo(10, 1e-9));
    });
  });
}
