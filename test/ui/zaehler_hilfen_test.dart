// Texte der Ablesung: Mengen pro Tag nie als „0“, wenn es mehr als nichts ist.
import 'package:finanzplanung/data/db/datenbank.dart';
import 'package:finanzplanung/domain/zaehler/ablesepruefung.dart';
import 'package:finanzplanung/ui/zaehler/zaehler_hilfen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
