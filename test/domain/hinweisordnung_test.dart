import 'package:finanzplanung/domain/dashboard/hinweisordnung.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ein Hinweis für die Tests: ein Name und seine Einordnung.
typedef H = ({String name, Hinweiseinordnung e});

H h(String name, Hinweisgruppe gruppe, Hinweisstufe stufe, {bool oben = false}) =>
    (name: name, e: (gruppe: gruppe, stufe: stufe, oben: oben));

const zu = Hinweisgruppe.zuErledigen;
const lage = Hinweisgruppe.lage;
const kritisch = Hinweisstufe.kritisch;
const warnung = Hinweisstufe.warnung;
const info = Hinweisstufe.info;
const positiv = Hinweisstufe.positiv;
const neutral = Hinweisstufe.neutral;

GeordneteHinweise<H> ordne(List<H> hinweise) => ordneHinweise<H>(hinweise, (x) => x.e);

List<String> namen(List<H> hinweise) => [for (final x in hinweise) x.name];

void main() {
  group('ordneHinweise', () {
    test('teilt nach Gruppen, auch wenn „Lage“ in der Eingabe vorn steht', () {
      final eingabe = [
        h('Lage warnung', lage, warnung),
        h('Lage kritisch', lage, kritisch),
        h('Erledigen warnung', zu, warnung),
        h('Lage grün', lage, positiv),
        h('Erledigen kritisch', zu, kritisch),
        h('Erledigen grün', zu, positiv),
      ];
      final g = ordne(eingabe);
      expect(namen(g.zuErledigen), ['Erledigen kritisch', 'Erledigen warnung']);
      expect(namen(g.lage), ['Lage kritisch', 'Lage warnung']);
      expect(namen(g.inOrdnung), ['Lage grün', 'Erledigen grün']);
      expect(g.mitBefund, isTrue);
      // Nichts geht verloren, nichts kommt doppelt.
      expect(
        {...g.zuErledigen, ...g.lage, ...g.inOrdnung},
        unorderedEquals(eingabe),
      );
      expect(g.zuErledigen.length + g.lage.length + g.inOrdnung.length, eingabe.length);
    });

    test('ordnet kritisch vor Warnung vor Info', () {
      final g = ordne([
        h('Info', zu, info),
        h('Warnung', zu, warnung),
        h('Kritisch', zu, kritisch),
      ]);
      expect(namen(g.zuErledigen), ['Kritisch', 'Warnung', 'Info']);
      expect(g.lage, isEmpty);
      expect(g.inOrdnung, isEmpty);
    });

    test('ordnet in „Lage“ nach denselben Rängen', () {
      final g = ordne([
        h('Info', lage, info),
        h('Kritisch', lage, kritisch),
        h('Warnung', lage, warnung),
      ]);
      expect(namen(g.lage), ['Kritisch', 'Warnung', 'Info']);
      expect(g.zuErledigen, isEmpty);
    });

    test('40 gleich dringende Hinweise behalten ihre Reihenfolge', () {
      final eingabe = [for (var i = 0; i < 40; i++) h('W$i', zu, warnung)];
      expect(namen(ordne(eingabe).zuErledigen), namen(eingabe));
    });

    test('bei gemischten Rängen bleibt die Reihenfolge je Rang erhalten', () {
      const stufen = [info, kritisch, warnung];
      final eingabe = [
        for (var i = 0; i < 45; i++) h('${stufen[i % 3].name} $i', lage, stufen[i % 3]),
      ];
      final ergebnis = namen(ordne(eingabe).lage);
      expect(ergebnis, [
        for (final s in [kritisch, warnung, info])
          for (final x in eingabe)
            if (x.e.stufe == s) x.name,
      ]);
    });

    test('eine Warnung mit „oben“ steht vor einem kritischen Hinweis ihrer Gruppe', () {
      final g = ordne([
        h('Kritisch', zu, kritisch),
        h('Info', zu, info),
        h('Jahresende', zu, warnung, oben: true),
      ]);
      expect(namen(g.zuErledigen), ['Jahresende', 'Kritisch', 'Info']);
    });

    test('zwei Hinweise mit „oben“ behalten ihre Reihenfolge', () {
      final g = ordne([
        h('Kritisch', zu, kritisch),
        h('Festhalten', zu, warnung, oben: true),
        h('Prüfen', zu, warnung, oben: true),
      ]);
      expect(namen(g.zuErledigen), ['Festhalten', 'Prüfen', 'Kritisch']);
    });

    test('unter den Hinweisen mit „oben“ gilt der Rang vor der Reihenfolge', () {
      final g = ordne([
        h('Kritisch', zu, kritisch),
        h('Info oben', zu, info, oben: true),
        h('Warnung oben', zu, warnung, oben: true),
        h('Kritisch oben', zu, kritisch, oben: true),
      ]);
      expect(namen(g.zuErledigen), ['Kritisch oben', 'Warnung oben', 'Info oben', 'Kritisch']);
    });

    test('„oben“ in „Lage“ wirkt nur in „Lage“', () {
      final g = ordne([
        h('Erledigen kritisch', zu, kritisch),
        h('Lage kritisch', lage, kritisch),
        h('Lage oben', lage, info, oben: true),
      ]);
      expect(namen(g.zuErledigen), ['Erledigen kritisch']);
      expect(namen(g.lage), ['Lage oben', 'Lage kritisch']);
    });

    test('„oben“ ohne Befund zählt nicht als oben, sondern als in Ordnung', () {
      final g = ordne([
        h('Grün', zu, positiv),
        h('Jahresende grün', zu, positiv, oben: true),
        h('Warnung', zu, warnung),
        h('Neutral oben', lage, neutral, oben: true),
      ]);
      expect(namen(g.zuErledigen), ['Warnung']);
      expect(g.lage, isEmpty);
      expect(namen(g.inOrdnung), ['Grün', 'Jahresende grün', 'Neutral oben']);
    });

    test('positiv und neutral beider Gruppen stehen in der Reihenfolge der Eingabe', () {
      final g = ordne([
        h('Lage neutral', lage, neutral),
        h('Erledigen positiv', zu, positiv),
        h('Lage info', lage, info),
        h('Erledigen info', zu, info),
        h('Lage positiv', lage, positiv),
        h('Erledigen neutral', zu, neutral),
      ]);
      expect(
        namen(g.inOrdnung),
        ['Lage neutral', 'Erledigen positiv', 'Lage positiv', 'Erledigen neutral'],
      );
      // Info wird nie eingeklappt.
      expect(namen(g.zuErledigen), ['Erledigen info']);
      expect(namen(g.lage), ['Lage info']);
    });

    test('leere Eingabe ergibt drei leere Listen ohne Befund', () {
      final g = ordne(const []);
      expect(g.zuErledigen, isEmpty);
      expect(g.lage, isEmpty);
      expect(g.inOrdnung, isEmpty);
      expect(g.mitBefund, isFalse);
    });

    test('nur Hinweise in Ordnung: kein Befund', () {
      final g = ordne([h('A', zu, positiv), h('B', lage, neutral), h('C', lage, positiv)]);
      expect(g.zuErledigen, isEmpty);
      expect(g.lage, isEmpty);
      expect(namen(g.inOrdnung), ['A', 'B', 'C']);
      expect(g.mitBefund, isFalse);
    });

    test('nur Befunde in „Zu erledigen“', () {
      final g = ordne([h('A', zu, info), h('B', zu, kritisch)]);
      expect(namen(g.zuErledigen), ['B', 'A']);
      expect(g.lage, isEmpty);
      expect(g.inOrdnung, isEmpty);
      expect(g.mitBefund, isTrue);
    });

    test('nur Befunde in „Lage“', () {
      final g = ordne([h('A', lage, warnung), h('B', lage, positiv)]);
      expect(g.zuErledigen, isEmpty);
      expect(namen(g.lage), ['A']);
      expect(namen(g.inOrdnung), ['B']);
      expect(g.mitBefund, isTrue);
    });

    test('ändert die Eingabe nicht', () {
      final eingabe = [h('A', zu, info), h('B', zu, kritisch)];
      ordne(eingabe);
      expect(namen(eingabe), ['A', 'B']);
    });

    test('die Ergebnislisten lassen sich nicht verändern', () {
      final g = ordne([h('A', zu, info), h('B', lage, warnung), h('C', lage, positiv)]);
      expect(() => g.zuErledigen.add(h('X', zu, info)), throwsUnsupportedError);
      expect(() => g.lage.clear(), throwsUnsupportedError);
      expect(() => g.inOrdnung.removeLast(), throwsUnsupportedError);
    });
  });

  group('Stufen', () {
    test('hatBefund für alle Stufen', () {
      expect(hatBefund(kritisch), isTrue);
      expect(hatBefund(warnung), isTrue);
      expect(hatBefund(info), isTrue);
      expect(hatBefund(positiv), isFalse);
      expect(hatBefund(neutral), isFalse);
    });

    test('hinweisrang für alle Stufen', () {
      expect(hinweisrang(kritisch), 0);
      expect(hinweisrang(warnung), 1);
      expect(hinweisrang(info), 2);
      expect(hinweisrang(positiv), 3);
      expect(hinweisrang(neutral), 3);
    });
  });

  group('inOrdnungText', () {
    test('mit Befund: Einzahl und Mehrzahl', () {
      expect(inOrdnungText(1, mitBefund: true), '1 weiterer in Ordnung');
      expect(inOrdnungText(2, mitBefund: true), '2 weitere in Ordnung');
      expect(inOrdnungText(6, mitBefund: true), '6 weitere in Ordnung');
    });

    test('ohne jeden Befund: Einzahl und Mehrzahl', () {
      expect(inOrdnungText(1, mitBefund: false), '1 Hinweis in Ordnung');
      expect(inOrdnungText(2, mitBefund: false), 'Alle 2 Hinweise in Ordnung');
      expect(inOrdnungText(4, mitBefund: false), 'Alle 4 Hinweise in Ordnung');
    });

    test('die Zahl steht ohne Tausenderpunkt', () {
      expect(inOrdnungText(1234, mitBefund: true), '1234 weitere in Ordnung');
      expect(inOrdnungText(1234, mitBefund: false), 'Alle 1234 Hinweise in Ordnung');
    });

    test('ohne Hinweis gibt es keine Zeile: 0 und weniger sind ein Fehler', () {
      expect(() => inOrdnungText(0, mitBefund: true), throwsArgumentError);
      expect(() => inOrdnungText(0, mitBefund: false), throwsArgumentError);
      expect(() => inOrdnungText(-1, mitBefund: true), throwsArgumentError);
    });
  });
}
