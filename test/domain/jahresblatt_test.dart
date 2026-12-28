import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/jahresabschluss/jahresblatt.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

/// Das Beispiel 2026 aus dem Entwurf: Quelle Ist, zwölf Monate.
Jahresblatt _blatt({
  int? istMonate = 12,
  double? planAbrechnungen = -300,
  double? anfangssaldo = 2000,
  double? kontostandPlan = 13700,
  double? kontostandIst = 13250,
  DateTime? standZum,
  DateTime? abgeschlossenAm,
  double? steuerErgebnis = 820,
  double? steuerSchaetzung = 820,
  bool steuerVorlaeufig = true,
  double? nebenkostenErgebnis,
  double? nebenkostenSchaetzung,
  bool nebenkostenVorlaeufig = true,
}) =>
    Jahresblatt(
      jahr: 2026,
      einnahmen: 61200,
      ausgaben: 49500,
      gesamtvermoegen: 84500,
      schulden: 11320.15,
      steuerErgebnis: steuerErgebnis,
      nebenkostenErgebnis: nebenkostenErgebnis,
      zinskosten: 1240,
      notiz: '',
      planEinnahmen: 60000,
      planAusgaben: 48000,
      planAbrechnungen: planAbrechnungen,
      istEinnahmen: 61200,
      istAusgaben: 49500,
      istMonate: istMonate,
      quelle: Archivquelle.ist,
      istMaske: 4095,
      anfangssaldo: anfangssaldo,
      kontostandPlan: kontostandPlan,
      kontostandIst: kontostandIst,
      standZum: standZum ?? DateTime.utc(2026, 12, 31),
      abgeschlossenAm: abgeschlossenAm ?? DateTime.utc(2027, 2, 14),
      steuerSchaetzung: steuerSchaetzung,
      steuerVorlaeufig: steuerVorlaeufig,
      nebenkostenSchaetzung: nebenkostenSchaetzung,
      nebenkostenVorlaeufig: nebenkostenVorlaeufig,
    );

/// Eine nachgetragene Zeile: nur die Summen.
Jahresblatt _nurSummen({double? kontostandIst}) => Jahresblatt(
      jahr: 2025,
      einnahmen: 59100,
      ausgaben: 48700,
      gesamtvermoegen: 77900,
      schulden: 13600,
      steuerErgebnis: 1020,
      nebenkostenErgebnis: 140,
      zinskosten: 1330,
      notiz: '',
      kontostandIst: kontostandIst,
    );

void main() {
  group('ergebnisstatus', () {
    test('liest Kennzeichen und Wert nach der Tabelle', () {
      expect(ergebnisstatus(ergebnis: 820, vorlaeufig: true), Ergebnisstatus.vorlaeufig);
      expect(ergebnisstatus(ergebnis: null, vorlaeufig: true), Ergebnisstatus.fehlt);
      expect(ergebnisstatus(ergebnis: 1045.3, vorlaeufig: false), Ergebnisstatus.endgueltig);
      expect(ergebnisstatus(ergebnis: null, vorlaeufig: false), Ergebnisstatus.keines);
    });
  });

  group('vorlaeufigHinweise', () {
    VorlaeufigesJahr jahr(int jahr, {bool steuer = false, bool nebenkosten = false}) =>
        (jahr: jahr, steuer: steuer, nebenkosten: nebenkosten);

    List<(String, String, int?)> zeilen(
      List<VorlaeufigesJahr> jahre, {
      Map<int, ({int da, int von})> bescheide = const {},
      Set<int> ergebnisse = const {},
    }) =>
        [
          for (final h in vorlaeufigHinweise(
            jahre,
            bescheide: bescheide,
            nebenkostenergebnisse: ergebnisse,
          ))
            (h.text, h.status, h.steuerjahr),
        ];

    test('ohne vorläufiges Ergebnis gibt es keine Zeile', () {
      expect(zeilen(const []), isEmpty);
      expect(zeilen([jahr(2026)]), isEmpty);
    });

    test('Steuer und Nebenkosten stehen getrennt, die Steuer zuerst', () {
      expect(zeilen([jahr(2026, steuer: true, nebenkosten: true)]), [
        ('Jahr 2026: Steuer noch vorläufig', 'Bescheid fehlt', 2026),
        ('Jahr 2026: Nebenkosten noch vorläufig', 'Abrechnung fehlt', null),
      ]);
    });

    test('mehrere Jahre stehen aufsteigend, das älteste Steuerjahr führt weiter', () {
      expect(
        zeilen([
          jahr(2026, steuer: true, nebenkosten: true),
          jahr(2025, steuer: true),
          jahr(2024, nebenkosten: true),
        ]),
        [
          ('Steuer noch vorläufig: 2025, 2026', '2 offen', 2025),
          ('Nebenkosten noch vorläufig: 2024, 2026', '2 offen', null),
        ],
      );
    });

    test('„1 von 2 Bescheiden“ nur, wenn einer da ist und einer fehlt', () {
      final eins = [jahr(2026, steuer: true)];
      expect(zeilen(eins, bescheide: {2026: (da: 1, von: 2)}).single.$2, '1 von 2 Bescheiden');
      expect(zeilen(eins, bescheide: {2026: (da: 0, von: 2)}).single.$2, 'Bescheid fehlt');
      expect(zeilen(eins, bescheide: {2026: (da: 2, von: 2)}).single.$2, 'Bescheid fehlt');
      expect(zeilen(eins, bescheide: {2025: (da: 1, von: 2)}).single.$2, 'Bescheid fehlt');
      expect(
        zeilen([...eins, jahr(2025, steuer: true)], bescheide: {2025: (da: 1, von: 2)}).single.$2,
        '2 offen',
      );
    });

    test('steht das Ergebnis des Jahres fest, ist es nur noch zu übernehmen', () {
      final eins = [jahr(2026, nebenkosten: true)];
      const text = 'Jahr 2026: Nebenkosten noch vorläufig';
      expect(zeilen(eins, ergebnisse: {2026}), [(text, 'Ergebnis übernehmen', null)]);
      // Ohne Ergebnis und mit dem eines anderen Jahres fehlt weiter die Abrechnung.
      expect(zeilen(eins), [(text, 'Abrechnung fehlt', null)]);
      expect(zeilen(eins, ergebnisse: {2025}), [(text, 'Abrechnung fehlt', null)]);
      // Ohne vorläufiges Jahr gibt es nichts zu übernehmen.
      expect(zeilen([jahr(2026)], ergebnisse: {2026}), isEmpty);
    });

    test('sind mehrere Jahre vorläufig, nennt die Zeile nur ihre Zahl', () {
      final zwei = [jahr(2026, nebenkosten: true), jahr(2025, nebenkosten: true)];
      const zeile = ('Nebenkosten noch vorläufig: 2025, 2026', '2 offen', null);
      for (final ergebnisse in [<int>{}, {2025}, {2026}, {2025, 2026}]) {
        expect(zeilen(zwei, ergebnisse: ergebnisse), [zeile], reason: '$ergebnisse');
      }
    });

    test('das Ergebnis der Nebenkosten ändert die Zeile der Steuer nicht', () {
      expect(
        zeilen([jahr(2026, steuer: true, nebenkosten: true)], ergebnisse: {2026}),
        [
          ('Jahr 2026: Steuer noch vorläufig', 'Bescheid fehlt', 2026),
          ('Jahr 2026: Nebenkosten noch vorläufig', 'Ergebnis übernehmen', null),
        ],
      );
    });
  });

  group('jahreMitNebenkostenergebnis', () {
    Nebenkostenabrechnung miete(int id, double? laut, {int jahr = 2026}) => abrechnung(
          id,
          Eckdaten(
            von: DateTime.utc(jahr),
            bis: DateTime.utc(jahr, 12, 31),
            ergebnisLautAbrechnung: laut,
          ),
        );
    Nebenkostenabrechnung hausgeld(int id, {DateTime? beschluss}) => abrechnung(
          id,
          Eckdaten(
            wohnform: Wohnform.eigentumswohnung,
            von: DateTime.utc(2026),
            bis: DateTime.utc(2026, 12, 31),
            ergebnisLautAbrechnung: -100,
            beschlussAm: beschluss,
          ),
        );

    for (final (fall, alle, steht) in [
      ('ohne Abrechnung', <Nebenkostenstand>[], false),
      ('nur die des Vorjahrs', [miete(1, -100, jahr: 2025)], false),
      ('mit Ergebnis', [miete(1, -650.63)], true),
      ('ausgeglichen', [miete(1, 0)], true),
      ('ohne Ergebnis', [miete(1, null)], false),
      ('zwei mit Ergebnis', [miete(1, -100), miete(2, 20)], true),
      ('einer von zweien fehlt es', [miete(1, -100), miete(2, null)], false),
      ('Hausgeld ohne Beschluss', [hausgeld(1)], false),
      ('Hausgeld mit Beschluss', [hausgeld(1, beschluss: DateTime.utc(2027, 5, 20))], true),
      ('eine daneben nicht lesbar', [miete(1, -100), unlesbar(2)], false),
    ]) {
      test(fall, () => expect(jahreMitNebenkostenergebnis([2026], alle), steht ? {2026} : isEmpty));
    }

    test('je Jahr für sich, nur für die gefragten Jahre', () {
      final alle = [miete(1, 10, jahr: 2024), miete(2, null, jahr: 2025), miete(3, 30)];
      expect(jahreMitNebenkostenergebnis([2024, 2025, 2026], alle), {2024, 2026});
      expect(jahreMitNebenkostenergebnis([2025, 2026], alle), {2026});
    });
  });

  group('Jahresblatt', () {
    test('die bei der Abgabe festgehaltene Schätzung geht der vom Abschluss vor', () {
      final blatt =
          _blatt(steuerErgebnis: 380.05, steuerSchaetzung: 820, steuerVorlaeufig: false);
      expect(blatt.steuerAbweichung(), closeTo(-439.95, 1e-9));
      expect(blatt.steuerAbweichung(festgehalteneSteuer: 400), closeTo(-19.95, 1e-9));
      final vorlaeufig =
          _blatt(steuerErgebnis: 820, steuerSchaetzung: 820, steuerVorlaeufig: true);
      expect(vorlaeufig.steuerAbweichung(festgehalteneSteuer: 400), isNull);
    });

    test('Saldo von Plan und Ist; Abweichung bei zwölf Monaten', () {
      final b = _blatt();
      expect(b.planSaldo, 11700);
      expect(b.istSaldo, 11700);
      expect(b.istVollstaendig, isTrue);
      expect(b.abweichung(b.planEinnahmen, b.istEinnahmen), 1200);
      expect(b.abweichung(b.planAusgaben, b.istAusgaben), 1500);
      expect(b.abweichung(b.planSaldo, b.istSaldo), 0);
      expect(b.saldo, 11700);
      expect(b.sparquote, closeTo(0.1912, 0.0001));
      expect(b.nettovermoegen, closeTo(73179.85, 1e-9));
    });

    test('mit sieben Ist-Monaten keine Abweichung', () {
      final b = _blatt(istMonate: 7);
      expect(b.istVollstaendig, isFalse);
      expect(b.abweichung(b.planEinnahmen, b.istEinnahmen), isNull);
      expect(b.abweichung(b.planSaldo, b.istSaldo), isNull);
      expect(_blatt(istMonate: null).istVollstaendig, isFalse);
    });

    test('fehlt ein Planwert, gibt es keinen Plan-Saldo', () {
      expect(_blatt(planAbrechnungen: null).planSaldo, isNull);
    });

    test('Abweichung des Kontostands: Auszug minus Plan', () {
      expect(_blatt().kontostandAbweichung, -450);
      expect(_blatt(kontostandIst: null).kontostandAbweichung, isNull);
      expect(_blatt().hatKontostand, isTrue);
      expect(
        _blatt(anfangssaldo: null, kontostandPlan: null, kontostandIst: null).hatKontostand,
        isFalse,
      );
    });

    test('eine nachgetragene Zeile hat nur Summen, mit Kontostand laut Auszug aber den '
        'Kontostand', () {
      final ohne = _nurSummen();
      expect(ohne.nurSummen, isTrue);
      expect(ohne.hatKontostand, isFalse);
      expect(ohne.planSaldo, isNull);
      expect(ohne.istSaldo, isNull);
      expect(ohne.vermoegensherkunft, Vermoegensherkunft.unbekannt);
      expect((ohne.steuerStatus, ohne.nebenkostenStatus),
          (Ergebnisstatus.endgueltig, Ergebnisstatus.endgueltig));

      final mit = _nurSummen(kontostandIst: 3100);
      expect(mit.nurSummen, isTrue);
      expect(mit.hatKontostand, isTrue);
    });

    test('Herkunft des Vermögens aus dem Tag des Stands', () {
      expect(_blatt(standZum: DateTime.utc(2026, 12, 31)).vermoegensherkunft,
          Vermoegensherkunft.jahresende);
      expect(_blatt(standZum: DateTime.utc(2027, 2, 14)).vermoegensherkunft,
          Vermoegensherkunft.nachJahresende);
      expect(_blatt(standZum: DateTime.utc(2026, 12, 20)).vermoegensherkunft,
          Vermoegensherkunft.vorJahresende);
      expect(_nurSummen().vermoegensherkunft, Vermoegensherkunft.unbekannt);
    });

    test('Abweichung zur Schätzung nur bei einem endgültigen Ergebnis mit Schätzung', () {
      expect(_blatt().steuerAbweichung(), isNull);
      final bescheid = _blatt(steuerErgebnis: 1045.3, steuerVorlaeufig: false);
      expect(bescheid.steuerStatus, Ergebnisstatus.endgueltig);
      expect(bescheid.steuerAbweichung(), closeTo(225.3, 1e-9));
      expect(
        _blatt(steuerErgebnis: 1045.3, steuerVorlaeufig: false, steuerSchaetzung: null)
            .steuerAbweichung(),
        isNull,
      );
      expect(_blatt(steuerErgebnis: null, steuerVorlaeufig: false).steuerAbweichung(), isNull);

      final nebenkosten = _blatt(
        nebenkostenErgebnis: 120.4,
        nebenkostenSchaetzung: -150,
        nebenkostenVorlaeufig: false,
      );
      expect(nebenkosten.nebenkostenAbweichung, closeTo(270.4, 1e-9));
      expect(_blatt().nebenkostenStatus, Ergebnisstatus.fehlt);
    });
  });
}
