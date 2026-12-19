import 'package:finanzplanung/domain/konten/konten.dart';
import 'package:flutter_test/flutter_test.dart';

Kontokern konto(
  int id, {
  bool bestand = false,
  bool hauptkonto = false,
  DateTime? geschlossenAm,
  int position = 0,
}) =>
    (
      id: id,
      bestand: bestand,
      hauptkonto: hauptkonto,
      geschlossenAm: geschlossenAm,
      position: position,
    );

final zu = DateTime.utc(2026, 6, 30);

void main() {
  test('kontoVon nimmt die Kontospalte, leer das Konto aus der Umstellung', () {
    expect(kontoVon(null, 1), 1);
    expect(kontoVon(3, 1), 3);
    expect(kontoVon(null, 5), 5);
  });

  group('bestandskontoId', () {
    test('ohne Konto mit bestand null', () {
      expect(bestandskontoId(const []), isNull);
      expect(bestandskontoId([konto(1), konto(2, hauptkonto: true)]), isNull);
    });

    test('bei mehreren das mit der kleinsten id', () {
      expect(
        bestandskontoId([konto(4, bestand: true), konto(3), konto(2, bestand: true)]),
        2,
      );
    });
  });

  group('hauptkontoId', () {
    test('genau ein offenes Hauptkonto', () {
      expect(
        hauptkontoId([
          konto(1, bestand: true, position: 1),
          konto(2, hauptkonto: true, position: 2),
        ]),
        2,
      );
    });

    test('zwei offene Hauptkonten: das erste nach position, dann id', () {
      expect(
        hauptkontoId([
          konto(1, bestand: true, position: 1),
          konto(2, hauptkonto: true, position: 5),
          konto(3, hauptkonto: true, position: 3),
        ]),
        3,
      );
      expect(
        hauptkontoId([
          konto(4, hauptkonto: true, position: 2),
          konto(3, hauptkonto: true, position: 2),
        ]),
        3,
      );
    });

    test('Hauptkonto geschlossen: das Bestandskonto', () {
      expect(
        hauptkontoId([
          konto(1, position: 1),
          konto(2, hauptkonto: true, geschlossenAm: zu, position: 2),
          konto(3, bestand: true, position: 3),
        ]),
        3,
      );
    });

    test('auch das Bestandskonto geschlossen: das erste offene nach position, id', () {
      expect(
        hauptkontoId([
          konto(1, bestand: true, geschlossenAm: zu, position: 1),
          konto(2, hauptkonto: true, geschlossenAm: zu, position: 2),
          konto(5, position: 4),
          konto(4, position: 3),
          konto(3, position: 4),
        ]),
        4,
      );
    });

    test('alle geschlossen oder keines: null', () {
      expect(
        hauptkontoId([
          konto(1, bestand: true, hauptkonto: true, geschlossenAm: zu),
          konto(2, geschlossenAm: zu),
        ]),
        isNull,
      );
      expect(hauptkontoId(const []), isNull);
    });
  });

  test('zahlungsvorzeichen: +1 nur für einen Eingang', () {
    expect(zahlungsvorzeichen(true), 1);
    expect(zahlungsvorzeichen(false), -1);
    expect(zahlungsvorzeichen(null), -1);
  });

  test('istSparkonto nur für Tagesgeld/Sparkonto', () {
    expect(istSparkonto('Tagesgeld/Sparkonto'), isTrue);
    expect(istSparkonto(kontoartTagesgeld), isTrue);
    for (final art in [
      kontoartGirokonto,
      kontoartGemeinschaftskonto,
      kontoartKreditkarte,
      'tagesgeld/sparkonto',
      '',
    ]) {
      expect(istSparkonto(art), isFalse, reason: art);
    }
  });

  test('gegenkontoKeines ist 0', () {
    expect(gegenkontoKeines, 0);
  });

  test('Kontoarten in fester Reihenfolge, Konto aus der Umstellung heißt Girokonto', () {
    expect(kontoarten, [
      'Girokonto',
      'Gemeinschaftskonto',
      'Kreditkarte',
      'Tagesgeld/Sparkonto',
    ]);
    expect(bestandskontoName, 'Girokonto');
  });
}
