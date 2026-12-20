import 'package:finanzplanung/domain/konten/kontostand.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime tag(int j, int m, int t) => DateTime.utc(j, m, t);

Kontobewegung buchung(int id, DateTime datum, double betrag) =>
    (id: id, zahlung: false, datum: datum, betrag: betrag);

Kontoabgleich abgleich(int id, DateTime datum, double kontostand) =>
    (id: id, datum: datum, kontostand: kontostand);

Kontoanfang anfang(double stand, DateTime am) => (stand: stand, am: am);

void main() {
  // Ein Tagesgeld, das am 01.03.2026 mit 1.000,00 € beginnt.
  final tagesgeld = anfang(1000.00, tag(2026, 3, 1));

  group('Zustand eines Kontos am Ende eines Tags', () {
    test('ohne Anfangsstand steht das Konto ohne Stand, an jedem Tag', () {
      expect(kontozustandAm(null, tag(2026, 2, 27)), Kontozustand.ohneStand);
      expect(kontozustandAm(null, tag(2026, 12, 31)), Kontozustand.ohneStand);
    });

    test('es zählt ab dem Vortag des Anfangsdatums, davor beginnt es später', () {
      expect(kontozustandAm(tagesgeld, tag(2026, 1, 31)), Kontozustand.beginntSpaeter);
      expect(kontozustandAm(tagesgeld, tag(2026, 2, 27)), Kontozustand.beginntSpaeter);
      expect(kontozustandAm(tagesgeld, tag(2026, 2, 28)), Kontozustand.zaehlt);
      expect(kontozustandAm(tagesgeld, tag(2026, 3, 1)), Kontozustand.zaehlt);
      expect(kontozustandAm(tagesgeld, tag(2027, 1, 1)), Kontozustand.zaehlt);
      // Eine Uhrzeit am Stichtag ändert den Kalendertag nicht.
      expect(
        kontozustandAm(tagesgeld, DateTime.utc(2026, 2, 27, 23, 59)),
        Kontozustand.beginntSpaeter,
      );
      expect(
        kontozustandAm((stand: 1000.00, am: DateTime.utc(2026, 3, 1, 12)), tag(2026, 2, 28)),
        Kontozustand.zaehlt,
      );
    });

    test('der Zustand stimmt mit dem rechnerischen Stand überein', () {
      for (final t in [tag(2026, 2, 27), tag(2026, 2, 28), tag(2026, 3, 1)]) {
        final zaehlt = kontozustandAm(tagesgeld, t) == Kontozustand.zaehlt;
        expect(kontostandAm(tagesgeld, const [], t) != null, zaehlt, reason: '$t');
      }
    });

    test('über den Jahreswechsel: ein Konto ab dem 01.01. zählt am 31.12. davor', () {
      final giro = anfang(2000.00, tag(2027, 1, 1));
      expect(kontozustandAm(giro, tag(2026, 12, 30)), Kontozustand.beginntSpaeter);
      expect(kontozustandAm(giro, tag(2026, 12, 31)), Kontozustand.zaehlt);
    });
  });

  group('Stand laut Bank an einem Tag', () {
    test('der Anfangsstand gilt genau am Vortag des Anfangsdatums', () {
      expect(standLautBankAm(tagesgeld, const [], tag(2026, 2, 27)), isNull);
      expect(standLautBankAm(tagesgeld, const [], tag(2026, 2, 28)), 100000);
      expect(standLautBankAm(tagesgeld, const [], tag(2026, 3, 1)), isNull);
      expect(standLautBankAm(tagesgeld, const [], tag(2026, 3, 31)), isNull);
    });

    test('Konten ab dem 01.01.: die Summe laut Bank am 31.12. davor, Kreditkarte als Minus',
        () {
      final konten = [
        anfang(2000.00, tag(2027, 1, 1)),
        anfang(500.00, tag(2027, 1, 1)),
        anfang(-300.00, tag(2027, 1, 1)),
        anfang(10000.00, tag(2027, 1, 1)),
      ];
      final staende = [
        for (final k in konten) standLautBankAm(k, const [], tag(2026, 12, 31)),
      ];
      expect(staende, [200000, 50000, -30000, 1000000]);
      expect(staende.fold<int>(0, (s, c) => s + c!), 1220000);
      // Am 01.01. selbst fehlt ohne Abgleich jeder Stand laut Bank.
      expect(standLautBankAm(konten.first, const [], tag(2027, 1, 1)), isNull);
    });

    test('ein Abgleich gilt nur an seinem Tag', () {
      final abgleiche = [abgleich(1, tag(2026, 3, 31), 1250.00)];
      expect(standLautBankAm(tagesgeld, abgleiche, tag(2026, 3, 30)), isNull);
      expect(standLautBankAm(tagesgeld, abgleiche, tag(2026, 3, 31)), 125000);
      expect(standLautBankAm(tagesgeld, abgleiche, tag(2026, 4, 1)), isNull);
      // Die Uhrzeit des Abgleichs zählt nicht.
      expect(
        standLautBankAm(
          tagesgeld,
          [abgleich(1, DateTime.utc(2026, 3, 31, 18), 1250.00)],
          tag(2026, 3, 31),
        ),
        125000,
      );
    });

    test('ohne Anfangsstand oder bei späterem Beginn gibt es keinen Stand laut Bank', () {
      final abgleiche = [abgleich(1, tag(2026, 2, 15), 980.00)];
      expect(standLautBankAm(null, abgleiche, tag(2026, 2, 15)), isNull);
      expect(standLautBankAm(tagesgeld, abgleiche, tag(2026, 2, 15)), isNull);
    });

    test('am Vortag des Anfangsdatums geht ein Abgleich dem Anfangsstand vor', () {
      expect(
        standLautBankAm(tagesgeld, [abgleich(1, tag(2026, 2, 28), 990.00)], tag(2026, 2, 28)),
        99000,
      );
    });

    test('zwei Abgleiche am selben Tag: der mit der größeren id', () {
      final abgleiche = [
        abgleich(2, tag(2026, 2, 28), 990.00),
        abgleich(3, tag(2026, 2, 28), 995.00),
      ];
      expect(standLautBankAm(tagesgeld, abgleiche, tag(2026, 2, 28)), 99500);
      expect(standLautBankAm(tagesgeld, abgleiche.reversed, tag(2026, 2, 28)), 99500);
    });
  });

  group('Stand laut Bank eines geschlossenen Kontos', () {
    // Eine Kreditkarte, die am 30.04.2026 geschlossen wurde.
    final karteAnfang = anfang(-84.10, tag(2025, 12, 1));
    final geschlossen = tag(2026, 4, 30);
    final ausgeglichen = [
      buchung(1, tag(2025, 12, 15), -12.30),
      buchung(2, tag(2026, 1, 12), 96.40),
      buchung(3, tag(2026, 3, 20), -12.90),
      buchung(4, tag(2026, 4, 3), 12.90),
    ];
    // Ohne die Gutschrift vom 03.04. bleibt ein Rest von −12,90 €.
    final mitRest = ausgeglichen.take(3).toList();

    int rechnerisch(List<Kontobewegung> b, DateTime t) =>
        centVon(kontostandAm(karteAnfang, b, t)!);

    test('geschlossen ist das Konto ab dem Ende des Schließtags', () {
      expect(geschlossenAmTag(null, tag(2026, 12, 31)), isFalse);
      expect(geschlossenAmTag(geschlossen, tag(2026, 4, 29)), isFalse);
      expect(geschlossenAmTag(geschlossen, tag(2026, 4, 30)), isTrue);
      expect(geschlossenAmTag(geschlossen, tag(2026, 5, 1)), isTrue);
      // Uhrzeiten verschieben den Kalendertag nicht.
      expect(geschlossenAmTag(DateTime.utc(2026, 4, 30, 18), tag(2026, 4, 30)), isTrue);
      expect(geschlossenAmTag(geschlossen, DateTime.utc(2026, 4, 29, 23, 59)), isFalse);
    });

    test('bei rechnerisch 0 gilt ab dem Schließtag 0', () {
      expect(rechnerisch(ausgeglichen, geschlossen), 0);
      for (final t in [geschlossen, tag(2026, 5, 31), tag(2026, 12, 31)]) {
        expect(
          standLautBankAm(
            karteAnfang,
            const [],
            t,
            geschlossenAm: geschlossen,
            rechnerischCent: rechnerisch(ausgeglichen, t),
          ),
          0,
          reason: '$t',
        );
      }
    });

    test('vor dem Schließtag gilt die gewöhnliche Regel', () {
      final t = tag(2026, 4, 29);
      expect(
        standLautBankAm(
          karteAnfang,
          const [],
          t,
          geschlossenAm: geschlossen,
          rechnerischCent: rechnerisch(ausgeglichen, t),
        ),
        isNull,
      );
      expect(
        standLautBankAm(
          karteAnfang,
          [abgleich(1, t, -12.90)],
          t,
          geschlossenAm: geschlossen,
          rechnerischCent: rechnerisch(mitRest, t),
        ),
        -1290,
      );
    });

    test('bei einem rechnerischen Stand ungleich 0 gibt es keinen Stand laut Bank', () {
      expect(rechnerisch(mitRest, tag(2026, 12, 31)), -1290);
      expect(
        standLautBankAm(
          karteAnfang,
          const [],
          tag(2026, 12, 31),
          geschlossenAm: geschlossen,
          rechnerischCent: rechnerisch(mitRest, tag(2026, 12, 31)),
        ),
        isNull,
      );
      // Auch ein Abgleich am Schließtag belegt keinen Stand, solange der
      // rechnerische Stand nicht aufgeht.
      expect(
        standLautBankAm(
          karteAnfang,
          [abgleich(1, geschlossen, 0.00)],
          geschlossen,
          geschlossenAm: geschlossen,
          rechnerischCent: rechnerisch(mitRest, geschlossen),
        ),
        isNull,
      );
      // Ohne rechnerischen Stand lässt sich nichts belegen.
      expect(
        standLautBankAm(karteAnfang, const [], tag(2026, 12, 31), geschlossenAm: geschlossen),
        isNull,
      );
    });

    test('ein Rest von einem Cent reicht schon', () {
      expect(
        standLautBankAm(
          karteAnfang,
          const [],
          tag(2026, 12, 31),
          geschlossenAm: geschlossen,
          rechnerischCent: 1,
        ),
        isNull,
      );
    });
  });

  group('Der letzte Stand laut Bank', () {
    final abgleiche = [
      abgleich(1, tag(2026, 3, 31), 1250.00),
      abgleich(2, tag(2026, 4, 30), 1400.00),
    ];

    test('ohne Anfangsstand gibt es keinen', () {
      expect(letzterStandLautBank(null, abgleiche), isNull);
      expect(letzterStandLautBank(null, const []), isNull);
    });

    test('nur der Anfangsstand: der Vortag des Anfangsdatums', () {
      expect(letzterStandLautBank(tagesgeld, const []), (tag: tag(2026, 2, 28), stand: 1000.00));
    });

    test('ein späterer Abgleich geht vor, ein früherer nicht', () {
      expect(letzterStandLautBank(tagesgeld, abgleiche), (tag: tag(2026, 4, 30), stand: 1400.00));
      expect(
        letzterStandLautBank(tagesgeld, abgleiche.reversed),
        (tag: tag(2026, 4, 30), stand: 1400.00),
      );
      // Ein Abgleich aus der Zeit vor dem Anfangsdatum ist älter als der Anfangsstand.
      expect(
        letzterStandLautBank(tagesgeld, [abgleich(5, tag(2026, 2, 15), 980.00)]),
        (tag: tag(2026, 2, 28), stand: 1000.00),
      );
    });

    test('ein Abgleich vor dem Vortag des Anfangsdatums zählt bei keinem Stichtag', () {
      final frueh = [abgleich(5, tag(2026, 2, 15), 980.00)];
      for (final bis in [tag(2026, 2, 15), tag(2026, 2, 20), tag(2026, 2, 27)]) {
        expect(letzterStandLautBank(tagesgeld, frueh, bis: bis), isNull, reason: '$bis');
        expect(standLautBankAm(tagesgeld, frueh, bis), isNull, reason: '$bis');
      }
      expect(
        letzterStandLautBank(tagesgeld, frueh, bis: tag(2026, 2, 28)),
        (tag: tag(2026, 2, 28), stand: 1000.00),
      );
    });

    test('am Vortag des Anfangsdatums geht ein Abgleich dem Anfangsstand vor', () {
      expect(
        letzterStandLautBank(tagesgeld, [abgleich(1, tag(2026, 2, 28), 990.00)]),
        (tag: tag(2026, 2, 28), stand: 990.00),
      );
    });

    test('zwei Abgleiche am selben Tag: der mit der größeren id', () {
      final gleicherTag = [
        abgleich(3, tag(2026, 3, 31), 1255.00),
        abgleich(2, tag(2026, 3, 31), 1250.00),
      ];
      expect(letzterStandLautBank(tagesgeld, gleicherTag), (tag: tag(2026, 3, 31), stand: 1255.00));
      expect(
        letzterStandLautBank(tagesgeld, gleicherTag.reversed),
        (tag: tag(2026, 3, 31), stand: 1255.00),
      );
    });

    test('bis schließt Stände nach dem Stichtag aus, der Stichtag selbst zählt', () {
      expect(
        letzterStandLautBank(tagesgeld, abgleiche, bis: tag(2026, 4, 30)),
        (tag: tag(2026, 4, 30), stand: 1400.00),
      );
      expect(
        letzterStandLautBank(tagesgeld, abgleiche, bis: tag(2026, 4, 29)),
        (tag: tag(2026, 3, 31), stand: 1250.00),
      );
      expect(
        letzterStandLautBank(tagesgeld, abgleiche, bis: tag(2026, 4, 15)),
        (tag: tag(2026, 3, 31), stand: 1250.00),
      );
      expect(
        letzterStandLautBank(tagesgeld, abgleiche, bis: tag(2026, 3, 30)),
        (tag: tag(2026, 2, 28), stand: 1000.00),
      );
      expect(
        letzterStandLautBank(tagesgeld, abgleiche, bis: tag(2026, 2, 28)),
        (tag: tag(2026, 2, 28), stand: 1000.00),
      );
      expect(letzterStandLautBank(tagesgeld, abgleiche, bis: tag(2026, 2, 27)), isNull);
      // Eine Uhrzeit am Stichtag verschiebt die Grenze nicht.
      expect(
        letzterStandLautBank(tagesgeld, abgleiche, bis: DateTime.utc(2026, 4, 29, 23, 59)),
        (tag: tag(2026, 3, 31), stand: 1250.00),
      );
    });

    test('ein künftiger Anfangsstand und ein Abgleich im Voraus zählen nicht', () {
      final giro = anfang(2000.00, tag(2027, 1, 1));
      expect(letzterStandLautBank(giro, const [], bis: tag(2026, 12, 19)), isNull);
      expect(
        letzterStandLautBank(giro, const [], bis: tag(2026, 12, 31)),
        (tag: tag(2026, 12, 31), stand: 2000.00),
      );
      final voraus = [abgleich(1, tag(2026, 12, 31), 3150.00)];
      expect(
        letzterStandLautBank(tagesgeld, voraus, bis: tag(2026, 12, 19)),
        (tag: tag(2026, 2, 28), stand: 1000.00),
      );
      expect(letzterStandLautBank(tagesgeld, voraus), (tag: tag(2026, 12, 31), stand: 3150.00));
    });

    test('der letzte Stand ist am selben Tag der Stand laut Bank an diesem Tag', () {
      final alle = [...abgleiche, abgleich(4, tag(2026, 2, 28), 990.00)];
      for (final bis in [tag(2026, 2, 28), tag(2026, 4, 15), tag(2026, 5, 1)]) {
        final letzter = letzterStandLautBank(tagesgeld, alle, bis: bis)!;
        expect(
          standLautBankAm(tagesgeld, alle, letzter.tag),
          centVon(letzter.stand),
          reason: '$bis',
        );
      }
    });
  });
}
