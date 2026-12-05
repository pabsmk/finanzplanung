// Abgleich der Zähler mit den Blättern „Zähler & Tarife“, „Zählerstände“
// und „Verbrauchsanalyse“ der Original-Finanzmappe. Die Mappe kennt je Zähler
// einen Tarif – in der App ist das ein einziger Preisstand.
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  double zahl(Object? wert) => (wert as num).toDouble();
  final intervall = (mappe.name('Ableseintervall') as num).toInt();
  final staende = mappe.zeilen('tblZaehlerstaende');

  /// Der Tarif einer Zeile von tblZaehler als Preisverlauf mit einem Stand.
  Preisverlauf tarif(Map<String, dynamic> z) => Preisverlauf([
        Preisstand.einfach(
          gueltigAb: datumAus(z['Abrechnungsbeginn'])!,
          arbeitspreis: zahl(z['Arbeitspreis']),
          grundpreisMonat: zahl(z['Grundpreis Monat']),
          abschlagMonat: zahl(z['Abschlag Monat']),
        ),
      ]);

  List<Ablesung> ablesungen(String zaehler) => [
        for (final z in staende)
          if (z['Zähler'] == zaehler) (datum: datumAus(z['Datum'])!, stand: zahl(z['Zählerstand'])),
      ];

  group('Zähler & Tarife (tblZaehler)', () {
    const status = {
      'Noch keine Ablesung': Zaehlerstatus.keineAblesung,
      '⏰ Ablesung fällig': Zaehlerstatus.ablesungFaellig,
      '⚠ Nachzahlung erwartet': Zaehlerstatus.nachzahlung,
      '✔ Guthaben erwartet': Zaehlerstatus.guthaben,
    };

    for (final z in mappe.zeilen('tblZaehler')) {
      test('${z['Zähler']}', () {
        final s = berechneZaehler(
          preise: tarif(z),
          abrechnungsbeginn: datumAus(z['Abrechnungsbeginn']),
          standBeiBeginn: zahl(z['Stand bei Beginn']),
          ablesungen: ablesungen(z['Zähler'] as String),
          stichtag: mappe.stichtag,
          ableseintervallTage: intervall,
        );
        expect(s.letzteAblesung, datumAus(z['Letzte Ablesung']));
        expect(s.letzterStand, zahl(z['Letzter Stand']));
        expect(s.verbrauchSeitBeginn, closeTo(zahl(z['Verbrauch seit Beginn']), 1e-9));
        expect(s.tageSeitBeginn, z['Tage seit Beginn']);
        expect(s.prognoseJahresverbrauch, closeTo(zahl(z['Prognose Jahresverbrauch']), 1e-9));
        expect(s.prognoseJahreskosten, closeTo(zahl(z['Prognose Jahreskosten']), 1e-9));
        expect(s.abschlaegeJahr, zahl(z['Abschläge Jahr']));
        expect(s.prognoseErgebnis, closeTo(zahl(z['Prognose Ergebnis']), 1e-9));
        expect(s.status, status[z['Status']]);
      });
    }

    test('die nächste Ablesung steht wie in „Termine & Fristen“ am 05.01.2027', () {
      final z = mappe.zeilen('tblZaehler').first;
      final s = berechneZaehler(
        preise: tarif(z),
        abrechnungsbeginn: datumAus(z['Abrechnungsbeginn']),
        standBeiBeginn: zahl(z['Stand bei Beginn']),
        ablesungen: ablesungen(z['Zähler'] as String),
        stichtag: mappe.stichtag,
        ableseintervallTage: intervall,
      );
      final termine = (mappe.bereich('termine')['zeilen'] as List).cast<Map<String, dynamic>>();
      final termin = termine.firstWhere((t) => t['termin'] == 'Zählerablesung: ${z['Zähler']}');
      expect(s.naechsteAblesung, datumAus(termin['datum']));
    });
  });

  group('Zählerstände (tblZaehlerstaende)', () {
    for (final zaehler in mappe.zeilen('tblZaehler')) {
      final name = zaehler['Zähler'] as String;
      test('$name: jede Ablesung mit Verbrauch, Tagen, Schnitt und Kosten', () {
        final berechnet = {
          for (final a in berechneAblesungen(ablesungen(name), preise: tarif(zaehler)))
            a.datum: a,
        };
        final soll = staende.where((z) => z['Zähler'] == name).toList();
        expect(berechnet, hasLength(soll.length));
        for (final z in soll) {
          final a = berechnet[datumAus(z['Datum'])]!;
          final grund = '${z['Datum']}';
          expect(a.vorherige?.datum, datumAus(z['Vorherige Ablesung']), reason: grund);
          expect(a.vorherige?.stand, z['Vorheriger Stand'], reason: grund);
          expect(a.tage, z['Tage'], reason: grund);
          expect(a.verbrauchsmonat, datumAus(z['Verbrauchsmonat']), reason: grund);
          for (final (wert, spalte) in [
            (a.verbrauch, 'Verbrauch'),
            (a.proTag, 'Ø pro Tag'),
            (a.kosten, 'Kosten (Arbeitspreis)'),
          ]) {
            if (z[spalte] == null) {
              expect(wert, isNull, reason: '$grund $spalte');
            } else {
              expect(wert, closeTo(zahl(z[spalte]), 1e-9), reason: '$grund $spalte');
            }
          }
        }
      });
    }
  });

  group('Verbrauchsanalyse', () {
    final soll = mappe.bereich('verbrauchsanalyse') as Map<String, dynamic>;
    final jeZaehler = {
      for (final z in mappe.zeilen('tblZaehler'))
        z['Zähler'] as String: berechneJahresverbrauch(
          berechneAblesungen(ablesungen(z['Zähler'] as String), preise: tarif(z)),
          mappe.planjahr,
        ),
    };

    void vergleiche(List<double> werte, double summe, Map<String, dynamic> zeile) {
      final monate = (zeile['monate'] as List).cast<num>();
      for (var m = 0; m < 12; m++) {
        expect(werte[m], closeTo(monate[m].toDouble(), 1e-9),
            reason: '${zeile['zaehler']}, Monat ${m + 1}');
      }
      expect(summe, closeTo(zahl(zeile['summe']), 1e-9), reason: '${zeile['zaehler']}');
    }

    test('Verbrauch je Zähler und Monat', () {
      for (final zeile in (soll['verbrauch'] as List).cast<Map<String, dynamic>>()) {
        final j = jeZaehler[zeile['zaehler']]!;
        vergleiche(j.verbrauch, j.summeVerbrauch, zeile);
      }
    });

    test('Verbrauchskosten je Zähler und Monat, dazu die Summe', () {
      for (final zeile in (soll['kosten'] as List).cast<Map<String, dynamic>>()) {
        final j = jeZaehler[zeile['zaehler']]!;
        vergleiche(j.kosten, j.summeKosten, zeile);
      }
      final gesamt = jeZaehler.values.fold<double>(0, (s, j) => s + j.summeKosten);
      expect(gesamt, closeTo(zahl(soll['summeKosten']['summe']), 1e-9));
    });
  });

  group('Sonderfälle', () {
    final tag = DateTime.utc(2026, 12, 3);
    ZaehlerStand zaehler({
      List<Ablesung> ablesungen = const [],
      DateTime? beginn,
      double? anfangsstand,
      double abschlag = 50,
    }) =>
        berechneZaehler(
          preise: Preisverlauf([
            Preisstand.einfach(
              gueltigAb: DateTime.utc(2026),
              arbeitspreis: 0.3,
              grundpreisMonat: 10,
              abschlagMonat: abschlag,
            ),
          ]),
          abrechnungsbeginn: beginn,
          standBeiBeginn: anfangsstand,
          ablesungen: ablesungen,
          stichtag: tag,
          ableseintervallTage: 35,
        );

    test('ohne Ablesung gibt es weder Prognose noch nächsten Termin', () {
      final s = zaehler(beginn: DateTime.utc(2026, 1, 1), anfangsstand: 100);
      expect(s.status, Zaehlerstatus.keineAblesung);
      expect(s.prognoseErgebnis, isNull);
      expect(s.naechsteAblesung, isNull);
      expect(s.abschlaegeJahr, 600);
    });

    test('nach Ablauf des Ableseintervalls ist die Ablesung fällig', () {
      final beginn = DateTime.utc(2026, 1, 1);
      final genau = zaehler(
        ablesungen: [(datum: DateTime.utc(2026, 10, 29), stand: 1100)],
        beginn: beginn,
        anfangsstand: 100,
      );
      // 35 Tage her: noch im Intervall.
      expect(genau.status, isNot(Zaehlerstatus.ablesungFaellig));
      final drueber = zaehler(
        ablesungen: [(datum: DateTime.utc(2026, 10, 28), stand: 1100)],
        beginn: beginn,
        anfangsstand: 100,
      );
      expect(drueber.status, Zaehlerstatus.ablesungFaellig);
      expect(drueber.naechsteAblesung, DateTime.utc(2026, 12, 2));
    });

    test('ohne Abrechnungsbeginn oder am Tag des Beginns fehlt die Hochrechnung', () {
      final ablesung = [(datum: DateTime.utc(2026, 12, 1), stand: 500.0)];
      expect(zaehler(ablesungen: ablesung).status, Zaehlerstatus.ohnePrognose);
      final amBeginn = zaehler(
        ablesungen: ablesung,
        beginn: DateTime.utc(2026, 12, 1),
        anfangsstand: 500,
      );
      expect(amBeginn.tageSeitBeginn, 0);
      expect(amBeginn.prognoseJahresverbrauch, isNull);
      expect(amBeginn.status, Zaehlerstatus.ohnePrognose);
    });

    test('die erste Ablesung hat keinen Verbrauch; eine am Ersten zählt zum Vormonat', () {
      final liste = berechneAblesungen(
        [
          (datum: DateTime.utc(2026, 3, 1), stand: 130),
          (datum: DateTime.utc(2026, 1, 15), stand: 100),
        ],
        preise: Preisverlauf([Preisstand.einfach(gueltigAb: DateTime.utc(2026), arbeitspreis: 2)]),
      );
      expect(liste.first.verbrauch, isNull);
      expect(liste.first.verbrauchsmonat, DateTime.utc(2026, 1, 1));
      expect(liste.last.verbrauch, 30);
      expect(liste.last.tage, 45);
      expect(liste.last.kosten, 60);
      expect(liste.last.verbrauchsmonat, DateTime.utc(2026, 2, 1));
      final jahr = berechneJahresverbrauch(liste, 2026);
      expect(jahr.verbrauch[1], 30);
      expect(jahr.summeKosten, 60);
      expect(berechneJahresverbrauch(liste, 2027).summeVerbrauch, 0);
    });
  });
}
