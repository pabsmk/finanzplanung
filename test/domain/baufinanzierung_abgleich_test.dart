// Abgleich der Baufinanzierung mit dem Blatt „Baufinanzierung“ der
// Original-Finanzmappe.
import 'package:finanzplanung/domain/baufinanzierung/baufinanzierung.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/finanzmappe.dart';

void main() {
  final mappe = Finanzmappe.laden();
  final soll = mappe.bereich('baufinanzierung') as Map<String, dynamic>;
  final ein = soll['eingaben'] as Map<String, dynamic>;
  final sollDarlehen = soll['darlehen'] as Map<String, dynamic>;
  final sollAnschluss = (soll['anschluss'] as List).cast<Map<String, dynamic>>();
  final sollVerlauf = (soll['verlauf'] as List).cast<Map<String, dynamic>>();
  double zahl(Object? wert) => (wert as num).toDouble();
  Matcher nahe(Object? wert) => closeTo(zahl(wert), 1e-6);

  Baudarlehen darlehen({
    double? betrag,
    double? sollzins,
    double? tilgung,
    DateTime? ersteRate,
    int? bindungJahre,
    double? sondertilgung,
    int? restlaufzeitJahre,
    double? stressZins,
    double? anschlussZins,
  }) =>
      Baudarlehen(
        aktiv: ein['aktiv'] == 'Ja',
        darlehen: betrag ?? zahl(ein['darlehen']),
        sollzins: sollzins ?? zahl(ein['zins']),
        tilgung: tilgung ?? zahl(ein['tilgung']),
        ersteRate: ersteRate ?? datumAus(ein['ersteRate'])!,
        bindungJahre: bindungJahre ?? (ein['bindungJahre'] as num).toInt(),
        sondertilgung: sondertilgung ?? zahl(ein['sondertilgung']),
        restlaufzeitJahre: restlaufzeitJahre ?? (ein['restlaufzeitJahre'] as num).toInt(),
        stressZins: stressZins ?? zahl(ein['stressZins']),
        anschlussZins: anschlussZins ?? zahl(ein['anschlussZins']),
      );
  Baufinanzierung rechne(Baudarlehen d, [DateTime? stichtag]) =>
      berechneBaufinanzierung(darlehen: d, stichtag: stichtag ?? mappe.stichtag);
  final ergebnis = rechne(darlehen());

  group('Darlehen', () {
    test('Monatsrate, Ende der Zinsbindung und gezahlte Raten', () {
      expect(ergebnis.rate, zahl(sollDarlehen['rate']));
      expect(ergebnis.endeZinsbindung, datumAus(sollDarlehen['endeZinsbindung']));
      expect(ergebnis.gezahlteRaten, sollDarlehen['gezahlteRaten']);
      expect(ergebnis.monateBisEnde, sollDarlehen['monateBisEnde']);
    });

    test('Restschuld heute und am Ende der Zinsbindung (Testfall 16)', () {
      expect(ergebnis.restschuldHeute, nahe(sollDarlehen['restschuldHeute']));
      expect(ergebnis.restschuldEnde, nahe(sollDarlehen['restschuldEnde']));
      expect(ergebnis.restschuldEnde, closeTo(190001.56, 0.005));
      expect(ergebnis.getilgt, nahe(sollDarlehen['getilgt']));
      expect(ergebnis.zinsenBindung, nahe(sollDarlehen['zinsenBindung']));
    });

    test('Hinweis: höchstens fünf Jahre vor dem Ende Anschluss vergleichen', () {
      expect(sollDarlehen['hinweis'], startsWith('⚠ Forward-Darlehen'));
      expect(ergebnis.status, Bindungsstatus.anschlussVergleichen);
      expect(ergebnis.forwardVergleichAb, DateTime.utc(2024, 4, 30));

      // 61 volle Monate vor dem Ende läuft die Bindung noch unauffällig.
      final frueh = rechne(darlehen(), DateTime.utc(2022, 3, 30));
      expect(frueh.monateBisEnde, 61);
      expect(frueh.status, Bindungsstatus.laeuft);
      expect(frueh.jahreBisEnde, 5.1);
      expect(rechne(darlehen(), DateTime.utc(2022, 4, 30)).status,
          Bindungsstatus.anschlussVergleichen);

      // Am letzten Tag der Zinsbindung gilt sie als abgelaufen.
      final vorbei = rechne(darlehen(), DateTime.utc(2027, 4, 30));
      expect(vorbei.status, Bindungsstatus.abgelaufen);
      expect(vorbei.monateBisEnde, 0);
      expect(vorbei.gezahlteRaten, 120);
      expect(vorbei.restschuldHeute, vorbei.restschuldEnde);
    });

    test('vor der ersten Rate ist nichts gezahlt', () {
      final vorher = rechne(darlehen(), DateTime.utc(2017, 4, 30));
      expect(vorher.gezahlteRaten, 0);
      expect(vorher.restschuldHeute, zahl(ein['darlehen']));
      // Am Tag der ersten Rate zählt sie mit.
      expect(rechne(darlehen(), DateTime.utc(2017, 5, 1)).gezahlteRaten, 1);
    });

    test('ohne Zinsen sinkt die Schuld um Raten und Sondertilgungen', () {
      final zinslos = rechne(darlehen(sollzins: 0, tilgung: 0.03));
      expect(zinslos.rate, 700);
      expect(zinslos.restschuldEnde, 280000 - 700 * 120 - 2000 * 10);
      expect(zinslos.zinsenBindung, 0);
      // 116 Raten und neun volle Darlehensjahre mit Sondertilgung.
      expect(zinslos.restschuldHeute, 280000 - 700 * 116 - 2000 * 9);
    });
  });

  group('Anschlussfinanzierung', () {
    test('Anschlussrate beim Stress-Zins', () {
      expect(ergebnis.stressRate, nahe(sollDarlehen['stressRate']));
      expect(ergebnis.stressMehrbelastung, closeTo(242.52, 0.005));
    });

    test('jede Zeile der Zinstabelle stimmt mit Excel überein', () {
      expect(ergebnis.anschluss, hasLength(sollAnschluss.length));
      for (final (i, zeile) in sollAnschluss.indexed) {
        final v = ergebnis.anschluss[i];
        final grund = 'Zins ${zeile['zins']}';
        expect(v.zins, zahl(zeile['zins']), reason: grund);
        expect(v.rate, nahe(zeile['rate']), reason: grund);
        expect(v.differenz, nahe(zeile['differenz']), reason: grund);
        expect(v.rateGleicheTilgung, zahl(zeile['rateGleicheTilgung']), reason: grund);
        expect(v.laufzeitJahre, nahe(zeile['laufzeitJahre']), reason: grund);
        expect(v.zinskosten, nahe(zeile['zinskosten']), reason: grund);
      }
    });

    test('heutiger Zins, Anschlusszins und Stress-Zins sind markiert', () {
      expect(ergebnis.anschluss.where((v) => v.heutigerZins).map((v) => v.zins), [0.034]);
      expect(ergebnis.anschluss.where((v) => v.anschlussZins).map((v) => v.zins), [0.04]);
      expect(ergebnis.anschluss.where((v) => v.stressZins).map((v) => v.zins), [0.05]);
    });

    test('eigene Zinssätze kommen einsortiert dazu, der heutige steht nur einmal da', () {
      final eigene = rechne(darlehen(sollzins: 0.035, anschlussZins: 0.038, stressZins: 0.08));
      expect(
        eigene.anschluss.map((v) => v.zins),
        [0.035, 0.03, 0.038, 0.04, 0.045, 0.05, 0.06, 0.07, 0.08],
      );
    });

    test('reicht die heutige Rate nicht für die Zinsen, endet das Darlehen nie', () {
      // 0,5 % Zins und 1 % Tilgung: 350 € Rate.
      final knapp = rechne(darlehen(sollzins: 0.005, tilgung: 0.01, sondertilgung: 0));
      final teuer = knapp.anschluss.last;
      expect(teuer.zins, 0.07);
      expect(knapp.rate, lessThan(knapp.restschuldEnde * 0.07 / 12));
      expect(teuer.laufzeitJahre, isNull);
      expect(knapp.anschluss.first.laufzeitJahre, isNotNull);
    });
  });

  group('Tilgungsverlauf', () {
    test('jedes Darlehensjahr stimmt mit Excel überein', () {
      expect(ergebnis.verlauf, hasLength(sollVerlauf.length));
      for (final (i, zeile) in sollVerlauf.indexed) {
        final j = ergebnis.verlauf[i];
        final grund = 'Jahr ${zeile['nr']}';
        expect(j.nr, zeile['nr'], reason: grund);
        expect(j.jahr, zeile['jahr'], reason: grund);
        expect(j.zins, zahl(zeile['zins']), reason: grund);
        expect(j.rate, nahe(zeile['rate']), reason: grund);
        expect(j.zinsen, nahe(zeile['zinsen']), reason: grund);
        expect(j.tilgung, nahe(zeile['tilgung']), reason: grund);
        expect(j.restschuld, nahe(zeile['restschuld']), reason: grund);
        expect(j.inZinsbindung, i < 10, reason: grund);
      }
    });

    test('nach der Zinsbindung läuft der Anschluss zum gewählten Zins', () {
      expect(ergebnis.verlauf[9].restschuld, nahe(sollDarlehen['restschuldEnde']));
      expect(ergebnis.verlauf[10].rate, ergebnis.anschlussrate);
      expect(ergebnis.anschlussrate, ergebnis.anschluss.firstWhere((v) => v.anschlussZins).rate);
      // Zehn Jahre Zinsbindung und fünfzehn Jahre Anschluss ab Mai 2017.
      expect(ergebnis.verlauf.last.restschuld, 0);
      expect(ergebnis.verlauf.last.raten, 12);
      expect(ergebnis.letzteRate, DateTime.utc(2042, 4, 1));
      expect(
        ergebnis.zinsenGesamt,
        closeTo(sollVerlauf.fold<double>(0, (s, z) => s + zahl(z['zinsen'])), 1e-5),
      );
    });

    test('im letzten Jahr fallen nur die nötigen Raten an', () {
      // 10 % Tilgung: nach zehn Jahren ist das Darlehen fast getilgt.
      final schnell = rechne(darlehen(tilgung: 0.10, sondertilgung: 0, bindungJahre: 15));
      final letztes = schnell.verlauf.last;
      expect(letztes.restschuld, 0);
      expect(letztes.raten, inInclusiveRange(1, 11));
      expect(letztes.zinsen, greaterThan(0));
      expect(letztes.zinsen, lessThan(schnell.verlauf[schnell.verlauf.length - 2].zinsen));
      expect(schnell.restschuldEnde, 0);
      // Gezahlt wird nur, was geschuldet ist: Zinsen = Zahlungen − Darlehen.
      final raten = schnell.verlauf.fold<int>(0, (s, j) => s + j.raten);
      expect(raten, 104);
      expect(schnell.zinsenGesamt, lessThan(schnell.rate * raten - 280000));
      expect(schnell.zinsenGesamt, greaterThan(schnell.rate * (raten - 1) - 280000));
      expect(schnell.zinsenBindung, schnell.zinsenGesamt);
      expect(schnell.letzteRate, DateTime.utc(2025, 12, 1));
    });

    test('die Sondertilgung kann das Darlehen am Jahresende ablösen', () {
      // 12 × 1.000 € reichen nicht für 20.000 €, die Sondertilgung schon.
      final abgeloest = rechne(
        darlehen(betrag: 20000, sollzins: 0.03, tilgung: 0.57, sondertilgung: 10000),
      );
      expect(abgeloest.rate, 1000);
      final jahr = abgeloest.verlauf.single;
      expect(jahr.raten, 12);
      expect(jahr.restschuld, 0);
      expect(jahr.tilgung, 20000);
      // Zinsen auf die fallende Schuld: weniger als 3 % von 20.000 €.
      expect(jahr.zinsen, inExclusiveRange(300, 600));
    });

    test('eine zu kleine Rate tilgt auch in vierzig Jahren nicht', () {
      final endlos = rechne(darlehen(tilgung: 0, sondertilgung: 0, restlaufzeitJahre: 40));
      expect(endlos.verlauf, hasLength(maxVerlaufsjahre));
      expect(endlos.verlauf.last.restschuld, greaterThan(0));
      expect(endlos.letzteRate, isNull);
      // Ohne Tilgung bleibt die Schuld in der Zinsbindung stehen (bis auf die
      // Rundung der Rate auf Cent).
      expect(endlos.restschuldEnde, closeTo(280000, 1));
    });

    test('ohne Darlehen bleibt ein leeres erstes Jahr', () {
      final leer = rechne(darlehen(betrag: 0, sondertilgung: 0));
      expect(leer.rate, 0);
      expect(leer.verlauf, hasLength(1));
      expect(leer.verlauf.single.restschuld, 0);
      expect(leer.verlauf.single.zinsen, 0);
      expect(leer.getilgt, 0);
      expect(leer.letzteRate, isNull);
    });
  });
}
