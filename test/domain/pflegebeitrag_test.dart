// Der Pflegebeitrag auf die gesetzliche Rente: wann der Zuschlag für Kinderlose
// gilt und was er kostet.
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2027.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final satz2026 = Parametersatz.ausSeed(2026, steuerparameter2026);
  final satz2027 = Parametersatz(2027, {
    for (final p in steuerparameter2026) p.schluessel: p.wert,
    for (final p in steuerparameter2027) p.schluessel: p.wert,
  });
  final silvester1939 = DateTime.utc(1939, 12, 31);
  final neujahr1940 = DateTime.utc(1940);
  final jahrgang1972 = DateTime.utc(1972, 8, 20);

  /// 0 bis 4.000 € in Schritten mit krummen Cent, dazu glatte Beträge.
  final renten = [
    for (var cent = 0; cent <= 400000; cent += 137) cent / 100,
    for (var euro = 0; euro <= 4000; euro += 20) euro.toDouble(),
    1433.33,
  ];

  group('Ohne Angabe wie die Rechnung allein nach der Kinderzahl', () {
    for (final satz in [satz2026, satz2027]) {
      test('geboren ab 1940 oder ohne Geburtsdatum, ${satz.jahr}', () {
        for (final geburtsdatum in [null, neujahr1940, jahrgang1972]) {
          for (final kinder in [0, 1, 3]) {
            final grund = pflegebeitragsgrund(
              elterneigenschaft: null,
              kinder: kinder,
              geburtsdatum: geburtsdatum,
            );
            for (final rente in renten) {
              expect(
                pflegebeitragRentner(rente, satz, grund),
                pflegeversicherungRentner(rente, satz, kinder: kinder),
                reason: '$rente €, $kinder Kinder, geboren $geburtsdatum',
              );
            }
          }
        }
      });
    }

    test('geboren vor 1940 weicht nur ohne Kinder im Haushalt ab', () {
      for (final satz in [satz2026, satz2027]) {
        double neu(int kinder) => pflegebeitragRentner(
              1500,
              satz,
              pflegebeitragsgrund(
                elterneigenschaft: null,
                kinder: kinder,
                geburtsdatum: silvester1939,
              ),
            );
        for (final kinder in [1, 3]) {
          expect(neu(kinder), pflegeversicherungRentner(1500, satz, kinder: kinder));
        }
        expect(neu(0), -54);
        expect(pflegeversicherungRentner(1500, satz, kinder: 0), satz.jahr == 2026 ? -63 : -67.5);
      }
    });
  });

  test('die Gründe in ihrer Reihenfolge; zwei davon bringen den Zuschlag', () {
    expect(Pflegebeitragsgrund.values, [
      Pflegebeitragsgrund.vor1940,
      Pflegebeitragsgrund.kinderAngegeben,
      Pflegebeitragsgrund.kinderlosAngegeben,
      Pflegebeitragsgrund.kinderImHaushalt,
      Pflegebeitragsgrund.kinderlosAngenommen,
    ]);
    expect(Pflegebeitragsgrund.values.where((g) => g.mitZuschlag), [
      Pflegebeitragsgrund.kinderlosAngegeben,
      Pflegebeitragsgrund.kinderlosAngenommen,
    ]);
  });

  group('Der Grund aus Angabe, Kinderzahl und Geburtsdatum', () {
    test('vor dem 01.01.1940 geboren: immer ohne Zuschlag', () {
      for (final angabe in [null, true, false]) {
        for (final kinder in [0, 1, 3]) {
          expect(
            pflegebeitragsgrund(
              elterneigenschaft: angabe,
              kinder: kinder,
              geburtsdatum: silvester1939,
            ),
            Pflegebeitragsgrund.vor1940,
            reason: '$angabe, $kinder Kinder',
          );
        }
      }
    });

    test('ab dem 01.01.1940 geboren oder ohne Geburtsdatum', () {
      const soll = <(bool?, int), Pflegebeitragsgrund>{
        (true, 0): Pflegebeitragsgrund.kinderAngegeben,
        (true, 1): Pflegebeitragsgrund.kinderAngegeben,
        (true, 3): Pflegebeitragsgrund.kinderAngegeben,
        (false, 0): Pflegebeitragsgrund.kinderlosAngegeben,
        (false, 1): Pflegebeitragsgrund.kinderlosAngegeben,
        (false, 3): Pflegebeitragsgrund.kinderlosAngegeben,
        (null, 0): Pflegebeitragsgrund.kinderlosAngenommen,
        (null, 1): Pflegebeitragsgrund.kinderImHaushalt,
        (null, 3): Pflegebeitragsgrund.kinderImHaushalt,
      };
      for (final MapEntry(key: (angabe, kinder), value: grund) in soll.entries) {
        for (final geburtsdatum in [null, neujahr1940, jahrgang1972]) {
          expect(
            pflegebeitragsgrund(
              elterneigenschaft: angabe,
              kinder: kinder,
              geburtsdatum: geburtsdatum,
            ),
            grund,
            reason: '$angabe, $kinder Kinder, geboren $geburtsdatum',
          );
        }
      }
    });
  });

  group('Satz und Betrag', () {
    test('je Grund für 2026 und 2027', () {
      const soll = <(int, bool), (double, double, double)>{
        (2026, false): (0.036, -54, -44.64),
        (2026, true): (0.042, -63, -52.08),
        (2027, false): (0.036, -54, -44.64),
        (2027, true): (0.045, -67.5, -55.8),
      };
      for (final satz in [satz2026, satz2027]) {
        for (final grund in Pflegebeitragsgrund.values) {
          expect(
            (
              pflegebeitragssatz(grund, satz),
              pflegebeitragRentner(1500, satz, grund),
              pflegebeitragRentner(1240, satz, grund),
            ),
            soll[(satz.jahr, grund.mitZuschlag)],
            reason: '${satz.jahr}, ${grund.name}',
          );
          expect(pflegebeitragRentner(0, satz, grund), 0);
        }
      }
    });

    test('selbst geänderte Parameter gelten, gerundet wird auf Cent', () {
      final eigene = Parametersatz(2026, {'P_PV': 0.04, 'P_PVKinderlos': 0.05});
      expect(pflegebeitragRentner(1000.13, eigene, Pflegebeitragsgrund.kinderAngegeben), -40.01);
      expect(pflegebeitragRentner(1000.13, eigene, Pflegebeitragsgrund.kinderlosAngegeben), -50.01);
    });
  });
}
