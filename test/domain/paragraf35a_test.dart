// Beträge nach § 35a EStG aus der Nebenkostenabrechnung: was sich festhalten
// lässt, für welches Steuerjahr, und wann eine neue Abrechnung beginnt.
import 'package:finanzplanung/domain/nebenkosten/nebenkosten.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

void main() {
  Kostenposition position(
    double kosten, {
    Paragraf35a art = Paragraf35a.keine,
    double anteil = 1,
  }) =>
      Kostenposition(
        kostenart: 'Position',
        umlagefaehig: true,
        schluessel: Umlageschluessel.direkt,
        kostenHaus: kosten,
        art35a: art,
        anteil35a: anteil,
      );
  Nebenkostenergebnis ergebnis(List<Kostenposition> positionen) => berechneNebenkosten(
        eckdaten: const Eckdaten(),
        positionen: positionen,
        quoteHaushaltsnah: 0.2,
        quoteHandwerker: 0.2,
      );

  group('paragraf35aBetraege', () {
    test('je Art die Summe, haushaltsnahe Dienstleistungen zuerst', () {
      expect(
        paragraf35aBetraege(ergebnis([
          position(180, art: Paragraf35a.handwerker),
          position(300, art: Paragraf35a.haushaltsnah),
          position(40.8, art: Paragraf35a.haushaltsnah, anteil: 0.5),
          position(999),
        ])),
        [
          (art: Paragraf35a.haushaltsnah, betrag: 320.4),
          (art: Paragraf35a.handwerker, betrag: 180.0),
        ],
      );
    });

    test('eine Art ohne Betrag fehlt', () {
      expect(
        paragraf35aBetraege(ergebnis([
          position(0, art: Paragraf35a.haushaltsnah),
          position(180, art: Paragraf35a.handwerker),
        ])),
        [(art: Paragraf35a.handwerker, betrag: 180.0)],
      );
      expect(
        paragraf35aBetraege(ergebnis([position(0.01, art: Paragraf35a.haushaltsnah)])),
        [(art: Paragraf35a.haushaltsnah, betrag: 0.01)],
      );
    });

    test('eine Summe unter 0 zählt nicht', () {
      expect(
        paragraf35aBetraege(ergebnis([
          position(-50, art: Paragraf35a.haushaltsnah),
          position(180, art: Paragraf35a.handwerker),
        ])),
        [(art: Paragraf35a.handwerker, betrag: 180.0)],
      );
    });

    test('ohne Beträge leer', () {
      expect(paragraf35aBetraege(ergebnis([position(500)])), isEmpty);
      expect(paragraf35aBetraege(ergebnis(const [])), isEmpty);
    });
  });

  group('steuerjahreZurWahl', () {
    List<int> jahre({DateTime? zugang, DateTime? von, DateTime? bis}) =>
        steuerjahreZurWahl(zugang: zugang, von: von, bis: bis, stichtagjahr: 2030);
    List<int> ohneZugang(int stichtagjahr, {DateTime? von, DateTime? bis}) =>
        steuerjahreZurWahl(von: von, bis: bis, stichtagjahr: stichtagjahr);

    test('das Jahr des Zugangs steht vor dem Jahr des Zeitraums', () {
      expect(
        jahre(zugang: tag(2026, 10, 15), von: tag(2025, 1, 1), bis: tag(2025, 12, 31)),
        [2026, 2025],
      );
    });

    test('ein Zeitraum über zwei Jahre steht aufsteigend da', () {
      expect(
        jahre(zugang: tag(2026, 2, 10), von: tag(2024, 7, 1), bis: tag(2025, 6, 30)),
        [2026, 2024, 2025],
      );
    });

    test('jedes Jahr steht nur einmal da', () {
      expect(
        jahre(zugang: tag(2025, 12, 20), von: tag(2024, 12, 1), bis: tag(2025, 11, 30)),
        [2025, 2024],
      );
    });

    test('ohne Zeitraum nur der Zugang', () {
      expect(jahre(zugang: tag(2026, 10, 15)), [2026]);
    });

    test('ohne Zugang kommt das Jahr nach dem Zeitraum dazu', () {
      expect(jahre(von: tag(2025, 1, 1), bis: tag(2025, 12, 31)), [2025, 2026]);
      expect(jahre(von: tag(2024, 7, 1), bis: tag(2025, 6, 30)), [2024, 2025, 2026]);
    });

    test('das Jahr nach dem Zeitraum liegt nie nach dem Jahr des Stichtags', () {
      final (von, bis) = (tag(2024, 7, 1), tag(2025, 6, 30));
      expect(ohneZugang(2026, von: von, bis: bis), [2024, 2025, 2026]);
      expect(ohneZugang(2025, von: von, bis: bis), [2024, 2025]);
      expect(ohneZugang(2024, von: von, bis: bis), [2024, 2025]);
    });

    test('von einem halben Zeitraum zählt der bekannte Tag', () {
      expect(jahre(von: tag(2024, 7, 1)), [2024, 2025]);
      expect(jahre(bis: tag(2025, 6, 30)), [2025, 2026]);
      expect(ohneZugang(2025, bis: tag(2025, 6, 30)), [2025]);
      expect(jahre(zugang: tag(2026, 2, 1), bis: tag(2025, 6, 30)), [2026, 2025]);
    });

    test('vertauschte Tage des Zeitraums zählen wie richtig herum', () {
      expect(jahre(von: tag(2026, 1, 1), bis: tag(2025, 1, 1)), [2025, 2026, 2027]);
    });

    test('ohne beides das Jahr des Stichtags und das davor', () {
      expect(jahre(), [2030, 2029]);
    });
  });

  test('zeitraumjahre nennt nur die Jahre des Zeitraums', () {
    expect(zeitraumjahre(von: tag(2024, 7, 1), bis: tag(2026, 6, 30)), [2024, 2025, 2026]);
    expect(zeitraumjahre(von: tag(2026, 1, 1), bis: tag(2025, 1, 1)), [2025, 2026]);
    expect(zeitraumjahre(bis: tag(2025, 6, 30)), [2025]);
    expect(zeitraumjahre(), isEmpty);
  });

  test('belegnotiz35a nennt den Zeitraum nur, wenn beide Tage bekannt sind', () {
    final (von, bis) = (tag(2025, 1, 1), tag(2025, 12, 31));
    expect(
      belegnotiz35a(von: von, bis: bis),
      'aus der Nebenkostenabrechnung 01.01.2025 – 31.12.2025',
    );
    for (final notiz in [
      belegnotiz35a(von: von),
      belegnotiz35a(bis: bis),
      belegnotiz35a(),
    ]) {
      expect(notiz, 'aus der Nebenkostenabrechnung');
    }
  });

  group('neueAbrechnungFraglich', () {
    final alt = (von: tag(2025, 1, 1), bis: tag(2025, 12, 31), zugang: tag(2026, 10, 15));
    bool fraglich(
      Abrechnungstage alt,
      Abrechnungstage neu, {
      bool festgehalten = false,
      bool hatBetraege = true,
    }) =>
        neueAbrechnungFraglich(
          alt: alt,
          neu: neu,
          festgehalten: festgehalten,
          hatBetraege: hatBetraege,
        );

    test('jeder geänderte Tag für sich genügt', () {
      expect(fraglich(alt, (von: tag(2025, 1, 2), bis: alt.bis, zugang: alt.zugang)), isTrue);
      expect(fraglich(alt, (von: alt.von, bis: tag(2025, 12, 30), zugang: alt.zugang)), isTrue);
      expect(fraglich(alt, (von: alt.von, bis: alt.bis, zugang: tag(2026, 10, 16))), isTrue);
    });

    test('jeder gelöschte Tag für sich genügt', () {
      expect(fraglich(alt, (von: null, bis: alt.bis, zugang: alt.zugang)), isTrue);
      expect(fraglich(alt, (von: alt.von, bis: null, zugang: alt.zugang)), isTrue);
      expect(fraglich(alt, (von: alt.von, bis: alt.bis, zugang: null)), isTrue);
    });

    test('nichts geändert: keine Frage, auch nicht wegen einer Uhrzeit', () {
      expect(fraglich(alt, alt), isFalse);
      expect(
        fraglich(alt, (von: alt.von, bis: alt.bis, zugang: DateTime.utc(2026, 10, 15, 8))),
        isFalse,
      );
    });

    test('ein leeres Feld zu füllen, löst keine Frage aus', () {
      const leer = (von: null, bis: null, zugang: null);

      expect(fraglich(leer, alt), isFalse);
      expect(fraglich(leer, alt, festgehalten: true), isFalse);
      expect(fraglich((von: alt.von, bis: alt.bis, zugang: null), alt), isFalse);
    });

    test('auch ohne Zugang fragt ein neuer Zeitraum', () {
      expect(
        fraglich(
          (von: alt.von, bis: alt.bis, zugang: null),
          (von: tag(2026, 1, 1), bis: tag(2026, 12, 31), zugang: null),
        ),
        isTrue,
      );
    });

    test('nur wenn etwas festgehalten ist oder Beträge da sind', () {
      final neu = (von: tag(2026, 1, 1), bis: tag(2026, 12, 31), zugang: tag(2027, 2, 10));

      expect(fraglich(alt, neu, hatBetraege: false), isFalse);
      expect(fraglich(alt, neu, festgehalten: true, hatBetraege: false), isTrue);
      expect(fraglich(alt, neu, festgehalten: true), isTrue);
    });
  });

  test('gleicherCent vergleicht in ganzen Cent', () {
    expect(0.1 + 0.2 == 0.3, isFalse);
    expect(gleicherCent(0.1 + 0.2, 0.3), isTrue);
    expect(gleicherCent(300, 300.01), isFalse);
    expect(gleicherCent(300, -300), isFalse);
  });

  test('kostenFehlen: Positionen da, aber alle Kosten 0', () {
    expect(ergebnis([position(0), position(0)]).kostenFehlen, isTrue);
    expect(ergebnis([position(0), position(0.01)]).kostenFehlen, isFalse);
    expect(ergebnis(const []).kostenFehlen, isFalse);
  });
}
