// Werte zum Jahresende, Steuer und Nebenkosten, Warnungen und Rücknahme des
// Jahresabschlusses.
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

/// Die Werte von heute in den Beispielen.
const _heute = (vermoegen: 72640.0, liquide: 19310.0, kontostand: 2510.4, sparziele: 6700.0);

void main() {
  group('Werte zum Jahresende', () {
    test('Stand zum 31.12., von Hand festgehalten', () {
      final w = jahresendwerte(
        jahr: 2026,
        stichtag: DateTime.utc(2027, 2, 14),
        dezember: (
          vermoegen: 71900,
          schulden: 11320.15,
          liquide: 18900,
          kontostand: 2480.30,
          sparziele: 6550,
          automatischAm: null,
        ),
        heute: _heute,
        schuldenZumJahresende: 11000,
      );
      expect(w.herkunft, Jahresendherkunft.stand);
      expect(w.standZum, DateTime.utc(2026, 12, 31));
      expect(
        (w.vermoegen, w.schulden, w.liquide, w.sparziele, w.kontostandIst, w.automatischAm),
        (71900.0, 11320.15, 18900.0, 6550.0, 2480.30, null),
      );
    });

    test('Stand zum 31.12., automatisch am 02.01.2027 – Abweichung +330,30 €', () {
      final w = jahresendwerte(
        jahr: 2026,
        stichtag: DateTime.utc(2027, 1, 5),
        dezember: (
          vermoegen: 71900,
          schulden: 11320.15,
          liquide: 18900,
          kontostand: 2480.30,
          sparziele: 6550,
          automatischAm: DateTime.utc(2027, 1, 2),
        ),
        heute: _heute,
        schuldenZumJahresende: 11000,
      );
      expect(w.herkunft, Jahresendherkunft.standAutomatisch);
      expect(w.automatischAm, DateTime.utc(2027, 1, 2));
      expect(w.kontostandIst, 2480.30);
      // Plan-Kontostand 2.150,00 €: „Laut Auszug“ weicht um +330,30 € ab.
      expect(w.kontostandIst! - 2150, closeTo(330.30, 1e-9));
    });

    test('ohne Stand: Werte von heute, Schulden zum 31.12., kein Kontostand laut Auszug', () {
      final w = jahresendwerte(
        jahr: 2026,
        stichtag: DateTime.utc(2027, 2, 14, 9, 30),
        heute: _heute,
        schuldenZumJahresende: 11320.15,
      );
      expect(w.herkunft, Jahresendherkunft.heute);
      expect(w.standZum, DateTime.utc(2027, 2, 14));
      expect(
        (w.vermoegen, w.schulden, w.liquide, w.sparziele, w.kontostandIst),
        (72640.0, 11320.15, 19310.0, 6700.0, null),
      );
    });

    test('vor dem Jahresende ohne Stand: alles vom Tag des Abschlusses', () {
      final w = jahresendwerte(
        jahr: 2026,
        stichtag: DateTime.utc(2026, 12, 20),
        heute: _heute,
        schuldenZumJahresende: 11402.30,
      );
      expect(w.herkunft, Jahresendherkunft.heute);
      expect(w.standZum, DateTime.utc(2026, 12, 20));
      expect(w.schulden, 11402.30);
    });

    test('was der Stand nicht hat, bleibt leer – auch wenn heute ein Wert da ist', () {
      final w = jahresendwerte(
        jahr: 2026,
        stichtag: DateTime.utc(2027, 1, 10),
        dezember: (
          vermoegen: 50000,
          schulden: 0,
          liquide: null,
          kontostand: null,
          sparziele: null,
          automatischAm: null,
        ),
        heute: _heute,
        schuldenZumJahresende: 0,
      );
      expect((w.liquide, w.sparziele, w.kontostandIst), (null, null, null));
    });
  });

  group('Steuer und Nebenkosten', () {
    test('was je Auswahl gespeichert wird', () {
      expect(ergebniswerte(Ergebnisstand.vorlaeufig, 612),
          (ergebnis: 612.0, schaetzung: 612.0, vorlaeufig: true));
      expect(ergebniswerte(Ergebnisstand.vorlaeufig, null),
          (ergebnis: null, schaetzung: null, vorlaeufig: true));
      expect(ergebniswerte(Ergebnisstand.endgueltig, -84.2),
          (ergebnis: -84.2, schaetzung: null, vorlaeufig: false));
      expect(ergebniswerte(Ergebnisstand.entfaellt, 99),
          (ergebnis: null, schaetzung: null, vorlaeufig: false));
    });

    NebenkostenVorbelegung vorbelegung({DateTime? von, DateTime? bis, bool positionen = true}) =>
        nebenkostenVorbelegung(
          jahr: 2026,
          von: von,
          bis: bis,
          hatPositionen: positionen,
          ergebnis: 84.2,
        );

    test('eine Abrechnung bis zum 31.12. des Jahres ist das Ergebnis laut Abrechnung', () {
      expect(vorbelegung(von: DateTime.utc(2026), bis: DateTime.utc(2026, 12, 31)), (
        betrag: 84.2,
        stand: Ergebnisstand.endgueltig,
        hilfe: 'Abrechnung 01.01.2026–31.12.2026 aus „Nebenkosten“',
      ));
    });

    test('ein Zeitraum, der im Jahr endet, zählt auch, wenn er früher beginnt', () {
      final v = vorbelegung(von: DateTime.utc(2025, 7), bis: DateTime.utc(2026, 6, 30));
      expect((v.betrag, v.stand), (84.2, Ergebnisstand.endgueltig));
      expect(v.hilfe, 'Abrechnung 01.07.2025–30.06.2026 aus „Nebenkosten“');
    });

    test('die Abrechnung des Vorjahrs bleibt draußen, das Ergebnis ist vorläufig', () {
      expect(vorbelegung(von: DateTime.utc(2025), bis: DateTime.utc(2025, 12, 31)), (
        betrag: null,
        stand: Ergebnisstand.vorlaeufig,
        hilfe: 'Die erfasste Abrechnung gilt für 01.01.2025–31.12.2025 – das Ergebnis für 2026 '
            'trägst du später im Jahresblatt ein.',
      ));
    });

    test('bewusst anders als die Finanzmappe: ihre Abrechnung 2025 zählt nicht für 2026', () {
      final mappe = Finanzmappe.laden();
      final eck = (mappe.bereich('nebenkosten') as Map<String, dynamic>)['eckdaten']
          as Map<String, dynamic>;
      final weitere = (mappe.bereich('jahresabschluss') as Map<String, dynamic>)['weitere']
          as Map<String, dynamic>;
      // Die Mappe trägt das Ergebnis der Abrechnung des Vorjahrs ins Planjahr ein.
      expect(mappe.planjahr, 2026);
      expect(weitere['nebenkosten'], isNotNull);

      final v = nebenkostenVorbelegung(
        jahr: mappe.planjahr,
        von: datumAus(eck['von']),
        bis: datumAus(eck['bis']),
        hatPositionen: mappe.zeilen('tblNebenkosten').any((z) => z['Schlüssel'] != null),
        ergebnis: (weitere['nebenkosten'] as num).toDouble(),
      );
      expect((v.betrag, v.stand), (null, Ergebnisstand.vorlaeufig));
      expect(v.hilfe, contains('01.01.2025–31.12.2025'));
    });

    test('ohne Ende des Zeitraums ist das Ergebnis vorläufig', () {
      expect(vorbelegung(von: DateTime.utc(2026)), (
        betrag: null,
        stand: Ergebnisstand.vorlaeufig,
        hilfe: 'Die erfasste Abrechnung hat keinen Zeitraum – das Ergebnis für 2026 trägst du '
            'später im Jahresblatt ein.',
      ));
    });

    test('ohne Positionen gibt es keine Abrechnung', () {
      expect(
        vorbelegung(von: DateTime.utc(2026), bis: DateTime.utc(2026, 12, 31), positionen: false),
        (
          betrag: null,
          stand: Ergebnisstand.entfaellt,
          hilfe: 'Keine Nebenkostenabrechnung erfasst',
        ),
      );
    });
  });

  group('Warnungen', () {
    List<Abschlusswarnung> warnungen({
      DateTime? stichtag,
      Jahresendherkunft herkunft = Jahresendherkunft.stand,
      bool etwas = true,
      bool zeile = false,
      List<Monatsdaten>? monate,
    }) =>
        abschlusswarnungen(
          jahr: 2026,
          stichtag: stichtag ?? DateTime.utc(2027, 2, 14),
          herkunft: herkunft,
          etwasFestzuhalten: etwas,
          zeileVorhanden: zeile,
          monate: monate ?? List.filled(12, Monatsdaten.buchungen),
        );

    test('nach dem Jahresende mit geprüftem Stand keine', () {
      expect(warnungen(), isEmpty);
    });

    test('vor dem Jahresende – der 31.12. zählt noch dazu', () {
      expect(warnungen(stichtag: DateTime.utc(2026, 12, 20)), [Abschlusswarnung.vorJahresende]);
      expect(warnungen(stichtag: DateTime.utc(2026, 12, 31)), [Abschlusswarnung.vorJahresende]);
      expect(warnungen(stichtag: DateTime.utc(2027)), isEmpty);
    });

    test('automatischer Stand', () {
      expect(warnungen(herkunft: Jahresendherkunft.standAutomatisch),
          [Abschlusswarnung.standUngeprueft]);
    });

    test('kein Stand nur nach dem Jahresende und nur mit etwas festzuhalten', () {
      expect(warnungen(herkunft: Jahresendherkunft.heute), [Abschlusswarnung.keinStand]);
      expect(warnungen(herkunft: Jahresendherkunft.heute, etwas: false), isEmpty);
      expect(
        warnungen(herkunft: Jahresendherkunft.heute, stichtag: DateTime.utc(2026, 12, 20)),
        [Abschlusswarnung.vorJahresende],
      );
    });

    test('vorhandene Zeile und Monate mit nur Zahlungen', () {
      expect(warnungen(zeile: true), [Abschlusswarnung.zeileVorhanden]);
      expect(
        warnungen(monate: [
          ...List.filled(11, Monatsdaten.buchungen),
          Monatsdaten.nurZahlungen,
        ]),
        [Abschlusswarnung.nurZahlungen],
      );
      expect(warnungen(monate: List.filled(12, Monatsdaten.keine)), isEmpty);
    });

    test('alle zugleich in fester Reihenfolge', () {
      expect(
        abschlusswarnungen(
          jahr: 2026,
          stichtag: DateTime.utc(2026, 12, 31),
          herkunft: Jahresendherkunft.standAutomatisch,
          etwasFestzuhalten: true,
          zeileVorhanden: true,
          monate: [Monatsdaten.nurZahlungen, ...List.filled(11, Monatsdaten.keine)],
        ),
        [
          Abschlusswarnung.vorJahresende,
          Abschlusswarnung.standUngeprueft,
          Abschlusswarnung.zeileVorhanden,
          Abschlusswarnung.nurZahlungen,
        ],
      );
      // Ein Jahr, das lange zurückliegt, ohne Stand.
      expect(
        abschlusswarnungen(
          jahr: 2024,
          stichtag: DateTime.utc(2027, 3, 1),
          herkunft: Jahresendherkunft.heute,
          etwasFestzuhalten: true,
          zeileVorhanden: true,
          monate: [Monatsdaten.nurZahlungen, ...List.filled(11, Monatsdaten.keine)],
        ),
        [
          Abschlusswarnung.keinStand,
          Abschlusswarnung.zeileVorhanden,
          Abschlusswarnung.nurZahlungen,
        ],
      );
    });
  });

  group('Rücknahme', () {
    final am = DateTime.utc(2027, 1, 10);
    bool moeglich({int? planjahr = 2027, Map<int, DateTime?>? archiv}) => ruecknehmbar(
          jahr: 2026,
          abgeschlossenAm: am,
          planjahr: planjahr,
          archivjahre: archiv ?? {2024: null, 2025: DateTime.utc(2026, 1, 8), 2026: am},
        );

    test('mit dem Planjahr danach und der Zeile dieses Abschlusses', () {
      expect(moeglich(), isTrue);
    });

    test('nicht, wenn das Planjahr woanders steht', () {
      expect(moeglich(planjahr: 2026), isFalse);
      expect(moeglich(planjahr: 2028), isFalse);
      expect(moeglich(planjahr: null), isFalse);
    });

    test('nicht, wenn ein späteres Jahr archiviert ist', () {
      expect(moeglich(archiv: {2026: am, 2027: null}), isFalse);
    });

    test('nicht ohne die Zeile des Jahres oder mit einer anderen', () {
      expect(moeglich(archiv: {2025: null}), isFalse);
      expect(moeglich(archiv: {2026: null}), isFalse);
      expect(moeglich(archiv: {2026: DateTime.utc(2027, 1, 11)}), isFalse);
    });
  });
}
