// Texte der Ablesung: Mengen pro Tag nie als „0“, wenn es mehr als nichts ist.
import 'package:finanzplanung/core/format.dart';
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/zaehler/ablesart.dart';
import 'package:finanzplanung/domain/zaehler/ablesepruefung.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_hilfen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('unendlich und keine Zahl stehen als „–“ da', () {
    for (final wert in [double.infinity, double.negativeInfinity, double.nan]) {
      expect(mengeText(wert, 'kWh'), '–');
      expect(mengeText(wert, 'kWh', ganz: true), '–');
      expect(mengeProTagText(wert, 'kWh'), '–');
      expect(betragText(wert), '–');
      expect(ergebnisText(wert), '–');
    }
  });

  test('ein Ergebnis unter einem halben Cent ist ausgeglichen', () {
    expect(ergebnisText(0.004), 'ausgeglichen');
    expect(ergebnisText(-0.004), 'ausgeglichen');
    expect(ergebnisText(-11), 'Nachzahlung ${euro(11)}');
    expect(ergebnisText(45), 'Guthaben ${euro(45)}');
  });

  test('ein Feld behält den genauen Wert, bis jemand etwas ändert', () {
    final feld = Wertcontroller(1 / 3);
    addTearDown(feld.dispose);
    expect((feld.text, feld.wert), ('0,333333', 1 / 3));
    feld.text = '0,5';
    expect(feld.wert, 0.5);
    feld.text = 'x';
    expect(feld.wert, isNull);
    feld.wert = null;
    expect((feld.text, feld.wert, feld.unveraendert), ('', null, true));
  });

  group('ein Zahlenfeld', () {
    const zuGross = 'Die Zahl ist zu groß';

    test('nimmt keine zu große Zahl an, auch wenn sie sich nicht mehr lesen lässt', () {
      for (final text in [
        '1000000000000000',
        '1.000.000.000.000.000,00',
        '9' * 20,
        '9' * 306,
        '9' * 320,
        '-${'9' * 20}',
      ]) {
        expect(zahlPruefen(text), zuGross, reason: text);
        expect(zahlPruefen(text, pflicht: false), zuGross, reason: text);
      }
    });

    test('nimmt jede Zahl unter der Grenze', () {
      for (final text in ['0', '0,000001', '32,50', '1.234,56', '92.5', '999999999999999',
          '999.999.999.999.999,4']) {
        expect(zahlPruefen(text), isNull, reason: text);
        expect(zahlPruefen(text, pflicht: false), isNull, reason: text);
      }
    });

    test('ist leer nur ohne Pflicht gültig, und nie negativ oder unlesbar', () {
      for (final leer in [null, '', '  ']) {
        expect(zahlPruefen(leer, pflicht: false), isNull);
        expect(zahlPruefen(leer), 'Bitte eine Zahl angeben');
      }
      for (final text in ['x', '1,2,3', 'Infinity', 'NaN']) {
        expect(zahlPruefen(text, pflicht: false), 'Bitte eine Zahl angeben', reason: text);
      }
      for (final text in ['-0,01', '-1', '-999999999999999']) {
        expect(zahlPruefen(text), 'Der Wert darf nicht negativ sein', reason: text);
      }
    });
  });

  test('die Notizspalte nennt Wechsel, Ablesart und Notiz, nichts doppelt', () {
    ZaehlerstandZeile zeile({double? neu, String? art, String notiz = ''}) => ZaehlerstandZeile(
          id: 1,
          zaehlerId: 1,
          datum: DateTime.utc(2026, 12, 31),
          stand: 3000,
          neuerStand: neu,
          notiz: notiz,
          ablesart: art,
        );
    final geschaetzt = Ablesart.geschaetzt.schluessel;
    expect(ablesungsnotiz(zeile(), 'kWh'), '');
    expect(ablesungsnotiz(zeile(neu: 5, art: geschaetzt, notiz: 'Notiz'), 'kWh'),
        'Zählerwechsel · neu ab 5 kWh · geschätzt · Notiz');
    expect(ablesungsnotiz(zeile(art: geschaetzt, notiz: 'geschätzt'), 'kWh'), 'geschätzt');
    expect(ablesungsnotiz(zeile(art: Ablesart.selbst.schluessel), 'kWh'), '');
    expect(ablesungsnotiz(zeile(art: 'unbekannt'), 'kWh'), '');
  });

  group('Menge pro Tag', () {
    test('ab 0,1 wie jede Menge, darunter mit zwei geltenden Ziffern', () {
      expect(mengeProTagText(7.512, 'kWh'), '7,51 kWh');
      expect(mengeProTagText(0.1, 'm³'), '0,1 m³');
      expect(mengeProTagText(0.0999, 'm³'), '0,1 m³');
      expect(mengeProTagText(0.034, 'm³'), '0,034 m³');
      expect(mengeProTagText(0.01, 'm³'), '0,01 m³');
      expect(mengeProTagText(0.0071, 'kWh'), '0,0071 kWh');
      expect(mengeProTagText(0.00434783, 'm³'), '0,0043 m³');
      expect(mengeProTagText(0.00049, 'l'), '0,00049 l');
      expect(mengeProTagText(0.0000001234, ''), '0,00000012');
    });

    test('genau 0 bleibt 0', () {
      expect(mengeProTagText(0, 'm³'), '0 m³');
    });

    test('Rundungsreste weit unter jeder Ablesung bringen das Format nicht aus dem Tritt', () {
      expect(mengeProTagText(1e-12, 'm³'), '0,000000000001 m³');
      expect(mengeProTagText(1e-25, 'm³'), '0 m³');
      expect(mengeProTagText(1e-100, 'm³'), '0 m³');
      expect(mengeProTagText(double.minPositive, 'm³'), '0 m³');
    });
  });

  group('Texte der Ablesung bei sehr kleinem bisherigem Verbrauch', () {
    // Ein Gaszähler nur für die Heizung: im Sommer fast nichts.
    const zaehler = ZaehlerZeile(
      id: 1,
      name: 'Gas',
      medium: 'Gas',
      zaehlernummer: '',
      istVorrat: false,
      einheit: 'm³',
      abrechnungseinheit: 'kWh',
      preisInCent: false,
    );
    final p = Ablesevergleich(
      andere: [(datum: DateTime.utc(2026, 9, 1), stand: 1000.4, neuerStand: null)],
      beginn: (datum: DateTime.utc(2026, 6, 1), stand: 1000),
    ).pruefe(
      (datum: DateTime.utc(2026, 10, 1), stand: 1030, neuerStand: null),
      stichtag: DateTime.utc(2026, 12, 3),
    );

    test('die Rückfrage nennt einen Schnitt, der zum Faktor passt', () {
      expect(p.hinweise, {Ablesehinweis.vervielfacht});
      expect(ablesehinweisTexte(p, zaehler), [
        '0,99 m³ pro Tag seit dem 01.09.2026 – rund 227-mal so viel wie bisher '
            '(0,0043 m³ pro Tag).',
      ]);
    });

    test('der Fußtext ebenso', () {
      expect(
        verbrauchText(p, zaehler),
        'Seit dem 01.09.2026: 29,6 m³ in 30 Tagen, 0,99 m³ pro Tag. '
        'Bisher im Schnitt 0,0043 m³ pro Tag.',
      );
    });
  });
}
