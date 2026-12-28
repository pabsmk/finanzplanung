// Zahl der Abschläge im Jahr und „Ohne Abschlag“.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:flutter_test/flutter_test.dart';

Preisstand stand(DateTime ab, double abschlag, [int? anzahl]) => Preisstand(
      gueltigAb: ab,
      abschlagMonat: abschlag,
      abschlaegeJahr: anzahl,
      bestandteile: const [
        Preisbestandteil(bezeichnung: 'Arbeitspreis', art: Preisart.jeEinheit, betrag: 0.5),
      ],
    );

void main() {
  final beginn = datum(2026, 1, 1);
  final ende = datum(2027, 1, 1);

  /// 1.000 kWh in 100 Tagen: 3.650 kWh und 1.825 € im Jahr.
  ZaehlerStand rechne(
    List<Preisstand> staende, {
    bool mitBeginn = true,
    bool mitAblesung = true,
    DateTime? stichtag,
  }) =>
      berechneZaehler(
        preise: Preisverlauf(staende),
        abrechnungsbeginn: mitBeginn ? beginn : null,
        standBeiBeginn: 0,
        ablesungen: [if (mitAblesung) (datum: datum(2026, 4, 11), stand: 1000.0)],
        stichtag: stichtag ?? datum(2026, 4, 20),
        ableseintervallTage: 35,
      );

  group('Abschläge im Jahr', () {
    test('elf zu 80 € sind 880 €, sechs Monate davon 440 €', () {
      final elf = stand(beginn, 80, 11);
      expect(elf.abschlaegeFuer(12), 880);
      expect(elf.abschlaegeFuer(6), 440);
      expect(Preisverlauf([elf]).abschlaege(beginn, ende), 880);
      expect(Preisverlauf([elf]).abschlaege(beginn, datum(2026, 7, 1)), 440);
      expect(rechne([elf]).abschlaegeJahr, 880);
    });

    test('jeder Preisstand zählt mit seiner eigenen Anzahl', () {
      // Vier Monate 50 €, dann acht Monate 60 € bei elf Zahlungen: 200 + 440.
      final preise = Preisverlauf([stand(beginn, 50, 12), stand(datum(2026, 5, 1), 60, 11)]);
      expect(preise.abschlaege(beginn, ende), 640);
    });

    test('eine Zahlung im Jahr', () {
      expect(stand(beginn, 900, 1).abschlaegeFuer(12), 900);
    });

    test('ohne Abrechnungsbeginn zählt der heutige Preisstand mit seiner Anzahl', () {
      final staende = [stand(beginn, 50), stand(datum(2026, 7, 1), 80, 11)];
      expect(rechne(staende, mitBeginn: false).abschlaegeJahr, 600);
      expect(
        rechne(staende, mitBeginn: false, stichtag: datum(2026, 7, 1)).abschlaegeJahr,
        880,
      );
      expect(rechne(const [], mitBeginn: false).abschlaegeJahr, 0);
    });
  });

  group('Ohne Abschlag', () {
    test('das ganze Jahr: Kosten ja, Ergebnis nein, eigener Status', () {
      final s = rechne([stand(beginn, 0, 0)]);
      expect(s.ohneAbschlag, isTrue);
      expect(s.status, Zaehlerstatus.ohneAbschlag);
      expect(s.prognoseErgebnis, isNull);
      expect(s.abschlaegeJahr, 0);
      expect(s.prognoseJahresverbrauch, closeTo(3650, 1e-9));
      expect(s.prognoseJahreskosten, closeTo(1825, 1e-9));
    });

    test('auch bei zwei Preisständen, wenn beide ohne Abschlag sind', () {
      final s = rechne([stand(beginn, 0, 0), stand(datum(2026, 7, 1), 0, 0)]);
      expect(s.status, Zaehlerstatus.ohneAbschlag);
    });

    test('nur für einen Teil des Jahres: Die übrigen Abschläge zählen', () {
      final s = rechne([stand(beginn, 0, 0), stand(datum(2026, 7, 1), 100)]);
      expect(s.ohneAbschlag, isFalse);
      expect(s.abschlaegeJahr, 600);
      expect(s.prognoseErgebnis, closeTo(-1225, 1e-9));
      expect(s.status, Zaehlerstatus.nachzahlung);
      final hoch = rechne([stand(beginn, 0, 0), stand(datum(2026, 7, 1), 400)]);
      expect(hoch.status, Zaehlerstatus.guthaben);
    });

    test('ein Preisstand vor oder nach dem Abrechnungsjahr entscheidet nicht mit', () {
      final s = rechne([
        stand(datum(2025, 1, 1), 70),
        stand(beginn, 0, 0),
        stand(ende, 90),
      ]);
      expect(s.status, Zaehlerstatus.ohneAbschlag);
      final letzterTag = rechne([stand(beginn, 0, 0), stand(datum(2026, 12, 31), 90)]);
      expect(letzterTag.ohneAbschlag, isFalse);
    });

    test('ein Abschlag von 0 € ohne diese Angabe rechnet wie jeder andere', () {
      for (final anzahl in [null, 12, 11]) {
        final s = rechne([stand(beginn, 0, anzahl)]);
        expect(s.ohneAbschlag, isFalse);
        expect(s.prognoseErgebnis, closeTo(-1825, 1e-9));
        expect(s.status, Zaehlerstatus.nachzahlung);
      }
    });

    test('ein stehen gebliebener Betrag zählt nicht', () {
      expect(stand(beginn, 80, 0).abschlaegeFuer(12), 0);
    });

    test('keine Ablesung, fällige Ablesung und fehlende Prognose gehen vor', () {
      final ohne = [stand(beginn, 0, 0)];
      expect(rechne(ohne, mitAblesung: false).status, Zaehlerstatus.keineAblesung);
      expect(rechne(ohne, stichtag: datum(2026, 6, 1)).status, Zaehlerstatus.ablesungFaellig);
      expect(rechne(ohne, mitBeginn: false).status, Zaehlerstatus.ohnePrognose);
    });

    test('ohne Abrechnungsbeginn entscheidet der heutige Preisstand', () {
      final staende = [stand(beginn, 50), stand(datum(2026, 7, 1), 0, 0)];
      expect(rechne(staende, mitBeginn: false).ohneAbschlag, isFalse);
      expect(
        rechne(staende, mitBeginn: false, stichtag: datum(2026, 7, 1)).ohneAbschlag,
        isTrue,
      );
    });

    test('ohne Preisstand oder ohne Zeitraum gibt es kein „Ohne Abschlag“', () {
      expect(Preisverlauf(const []).ohneAbschlag(beginn, ende), isFalse);
      expect(Preisverlauf([stand(beginn, 0, 0)]).ohneAbschlag(beginn, beginn), isFalse);
      expect(rechne(const []).ohneAbschlag, isFalse);
      expect(rechne(const [], mitBeginn: false).ohneAbschlag, isFalse);
    });

    test('eine festgehaltene Abrechnung hat trotzdem ein Ergebnis', () {
      final v = berechneAbrechnung(
        von: beginn,
        bis: datum(2026, 12, 31),
        anfangsstand: 0,
        endstand: 1000,
        ablesungen: const [],
        preise: Preisverlauf([stand(beginn, 0, 0)]),
      );
      expect(v.abschlaegeLautApp, 0);
      expect(v.ergebnis, closeTo(-500, 1e-9));
    });
  });

  group('Vorrat', () {
    final fest = Preisstand(
      gueltigAb: beginn,
      abschlagMonat: 80,
      abschlaegeJahr: 11,
      mitgeteiltAm: datum(2025, 11, 20),
      bestandteile: const [
        Preisbestandteil(
          bezeichnung: 'Tankmiete',
          art: Preisart.jeJahr,
          betrag: 120,
          zaehlwerk: 2,
          ohneAbzugszaehler: true,
        ),
      ],
    );

    test('eigene Preise je Einheit lassen die übrigen Angaben stehen', () {
      final verlauf = Preisverlauf([fest]).mitEinheitspreisen([(ab: beginn, preis: 0.9)]);
      final s = verlauf.staende.single;
      expect((s.abschlaegeJahr, s.mitgeteiltAm), (11, datum(2025, 11, 20)));
      final [vorrat, miete] = s.bestandteile;
      expect((vorrat.bezeichnung, vorrat.zaehlwerk, vorrat.ohneAbzugszaehler),
          ('Vorrat', null, null));
      expect((miete.bezeichnung, miete.zaehlwerk, miete.ohneAbzugszaehler),
          ('Tankmiete', 2, true));
    });

    test('er kennt kein „Ohne Abschlag“', () {
      final s = berechneZaehler(
        preise: Preisverlauf([stand(beginn, 0, 0)]),
        abrechnungsbeginn: beginn,
        standBeiBeginn: 0,
        ablesungen: [(datum: datum(2026, 4, 11), stand: 1000)],
        stichtag: datum(2026, 4, 20),
        ableseintervallTage: 35,
        vorrat: (letzterBestand: 2000, seitherGeliefert: 0, meldebestand: null),
      );
      expect((s.ohneAbschlag, s.status), (false, Zaehlerstatus.vorratReicht));
    });
  });

  test('ohne Angabe bleiben die neuen Felder leer', () {
    final s = Preisstand.einfach(gueltigAb: beginn, arbeitspreis: 0.3, abschlagMonat: 50);
    expect((s.abschlaegeJahr, s.mitgeteiltAm, s.ohneAbschlag), (null, null, false));
    expect(s.bestandteile.map((b) => (b.zaehlwerk, b.ohneAbzugszaehler)),
        everyElement((null, null)));
  });
}
