// Fristen einer Abrechnung, Bewertung des Zugangs, Prüfstand, erwartete
// Zeiträume und Fälligkeit.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostenfristen.dart';
import 'package:finanzplanung/domain/nebenkosten/nebenkostensummen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'nebenkosten_beispiel.dart';

void main() {
  group('Fristtage', () {
    void pruefe(Frist frist, String tag, String? werktag, int toleranz) {
      expect(tagLang(frist.tag), tag);
      expect(frist.werktag == null ? null : tagLang(frist.werktag!), werktag);
      expect(frist.toleranzTage, toleranz);
    }

    test('Zugang zwölf Monate nach dem Ende des Zeitraums', () {
      for (final (bis, tag, werktag, toleranz) in [
        (datum(2025, 12, 31), 'Donnerstag, 31.12.2026', null, 0),
        (datum(2026, 12, 31), 'Freitag, 31.12.2027', null, 0),
        (datum(2026, 6, 30), 'Mittwoch, 30.06.2027', null, 0),
        (datum(2026, 2, 28), 'Sonntag, 28.02.2027', 'Montag, 01.03.2027', 1),
        (datum(2027, 2, 28), 'Dienstag, 29.02.2028', null, 0),
        (datum(2028, 2, 29), 'Mittwoch, 28.02.2029', null, 0),
        (datum(2027, 12, 31), 'Sonntag, 31.12.2028', 'Dienstag, 02.01.2029', 2),
        (datum(2027, 2, 15), 'Dienstag, 15.02.2028', null, 0),
      ]) {
        pruefe(zugangsfrist(bis), tag, werktag, toleranz);
      }
    });

    test('Einwendungen zwölf Monate nach dem Zugang', () {
      for (final (zugang, tag, werktag, toleranz) in [
        (datum(2026, 10, 15), 'Freitag, 15.10.2027', null, 0),
        (datum(2027, 6, 15), 'Donnerstag, 15.06.2028', null, 0),
        (datum(2027, 3, 20), 'Montag, 20.03.2028', null, 0),
        (datum(2027, 2, 28), 'Montag, 28.02.2028', null, 0),
        (datum(2028, 2, 29), 'Mittwoch, 28.02.2029', null, 0),
        (datum(2026, 11, 14), 'Sonntag, 14.11.2027', 'Montag, 15.11.2027', 1),
        (datum(2026, 12, 25), 'Samstag, 25.12.2027', 'Montag, 27.12.2027', 2),
      ]) {
        pruefe(einwendungsfrist(zugang), tag, werktag, toleranz);
      }
    });

    test('Klage und Begründung je für sich auf den nächsten Werktag', () {
      for (final (beschluss, klage, begruendung) in [
        (datum(2027, 5, 20), 'Montag, 21.06.2027', 'Dienstag, 20.07.2027'),
        (datum(2026, 11, 12), 'Montag, 14.12.2026', 'Dienstag, 12.01.2027'),
        (datum(2027, 4, 15), 'Dienstag, 18.05.2027', 'Dienstag, 15.06.2027'),
        (datum(2027, 1, 31), 'Montag, 01.03.2027', 'Mittwoch, 31.03.2027'),
        (datum(2027, 11, 25), 'Montag, 27.12.2027', 'Dienstag, 25.01.2028'),
      ]) {
        final fristen = klagefristen(beschluss);
        expect(tagLang(fristen.klage), klage);
        expect(tagLang(fristen.begruendung), begruendung);
      }
    });

    test('abgelaufen erst nach dem nächsten Werktag', () {
      final frist = einwendungsfrist(datum(2026, 12, 25));
      expect(frist.abgelaufen(datum(2027, 12, 25)), isFalse);
      expect(frist.abgelaufen(datum(2027, 12, 27)), isFalse);
      expect(frist.abgelaufen(DateTime(2027, 12, 27, 23, 59)), isFalse);
      expect(frist.abgelaufen(datum(2027, 12, 28)), isTrue);
      expect(tagVorbei(datum(2027, 12, 25), datum(2027, 12, 25)), isFalse);
    });

    test('Zeitraum über zwölf Monate', () {
      for (final (von, bis, zuLang) in [
        (datum(2026, 1, 1), datum(2026, 12, 31), false),
        (datum(2025, 7, 1), datum(2026, 6, 30), false),
        (datum(2027, 3, 1), datum(2028, 2, 29), false),
        (datum(2026, 1, 1), datum(2027, 1, 31), true),
        (datum(2024, 1, 1), datum(2025, 1, 31), true),
      ]) {
        expect(zeitraumZuLang(Eckdaten(von: von, bis: bis)), zuLang);
        expect(
          zeitraumZuLang(Eckdaten(wohnform: Wohnform.eigentumswohnung, von: von, bis: bis)),
          isFalse,
        );
      }
      expect(zeitraumZuLang(const Eckdaten()), isFalse);
    });
  });

  group('Bewertung des Zugangs', () {
    Zugangspruefung? pruefung(
      DateTime? zugang, {
      DateTime? bis,
      double? laut,
      double? vereinbart = 1200,
      double? angerechnet,
      double? urspruenglich,
      bool mitUrspruenglicher = false,
      List<Kostenposition> positionen = const [],
      Wohnform wohnform = Wohnform.miete,
    }) =>
        zugangspruefung(
          rechne(
            Eckdaten(
              wohnform: wohnform,
              von: datum(2027, 1, 1),
              bis: bis ?? datum(2027, 12, 31),
              erhaltenAm: zugang,
              vorauszahlungSumme: vereinbart,
              vorauszahlungAngerechnet: angerechnet,
              ergebnisLautAbrechnung: laut,
            ),
            positionen,
          ),
          urspruengliche: mitUrspruenglicher
              ? rechne(Eckdaten(ergebnisLautAbrechnung: urspruenglich), [position(281.81)])
              : null,
        );

    test('innerhalb, ungewiss und nach Ablauf', () {
      for (final (zugang, lage) in [
        (datum(2028, 6, 1), Zugangslage.innerhalb),
        (datum(2028, 12, 31), Zugangslage.innerhalb),
        (datum(2029, 1, 1), Zugangslage.ungewiss),
        (datum(2029, 1, 2), Zugangslage.ungewiss),
        (datum(2029, 1, 3), Zugangslage.nachAblauf),
      ]) {
        final ohneBetrag = pruefung(zugang)!;
        expect(ohneBetrag.lage, lage);
        expect(ohneBetrag.anzeige, lage == Zugangslage.innerhalb ? lage : null);
        expect(ohneBetrag.mitBand, isFalse);
        final mitBetrag = pruefung(zugang, laut: -400, angerechnet: 1100)!;
        expect(mitBetrag.anzeige, lage);
        expect(mitBetrag.mitBand, lage == Zugangslage.nachAblauf);
      }
    });

    test('ohne Zugang, ohne Ende und bei Eigentum keine', () {
      expect(pruefung(null), isNull);
      expect(pruefung(datum(2029, 1, 3), wohnform: Wohnform.eigenheim), isNull);
      expect(pruefung(datum(2029, 1, 3), wohnform: Wohnform.eigentumswohnung), isNull);
      expect(zugangspruefung(rechne(Eckdaten(erhaltenAm: datum(2029, 1, 3)), const [])), isNull);
    });

    test('Mehrbetrag über den vereinbarten Vorauszahlungen', () {
      final spaet = datum(2029, 1, 3);
      expect(pruefung(spaet, laut: -400, angerechnet: 1100)!.betrag, 300);
      expect(pruefung(spaet, laut: -400)!.betrag, 400);
      // Nur ein Rückstand: Die Kosten liegen nicht über dem Vereinbarten.
      expect(pruefung(spaet, laut: -100, angerechnet: 1100)!.betrag, isNull);
      final guthaben = pruefung(spaet, laut: 50)!;
      expect(guthaben.betrag, isNull);
      expect(guthaben.anzeige, isNull);
      expect(pruefung(spaet, laut: 0)!.betrag, isNull);
      // Beispielhaushalt ohne Betrag laut Abrechnung, samt Herausgerechnetem.
      final beispiel = zugangspruefung(
        rechne(
          Eckdaten(
            von: datum(2025, 1, 1),
            bis: datum(2025, 12, 31),
            erhaltenAm: datum(2027, 1, 4),
            wohnflaeche: 78.5,
            wohnflaecheHaus: 640,
            personen: 2,
            personenHaus: 19,
            einheiten: 8,
            vorauszahlungMonat: 160,
          ),
          beispielpositionen,
        ),
      )!;
      expect(beispiel.betrag, 544.31);
    });

    test('bei einer Berichtigung zählt der Unterschied der Beträge laut Abrechnung', () {
      final spaet = datum(2029, 1, 3);
      for (final (vorher, jetzt, betrag) in [
        (500.0, 200.0, 300.0),
        (-300.0, -120.0, null),
        (-120.0, -300.0, 180.0),
      ]) {
        final p = pruefung(spaet, laut: jetzt, urspruenglich: vorher, mitUrspruenglicher: true)!;
        expect(p.betrag, betrag);
        expect(p.berichtigung, isTrue);
      }
      final nurNachgerechnet =
          pruefung(spaet, laut: -317.61, vereinbart: 1920, mitUrspruenglicher: true)!;
      expect(nurNachgerechnet.betrag, 317.61);
      expect(nurNachgerechnet.berichtigung, isFalse);
    });
  });

  group('Prüfstand', () {
    test('erledigt, Einwendung erhoben, offen', () {
      final tag = datum(2027, 8, 1);
      expect(pruefstand(const Eckdaten()), Pruefstand.offen);
      expect(
        pruefstand(Eckdaten(einsichtVerlangtAm: tag, einsichtGenommenAm: tag)),
        Pruefstand.offen,
      );
      expect(pruefstand(Eckdaten(einwendungAm: tag)), Pruefstand.einwendungErhoben);
      expect(
        pruefstand(Eckdaten(wohnform: Wohnform.eigentumswohnung, einwendungAm: tag)),
        Pruefstand.offen,
      );
      expect(pruefstand(Eckdaten(einwendungAm: tag, erledigtAm: tag)), Pruefstand.erledigt);
    });

    test('Ablauf der Prüffrist', () {
      final miete = Eckdaten(erhaltenAm: datum(2026, 12, 25));
      expect(prueffristAbgelaufen(miete, datum(2027, 12, 27)), isFalse);
      expect(prueffristAbgelaufen(miete, datum(2027, 12, 28)), isTrue);
      final hausgeld =
          Eckdaten(wohnform: Wohnform.eigentumswohnung, beschlussAm: datum(2027, 5, 20));
      expect(prueffristAbgelaufen(hausgeld, datum(2027, 6, 21)), isFalse);
      expect(prueffristAbgelaufen(hausgeld, datum(2027, 6, 22)), isTrue);
      for (final w in Wohnform.values) {
        expect(prueffristAbgelaufen(Eckdaten(wohnform: w), datum(2099, 1, 1)), isFalse);
      }
    });

    test('Prüftermin mit Kennung und Anlass', () {
      final miete = Eckdaten(erhaltenAm: datum(2026, 10, 15));
      expect(prueftermin(id: 1, eckdaten: miete), (
        art: Nebenkostenterminart.einwendungsfrist,
        tag: datum(2027, 10, 15),
        kennung: '',
        anlass: datum(2027, 10, 15),
      ));
      expect(prueftermin(id: 2, eckdaten: miete)!.kennung, '2');
      final hausgeld =
          Eckdaten(wohnform: Wohnform.eigentumswohnung, beschlussAm: datum(2027, 5, 20));
      expect(prueftermin(id: 1, eckdaten: hausgeld), (
        art: Nebenkostenterminart.beschlussPruefen,
        tag: datum(2027, 6, 21),
        kennung: '1',
        anlass: datum(2027, 5, 20),
      ));
      for (final w in Wohnform.values) {
        expect(prueftermin(id: 1, eckdaten: Eckdaten(wohnform: w)), isNull);
      }
    });
  });

  group('erwartete Abrechnungen', () {
    Nebenkostenabrechnung bis(int id, DateTime von, DateTime bis, {String? art, int wohnung = 1}) =>
        abrechnung(id, Eckdaten(von: von, bis: bis, art: art), wohnung: wohnung);
    Nebenkostenabrechnung jahr(int id, int jahr, {String? art, int wohnung = 1}) =>
        bis(id, datum(jahr, 1, 1), datum(jahr, 12, 31), art: art, wohnung: wohnung);

    /// Art, Zeitraum, Frist und ob er angenommen ist, je Zeile.
    List<String> erwartet(
      List<Nebenkostenstand> alle,
      DateTime stichtag, {
      DateTime? einzug,
      DateTime? auszug,
      bool pauschale = false,
      Wohnform nutzung = Wohnform.miete,
    }) =>
        [
          for (final e in erwarteteAbrechnungen(
            alle: alle,
            wohnungen: [
              wohnung(
                1,
                'Wohnung',
                einzug: einzug,
                auszug: auszug,
                pauschale: pauschale,
                nutzung: nutzung,
              ),
            ],
            stichtag: stichtag,
          ))
            '${e.art.wert} ${datumText(e.von)}–${datumText(e.bis)} bis ${datumText(e.frist.tag)}'
                '${e.angenommen ? ' angenommen' : ''}',
        ];

    test('nach der letzten Abrechnung', () {
      final jahr2025 = [jahr(1, 2025)];
      expect(erwartet(jahr2025, datum(2026, 12, 26)), isEmpty);
      expect(erwartet(jahr2025, datum(2026, 12, 31)), isEmpty);
      expect(
        erwartet(jahr2025, datum(2027, 1, 1)),
        ['beides 01.01.2026–31.12.2026 bis 31.12.2027'],
      );
      expect(
        erwartet([bis(1, datum(2024, 7, 1), datum(2025, 6, 30))], datum(2026, 12, 26)),
        ['beides 01.07.2025–30.06.2026 bis 30.06.2027'],
      );
      expect(
        erwartet([jahr(1, 2024)], datum(2026, 12, 31)),
        ['beides 01.01.2025–31.12.2025 bis 31.12.2026'],
      );
      expect(
        erwartet([bis(1, datum(2026, 3, 1), datum(2027, 2, 28))], datum(2028, 3, 1)),
        ['beides 01.03.2027–29.02.2028 bis 28.02.2029'],
      );
      expect(
        erwartet([jahr(1, 2024)], datum(2028, 1, 5), auszug: datum(2026, 3, 31)),
        ['beides 01.01.2026–31.12.2026 bis 31.12.2027'],
      );
    });

    test('ohne jede Abrechnung ab dem Einzug angenommen', () {
      expect(
        erwartet(const [], datum(2027, 1, 1), einzug: datum(2026, 9, 15)),
        ['beides 15.09.2026–31.12.2026 bis 31.12.2027 angenommen'],
      );
      expect(erwartet(const [], datum(2026, 12, 26), einzug: datum(2015, 3, 1)), [
        'beides 01.01.2024–31.12.2024 bis 31.12.2025 angenommen',
        'beides 01.01.2025–31.12.2025 bis 31.12.2026 angenommen',
      ]);
      expect(erwartet(const [], datum(2027, 1, 1), einzug: datum(2015, 3, 1)), [
        'beides 01.01.2025–31.12.2025 bis 31.12.2026 angenommen',
        'beides 01.01.2026–31.12.2026 bis 31.12.2027 angenommen',
      ]);
      expect(
        erwartet(
          const [],
          datum(2026, 12, 26),
          einzug: datum(2015, 3, 1),
          auszug: datum(2020, 8, 31),
        ),
        isEmpty,
      );
      expect(erwartet(const [], datum(2027, 1, 1)), isEmpty);
      // Ohne Zeitraum gilt eine Abrechnung als vorhanden.
      expect(
        erwartet([abrechnung(1, const Eckdaten())], datum(2027, 1, 1), einzug: datum(2015, 3, 1)),
        isEmpty,
      );
    });

    test('Betriebs- und Heizkosten getrennt oder zusammen', () {
      final mitHeizkosten = [jahr(1, 2025), jahr(2, 2026, art: 'heizkosten')];
      expect(
        erwartet(mitHeizkosten, datum(2027, 1, 1)),
        ['betriebskosten 01.01.2026–31.12.2026 bis 31.12.2027'],
      );
      expect(erwartet(mitHeizkosten, datum(2028, 1, 1)), [
        'betriebskosten 01.01.2026–31.12.2026 bis 31.12.2027',
        'betriebskosten 01.01.2027–31.12.2027 bis 31.12.2028',
        'heizkosten 01.01.2027–31.12.2027 bis 31.12.2028',
      ]);
      expect(
        erwartet([
          jahr(1, 2024),
          jahr(2, 2025, art: 'betriebskosten'),
          jahr(3, 2025, art: 'heizkosten'),
        ], datum(2027, 1, 1)),
        [
          'betriebskosten 01.01.2026–31.12.2026 bis 31.12.2027',
          'heizkosten 01.01.2026–31.12.2026 bis 31.12.2027',
        ],
      );
      expect(
        erwartet([jahr(1, 2025, art: 'heizkosten')], datum(2027, 1, 1)),
        ['heizkosten 01.01.2026–31.12.2026 bis 31.12.2027'],
      );
      // Enden sie gleich, läuft nur „beides“ weiter.
      expect(
        erwartet([jahr(1, 2025), jahr(2, 2025, art: 'heizkosten')], datum(2027, 1, 1)),
        ['beides 01.01.2026–31.12.2026 bis 31.12.2027'],
      );
    });

    test('Pauschale und Eigentum erwarten nichts', () {
      final alle = [jahr(1, 2025)];
      expect(erwartet(alle, datum(2027, 1, 1), pauschale: true), isEmpty);
      expect(erwartet(alle, datum(2027, 1, 1), nutzung: Wohnform.eigentumswohnung), isEmpty);
      expect(erwartet(alle, datum(2027, 1, 1), nutzung: Wohnform.eigenheim), isEmpty);
    });

    test('eine unlesbare Abrechnung sperrt ihre Wohnung, ohne Wohnung alle', () {
      List<int> wohnungen(List<Nebenkostenstand> alle) => [
            for (final e in erwarteteAbrechnungen(
              alle: alle,
              wohnungen: [wohnung(1, 'Wohnung'), wohnung(2, 'Ferienhaus')],
              stichtag: datum(2027, 1, 1),
            ))
              e.wohnungId,
          ];
      final lesbar = [jahr(1, 2025), jahr(2, 2025, wohnung: 2)];
      expect(wohnungen(lesbar), [1, 2]);
      expect(wohnungen([...lesbar, unlesbar(3)]), [2]);
      expect(wohnungen([...lesbar, unlesbar(3, wohnung: null)]), isEmpty);
      // Durch eine lesbare Berichtigung ersetzt, sperrt sie nicht.
      expect(
        wohnungen([
          ...lesbar,
          unlesbar(3),
          abrechnung(4, Eckdaten(bis: datum(2024, 12, 31)), berichtigt: 3),
        ]),
        [1, 2],
      );
    });

    test('Folgezeitraum und erster Zeitraum', () {
      expect(
        folgezeitraum(datum(2027, 2, 28)),
        (von: datum(2027, 3, 1), bis: datum(2028, 2, 29)),
      );
      expect(folgezeitraum(datum(2025, 12, 31)), kalenderjahr(2026));
      expect(
        ersterZeitraum(datum(2026, 9, 15)),
        (von: datum(2026, 9, 15), bis: datum(2026, 12, 31)),
      );
    });
  });

  test('Fälligkeit', () {
    final zugang = datum(2027, 6, 15);
    final ziel = datum(2027, 7, 15);
    final beschluss = datum(2027, 5, 20);
    final bezahlt = datum(2027, 7, 1);
    Eckdaten miete({double? laut, DateTime? zugang, DateTime? ziel, DateTime? beglichen}) =>
        Eckdaten(
          erhaltenAm: zugang,
          zahlungsziel: ziel,
          beglichenAm: beglichen,
          ergebnisLautAbrechnung: laut,
        );
    Eckdaten hausgeld({DateTime? beschluss, DateTime? faellig, DateTime? ziel}) => Eckdaten(
          wohnform: Wohnform.eigentumswohnung,
          beschlussAm: beschluss,
          faelligLautBeschluss: faellig,
          zahlungsziel: ziel,
          ergebnisLautAbrechnung: -200,
        );
    for (final (e, art, tag) in <(Eckdaten, Faelligkeitsart?, DateTime?)>[
      (miete(laut: -120, zugang: zugang, ziel: ziel), Faelligkeitsart.zuZahlenBis, ziel),
      (miete(laut: -120, zugang: zugang), Faelligkeitsart.anhalt, zugang),
      (miete(laut: -120), null, null),
      (miete(laut: 84.2, zugang: zugang, ziel: ziel), Faelligkeitsart.guthabenSeit, zugang),
      (miete(laut: 84.2, ziel: ziel), null, null),
      (miete(laut: 0, zugang: zugang, beglichen: bezahlt), null, null),
      (miete(laut: 0.004, zugang: zugang), null, null),
      (miete(laut: -120, zugang: zugang, beglichen: bezahlt), Faelligkeitsart.bezahlt, bezahlt),
      (miete(laut: 84.2, beglichen: bezahlt), Faelligkeitsart.gutgeschrieben, bezahlt),
      // Nur nachgerechnet: 100 € Kosten ohne Vorauszahlung.
      (miete(zugang: zugang, ziel: ziel), null, null),
      (miete(zugang: zugang, beglichen: bezahlt), Faelligkeitsart.bezahlt, bezahlt),
      (hausgeld(beschluss: beschluss, faellig: ziel), Faelligkeitsart.lautBeschluss, ziel),
      (hausgeld(beschluss: beschluss, ziel: ziel), Faelligkeitsart.lautVerwaltung, ziel),
      (hausgeld(beschluss: beschluss), null, null),
      (hausgeld(ziel: ziel, faellig: ziel), null, null),
      (
        Eckdaten(
          wohnform: Wohnform.eigenheim,
          erhaltenAm: zugang,
          zahlungsziel: ziel,
          ergebnisLautAbrechnung: -5,
        ),
        null,
        null,
      ),
    ]) {
      final f = faelligkeit(rechne(e, [position(100)]));
      expect((f?.art, f?.tag), (art, tag));
    }
    // Ohne Ergebnis auch mit „Bezahlt am“ nichts.
    expect(faelligkeit(rechne(miete(beglichen: bezahlt), const [])), isNull);
  });
}
