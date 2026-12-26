// Das Wohngeld vor und nach der Neuregelung: Werbungskosten, Obergrenze und das
// Ergebnis mit dem geplanten Pauschbetrag. Beide Pauschbeträge stehen hier fest,
// damit eine spätere Lieferung der Werte nichts ändert.
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/data/seed/wohngeldtabellen.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeld.dart';
import 'package:finanzplanung/domain/zuschuesse/wohngeldregeln.dart';
import 'package:finanzplanung/domain/zuschuesse/zuschuesse.dart';
import 'package:flutter_test/flutter_test.dart';

/// Die Werte für [jahr]: bis 2026 Pauschbetrag 1.230 € und Mindestbetrag 10 €,
/// danach [pauschbetrag] und 15 €.
Parametersatz _parameter(int jahr, {double pauschbetrag = 1430}) => Parametersatz(jahr, {
      for (final p in steuerparameter2026) p.schluessel: p.wert,
      if (jahr >= 2027) ...{'P_ANPausch': pauschbetrag, 'P_WoGMin': 15.0},
    });

/// Lohn mit einbehaltener Steuer und Rentenbeitrag.
Einkommensangaben _lohn(double brutto, {double werbungskosten = 1230, double aktivrente = 0}) =>
    Einkommensangaben(
      bruttolohn: brutto,
      werbungskosten: werbungskosten,
      aktivrente: aktivrente,
      zahltLohnsteuer: brutto > 0,
      zahltRentenversicherung: brutto > 0,
    );

/// Markus allein in Mietenstufe IV mit 550 € Miete, wenn nichts anderes steht.
Zuschusspruefung _pruefe(
  int jahr,
  Einkommensangaben person1, {
  Einkommensangaben person2 = const Einkommensangaben(),
  double pauschbetrag = 1430,
  double? zuletztBeschlossen = 1230,
  int erwachsene = 1,
  double miete = 550,
}) =>
    Zuschusspruefung.berechne(
      eingaben: Zuschusseingaben(
        mietenstufe: 'IV',
        erwachsene: erwachsene,
        bruttokaltmiete: miete,
      ),
      grundlagen: Zuschussgrundlagen(
        kinder: 0,
        person1: person1,
        person2: person2,
        erklaerungen: const [],
        kindergeldErfasst: false,
        riesterjahre: const {},
        nettoeinkommen: 0,
        kapitaldienst: null,
        rentenBrutto: 0,
        rentenNetto: 0,
      ),
      parameter: _parameter(jahr, pauschbetrag: pauschbetrag),
      zuletztBeschlossenerPauschbetrag: zuletztBeschlossen,
    );

void main() {
  test('der geltende und der geplante Pauschbetrag', () {
    expect(
      wohngeldpauschbetrag(parameterwert: 1430, zuletztBeschlossen: 1230),
      (geltend: 1230.0, vorlaeufig: 1430.0),
    );
    expect(wohngeldpauschbetrag(parameterwert: 1230), (geltend: 1230.0, vorlaeufig: null));
    expect(wohngeldpauschbetrag(parameterwert: 1430), (geltend: 1430.0, vorlaeufig: null));
    expect(
      wohngeldpauschbetrag(parameterwert: 1230, zuletztBeschlossen: 1230),
      (geltend: 1230.0, vorlaeufig: null),
    );
  });

  group('Auswahl nach dem Planjahr', () {
    Wohngeldregeln fuer(int jahr) =>
        Wohngeldregeln.fuer(_parameter(jahr), zuletztBeschlossenerPauschbetrag: 1230);

    test('bis 2026 die bisherigen Regeln, ab 2027 die neuen', () {
      expect([for (final jahr in [2025, 2026, 2027, 2028]) fuer(jahr).neu],
          [false, false, true, true]);
      for (final jahr in [2027, 2028]) {
        expect((fuer(jahr).jahr, fuer(jahr).pauschbetrag, fuer(jahr).vorlaeufigerPauschbetrag),
            (jahr, 1230, 1430));
      }
    });

    test('vor 2027 gibt es keinen geplanten Pauschbetrag', () {
      final alt = Wohngeldregeln.fuer(_parameter(2026), zuletztBeschlossenerPauschbetrag: 1000);
      expect((alt.pauschbetrag, alt.vorlaeufigerPauschbetrag), (1230, null));
      expect(alt.mitVorlaeufigem, isNull);
    });

    test('mit dem geplanten Pauschbetrag gelten sonst dieselben Regeln', () {
      final geplant = fuer(2027).mitVorlaeufigem!;
      expect((geplant.jahr, geplant.neu, geplant.pauschbetrag), (2027, true, 1430));
      expect((geplant.vorlaeufigerPauschbetrag, geplant.mitVorlaeufigem), (null, null));
      expect(Wohngeldregeln.fuer(_parameter(2027)).mitVorlaeufigem, isNull);
    });

    test('Werbungskosten zum Lohn', () {
      double abzug(int jahr, {double lohn = 18000, double angesetzt = 3000}) =>
          fuer(jahr).werbungskosten(angesetzt: angesetzt, steuerpflichtigerLohn: lohn);
      expect((abzug(2026), abzug(2027)), (3000, 1230));
      expect(abzug(2027, angesetzt: 0), 1230);
      expect(abzug(2027, lohn: 1229), 1229);
      expect(abzug(2027, lohn: 1231), 1230);
      expect(abzug(2027, lohn: 0), 0);
      expect(abzug(2027, lohn: -5), 0);

      // Ein höherer geltender Betrag geht auch über den der Steuerschätzung.
      final eigener = Wohngeldregeln.fuer(
        _parameter(2027),
        zuletztBeschlossenerPauschbetrag: 1500,
      );
      expect(eigener.werbungskosten(angesetzt: 1430, steuerpflichtigerLohn: 18000), 1500);
    });

    test('Werbungskosten zur Rente', () {
      expect(fuer(2026).werbungskostenRente(80, 102), 102);
      expect(fuer(2027).werbungskostenRente(80, 102), 80);
      for (final jahr in [2026, 2027]) {
        expect(fuer(jahr).werbungskostenRente(12000, 102), 102);
        expect(fuer(jahr).werbungskostenRente(0, 102), 0);
      }
    });

    test('Obergrenze', () {
      expect((fuer(2026).begrenzt(426, 392), fuer(2027).begrenzt(426, 392)), (426, 392));
      expect(fuer(2027).begrenzt(391, 392), 391);
    });
  });

  group('eine Person mit 18.000 € Lohn und 3.000 € Werbungskosten', () {
    test('2026 mit den vollen Werbungskosten', () {
      final p = _pruefe(2026, _lohn(18000, werbungskosten: 3000));
      expect(p.gesamteinkommen, closeTo(875, 1e-9));
      expect(p.wohngeld.m, closeTo(640.6, 1e-9));
      expect(p.wohngeld.ungerundet, closeTo(351.30, 0.005));
      expect(p.wohngeld.betrag, 351);
      expect(p.wohngeld.einkommensgrenze, closeTo(1540.65, 0.005));
      // Ein früherer Wert ändert daran nichts.
      expect((p.vorlaeufigesWohngeld, p.pauschbetragWeichtAb), (null, false));
    });

    for (final jahr in [2027, 2028]) {
      test('$jahr mit dem geltenden Pauschbetrag, daneben der geplante', () {
        final p = _pruefe(jahr, _lohn(18000, werbungskosten: 3000));
        expect(p.person1.werbungskosten, 1230);
        expect(p.gesamteinkommen, closeTo(978.25, 1e-9));
        expect(p.wohngeld.ungerundet, closeTo(301.09, 0.005));
        expect(p.wohngeld.betrag, 301);
        expect(p.wohngeld.einkommensgrenze, closeTo(1531.45, 0.005));
        expect(p.vorlaeufigesWohngeld, (betrag: 307.0, pauschbetrag: 1430.0));
        expect(p.pauschbetragWeichtAb, isTrue);
      });
    }

    test('mit dem geplanten Pauschbetrag gerechnet', () {
      final p = _pruefe(2027, _lohn(18000), zuletztBeschlossen: null);
      expect(p.gesamteinkommen, closeTo(966.58, 0.005));
      expect(p.wohngeld.ungerundet, closeTo(306.81, 0.005));
    });

    test('steht der Pauschbetrag fest, gibt es keine Angabe daneben', () {
      for (final (pauschbetrag, betrag) in [(1230.0, 301), (1430.0, 307)]) {
        final p = _pruefe(
          2027,
          _lohn(18000, werbungskosten: 3000),
          pauschbetrag: pauschbetrag,
          zuletztBeschlossen: null,
        );
        expect(p.wohngeld.betrag, betrag);
        expect((p.vorlaeufigesWohngeld, p.pauschbetragWeichtAb), (null, false));
      }
    });
  });

  test('zwei Personen mit Lohn: Der Pauschbetrag geht bei jeder ab', () {
    final p = _pruefe(2027, _lohn(18000), person2: _lohn(12000), erwachsene: 2, miete: 700);
    expect(p.summe((e) => e.werbungskosten), 2460);
    expect(p.wohngeld.m, closeTo(786.4, 1e-9));
    expect(p.gesamteinkommen, closeTo(1606.5, 1e-9));
    expect(p.wohngeld.betrag, 240);
    expect(p.vorlaeufigesWohngeld, (betrag: 251.0, pauschbetrag: 1430.0));
  });

  test('gerechnet 0 €, mit dem geplanten Pauschbetrag 21 €', () {
    final p = _pruefe(2027, _lohn(27500));
    expect(p.gesamteinkommen, closeTo(1532.42, 0.005));
    expect(p.wohngeld.ungerundet, closeTo(14.48, 0.005));
    expect((p.wohngeld.betrag, p.wohngeld.status), (0, Wohngeldstatus.knapp));
    expect(p.vorlaeufigesWohngeld, (betrag: 21.0, pauschbetrag: 1430.0));
    expect(p.zeile(Leistung.wohngeld).statustext, '● knapp darüber – Antrag prüfen');
    expect(p.zusaetzlichMoeglich, 0);
  });

  test('der Mindestbetrag: rechnerisch 14 € zählen nur bis 2026', () {
    // Dasselbe Einkommen in beiden Jahren.
    final angaben = _lohn(27500);
    final (alt, neu) = (_pruefe(2026, angaben), _pruefe(2027, angaben));
    expect(alt.gesamteinkommen, neu.gesamteinkommen);
    expect((alt.wohngeld.betrag, neu.wohngeld.betrag), (14, 0));
  });

  test('keine Angabe daneben, wenn beide Male dasselbe herauskommt', () {
    for (final (fall, angaben, miete, betrag, weichtAb) in [
      ('kein Lohn', const Einkommensangaben(renten: 12000), 550.0, null, false),
      ('Lohn unter dem Pauschbetrag', _lohn(1000), 550.0, null, false),
      ('Lohn gleich dem Pauschbetrag', _lohn(1230), 550.0, null, false),
      ('Mindestwert beim Einkommen', _lohn(8000), 550.0, 571, true),
      ('Einkommen zu hoch', _lohn(28000), 550.0, 0, true),
      ('ohne Wohnkosten', _lohn(18000), 0.0, 0, true),
    ]) {
      final p = _pruefe(2027, angaben, miete: miete);
      expect(p.vorlaeufigesWohngeld, isNull, reason: fall);
      expect(p.pauschbetragWeichtAb, weichtAb, reason: fall);
      if (betrag != null) expect(p.wohngeld.betrag, betrag, reason: fall);
    }
  });

  group('Aktivrente', () {
    test('sie zählt voll, der Pauschbetrag mindert nur den übrigen Lohn', () {
      final p = _pruefe(2027, _lohn(30000, aktivrente: 24000));
      expect(p.person1.angaben.steuerpflichtigerLohn, 6000);
      expect(p.person1.summe, 28770);
      final geplant =
          _pruefe(2027, _lohn(30000, aktivrente: 24000), zuletztBeschlossen: null);
      expect(geplant.person1.summe, 28570);
    });

    test('ist der ganze Lohn steuerfrei, geht nichts ab', () {
      final p = _pruefe(2027, _lohn(24000, aktivrente: 24000, werbungskosten: 0));
      expect((p.person1.werbungskosten, p.person1.summe), (0, 24000));
      expect((p.vorlaeufigesWohngeld, p.pauschbetragWeichtAb), (null, false));
    });
  });

  test('das Szenario zieht in jedem Jahr zweimal 102 € von den Renten ab', () {
    for (final jahr in [2026, 2027]) {
      final p = Zuschusspruefung.berechne(
        eingaben: const Zuschusseingaben(erwachsene: 1),
        grundlagen: const Zuschussgrundlagen(
          kinder: 0,
          person1: Einkommensangaben(renten: 12000),
          person2: Einkommensangaben(),
          erklaerungen: [],
          kindergeldErfasst: false,
          riesterjahre: {},
          nettoeinkommen: 0,
          kapitaldienst: null,
          rentenBrutto: 1000,
          rentenNetto: 0,
        ),
        parameter: _parameter(jahr),
      );
      expect(p.szenarioEinkommen, 884.7);
    }
  });

  group('Obergrenze', () {
    Wohngeld wohngeld(int jahr, int mitglieder, String stufe, double miete) => Wohngeld.berechne(
          haushaltsmitglieder: mitglieder,
          mietenstufe: stufe,
          wohnform: wohnformMiete,
          miete: miete,
          einkommen: 0,
          // Derselbe Mindestbetrag in beiden Jahren.
          parameter: _parameter(2026),
          regeln: Wohngeldregeln.fuer(_parameter(jahr)),
        );

    test('elf Personen mit 1 € Miete bekommen ab 2027 höchstens Miete und Entlastungen', () {
      final (alt, neu) = (wohngeld(2026, 11, 'IV', 1), wohngeld(2027, 11, 'IV', 1));
      expect(neu.m, closeTo(392, 1e-9));
      expect(neu.y, 2717);
      expect((alt.betrag, neu.betrag), (426, 392));
      // Das Ergebnis der Formel bleibt zum Nachlesen stehen.
      expect(neu.ungerundet, closeTo(425.86, 0.005));
    });

    test('erst wird begrenzt, dann auf volle Euro gerundet', () {
      for (final (miete, grenze, betrag) in [(1.4, 392.4, 392), (1.5, 392.5, 393)]) {
        final w = wohngeld(2027, 11, 'IV', miete);
        expect(w.m, closeTo(grenze, 1e-9));
        expect(w.betrag, betrag);
      }
    });

    test('sie gilt auch für das Szenario', () {
      Zuschusspruefung p(int jahr) => Zuschusspruefung.berechne(
            eingaben: const Zuschusseingaben(
              mietenstufe: 'IV',
              bruttokaltmiete: 1,
              szenarioMitglieder: 11,
              szenarioEinkommen: 0,
            ),
            grundlagen: _pruefe(jahr, const Einkommensangaben()).grundlagen,
            parameter: _parameter(jahr),
          );
      expect((p(2026).szenario.betrag, p(2027).szenario.betrag), (426, 392));
    });

    test('bei einer bis zehn Personen greift sie nie', () {
      for (var mitglieder = 1; mitglieder <= 10; mitglieder++) {
        for (final stufe in mietenstufen) {
          for (final miete in [1.0, 5000.0]) {
            expect(
              wohngeld(2027, mitglieder, stufe, miete).betrag,
              wohngeld(2026, mitglieder, stufe, miete).betrag,
              reason: '$mitglieder Personen, Stufe $stufe, $miete € Miete',
            );
          }
        }
      }
    });
  });
}
