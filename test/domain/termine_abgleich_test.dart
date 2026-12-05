// Abgleich der Terminliste mit dem Blatt „Termine & Fristen“ der
// Original-Finanzmappe.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/kredite/kreditrechner.dart';
import 'package:finanzplanung/domain/termine/termine.dart';
import 'package:finanzplanung/domain/vertraege/vertragsfristen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final stichtag = mappe.stichtag;
  final soll = mappe.bereich('termine') as Map<String, dynamic>;
  final horizont = (soll['horizontMonate'] as num).toInt();

  /// Alle Quellen der Excel-Formel. Verträge und Kredite rechnet die App
  /// selbst; Zähler, Sparziele, Steuer und Nebenkosten kommen aus der Mappe,
  /// bis ihre Module gebaut sind.
  final eintraege = <Termineintrag>[
    for (final z in mappe.zeilen('tblVertraege'))
      Termineintrag.kuendigungsfrist(
        vertrag: z['Vertrag'] as String,
        aktiv: z['Status'] == 'Aktiv',
        kuendigenBis: berechneVertragsfristen(
          beginn: datumAus(z['Beginn']),
          mindestlaufzeitMonate: (z['MLZ Monate'] as num).toInt(),
          verlaengerungMonate: (z['Verlängerung Monate'] as num).toInt(),
          kuendigungsfristMonate: (z['Kündigungsfrist Monate'] as num).toInt(),
          aktiv: z['Status'] == 'Aktiv',
          stichtag: stichtag,
          warnfristTage: (mappe.name('Warnfrist') as num).toInt(),
        ).kuendigenBis,
      ),
    for (final z in mappe.zeilen('tblZaehler'))
      Termineintrag(
        quelle: Terminquelle.zaehler,
        datum: plusTage(
          datumAus(z['Letzte Ablesung'])!,
          (mappe.name('Ableseintervall') as num).toInt(),
        ),
        bezeichnung: 'Zählerablesung: ${z['Zähler']}',
      ),
    // Die Tabelle endet mit einer Summenzeile ohne Datum der ersten Rate.
    for (final z in mappe.zeilen('tblKredite').where((z) => z['Erste Rate'] != null))
      () {
        final stand = berechneKredit(
          Kredit(
            name: z['Kredit'] as String,
            kreditsumme: (z['Kreditsumme'] as num).toDouble(),
            zinssatz: (z['Zinssatz'] as num).toDouble(),
            laufzeitMonate: (z['Laufzeit Monate'] as num).toInt(),
            ersteRate: datumAus(z['Erste Rate'])!,
            erfasstAb: datumAus(z['Erfasst ab']),
          ),
          stichtag: stichtag,
          planjahr: mappe.planjahr,
          zahlungen: [
            for (final p in mappe.zeilen('tblZahlungen'))
              if (p['Zuordnung'] == z['Kredit'] && p['Zahlungsart'] != 'Vertragszahlung')
                Kreditzahlung(
                  datum: datumAus(p['Datum'])!,
                  betrag: (p['Betrag'] as num).toDouble(),
                  sondertilgung: p['Zahlungsart'] == 'Sondertilgung',
                  gezahltVon: Zahler.gemeinsam,
                ),
          ],
        );
        return Termineintrag.letzteRate(
          kredit: z['Kredit'] as String,
          laeuft: stand.status == KreditStatus.laeuft,
          voraussichtlichesEnde: stand.voraussichtlichesEnde,
        );
      }(),
    for (final z in mappe.zeilen('tblSparziele'))
      Termineintrag(
        quelle: Terminquelle.sparziele,
        datum: datumAus(z['Zieldatum']),
        bezeichnung: 'Sparziel: ${z['Sparziel']}',
      ),
    for (final z in mappe.zeilen('tblAbrechnungen'))
      Termineintrag.abrechnung(
        name: z['Abrechnung'] as String,
        beruecksichtigen: z['Berücksichtigen'] == 'Ja',
        faelligAm: datumAus(z['Fällig am']),
      ),
    for (final (i, z) in mappe.zeilen('tblTermine').indexed)
      Termineintrag.eigener(
        id: i + 1,
        datum: datumAus(z['Datum'])!,
        termin: z['Termin'] as String,
        bereich: z['Bereich'] as String,
      ),
    Termineintrag(
      quelle: Terminquelle.steuer,
      datum: datumAus(soll['steuererklaerung']['datum']),
      bezeichnung: soll['steuererklaerung']['termin'] as String,
    ),
    Termineintrag(
      quelle: Terminquelle.nebenkosten,
      datum: datumAus(soll['einwendungsfristNebenkosten']),
      bezeichnung: 'Einwendungsfrist Nebenkostenabrechnung',
    ),
  ];

  /// Statustext, wie ihn die Mappe in Spalte F bildet.
  String statusText(Termin t) => switch (t.dringlichkeit) {
        Dringlichkeit.ueberfaellig => '⚠ überfällig',
        Dringlichkeit.dringend => '⚠ in ${t.tage} Tagen',
        Dringlichkeit.bald => '● in ${t.tage} Tagen',
        Dringlichkeit.geplant => '○ geplant',
      };

  group('Terminliste der Finanzmappe', () {
    final liste = berechneTermine(
      stichtag: stichtag,
      horizontMonate: horizont,
      eintraege: eintraege,
    );
    final zeilen = (soll['zeilen'] as List).cast<Map<String, dynamic>>();

    test('jede Zeile stimmt mit Excel überein – Reihenfolge, Tage und Status', () {
      expect(liste.termine, hasLength(zeilen.length));
      for (final (i, s) in zeilen.indexed) {
        final t = liste.termine[i];
        final grund = 'Zeile ${i + 1}: ${s['termin']}';
        expect(t.datum, datumAus(s['datum']), reason: grund);
        expect(t.eintrag.bezeichnung, s['termin'], reason: grund);
        expect(t.eintrag.bereich, s['bereich'], reason: grund);
        expect(t.tage, s['tage'], reason: grund);
        expect(statusText(t), s['status'], reason: grund);
      }
    });

    test('Übersicht: dringend und bald', () {
      expect(liste.dringend, soll['dringend']);
      expect(liste.dringend, mappe.name('FR_Dringend'));
      expect(liste.bald, soll['bald']);
      expect(liste.dringend + liste.bald + liste.geplant, zeilen.length);
    });

    test('der nächste Termin ist der erste, der nicht verstrichen ist', () {
      final erster = zeilen.firstWhere((s) => (s['tage'] as num) >= 0);
      expect(liste.naechster?.eintrag.bezeichnung, erster['termin']);
    });

    test('die Reihenfolge der Eingaben ändert das Ergebnis zwischen den Quellen nicht', () {
      final umgekehrt = berechneTermine(
        stichtag: stichtag,
        horizontMonate: horizont,
        eintraege: [
          for (final quelle in Terminquelle.values.reversed)
            ...eintraege.where((e) => e.quelle == quelle),
        ],
      );
      expect(
        [for (final t in umgekehrt.termine) t.eintrag.bezeichnung],
        [for (final t in liste.termine) t.eintrag.bezeichnung],
      );
    });
  });

  group('Grenzen', () {
    final tag = DateTime.utc(2026, 12, 3);
    Termineintrag eigener(DateTime datum) =>
        Termineintrag.eigener(id: 1, datum: datum, termin: 'Test', bereich: 'Sonstiges');
    Terminliste liste(DateTime datum, {int horizont = 24}) =>
        berechneTermine(stichtag: tag, horizontMonate: horizont, eintraege: [eigener(datum)]);

    test('Dringlichkeit nach Tagen', () {
      expect(dringlichkeitFuer(-1), Dringlichkeit.ueberfaellig);
      expect(dringlichkeitFuer(0), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(30), Dringlichkeit.dringend);
      expect(dringlichkeitFuer(31), Dringlichkeit.bald);
      expect(dringlichkeitFuer(90), Dringlichkeit.bald);
      expect(dringlichkeitFuer(91), Dringlichkeit.geplant);
    });

    test('30 Tage zurück bleibt ein Termin sichtbar, danach nicht mehr', () {
      expect(liste(DateTime.utc(2026, 11, 3)).termine.single.tage, -30);
      expect(liste(DateTime.utc(2026, 11, 2)).termine, isEmpty);
    });

    test('die Vorschau endet am Tag nach Ablauf der Monate', () {
      expect(liste(DateTime.utc(2028, 12, 3)).termine, hasLength(1));
      expect(liste(DateTime.utc(2028, 12, 4)).termine, isEmpty);
      expect(liste(DateTime.utc(2027, 6, 3), horizont: 6).termine, hasLength(1));
      expect(liste(DateTime.utc(2027, 6, 4), horizont: 6).termine, isEmpty);
    });

    test('gekündigte Verträge, beendete Kredite und abgewählte Abrechnungen entfallen', () {
      final datum = DateTime.utc(2027, 1, 15);
      final ergebnis = berechneTermine(
        stichtag: tag,
        horizontMonate: 24,
        eintraege: [
          Termineintrag.kuendigungsfrist(vertrag: 'Alt', aktiv: false, kuendigenBis: datum),
          Termineintrag.kuendigungsfrist(vertrag: 'Neu', aktiv: true, kuendigenBis: datum),
          Termineintrag.letzteRate(kredit: 'Getilgt', laeuft: false, voraussichtlichesEnde: datum),
          Termineintrag.abrechnung(name: 'Aus', beruecksichtigen: false, faelligAm: datum),
          const Termineintrag.abrechnung(name: 'Ohne Datum', beruecksichtigen: true, faelligAm: null),
        ],
      );
      expect(ergebnis.termine.single.eintrag.bezeichnung, 'Kündigungsfrist: Neu');
      expect(ergebnis.termine.single.eintrag.bereich, 'Verträge');
    });

    test('die Zinsbindung der Baufinanzierung zählt nur, wenn sie aktiv ist', () {
      final ende = DateTime.utc(2027, 4, 30);
      final vergleichAb = DateTime.utc(2026, 12, 20);
      List<String> termine({required bool aktiv}) => [
            for (final t in berechneTermine(
              stichtag: tag,
              horizontMonate: 24,
              eintraege: [
                Termineintrag.endeZinsbindung(aktiv: aktiv, ende: ende),
                Termineintrag.forwardDarlehen(aktiv: aktiv, vergleichAb: vergleichAb),
              ],
            ).termine)
              '${t.eintrag.bezeichnung} · ${t.eintrag.bereich} · ${t.tage}',
          ];

      expect(termine(aktiv: false), isEmpty);
      expect(termine(aktiv: true), [
        'Forward-Darlehen vergleichen · Baufinanzierung · 17',
        'Ende Zinsbindung Baufinanzierung · Baufinanzierung · 148',
      ]);
    });

    test('ohne Termine gibt es keinen nächsten', () {
      final leer = berechneTermine(stichtag: tag, horizontMonate: 24, eintraege: const []);
      expect(leer.naechster, isNull);
      expect(leer.dringend, 0);
    });
  });
}
