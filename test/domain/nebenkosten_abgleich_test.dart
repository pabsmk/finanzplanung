// Abgleich der Nebenkostenabrechnung mit dem Blatt „Nebenkosten“ der
// Original-Finanzmappe.
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('nebenkosten') as Map<String, dynamic>;
  final eck = soll['eckdaten'] as Map<String, dynamic>;
  final sollErgebnis = soll['ergebnis'] as Map<String, dynamic>;
  double zahl(Object? wert) => (wert as num).toDouble();
  final parameter = Parametersatz.ausSeed(2026, steuerparameter2026);
  // Die Tabelle endet mit einer Summenzeile ohne Schlüssel.
  final zeilen = mappe.zeilen('tblNebenkosten').where((z) => z['Schlüssel'] != null).toList();

  Eckdaten eckdaten({Wohnform wohnform = Wohnform.miete, DateTime? erhaltenAm}) => Eckdaten(
        wohnform: wohnform,
        von: datumAus(eck['von']),
        bis: datumAus(eck['bis']),
        erhaltenAm: erhaltenAm ?? datumAus(eck['erhaltenAm']),
        wohnflaeche: zahl(eck['wohnflaeche']),
        wohnflaecheHaus: zahl(eck['wohnflaecheHaus']),
        personen: (eck['personen'] as num).toInt(),
        personenHaus: (eck['personenHaus'] as num).toInt(),
        einheiten: (eck['einheiten'] as num).toInt(),
        vorauszahlungMonat: zahl(eck['vorauszahlungMonat']),
        vergleichswert: zahl(sollErgebnis['vergleichswert']),
      );
  final positionen = [
    for (final z in zeilen)
      Kostenposition(
        kostenart: z['Kostenart'] as String,
        umlagefaehig: z['Umlagefähig'] == 'Ja',
        schluessel: Umlageschluessel.von(z['Schlüssel'] as String),
        kostenHaus: zahl(z['Kosten Haus']),
        vorjahrAnteil: zahl(z['Vorjahr Anteil']),
        art35a: Paragraf35a.von(z['§35a'] as String),
        anteil35a: zahl(z['§35a Anteil']),
      ),
  ];
  Nebenkostenergebnis rechne(Eckdaten e) => berechneNebenkosten(
        eckdaten: e,
        positionen: positionen,
        quoteHaushaltsnah: parameter.wert('P_HHQuote'),
        quoteHandwerker: parameter.wert('P_HWQuote'),
      );
  final ergebnis = rechne(eckdaten());

  group('Eckdaten und Fristen', () {
    test('Monate, Vorauszahlungen und Fristen', () {
      expect(ergebnis.monate, eck['monate']);
      expect(ergebnis.vorauszahlungen, zahl(eck['vorauszahlungen']));
      expect(ergebnis.zugangBis, datumAus(eck['zugangBis']));
      expect(eck['frist'], '✔ fristgerecht');
      expect(ergebnis.frist, Fristpruefung.fristgerecht);
      expect(ergebnis.einwendungenBis, datumAus(eck['einwendungenBis']));
    });

    test('die Einwendungsfrist steht so auch in „Termine & Fristen“', () {
      final termine = (mappe.bereich('termine')['zeilen'] as List).cast<Map<String, dynamic>>();
      final termin =
          termine.firstWhere((t) => t['termin'] == 'Einwendungsfrist Nebenkostenabrechnung');
      expect(ergebnis.einwendungenBis, datumAus(termin['datum']));
    });
  });

  group('Kostenpositionen (tblNebenkosten)', () {
    String hinweis(Positionsergebnis p) => switch (p.hinweis) {
          Pruefhinweis.ok => '✔',
          Pruefhinweis.nichtUmlagefaehig => '⚠ nicht umlagefähig – Abzug verlangen',
          Pruefhinweis.starkGestiegen =>
            '● +${(p.veraenderung! * 100).round()} % ggü. Vorjahr – Belege prüfen',
        };

    for (final (i, z) in zeilen.indexed) {
      test('${z['Kostenart']}', () {
        final p = ergebnis.positionen[i];
        expect(p.meinAnteil, closeTo(zahl(z['Mein Anteil']), 1e-9));
        expect(p.veraenderung, closeTo(zahl(z['Veränderung']), 1e-12));
        expect(p.betrag35a, zahl(z['§35a Betrag']));
        expect(hinweis(p), z['Prüfhinweis']);
      });
    }

    test('Summenzeile', () {
      final summe = mappe.zeilen('tblNebenkosten').last;
      expect(ergebnis.kostenHaus, zahl(summe['Kosten Haus']));
      expect(ergebnis.kostenGesamt, closeTo(zahl(summe['Mein Anteil']), 1e-9));
      expect(ergebnis.vorjahrGesamt, zahl(summe['Vorjahr Anteil']));
    });

    test('Testfall 5: Grundsteuer 3.200 € bei 85 m² von 640 m² ergibt 425 €', () {
      expect(ergebnis.positionen.first.meinAnteil, 425);
    });
  });

  group('Ergebnis', () {
    test('Kosten, Vorauszahlungen und Nachzahlung (Testfall 15)', () {
      expect(ergebnis.kostenGesamt, closeTo(zahl(sollErgebnis['kostenGesamt']), 1e-9));
      expect(ergebnis.nichtUmlagefaehig, zahl(sollErgebnis['nichtUmlagefaehig']));
      expect(ergebnis.abrechenbar, closeTo(zahl(sollErgebnis['abrechenbar']), 1e-9));
      expect(ergebnis.ergebnis, closeTo(zahl(sollErgebnis['ergebnis']), 1e-9));
      expect(ergebnis.ergebnis, closeTo(-242.25, 1e-9));
      expect(ergebnis.ergebnis, closeTo(zahl(mappe.name('NK_Ergebnis')), 1e-9));
      expect(ergebnis.ergebnisLautVermieter, closeTo(zahl(sollErgebnis['lautVermieter']), 1e-9));
    });

    test('Kosten pro m², Bewertung und empfohlene Vorauszahlung', () {
      expect(ergebnis.kostenProQmMonat, closeTo(zahl(sollErgebnis['proQmMonat']), 1e-12));
      expect(sollErgebnis['bewertung'], startsWith('●'));
      expect(ergebnis.ueberVergleichswert, isTrue);
      expect(ergebnis.empfohleneVorauszahlung, zahl(sollErgebnis['empfohleneVorauszahlung']));
      expect(ergebnis.anpassung, zahl(sollErgebnis['anpassung']));
    });

    test('§ 35a: haushaltsnah, Handwerker und Steuerermäßigung', () {
      expect(ergebnis.summe35a(Paragraf35a.haushaltsnah), zahl(sollErgebnis['haushaltsnah']));
      expect(ergebnis.summe35a(Paragraf35a.handwerker), zahl(sollErgebnis['handwerker']));
      expect(ergebnis.steuerermaessigung, zahl(sollErgebnis['steuerermaessigung']));
    });
  });

  group('Sonderfälle', () {
    test('eine Abrechnung nach Ablauf der zwölf Monate ist verspätet', () {
      final spaet = rechne(eckdaten(erhaltenAm: DateTime.utc(2027, 1, 1)));
      expect(spaet.frist, Fristpruefung.verspaetet);
      expect(rechne(eckdaten(erhaltenAm: DateTime.utc(2026, 12, 31))).frist,
          Fristpruefung.fristgerecht);
    });

    test('ohne Zugangsdatum ist die Frist offen und es gibt keine Einwendungsfrist', () {
      final offen = berechneNebenkosten(
        eckdaten: Eckdaten(von: DateTime.utc(2025, 1, 1), bis: DateTime.utc(2025, 12, 31)),
        positionen: const [],
        quoteHaushaltsnah: 0.2,
        quoteHandwerker: 0.2,
      );
      expect(offen.frist, Fristpruefung.offen);
      expect(offen.einwendungenBis, isNull);
      expect(offen.kostenProQmMonat, 0);
      expect(offen.ergebnis, 0);
    });

    test('im Eigenheim zählt jede Position voll, ohne Fristen und Abzüge', () {
      final eigen = rechne(eckdaten(wohnform: Wohnform.eigenheim));
      expect(eigen.frist, Fristpruefung.entfaellt);
      expect(eigen.zugangBis, isNull);
      expect(eigen.einwendungenBis, isNull);
      expect(eigen.kostenGesamt, eigen.kostenHaus);
      expect(eigen.nichtUmlagefaehig, 0);
      expect(eigen.ergebnisLautVermieter, isNull);
      expect(eigen.positionen.every((p) => p.hinweis != Pruefhinweis.nichtUmlagefaehig), isTrue);
    });

    test('ohne Zeitraum gibt es keine Monate und keine Empfehlung', () {
      final leer = berechneNebenkosten(
        eckdaten: const Eckdaten(wohnflaeche: 85, wohnflaecheHaus: 640),
        positionen: const [
          Kostenposition(
            kostenart: 'Grundsteuer',
            umlagefaehig: true,
            schluessel: Umlageschluessel.wohnflaeche,
            kostenHaus: 3200,
          ),
        ],
        quoteHaushaltsnah: 0.2,
        quoteHandwerker: 0.2,
      );
      expect(leer.monate, 0);
      expect(leer.kostenGesamt, 425);
      expect(leer.empfohleneVorauszahlung, 0);
      expect(leer.positionen.single.veraenderung, isNull);
    });

    group('Winziges und Unendliches als Teiler', () {
      Nebenkostenergebnis mit({
        double wohnflaeche = 85,
        double haus = 640,
        double kosten = 3200,
        double? vorjahr = 400,
      }) =>
          berechneNebenkosten(
            eckdaten: Eckdaten(
              von: DateTime.utc(2025, 1, 1),
              bis: DateTime.utc(2025, 12, 31),
              wohnflaeche: wohnflaeche,
              wohnflaecheHaus: haus,
            ),
            positionen: [
              Kostenposition(
                kostenart: 'Grundsteuer',
                umlagefaehig: true,
                schluessel: Umlageschluessel.wohnflaeche,
                kostenHaus: kosten,
                vorjahrAnteil: vorjahr,
              ),
            ],
            quoteHaushaltsnah: 0.2,
            quoteHandwerker: 0.2,
          );

      test('ein Vorjahresanteil unter einem halben Cent zählt wie keiner', () {
        for (final winzig in [1e-307, 1e-15, 0.004]) {
          final e = mit(vorjahr: winzig);
          expect(e.positionen.single.veraenderung, isNull, reason: '$winzig');
          expect(e.positionen.single.hinweis, Pruefhinweis.ok, reason: '$winzig');
          expect(e.veraenderungGesamt, isNull, reason: '$winzig');
        }
        final cent = mit(vorjahr: 0.01);
        expect(cent.positionen.single.veraenderung, closeTo(42499, 1e-6));
        expect(cent.positionen.single.hinweis, Pruefhinweis.starkGestiegen);
        expect(cent.veraenderungGesamt, closeTo(42499, 1e-6));
      });

      test('eine Wohnfläche unter einem halben Hundertstel zählt wie keine', () {
        for (final winzig in [1e-305, 0.004]) {
          expect(mit(haus: winzig).kostenGesamt, 0, reason: '$winzig');
          expect(mit(wohnflaeche: winzig).kostenProQmMonat, 0, reason: '$winzig');
        }
        expect(mit(haus: 0.01).kostenGesamt, closeTo(27200000, 1e-6));
        expect(mit(wohnflaeche: 0.01).kostenProQmMonat, closeTo(3200 / 640 / 12, 1e-12));
      });

      test('unendliche Kosten haben keine Veränderung', () {
        final e = mit(kosten: double.infinity);
        expect(e.positionen.single.veraenderung, isNull);
        expect(e.positionen.single.hinweis, Pruefhinweis.ok);
        expect(e.veraenderungGesamt, isNull);
      });
    });

    test('die empfohlene Vorauszahlung rundet auf volle 5 € auf', () {
      double empfehlung(double kosten) => berechneNebenkosten(
            eckdaten: Eckdaten(von: DateTime.utc(2025, 1, 1), bis: DateTime.utc(2025, 12, 31)),
            positionen: [
              Kostenposition(
                kostenart: 'Heizung',
                umlagefaehig: true,
                schluessel: Umlageschluessel.direkt,
                kostenHaus: kosten,
              ),
            ],
            quoteHaushaltsnah: 0.2,
            quoteHandwerker: 0.2,
          ).empfohleneVorauszahlung;
      expect(empfehlung(1200), 100);
      expect(empfehlung(1201), 105);
    });
  });
}
