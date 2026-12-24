import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Kontobewegung buchung(int id, DateTime datum, double betrag) =>
    (id: id, zahlung: false, datum: datum, betrag: betrag);

Kontobewegung zahlung(int id, DateTime datum, double betrag) =>
    (id: id, zahlung: true, datum: datum, betrag: betrag);

Kontoabgleich abgleich(int id, DateTime datum, double kontostand) =>
    (id: id, datum: datum, kontostand: kontostand);

Kontoanfang anfang(double stand, DateTime am) => (stand: stand, am: am);

/// Das Girokonto des Beispielhaushalts: drei Bewegungen vor dem Anfangsdatum
/// (aus der Zeit vor den Konten), dann zwei Sammelbuchungen und der November.
final giroAnfang = anfang(2350.00, tag(2026, 1, 1));
final giro = <Kontobewegung>[
  zahlung(1, tag(2025, 12, 5), -1150.00),
  buchung(1, tag(2025, 12, 15), 3250.00),
  buchung(2, tag(2025, 12, 20), -80.00),
  buchung(3, tag(2026, 8, 31), 568.30),
  buchung(4, tag(2026, 10, 31), -116.85),
  buchung(5, tag(2026, 11, 2), 3250.00),
  buchung(6, tag(2026, 11, 2), -400.00),
  buchung(7, tag(2026, 11, 3), -300.00),
  zahlung(2, tag(2026, 11, 3), -95.00),
  zahlung(3, tag(2026, 11, 5), -1150.00),
  zahlung(4, tag(2026, 11, 5), -310.00),
  buchung(8, tag(2026, 11, 14), -297.15),
  zahlung(5, tag(2026, 11, 18), -14.90),
];
final giroAbgleiche = [
  abgleich(1, tag(2026, 8, 31), 2918.30),
  abgleich(2, tag(2026, 10, 31), 2782.95),
];

/// Die alte Kreditkarte des Beispielhaushalts.
final karteAnfang = anfang(-84.10, tag(2025, 12, 1));
final karte = <Kontobewegung>[
  buchung(20, tag(2025, 12, 15), -12.30),
  buchung(21, tag(2026, 1, 12), 96.40),
  buchung(22, tag(2026, 3, 20), -12.90),
  buchung(23, tag(2026, 4, 3), 12.90),
];

void main() {
  test('gültig ist ein Betrag nur, wenn er sich in Cent ausdrücken lässt', () {
    for (final betrag in [0.0, -0.01, 380.05, -1e300]) {
      expect(istGueltigerBetrag(betrag), isTrue, reason: '$betrag');
    }
    // 1e308 ist selbst noch endlich, in Cent aber nicht mehr.
    for (final betrag in [double.nan, double.infinity, double.negativeInfinity, 1e308, -1e308]) {
      expect(istGueltigerBetrag(betrag), isFalse, reason: '$betrag');
    }
  });

  test('der Unterschied zweier Beträge stimmt auf den Cent, auch bei sehr großen', () {
    expect(unterschiedAufCent(790, 812.4), -22.4);
    expect(unterschiedAufCent(0.3, 0.1), 0.2);
    // Erst runden, dann abziehen: 0,01 minus 0,00 und nicht 0,002.
    expect(unterschiedAufCent(0.006, 0.004), 0.01);
    for (final (a, b) in [(812.4, 812.4), (0.001, 0.0), (-0.001, 0.0), (0.0, 0.001)]) {
      final gleich = unterschiedAufCent(a, b);
      expect((gleich, gleich.isNegative), (0, false), reason: '$a und $b');
    }
    expect(unterschiedAufCent(1e17, 1e16), 9e16);
    expect(unterschiedAufCent(-1e17, 1e17), -2e17);
  });

  group('Kontostand an einem Tag', () {
    final ersterMaerz = anfang(100.00, tag(2026, 3, 1));
    final bewegungen = [
      buchung(1, tag(2026, 2, 28), -50.00),
      buchung(2, tag(2026, 3, 1), 20.10),
      zahlung(3, tag(2026, 3, 5), -0.30),
    ];

    test('ohne Anfang gibt es keinen Stand; ab dem Vortag des Anfangs zählt er', () {
      expect(kontostandAm(null, bewegungen, tag(2026, 3, 5)), isNull);
      expect(kontostandAm(ersterMaerz, bewegungen, tag(2026, 2, 27)), isNull);
      expect(kontostandAm(ersterMaerz, bewegungen, tag(2026, 2, 28)), 100.00);
      expect(kontostandAm(ersterMaerz, bewegungen, tag(2026, 3, 4)), 120.10);
      expect(kontostandAm(ersterMaerz, bewegungen, tag(2026, 3, 5)), 119.80);
      // Die Reihenfolge der Bewegungen spielt keine Rolle.
      expect(kontostandAm(ersterMaerz, bewegungen.reversed, tag(2026, 3, 5)), 119.80);
    });

    test('summiert in ganzen Cent', () {
      final stand = kontostandAm(
        anfang(0.10, tag(2026, 1, 1)),
        [buchung(1, tag(2026, 1, 2), 0.20), buchung(2, tag(2026, 1, 3), -0.30)],
        tag(2026, 1, 3),
      );
      expect(stand, 0.0);
      expect(centVon(stand!), 0);
    });

    test('das Girokonto des Beispielhaushalts', () {
      expect(kontostandAm(giroAnfang, giro, tag(2025, 12, 31)), 2350.00);
      expect(kontostandAm(giroAnfang, giro, tag(2025, 12, 30)), isNull);
      expect(kontostandAm(giroAnfang, giro, tag(2026, 8, 31)), closeTo(2918.30, 0.001));
      expect(kontostandAm(giroAnfang, giro, tag(2026, 10, 31)), closeTo(2801.45, 0.001));
      expect(kontostandAm(giroAnfang, giro, tag(2026, 11, 15)), closeTo(3499.30, 0.001));
      expect(kontostandAm(giroAnfang, giro, tag(2026, 11, 20)), closeTo(3484.40, 0.001));
      // Ein Tag mit Uhrzeit gilt als ganzer Tag.
      expect(
        kontostandAm(giroAnfang, giro, DateTime(2026, 11, 20, 23, 59)),
        closeTo(3484.40, 0.001),
      );
    });
  });

  test('der Verlauf zählt die Bewegungen davor und ordnet Buchungen vor Zahlungen', () {
    final bewegungen = [
      zahlung(4, tag(2026, 3, 5), -0.30),
      buchung(9, tag(2026, 3, 5), 20.10),
      buchung(2, tag(2026, 2, 28), -50.00),
      buchung(1, tag(2026, 2, 10), -5.00),
      zahlung(1, tag(2026, 3, 5), -1.00),
    ];
    final verlauf = kontoverlauf(anfang(100.00, tag(2026, 3, 1)), bewegungen);
    expect(verlauf.davor, 2);
    expect(verlauf.ersteDavor, tag(2026, 2, 10));
    expect([for (final z in verlauf.zeilen) (z.bewegung.zahlung, z.bewegung.id)], [
      (false, 9),
      (true, 1),
      (true, 4),
    ]);
    expect([for (final z in verlauf.zeilen) z.stand], [120.10, 119.10, 118.80]);

    final ohneAnfang = kontoverlauf(null, bewegungen);
    expect(ohneAnfang.davor, 0);
    expect(ohneAnfang.ersteDavor, isNull);
    expect(ohneAnfang.zeilen, hasLength(5));
    expect(ohneAnfang.zeilen.first.bewegung.id, 1);
    expect(ohneAnfang.zeilen.every((z) => z.stand == null), isTrue);

    final giroVerlauf = kontoverlauf(giroAnfang, giro);
    expect(giroVerlauf.davor, 3);
    expect(giroVerlauf.ersteDavor, tag(2025, 12, 5));
    expect(giroVerlauf.zeilen.last.stand, closeTo(3484.40, 0.001));
  });

  group('abgestimmt bis', () {
    test('der letzte stimmende Abgleich, sonst der Vortag des Anfangs', () {
      expect(abgestimmtBis(giroAnfang, giro, giroAbgleiche), tag(2026, 8, 31));
      // Eine Kreditkarte ohne Abgleich ist bis zum Vortag ihres Anfangs abgestimmt.
      expect(abgestimmtBis(anfang(-212.40, tag(2026, 1, 1)), const [], const []),
          tag(2025, 12, 31));
      expect(abgestimmtBis(null, giro, giroAbgleiche), isNull);

      // Bank 2.400 / 2.150 / 2.870, gerechnet 2.400 / 2.150 / 2.900.
      final bewegungen = [
        buchung(1, tag(2026, 1, 15), 400.00),
        buchung(2, tag(2026, 2, 15), -250.00),
        buchung(3, tag(2026, 3, 15), 750.00),
      ];
      final abgleiche = [
        abgleich(3, tag(2026, 3, 31), 2870.00),
        abgleich(1, tag(2026, 1, 31), 2400.00),
        abgleich(2, tag(2026, 2, 28), 2150.00),
      ];
      expect(abgestimmtBis(anfang(2000.00, tag(2026, 1, 1)), bewegungen, abgleiche),
          tag(2026, 2, 28));
    });

    test('die Folge endet beim ersten abweichenden Abgleich', () {
      final abgleiche = [
        abgleich(1, tag(2026, 8, 31), 2918.30),
        abgleich(2, tag(2026, 10, 31), 2782.95),
        abgleich(3, tag(2026, 11, 15), 3499.30),
      ];
      expect(
        abweichungCent(giroAnfang, giro, abgleiche.last),
        0,
        reason: 'der späte Abgleich stimmt für sich',
      );
      expect(abgestimmtBis(giroAnfang, giro, abgleiche), tag(2026, 8, 31));
      expect(
        abgestimmtBis(giroAnfang, giro, [abgleich(2, tag(2026, 10, 31), 2782.95)]),
        tag(2025, 12, 31),
      );
    });

    test('verglichen wird in ganzen Cent', () {
      final null0 = anfang(0.00, tag(2026, 1, 1));
      expect(abweichungCent(null0, const [], abgleich(1, tag(2026, 1, 2), 0.004)), 0);
      expect(abweichungCent(null0, const [], abgleich(1, tag(2026, 1, 2), 0.005)), 1);
      expect(abgestimmtBis(null0, const [], [abgleich(1, tag(2026, 1, 2), 0.004)]),
          tag(2026, 1, 2));
      expect(abgestimmtBis(null0, const [], [abgleich(1, tag(2026, 1, 2), 0.005)]),
          tag(2025, 12, 31));
    });

    test('ein Abgleich am Vortag des Anfangs und davor wird nicht verglichen', () {
      expect(abweichungCent(giroAnfang, giro, abgleich(1, tag(2025, 12, 31), 2350.00)), isNull);
      expect(abweichungCent(giroAnfang, giro, abgleich(1, tag(2025, 12, 15), 2410.00)), isNull);
      expect(abweichungCent(null, giro, abgleich(1, tag(2026, 8, 31), 2918.30)), isNull);
      expect(abweichungCent(giroAnfang, giro, abgleich(1, tag(2026, 1, 1), 2350.00)), 0);
      // Er zählt auch nicht für „abgestimmt bis“.
      expect(
        abgestimmtBis(giroAnfang, giro, [abgleich(1, tag(2025, 12, 31), 2350.00)]),
        tag(2025, 12, 31),
      );
    });
  });

  test('gleiche Abweichung nur bei mindestens zwei Abgleichen mit demselben Betrag', () {
    final beideAb = [
      abgleich(1, tag(2026, 8, 31), 2899.80),
      abgleich(2, tag(2026, 10, 31), 2782.95),
    ];
    expect(gleicheAbweichung(giroAnfang, giro, beideAb), -1850);
    expect(gleicheAbweichung(giroAnfang, giro, giroAbgleiche), isNull);
    expect(gleicheAbweichung(giroAnfang, giro, [beideAb.first]), isNull);
    expect(
      gleicheAbweichung(giroAnfang, giro, [
        abgleich(1, tag(2026, 8, 31), 2918.80),
        abgleich(2, tag(2026, 10, 31), 2801.85),
      ]),
      isNull,
      reason: '+50 und +40 Cent',
    );
    expect(gleicheAbweichung(null, giro, beideAb), isNull);
    // Abgleiche vor dem Anfang zählen nicht mit.
    expect(
      gleicheAbweichung(giroAnfang, giro, [abgleich(3, tag(2025, 12, 15), 2410.00), ...beideAb]),
      -1850,
    );
    expect(
      gleicheAbweichung(giroAnfang, giro, [
        abgleich(1, tag(2026, 8, 31), 2918.30),
        abgleich(2, tag(2026, 10, 31), 2801.45),
      ]),
      isNull,
      reason: 'alle stimmen',
    );
  });

  group('Folge einer Änderung des Anfangs', () {
    test('ein anderer Anfangsstand am selben Tag', () {
      final folge = anfangsstandFolge(
        alt: giroAnfang,
        neu: anfang(2331.50, tag(2026, 1, 1)),
        bewegungen: giro,
        abgleiche: giroAbgleiche,
        stichtag: tag(2026, 11, 20),
      );
      expect(folge, isNotNull);
      expect(folge!.ab, tag(2026, 1, 1));
      expect(folge.aenderungCent, -1850);
      expect(folge.stimmen, 1);
      expect(folge.vergleichbar, 2);
      expect(folge.vorAnfang, 0);

      expect(
        anfangsstandFolge(
          alt: giroAnfang,
          neu: anfang(2350.004, DateTime(2026, 1, 1, 12)),
          bewegungen: giro,
          abgleiche: giroAbgleiche,
          stichtag: tag(2026, 11, 20),
        ),
        isNull,
      );
    });

    test('ein späteres Anfangsdatum lässt Abgleiche vor den Anfang fallen', () {
      final september = anfangsstandFolge(
        alt: giroAnfang,
        neu: anfang(2350.00, tag(2026, 9, 1)),
        bewegungen: giro,
        abgleiche: giroAbgleiche,
        stichtag: tag(2026, 11, 20),
      )!;
      expect(september.ab, tag(2026, 1, 1));
      expect(september.aenderungCent, -56830);
      expect(september.vorAnfang, 1);
      expect(september.vergleichbar, 1);
      expect(september.stimmen, 0);

      final november = anfangsstandFolge(
        alt: giroAnfang,
        neu: anfang(2350.00, tag(2026, 11, 1)),
        bewegungen: giro,
        abgleiche: giroAbgleiche,
        stichtag: tag(2026, 11, 20),
      )!;
      expect(november.vorAnfang, 2);
      expect(november.vergleichbar, 0);
      expect(november.stimmen, 0);
    });

    test('vor dem späteren Anfangsdatum gilt die Änderung an diesem', () {
      // Stichtag vor dem neuen Anfangsdatum: verglichen wird am neuen Anfangstag.
      final folge = anfangsstandFolge(
        alt: anfang(100.00, tag(2026, 1, 1)),
        neu: anfang(150.00, tag(2026, 12, 1)),
        bewegungen: [buchung(1, tag(2026, 6, 1), -30.00), buchung(2, tag(2026, 12, 1), 5.00)],
        abgleiche: const [],
        stichtag: tag(2026, 11, 20),
      )!;
      expect(folge.ab, tag(2026, 1, 1));
      // neu 150 + 5 = 155, alt 100 − 30 + 5 = 75
      expect(folge.aenderungCent, 8000);
      expect(folge.vergleichbar, 0);
      expect(folge.vorAnfang, 0);
    });
  });

  group('Zeilen eines Kalenderjahrs', () {
    test('die alte Kreditkarte in drei Jahren', () {
      final abgleiche = [abgleich(1, tag(2026, 3, 20), -12.90)];
      final jahr2026 = kontojahr(karteAnfang, karte, abgleiche, 2026);
      expect(jahr2026, hasLength(5));
      final start = jahr2026.first as Startzeile;
      expect(start.datum, tag(2026, 1, 1));
      expect(start.stand, closeTo(-96.40, 0.001));
      expect(start.anfangsstand, isFalse);
      final b1 = jahr2026[1] as Bewegungszeile;
      expect(b1.bewegung.id, 21);
      expect(b1.stand, closeTo(0.00, 0.001));
      final b2 = jahr2026[2] as Bewegungszeile;
      expect(b2.bewegung.id, 22);
      expect(b2.stand, closeTo(-12.90, 0.001));
      // Der Abgleich steht nach den Bewegungen seines Tags.
      final a = jahr2026[3] as Abgleichzeile;
      expect(a.abgleich.id, 1);
      expect(a.rechnerisch, closeTo(-12.90, 0.001));
      expect(a.abweichungCent, 0);
      final b3 = jahr2026[4] as Bewegungszeile;
      expect(b3.bewegung.id, 23);
      expect(b3.stand, closeTo(0.00, 0.001));

      final jahr2025 = kontojahr(karteAnfang, karte, abgleiche, 2025);
      expect(jahr2025, hasLength(2));
      final start2025 = jahr2025.first as Startzeile;
      expect(start2025.datum, tag(2025, 12, 1));
      expect(start2025.stand, -84.10);
      expect(start2025.anfangsstand, isTrue);
      final b2025 = jahr2025[1] as Bewegungszeile;
      expect(b2025.bewegung.id, 20);
      expect(b2025.stand, closeTo(-96.40, 0.001));

      expect(kontojahr(karteAnfang, karte, abgleiche, 2024), isEmpty);
    });

    test('Grenzfälle: Anfang am 1. Januar, Jahre davor, Abgleich vor dem Anfang, ohne Anfang',
        () {
      // Anfang am 1. Januar: die Startzeile ist der Anfangsstand, nicht der 31.12.
      final jahr2026 = kontojahr(giroAnfang, giro, giroAbgleiche, 2026);
      final start = jahr2026.first as Startzeile;
      expect(start.anfangsstand, isTrue);
      expect(start.datum, tag(2026, 1, 1));
      expect(start.stand, 2350.00);
      expect(jahr2026.whereType<Bewegungszeile>(), hasLength(10));
      expect(jahr2026.whereType<Abgleichzeile>().map((a) => a.abweichungCent), [0, -1850]);

      // Ein Jahr ganz vor dem Anfang: nur seine Abgleiche, ohne Vergleich.
      final dezember = abgleich(7, tag(2025, 12, 15), 2410.00);
      final jahr2025 = kontojahr(giroAnfang, giro, [...giroAbgleiche, dezember], 2025);
      expect(jahr2025, hasLength(1));
      final vorher = jahr2025.single as Abgleichzeile;
      expect(vorher.abgleich.id, 7);
      expect(vorher.rechnerisch, isNull);
      expect(vorher.abweichungCent, isNull);
      expect(kontojahr(giroAnfang, giro, giroAbgleiche, 2025), isEmpty);

      // Anfang im Juni, Abgleich im März desselben Jahres: davor, ohne Vergleich.
      final juni = anfang(500.00, tag(2026, 6, 15));
      final zeilen = kontojahr(
        juni,
        [buchung(1, tag(2026, 2, 1), -20.00), buchung(2, tag(2026, 7, 1), 10.00)],
        [abgleich(1, tag(2026, 3, 10), 480.00), abgleich(2, tag(2026, 6, 14), 500.00)],
        2026,
      );
      expect(zeilen, hasLength(4));
      expect((zeilen[0] as Abgleichzeile).abweichungCent, isNull);
      expect((zeilen[0] as Abgleichzeile).abgleich.id, 1);
      // Auch der Vortag des Anfangs steht ohne Vergleich vor der Startzeile.
      expect((zeilen[1] as Abgleichzeile).abgleich.id, 2);
      expect((zeilen[1] as Abgleichzeile).rechnerisch, isNull);
      expect((zeilen[2] as Startzeile).datum, tag(2026, 6, 15));
      expect((zeilen[3] as Bewegungszeile).stand, closeTo(510.00, 0.001));

      // Ohne Anfang: alle Zeilen des Jahres nach Datum, keine Startzeile, keine Werte.
      final ohne = kontojahr(null, giro, giroAbgleiche, 2026);
      expect(ohne.whereType<Startzeile>(), isEmpty);
      expect(ohne, hasLength(12));
      expect(ohne.whereType<Bewegungszeile>().every((z) => z.stand == null), isTrue);
      for (final z in ohne.whereType<Abgleichzeile>()) {
        expect(z.rechnerisch, isNull);
        expect(z.abweichungCent, isNull);
      }
      expect((ohne.first as Bewegungszeile).bewegung.id, 3);
      expect((ohne[1] as Abgleichzeile).abgleich.id, 1);
      expect(kontojahr(null, giro, giroAbgleiche, 2025), hasLength(3));
    });
  });
}
