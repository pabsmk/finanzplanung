// Prüfung einer Ablesung gegen ihre Nachbarn: Zukunft, Rückgang, Nachfolger
// und ein Vielfaches des bisherigen Verbrauchs – auch über einen Zählerwechsel
// hinweg und beim Vorrat.
import 'package:finanzplanung/domain/zaehler/ablesepruefung.dart';
import 'package:finanzplanung/domain/zaehler/zaehler.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int jahr, int monat, int tag) => DateTime.utc(jahr, monat, tag);

Rohablesung ab(DateTime datum, double stand, [double? neuerStand]) =>
    (datum: datum, stand: stand, neuerStand: neuerStand);

final stichtag = tag(2026, 12, 3);

Ablesepruefung pruefe(
  List<Rohablesung> andere,
  Rohablesung neu, {
  Ablesung? beginn,
  List<Lieferung>? lieferungen,
}) =>
    Ablesevergleich(andere: andere, beginn: beginn, lieferungen: lieferungen)
        .pruefe(neu, stichtag: stichtag);

void main() {
  group('Grundfälle', () {
    test('erste Ablesung: nichts zu vergleichen', () {
      final p = pruefe(const [], ab(tag(2026, 12, 1), 46585));
      expect(p.vorige, isNull);
      expect(p.verbrauch, isNull);
      expect(p.proTag, isNull);
      expect(p.hinweise, isEmpty);
    });

    test('Datum nach dem Stichtag', () {
      expect(pruefe(const [], ab(tag(2026, 12, 4), 1)).hinweise, {Ablesehinweis.zukunft});
      expect(pruefe(const [], ab(stichtag, 1)).hinweise, isEmpty);
    });

    test('der Stand bei Beginn zählt als vorige, solange es bis dahin keine Ablesung gibt', () {
      final beginn = (datum: tag(2026, 1, 1), stand: 1000.0);
      final p = pruefe(const [], ab(tag(2026, 2, 1), 100), beginn: beginn);
      expect(p.vorige, ab(tag(2026, 1, 1), 1000));
      expect(p.hinweise, {Ablesehinweis.gesunken});

      final mitAblesung =
          pruefe([ab(tag(2026, 1, 1), 50)], ab(tag(2026, 2, 1), 100), beginn: beginn);
      expect(mitAblesung.vorige, ab(tag(2026, 1, 1), 50));
      expect(mitAblesung.verbrauch, 50);
      expect(mitAblesung.hinweise, isEmpty);
    });

    test('gleicher Stand ist kein Rückgang', () {
      final p = pruefe([ab(tag(2026, 11, 1), 46312), ab(tag(2026, 12, 1), 46585)],
          ab(tag(2026, 12, 3), 46585));
      expect(p.verbrauch, 0);
      expect(p.hinweise, isEmpty);
    });

    test('sinkender Stand ohne Zählerwechsel', () {
      final p = pruefe([ab(tag(2026, 11, 1), 46312), ab(tag(2026, 12, 1), 46585)],
          ab(tag(2026, 12, 3), 45600));
      expect(p.hinweise, {Ablesehinweis.gesunken});
      expect(p.verbrauch, -985);
      expect(p.vorige, ab(tag(2026, 12, 1), 46585));
    });

    test('eine Ablesung vor dem Beginn: der Stand bei Beginn zählt nicht mehr', () {
      final p = pruefe(
        [ab(tag(2025, 12, 1), 900)],
        ab(tag(2026, 2, 1), 950),
        beginn: (datum: tag(2026, 1, 1), stand: 1000.0),
      );
      expect(p.vorige, ab(tag(2025, 12, 1), 900));
      expect(p.verbrauch, 50);
      expect(p.hinweise, isEmpty);
    });

    test('am selben Tag gibt es schon eine Ablesung: die Prüfung bleibt leer', () {
      final andere = [ab(tag(2026, 12, 1), 46585), ab(tag(2026, 12, 10), 46700)];
      final p = pruefe(andere, ab(tag(2026, 12, 1), 10));
      expect(p.hinweise, isEmpty);
      expect(p.vorige, isNull);
      expect(pruefe(andere, ab(tag(2026, 12, 10), 10)).hinweise, isEmpty);
    });
  });

  group('Zählerwechsel', () {
    test('nach einem Zählerwechsel zählt der Stand des neuen Zählers', () {
      final mitWechsel = pruefe(
        [ab(tag(2026, 12, 1), 46585), ab(tag(2026, 12, 3), 46600, 0)],
        ab(tag(2026, 12, 10), 35),
      );
      // Der 10.12. liegt nach dem Stichtag – nur das fällt auf.
      expect(mitWechsel.hinweise, {Ablesehinweis.zukunft});
      expect(mitWechsel.verbrauch, 35);
      expect(mitWechsel.tage, 7);
      expect(mitWechsel.vorige, ab(tag(2026, 12, 3), 46600, 0));

      final ohneWechsel = pruefe(
        [ab(tag(2026, 12, 1), 46585), ab(tag(2026, 12, 3), 46600)],
        ab(tag(2026, 12, 10), 35),
      );
      expect(ohneWechsel.hinweise, contains(Ablesehinweis.gesunken));
    });

    test('die Wechsel-Ablesung selbst: es zählt der Endstand des alten Zählers', () {
      final andere = [ab(tag(2026, 11, 1), 46312), ab(tag(2026, 12, 1), 46585)];
      final passt = pruefe(andere, ab(tag(2026, 12, 3), 46600, 0));
      expect(passt.hinweise, isEmpty);
      expect(passt.verbrauch, 15);

      final darunter = pruefe(andere, ab(tag(2026, 12, 3), 46500, 0));
      expect(darunter.hinweise, {Ablesehinweis.gesunken});
    });

    test('nachgetragen über der nächsten Ablesung', () {
      final andere = [ab(tag(2026, 11, 1), 46312), ab(tag(2026, 12, 1), 46585)];
      final darueber = pruefe(andere, ab(tag(2026, 11, 15), 46600));
      expect(darueber.hinweise, {Ablesehinweis.ueberNachfolger});
      expect(darueber.naechste, ab(tag(2026, 12, 1), 46585));

      final dazwischen = pruefe(andere, ab(tag(2026, 11, 15), 46450));
      expect(dazwischen.hinweise, isEmpty);
      expect(dazwischen.vorige, ab(tag(2026, 11, 1), 46312));
      expect(dazwischen.naechste, ab(tag(2026, 12, 1), 46585));
    });

    test('der neue Zähler zeigt noch seinen Anfangsstand: kein Verbrauch, kein Rückgang', () {
      final p = pruefe(
        [ab(tag(2026, 1, 1), 812.4), ab(tag(2026, 1, 11), 911.6, 0.3)],
        ab(tag(2026, 1, 12), 0.3),
      );
      expect(p.verbrauch, 0);
      expect(p.hinweise, isEmpty);
    });

    test('ein nachgetragener Wechsel macht spätere Stände stimmig', () {
      final andere = [ab(tag(2026, 11, 1), 46312), ab(tag(2026, 11, 20), 35)];
      final ohne = pruefe(andere, ab(tag(2026, 11, 10), 46400));
      expect(ohne.hinweise, {Ablesehinweis.ueberNachfolger});

      final mit = pruefe(andere, ab(tag(2026, 11, 10), 46400, 0));
      expect(mit.hinweise, isEmpty);
    });
  });

  group('Vielfaches', () {
    final andere = [ab(tag(2026, 1, 1), 1000), ab(tag(2026, 1, 11), 1100)];

    test('ab dem Fünffachen', () {
      final knapp = pruefe(andere, ab(tag(2026, 1, 21), 1599));
      expect(knapp.bisherProTag, 10);
      expect(knapp.proTag, closeTo(49.9, 1e-9));
      expect(knapp.hinweise, isEmpty);

      expect(pruefe(andere, ab(tag(2026, 1, 21), 1600)).hinweise, {Ablesehinweis.vervielfacht});
      // Komma verrutscht.
      expect(pruefe(andere, ab(tag(2026, 1, 21), 11500)).hinweise, {Ablesehinweis.vervielfacht});
    });

    test('sehr kurze Abstände', () {
      expect(pruefe(andere, ab(tag(2026, 1, 12), 1160)).hinweise, isEmpty);
      expect(pruefe(andere, ab(tag(2026, 1, 12), 1450)).hinweise, {Ablesehinweis.vervielfacht});
    });

    test('ohne bisherigen Verbrauch kein Vielfaches', () {
      final einStand = pruefe([ab(tag(2026, 1, 1), 1000)], ab(tag(2026, 1, 11), 9000));
      expect(einStand.bisherProTag, isNull);
      expect(einStand.hinweise, isEmpty);

      final schnittNull = pruefe(
        [ab(tag(2026, 1, 1), 1000), ab(tag(2026, 1, 11), 1000)],
        ab(tag(2026, 1, 21), 9000),
      );
      expect(schnittNull.bisherProTag, isNull);
      expect(schnittNull.hinweise, isEmpty);

      final kurzeSpanne = pruefe(
        [ab(tag(2026, 1, 1), 1000), ab(tag(2026, 1, 5), 1010)],
        ab(tag(2026, 1, 21), 9000),
      );
      expect(kurzeSpanne.bisherProTag, isNull);
      expect(kurzeSpanne.hinweise, isEmpty);
    });

    test('der Stand bei Beginn zählt für den bisherigen Schnitt mit', () {
      final p = pruefe(
        [ab(tag(2026, 1, 11), 1100)],
        ab(tag(2026, 1, 21), 1600),
        beginn: (datum: tag(2026, 1, 1), stand: 1000),
      );
      expect(p.bisherProTag, 10);
      expect(p.hinweise, {Ablesehinweis.vervielfacht});
    });
  });

  group('Vorrat', () {
    final beginn = (datum: tag(2026, 1, 1), stand: 1000.0);
    final lieferung = (datum: tag(2026, 3, 1), menge: 2000.0, betrag: 1800.0);

    test('sinkender Bestand ist Verbrauch', () {
      final p = pruefe(
        [ab(tag(2026, 3, 1), 2800)],
        ab(tag(2026, 12, 1), 1330),
        beginn: beginn,
        lieferungen: [lieferung],
      );
      expect(p.hinweise, isEmpty);
      expect(p.verbrauch, closeTo(1470, 1e-9));
      expect(p.tage, 275);
      expect(p.bisherProTag, closeTo(200 / 59, 1e-9));
    });

    test('mehr da als geliefert', () {
      final p = pruefe(
        [ab(tag(2026, 3, 1), 2800)],
        ab(tag(2026, 12, 1), 3000),
        beginn: beginn,
        lieferungen: [lieferung],
      );
      expect(p.hinweise, {Ablesehinweis.gesunken});

      final mitLieferung = pruefe(
        [ab(tag(2026, 3, 1), 2800)],
        ab(tag(2026, 12, 1), 3000),
        beginn: beginn,
        lieferungen: [lieferung, (datum: tag(2026, 9, 1), menge: 1000, betrag: 900)],
      );
      expect(mitLieferung.hinweise, isEmpty);
    });

    test('Rechenrest: genau das Gelieferte dazugekommen ist kein Rückgang', () {
      // (2.500,1 − 1.500,2) − (2.000 − 1.000,1) ergibt −0,0000000000001 statt 0.
      final andere = [ab(tag(2026, 1, 1), 1000.1)];
      final geliefert = [
        (datum: tag(2025, 12, 1), menge: 2000.0, betrag: 1800.0),
        (datum: tag(2026, 1, 15), menge: 500.1, betrag: 450.0),
      ];
      expect((2500.1 - 1500.2) - (2000 - 1000.1), isNegative);

      final p = pruefe(andere, ab(tag(2026, 2, 1), 1500.2), lieferungen: geliefert);
      expect(p.verbrauch, 0);
      expect(p.hinweise, isEmpty);

      // Der spätere Bestand liegt um denselben Rest „unter“ dem nachgetragenen.
      final nachgetragen = pruefe(
        [ab(tag(2026, 2, 1), 1500.2)],
        ab(tag(2026, 1, 1), 1000.1),
        lieferungen: geliefert,
      );
      expect(nachgetragen.hinweise, isEmpty);
    });

    test('Bestand am Tag der Lieferung gilt als danach', () {
      final p = pruefe(
        const [],
        ab(tag(2026, 3, 1), 2800),
        beginn: beginn,
        lieferungen: [lieferung],
      );
      expect(p.hinweise, isEmpty);
      expect(p.verbrauch, closeTo(200, 1e-9));
    });

    test('nachgetragener Bestand über dem späteren', () {
      final p = pruefe(
        [ab(tag(2026, 3, 1), 2800), ab(tag(2026, 6, 1), 2245)],
        ab(tag(2026, 5, 1), 2200),
        beginn: beginn,
        lieferungen: [lieferung],
      );
      expect(p.hinweise, {Ablesehinweis.ueberNachfolger});
    });
  });
}
