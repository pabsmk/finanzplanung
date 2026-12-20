import 'package:finanzplanung/domain/konten/kontensumme.dart';
import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Summenkonto konto(int id, String name, {Kontoanfang? anfang, DateTime? geschlossenAm}) =>
    (id: id, name: name, anfang: anfang, geschlossenAm: geschlossenAm);

Kontoanfang anfang(double stand, DateTime am) => (stand: stand, am: am);

Kontobewegung buchung(int id, DateTime datum, double betrag) =>
    (id: id, zahlung: false, datum: datum, betrag: betrag);

Kontoabgleich abgleich(int id, DateTime datum, double kontostand) =>
    (id: id, datum: datum, kontostand: kontostand);

List<String> namen(Iterable<Kontoname> konten) => [for (final k in konten) k.name];

List<String> gezaehlt(Kontensumme summe) => [for (final k in summe.zaehlt) k.name];

void main() {
  // Der Beispielhaushalt: vier Konten, alle ab dem 01.01.2027.
  final ab2027 = tag(2027, 1, 1);
  final haushalt = [
    konto(1, 'Giro', anfang: anfang(2000.00, ab2027)),
    konto(2, 'Haushaltskonto', anfang: anfang(500.00, ab2027)),
    konto(3, 'Visa', anfang: anfang(-300.00, ab2027)),
    konto(4, 'Tagesgeld', anfang: anfang(10000.00, ab2027)),
  ];

  group('Summe der Konten', () {
    test('ohne Konto mit Anfangsstand gibt es keine Summe und keinen Vergleich', () {
      final summe = kontensummeAm(tag(2026, 12, 31), [konto(1, 'Girokonto')], {}, {});
      expect(namen(summe.ohneStand), ['Girokonto']);
      expect(summe.zaehlt, isEmpty);
      expect(summe.rechnerischCent, isNull);
      expect(summe.lautBankCent, isNull);
      expect(summe.gemischtCent, isNull);
      expect(
        anfangssaldoVergleich(anfangssaldo: 2000, summe: summe, stichtag: tag(2027, 2, 10)),
        isA<KeinVergleich>(),
      );

      final leer = kontensummeAm(tag(2026, 12, 31), const [], {}, {});
      expect(leer.rechnerisch, isNull);
      expect(
        anfangssaldoVergleich(anfangssaldo: 2000, summe: leer, stichtag: tag(2027, 2, 10)),
        isA<KeinVergleich>(),
      );
    });

    test('Konten ab dem 01.01.: am 31.12. davor laut Bank aus den Anfangsständen', () {
      final summe = kontensummeAm(tag(2026, 12, 31), haushalt, {}, {});
      expect(summe.tag, tag(2026, 12, 31));
      expect(gezaehlt(summe), ['Giro', 'Haushaltskonto', 'Visa', 'Tagesgeld']);
      expect([for (final k in summe.zaehlt) k.lautBankCent], [200000, 50000, -30000, 1000000]);
      expect(summe.rechnerischCent, 1220000);
      expect(summe.lautBankCent, 1220000);
      expect(summe.gemischtCent, 1220000);
      expect(summe.lautBank, 12200.00);
      expect(summe.ohneLautBank, isEmpty);
      expect(summe.beginntSpaeter, isEmpty);
      expect(summe.ohneStand, isEmpty);
    });

    test('am Tag davor beginnen alle später, am 01.01. fehlt der Stand laut Bank', () {
      final davor = kontensummeAm(tag(2026, 12, 30), haushalt, {}, {});
      expect(davor.zaehlt, isEmpty);
      expect([for (final k in davor.beginntSpaeter) k.am], List.filled(4, ab2027));
      expect(davor.rechnerischCent, isNull);
      expect(davor.gemischtCent, isNull);

      final erster = kontensummeAm(ab2027, haushalt, {}, {});
      expect(erster.rechnerischCent, 1220000);
      expect(erster.gemischtCent, 1220000);
      expect(erster.lautBankCent, isNull);
      expect(namen(erster.ohneLautBank), ['Giro', 'Haushaltskonto', 'Visa', 'Tagesgeld']);
    });

    test('die Kreditkarte steht mit ihrem negativen Stand in der Summe', () {
      final summe = kontensummeAm(
        tag(2026, 12, 31),
        [
          konto(1, 'Giro', anfang: anfang(1000.00, ab2027)),
          konto(3, 'Visa', anfang: anfang(-1200.00, ab2027)),
        ],
        {},
        {},
      );
      expect(summe.rechnerischCent, -20000);
      expect(summe.lautBankCent, -20000);
      expect(summe.gemischt, -200.00);
    });

    test('Abgleich am 31.12. weicht ab: rechnerisch 12.240, gemischt und laut Bank 12.200', () {
      final ab2026 = tag(2026, 1, 1);
      final ende = tag(2026, 12, 31);
      final konten = [
        konto(1, 'Giro', anfang: anfang(1000.00, ab2026)),
        konto(2, 'Haushaltskonto', anfang: anfang(400.00, ab2026)),
        konto(3, 'Visa', anfang: anfang(-250.00, ab2026)),
        konto(4, 'Tagesgeld', anfang: anfang(9700.00, ab2026)),
      ];
      final bewegungen = {
        1: [
          buchung(1, tag(2026, 3, 15), 3000.00),
          buchung(2, tag(2026, 6, 20), -1960.00),
          // Nach dem Tag zählt nichts mehr.
          buchung(3, tag(2027, 1, 2), -500.00),
        ],
        2: [buchung(4, tag(2026, 5, 2), 100.00)],
        3: [buchung(5, tag(2026, 7, 8), -50.00)],
        4: [buchung(6, tag(2026, 9, 1), 300.00)],
      };
      final abgleiche = {
        // Laut Bank fehlt im Haushaltsbuch eine Gebühr über 40,00 €.
        1: [abgleich(1, ende, 2000.00), abgleich(5, tag(2027, 1, 31), 1500.00)],
        2: [abgleich(2, ende, 500.00)],
        3: [abgleich(3, ende, -300.00)],
        4: [abgleich(4, ende, 10000.00)],
      };
      final summe = kontensummeAm(ende, konten, bewegungen, abgleiche);
      expect([for (final k in summe.zaehlt) k.rechnerischCent], [204000, 50000, -30000, 1000000]);
      expect(summe.rechnerischCent, 1224000);
      expect(summe.lautBankCent, 1220000);
      expect(summe.gemischtCent, 1220000);
      expect(summe.rechnerisch, 12240.00);

      // Mit dem übernommenen Anfangssaldo gibt es nichts zu melden.
      final gleich = anfangssaldoVergleich(
        anfangssaldo: 12200.00,
        summe: summe,
        stichtag: tag(2027, 2, 10),
      );
      expect(gleich, isA<AnfangssaldoGleich>());
      gleich as AnfangssaldoGleich;
      expect(gleich.summeCent, 1220000);
      expect(gleich.lautBank, isTrue);

      // Verglichen wird die gemischte, nicht die rechnerische Summe.
      final rechnerisch = anfangssaldoVergleich(
        anfangssaldo: 12240.00,
        summe: summe,
        stichtag: tag(2027, 2, 10),
      );
      expect(rechnerisch, isA<AnfangssaldoWeichtAb>());
      expect((rechnerisch as AnfangssaldoWeichtAb).abweichungCent, -4000);
    });

    test('Jahresende 2027 laut Bank 31.100; ohne Abgleich der Visa gemischt 31.080', () {
      final ende = tag(2027, 12, 31);
      final bewegungen = {
        1: [buchung(1, tag(2027, 4, 1), 15250.00)],
        2: [buchung(2, tag(2027, 4, 1), 100.00)],
        3: [buchung(3, tag(2027, 4, 1), -50.00)],
        4: [buchung(4, tag(2027, 4, 1), 3600.00)],
      };
      final abgleiche = {
        1: [abgleich(1, ende, 17250.00)],
        2: [abgleich(2, ende, 600.00)],
        3: [abgleich(3, ende, -350.00)],
        4: [abgleich(4, ende, 13600.00)],
      };
      final summe = kontensummeAm(ende, haushalt, bewegungen, abgleiche);
      expect(summe.lautBankCent, 3110000);
      expect(summe.rechnerischCent, 3110000);
      expect(summe.gemischtCent, 3110000);

      // Die Variante: Die Visa hat keinen Abgleich und steht rechnerisch bei
      // −370, das Giro rechnerisch bei 17.290.
      final variante = kontensummeAm(
        ende,
        haushalt,
        {
          ...bewegungen,
          1: [buchung(1, tag(2027, 4, 1), 15290.00)],
          3: [buchung(3, tag(2027, 4, 1), -70.00)],
        },
        {...abgleiche, 3: const []},
      );
      expect(variante.rechnerischCent, 3112000);
      expect(variante.gemischtCent, 3108000);
      expect(variante.gemischt, 31080.00);
      expect(variante.lautBankCent, isNull);
      expect(variante.lautBank, isNull);
      expect(namen(variante.ohneLautBank), ['Visa']);

      // Als Summe vor einem Planjahr: nach dem 31.12. wird verglichen, mit der
      // Visa rechnerisch; am 31.12. selbst steht die Summe noch nicht fest.
      final danach = anfangssaldoVergleich(
        anfangssaldo: 31080.00,
        summe: variante,
        stichtag: tag(2028, 1, 8),
      );
      expect(danach, isA<AnfangssaldoGleich>());
      danach as AnfangssaldoGleich;
      expect(danach.lautBank, isFalse);
      expect(namen(danach.rechnerischeKonten), ['Visa']);
      expect(
        anfangssaldoVergleich(anfangssaldo: 31080.00, summe: variante, stichtag: ende),
        isA<KeinVergleich>(),
      );
      expect(
        anfangssaldoVergleich(anfangssaldo: 31080.00, summe: variante, stichtag: tag(2027, 12, 20)),
        isA<KeinVergleich>(),
      );
    });

    test('ein Konto ohne Anfangsstand sperrt jede Summe', () {
      final konten = [
        konto(1, 'Giro', anfang: anfang(2000.00, ab2027)),
        konto(4, 'Tagesgeld'),
      ];
      final summe = kontensummeAm(tag(2026, 12, 31), konten, {}, {});
      expect(gezaehlt(summe), ['Giro']);
      expect(namen(summe.ohneStand), ['Tagesgeld']);
      expect(summe.rechnerischCent, isNull);
      expect(summe.lautBankCent, isNull);
      expect(summe.gemischtCent, isNull);

      for (final stichtag in [tag(2026, 12, 15), tag(2027, 2, 10)]) {
        final vergleich =
            anfangssaldoVergleich(anfangssaldo: 2000.00, summe: summe, stichtag: stichtag);
        expect(vergleich, isA<FehlendeAnfangsstaende>(), reason: '$stichtag');
        expect(namen((vergleich as FehlendeAnfangsstaende).konten), ['Tagesgeld']);
      }
    });

    test('ein Konto, das später beginnt, fehlt in der Summe und wird genannt', () {
      final konten = [
        konto(1, 'Giro', anfang: anfang(2000.00, ab2027)),
        konto(4, 'Tagesgeld', anfang: anfang(10000.00, tag(2027, 1, 2))),
      ];
      final summe = kontensummeAm(tag(2026, 12, 31), konten, {}, {});
      expect(gezaehlt(summe), ['Giro']);
      expect(summe.beginntSpaeter, [(id: 4, name: 'Tagesgeld', am: tag(2027, 1, 2))]);
      expect(summe.lautBankCent, 200000);
      expect(summe.gemischtCent, 200000);

      final gleich =
          anfangssaldoVergleich(anfangssaldo: 2000.00, summe: summe, stichtag: tag(2027, 2, 10));
      expect(gleich, isA<AnfangssaldoGleich>());
      expect(
        (gleich as AnfangssaldoGleich).beginnenSpaeter,
        [(id: 4, name: 'Tagesgeld', am: tag(2027, 1, 2))],
      );
      final ab =
          anfangssaldoVergleich(anfangssaldo: 12000.00, summe: summe, stichtag: tag(2027, 2, 10));
      expect(ab, isA<AnfangssaldoWeichtAb>());
      ab as AnfangssaldoWeichtAb;
      expect(ab.abweichungCent, -1000000);
      expect(ab.beginnenSpaeter.single.name, 'Tagesgeld');
    });

    test('Bewegungen und Abgleiche nach dem Tag zählen nicht; fehlt ein Konto, hat es keine', () {
      final konten = [
        konto(1, 'Giro', anfang: anfang(1000.00, tag(2026, 7, 1))),
        konto(2, 'Haushaltskonto', anfang: anfang(300.00, tag(2026, 7, 1))),
      ];
      final summe = kontensummeAm(
        DateTime.utc(2026, 12, 31, 18),
        konten,
        {
          1: [
            buchung(1, tag(2026, 12, 31), 50.00),
            buchung(2, tag(2027, 1, 1), 70.00),
          ],
        },
        {
          1: [abgleich(1, tag(2027, 1, 1), 1120.00)],
        },
      );
      expect(summe.tag, tag(2026, 12, 31));
      expect([for (final k in summe.zaehlt) k.rechnerischCent], [105000, 30000]);
      expect(summe.lautBankCent, isNull);
      expect(namen(summe.ohneLautBank), ['Giro', 'Haushaltskonto']);
    });

    test('summiert wird in Cent, damit keine Rundungsreste entstehen', () {
      final konten = [
        konto(1, 'A', anfang: anfang(0.10, ab2027)),
        konto(2, 'B', anfang: anfang(0.20, ab2027)),
        konto(3, 'C', anfang: anfang(0.40, ab2027)),
      ];
      final summe = kontensummeAm(tag(2026, 12, 31), konten, {}, {});
      expect(summe.rechnerischCent, 70);
      expect(summe.rechnerisch, 0.7);
      expect(summe.lautBank, 0.7);
      expect(summe.gemischt, 0.7);
    });
  });

  group('Geschlossene Konten in der Summe', () {
    // Ein Giro und eine Kreditkarte, die am 30.06.2026 geschlossen wurde.
    final ab2026 = tag(2026, 1, 1);
    final geschlossen = tag(2026, 6, 30);
    final konten = [
      konto(1, 'Giro', anfang: anfang(2000.00, ab2026)),
      konto(3, 'Visa alt', anfang: anfang(-84.10, ab2026), geschlossenAm: geschlossen),
    ];
    final abgleiche = {
      1: [
        abgleich(1, tag(2026, 6, 29), 2000.00),
        abgleich(2, geschlossen, 2000.00),
        abgleich(3, tag(2026, 12, 31), 2000.00),
      ],
    };
    final ausgeglichen = {
      3: [buchung(1, tag(2026, 2, 10), -15.90), buchung(2, tag(2026, 3, 25), 100.00)],
    };
    // Ohne die volle Gutschrift bleibt ein Rest von −12,90 €.
    final mitRest = {
      3: [buchung(1, tag(2026, 2, 10), -15.90), buchung(2, tag(2026, 3, 25), 87.10)],
    };

    test('rechnerisch 0: es zählt mit 0 laut Bank, die Summe ist vollständig', () {
      final summe = kontensummeAm(tag(2026, 12, 31), konten, ausgeglichen, abgleiche);
      expect(gezaehlt(summe), ['Giro', 'Visa alt']);
      expect(summe.zaehlt.last.lautBankCent, 0);
      expect(summe.lautBankCent, 200000);
      expect(summe.rechnerischCent, 200000);
      expect(summe.geschlossenMitStand, isEmpty);
    });

    test('mit Rest: kein Stand laut Bank, das Konto wird gemeldet', () {
      final summe = kontensummeAm(tag(2026, 12, 31), konten, mitRest, abgleiche);
      expect(summe.zaehlt.last.rechnerischCent, -1290);
      expect(summe.zaehlt.last.lautBankCent, isNull);
      expect(summe.lautBankCent, isNull);
      expect(summe.rechnerischCent, 198710);
      expect(summe.gemischtCent, 198710);
      expect(namen(summe.ohneLautBank), ['Visa alt']);
      expect(summe.geschlossenMitStand, [
        (id: 3, name: 'Visa alt', geschlossenAm: geschlossen, rechnerischCent: -1290),
      ]);
    });

    test('gemeldet wird ab dem Schließtag, nicht am Tag davor', () {
      final davor = kontensummeAm(tag(2026, 6, 29), konten, mitRest, abgleiche);
      expect(davor.geschlossenMitStand, isEmpty);
      expect(namen(davor.ohneLautBank), ['Visa alt']);

      final amTag = kontensummeAm(geschlossen, konten, mitRest, abgleiche);
      expect([for (final k in amTag.geschlossenMitStand) k.name], ['Visa alt']);
      final ausgeglichenAmTag = kontensummeAm(geschlossen, konten, ausgeglichen, abgleiche);
      expect(ausgeglichenAmTag.lautBankCent, 200000);
    });

    test('ein geschlossenes Konto ohne Anfangsstand steht ohne Stand', () {
      final summe = kontensummeAm(
        tag(2026, 12, 31),
        [konten.first, konto(5, 'Altes Sparbuch', geschlossenAm: tag(2026, 3, 31))],
        {},
        abgleiche,
      );
      expect(namen(summe.ohneStand), ['Altes Sparbuch']);
      expect(summe.rechnerischCent, isNull);
      expect(summe.gemischtCent, isNull);
      expect(summe.geschlossenMitStand, isEmpty);
    });
  });

  group('Vergleich mit dem Anfangssaldo', () {
    test('die Summe laut Bank weicht vom alten Anfangssaldo ab', () {
      final summe = kontensummeAm(tag(2026, 12, 31), haushalt, {}, {});
      final vergleich =
          anfangssaldoVergleich(anfangssaldo: 2000.00, summe: summe, stichtag: tag(2027, 2, 10));
      expect(vergleich, isA<AnfangssaldoWeichtAb>());
      vergleich as AnfangssaldoWeichtAb;
      expect(vergleich.summeCent, 1220000);
      expect(vergleich.summe, 12200.00);
      expect(vergleich.lautBank, isTrue);
      expect(vergleich.rechnerischeKonten, isEmpty);
      expect(vergleich.beginnenSpaeter, isEmpty);
      expect(vergleich.abweichungCent, 1020000);

      // Laut Bank vollständig: Der Vergleich gilt auch vor dem Jahresende.
      expect(
        anfangssaldoVergleich(anfangssaldo: 2000.00, summe: summe, stichtag: tag(2026, 12, 15)),
        isA<AnfangssaldoWeichtAb>(),
      );
    });

    test('ohne Stand laut Bank wird erst nach dem 31.12. verglichen', () {
      final summe = kontensummeAm(
        tag(2026, 12, 31),
        [konto(1, 'Giro', anfang: anfang(1000.00, tag(2026, 7, 1)))],
        {
          1: [buchung(1, tag(2026, 8, 15), 250.00)],
        },
        {},
      );
      expect(summe.rechnerischCent, 125000);
      expect(summe.lautBankCent, isNull);
      for (final stichtag in [tag(2026, 12, 15), tag(2026, 12, 31)]) {
        expect(
          anfangssaldoVergleich(anfangssaldo: 1000.00, summe: summe, stichtag: stichtag),
          isA<KeinVergleich>(),
          reason: '$stichtag',
        );
      }
      final vergleich =
          anfangssaldoVergleich(anfangssaldo: 1000.00, summe: summe, stichtag: tag(2027, 1, 1));
      expect(vergleich, isA<AnfangssaldoWeichtAb>());
      vergleich as AnfangssaldoWeichtAb;
      expect(vergleich.abweichungCent, 25000);
      expect(namen(vergleich.rechnerischeKonten), ['Giro']);
      expect(vergleich.lautBank, isFalse);
    });

    test('vor dem Stichtag liegt der Tag erst, wenn er ganz vorbei ist', () {
      final summe = kontensummeAm(tag(2026, 12, 31), haushalt, {}, {});
      expect(summe.vorStichtag(tag(2026, 12, 30)), isFalse);
      expect(summe.vorStichtag(tag(2026, 12, 31)), isFalse);
      expect(summe.vorStichtag(DateTime.utc(2026, 12, 31, 23, 59)), isFalse);
      expect(summe.vorStichtag(tag(2027, 1, 1)), isTrue);
    });

    test('eine Abweichung gilt ab einem Cent', () {
      final summe = kontensummeAm(tag(2026, 12, 31), haushalt, {}, {});
      final knapp =
          anfangssaldoVergleich(anfangssaldo: 12199.99, summe: summe, stichtag: tag(2027, 2, 10));
      expect(knapp, isA<AnfangssaldoWeichtAb>());
      expect((knapp as AnfangssaldoWeichtAb).abweichungCent, 1);
      expect(
        anfangssaldoVergleich(anfangssaldo: 12200.004, summe: summe, stichtag: tag(2027, 2, 10)),
        isA<AnfangssaldoGleich>(),
      );
    });
  });
}
