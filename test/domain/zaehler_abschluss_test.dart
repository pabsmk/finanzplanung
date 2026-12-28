// Letzter Tag eines Zählers und Zähler, an die nicht erinnert wird.
import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/domain/zaehler/preise.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ein Zähler läuft an seinem letzten Tag noch, danach nicht mehr', () {
    final letzter = datum(2026, 12, 31);
    expect(laeuftAm(null, datum(2099, 1, 1)), isTrue);
    expect(laeuftAm(letzter, datum(2026, 12, 30)), isTrue);
    expect(laeuftAm(letzter, letzter), isTrue);
    expect(laeuftAm(letzter, datum(2027, 1, 1)), isFalse);
  });

  group('Ableseintervall', () {
    ZaehlerStand rechne(int? intervall, DateTime stichtag, {Vorratsangaben? vorrat}) =>
        berechneZaehler(
          preise: Preisverlauf([
            Preisstand.einfach(
              gueltigAb: datum(2026, 1, 1),
              arbeitspreis: 0.3,
              abschlagMonat: 500,
            ),
          ]),
          abrechnungsbeginn: datum(2026, 1, 1),
          standBeiBeginn: 0,
          ablesungen: [(datum: datum(2026, 10, 28), stand: 3000)],
          stichtag: stichtag,
          ableseintervallTage: intervall,
          vorrat: vorrat,
        );

    test('35 Tage: am Tag danach fällig', () {
      expect(rechne(35, datum(2026, 12, 2)).status, Zaehlerstatus.guthaben);
      final s = rechne(35, datum(2026, 12, 3));
      expect((s.naechsteAblesung, s.status),
          (datum(2026, 12, 2), Zaehlerstatus.ablesungFaellig));
    });

    test('60 Tage: am selben Tag noch nicht', () {
      final s = rechne(60, datum(2026, 12, 3));
      expect((s.naechsteAblesung, s.status), (datum(2026, 12, 27), Zaehlerstatus.guthaben));
    });

    test('ohne Intervall kein Tag und nie fällig, die Prognose bleibt', () {
      final s = rechne(null, datum(2030, 1, 1));
      expect((s.naechsteAblesung, s.status), (null, Zaehlerstatus.guthaben));
      expect(s.letzteAblesung, datum(2026, 10, 28));
      expect(s.prognoseErgebnis, rechne(35, datum(2026, 12, 2)).prognoseErgebnis);
    });

    test('ohne Intervall beim Vorrat: Nachbestellen bleibt', () {
      Vorratsangaben angaben(double? melde) =>
          (letzterBestand: 5000, seitherGeliefert: 0, meldebestand: melde);
      final tag = datum(2026, 12, 3);
      expect(rechne(35, tag, vorrat: angaben(null)).status, Zaehlerstatus.ablesungFaellig);
      final ruhig = rechne(null, tag, vorrat: angaben(null));
      expect((ruhig.naechsteAblesung, ruhig.status), (null, Zaehlerstatus.vorratReicht));
      final knapp = rechne(null, tag, vorrat: angaben(4900));
      expect(knapp.status, Zaehlerstatus.nachbestellen);
      expect(knapp.vorrat!.nachbestellenAm, tag);
    });

    test('0 Tage sind ein Intervall wie jedes andere, nicht „nie“', () {
      final amTag = rechne(0, datum(2026, 10, 28));
      expect((amTag.naechsteAblesung, amTag.status),
          (datum(2026, 10, 28), Zaehlerstatus.guthaben));
      expect(rechne(0, datum(2026, 10, 29)).status, Zaehlerstatus.ablesungFaellig);
    });
  });
}
