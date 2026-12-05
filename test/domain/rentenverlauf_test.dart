import 'package:finanzplanung/core/excel/datum.dart';
import 'package:finanzplanung/data/seed/steuerparameter_2026.dart';
import 'package:finanzplanung/domain/parameter/parametersatz.dart';
import 'package:finanzplanung/domain/rente/rente.dart';
import 'package:finanzplanung/domain/rente/rentenverlauf.dart';
import 'package:finanzplanung/domain/steuer/steuerschaetzung.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final p = Parametersatz.ausSeed(2026, steuerparameter2026);

  group('Rentenverlauf', () {
    final verlauf = Rentenverlauf(
      ausgangswerte: const Rentenbetraege(gesetzlich: 1240),
      anpassungen: [
        // Absichtlich ungeordnet und mit einem Tag mitten im Monat.
        Rentenanpassung(
          gueltigAb: datum(2027, 7, 1),
          betraege: const Rentenbetraege(gesetzlich: 1320, betrieb: 100),
        ),
        Rentenanpassung(
          gueltigAb: datum(2026, 7, 15),
          betraege: const Rentenbetraege(gesetzlich: 1286.38),
        ),
      ],
    );

    test('jeder Monat hat den Betrag, der in ihm gilt', () {
      expect(verlauf.imMonat(datum(2025, 6, 1)).gesetzlich, 1240);
      expect(verlauf.imMonat(datum(2026, 6, 30)).gesetzlich, 1240);
      expect(verlauf.imMonat(datum(2026, 7, 1)).gesetzlich, 1286.38);
      expect(verlauf.imMonat(datum(2027, 6, 30)).gesetzlich, 1286.38);
      expect(verlauf.imMonat(datum(2027, 7, 1)).gesetzlich, 1320);
      expect(verlauf.imMonat(datum(2030, 1, 1)).betrieb, 100);
      expect(verlauf.vor(datum(2026, 7, 1)).gesetzlich, 1240);
      expect(verlauf.vor(datum(2027, 7, 1)).gesetzlich, 1286.38);
    });

    test('ein Jahr zerfällt in Abschnitte gleicher Beträge', () {
      final jahr2026 = verlauf.abschnitte(2026);
      expect(jahr2026.map((a) => a.monate), [6, 6]);
      expect(jahr2026.map((a) => a.betraege.gesetzlich), [1240, 1286.38]);
      expect(jahressumme(jahr2026, (b) => b.gesetzlich), closeTo(15158.28, 1e-9));

      // Ein Rentenbeginn im September zählt nur die Monate ab dann.
      expect(verlauf.abschnitte(2026, abMonat: 9).single.monate, 4);
      expect(verlauf.abschnitte(2025).single, (
        betraege: const Rentenbetraege(gesetzlich: 1240),
        monate: 12,
      ));
    });

    test('ohne Anpassung gibt es genau einen Abschnitt', () {
      final ohne = Rentenverlauf(ausgangswerte: const Rentenbetraege(gesetzlich: 1240));
      expect(ohne.abschnitte(2026).single.monate, 12);
      expect(jahressumme(ohne.abschnitte(2026), (b) => b.gesetzlich), 1240 * 12);
    });
  });

  group('Steuerschätzung mit Rentenanpassung', () {
    Personenergebnis rechne(Personenangaben angaben, int jahr) => Steuerschaetzung.berechne(
          haushalt: Haushaltsangaben(steuerjahr: jahr),
          person1: angaben,
          person2: const Personenangaben(),
          belege: const [],
          parameter: p,
        ).person1;

    final beginn = datum(2025, 6, 1);
    final ohne = Personenangaben(rentenbeginn: beginn, gesetzlicheRente: 1240);
    final mit = Personenangaben(
      rentenbeginn: beginn,
      gesetzlicheRente: 1240,
      betriebsrente: 100,
      rentenanpassungen: [
        Rentenanpassung(
          gueltigAb: datum(2026, 7, 1),
          betraege: const Rentenbetraege(gesetzlich: 1286.38, betrieb: 110),
        ),
      ],
    );

    test('das Änderungsjahr rechnet monatsgenau', () {
      final e = rechne(mit, 2026);
      expect(e.rentenmonate, 12);
      expect(e.rentenabschnitte.map((a) => a.monate), [6, 6]);
      expect(e.gesetzlicheRente, closeTo(6 * 1240 + 6 * 1286.38, 1e-9));
      expect(e.betriebsrente, closeTo(6 * 100 + 6 * 110, 1e-9));
      // 2026 ist das Jahr nach dem Rentenbeginn: Sein Betrag legt den Freibetrag fest.
      expect(e.rentenfreibetrag, (15158.28 * (1 - besteuerungsanteil(2025))).roundToDouble());
      // Die Beiträge der Rentner folgen dem Betrag jedes Monats.
      double imMonat(double rente) =>
          krankenversicherungRentner(rente, p) + pflegeversicherungRentner(rente, p, kinder: 0);
      final beitraege = 6 * imMonat(1240) + 6 * imMonat(1286.38);
      expect(e.basisKvPv, -beitraege.roundToDouble());
    });

    test('vor der Anpassung und ohne sie bleibt es bei Monatsrente × Monate', () {
      expect(rechne(mit, 2025).gesetzlicheRente, 1240 * 7);
      expect(rechne(mit, 2025).rentenabschnitte.single.monate, 7);
      final e = rechne(ohne, 2026);
      expect(e.gesetzlicheRente, 1240 * 12);
      expect(e.rentenabschnitte.single.monate, 12);
      expect(e.rentenfreibetrag, (1240 * 12 * (1 - besteuerungsanteil(2025))).roundToDouble());
    });

    test('nach dem Jahr der Festschreibung wächst der Freibetrag nicht mehr mit', () {
      final e2026 = rechne(mit, 2026);
      final e2027 = rechne(mit, 2027);
      expect(e2027.gesetzlicheRente, closeTo(12 * 1286.38, 1e-9));
      expect(e2027.rentenfreibetrag, e2026.rentenfreibetrag);
      expect(
        e2027.steuerpflichtigeRente,
        closeTo(12 * 1286.38 - e2026.rentenfreibetrag, 1e-9),
      );

      // Eine Anpassung nach dem Festjahr ändert den Freibetrag gar nicht.
      final spaeter = Personenangaben(
        rentenbeginn: beginn,
        gesetzlicheRente: 1240,
        rentenanpassungen: [
          Rentenanpassung(
            gueltigAb: datum(2027, 7, 1),
            betraege: const Rentenbetraege(gesetzlich: 1300),
          ),
        ],
      );
      expect(rechne(spaeter, 2027).gesetzlicheRente, 6 * 1240 + 6 * 1300);
      expect(rechne(spaeter, 2027).rentenfreibetrag, rechne(ohne, 2027).rentenfreibetrag);
      expect(rechne(spaeter, 2028).rentenfreibetrag, rechne(ohne, 2026).rentenfreibetrag);
    });

    test('der Freibetrag laut Bescheid geht vor', () {
      final e = rechne(
        Personenangaben(
          rentenbeginn: beginn,
          gesetzlicheRente: 1240,
          rentenfreibetragBescheid: 2400,
          rentenanpassungen: mit.rentenanpassungen,
        ),
        2026,
      );
      expect(e.rentenfreibetrag, 2400);
    });
  });
}
