// Werte zum Jahresende, Steuer und Nebenkosten, Warnungen und Rücknahme des
// Jahresabschlusses.
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/jahresabschluss/abschlusswerte.dart';
import 'package:finanzplanung/domain/jahresabschluss/archivquelle.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:finanzplanung/domain/steuer/bescheidstand.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';
import 'nebenkosten_beispiel.dart';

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

  group('Vorbelegung der Steuer', () {
    Bescheidstand stand({
      int da = 0,
      int ohne = 0,
      int von = 2,
      double? summe,
      bool sicher = true,
    }) =>
        Bescheidstand(
          eingetragen: da,
          ohneErklaerung: ohne,
          erwartet: von,
          summe: summe,
          vollstaendig: da + ohne == von,
          alleOhneErklaerung: ohne == von,
          sicher: sicher,
        );

    Steuervorbelegung vorbelegung(
      Bescheidstand bescheide, {
      double? erwartet = 820,
      DateTime? vom,
      bool rechenfehler = false,
    }) =>
        Steuervorbelegung.aus(
          bescheide: bescheide,
          erwartet: erwartet,
          festgehalten: 790,
          bescheidVom: vom,
          rechenfehler: rechenfehler,
        );

    (double?, Ergebnisstand, double?, bool) werte(Steuervorbelegung v) =>
        (v.betrag, v.stand, v.schaetzung, v.gesperrt);

    test('sind alle Bescheide da, gilt ihre Summe', () {
      final einer = vorbelegung(stand(da: 1, von: 1, summe: 380.05), vom: DateTime.utc(2027, 5, 5));
      expect(werte(einer), (380.05, Ergebnisstand.endgueltig, 790, true));
      expect(einer.hilfe,
          'Aus dem Bescheid vom 05.05.2027 – ändern kannst du ihn im Modul Steuer');
      expect(vorbelegung(stand(da: 1, von: 1, summe: 1)).hilfe,
          'Laut Bescheid – ändern kannst du ihn im Modul Steuer');

      final zwei = vorbelegung(stand(da: 2, summe: 380.05), vom: DateTime.utc(2027, 5, 5));
      expect(werte(zwei), (380.05, Ergebnisstand.endgueltig, 790, true));
      expect(zwei.hilfe, 'Aus 2 Bescheiden – ändern kannst du sie im Modul Steuer');
      // Ein Bescheid geht auch einem Rechenfehler vor.
      expect(vorbelegung(stand(da: 2, summe: 380.05), rechenfehler: true).betrag, 380.05);
    });

    test('ohne jede Erklärung entfällt das Ergebnis', () {
      final v = vorbelegung(stand(ohne: 2));
      expect(werte(v), (null, Ergebnisstand.entfaellt, null, true));
      expect(v.hilfe, 'Im Modul Steuer als „keine Erklärung“ festgelegt');
    });

    test('sonst steht die Schätzung vorläufig da', () {
      final keiner = vorbelegung(stand());
      expect(werte(keiner), (820, Ergebnisstand.vorlaeufig, null, false));
      expect(keiner.hilfe, 'Schätzung aus dem Modul Steuer · Nachzahlung mit Minus');

      final einer = vorbelegung(stand(da: 1, summe: 500.1));
      expect(werte(einer), (820, Ergebnisstand.vorlaeufig, null, false));
      expect(einer.hilfe,
          '1 von 2 Bescheiden eingetragen, der Rest geschätzt · Nachzahlung mit Minus');

      final ohne = vorbelegung(stand(), erwartet: null);
      expect(werte(ohne), (null, Ergebnisstand.vorlaeufig, null, false));
      expect(ohne.hilfe, 'Keine Einkünfte im Modul Steuer · Nachzahlung mit Minus');
    });

    test('bei einem Rechenfehler bleibt das Feld leer', () {
      final v = vorbelegung(stand(), rechenfehler: true);
      expect(werte(v), (null, Ergebnisstand.vorlaeufig, null, false));
      expect(
        v.hilfe,
        'Die Schätzung im Modul Steuer lässt sich gerade nicht berechnen · Nachzahlung mit Minus',
      );
    });

    test('steht nicht fest, wer eine Erklärung abgibt, ist nichts endgültig', () {
      expect(werte(vorbelegung(stand(da: 1, von: 1, summe: 380.05, sicher: false))),
          (820, Ergebnisstand.vorlaeufig, null, false));
      expect(werte(vorbelegung(stand(ohne: 2, sicher: false))),
          (820, Ergebnisstand.vorlaeufig, null, false));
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

    test('eine Schätzung von außen zählt nur neben einem endgültigen Ergebnis', () {
      expect(ergebniswerte(Ergebnisstand.endgueltig, 380.05, schaetzung: 820),
          (ergebnis: 380.05, schaetzung: 820.0, vorlaeufig: false));
      expect(ergebniswerte(Ergebnisstand.vorlaeufig, 612, schaetzung: 820),
          (ergebnis: 612.0, schaetzung: 612.0, vorlaeufig: true));
      expect(ergebniswerte(Ergebnisstand.entfaellt, null, schaetzung: 820),
          (ergebnis: null, schaetzung: null, vorlaeufig: false));
    });

    NebenkostenVorbelegung vorbelegung({DateTime? von, DateTime? bis, bool positionen = true}) =>
        nebenkostenVorbelegung(jahr: 2026, alle: [
          abrechnung(
            1,
            Eckdaten(
              wohnform: Wohnform.miete,
              von: von,
              bis: bis,
              ergebnisLautAbrechnung: positionen ? 84.2 : null,
            ),
            positionen: [if (positionen) position(100)],
          ),
        ]);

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

      final v = nebenkostenVorbelegung(jahr: mappe.planjahr, alle: [
        abrechnung(
          1,
          Eckdaten(
            wohnform: Wohnform.miete,
            von: datumAus(eck['von']),
            bis: datumAus(eck['bis']),
            ergebnisLautAbrechnung: (weitere['nebenkosten'] as num).toDouble(),
          ),
          positionen: [
            if (mappe.zeilen('tblNebenkosten').any((z) => z['Schlüssel'] != null)) position(100),
          ],
        ),
      ]);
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

    group('mehrere Nebenkostenabrechnungen', () {
      Nebenkostenabrechnung miete(int id, double? laut, {int jahr = 2026}) => abrechnung(
            id,
            Eckdaten(
              von: DateTime.utc(jahr),
              bis: DateTime.utc(jahr, 12, 31),
              ergebnisLautAbrechnung: laut,
            ),
          );
      Nebenkostenabrechnung hausgeld(int id, double laut) => abrechnung(
            id,
            Eckdaten(
              wohnform: Wohnform.eigentumswohnung,
              von: DateTime.utc(2026),
              bis: DateTime.utc(2026, 12, 31),
              ergebnisLautAbrechnung: laut,
            ),
          );
      const spaeter = 'das Ergebnis für 2026 trägst du später im Jahresblatt ein.';

      for (final (name, alle, betrag, stand, hilfe) in [
        (
          'keine im Jahr',
          [miete(1, 1, jahr: 2023), miete(2, 2, jahr: 2024), miete(3, 3, jahr: 2025)],
          null,
          Ergebnisstand.vorlaeufig,
          'Keine der 3 Abrechnungen endet 2026 – $spaeter',
        ),
        (
          'alle mit Ergebnis',
          [miete(1, -100), miete(2, -100), miete(3, -20)],
          -220.0,
          Ergebnisstand.endgueltig,
          'Summe aus 3 Abrechnungen, die 2026 enden',
        ),
        (
          'nur eine davon im Jahr',
          [miete(1, 45, jahr: 2025), miete(2, -120)],
          -120.0,
          Ergebnisstand.endgueltig,
          'Abrechnung 01.01.2026–31.12.2026 aus „Nebenkosten“',
        ),
        (
          'eine ohne Ergebnis',
          [miete(1, -100), miete(2, -120), miete(3, null)],
          -220.0,
          Ergebnisstand.vorlaeufig,
          'Bei 1 von 3 Abrechnungen fehlt das Ergebnis – die Summe ist vorläufig.',
        ),
        (
          'beide ohne Ergebnis',
          [miete(1, null), miete(2, null)],
          null,
          Ergebnisstand.vorlaeufig,
          'Bei beiden Abrechnungen fehlt das Ergebnis – $spaeter',
        ),
        (
          'alle drei ohne Ergebnis',
          [miete(1, null), miete(2, null), miete(3, null)],
          null,
          Ergebnisstand.vorlaeufig,
          'Bei allen 3 Abrechnungen fehlt das Ergebnis – $spaeter',
        ),
        (
          'Hausgeld ohne Beschluss daneben',
          [miete(1, -120), hausgeld(2, -100)],
          -220.0,
          Ergebnisstand.vorlaeufig,
          'Zu 1 Hausgeldabrechnung ist noch kein Beschluss eingetragen – die Summe ist '
              'vorläufig.',
        ),
        (
          'zweimal Hausgeld ohne Beschluss',
          [hausgeld(1, -120), hausgeld(2, -100)],
          -220.0,
          Ergebnisstand.vorlaeufig,
          'Zu 2 Hausgeldabrechnungen ist noch kein Beschluss eingetragen – die Summe ist '
              'vorläufig.',
        ),
        (
          'nur eine, Hausgeld ohne Beschluss',
          [hausgeld(1, -100)],
          -100.0,
          Ergebnisstand.vorlaeufig,
          'Zur Hausgeldabrechnung ist noch kein Beschluss eingetragen – das Ergebnis ist '
              'vorläufig.',
        ),
        (
          'eine nicht lesbar',
          [miete(1, -100), unlesbar(2)],
          -100.0,
          Ergebnisstand.vorlaeufig,
          '1 Abrechnung ist nicht lesbar – die Summe ist vorläufig.',
        ),
        (
          'zwei nicht lesbar',
          [miete(1, -100), unlesbar(2), unlesbar(3)],
          -100.0,
          Ergebnisstand.vorlaeufig,
          '2 Abrechnungen sind nicht lesbar – die Summe ist vorläufig.',
        ),
        (
          'mehrere Gründe stehen hintereinander',
          [miete(1, null), hausgeld(2, -100), unlesbar(3)],
          -100.0,
          Ergebnisstand.vorlaeufig,
          'Bei 1 von 3 Abrechnungen fehlt das Ergebnis – die Summe ist vorläufig. '
              'Zu 1 Hausgeldabrechnung ist noch kein Beschluss eingetragen – die Summe ist '
              'vorläufig. 1 Abrechnung ist nicht lesbar – die Summe ist vorläufig.',
        ),
      ]) {
        test(name, () {
          expect(
            nebenkostenVorbelegung(jahr: 2026, alle: alle),
            (betrag: betrag, stand: stand, hilfe: hilfe),
          );
        });
      }

      test('Kosten oder Schlüssel einer einzigen fehlen', () {
        String hilfe(Kostenposition p) => nebenkostenVorbelegung(jahr: 2026, alle: [
              abrechnung(
                1,
                Eckdaten(von: DateTime.utc(2026), bis: DateTime.utc(2026, 12, 31)),
                positionen: [p],
              ),
            ]).hilfe;
        expect(hilfe(position(0)), 'Die Kosten der Abrechnung fehlen noch – $spaeter');
        expect(
          hilfe(position(100, schluessel: Umlageschluessel.miteigentumsanteile)),
          'Bei der Abrechnung ist ein Schlüssel unvollständig – $spaeter',
        );
      });

      test('Vorschlag im Jahresblatt', () {
        String? vorschlag(List<Nebenkostenstand> alle) =>
            ergebnisvorschlag(nebenkostensumme(alle, 2026));
        expect(vorschlag([]), isNull);
        expect(vorschlag([miete(1, null)]), isNull);
        expect(vorschlag([miete(1, 45, jahr: 2025)]), isNull);
        expect(
          vorschlag([miete(1, -242.25)]),
          'Abrechnung 01.01.2026–31.12.2026: ${euroMitVorzeichen(-242.25)}',
        );
        expect(
          vorschlag([miete(1, -100), miete(2, -100), miete(3, -20)]),
          'Summe aus 3 Abrechnungen, die 2026 enden: ${euroMitVorzeichen(-220)}',
        );
      });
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
