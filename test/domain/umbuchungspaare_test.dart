import 'package:finanzplanung/data/buchungen_repository.dart';
import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:finanzplanung/domain/konten/umbuchungspaare.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

const giro = 1, haushalt = 2, visa = 3, tagesgeld = 4, karteAlt = 5;

const kontoarten = <int, String>{
  giro: kontoartGirokonto,
  haushalt: kontoartGemeinschaftskonto,
  visa: kontoartKreditkarte,
  tagesgeld: kontoartTagesgeld,
  karteAlt: kontoartKreditkarte,
};

const abgang = buchungstypUmbuchungAbgang;
const zugang = buchungstypUmbuchungZugang;

Paarbuchung buchung(int id, int konto, DateTime datum, String typ, double betrag,
        {int? gegenkonto}) =>
    (
      id: id,
      kontoId: konto,
      gegenkontoId: gegenkonto,
      typ: typ,
      vorzeichen: kontovorzeichen(typ),
      datum: datum,
      cent: centVon(betrag.abs()),
    );

Paarzahlung zahlung(int id, int konto, DateTime datum, double betrag,
        {bool? zufluss, int? zielkonto, bool kreditrate = false}) =>
    (
      id: id,
      kontoId: konto,
      datum: datum,
      cent: centVon(betrag.abs()),
      zufluss: zufluss,
      zielkontoId: zielkonto,
      kreditrate: kreditrate,
    );

Umbuchungspaar eng(int buchungId, int andereId, {bool zahlung = false}) =>
    (buchungId: buchungId, andereId: andereId, andereIstZahlung: zahlung, weit: false);

Umbuchungspaar weit(int buchungId, int andereId, {bool zahlung = false}) =>
    (buchungId: buchungId, andereId: andereId, andereIstZahlung: zahlung, weit: true);

List<Umbuchungspaar> paare(List<Paarbuchung> buchungen,
        [List<Paarzahlung> zahlungen = const []]) =>
    umbuchungspaare(buchungen: buchungen, zahlungen: zahlungen, kontoarten: kontoarten);

/// Ein Giro-Abgang an [von] und ein Tagesgeld-Zugang an [bis], je 100 €.
List<Umbuchungspaar> giroTagesgeld(DateTime von, DateTime bis) => paare([
      buchung(1, giro, von, abgang, 100, gegenkonto: tagesgeld),
      buchung(2, tagesgeld, bis, zugang, 100, gegenkonto: giro),
    ]);

/// Die Buchungen und Zahlungen des Beispielhaushalts aus den Widgettests, von
/// Hand nachgeschrieben; die Zeilen ohne Kontospalte stehen beim Giro.
final beispielBuchungen = <Paarbuchung>[
  buchung(1, giro, tag(2025, 12, 15), buchungstypEinnahme, 3250),
  buchung(2, giro, tag(2025, 12, 20), buchungstypAusgabe, 80),
  buchung(3, giro, tag(2026, 8, 31), buchungstypEinnahme, 568.30),
  buchung(4, giro, tag(2026, 10, 31), buchungstypAusgabe, 116.85),
  buchung(5, giro, tag(2026, 11, 2), buchungstypEinnahme, 3250),
  buchung(6, giro, tag(2026, 11, 2), abgang, 400, gegenkonto: haushalt),
  buchung(7, giro, tag(2026, 11, 3), buchungstypAusgabe, 300, gegenkonto: tagesgeld),
  buchung(8, giro, tag(2026, 11, 14), abgang, 297.15, gegenkonto: visa),
  buchung(9, haushalt, tag(2026, 9, 30), buchungstypAusgabe, 420),
  buchung(10, haushalt, tag(2026, 10, 31), buchungstypAusgabe, 127.69),
  buchung(11, haushalt, tag(2026, 11, 2), zugang, 400, gegenkonto: giro),
  buchung(12, haushalt, tag(2026, 11, 5), buchungstypAusgabe, 86.40),
  buchung(13, haushalt, tag(2026, 11, 9), buchungstypErstattung, 12.49),
  buchung(14, haushalt, tag(2026, 11, 16), buchungstypAusgabe, 32),
  buchung(15, haushalt, tag(2026, 11, 19), buchungstypAusgabe, 18.75),
  buchung(16, visa, tag(2026, 10, 31), buchungstypAusgabe, 84.75),
  buchung(17, visa, tag(2026, 11, 7), buchungstypAusgabe, 189.99),
  buchung(18, visa, tag(2026, 11, 10), buchungstypAusgabe, 49.90),
  buchung(19, visa, tag(2026, 11, 12), buchungstypAusgabe, 23.80),
  buchung(20, visa, tag(2026, 11, 14), zugang, 297.15, gegenkonto: giro),
  buchung(21, visa, tag(2026, 11, 15), buchungstypAusgabe, 55.06),
  buchung(22, tagesgeld, tag(2026, 6, 30), buchungstypEinnahme, 300),
  buchung(23, tagesgeld, tag(2026, 10, 31), buchungstypEinnahme, 288.30),
  buchung(24, tagesgeld, tag(2026, 11, 3), zugang, 300, gegenkonto: giro),
  buchung(25, tagesgeld, tag(2026, 11, 18), buchungstypEinnahme, 8.10),
  buchung(26, karteAlt, tag(2025, 12, 15), buchungstypAusgabe, 12.30),
  buchung(27, karteAlt, tag(2026, 1, 12), zugang, 96.40, gegenkonto: giro),
  buchung(28, karteAlt, tag(2026, 3, 20), buchungstypAusgabe, 12.90),
  buchung(29, karteAlt, tag(2026, 4, 3), zugang, 12.90, gegenkonto: giro),
];

final beispielZahlungen = <Paarzahlung>[
  zahlung(1, giro, tag(2025, 12, 5), 1150),
  zahlung(2, giro, tag(2026, 11, 3), 95),
  zahlung(3, giro, tag(2026, 11, 5), 1150),
  zahlung(4, giro, tag(2026, 11, 5), 310, kreditrate: true),
  zahlung(5, giro, tag(2026, 11, 18), 14.90),
];

/// Ein Monat mit Umbuchungen zwischen Giro und Tagesgeld in beide Richtungen:
/// am 01. vom Giro aufs Tagesgeld (dort am 02.), am 20. zurück (Giro am 21.).
/// Jede Datei bringt die Zeilen eines Kontos in einem Monat.
typedef _Zeile = ({String name, String partner, int konto, DateTime datum, String typ});

List<_Zeile> _datei(int konto, int monat) => konto == giro
    ? [
        (
          name: 'giro-ab-$monat',
          partner: 'tg-zu-$monat',
          konto: giro,
          datum: tag(2026, monat, 1),
          typ: abgang,
        ),
        (
          name: 'giro-zu-$monat',
          partner: 'tg-ab-$monat',
          konto: giro,
          datum: tag(2026, monat, 21),
          typ: zugang,
        ),
      ]
    : [
        (
          name: 'tg-zu-$monat',
          partner: 'giro-ab-$monat',
          konto: tagesgeld,
          datum: tag(2026, monat, 2),
          typ: zugang,
        ),
        (
          name: 'tg-ab-$monat',
          partner: 'giro-zu-$monat',
          konto: tagesgeld,
          datum: tag(2026, monat, 20),
          typ: abgang,
        ),
      ];

/// Die sechs Dateien: Giro April, Tagesgeld April, Giro Mai, … Tagesgeld Juni.
final _dateien = [
  for (final monat in [4, 5, 6]) ...[_datei(giro, monat), _datei(tagesgeld, monat)],
];

/// Liest die Dateien in [reihenfolge] (1 bis 6) nacheinander ein; die ids
/// vergibt das Einlesen fortlaufend. Liefert je Schritt die Namen der Zeilen
/// und die Paare als Namen.
List<({Set<String> da, Map<String, String> partner, List<(String, String, bool)> paare})>
    _einlesen(List<int> reihenfolge) {
  final zeilen = <_Zeile>[];
  final schritte =
      <({Set<String> da, Map<String, String> partner, List<(String, String, bool)> paare})>[];
  for (final nr in reihenfolge) {
    zeilen.addAll(_dateien[nr - 1]);
    final buchungen = [
      for (final (i, z) in zeilen.indexed)
        buchung(i + 1, z.konto, z.datum, z.typ, 300,
            gegenkonto: z.konto == giro ? tagesgeld : giro),
    ];
    final ergebnis = paare(buchungen);
    expect(ergebnis.every((p) => !p.andereIstZahlung), isTrue);
    schritte.add((
      da: {for (final z in zeilen) z.name},
      partner: {for (final z in zeilen) z.name: z.partner},
      paare: [
        for (final p in ergebnis)
          (zeilen[p.buchungId - 1].name, zeilen[p.andereId - 1].name, p.weit),
      ],
    ));
  }
  return schritte;
}

void main() {
  test('die drei öffentlichen Fenster', () {
    expect(gegenseitenfensterTage, 5);
    expect(kartenfensterTage, 10);
    expect(weitesFensterTage, 31);
  });

  group('Beispielhaushalt', () {
    test('genau drei enge Paare aus je zwei Buchungen, die Giro-Zeile vorn', () {
      expect(
        umbuchungspaare(
            buchungen: beispielBuchungen, zahlungen: beispielZahlungen, kontoarten: kontoarten),
        [eng(6, 11), eng(7, 24), eng(8, 20)],
      );
    });

    test('„Karte alt“ hat kein Paar: Keine Giro-Buchung nennt sie, keine Zahlung passt', () {
      final ergebnis = umbuchungspaare(
          buchungen: beispielBuchungen, zahlungen: beispielZahlungen, kontoarten: kontoarten);
      final ids = {for (final p in ergebnis) ...[p.buchungId, if (!p.andereIstZahlung) p.andereId]};
      expect(ids.intersection({27, 29}), isEmpty);
      expect(ergebnis.where((p) => p.andereIstZahlung), isEmpty);
    });
  });

  group('Fenster', () {
    test('Giro und Tagesgeld: fünf Tage eng, sechs Tage nur weit', () {
      expect(giroTagesgeld(tag(2026, 4, 3), tag(2026, 4, 8)), [eng(1, 2)]);
      expect(giroTagesgeld(tag(2026, 4, 8), tag(2026, 4, 3)), [eng(1, 2)]);
      expect(giroTagesgeld(tag(2026, 4, 3), tag(2026, 4, 9)), [weit(1, 2)]);
    });

    test('mit einer Kreditkarte zehn Tage eng, elf Tage nur weit', () {
      List<Umbuchungspaar> karte(DateTime abbuchung) => paare([
            buchung(1, visa, tag(2026, 4, 4), zugang, 200, gegenkonto: giro),
            buchung(2, giro, abbuchung, abgang, 200, gegenkonto: visa),
          ]);
      expect(karte(tag(2026, 4, 14)), [eng(1, 2)]);
      expect(karte(tag(2026, 4, 15)), [weit(1, 2)]);
    });

    test('ein Konto ohne Art ist keine Kreditkarte', () {
      const fremd = 9;
      expect(
        paare([
          buchung(1, fremd, tag(2026, 4, 4), zugang, 200, gegenkonto: giro),
          buchung(2, giro, tag(2026, 4, 12), abgang, 200, gegenkonto: fremd),
        ]),
        [weit(1, 2)],
      );
    });

    test('31 Tage weit, 32 Tage kein Paar', () {
      expect(giroTagesgeld(tag(2026, 5, 1), tag(2026, 6, 1)), [weit(1, 2)]);
      expect(giroTagesgeld(tag(2026, 5, 1), tag(2026, 6, 2)), isEmpty);
    });

    test('über die Sommerzeit zählt jeder Tag einmal', () {
      // Ortszeit: Zwischen dem 26.03. und dem 01.04.2026 fehlt eine Stunde.
      expect(giroTagesgeld(DateTime(2026, 3, 27), DateTime(2026, 4, 1)), [eng(1, 2)]);
      expect(giroTagesgeld(DateTime(2026, 3, 26), DateTime(2026, 4, 1)), [weit(1, 2)]);
      expect(giroTagesgeld(tag(2026, 3, 27), tag(2026, 4, 1)), [eng(1, 2)]);
    });

    test('über den Jahreswechsel eng, auch vor dem Anfangsdatum eines Kontos', () {
      // Die Regel kennt keine Anfangsdaten: Bewegungen davor paaren sich wie alle.
      expect(giroTagesgeld(tag(2025, 12, 31), tag(2026, 1, 2)), [eng(1, 2)]);
    });
  });

  group('zwei Buchungen', () {
    test('zwei gleich hohe Abgänge am selben Tag: nur einer bekommt den Zugang', () {
      expect(
        paare([
          buchung(1, giro, tag(2026, 5, 5), abgang, 100, gegenkonto: tagesgeld),
          buchung(2, giro, tag(2026, 5, 5), abgang, 100, gegenkonto: tagesgeld),
          buchung(3, tagesgeld, tag(2026, 5, 5), zugang, 100, gegenkonto: giro),
        ]),
        [eng(1, 3)],
      );
    });

    test('ohne gegenseitiges Gegenkonto, mit gleichem Vorzeichen oder anderem Betrag kein Paar',
        () {
      final abbuchung = buchung(1, giro, tag(2026, 5, 5), abgang, 100, gegenkonto: tagesgeld);
      expect(paare([abbuchung, buchung(2, tagesgeld, tag(2026, 5, 5), zugang, 100)]), isEmpty);
      expect(
        paare([
          abbuchung,
          buchung(2, tagesgeld, tag(2026, 5, 5), zugang, 100, gegenkonto: haushalt),
        ]),
        isEmpty,
      );
      expect(
        paare([
          abbuchung,
          buchung(2, tagesgeld, tag(2026, 5, 5), abgang, 100, gegenkonto: giro),
        ]),
        isEmpty,
      );
      expect(
        paare([
          abbuchung,
          buchung(2, tagesgeld, tag(2026, 5, 5), zugang, 100.01, gegenkonto: giro),
        ]),
        isEmpty,
      );
    });

    test('eine Ausgabe mit Gegenkonto paart sich mit dem Zugang auf dem Sparkonto', () {
      expect(
        paare([
          buchung(4, giro, tag(2026, 11, 3), buchungstypAusgabe, 300, gegenkonto: tagesgeld),
          buchung(2, tagesgeld, tag(2026, 11, 4), zugang, 300, gegenkonto: giro),
        ]),
        [eng(2, 4)],
      );
    });

    test('vergeben wird nach dem kleinsten Abstand, dann nach den ids', () {
      expect(
        paare([
          buchung(1, giro, tag(2026, 3, 1), abgang, 20, gegenkonto: tagesgeld),
          buchung(2, tagesgeld, tag(2026, 3, 4), zugang, 20, gegenkonto: giro),
          buchung(3, giro, tag(2026, 3, 3), abgang, 20, gegenkonto: tagesgeld),
          buchung(4, giro, tag(2026, 3, 9), abgang, 25, gegenkonto: tagesgeld),
          buchung(5, tagesgeld, tag(2026, 3, 9), zugang, 25, gegenkonto: giro),
        ]),
        // 4 und 5 haben null Tage, 3 liegt einen Tag vor 2, 1 drei Tage; 1
        // findet im weiten Fenster kein freies Gegenüber mehr.
        [eng(4, 5), eng(2, 3)],
      );
    });

    test('bei zwei Kandidaten gewinnt der kleinere Abstand vor der kleineren id', () {
      // Beide Abgänge liegen im engen Fenster des Zugangs; der frühere hat die
      // kleinere id, der spätere den kleineren Abstand.
      const zugangTag = 5;
      expect(
        paare([
          buchung(1, giro, tag(2026, 5, zugangTag - (gegenseitenfensterTage - 1)), abgang, 100,
              gegenkonto: tagesgeld),
          buchung(2, giro, tag(2026, 5, zugangTag - 1), abgang, 100, gegenkonto: tagesgeld),
          buchung(3, tagesgeld, tag(2026, 5, zugangTag), zugang, 100, gegenkonto: giro),
        ]),
        [eng(2, 3)],
      );
    });
  });

  group('Zugang und Zahlung', () {
    final zugangTagesgeld =
        buchung(1, tagesgeld, tag(2026, 11, 5), zugang, 95, gegenkonto: giro);

    test('ein Zugang paart sich mit der Zahlung auf seinem Gegenkonto', () {
      expect(paare([zugangTagesgeld], [zahlung(9, giro, tag(2026, 11, 3), 95)]),
          [eng(1, 9, zahlung: true)]);
    });

    test('ein Eingang oder eine Kreditrate bildet kein Paar', () {
      expect(paare([zugangTagesgeld], [zahlung(9, giro, tag(2026, 11, 3), 95, zufluss: true)]),
          isEmpty);
      expect(paare([zugangTagesgeld], [zahlung(9, giro, tag(2026, 11, 3), 95, kreditrate: true)]),
          isEmpty);
      expect(paare([zugangTagesgeld], [zahlung(9, giro, tag(2026, 11, 3), 95, zufluss: false)]),
          [eng(1, 9, zahlung: true)]);
    });

    test('ein Abgang, eine Zahlung auf ein anderes Konto oder ein anderer Betrag nicht', () {
      final zahlungGiro = zahlung(9, giro, tag(2026, 11, 3), 95);
      expect(
        paare([buchung(1, tagesgeld, tag(2026, 11, 5), abgang, 95, gegenkonto: giro)],
            [zahlungGiro]),
        isEmpty,
      );
      expect(paare([zugangTagesgeld], [zahlung(9, haushalt, tag(2026, 11, 3), 95)]), isEmpty);
      expect(paare([zugangTagesgeld], [zahlung(9, giro, tag(2026, 11, 3), 94.99)]), isEmpty);
    });

    test('mit einer Kreditkarte gilt das Fenster von zehn Tagen', () {
      expect(
        paare([buchung(1, visa, tag(2026, 11, 13), zugang, 95, gegenkonto: giro)],
            [zahlung(9, giro, tag(2026, 11, 3), 95)]),
        [eng(1, 9, zahlung: true)],
      );
    });

    test('das Kartenfenster gilt auch zwischen Buchung und Zahlung', () {
      final abbuchung = tag(2026, 11, 3);
      List<Umbuchungspaar> mitAbstand(int tage) => paare(
            [buchung(1, visa, tag(2026, 11, 3 + tage), zugang, 95, gegenkonto: giro)],
            [zahlung(9, giro, abbuchung, 95)],
          );
      expect(mitAbstand(kartenfensterTage), [eng(1, 9, zahlung: true)]);
      // Ohne Zielkonto am Vertrag gibt es auch kein weites Paar.
      expect(mitAbstand(kartenfensterTage + 1), isEmpty);
    });

    test('20 Tage: eng nie, weit nur mit dem Zugangskonto als Zielkonto', () {
      final spaet = tag(2026, 10, 16);
      expect(paare([zugangTagesgeld], [zahlung(9, giro, spaet, 95)]), isEmpty);
      expect(paare([zugangTagesgeld], [zahlung(9, giro, spaet, 95, zielkonto: haushalt)]),
          isEmpty);
      expect(paare([zugangTagesgeld], [zahlung(9, giro, spaet, 95, zielkonto: tagesgeld)]),
          [weit(1, 9, zahlung: true)]);
    });

    test('zwei Buchungen gehen vor: ein schon gepaarter Zugang nimmt keine Zahlung', () {
      expect(
        paare([
          zugangTagesgeld,
          buchung(2, giro, tag(2026, 11, 5), abgang, 95, gegenkonto: tagesgeld),
        ], [
          zahlung(9, giro, tag(2026, 11, 5), 95),
        ]),
        [eng(1, 2)],
      );
    });

    test('gleiche ids bei Buchung und Zahlung werden getrennt vergeben', () {
      expect(
        paare([buchung(7, tagesgeld, tag(2026, 5, 5), zugang, 50, gegenkonto: giro)],
            [zahlung(7, giro, tag(2026, 5, 4), 50)]),
        [eng(7, 7, zahlung: true)],
      );
      expect(
        paare([
          buchung(7, giro, tag(2026, 5, 5), abgang, 80, gegenkonto: tagesgeld),
          buchung(8, tagesgeld, tag(2026, 5, 5), zugang, 80, gegenkonto: giro),
          buchung(9, tagesgeld, tag(2026, 5, 6), zugang, 60, gegenkonto: giro),
        ], [
          zahlung(7, giro, tag(2026, 5, 6), 60),
        ]),
        [eng(7, 8), eng(9, 7, zahlung: true)],
      );
    });
  });

  group('Durchgänge', () {
    test('erst eng mit zwei Buchungen, dann eng mit Zahlung, dann weit; nie zweimal', () {
      final ergebnis = paare([
        buchung(1, giro, tag(2026, 3, 1), abgang, 100, gegenkonto: tagesgeld),
        buchung(2, tagesgeld, tag(2026, 3, 1), zugang, 100, gegenkonto: giro),
        buchung(3, tagesgeld, tag(2026, 3, 10), zugang, 70, gegenkonto: giro),
        buchung(4, giro, tag(2026, 3, 1), abgang, 40, gegenkonto: tagesgeld),
        buchung(5, tagesgeld, tag(2026, 3, 20), zugang, 40, gegenkonto: giro),
        buchung(6, tagesgeld, tag(2026, 3, 1), zugang, 30, gegenkonto: giro),
        buchung(7, tagesgeld, tag(2026, 3, 2), zugang, 100, gegenkonto: giro),
      ], [
        zahlung(1, giro, tag(2026, 3, 9), 70),
        zahlung(2, giro, tag(2026, 3, 25), 30, zielkonto: tagesgeld),
      ]);
      expect(ergebnis, [
        eng(1, 2),
        eng(3, 1, zahlung: true),
        weit(4, 5),
        weit(6, 2, zahlung: true),
      ]);
      final buchungen = [
        for (final p in ergebnis) ...[p.buchungId, if (!p.andereIstZahlung) p.andereId],
      ];
      final zahlungen = [
        for (final p in ergebnis)
          if (p.andereIstZahlung) p.andereId,
      ];
      expect(buchungen.toSet(), hasLength(buchungen.length));
      expect(zahlungen.toSet(), hasLength(zahlungen.length));
      expect(buchungen, isNot(contains(7)));
    });

    test('Ausgleich der Kreditkarte nach elf Tagen: drei weite Paare', () {
      expect(
        paare([
          for (final (i, monat) in [4, 5, 6].indexed)
            buchung(i + 1, visa, tag(2026, monat, 4), zugang, 200, gegenkonto: giro),
          for (final (i, monat) in [4, 5, 6].indexed)
            buchung(i + 4, giro, tag(2026, monat, 15), abgang, 200, gegenkonto: visa),
        ]),
        [weit(1, 4), weit(2, 5), weit(3, 6)],
      );
    });

    test('Gegenbuchung vor dem Anfangsstand: weit über den Jahreswechsel, danach eng', () {
      expect(
        paare([
          buchung(1, giro, tag(2026, 1, 11), abgang, 320, gegenkonto: visa),
          buchung(2, visa, tag(2025, 12, 31), zugang, 320, gegenkonto: giro),
          buchung(3, giro, tag(2026, 2, 8), abgang, 270, gegenkonto: visa),
          buchung(4, visa, tag(2026, 1, 31), zugang, 270, gegenkonto: giro),
        ]),
        [eng(3, 4), weit(1, 2)],
      );
    });

    group('gleicher Betrag in beide Richtungen, versetzt eingelesen', () {
      const reihenfolgen = {
        'Monatsfolge': [1, 2, 3, 4, 5, 6],
        'erst alle Giro': [1, 3, 5, 2, 4, 6],
        'erst alle Tagesgeld': [2, 4, 6, 1, 3, 5],
        'rückwärts': [6, 5, 4, 3, 2, 1],
        'ab der zweiten Datei': [2, 3, 4, 5, 6, 1],
        'ab der dritten Datei': [3, 4, 5, 6, 1, 2],
        'ab der vierten Datei': [4, 5, 6, 1, 2, 3],
      };
      for (final MapEntry(key: name, value: reihenfolge) in reihenfolgen.entries) {
        test('$name: nie weit neben der wahren Gegenseite, am Ende sechs enge Paare', () {
          final schritte = _einlesen(reihenfolge);
          for (final s in schritte) {
            for (final (a, b, istWeit) in s.paare) {
              if (!istWeit) continue;
              expect(s.da.contains(s.partner[a]), isFalse, reason: '$a weit mit $b');
              expect(s.da.contains(s.partner[b]), isFalse, reason: '$b weit mit $a');
            }
          }
          final ende = schritte.last;
          expect(ende.paare, hasLength(6));
          for (final (a, b, istWeit) in ende.paare) {
            expect(istWeit, isFalse);
            expect(ende.partner[a], b);
          }
        });
      }

      test('ab der zweiten Datei: erst zwei weite Paare, mit dem Tagesgeld Mai zwei enge', () {
        final schritte = _einlesen([2, 3, 4, 5, 6, 1]);
        // Tagesgeld April und Giro Mai: 01.05./02.04. (29 Tage) und 21.05./20.04. (31 Tage).
        expect(schritte[1].paare, [
          ('tg-zu-4', 'giro-ab-5', true),
          ('tg-ab-4', 'giro-zu-5', true),
        ]);
        expect(schritte[2].paare, [
          ('giro-ab-5', 'tg-zu-5', false),
          ('giro-zu-5', 'tg-ab-5', false),
        ]);
      });
    });
  });

  test('eine Buchung mit dem eigenen Konto als Gegenkonto fehlt keine Gegenbuchung', () {
    Fehlbuchung fehl(int id, int konto, int gegenkonto) => (
          id: id,
          kontoId: konto,
          gegenkontoId: gegenkonto,
          typ: abgang,
          vorzeichen: kontovorzeichen(abgang),
          datum: tag(2026, 3, 2),
          cent: centVon(500),
          kategorie: buchungskategorieUmbuchung,
          text: 'Übertrag',
        );
    final konten = <int, Fehlkonto>{
      for (final id in [giro, tagesgeld])
        id: (
          id: id,
          art: kontoarten[id]!,
          anfangsstandAm: tag(2026, 1, 1),
          geschlossenAm: null,
          zielkontoWaehlbar: false,
        ),
    };
    final buchungen = [fehl(1, giro, giro), fehl(2, giro, tagesgeld)];
    expect(
      gegenbuchungFehlt(
          buchungen: buchungen, paare: const [], konten: konten, stichtag: tag(2026, 6, 1)),
      [2],
    );
  });
}
